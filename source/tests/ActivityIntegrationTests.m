// Execute the production runtime glue with small host stand-ins. This does not
// load WeChat; it covers callback ordering, native row identity and UIKit life.
#define WCRAF_ACTIVITY_TESTS 1
#include "../ActiveFront.m"

static NSUInteger activityChecks;
static NSString *testAccount;
static NSString *testChatName;
static NSMutableDictionary *testSessions;
static BOOL testBypassAlias;
static BOOL testDeferUnread;
static BOOL testSwitchInsideUnread;
static NSUInteger testLookups;
static NSUInteger testAccountResolutions;
static BOOL testSwitchDuringLookup;

static void TestLocalNativeAdd(__unused id manager, __unused SEL selector,
                               __unused id username, id wrap) {
    [wrap setObject:@42 forKey:@"m_uiMesLocalID"];
}

static void ActivityCheck(BOOL condition, NSString *message) {
    activityChecks++;
    if (!condition) @throw [NSException exceptionWithName:@"ActivityIntegrationFailure"
        reason:message userInfo:nil];
}

@interface ActivitySession : NSObject
@property(nonatomic, copy) NSString *m_nsUsrName;
@property(nonatomic, strong) NSNumber *m_uUnReadCount;
@property(nonatomic) NSTimeInterval m_uLastTime;
@property(nonatomic) BOOL m_bShowUnReadAsRedDot;
@property(nonatomic) BOOL m_isFolding;
@end
@implementation ActivitySession
@end

@interface NewMainFrameCell : UITableViewCell
@property(nonatomic, strong) id cellData;
@end
@implementation NewMainFrameCell
@end
@interface MainFrameTableView : UITableView
@end
@implementation MainFrameTableView
@end

@interface BaseMsgContentViewController : UIViewController
@property(nonatomic, strong) ActivitySession *contact;
- (id)GetContact;
@end
@implementation BaseMsgContentViewController
- (id)GetContact { return self.contact; }
@end

@implementation WCRefineHelper
+ (NSString *)wcr_resolveCurrentUserWxidUncached { testAccountResolutions++; return testAccount; }
+ (id)currentChatContactFromTopViewController { return testSessions[testChatName]; }
@end
@implementation WCRefineConfig
+ (instancetype)shared {
    static WCRefineConfig *value;
    if (!value) value = [self new];
    return value;
}
@end
@implementation WCRefineGroup
@end
@implementation WCRefineGroupManager
+ (instancetype)shared {
    static WCRefineGroupManager *value;
    if (!value) value = [self new];
    return value;
}
- (NSArray *)customGroups {
    WCRefineGroup *group = [WCRefineGroup new];
    group.groupId = @"runtime-test-group";
    group.members = [NSSet setWithArray:testSessions.allKeys];
    return @[group];
}
- (NSArray *)groupIdsContainingMember:(NSString *)name {
    return testSessions[name] ? @[@"runtime-test-group"] : @[];
}
- (BOOL)addMember:(NSString *)name toGroup:(NSString *)group { (void)name; (void)group; return NO; }
- (BOOL)removeMember:(NSString *)name fromGroup:(NSString *)group { (void)name; (void)group; return NO; }
@end
@implementation WCRefineGroupDataProvider
+ (instancetype)shared {
    static WCRefineGroupDataProvider *value;
    if (!value) value = [self new];
    return value;
}
- (id)nativeSessionFromObject:(id)object { return object; }
- (NSString *)usernameForNativeObject:(id)object { return WCRMessageValue(object, @"m_nsUsrName"); }
- (NSUInteger)groupScopeForNativeSession:(id)session { (void)session; return 2; }
- (BOOL)shouldExcludeNativeSessionFromGroupingForUnreadPolicy:(id)session { (void)session; return NO; }
- (id)fulfilledSessionForUsername:(NSString *)name fallback:(id)fallback {
    testLookups++;
    if (testSwitchDuringLookup) {
        testSwitchDuringLookup = NO;
        testAccount = [testAccount stringByAppendingString:@"-lookup-switch"];
    }
    return testSessions[name] ?: fallback;
}
- (id)nativeCellDataForSession:(id)session { return session; }
@end

