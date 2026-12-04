#import <Cocoa/Cocoa.h>

extern void goTrayOpen(void);
extern void goTraySettings(void);
extern void goTraySyncNow(void);
extern void goTrayToggleWatch(void);
extern void goTrayUpdate(void);
extern void goTrayQuit(void);

@interface HHTrayDelegate : NSObject {
    NSStatusItem *_statusItem;
    NSMenuItem *_watchItem;
    NSMenuItem *_syncInfoItem;
    NSMenuItem *_versionItem;
    NSMenuItem *_updateInfoItem;
    NSMenuItem *_updateItem;
}
@property (nonatomic, retain) NSStatusItem *statusItem;
@property (nonatomic, retain) NSMenuItem *watchItem;
@property (nonatomic, retain) NSMenuItem *syncInfoItem;
@property (nonatomic, retain) NSMenuItem *versionItem;
@property (nonatomic, retain) NSMenuItem *updateInfoItem;
@property (nonatomic, retain) NSMenuItem *updateItem;
@end

@implementation HHTrayDelegate
@synthesize statusItem = _statusItem;
@synthesize watchItem = _watchItem;
@synthesize syncInfoItem = _syncInfoItem;
@synthesize versionItem = _versionItem;
@synthesize updateInfoItem = _updateInfoItem;
@synthesize updateItem = _updateItem;
- (void)onOpen:(id)sender { goTrayOpen(); }
- (void)onSettings:(id)sender { goTraySettings(); }
- (void)onSync:(id)sender { goTraySyncNow(); }
- (void)onToggleWatch:(id)sender { goTrayToggleWatch(); }
- (void)onUpdate:(id)sender { goTrayUpdate(); }
- (void)onQuit:(id)sender { goTrayQuit(); }
@end

static HHTrayDelegate *hhTray = nil;

void hhSetupTray(const void *pngBytes, int pngLen) {
    NSData *iconData = [[NSData alloc] initWithBytes:pngBytes length:pngLen];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (hhTray != nil) {
            [iconData release];
            return;
        }
        hhTray = [[HHTrayDelegate alloc] init];
        NSStatusItem *item = [[[NSStatusBar systemStatusBar] statusItemWithLength:NSSquareStatusItemLength] retain];
        NSImage *img = [[NSImage alloc] initWithData:iconData];
        [iconData release];
        [img setSize:NSMakeSize(18, 18)];
        [img setTemplate:YES];
        item.button.image = img;
        [img release];
        item.button.toolTip = @"Band of the Helping Hand";

        NSMenu *menu = [[NSMenu alloc] init];
        NSMenuItem *openItem = [[NSMenuItem alloc] initWithTitle:@"Open Helping Hand" action:@selector(onOpen:) keyEquivalent:@""];
        openItem.target = hhTray;
        [menu addItem:openItem];
        [openItem release];

        NSMenuItem *settingsItem = [[NSMenuItem alloc] initWithTitle:@"Settings…" action:@selector(onSettings:) keyEquivalent:@","];
        settingsItem.target = hhTray;
        [menu addItem:settingsItem];
        [settingsItem release];

        [menu addItem:[NSMenuItem separatorItem]];

        NSMenuItem *syncItem = [[NSMenuItem alloc] initWithTitle:@"Sync Now" action:@selector(onSync:) keyEquivalent:@""];
        syncItem.target = hhTray;
        [menu addItem:syncItem];
        [syncItem release];

        NSMenuItem *watchItem = [[NSMenuItem alloc] initWithTitle:@"Stop Auto-Sync" action:@selector(onToggleWatch:) keyEquivalent:@""];
        watchItem.target = hhTray;
        [menu addItem:watchItem];
        hhTray.watchItem = watchItem;
        [watchItem release];

        NSMenuItem *syncInfoItem = [[NSMenuItem alloc] initWithTitle:@"Last sync: Never" action:nil keyEquivalent:@""];
        syncInfoItem.enabled = NO;
        [menu addItem:syncInfoItem];
        hhTray.syncInfoItem = syncInfoItem;
        [syncInfoItem release];

        [menu addItem:[NSMenuItem separatorItem]];

        NSMenuItem *versionItem = [[NSMenuItem alloc] initWithTitle:@"Version: dev" action:nil keyEquivalent:@""];
        versionItem.enabled = NO;
        [menu addItem:versionItem];
        hhTray.versionItem = versionItem;
        [versionItem release];

        NSMenuItem *updateInfoItem = [[NSMenuItem alloc] initWithTitle:@"Last update check: Never" action:nil keyEquivalent:@""];
        updateInfoItem.enabled = NO;
        [menu addItem:updateInfoItem];
        hhTray.updateInfoItem = updateInfoItem;
        [updateInfoItem release];

        NSMenuItem *updateItem = [[NSMenuItem alloc] initWithTitle:@"Check for Updates…" action:@selector(onUpdate:) keyEquivalent:@""];
        updateItem.target = hhTray;
        [menu addItem:updateItem];
        hhTray.updateItem = updateItem;
        [updateItem release];

        [menu addItem:[NSMenuItem separatorItem]];

        NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Quit Helping Hand" action:@selector(onQuit:) keyEquivalent:@"q"];
        quitItem.target = hhTray;
        [menu addItem:quitItem];
        [quitItem release];

        item.menu = menu;
        [menu release];
        hhTray.statusItem = item;
        [item release];
    });
}

void hhUpdateWatchLabel(int watching) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (hhTray != nil && hhTray.watchItem != nil) {
            hhTray.watchItem.title = watching ? @"Stop Auto-Sync" : @"Start Auto-Sync";
        }
    });
}

void hhUpdateReleaseLabel(int available, const char *version) {
    NSString *verStr = version ? [NSString stringWithUTF8String:version] : @"";
    dispatch_async(dispatch_get_main_queue(), ^{
        if (hhTray != nil && hhTray.updateItem != nil) {
            if (available && [verStr length] > 0) {
                hhTray.updateItem.title = [NSString stringWithFormat:@"Install Update (v%@)", verStr];
            } else if (available) {
                hhTray.updateItem.title = @"Install Update";
            } else {
                hhTray.updateItem.title = @"Check for Updates…";
            }
        }
    });
}

void hhUpdateTrayInfo(const char *versionLabel, const char *lastSyncLabel, const char *lastUpdateLabel) {
    NSString *vStr = versionLabel ? [NSString stringWithUTF8String:versionLabel] : @"";
    NSString *sStr = lastSyncLabel ? [NSString stringWithUTF8String:lastSyncLabel] : @"";
    NSString *uStr = lastUpdateLabel ? [NSString stringWithUTF8String:lastUpdateLabel] : @"";
    dispatch_async(dispatch_get_main_queue(), ^{
        if (hhTray == nil) return;
        if (hhTray.versionItem != nil && [vStr length] > 0) {
            hhTray.versionItem.title = vStr;
        }
        if (hhTray.syncInfoItem != nil && [sStr length] > 0) {
            hhTray.syncInfoItem.title = sStr;
        }
        if (hhTray.updateInfoItem != nil && [uStr length] > 0) {
            hhTray.updateInfoItem.title = uStr;
        }
    });
}

int hhIsAppFocused(void) {
    if ([NSThread isMainThread]) {
        return (NSApp != nil && [NSApp isActive]) ? 1 : 0;
    }
    __block int active = 0;
    dispatch_sync(dispatch_get_main_queue(), ^{
        active = (NSApp != nil && [NSApp isActive]) ? 1 : 0;
    });
    return active;
}
