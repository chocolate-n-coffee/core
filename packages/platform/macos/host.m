#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import "view.h"
typedef struct { float x,y,w,h; } CNCControlRect;

@interface CNCWindow : NSWindow
@property CGFloat headerHeight;
@property(copy) NSData *headerControls;
@property BOOL trackingControl;
@property BOOL trackingHeader;
@property(strong) NSEvent *headerPress;
@end

// Keep AppKit responsible for the standard buttons, including zoom's hover menu.
static NSRect nativeButton(CNCWindow *w, NSWindowButton kind) {
    NSButton *button=[w standardWindowButton:kind];
    if (!button || button.window!=w || !button.superview || button.hiddenOrHasHiddenAncestor) return NSZeroRect;
    return NSIntersectionRect(w.contentView.bounds,[button convertRect:button.bounds toView:w.contentView]);
}

static const NSWindowButton buttons[]={NSWindowCloseButton,NSWindowMiniaturizeButton,NSWindowZoomButton};
typedef enum { SystemHit, ControlHit, DragHit } HeaderHit;

static HeaderHit headerHit(CNCWindow *w, NSPoint point) {
    if (w.headerHeight<=0) return SystemHit;
    NSPoint p=[w.contentView convertPoint:point fromView:nil];
    if (!NSPointInRect(p,w.contentView.bounds)) return SystemHit;
    for (size_t i=0;i<sizeof(buttons)/sizeof(*buttons);i++)
        if (NSPointInRect(p,nativeButton(w,buttons[i]))) return SystemHit;
    p.y=NSHeight(w.contentView.bounds)-p.y;
    if (p.y>=w.headerHeight) return SystemHit;
    const CNCControlRect *rects=w.headerControls.bytes;
    for (NSUInteger i=0;i<w.headerControls.length/sizeof(*rects);i++) {
        CNCControlRect r=rects[i];
        if (p.x>=r.x && p.x<r.x+r.w && p.y>=r.y && p.y<r.y+r.h) return ControlHit;
    }
    return DragHit;
}

static BOOL headerShouldZoom(NSInteger clicks, HeaderHit hit, NSWindowStyleMask style) {
    return clicks==2 && hit==DragHit && !(style & NSWindowStyleMaskFullScreen);
}

@implementation CNCWindow
// AppKit may coalesce a quick order-out and order-in before notifying the
// delegate. Stop scheduling immediately when the window leaves the screen.
-(void)orderWindow:(NSWindowOrderingMode)mode relativeTo:(NSInteger)other {
    BOOL wasVisible=self.visible;
    [super orderWindow:mode relativeTo:other];
    if(wasVisible==self.visible || ![self.contentView isKindOfClass:CNCView.class]) return;
    CNCView *view=(CNCView*)self.contentView;
    Input event={.kind=self.visible ? Revealed : Occluded};
    if(view.host) view.receive(view.host,&event);
}
-(void)sendEvent:(NSEvent*)event {
    if (event.type==NSEventTypeLeftMouseDown) {
        _trackingControl=_trackingHeader=NO;
        _headerPress=nil;
        if (_headerHeight>0) {
            switch (headerHit(self,event.locationInWindow)) {
                case ControlHit:
                    _trackingControl=YES;
                    [self makeKeyWindow];
                    [self.contentView mouseDown:event]; return;
                case DragHit:
                    _trackingHeader=YES;
                    _headerPress=event;
                    [self makeKeyWindow]; return;
                case SystemHit: break;
            }
        }
    } else if (event.type==NSEventTypeLeftMouseDragged || event.type==NSEventTypeLeftMouseUp) {
        BOOL released=event.type==NSEventTypeLeftMouseUp;
        if (_trackingControl) {
            _trackingControl=!released;
            if (released) [self.contentView mouseUp:event];
            else [self.contentView mouseDragged:event];
            return;
        }
        if (_trackingHeader) {
            _trackingHeader=!released;
            NSEvent *press=_headerPress;
            if (!press) return; // AppKit already took the drag.
            NSPoint start=press.locationInWindow, p=event.locationInWindow;
            BOOL moved=hypot(p.x-start.x,p.y-start.y)>=3;
            if (!released && !moved) return;
            // Clear before entering AppKit, which may run a nested event loop.
            _headerPress=nil;
            if (!released) [self performWindowDragWithEvent:press];
            else if (!moved && headerShouldZoom(press.clickCount,headerHit(self,p),self.styleMask)) [self zoom:nil];
            return;
        }
    }
    [super sendEvent:event];
}
@end

