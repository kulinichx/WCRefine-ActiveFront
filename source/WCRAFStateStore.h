#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// -1 means an unavailable native flag; rooms require a known unmuted state.
FOUNDATION_EXPORT BOOL WCRAFAllowsAutomaticActivity(NSUInteger scope, NSInteger muted, NSInteger folded);

typedef NS_ENUM(NSInteger, WCRAFNativeNotifyResult) {
    WCRAFNativeNotifyUnavailable = 0,
    WCRAFNativeNotifyInvoked,
    WCRAFNativeNotifyRejected
};

// -1 is unknown. Invoked means the native method ran, not that state is confirmed.
FOUNDATION_EXPORT NSInteger WCRAFReadNativeNotifyOpen(id _Nullable contact);
FOUNDATION_EXPORT WCRAFNativeNotifyResult WCRAFInvokeNativeNotify(
    id _Nullable manager, id _Nullable contact, BOOL notify);

typedef NS_ENUM(NSInteger, WCRAFNotifyOutcome) {
    WCRAFNotifyConfirmed,
    WCRAFNotifyReadUnavailable,
    WCRAFNotifyWriteUnavailable,
    WCRAFNotifyRejected,
    WCRAFNotifyUnconfirmed,
    WCRAFNotifyBusy
};

@class WCRAFAccountContext;
// Main queue: serialized writes, next-turn readback and four bounded timers.
@interface WCRAFNotifyCoordinator : NSObject
- (instancetype)initWithValidator:(BOOL (^)(WCRAFAccountContext *))validator
                           clock:(NSTimeInterval (^)(void))clock
                       scheduler:(void (^)(NSTimeInterval, void (^)(void)))scheduler;
- (void)changeUsername:(NSString *)username context:(WCRAFAccountContext *)context
                notify:(BOOL)notify read:(NSInteger (^)(void))read
                 write:(WCRAFNativeNotifyResult (^)(void))write
               pending:(void (^)(void))pending
            completion:(void (^)(WCRAFNotifyOutcome))completion;
- (NSInteger)pendingNotifyForUsername:(NSString *)username context:(WCRAFAccountContext *)context;
- (void)observeUsername:(NSString *)username context:(WCRAFAccountContext *)context;
- (void)contactDidChangeUsername:(NSString *)username context:(WCRAFAccountContext *)context;
- (void)invalidateUsername:(NSString *)username;
- (void)cancelAll;
@end

// Native contact events are coalesced and routed only to watched usernames.
// The scheduler must enqueue asynchronously on the main queue.
@interface WCRAFContactChangeObserver : NSObject
- (instancetype)initWithScheduler:(void (^)(void (^)(void)))scheduler;
- (BOOL)watchUsername:(NSString *)username hostContext:(id)host
    extensionProtocol:(Protocol *)extension changed:(void (^)(NSString *))changed;
- (void)stopUsername:(NSString *)username;
- (void)stopAll;
- (void)onModifyContact:(id)contact;
@end

@interface WCRAFAccountContext : NSObject
@property(nonatomic, copy, readonly) NSString *account;
@property(nonatomic, assign, readonly) uint64_t epoch;
@end

@interface WCRAFOutgoingTicket : NSObject
@property(nonatomic, strong, readonly) WCRAFAccountContext *context;
@property(nonatomic, copy, readonly) NSString *username;
@property(nonatomic, assign, readonly) NSTimeInterval messageTime;
@property(nonatomic, assign, readonly) BOOL acknowledged;
@end

// Accessed on the main queue. Acknowledgments require a staged local send.
@interface WCRAFOutgoingLedger : NSObject
- (nullable WCRAFOutgoingTicket *)stageUsername:(NSString *)username
    context:(WCRAFAccountContext *)context token:(id)token messageTime:(NSTimeInterval)time;
- (void)bindLocalID:(uint64_t)localID ticket:(nullable WCRAFOutgoingTicket *)ticket;
- (nullable WCRAFOutgoingTicket *)acknowledgeUsername:(NSString *)username
    context:(WCRAFAccountContext *)context token:(id)token localID:(uint64_t)localID
    serverID:(uint64_t)serverID messageTime:(NSTimeInterval)time;
- (void)invalidateUsername:(NSString *)username context:(WCRAFAccountContext *)context;
- (BOOL)isCurrentTicket:(nullable WCRAFOutgoingTicket *)ticket;
@end

// A threshold crossing belongs to the account/row/state captured at gesture begin.
@interface WCRAFSwipeIntent : NSObject
@property(nonatomic, strong, readonly) WCRAFAccountContext *context;
@property(nonatomic, copy, readonly) NSString *username;
@property(nonatomic, assign, readonly) BOOL grouped;
@property(nonatomic, assign, readonly) BOOL held;
- (instancetype)initWithUsername:(NSString *)username context:(WCRAFAccountContext *)context
                         grouped:(BOOL)grouped held:(BOOL)held;
- (BOOL)matchesUsername:(NSString *)username context:(WCRAFAccountContext *)context
               grouped:(BOOL)grouped held:(BOOL)held;
// Consumes the first valid crossing while dragging; does not wait for release.
- (BOOL)consumeReturnAtDistance:(double)distance rowWidth:(double)width
                   actionWidth:(double)actionWidth cancelled:(BOOL)cancelled;
@end
FOUNDATION_EXPORT double WCRAFSwipeReturnThreshold(double rowWidth, double actionWidth);

@interface WCRAFExpiryCandidate : NSObject
@property(nonatomic, strong, readonly) WCRAFAccountContext *context;
@property(nonatomic, copy, readonly) NSString *username;
@end

