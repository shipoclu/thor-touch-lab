// SPDX-License-Identifier: BSD-2-Clause-Patent
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/hid/IOHIDManager.h>
#import "TouchReport.h"
#import "TouchState.h"
#include <math.h>

static NSColor *RGB(NSUInteger hex) {
    return [NSColor colorWithSRGBRed:((hex >> 16) & 255) / 255.0
                               green:((hex >> 8) & 255) / 255.0
                                blue:(hex & 255) / 255.0 alpha:1];
}

static void DrawLabel(NSString *label, NSPoint anchor, NSFont *font, NSColor *color,
                      CGFloat alignment) {
    NSDictionary *attributes = @{NSFontAttributeName: font, NSForegroundColorAttributeName: color};
    NSSize size = [label sizeWithAttributes:attributes];
    [label drawAtPoint:NSMakePoint(anchor.x - size.width * alignment, anchor.y - size.height / 2)
        withAttributes:attributes];
}

static CGDirectDisplayID DisplayID(NSScreen *screen) {
    return [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
}

@interface TouchCanvas : NSView
@property(nonatomic, copy) NSString *inputStatus;
- (instancetype)initWithFrame:(NSRect)frame hidMode:(BOOL)hidMode;
- (NSUInteger)applyAppKitTouches:(NSEvent *)event;
- (void)applyHIDReport:(const TouchReport *)report screen:(NSScreen *)screen
                 panel:(const char *)panel logReceipt:(BOOL)logReceipt;
- (void)clearTouches;
- (IBAction)resetTouchLab:(id)sender;
@end

@interface DirectTouchRecognizer : NSGestureRecognizer
@end

@implementation DirectTouchRecognizer
- (void)applyTouches:(NSEvent *)event {
    TouchCanvas *canvas = (TouchCanvas *)self.view;
    NSUInteger count = [canvas applyAppKitTouches:event];
    if (count) {
        self.state = self.state == NSGestureRecognizerStatePossible ? NSGestureRecognizerStateBegan
                                                                  : NSGestureRecognizerStateChanged;
    } else if (self.state == NSGestureRecognizerStateBegan || self.state == NSGestureRecognizerStateChanged) {
        self.state = NSGestureRecognizerStateEnded;
    }
}

- (void)touchesBeganWithEvent:(NSEvent *)event { [super touchesBeganWithEvent:event]; [self applyTouches:event]; }
- (void)touchesMovedWithEvent:(NSEvent *)event { [super touchesMovedWithEvent:event]; [self applyTouches:event]; }
- (void)touchesEndedWithEvent:(NSEvent *)event { [super touchesEndedWithEvent:event]; [self applyTouches:event]; }
- (void)touchesCancelledWithEvent:(NSEvent *)event { [super touchesCancelledWithEvent:event]; [self applyTouches:event]; }

- (void)reset {
    [super reset];
    [(TouchCanvas *)self.view clearTouches];
}
@end

@implementation TouchCanvas {
    TouchState *_state;
    NSArray<NSColor *> *_contactColors;
    BOOL _hidMode;
    NSUInteger _sourceFrames, _peakContacts, _sequenceFrames, _sequencePeak;
}

- (instancetype)initWithFrame:(NSRect)frame hidMode:(BOOL)hidMode {
    self = [super initWithFrame:frame];
    if (self) {
        _hidMode = hidMode;
        if (hidMode) {
            _inputStatus = @"Looking for Thor digitizer";
        } else {
            self.allowedTouchTypes = NSTouchTypeMaskDirect;
            self.wantsRestingTouches = YES;
            DirectTouchRecognizer *recognizer = [[DirectTouchRecognizer alloc] initWithTarget:nil action:NULL];
            recognizer.allowedTouchTypes = NSTouchTypeMaskDirect;
            [self addGestureRecognizer:recognizer];
        }
        self.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        _state = [[TouchState alloc] initWithCenter:NSMakePoint(NSMidX(self.bounds), NSMidY(self.bounds))];
        _contactColors = @[RGB(0x82f5bd), RGB(0x8ee1ff), RGB(0xffbe79), RGB(0xe8a9ff),
                           RGB(0xff9dad), RGB(0xdee987), RGB(0xb7b3ff), RGB(0x63edeb)];
    }
    return self;
}

- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { (void)event; return YES; }

- (void)setFrameSize:(NSSize)size {
    NSSize old = self.bounds.size;
    [super setFrameSize:size];
    NSSize current = self.bounds.size;
    [_state moveCanvasBy:NSMakeSize((current.width - old.width) / 2, (current.height - old.height) / 2)];
    self.needsDisplay = YES;
}

- (void)setInputStatus:(NSString *)inputStatus {
    if ([_inputStatus isEqualToString:inputStatus]) return;
    _inputStatus = [inputStatus copy];
    self.needsDisplay = YES;
}

- (NSUInteger)finishTouchFrame {
    [_state updateGesture];
    NSUInteger count = _state.contacts.count;
    _peakContacts = MAX(_peakContacts, count);
    ++_sourceFrames;
    self.needsDisplay = YES;
    return count;
}

- (NSUInteger)applyAppKitTouches:(NSEvent *)event {
    BOOL observedDirect = NO;
    for (NSTouch *touch in [event touchesMatchingPhase:NSTouchPhaseAny inView:self]) {
        if (touch.type != NSTouchTypeDirect) continue;
        observedDirect = YES;
        if (touch.phase & (NSTouchPhaseEnded | NSTouchPhaseCancelled)) {
            [_state removeContact:touch.identity];
        } else if (touch.phase & NSTouchPhaseTouching) {
            [_state updateContact:touch.identity position:[touch locationInView:self]];
        }
    }
    return observedDirect ? [self finishTouchFrame] : _state.contacts.count;
}

- (void)applyHIDReport:(const TouchReport *)report screen:(NSScreen *)screen
                 panel:(const char *)panel logReceipt:(BOOL)logReceipt {
    NSRect frame = screen.frame;
    CGFloat pixel = 1 / screen.backingScaleFactor;
    for (size_t i = 0; i < report->slotCount; ++i) {
        NSNumber *slot = @(i + 1);
        const TouchReportSlot *contact = &report->slots[i];
        if (!contact->active) {
            [_state removeContact:slot];
            continue;
        }
        // HID is top-left based, while AppKit screen coordinates start at the bottom left.
        NSPoint atScreen = NSMakePoint(NSMinX(frame) + (NSWidth(frame) - pixel) * contact->x / ThorTouchAxisMax,
                                       NSMaxY(frame) - pixel - (NSHeight(frame) - pixel) * contact->y / ThorTouchAxisMax);
        NSPoint atWindow = [self.window convertPointFromScreen:atScreen];
        [_state updateContact:slot position:[self convertPoint:atWindow fromView:nil]];
    }
    NSUInteger count = [self finishTouchFrame];
    if (count) {
        ++_sequenceFrames;
        _sequencePeak = MAX(_sequencePeak, count);
    } else if (_sequenceFrames) {
        if (logReceipt) {
            TouchPose pose = _state.pose;
            printf("THOR_TOUCH_LAB source=hid panel=%s display=%u reports=%lu peak=%lu active=0 scale=%.6f angle_deg=%.6f\n",
                   panel, DisplayID(screen), (unsigned long)(_sequenceFrames + 1), (unsigned long)_sequencePeak,
                   pose.scale, pose.angle * 180 / M_PI);
            fflush(stdout);
        }
        _sequenceFrames = 0;
        _sequencePeak = 0;
    }
}

- (void)clearTouches {
    [_state clearContacts];
    _sequenceFrames = 0;
    _sequencePeak = 0;
    self.needsDisplay = YES;
}

- (IBAction)resetTouchLab:(id)sender {
    (void)sender;
    [_state resetPoseAtCenter:NSMakePoint(NSMidX(self.bounds), NSMidY(self.bounds))];
    self.needsDisplay = YES;
}

- (void)drawGraphic:(TouchPose)pose {
    CGFloat dimension = MIN(NSWidth(self.bounds), NSHeight(self.bounds));
    CGFloat unit = MIN(1.6, dimension / 420.0) * pose.scale;
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform translateXBy:pose.center.x yBy:pose.center.y];
    [transform rotateByRadians:pose.angle];
    [transform scaleBy:unit];
    [transform concat];

    NSBezierPath *card = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(-128, -98, 256, 196)
                                                       xRadius:20 yRadius:20];
    [RGB(0x172637) setFill];
    [card fill];
    [RGB(0x3b546b) setStroke];
    card.lineWidth = 1.5;
    [card stroke];

    NSBezierPath *grid = [NSBezierPath bezierPath];
    for (NSInteger x = -100; x <= 100; x += 20) {
        [grid moveToPoint:NSMakePoint(x, -70)];
        [grid lineToPoint:NSMakePoint(x, 70)];
    }
    for (NSInteger y = -60; y <= 60; y += 20) {
        [grid moveToPoint:NSMakePoint(-110, y)];
        [grid lineToPoint:NSMakePoint(110, y)];
    }
    [RGB(0x294159) setStroke];
    grid.lineWidth = 0.75;
    [grid stroke];

    NSBezierPath *track = [NSBezierPath bezierPath];
    [track moveToPoint:NSMakePoint(-88, -35)];
    [track curveToPoint:NSMakePoint(32, 13) controlPoint1:NSMakePoint(-42, -69)
                                                  controlPoint2:NSMakePoint(-46, 43)];
    [track curveToPoint:NSMakePoint(80, 46) controlPoint1:NSMakePoint(57, 4)
                                                 controlPoint2:NSMakePoint(71, 16)];
    [RGB(0x82f5bd) setStroke];
    track.lineWidth = 6;
    track.lineCapStyle = NSLineCapStyleRound;
    [track stroke];

    [RGB(0x8ee1ff) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(-99, -46, 22, 22)] fill];
    [RGB(0xffbe79) setFill];
    NSBezierPath *arrow = [NSBezierPath bezierPath];
    [arrow moveToPoint:NSMakePoint(87, 63)];
    [arrow lineToPoint:NSMakePoint(88, 36)];
    [arrow lineToPoint:NSMakePoint(66, 47)];
    [arrow closePath];
    [arrow fill];
    [NSGraphicsContext restoreGraphicsState];
}