void cnc_unify(CNCWindow *w) {
    w.styleMask |= NSWindowStyleMaskFullSizeContentView;
    w.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
    w.titleVisibility=NSWindowTitleHidden;
    w.titlebarAppearsTransparent=YES;
    w.toolbarStyle=NSWindowToolbarStyleUnifiedCompact;
    w.toolbar=[[NSToolbar alloc] initWithIdentifier:@"CNCHeader"];
    w.titlebarSeparatorStyle=NSTitlebarSeparatorStyleNone;
    [w makeFirstResponder:w.contentView];
}

void cnc_title_metrics(CNCWindow *w,float *edge,float *height) {
    [w.contentView.superview layoutSubtreeIfNeeded];
    *edge=0;
    *height=MAX(0,ceil(NSHeight(w.contentView.bounds)-NSMaxY(w.contentLayoutRect)));
    for (size_t i=0;i<sizeof(buttons)/sizeof(*buttons);i++) {
        NSRect r=nativeButton(w,buttons[i]);
        if (NSIsEmptyRect(r)) continue;
        *edge=MAX(*edge,ceil(NSMaxX(r)));
        *height=MAX(*height,ceil(NSHeight(w.contentView.bounds)-NSMinY(r)));
    }
}

void cnc_title_input(CNCWindow *w,float height,const CNCControlRect *rects,NSInteger count) {
    w.headerHeight=height;
    w.headerControls=[NSData dataWithBytes:rects length:count*sizeof(*rects)];
}

