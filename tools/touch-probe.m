// SPDX-License-Identifier: GPL-2.0-only
// In an Aqua session: clang -fobjc-arc -framework AppKit -framework CoreGraphics
//   touch-probe.m -o touch-probe && ./touch-probe [seconds]
// Touch the labeled target on each intended panel. The display ID and bounds in
// TARGET link each receipt to an actual window. Use a separate stroke per panel.
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#include <errno.h>

@interface TouchView : NSView <NSGestureRecognizerDelegate>
@property CGDirectDisplayID displayID;
@property NSUInteger nextContact, peakDirect, peakIndirect, began, ended, cancelled, orphan, gestures;
@property(strong) NSMutableDictionary<id<NSCopying>, NSNumber *> *contacts;
@end

static const char *phaseName(NSTouchPhase phase) {
    switch (phase) {
    case NSTouchPhaseBegan: return "began";
    case NSTouchPhaseMoved: return "moved";
    case NSTouchPhaseStationary: return "stationary";
    case NSTouchPhaseEnded: return "ended";
    case NSTouchPhaseCancelled: return "cancelled";
    default: return "unknown";
    }
}

@implementation TouchView
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.allowedTouchTypes = NSTouchTypeMaskDirect | NSTouchTypeMaskIndirect;
        self.wantsRestingTouches = YES;
        self.contacts = [NSMutableDictionary dictionary];
        NSMagnificationGestureRecognizer *pinch = [[NSMagnificationGestureRecognizer alloc]
            initWithTarget:self action:@selector(directPinch:)];
        pinch.delegate = self;
        pinch.allowedTouchTypes = NSTouchTypeMaskDirect;
        [self addGestureRecognizer:pinch];
        NSClickGestureRecognizer *tap = [[NSClickGestureRecognizer alloc]
            initWithTarget:self action:@selector(directTap:)];
        tap.delegate = self;
        tap.allowedTouchTypes = NSTouchTypeMaskDirect;
        [self addGestureRecognizer:tap];
    }
    return self;
}
- (BOOL)gestureRecognizer:(NSGestureRecognizer *)gr shouldReceiveTouch:(NSTouch *)touch {
    printf("TOUCH_DELEGATE display=%u type=%ld recognizer=%s\n", self.displayID,
           (long)touch.type, NSStringFromClass(gr.class).UTF8String);
    return YES;
}
- (void)mouseDown:(NSEvent *)e {
    printf("TOUCH_MOUSE display=%u event=%ld\n",self.displayID,(long)e.type);
}
- (void)directPinch:(NSMagnificationGestureRecognizer *)pinch {
    self.gestures++;
    NSPoint center = [pinch locationInView:self];
    printf("TOUCH_RECOGNIZER display=%u kind=pinch state=%ld scale=%.4f x=%.1f y=%.1f\n",
           self.displayID,(long)pinch.state,pinch.magnification,center.x,center.y);
}
- (void)directTap:(NSClickGestureRecognizer *)tap {
    self.gestures++;
    NSPoint center = [tap locationInView:self];
    printf("TOUCH_RECOGNIZER display=%u kind=tap state=%ld x=%.1f y=%.1f\n",
           self.displayID,(long)tap.state,center.x,center.y);
}
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { (void)event; return YES; }
- (void)drawRect:(NSRect)rect {
    (void)rect;
    [NSColor.windowBackgroundColor setFill];
    NSRectFill(self.bounds);
    NSString *label = [NSString stringWithFormat:@"Touch here · display %u", self.displayID];
    NSDictionary *attrs = @{NSFontAttributeName:[NSFont systemFontOfSize:20],
                             NSForegroundColorAttributeName:NSColor.labelColor};
    NSSize size = [label sizeWithAttributes:attrs];
    [label drawAtPoint:NSMakePoint(NSMidX(self.bounds)-size.width/2,
                                   NSMidY(self.bounds)-size.height/2) withAttributes:attrs];
}
- (void)recordTouches:(NSEvent *)event phase:(NSTouchPhase)phase {
    NSSet<NSTouch *> *touching = [event touchesMatchingPhase:NSTouchPhaseTouching inView:self];
    NSUInteger direct = 0;
    for (NSTouch *t in touching) if (t.type == NSTouchTypeDirect) direct++;
    NSUInteger indirect = touching.count-direct;
    self.peakDirect = MAX(self.peakDirect, direct);
    self.peakIndirect = MAX(self.peakIndirect, indirect);
    for (NSTouch *t in [event touchesMatchingPhase:phase inView:self]) {
        NSNumber *contact = self.contacts[t.identity];
        if (!contact) {
            contact = @(++self.nextContact);
            self.contacts[t.identity] = contact;
            if (t.phase != NSTouchPhaseBegan) self.orphan++;
        }
        printf("TOUCH_CONTACT display=%u t=%.6f id=%lu type=%s phase=%s direct=%lu indirect=%lu",
               self.displayID,event.timestamp,contact.unsignedLongValue,
               t.type==NSTouchTypeDirect ? "direct":"indirect",phaseName(t.phase),
               (unsigned long)direct,(unsigned long)indirect);
        if (t.type == NSTouchTypeDirect) {
            NSPoint p = [t locationInView:self];
            printf(" view_x=%.2f view_y=%.2f", p.x,p.y);
        } else {
            NSPoint p=t.normalizedPosition;
            printf(" norm_x=%.4f norm_y=%.4f", p.x,p.y);
        }
        putchar('\n');
        if (t.phase == NSTouchPhaseBegan) self.began++;
        if (t.phase == NSTouchPhaseEnded || t.phase == NSTouchPhaseCancelled) {
            if (t.phase == NSTouchPhaseEnded) self.ended++;
            else self.cancelled++;
            [self.contacts removeObjectForKey:t.identity];
        }
    }
}
- (void)touchesBeganWithEvent:(NSEvent *)e { [self recordTouches:e phase:NSTouchPhaseBegan]; }
- (void)touchesMovedWithEvent:(NSEvent *)e { [self recordTouches:e phase:NSTouchPhaseMoved]; }
- (void)touchesEndedWithEvent:(NSEvent *)e { [self recordTouches:e phase:NSTouchPhaseEnded]; }
- (void)touchesCancelledWithEvent:(NSEvent *)e { [self recordTouches:e phase:NSTouchPhaseCancelled]; }
- (void)gesture:(NSEvent *)e kind:(const char *)kind x:(double)x y:(double)y {
    self.gestures++;
    printf("TOUCH_GESTURE display=%u t=%.6f kind=%s phase=%lu x=%.4f y=%.4f\n",
           self.displayID,e.timestamp,kind,(unsigned long)e.phase,x,y);
}
- (void)magnifyWithEvent:(NSEvent *)e { [self gesture:e kind:"magnify" x:e.magnification y:0]; }
- (void)rotateWithEvent:(NSEvent *)e { [self gesture:e kind:"rotate" x:e.rotation y:0]; }
- (void)swipeWithEvent:(NSEvent *)e { [self gesture:e kind:"swipe" x:e.deltaX y:e.deltaY]; }
- (void)scrollWheel:(NSEvent *)e {
    // Wheel delivery alone cannot identify its physical source.
    printf("TOUCH_SCROLL display=%u t=%.6f phase=%lu momentum=%lu precise=%d dx=%.3f dy=%.3f\n",
           self.displayID,e.timestamp,(unsigned long)e.phase,(unsigned long)e.momentumPhase,
           e.hasPreciseScrollingDeltas,e.scrollingDeltaX,e.scrollingDeltaY);
}
@end