- (void)drawContact:(LabContact *)contact {
    NSPoint point = contact.position;
    NSColor *color = _contactColors[(contact.number - 1) % _contactColors.count];
    CGFloat radius = 25;
    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:
        NSMakeRect(point.x - radius, point.y - radius, 2 * radius, 2 * radius)];
    [RGB(0x0b141e) setFill];
    [ring fill];
    [RGB(0x0b141e) setStroke];
    ring.lineWidth = 7;
    [ring stroke];
    [color setStroke];
    ring.lineWidth = 3;
    [ring stroke];
    DrawLabel([NSString stringWithFormat:@"%lu", (unsigned long)contact.number], point,
              [NSFont monospacedDigitSystemFontOfSize:18 weight:NSFontWeightSemibold], color, 0.5);
}

- (void)drawRect:(NSRect)dirtyRect {
    [RGB(0x0b141e) setFill];
    NSRectFill(dirtyRect);
    TouchPose pose = _state.pose;
    NSArray<LabContact *> *contacts = _state.contacts;
    [self drawGraphic:pose];

    CGFloat top = NSMaxY(self.bounds);
    NSColor *muted = RGB(0x9bb2c9);
    DrawLabel(_hidMode ? @"HID diagnostic" : @"AppKit direct touch", NSMakePoint(24, top - 30),
              [NSFont systemFontOfSize:22 weight:NSFontWeightSemibold], RGB(0xf1f7ff), 0);
    NSString *count = [NSString stringWithFormat:@"%lu active", (unsigned long)contacts.count];
    DrawLabel(count, NSMakePoint(NSMaxX(self.bounds) - 24, top - 30),
              [NSFont monospacedDigitSystemFontOfSize:16 weight:NSFontWeightSemibold],
              contacts.count ? RGB(0x82f5bd) : muted, 1);

    NSString *summary = [NSString stringWithFormat:@"%lu peak  ·  %lu %@", (unsigned long)_peakContacts,
                         (unsigned long)_sourceFrames, _hidMode ? @"HID reports" : @"AppKit events"];
    DrawLabel(summary, NSMakePoint(24, top - 56), [NSFont monospacedDigitSystemFontOfSize:12
                                                                      weight:NSFontWeightRegular], muted, 0);
    if (self.inputStatus.length && NSWidth(self.bounds) >= 390) {
        DrawLabel(self.inputStatus, NSMakePoint(NSMaxX(self.bounds) - 24, top - 56),
                  [NSFont systemFontOfSize:12], muted, 1);
    }

    NSString *instructions = @"Pinch or twist with two fingers  ·  ⌘R to reset";
    DrawLabel(instructions, NSMakePoint(24, 30), [NSFont systemFontOfSize:13], muted, 0);
    NSString *readout = [NSString stringWithFormat:@"%.2f×   %+.0f°", pose.scale, pose.angle * 180 / M_PI];
    CGFloat readoutY = NSWidth(self.bounds) < 460 ? 55 : 30;
    DrawLabel(readout, NSMakePoint(NSMaxX(self.bounds) - 24, readoutY),
              [NSFont monospacedDigitSystemFontOfSize:14 weight:NSFontWeightMedium], muted, 1);
    for (LabContact *contact in contacts) [self drawContact:contact];
}

