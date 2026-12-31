// What the app needs of macOS that Blood's UI does not have: the menu bar icon, links, the system's appearance,
// secrets on the clipboard, QR codes, and the Secure Enclave's calls made to wait. `inkan_ring` wakes the app when
// `inkan_mac_event` has something to read.
#import <AppKit/AppKit.h>
#import <CoreImage/CoreImage.h>

extern void inkan_ring(void);

static NSMutableArray<NSString *> *g_events = nil;

static void tell(NSString *event) {
    if (!g_events) g_events = [NSMutableArray array];
    [g_events addObject:event];
    inkan_ring();
}

// The oldest event that was not read yet, or nothing.
uint64_t inkan_mac_event(uint8_t *out, uint64_t cap) {
    if (g_events.count == 0) return 0;
    NSData *bytes = [g_events[0] dataUsingEncoding:NSUTF8StringEncoding];
    [g_events removeObjectAtIndex:0];
    if (bytes.length > cap) return 0;
    memcpy(out, bytes.bytes, bytes.length);
    return bytes.length;
}

uint32_t inkan_mac_is_dark(void) {
    NSAppearanceName name = [NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
    return [name isEqualToString:NSAppearanceNameDarkAqua];
}

@interface InkanBar : NSObject
@property (nonatomic, strong) NSStatusItem *item;
@end
static InkanBar *g_bar = nil;

@implementation InkanBar
- (void)press:(id)sender {
    (void)sender;
    NSEvent *event = NSApp.currentEvent;
    if (event.type == NSEventTypeRightMouseUp || (event.modifierFlags & NSEventModifierFlagControl)) {
        NSMenu *menu = [NSMenu new];
        [menu addItemWithTitle:@"Open Inkan" action:@selector(open:) keyEquivalent:@""].target = self;
        [menu addItem:NSMenuItem.separatorItem];
        [menu addItemWithTitle:@"Quit Inkan" action:@selector(quit:) keyEquivalent:@""].target = self;
        [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, self.item.button.bounds.size.height + 5) inView:self.item.button];
        return;
    }
    tell(@"bar");
}
- (void)open:(id)sender { (void)sender; tell(@"open"); }
- (void)quit:(id)sender { (void)sender; tell(@"quit"); }
- (void)link:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    (void)reply;
    NSString *url = [event paramDescriptorForKeyword:keyDirectObject].stringValue;
    if (url) tell([@"link " stringByAppendingString:url]);
}
- (void)reopen:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply { (void)event; (void)reply; tell(@"open"); }
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    (void)path; (void)object; (void)change; (void)context;
    tell(@"look");
}
@end

// The seal, cut out of a disc, which macOS draws in the menu bar's own colour.
static NSImage *seal_image(NSString *font_path) {
    NSArray *found = CFBridgingRelease(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)[NSURL fileURLWithPath:font_path]));
    NSFont *font = found.count ? CFBridgingRelease(CTFontCreateWithFontDescriptor((__bridge CTFontDescriptorRef)found[0], 13, NULL)) : nil;
    NSImage *image = [NSImage imageWithSize:NSMakeSize(18, 18) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [NSColor.blackColor setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(rect, 1, 1)] fill];
        if (!font) return YES;
        NSGraphicsContext.currentContext.compositingOperation = NSCompositingOperationDestinationOut;
        // The glyph `seal` of icons.ttf, as wide as its size and drawn from its foot.
        unichar code = 0xf125;
        CGGlyph glyph = 0;
        CGPoint at = CGPointMake(2.5, 2.5);
        if (CTFontGetGlyphsForCharacters((__bridge CTFontRef)font, &code, &glyph, 1))
            CTFontDrawGlyphs((__bridge CTFontRef)font, &glyph, &at, 1, NSGraphicsContext.currentContext.CGContext);
        return YES;
    }];
    image.template = YES;
    return image;
}

// Takes `inkan://` links. Call it before the first window opens, or the link that launched the app is lost.
void inkan_mac_listen(void) {
    g_bar = [InkanBar new];
    [NSAppleEventManager.sharedAppleEventManager setEventHandler:g_bar andSelector:@selector(link:reply:) forEventClass:kInternetEventClass andEventID:kAEGetURL];
}

// Puts the icon into the menu bar. Call it once, after the first window opened, because AppKit starts with that.
void inkan_mac_start(const uint8_t *font, uint64_t len) {
    @autoreleasepool {
        InkanBar *bar = g_bar;
        bar.item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
        NSStatusBarButton *button = bar.item.button;
        button.image = seal_image([[NSString alloc] initWithBytes:font length:len encoding:NSUTF8StringEncoding]);
        button.imagePosition = NSImageLeading;
        button.accessibilityLabel = @"Inkan";
        button.target = bar;
        button.action = @selector(press:);
        [button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];
        [NSAppleEventManager.sharedAppleEventManager setEventHandler:bar andSelector:@selector(reopen:reply:) forEventClass:kCoreEventClass andEventID:kAEReopenApplication];
        [NSApp addObserver:bar forKeyPath:@"effectiveAppearance" options:0 context:NULL];
        // A press in another app closes the popover.
        [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
                                               handler:^(NSEvent *event) { (void)event; tell(@"away"); }];
    }
}