@interface NewMainFrameViewController () <UITableViewDataSource, UITableViewDelegate>
@property(nonatomic, strong) UITableView *testTable;
@property(nonatomic, strong) ActivitySession *testSession;
@property(nonatomic, strong) BaseMsgContentViewController *testChat;
@property(nonatomic) NSUInteger refreshes;
@property(nonatomic) NSUInteger aliasCalls;
- (void)wcrGrouping_tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path;
@end
@implementation NewMainFrameViewController
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.testTable = [[MainFrameTableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.testTable.dataSource = self;
    self.testTable.delegate = self;
    [self.view addSubview:self.testTable];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    (void)table; (void)section; return self.testSession ? 1 : 0;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    (void)table; (void)path;
    NewMainFrameCell *cell = [[NewMainFrameCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.cellData = self.testSession;
    return cell;
}
- (id)logicGetSessionAtIndexPath:(NSIndexPath *)path { (void)path; return self.testSession; }
- (id)wcrGrouping_logicGetSessionAtIndexPath:(NSIndexPath *)path { (void)path; return self.testSession; }
- (id)wcrGrouping_logicGetCellDataAtIndexPath:(NSIndexPath *)path { (void)path; return self.testSession; }
- (void)wcrGrouping_tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell
           forRowAtIndexPath:(NSIndexPath *)path { (void)table; (void)cell; (void)path; }
- (void)wcrGrouping_scheduleRefreshForTrigger:(id)trigger {
    ActivityCheck([trigger isEqual:@"reloadAll"] || [trigger isEqual:@"groupsChanged"], @"Host rebuild trigger");
    self.refreshes++;
}
- (void)openTestChat {
    testChatName = self.testSession.m_nsUsrName;
    BaseMsgContentViewController *chat = [BaseMsgContentViewController new];
    chat.contact = self.testSession;
    self.testChat = chat;
    [self addChildViewController:chat];
    chat.view.frame = CGRectMake(0, 200, 100, 100);
    [self.view addSubview:chat.view];
    [chat didMoveToParentViewController:self];
    [chat viewDidAppear:NO];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    (void)path;
    if (testBypassAlias) [self openTestChat];
    else [self wcrGrouping_tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:99 inSection:0]];
}
- (void)wcrGrouping_tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    ActivityCheck([table cellForRowAtIndexPath:path] == nil, @"Native index differs from displayed row");
    self.aliasCalls++;
    [self openTestChat];
}
@end

@interface MMNewSessionMgr : NSObject
- (void)ChangeSessionUnReadCount:(NSString *)name to:(unsigned int)count;
@end
@implementation MMNewSessionMgr
- (void)ChangeSessionUnReadCount:(NSString *)name to:(unsigned int)count {
    if (!testDeferUnread) [testSessions[name] setM_uUnReadCount:@(count)];
    if (testSwitchInsideUnread) testAccount = [testAccount stringByAppendingString:@"-switched"];
}
@end

static void ActivityQueueTurns(NSUInteger remaining, dispatch_block_t completion) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (remaining > 1) ActivityQueueTurns(remaining - 1, completion);
        else completion();
    });
}