@end

static unsigned GuestDisplayHeads(void) {
    io_iterator_t iterator;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleParavirtDisplay"), &iterator))
        return 0;
    unsigned heads = 0;
    io_service_t service;
    while ((service = IOIteratorNext(iterator))) {
        NSNumber *head = CFBridgingRelease(IORegistryEntryCreateCFProperty(service, CFSTR("XNULINUXDisplayHead"),
                                                                         NULL, 0));
        if ([head isKindOfClass:NSNumber.class] && head.unsignedIntegerValue < ThorTouchHeadCount)
            heads |= 1u << head.unsignedIntegerValue;
        IOObjectRelease(service);
    }
    IOObjectRelease(iterator);
    return heads;
}

static NSInteger ThorDisplayHead(NSScreen *screen, unsigned guestHeads) {
    CGDirectDisplayID display = DisplayID(screen);
    if (CGDisplayIsInMirrorSet(display)) return NSNotFound;
    CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(display);
    NSString *name = uuid ? CFBridgingRelease(CFUUIDCreateString(NULL, uuid)) : nil;
    if (uuid) CFRelease(uuid);
    NSArray<NSString *> *names = @[@"44726F69-6456-4D00-0000-000000000001", @"44726F69-6456-4D00-0000-000000000002"];
    if (name) {
        NSUInteger head = [names indexOfObject:name.uppercaseString];
        if (head != NSNotFound) return head;
    }
    if (!guestHeads) return NSNotFound;

    // Some WindowServer versions derive a different UUID. Match the native pixel mode
    // only when the corresponding guest display service exists.
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display);
    if (!mode) return NSNotFound;
    size_t width = CGDisplayModeGetPixelWidth(mode), height = CGDisplayModeGetPixelHeight(mode);
    CGDisplayModeRelease(mode);
    if (height != 1080) return NSNotFound;
    if ((guestHeads & 1u) && width == 1920) return 0;
    if ((guestHeads & 2u) && width == 1240) return 1;
    return NSNotFound;
}