// How many requests wait, beside the icon.
void inkan_mac_count(uint32_t count) {
    g_bar.item.button.title = count ? [NSString stringWithFormat:@" %u", count] : @"";
}

// Where a popover `width` wide and `height` tall goes: under the icon, and inside the screen.
void inkan_mac_place(float width, float height, float *out) {
    NSWindow *window = g_bar.item.button.window;
    NSRect icon = window.frame;
    NSRect screen = (window.screen ?: NSScreen.mainScreen).visibleFrame;
    out[0] = (float)fmin(fmax(NSMidX(icon) - width / 2, NSMinX(screen) + 8), NSMaxX(screen) - width - 8);
    out[1] = (float)(NSMinY(icon) - 6 - height);
}

// What the UI package leaves plain: a slim title strip, and round corners for the popover.
void inkan_mac_dress(void) {
    for (NSWindow *window in NSApp.windows) {
        if ([window isKindOfClass:NSClassFromString(@"UiPanel")]) {
            window.contentView.layer.cornerRadius = 15;
            window.contentView.layer.masksToBounds = YES;
            [window invalidateShadow];
        } else if (window.toolbar) window.toolbarStyle = NSWindowToolbarStyleUnifiedCompact;
    }
}

// Brings the window to the front, with the Dock icon back.
void inkan_mac_show(void) {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp unhide:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

// Copies a secret, marked so that clipboard histories leave it alone. Answers which copy it is.
int64_t inkan_mac_copy(const uint8_t *text, uint64_t len) {
    NSPasteboard *board = NSPasteboard.generalPasteboard;
    [board clearContents];
    [board setString:[[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding] ?: @"" forType:NSPasteboardTypeString];
    [board setString:@"" forType:@"org.nspasteboard.ConcealedType"];
    return board.changeCount;
}

// Clears the clipboard if it still holds that copy.
void inkan_mac_uncopy(int64_t copy) {
    if (NSPasteboard.generalPasteboard.changeCount == copy) [NSPasteboard.generalPasteboard clearContents];
}

// A QR code's modules, a byte each and 1 for dark, row by row. Answers how many there are in a row.
uint32_t inkan_mac_qr(const uint8_t *text, uint64_t len, uint8_t *out, uint64_t cap) {
    @autoreleasepool {
        CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
        [filter setValue:[NSData dataWithBytes:text length:len] forKey:@"inputMessage"];
        [filter setValue:@"M" forKey:@"inputCorrectionLevel"];
        CIImage *image = filter.outputImage;
        size_t side = (size_t)image.extent.size.width;
        if (side == 0 || side * side > cap) return 0;
        NSMutableData *pixels = [NSMutableData dataWithLength:side * side * 4];
        [[CIContext contextWithOptions:nil] render:image toBitmap:pixels.mutableBytes rowBytes:side * 4 bounds:image.extent format:kCIFormatRGBA8 colorSpace:nil];
        const uint8_t *from = pixels.bytes;
        for (size_t i = 0; i < side * side; i++) out[i] = from[i * 4] < 128;
        return (uint32_t)side;
    }
}

// `apple/Enclave.swift`.
extern int32_t inkan_enclave_keep(const char *path, const void *bytes, intptr_t count);
extern void inkan_enclave_open(const char *path, const char *reason, uintptr_t token, void (*complete)(uintptr_t, int32_t, const void *, intptr_t));
extern int32_t inkan_enclave_forget(const char *path);

static NSString *text_of(const uint8_t *bytes, uint64_t len) { return [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding]; }

int32_t inkan_mac_keep(const uint8_t *path, uint64_t path_len, const uint8_t *secret, uint64_t len) {
    return inkan_enclave_keep(text_of(path, path_len).UTF8String, secret, (intptr_t)len);
}

typedef struct {
    dispatch_semaphore_t done;
    int32_t status;
    uint8_t *out;
    uint64_t cap, len;
} Opening;

static void opened(uintptr_t token, int32_t status, const void *bytes, intptr_t count) {
    Opening *o = (Opening *)token;
    o->status = status;
    if (status == 0 && (uint64_t)count <= o->cap) {
        memcpy(o->out, bytes, (size_t)count);
        o->len = (uint64_t)count;
    }
    dispatch_semaphore_signal(o->done);
}

// Asks for Touch ID or the password and waits for it, so never call it on the main thread. Answers the secret's
// length, or minus the status that `Enclave.swift` names.
int64_t inkan_mac_open(const uint8_t *path, uint64_t path_len, const uint8_t *reason, uint64_t reason_len, uint8_t *out, uint64_t cap) {
    Opening o = { .done = dispatch_semaphore_create(0), .out = out, .cap = cap };
    inkan_enclave_open(text_of(path, path_len).UTF8String, text_of(reason, reason_len).UTF8String, (uintptr_t)&o, opened);
    dispatch_semaphore_wait(o.done, DISPATCH_TIME_FOREVER);
    if (o.status != 0) return -(int64_t)o.status;
    return o.len ? (int64_t)o.len : -3;
}

int32_t inkan_mac_forget(const uint8_t *path, uint64_t len) { return inkan_enclave_forget(text_of(path, len).UTF8String); }