int main(int argc, char **argv) {
    char *end=NULL;
    errno=0;
    long seconds=argc>1 ? strtol(argv[1],&end,10) : 30;
    if (argc>2 || (argc==2 && (errno || !*argv[1] || *end)) || seconds<1 || seconds>120) {
        fprintf(stderr,"usage: touch-probe [1..120 seconds]\n");
        return 2;
    }
    @autoreleasepool {
        setvbuf(stdout,NULL,_IOLBF,0);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        NSMutableArray<NSWindow *> *windows=[NSMutableArray array];
        for (NSScreen *screen in NSScreen.screens) {
            NSRect box=NSInsetRect(screen.visibleFrame,NSWidth(screen.visibleFrame)*.09,
                                   NSHeight(screen.visibleFrame)*.09);
            NSWindow *window=[[NSWindow alloc] initWithContentRect:box styleMask:NSWindowStyleMaskBorderless
                                                          backing:NSBackingStoreBuffered defer:NO];
            TouchView *v=[[TouchView alloc] initWithFrame:NSMakeRect(0,0,box.size.width,box.size.height)];
            v.displayID=[screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
            window.contentView=v;
            [window makeFirstResponder:v];
            window.level=NSFloatingWindowLevel;
            [window orderFrontRegardless];
            [window displayIfNeeded];
            if (!window.visible || window.screen!=screen) {
                fprintf(stderr,"could not place test target on display %u\n",v.displayID);
                return 1;
            }
            [windows addObject:window];
            if (@available(macOS 27.0, *)) {
                CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(v.displayID);
                NSString *name = uuid ? CFBridgingRelease(CFUUIDCreateString(NULL,uuid)) : @"unknown";
                if (uuid) CFRelease(uuid);
                printf("TOUCH_CAP display=%u uuid=%s multitouch=%d\n", v.displayID, name.UTF8String,
                       !!(screen.touchCapabilities & NSScreenTouchCapabilitiesMultiTouch));
            }
            CGRect b=CGDisplayBounds(v.displayID);
            printf("TOUCH_TARGET display=%u primary=%d cg_bounds=%.0f,%.0f,%.0f,%.0f scale=%.0f\n",
                   v.displayID,v.displayID==CGMainDisplayID(),b.origin.x,b.origin.y,
                   b.size.width,b.size.height,screen.backingScaleFactor);
        }
        if (!windows.count) return 1;
        printf("TOUCH_READY displays=%lu seconds=%ld\n",(unsigned long)windows.count,seconds);
        double until=NSProcessInfo.processInfo.systemUptime+seconds;
        while (NSProcessInfo.processInfo.systemUptime<until) { @autoreleasepool {
            NSEvent *e=[NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:.05]
                                             inMode:NSDefaultRunLoopMode dequeue:YES];
            if (e) [NSApp sendEvent:e];
            [NSApp updateWindows];
        }}
        for (NSWindow *window in windows) {
            TouchView *v=(TouchView *)window.contentView;
            printf("TOUCH_RESULT display=%u peak_direct=%lu peak_indirect=%lu began=%lu ended=%lu cancelled=%lu pending=%lu orphan=%lu gestures=%lu\n",
                   v.displayID,(unsigned long)v.peakDirect,(unsigned long)v.peakIndirect,
                   (unsigned long)v.began,(unsigned long)v.ended,(unsigned long)v.cancelled,
                   (unsigned long)v.contacts.count,(unsigned long)v.orphan,(unsigned long)v.gestures);
            [window orderOut:nil];
        }
    }
    return 0;
}