typedef struct {
    IOHIDDeviceRef device;
    void *lab;
    NSUInteger head;
    uint8_t buffer[128];
    NSUInteger accepted, rejected;
    unsigned active;
} HIDPanel;

static const char *PanelName(NSUInteger head) { return head == 0 ? "upper" : "lower"; }

@interface TouchLab : NSObject <NSApplicationDelegate, NSWindowDelegate>
- (instancetype)initWithHIDMode:(BOOL)hidMode logReceipt:(BOOL)logReceipt;
- (void)deviceConnected:(IOHIDDeviceRef)device result:(IOReturn)result;
- (void)deviceRemoved:(IOHIDDeviceRef)device;
- (void)receiveHIDReport:(const uint8_t *)bytes length:(CFIndex)length panel:(HIDPanel *)panel
                result:(IOReturn)result type:(IOHIDReportType)type reportID:(uint32_t)reportID;
@end

static void DeviceConnected(void *context, IOReturn result, void *sender, IOHIDDeviceRef device) {
    (void)sender;
    [(__bridge TouchLab *)context deviceConnected:device result:result];
}

static void DeviceRemoved(void *context, IOReturn result, void *sender, IOHIDDeviceRef device) {
    (void)result;
    (void)sender;
    [(__bridge TouchLab *)context deviceRemoved:device];
}