@implementation CNCView
-(BOOL)acceptsFirstResponder { return YES; }
-(BOOL)send:(Input)input { return self.host && self.receive(self.host,&input); }
-(void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking=[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingActiveInKeyWindow|NSTrackingMouseMoved|NSTrackingMouseEnteredAndExited|NSTrackingInVisibleRect owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}
-(NSPoint)logical:(NSPoint)p {
    p=[self convertPoint:p fromView:nil];
    return NSMakePoint(p.x,self.bounds.size.height-p.y);
}
-(void)pointer:(NSEvent*)e kind:(int)kind {
    NSPoint p=[self logical:e.locationInWindow];
    if(kind==Down && e.buttonNumber==0 && NSPointInRect(p,_dragArea)) {
        [self.window performWindowDragWithEvent:e]; return;
    }
    Input i={.kind=kind,.x=p.x,.y=p.y,.mods=(int)(e.modifierFlags>>16)};
    if(kind==Down || kind==Up) {
        i.button=e.buttonNumber==1?3:e.buttonNumber==2?2:(int)e.buttonNumber+1;
        i.clicks=(int)e.clickCount;
    } else if(kind==Scroll) {
        double unit=e.hasPreciseScrollingDeltas?1:40;
        i.dx=e.scrollingDeltaX*unit; i.dy=-e.scrollingDeltaY*unit;
    } else if(kind==Move) { i.dx=e.deltaX; i.dy=e.deltaY; }
    [self send:i];
}
#define POINTER(method,k) -(void)method:(NSEvent*)e { [self pointer:e kind:k]; }
POINTER(mouseDown,Down) POINTER(mouseUp,Up) POINTER(rightMouseDown,Down)
POINTER(rightMouseUp,Up) POINTER(otherMouseDown,Down) POINTER(otherMouseUp,Up)
POINTER(mouseMoved,Move) POINTER(mouseDragged,Move) POINTER(rightMouseDragged,Move)
POINTER(otherMouseDragged,Move) POINTER(scrollWheel,Scroll)
POINTER(mouseEntered,Enter) POINTER(mouseExited,Leave)
-(void)key:(NSEvent*)e kind:(int)kind {
    NSString *s=e.charactersIgnoringModifiers.lowercaseString;
    Input i={.kind=kind,.key=s.length?[s characterAtIndex:0]:0,.scan=e.keyCode,
             .mods=(int)(e.modifierFlags>>16),.repeat=e.isARepeat};
    if(kind==KeyDown && _editing && self.hasMarkedText) { [self interpretKeyEvents:@[e]]; return; }
    BOOL used=[self send:i];
    if(kind==KeyDown && _editing && !used && !(e.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl)))
        [self interpretKeyEvents:@[e]];
}
-(void)keyDown:(NSEvent*)e { [self key:e kind:KeyDown]; }
-(void)keyUp:(NSEvent*)e { [self key:e kind:KeyUp]; }
-(BOOL)hasMarkedText { return _marked.length>0; }
-(NSRange)markedRange { return self.hasMarkedText?NSMakeRange(0,_marked.length):NSMakeRange(NSNotFound,0); }
-(NSRange)selectedRange { return _selection; }
-(NSArray*)validAttributesForMarkedText { return @[]; }
-(void)setMarkedText:(id)s selectedRange:(NSRange)r replacementRange:(NSRange)ignored {
    _marked=[s isKindOfClass:NSAttributedString.class]?[s string]:s;
    _selection=r;
    [self send:(Input){.kind=Editing,.text=_marked.UTF8String,.start=(int)r.location,.length=(int)r.length}];
}
-(void)unmarkText {
    if (self.hasMarkedText) [self setMarkedText:@"" selectedRange:NSMakeRange(0,0) replacementRange:self.markedRange];
}
-(void)insertText:(id)s replacementRange:(NSRange)r {
    NSString *value=[s isKindOfClass:NSAttributedString.class]?[s string]:s;
    [self unmarkText];
    if (_editing && value.length && [value characterAtIndex:0]>=32)
        [self send:(Input){.kind=Text,.text=value.UTF8String}];
}
-(void)doCommandBySelector:(SEL)selector {}
-(NSAttributedString*)attributedSubstringForProposedRange:(NSRange)r actualRange:(NSRangePointer)a { return nil; }
-(NSUInteger)characterIndexForPoint:(NSPoint)p { return NSNotFound; }
-(NSRect)firstRectForCharacterRange:(NSRange)r actualRange:(NSRangePointer)a {
    NSRect rect=_caret; rect.origin.y=self.bounds.size.height-NSMaxY(rect);
    return [self.window convertRectToScreen:[self convertRect:rect toView:nil]];
}
-(BOOL)windowShouldClose:(id)sender { [self send:(Input){.kind=Close}]; return NO; }
-(void)windowDidChangeOcclusionState:(NSNotification*)n {
    NSWindow *window=n.object;
    BOOL visible=window.visible && (window.occlusionState&NSWindowOcclusionStateVisible)!=0;
    [self send:(Input){.kind=visible?Revealed:Occluded}];
}
-(void)windowDidEnterFullScreen:(NSNotification*)n { [self send:(Input){.kind=Redraw}]; }
-(void)windowDidExitFullScreen:(NSNotification*)n { [self send:(Input){.kind=Redraw}]; }
-(void)windowDidResize:(NSNotification*)n { [self send:(Input){.kind=Redraw}]; }
-(void)windowDidChangeBackingProperties:(NSNotification*)n { [self send:(Input){.kind=Scale}]; }
-(void)windowDidBecomeKey:(NSNotification*)n { [self send:(Input){.kind=Focus}]; }
-(void)windowDidResignKey:(NSNotification*)n { self.pendingDivider=nil; [self send:(Input){.kind=Blur}]; }
-(void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; [self send:(Input){.kind=Theme}]; }
-(NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    [self send:(Input){.kind=DropBegin}]; return NSDragOperationCopy;
}
-(NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender {
    NSPoint p=[self logical:sender.draggingLocation];
    [self send:(Input){.kind=DropPosition,.x=p.x,.y=p.y}]; return NSDragOperationCopy;
}
-(void)draggingExited:(id<NSDraggingInfo>)sender { [self send:(Input){.kind=DropComplete}]; }
-(BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    NSPasteboard *pb=sender.draggingPasteboard;
    NSPoint p=[self logical:sender.draggingLocation];
    NSArray *files=[pb readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
    for(NSURL *url in files) [self send:(Input){.kind=DropFile,.x=p.x,.y=p.y,.text=url.path.UTF8String}];
    if(!files.count) [self send:(Input){.kind=DropText,.x=p.x,.y=p.y,.text=[pb stringForType:NSPasteboardTypeString].UTF8String}];
    [self send:(Input){.kind=DropComplete,.x=p.x,.y=p.y}]; return YES;
}
@end

bool cnc_start(void) {
    if(!NSThread.isMainThread) return false;
    NSString *name=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleName"];
    if(name.length) NSProcessInfo.processInfo.processName=name;
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    if(!NSApp.mainMenu) {
        NSMenu *menu=[NSMenu new], *sub=[NSMenu new];
        [menu addItemWithTitle:@"" action:nil keyEquivalent:@""].submenu=sub;
        NSString *quit=[@"Quit " stringByAppendingString:NSProcessInfo.processInfo.processName];
        [sub addItemWithTitle:quit action:@selector(terminate:) keyEquivalent:@"q"];
        NSApp.mainMenu=menu;
    }
    if(!NSApp.isRunning) [NSApp finishLaunching];
    [NSApp activateIgnoringOtherApps:YES];
    return YES;
}
void *cnc_window(void *host,Receiver receive,const char *title,int w,int h,float minW,float minH) {
    NSRect bounds=NSMakeRect(0,0,w,h);
    NSWindow *win=[[CNCWindow alloc] initWithContentRect:bounds styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable|NSWindowStyleMaskMiniaturizable backing:NSBackingStoreBuffered defer:NO];
#ifdef CNC_BENCH_WINDOW
    // A presentation benchmark needs a visible surface even if the
    // terminal regains focus. Never raise an ordinary application window.
    win.level=NSFloatingWindowLevel;
#endif
    win.releasedWhenClosed=NO; win.title=title?@(title):@"CNC";
    CNCView *view=[[CNCView alloc] initWithFrame:bounds];
    view.wantsLayer=YES; win.contentView=view; win.delegate=view;
    win.contentMinSize=NSMakeSize(minW,minH); win.acceptsMouseMovedEvents=YES;
    [view registerForDraggedTypes:@[NSPasteboardTypeFileURL,NSPasteboardTypeString]];
    [win center]; [win makeFirstResponder:view];
    view.receive=receive; view.host=host;
    return (__bridge_retained void*)win;
}
void cnc_show(NSWindow *w) { [w makeKeyAndOrderFront:nil]; }
void cnc_close(void *handle) {
    NSWindow *w=(__bridge_transfer NSWindow*)handle;
    ((CNCView*)w.contentView).pendingDivider=nil;
    ((CNCView*)w.contentView).host=NULL;
    ((CNCView*)w.contentView).deferred=nil;
    if(w.attachedSheet) [w endSheet:w.attachedSheet returnCode:NSModalResponseCancel];
    w.delegate=nil;
    [w close];
}
// A key or click may depend on the focus tree produced by the previous
// event. Preserve ordering for this window only. Scroll, hover, resize,
// worker notifications and other windows keep flowing during acquisition.
void cnc_wait_for_layout(NSWindow *w,bool waiting) {
    CNCView *view=(CNCView*)w.contentView;
    view.waitingForLayout=waiting;
    if(waiting || !view.deferred.count) return;
    for(NSEvent *event in view.deferred.reverseObjectEnumerator)
        [NSApp postEvent:event atStart:YES];
    view.deferred=nil;
}

// Only one window can own the current left-button gesture. An ordered
// event for another window ends the run of consecutive positions.
static __weak CNCView *pendingOwner;

// An already captured divider uses the previous layout's parent bounds.
// Deliver its latest position before building the frame that just became ready.
void cnc_flush_divider(NSWindow *w) {
    CNCView *view=(CNCView*)w.contentView;
    if(pendingOwner==view) pendingOwner=nil;
    NSEvent *event=view.pendingDivider;
    view.pendingDivider=nil;
    if(event) [NSApp sendEvent:event];
}

static BOOL dividerPosition(NSEvent *event) {
    return event.type==NSEventTypeLeftMouseDragged || event.type==NSEventTypeLeftMouseUp;
}

static void dispatchInput(NSEvent *event) {
    const NSEventMask ordered=NSEventMaskKeyDown|NSEventMaskKeyUp|
        NSEventMaskLeftMouseDown|NSEventMaskLeftMouseUp|NSEventMaskLeftMouseDragged|
        NSEventMaskRightMouseDown|NSEventMaskRightMouseUp|NSEventMaskRightMouseDragged|
        NSEventMaskOtherMouseDown|NSEventMaskOtherMouseUp|NSEventMaskOtherMouseDragged;
    if(!(ordered & NSEventMaskFromType(event.type))) { [NSApp sendEvent:event]; return; }
    CNCView *view=(CNCView*)event.window.contentView;
    CNCView *owner=pendingOwner;
    if(owner && owner!=view && owner.pendingDivider) cnc_flush_divider(owner.window);
    if(![view isKindOfClass:CNCView.class]) { [NSApp sendEvent:event]; return; }
    // Never cross a queued key, click or release. A new down must first
    // hit-test against the layout produced by the preceding gesture.
    if(dividerPosition(event) && !view.deferred.count &&
       view.pendingDivider.type!=NSEventTypeLeftMouseUp && [view send:(Input){.kind=QueryDivider}]) {
        // Also handle a burst already in AppKit after a slow frame. Peek
        // with Any so a masked search cannot skip another window or key.
        while(event.type==NSEventTypeLeftMouseDragged) {
            NSEvent *next=[NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantPast inMode:NSDefaultRunLoopMode dequeue:NO];
            if(!next || next.window!=event.window || !dividerPosition(next)) break;
            event=[NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantPast inMode:NSDefaultRunLoopMode dequeue:YES];
        }
        if(view.waitingForLayout) {
            pendingOwner=view;
            view.pendingDivider=event;
            return;
        }
    }
    if(!view.waitingForLayout) { [NSApp sendEvent:event]; return; }
    if(!view.deferred) view.deferred=[NSMutableArray new];
    [view.deferred addObject:event];
}

void cnc_wait_ns(int64_t ns) {
    @autoreleasepool {
        NSDate *until=ns<0?NSDate.distantFuture:[NSDate dateWithTimeIntervalSinceNow:ns/1e9];
        NSEvent *e=[NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES];
        if(e) dispatchInput(e);
        [NSApp updateWindows];
    }
}
void cnc_wait(int ms) { cnc_wait_ns((int64_t)ms*1000000); }
void cnc_wake(void) {
    @autoreleasepool {
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
    }
}
uint64_t cnc_now(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }
float cnc_hz(NSWindow *w) { return w.screen.maximumFramesPerSecond?:60; }
float cnc_scale(NSWindow *w) { return w.backingScaleFactor; }
void cnc_size(NSWindow *w,float *width,float *height) {
    NSSize s=w.contentView.bounds.size; *width=s.width; *height=s.height;
}
bool cnc_dark(void) {
    return [[NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqual:NSAppearanceNameDarkAqua];
}
const char *cnc_read(void) { return [NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString].UTF8String; }
bool cnc_write(const char *s) {
    [NSPasteboard.generalPasteboard clearContents];
    return [NSPasteboard.generalPasteboard setString:@(s) forType:NSPasteboardTypeString];
}
void cnc_edit(NSWindow *w,bool enabled) {
    CNCView *v=(CNCView*)w.contentView; v.editing=enabled;
    if(!enabled) { v.marked=nil; [v.inputContext discardMarkedText]; }
}
void cnc_area(NSWindow *w,bool drag,float x,float y,float width,float height) {
    CNCView *v=(CNCView*)w.contentView;
    if(drag) v.dragArea=NSMakeRect(x,y,width,height);
    else { v.caret=NSMakeRect(x,y,width,height); [v.inputContext invalidateCharacterCoordinates]; }
}
void *cnc_tray(NSWindow *w,const char *title) {
    NSStatusItem *item=[NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    item.button.title=title?@(title):@"CNC"; item.button.target=w; item.button.action=@selector(makeKeyAndOrderFront:);
    return (__bridge_retained void*)item;
}
void cnc_untray(void *item) { [NSStatusBar.systemStatusBar removeStatusItem:(__bridge_transfer NSStatusItem*)item]; }
typedef void (*DialogDone)(void *,void *,int);
bool cnc_dialog(NSWindow *window,int kind,bool multiple,const char *location,const char *extensions,
                void *request,DialogDone done) {
    if(window.attachedSheet) return false;
    NSSavePanel *panel=kind==1?NSSavePanel.savePanel:NSOpenPanel.openPanel;
    if(kind!=1) {
        NSOpenPanel *p=(NSOpenPanel*)panel;
        p.canChooseFiles=kind==0; p.canChooseDirectories=kind==2; p.allowsMultipleSelection=multiple;
    }
    if(location && *location) panel.directoryURL=[NSURL fileURLWithPath:@(location)];
    if(extensions && *extensions && kind!=2) {
        NSMutableArray *types=[NSMutableArray new];
        for(NSString *ext in [@(extensions) componentsSeparatedByString:@";"]) {
            UTType *t=[UTType typeWithFilenameExtension:ext]; if(t) [types addObject:t];
        }
        if(types.count) panel.allowedContentTypes=types;
    }
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        if(response!=NSModalResponseOK) { done(request,NULL,0); return; }
        NSArray *urls=kind==1?@[panel.URL]:((NSOpenPanel*)panel).URLs;
        done(request,(__bridge_retained void*)urls,(int)urls.count);
    }];
    return true;
}
const char *cnc_path(NSArray *urls,int i) { return [urls[i] path].UTF8String; }
void cnc_release(void *p) { if(p) CFRelease(p); }