// One fresh native-session observation. Constructed and consumed synchronously
// on the main queue; no host objects or callbacks are retained by the state batch.
@interface WCRAFMessageActivityObservation : NSObject
@property(nonatomic, copy) NSString *username;
@property(nonatomic) NSTimeInterval lastMessageTime;
@property(nonatomic) NSInteger unreadCount;
@property(nonatomic) BOOL grouped;
@property(nonatomic) BOOL allowed;
@property(nonatomic) BOOL homeVisible;
@property(nonatomic) BOOL projectedActive;
@end

// Foundation-only state logic so it can be tested without UIKit or WeChat.
@interface WCRAFStateStore : NSObject
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults
                accountResolver:(NSString * _Nullable (^)(void))accountResolver
                          clock:(NSTimeInterval (^)(void))clock;
- (nullable WCRAFAccountContext *)currentContext;
- (BOOL)isCurrentContext:(nullable WCRAFAccountContext *)context;
- (BOOL)isHeld:(NSString *)username context:(WCRAFAccountContext *)context;
- (BOOL)hasAnyHeldForContext:(WCRAFAccountContext *)context;
- (BOOL)setHeld:(BOOL)held username:(NSString *)username context:(WCRAFAccountContext *)context;
// Temporary visibility for a proven local send, including pending/failed sends.
- (BOOL)noteOutgoingMessage:(NSString *)username context:(WCRAFAccountContext *)context
           lastMessageTime:(NSTimeInterval)lastMessageTime;
- (BOOL)hasPendingOutgoingMessage:(NSString *)username context:(WCRAFAccountContext *)context;
// Successful local sends enter Held atomically, preserving the chosen expiry.
- (BOOL)confirmOutgoingMessage:(NSString *)username context:(WCRAFAccountContext *)context
              lastMessageTime:(NSTimeInterval)lastMessageTime;
- (BOOL)markHomeConversationOpened:(NSString *)username context:(WCRAFAccountContext *)context;
// Initialize once per account; old conversations must not all reappear on upgrade.
- (BOOL)enableMessageActivityForContext:(WCRAFAccountContext *)context;
- (BOOL)isMessageActive:(NSString *)username
                context:(WCRAFAccountContext *)context
        lastMessageTime:(NSTimeInterval)lastMessageTime
            unreadCount:(NSInteger)unreadCount
                grouped:(BOOL)grouped;
// Unknown unread counts use -1 and never trigger an automatic return.
- (BOOL)observeMessageActivity:(NSString *)username
                       context:(WCRAFAccountContext *)context
               lastMessageTime:(NSTimeInterval)lastMessageTime
                   unreadCount:(NSInteger)unreadCount
                       grouped:(BOOL)grouped
                   homeVisible:(BOOL)homeVisible;
// Atomically applies a native-event batch with at most one account-record save.
// Returns YES only for a projection transition in a valid, successfully saved batch.
// A stable/no-op batch returns NO and does not save. Failed/stale batches return NO.
- (BOOL)applyMessageActivityObservations:(NSArray<WCRAFMessageActivityObservation *> *)observations
                               context:(WCRAFAccountContext *)context;
- (BOOL)hasMessageActivityForContext:(WCRAFAccountContext *)context;
- (BOOL)hasTrackedMessageActivity:(NSString *)username context:(WCRAFAccountContext *)context;
- (NSArray<NSString *> *)trackedMessageActivityUsernamesForContext:(WCRAFAccountContext *)context;
- (BOOL)needsMessageActivityObservation:(NSString *)username
                               context:(WCRAFAccountContext *)context
                       lastMessageTime:(NSTimeInterval)lastMessageTime
                           unreadCount:(NSInteger)unreadCount
                               grouped:(BOOL)grouped
                           homeVisible:(BOOL)homeVisible;
// Stop temporary tracking without modifying Held state or the return watermark.
- (BOOL)discardMessageActivity:(NSString *)username context:(WCRAFAccountContext *)context;
// Checked before the host's unread-policy fallback; never marks a message read.
- (BOOL)isMessageReturnSuppressed:(NSString *)username context:(WCRAFAccountContext *)context
                 lastMessageTime:(NSTimeInterval)lastMessageTime;
- (NSInteger)expiryDaysForContext:(WCRAFAccountContext *)context;
- (BOOL)setExpiryDays:(NSInteger)days context:(WCRAFAccountContext *)context;
- (NSInteger)expiryDaysForUsername:(NSString *)username context:(WCRAFAccountContext *)context;
- (BOOL)setExpiryDays:(NSInteger)days username:(NSString *)username
             context:(WCRAFAccountContext *)context;
- (BOOL)isExpired:(NSString *)username
          context:(WCRAFAccountContext *)context
  lastMessageTime:(NSTimeInterval)lastMessageTime;
- (void)cancelPendingForContext:(WCRAFAccountContext *)context;
- (void)cancelExpiry:(NSString *)username context:(WCRAFAccountContext *)context;
// Returns a scheduling ticket only for the first candidate of a new batch.
- (nullable WCRAFExpiryCandidate *)enqueueExpiry:(NSString *)username
                                        context:(WCRAFAccountContext *)context
                                lastMessageTime:(NSTimeInterval)lastMessageTime;
- (NSArray<WCRAFExpiryCandidate *> *)takeBatch:(WCRAFExpiryCandidate *)ticket;
- (BOOL)commitExpiry:(WCRAFExpiryCandidate *)candidate
    lastMessageTime:(NSTimeInterval)lastMessageTime;
- (void)reconcileTimestampsForContext:(WCRAFAccountContext *)context;
@end

NS_ASSUME_NONNULL_END