static void InputReport(void *context, IOReturn result, void *sender, IOHIDReportType type,
                        uint32_t reportID, uint8_t *bytes, CFIndex length) {
    (void)sender;
    HIDPanel *panel = context;
    [(__bridge TouchLab *)panel->lab receiveHIDReport:bytes length:length panel:panel
                                               result:result type:type reportID:reportID];
}

@implementation TouchLab {
    NSMutableArray<NSWindow *> *_windows;
    BOOL _hidMode, _logReceipt;
    IOHIDManagerRef _manager;
    NSString *_hidError;
    HIDPanel _panels[ThorTouchHeadCount];
    CGDirectDisplayID _displays[ThorTouchHeadCount];
}

- (instancetype)initWithHIDMode:(BOOL)hidMode logReceipt:(BOOL)logReceipt {
    self = [super init];
    if (self) {
        _hidMode = hidMode;
        _logReceipt = logReceipt;
    }
    return self;
}

- (void)refreshDisplayMap {
    unsigned guestHeads = GuestDisplayHeads();
    unsigned seen = 0;
    memset(_displays, 0, sizeof(_displays));
    for (NSScreen *screen in NSScreen.screens) {
        NSInteger head = ThorDisplayHead(screen, guestHeads);
        if (head == NSNotFound) continue;
        unsigned bit = 1u << head;
        _displays[head] = (seen & bit) ? kCGNullDirectDisplay : DisplayID(screen);
        seen |= bit;
    }
    if (_logReceipt) {
        printf("THOR_TOUCH_LAB_MAP upper=%u lower=%u guest_heads=0x%x\n", _displays[0], _displays[1], guestHeads);
        for (NSScreen *screen in NSScreen.screens) {
            NSRect frame = screen.frame;
            printf("THOR_TOUCH_LAB_SCREEN display=%u frame=%.1f,%.1f,%.1f,%.1f backing=%.1f\n",
                   DisplayID(screen), NSMinX(frame), NSMinY(frame), NSWidth(frame), NSHeight(frame), screen.backingScaleFactor);
        }
    }
}

- (NSInteger)headForWindow:(NSWindow *)window {
    CGDirectDisplayID ID = DisplayID(window.screen);
    for (NSInteger head = 0; ID && head < ThorTouchHeadCount; ++head) {
        if (_displays[head] == ID) return head;
    }
    return NSNotFound;
}