static void DrainActivity(void) {
    __block BOOL advanced = NO;
    ActivityQueueTurns(4, ^{ advanced = YES; });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (!advanced && deadline.timeIntervalSinceNow > 0) {
        [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode
            beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    ActivityCheck(advanced, @"Activity main queue must advance before state assertions");
}

static ActivitySession *NewActivitySession(NSString *name, NSInteger unread) {
    ActivitySession *session = [ActivitySession new];
    session.m_nsUsrName = name;
    session.m_uUnReadCount = @(unread);
    session.m_uLastTime = floor(NSDate.date.timeIntervalSince1970);
    testSessions[name] = session;
    WCRInvalidateGroupIndex();
    return session;
}

static void TrackActivity(ActivitySession *session, WCRAFAccountContext *context) {
    ActivityCheck(WCRIsMessageActiveSession(session, session.m_nsUsrName, context), @"Unread row starts active");
    DrainActivity();
    ActivityCheck([WCRAFStore() hasTrackedMessageActivity:session.m_nsUsrName context:context],
        [@"Runtime persisted activity: " stringByAppendingString:session.m_nsUsrName]);
}

NSUInteger WCRRunActivityIntegrationTests(UIWindow *window) {
    UIViewController *savedRoot = window.rootViewController;
    testAccount = [@"activity-runtime-" stringByAppendingString:NSUUID.UUID.UUIDString];
    NSString *firstAccount = testAccount;
    testSessions = [NSMutableDictionary dictionary];
    NewMainFrameViewController *home = [NewMainFrameViewController new];
    window.rootViewController = home;
    [window layoutIfNeeded];
    ActivityCheck(WCRInstallCheckedHook(NewMainFrameViewController.class,
        @"tableView:didSelectRowAtIndexPath:", 'v', "@@", (IMP)hook_homeSelection,
        (IMP *)&orig_homeSelection), @"Install outer selection hook");
    ActivityCheck(WCRInstallCheckedHook(BaseMsgContentViewController.class,
        @"viewDidAppear:", 'v', "B", (IMP)hook_chatAppear, (IMP *)&orig_chatAppear), @"Install chat appearance hook");
    ActivityCheck(WCRInstallCheckedHook(MMNewSessionMgr.class,
        @"ChangeSessionUnReadCount:to:", 'v', "@I", (IMP)hook_sessionUnread,
        (IMP *)&orig_sessionUnread), @"Install verified unread ABI");
    WCRAFAccountContext *context = [WCRAFStore() currentContext];
    ActivityCheck([WCRAFStore() enableMessageActivityForContext:context], @"Enable runtime activity");
    hook_activeViewDidAppear(home, @selector(viewDidAppear:), NO);
    MMNewSessionMgr *manager = [MMNewSessionMgr new];

    // Same visible home, late native read: no new viewDidAppear or polling.
    ActivitySession *late = NewActivitySession(@"late-read", 3);
    TrackActivity(late, context);
    NSUInteger refreshes = home.refreshes;
    [manager ChangeSessionUnReadCount:late.m_nsUsrName to:0];
    DrainActivity();
    ActivityCheck(!WCRIsMessageActiveSession(late, late.m_nsUsrName, context), @"Late read event returns immediately");
    ActivityCheck(home.refreshes == refreshes + 1, @"Read event schedules one rebuild");
    NSUInteger lookups = testLookups;
    DrainActivity();
    ActivityCheck(testLookups == lookups && home.refreshes == refreshes + 1, @"Idle queues stop reading and refreshing");

    // Never trust a zero callback argument while fresh native state is unread.
    ActivitySession *delayed = NewActivitySession(@"native-still-unread", 2);
    TrackActivity(delayed, context);
    testDeferUnread = YES;
    [manager ChangeSessionUnReadCount:delayed.m_nsUsrName to:0];
    DrainActivity();
    ActivityCheck(WCRIsMessageActiveSession(delayed, delayed.m_nsUsrName, context), @"Unconfirmed callback cannot hide unread");
    testDeferUnread = NO;
    delayed.m_uUnReadCount = nil;
    WCRQueueNativeActivityEvent(delayed.m_nsUsrName, context);
    DrainActivity();
    ActivityCheck(WCRIsMessageActiveSession(delayed, delayed.m_nsUsrName, context), @"Unknown unread count stays visible");
    [manager ChangeSessionUnReadCount:delayed.m_nsUsrName to:0];
    DrainActivity();
    ActivityCheck(!WCRIsMessageActiveSession(delayed, delayed.m_nsUsrName, context), @"Later native confirmation returns");

    // The old alias receives row 99. The production outer hook captures row 0.
    ActivitySession *outgoing = NewActivitySession(@"outgoing-opened-from-home", 0);
    ActivitySession *other = NewActivitySession(@"other-outgoing", 0);
    [WCRAFStore() noteOutgoingMessage:outgoing.m_nsUsrName context:context lastMessageTime:outgoing.m_uLastTime];
    [WCRAFStore() noteOutgoingMessage:other.m_nsUsrName context:context lastMessageTime:other.m_uLastTime];
    home.testSession = outgoing;
    [home.testTable reloadData];
    [home.testTable layoutIfNeeded];
    NSIndexPath *row = [NSIndexPath indexPathForRow:0 inSection:0];
    ActivityCheck([home.testTable cellForRowAtIndexPath:row] != nil, @"Displayed home row exists");
    [home tableView:home.testTable didSelectRowAtIndexPath:row];
    DrainActivity();
    ActivityCheck(home.aliasCalls == 1, @"Native alias still runs once");
    ActivityCheck(!WCRIsMessageActiveSession(outgoing, outgoing.m_nsUsrName, context), @"Opening rendered row clears outgoing visit latch");
    ActivityCheck(WCRIsMessageActiveSession(other, other.m_nsUsrName, context), @"Translated index cannot read another conversation");

    // A successful reply from home now becomes Held, just like a group send.
    NSDictionary *wrap = @{@"m_n64MesSvrID": @0, @"m_nsFromUsr": testAccount,
        @"m_nsToUsr": outgoing.m_nsUsrName, @"m_uiCreateTime": @(outgoing.m_uLastTime)};
    WCRAFOutgoingTicket *ticket = WCRStageLocalSend(outgoing.m_nsUsrName, wrap);
    ActivityCheck(ticket != nil, @"Capture local send from home");
    ActivityCheck(!WCRRecordOutgoingActivity(ticket, outgoing.m_uLastTime), @"Pending send cannot become Held");
    ActivityCheck([WCROutgoingLedger() acknowledgeUsername:outgoing.m_nsUsrName context:context
        token:wrap localID:0 serverID:1 messageTime:outgoing.m_uLastTime] == ticket, @"Confirm local send provenance");
    ActivityCheck(WCRRecordOutgoingActivity(ticket, outgoing.m_uLastTime), @"Record acknowledged home reply");
    WCRQueueNativeActivityEvent(outgoing.m_nsUsrName, context);
    DrainActivity();
    ActivityCheck([WCRAFStore() isHeld:outgoing.m_nsUsrName context:context], @"Successful home reply becomes Keep");
    ActivityCheck(![WCRAFStore() hasPendingOutgoingMessage:outgoing.m_nsUsrName context:context], @"Keep replaces temporary visit latch");
    [manager ChangeSessionUnReadCount:outgoing.m_nsUsrName to:0];
    DrainActivity();
    ActivityCheck([WCRAFStore() isHeld:outgoing.m_nsUsrName context:context], @"Read cannot undo automatic Keep");

    // Muted rooms stay muted, but local attempts remain visible for retry.
    ActivitySession *mutedSend = NewActivitySession(@"muted-local-send", 0);
    mutedSend.m_bShowUnReadAsRedDot = YES;
    testChatName = mutedSend.m_nsUsrName;
    NSDictionary *mutedWrap = @{@"m_n64MesSvrID": @0, @"m_nsFromUsr": testAccount,
        @"m_nsToUsr": mutedSend.m_nsUsrName, @"m_uiCreateTime": @(mutedSend.m_uLastTime)};
    ticket = WCRStageLocalSend(mutedSend.m_nsUsrName, mutedWrap);
    ActivityCheck(WCRRecordPendingOutgoing(ticket), @"Record local pending attempt in muted room");
    WCRQueueNativeActivityEvent(mutedSend.m_nsUsrName, context);
    DrainActivity();
    ActivityCheck(WCRIsMessageActiveSession(mutedSend, mutedSend.m_nsUsrName, context), @"Muted pending attempt stays findable");
    ActivityCheck(![WCRAFStore() isHeld:mutedSend.m_nsUsrName context:context], @"Failed or pending attempt is temporary");
    ActivityCheck([WCROutgoingLedger() acknowledgeUsername:mutedSend.m_nsUsrName context:context
        token:mutedWrap localID:0 serverID:2 messageTime:mutedSend.m_uLastTime] == ticket, @"Acknowledge muted send");
    ActivityCheck(WCRRecordOutgoingActivity(ticket, mutedSend.m_uLastTime), @"Muted send becomes Keep without notification write");
    ActivityCheck(mutedSend.m_bShowUnReadAsRedDot && [WCRAFStore() isHeld:mutedSend.m_nsUsrName context:context], @"Keep preserves native mute flag");

    // Manual return revokes even a receipt already taken out of the queue.
    WCRInvalidateOutgoing(mutedSend.m_nsUsrName, context);
    [WCRAFStore() setHeld:NO username:mutedSend.m_nsUsrName context:context];
    ActivityCheck(!WCRRecordOutgoingActivity(ticket, mutedSend.m_uLastTime), @"Late receipt cannot undo manual return");
    ActivityCheck(![WCRAFStore() isHeld:mutedSend.m_nsUsrName context:context], @"Manual return remains in effect");
    ticket = WCRStageLocalSend(mutedSend.m_nsUsrName, mutedWrap);
    [WCROutgoingLedger() acknowledgeUsername:mutedSend.m_nsUsrName context:context
        token:mutedWrap localID:0 serverID:3 messageTime:mutedSend.m_uLastTime];
    ActivityCheck(WCRRecordOutgoingActivity(ticket, mutedSend.m_uLastTime), @"New send after manual return can Keep again");

    // Exercise the real AddMsg -> pending -> async acknowledgment path.
    ActivitySession *queuedSend = NewActivitySession(@"queued-muted-local-send", 0);
    queuedSend.m_bShowUnReadAsRedDot = YES;
    testChatName = queuedSend.m_nsUsrName;
    NSMutableDictionary *queuedWrap = [@{@"m_n64MesSvrID": @0, @"m_nsFromUsr": testAccount,
        @"m_nsToUsr": queuedSend.m_nsUsrName, @"m_uiCreateTime": @(queuedSend.m_uLastTime)} mutableCopy];
    void (*savedAdd)(id, SEL, id, id) = orig_addMsg;
    orig_addMsg = TestLocalNativeAdd;
    hook_addMsg(nil, @selector(description), queuedSend.m_nsUsrName, queuedWrap);
    orig_addMsg = savedAdd;
    DrainActivity();
    ActivityCheck([WCRAFStore() hasPendingOutgoingMessage:queuedSend.m_nsUsrName context:context], @"Native local ID admits pending attempt");
    ActivityCheck(![WCRAFStore() isHeld:queuedSend.m_nsUsrName context:context], @"No receipt means no persistent Keep");
    queuedWrap[@"m_n64MesSvrID"] = @20;
    WCRQueueSendAcknowledgment(queuedSend.m_nsUsrName, queuedWrap);
    DrainActivity();
    ActivityCheck([WCRAFStore() isHeld:queuedSend.m_nsUsrName context:context] && queuedSend.m_bShowUnReadAsRedDot,
        @"Async receipt keeps conversation and preserves mute");
    WCRInvalidateOutgoing(queuedSend.m_nsUsrName, context);
    [WCRAFStore() setHeld:NO username:queuedSend.m_nsUsrName context:context];
    WCRQueueSendAcknowledgment(queuedSend.m_nsUsrName, queuedWrap);
    DrainActivity();
    ActivityCheck(![WCRAFStore() isHeld:queuedSend.m_nsUsrName context:context], @"Duplicate receipt cannot undo return");

    queuedWrap[@"m_n64MesSvrID"] = @0;
    orig_addMsg = TestLocalNativeAdd;
    hook_addMsg(nil, @selector(description), queuedSend.m_nsUsrName, queuedWrap);
    orig_addMsg = savedAdd;
    queuedWrap[@"m_n64MesSvrID"] = @21;
    WCRQueueSendAcknowledgment(queuedSend.m_nsUsrName, queuedWrap);
    WCRInvalidateOutgoing(queuedSend.m_nsUsrName, context);
    [WCRAFStore() setHeld:NO username:queuedSend.m_nsUsrName context:context];
    DrainActivity();
    ActivityCheck(![WCRAFStore() isHeld:queuedSend.m_nsUsrName context:context], @"Queued receipt respects later manual return");

    testBypassAlias = YES;
    home.testSession = other;
    [home.testTable reloadData];
    [home.testTable layoutIfNeeded];
    [home tableView:home.testTable didSelectRowAtIndexPath:row];
    DrainActivity();
    ActivityCheck(home.aliasCalls == 1 && !WCRIsMessageActiveSession(other, other.m_nsUsrName, context), @"Direct chat open also clears visit latch");

    ActivitySession *held = NewActivitySession(@"explicitly-held", 1);
    [WCRAFStore() setHeld:YES username:held.m_nsUsrName context:context];
    [manager ChangeSessionUnReadCount:held.m_nsUsrName to:0];
    DrainActivity();
    ActivityCheck([WCRAFStore() isHeld:held.m_nsUsrName context:context], @"Read events preserve explicit Keep");
    ActivitySession *muted = NewActivitySession(@"muted", 4);
    muted.m_bShowUnReadAsRedDot = YES;
    WCRQueueNativeActivityEvent(muted.m_nsUsrName, context);
    DrainActivity();
    ActivityCheck(!WCRIsMessageActiveSession(muted, muted.m_nsUsrName, context) &&
        ![WCRAFStore() hasTrackedMessageActivity:muted.m_nsUsrName context:context], @"Muted rooms never auto-surface");
    ActivitySession *manual = NewActivitySession(@"manual-unread-return", 5);
    TrackActivity(manual, context);
    [WCRAFStore() setHeld:NO username:manual.m_nsUsrName context:context];
    WCRQueueNativeActivityEvent(manual.m_nsUsrName, context);
    DrainActivity();
    ActivityCheck([manual.m_uUnReadCount integerValue] == 5 &&
        !WCRIsMessageActiveSession(manual, manual.m_nsUsrName, context), @"Manual return keeps native unread and suppression");

    ActivitySession *covered = NewActivitySession(@"covered-home", 1);
    TrackActivity(covered, context);
    hook_activeViewWillDisappear(home, @selector(viewWillDisappear:), NO);
    window.rootViewController = [UIViewController new];
    [manager ChangeSessionUnReadCount:covered.m_nsUsrName to:0];
    DrainActivity();
    ActivityCheck(WCRIsMessageActiveSession(covered, covered.m_nsUsrName, context), @"Hidden home defers read return");
    refreshes = home.refreshes;
    WCRRefreshHomeProjection(nil, context);
    ActivityCheck(home.refreshes == refreshes + 1, @"Covered home controller can still invalidate its snapshot");
    window.rootViewController = home;
    [window layoutIfNeeded];
    hook_activeViewDidAppear(home, @selector(viewDidAppear:), NO);
    DrainActivity();
    ActivityCheck(!WCRIsMessageActiveSession(covered, covered.m_nsUsrName, context), @"Returning home reconciles known reads");

    // Repeated wakeups are coalesced; an inactive observation cannot erase the
    // fact that a displayed active row needs structural removal.
    ActivitySession *burst = NewActivitySession(@"coalesced-read", 1);
    TrackActivity(burst, context);
    burst.m_uUnReadCount = @0;
    refreshes = home.refreshes;
    lookups = testLookups;
    WCRScheduleActivityObservation(burst.m_nsUsrName, context, YES);
    for (NSUInteger i = 0; i < 100; i++) WCRScheduleActivityObservation(burst.m_nsUsrName, context, NO);
    DrainActivity();
    ActivityCheck(home.refreshes == refreshes + 1 && testLookups == lookups + 1, @"Burst is one native read and one rebuild");

    // Native Add/Mod/unread and predicate observations share the SAME entry
    // queue. No account/group/session work is performed for each enqueue.
    ActivitySession *nativeBurst = NewActivitySession(@"native-entry-burst", 1);
    TrackActivity(nativeBurst, context);
    nativeBurst.m_uUnReadCount = @0;
    DrainActivity();
    lookups = testLookups;
    refreshes = home.refreshes;
    NSUInteger resolutions = testAccountResolutions;
    for (NSUInteger i = 0; i < 1000; i++) {
        WCRQueueNativeActivityEvent(nativeBurst.m_nsUsrName, context);
        WCRScheduleActivityObservation(nativeBurst.m_nsUsrName, context, i == 0);
    }
    ActivityCheck(testAccountResolutions == resolutions && testLookups == lookups,
        @"Enqueue burst performs no account or session queries");
    ActivityCheck(gWCRActivityObservationScheduled && gWCRActivityObservations.count == 1,
        @"Native and predicate bursts occupy one queued username");
    DrainActivity();
    ActivityCheck(testLookups == lookups + 1 && home.refreshes == refreshes + 1,
        @"Native-entry burst reads once and rebuilds once");
    ActivityCheck(testAccountResolutions - resolutions < 30,
        @"Drain account resolution is not proportional to event count");
    lookups = testLookups;
    resolutions = testAccountResolutions;
    DrainActivity();
    ActivityCheck(testLookups == lookups && testAccountResolutions == resolutions &&
        !gWCRActivityObservationScheduled, @"Idle drain does not schedule another read");

    ActivitySession *backgroundBurst = NewActivitySession(@"background-entry-burst", 1);
    TrackActivity(backgroundBurst, context);
    backgroundBurst.m_uUnReadCount = @0;
    lookups = testLookups;
    // Simulate a persistence/observer callback waiting for a worker event.
    // The event queue must not acquire the store's persistence lock.
    @synchronized (WCRAFStore()) {
        dispatch_sync(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            for (NSUInteger i = 0; i < 1000; i++) WCRQueueNativeActivityEvent(backgroundBurst.m_nsUsrName, context);
        });
    }
    ActivityCheck(gWCRActivityObservations.count == 1, @"Off-main events merge before hopping to main queue");
    DrainActivity();
    ActivityCheck(testLookups == lookups + 1 &&
        !WCRIsMessageActiveSession(backgroundBurst, backgroundBurst.m_nsUsrName, context),
        @"Off-main burst reads latest unread state once");

    ActivitySession *manyA = NewActivitySession(@"many-a", 1);
    ActivitySession *manyB = NewActivitySession(@"many-b", 1);
    TrackActivity(manyA, context);
    TrackActivity(manyB, context);
    manyA.m_uUnReadCount = @0;
    manyB.m_uUnReadCount = @0;
    refreshes = home.refreshes;
    lookups = testLookups;
    WCRQueueNativeActivityEvent(manyA.m_nsUsrName, context);
    WCRQueueNativeActivityEvent(manyB.m_nsUsrName, context);
    DrainActivity();
    ActivityCheck(testLookups == lookups + 2 && home.refreshes == refreshes + 1,
        @"Multiple changed usernames share a single structural rebuild");

    ActivitySession *switched = NewActivitySession(@"account-switch-event", 1);
    TrackActivity(switched, context);
    testSwitchInsideUnread = YES;
    [manager ChangeSessionUnReadCount:switched.m_nsUsrName to:0];
    DrainActivity();
    WCRAFAccountContext *newContext = [WCRAFStore() currentContext];
    ActivityCheck(![WCRAFStore() hasTrackedMessageActivity:switched.m_nsUsrName context:newContext] &&
        ![WCRAFStore() isMessageReturnSuppressed:switched.m_nsUsrName context:newContext
            lastMessageTime:switched.m_uLastTime], @"Old native event cannot write into new account");
    testSwitchInsideUnread = NO;
    [WCRAFStore() enableMessageActivityForContext:newContext];
    ActivitySession *epoch = NewActivitySession(@"epoch-order", 1);
    lookups = testLookups;
    WCRQueueNativeActivityEvent(epoch.m_nsUsrName, newContext);
    WCRQueueNativeActivityEvent(epoch.m_nsUsrName, context);
    DrainActivity();
    ActivityCheck(testLookups == lookups + 1 &&
        [WCRAFStore() hasTrackedMessageActivity:epoch.m_nsUsrName context:newContext],
        @"Late older epoch cannot overwrite queued current account event");
    NSString *beforeLookupSwitch = testAccount;
    testSwitchDuringLookup = YES;
    WCRQueueNativeActivityEvent(epoch.m_nsUsrName, newContext);
    DrainActivity();
    WCRAFAccountContext *lookupContext = [WCRAFStore() currentContext];
    ActivityCheck(lookupContext != newContext &&
        ![WCRAFStore() hasTrackedMessageActivity:epoch.m_nsUsrName context:lookupContext],
        @"Account switch inside host lookup aborts entire state batch");
    [NSUserDefaults.standardUserDefaults removeObjectForKey:
        [@"com.local.wcrefine.activefront.account.v2." stringByAppendingString:beforeLookupSwitch]];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:
        [@"com.local.wcrefine.activefront.account.v2." stringByAppendingString:firstAccount]];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:
        [@"com.local.wcrefine.activefront.account.v2." stringByAppendingString:testAccount]];
    gWCRAppearedHomeController = nil;
    gWCRKnownHomeController = nil;
    gWCRHomeChatController = nil;
    gWCRHomeChatVisit = nil;
    gWCRPendingHomeVisit = nil;
    window.rootViewController = savedRoot;
    return activityChecks;
}