- (void)refreshHIDStatus {
    if (!_hidMode) return;
    for (NSWindow *window in _windows) {
        NSInteger head = [self headForWindow:window];
        TouchCanvas *canvas = (TouchCanvas *)window.contentView;
        if (_hidError) canvas.inputStatus = _hidError;
        else if (head == NSNotFound) canvas.inputStatus = @"No mapped Thor display";
        else if (!_panels[head].device) canvas.inputStatus = head == 0 ? @"Waiting for upper digitizer" : @"Waiting for lower digitizer";
        else canvas.inputStatus = head == 0 ? @"Upper digitizer connected" : @"Lower digitizer connected";
    }
}

- (void)startHID {
    _manager = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    if (!_manager) {
        _hidError = @"Could not initialize HID";
        if (_logReceipt) puts("THOR_TOUCH_LAB_OPEN status=create_failed");
        return;
    }
    NSArray *matches = @[@{@kIOHIDVendorIDKey: @(ThorTouchVendor), @kIOHIDProductIDKey: @(ThorTouchUpper)},
                         @{@kIOHIDVendorIDKey: @(ThorTouchVendor), @kIOHIDProductIDKey: @(ThorTouchLower)}];
    IOHIDManagerSetDeviceMatchingMultiple(_manager, (__bridge CFArrayRef)matches);
    void *context = (__bridge void *)self;
    IOHIDManagerRegisterDeviceMatchingCallback(_manager, DeviceConnected, context);
    IOHIDManagerRegisterDeviceRemovalCallback(_manager, DeviceRemoved, context);
    // AppKit enters event tracking during a drag. Keep digitizer reports flowing there.
    IOHIDManagerScheduleWithRunLoop(_manager, CFRunLoopGetMain(), kCFRunLoopCommonModes);
    IOReturn result = IOHIDManagerOpen(_manager, kIOHIDOptionsTypeNone);
    if (_logReceipt) printf("THOR_TOUCH_LAB_OPEN rc=0x%08x\n", (unsigned)result);
    if (result != kIOReturnSuccess) {
        _hidError = [NSString stringWithFormat:@"HID open failed (0x%08x)", (unsigned)result];
        IOHIDManagerUnscheduleFromRunLoop(_manager, CFRunLoopGetMain(), kCFRunLoopCommonModes);
        CFRelease(_manager);
        _manager = NULL;
    }
}

- (void)deviceConnected:(IOHIDDeviceRef)device result:(IOReturn)result {
    NSNumber *product = (__bridge NSNumber *)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDProductIDKey));
    NSNumber *vendor = (__bridge NSNumber *)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDVendorIDKey));
    if (vendor.unsignedIntValue != ThorTouchVendor) return;
    NSInteger head = product.unsignedIntValue == ThorTouchUpper ? 0 : product.unsignedIntValue == ThorTouchLower ? 1 : NSNotFound;
    if (head == NSNotFound) return;
    if (_logReceipt) {
        printf("THOR_TOUCH_LAB_MATCH panel=%s product=0x%04x rc=0x%08x\n",
               PanelName(head), product.unsignedIntValue, (unsigned)result);
    }
    HIDPanel *panel = &_panels[head];
    if (result != kIOReturnSuccess || panel->device) return;
    panel->device = (IOHIDDeviceRef)CFRetain(device);
    panel->lab = (__bridge void *)self;
    panel->head = head;
    IOHIDDeviceRegisterInputReportCallback(device, panel->buffer, sizeof(panel->buffer), InputReport, panel);
    if (_logReceipt) printf("THOR_TOUCH_LAB_ATTACH panel=%s display=%u\n", PanelName(head), _displays[head]);
    [self refreshHIDStatus];
}

- (void)detachPanel:(HIDPanel *)panel {
    if (panel->device) {
        IOHIDDeviceRegisterInputReportCallback(panel->device, panel->buffer, sizeof(panel->buffer), NULL, NULL);
        CFRelease(panel->device);
        panel->device = NULL;
    }
}

- (void)deviceRemoved:(IOHIDDeviceRef)device {
    for (NSUInteger head = 0; head < ThorTouchHeadCount; ++head) {
        HIDPanel *panel = &_panels[head];
        if (panel->device != device) continue;
        [self detachPanel:panel];
        for (NSWindow *window in _windows) {
            if ([self headForWindow:window] == (NSInteger)head) [(TouchCanvas *)window.contentView clearTouches];
        }
        if (_logReceipt) printf("THOR_TOUCH_LAB_DETACH panel=%s\n", PanelName(head));
        [self refreshHIDStatus];
        return;
    }
}

- (void)receiveHIDReport:(const uint8_t *)bytes length:(CFIndex)length panel:(HIDPanel *)panel
                result:(IOReturn)result type:(IOHIDReportType)type reportID:(uint32_t)reportID {
    if (!panel->device) return;
    NSUInteger head = panel->head;
    TouchReport report;
    if (result != kIOReturnSuccess || type != kIOHIDReportTypeInput || reportID != 1 || length <= 0 ||
        !DecodeTouchReport(head == 0 ? ThorTouchUpper : ThorTouchLower, bytes, (size_t)length, &report)) {
        NSUInteger rejected = ++panel->rejected;
        if (_logReceipt && !(rejected & (rejected - 1))) {
            printf("THOR_TOUCH_LAB_REPORT panel=%s status=rejected accepted=%lu rejected=%lu active=%u rc=0x%08x id=%u bytes=%ld\n",
                   PanelName(head), (unsigned long)panel->accepted, (unsigned long)rejected, panel->active,
                   (unsigned)result, reportID, (long)length);
        }
        return;
    }

    const char *delivery = !NSApp.active ? "background" : !_displays[head] ? "unmapped" : "no_window";
    if (NSApp.active && _displays[head]) {
        for (NSWindow *window in _windows) {
            if (window.visible && !window.miniaturized && [self headForWindow:window] == (NSInteger)head) {
                [(TouchCanvas *)window.contentView applyHIDReport:&report screen:window.screen
                                                           panel:PanelName(head) logReceipt:_logReceipt];
                delivery = "canvas";
                break;
            }
        }
    }
    unsigned active = bytes[length - 1];
    NSUInteger accepted = ++panel->accepted;
    if (_logReceipt && (accepted == 1 || active != panel->active || accepted % 64 == 0)) {
        printf("THOR_TOUCH_LAB_REPORT panel=%s status=accepted delivery=%s display=%u accepted=%lu rejected=%lu active=%u\n",
               PanelName(head), delivery, _displays[head], (unsigned long)accepted, (unsigned long)panel->rejected, active);
    }
    panel->active = active;
}

- (void)updateTitle:(NSWindow *)window {
    CGDirectDisplayID display = DisplayID(window.screen);
    window.title = display ? [NSString stringWithFormat:@"Thor Touch Lab — Display %u", display]
                           : @"Thor Touch Lab";
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    _windows = [NSMutableArray array];
    NSScreen *main = NSScreen.screens.firstObject;
    NSWindow *keyWindow = nil;
    for (NSScreen *screen in NSScreen.screens) {
        NSRect available = screen.visibleFrame;
        NSRect frame = NSInsetRect(available, NSWidth(available) * 0.10, NSHeight(available) * 0.10);
        NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                  NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
        NSWindow *window = [[NSWindow alloc] initWithContentRect:[NSWindow contentRectForFrameRect:frame
                                                                                       styleMask:style]
                                                      styleMask:style backing:NSBackingStoreBuffered defer:NO screen:screen];
        TouchCanvas *canvas = [[TouchCanvas alloc] initWithFrame:NSMakeRect(0, 0, 1, 1) hidMode:_hidMode];
        window.contentView = canvas;
        window.releasedWhenClosed = NO;
        window.minSize = NSMakeSize(300, 220);
        window.delegate = self;
        [window makeFirstResponder:canvas];
        [_windows addObject:window];
        // Apply the global desktop frame after replacing the initial content view.
        window.restorable = NO;
        [window setFrame:frame display:NO];
        [window orderFront:nil];
        if (_logReceipt) {
            dispatch_async(dispatch_get_main_queue(), ^{
                NSRect actual = window.frame;
                printf("THOR_TOUCH_LAB_PLACEMENT target=%u actual=%u center_error=%.1f,%.1f size=%.0fx%.0f\n",
                       DisplayID(screen), DisplayID(window.screen),
                       NSMidX(actual) - NSMidX(screen.visibleFrame), NSMidY(actual) - NSMidY(screen.visibleFrame),
                       NSWidth(actual), NSHeight(actual));
            });
        }
        [self updateTitle:window];
        if (screen == main) keyWindow = window;
    }
    [keyWindow makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    if (_hidMode) {
        [self refreshDisplayMap];
        [self startHID];
        [self refreshHIDStatus];
    }
}

- (void)applicationDidResignActive:(NSNotification *)notification {
    (void)notification;
    for (NSWindow *window in _windows) [(TouchCanvas *)window.contentView clearTouches];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)application {
    (void)application;
    return YES;
}

- (void)windowWillMiniaturize:(NSNotification *)notification {
    NSWindow *window = notification.object;
    [(TouchCanvas *)window.contentView clearTouches];
}

- (void)windowWillClose:(NSNotification *)notification {
    NSWindow *window = notification.object;
    [(TouchCanvas *)window.contentView clearTouches];
    [_windows removeObjectIdenticalTo:window];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    for (NSUInteger head = 0; head < ThorTouchHeadCount; ++head) [self detachPanel:&_panels[head]];
    if (_manager) {
        IOHIDManagerUnscheduleFromRunLoop(_manager, CFRunLoopGetMain(), kCFRunLoopCommonModes);
        IOHIDManagerClose(_manager, kIOHIDOptionsTypeNone);
        CFRelease(_manager);
        _manager = NULL;
    }
}

- (void)applicationDidChangeScreenParameters:(NSNotification *)notification {
    (void)notification;
    if (!_hidMode) return;
    for (NSWindow *window in _windows) [(TouchCanvas *)window.contentView clearTouches];
    [self refreshDisplayMap];
    [self refreshHIDStatus];
}

- (void)windowDidChangeScreen:(NSNotification *)notification {
    NSWindow *window = notification.object;
    [self updateTitle:window];
    if (_hidMode) {
        [(TouchCanvas *)window.contentView clearTouches];
        [self refreshHIDStatus];
    }
}
@end

int main(int argc, const char *argv[]) {
    BOOL hidMode = NO, logReceipt = NO;
    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--hid")) hidMode = YES;
        if (!strcmp(argv[i], "--log")) logReceipt = YES;
    }
    if (hidMode && logReceipt) setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSMenu *menu = [NSMenu new];
        NSMenuItem *appItem = [menu addItemWithTitle:@"Thor Touch Lab" action:NULL keyEquivalent:@""];
        NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"Thor Touch Lab"];
        appItem.submenu = appMenu;
        [appMenu addItemWithTitle:@"Reset Graphic" action:@selector(resetTouchLab:) keyEquivalent:@"r"];
        [appMenu addItem:NSMenuItem.separatorItem];
        [appMenu addItemWithTitle:@"Quit Thor Touch Lab" action:@selector(terminate:) keyEquivalent:@"q"];
        NSApp.mainMenu = menu;
        __attribute__((objc_precise_lifetime)) TouchLab *delegate = [[TouchLab alloc] initWithHIDMode:hidMode logReceipt:logReceipt];
        NSApp.delegate = delegate;
        [NSApp run];
    }
    return 0;
}
