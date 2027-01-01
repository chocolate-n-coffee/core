// A real AppKit window with synthetic clicks. Run on a logged-in Mac.
#import "../packages/platform/macos/host.m"
#include <assert.h>
#include <stdio.h>

// Synthetic events cannot drive the system's interactive drag loop.
static int drags;
static NSEvent *dragPress;
@implementation CNCWindow (TestDrag)
-(void)performWindowDragWithEvent:(NSEvent *)event {
    drags++;
    dragPress=event;
}
@end

static NSEvent *mouse(CNCWindow *w,NSEventType type,NSPoint p,NSInteger clicks) {
    NSEvent *event=[NSEvent mouseEventWithType:type location:p modifierFlags:0
        timestamp:0 windowNumber:w.windowNumber context:nil eventNumber:1 clickCount:clicks pressure:1];
    [w sendEvent:event];
    return event;
}

static NSPoint emptyPoint(CNCWindow *w) {
    NSRect bounds=w.contentView.bounds;
    return NSMakePoint(NSMidX(bounds),NSHeight(bounds)-15);
}

static void checkGestures(CNCWindow *w,int *events) {
    NSPoint p=emptyPoint(w), near=NSMakePoint(p.x+2,p.y-2);
    NSRect frame=w.frame;
    int before=*events, count=drags;
    assert(headerHit(w,p)==DragHit);
    mouse(w,NSEventTypeLeftMouseDown,p,1);
    mouse(w,NSEventTypeLeftMouseUp,p,1);
    mouse(w,NSEventTypeLeftMouseDown,p,1);
    mouse(w,NSEventTypeLeftMouseDragged,near,1);
    mouse(w,NSEventTypeLeftMouseUp,near,1);
    assert(drags==count && NSEqualRects(frame,w.frame));

    NSEvent *press=mouse(w,NSEventTypeLeftMouseDown,p,2);
    mouse(w,NSEventTypeLeftMouseDragged,NSMakePoint(p.x+3,p.y),2);
    assert(drags==count+1 && dragPress==press);
    mouse(w,NSEventTypeLeftMouseDragged,NSMakePoint(p.x+8,p.y),2);
    mouse(w,NSEventTypeLeftMouseUp,p,2);
    assert(drags==count+1 && NSEqualRects(frame,w.frame));
    dragPress=nil;

    // An overlay covering the release point cancels zoom and owns the next click.
    mouse(w,NSEventTypeLeftMouseDown,p,2);
    CNCControlRect overlay={0,0,NSWidth(w.contentView.bounds),w.headerHeight};
    cnc_title_input(w,w.headerHeight,&overlay,1);
    mouse(w,NSEventTypeLeftMouseUp,p,2);
    assert(*events==before && NSEqualRects(frame,w.frame));
    mouse(w,NSEventTypeLeftMouseDown,p,2);
    mouse(w,NSEventTypeLeftMouseUp,p,2);
    assert(*events==before+2 && NSEqualRects(frame,w.frame));
    cnc_title_input(w,w.headerHeight,NULL,0);

    BOOL full=(w.styleMask & NSWindowStyleMaskFullScreen)!=0;
    for (int i=0;i<(full?1:2);i++) {
        p=emptyPoint(w);
        mouse(w,NSEventTypeLeftMouseDown,p,1);
        mouse(w,NSEventTypeLeftMouseUp,p,1);
        mouse(w,NSEventTypeLeftMouseDown,p,2);
        mouse(w,NSEventTypeLeftMouseUp,NSMakePoint(p.x+1,p.y),2);
        assert(NSEqualRects(frame,w.frame)==(full || i==1));
    }
    assert(*events==before+2 && drags==count+1);
}

static bool receive(void *host, Input *event) {
    if (event->kind==Down || event->kind==Up) (*(int *)host)++;
    return true;
}

static void checkHeader(CNCWindow *w,int *events,BOOL fullscreen) {
    float edge,height;
    cnc_title_metrics(w,&edge,&height);
    NSRect bounds=w.contentView.bounds;
    printf("width %.0f, button edge %.0f, depth %.0f, title %.0f\n",NSWidth(bounds),edge,height,NSHeight(bounds)-NSMaxY(w.contentLayoutRect));
    assert(edge>=0 && edge<NSWidth(bounds) && height<NSHeight(bounds));
    assert(w.titlebarAppearsTransparent && w.titleVisibility==NSWindowTitleHidden);
    assert(w.styleMask & NSWindowStyleMaskFullSizeContentView);
    CNCControlRect control={edge+8,6,84,32};
    cnc_title_input(w,height>0?height:52,&control,1);
    for (size_t i=0;i<3;i++) {
        NSRect r=nativeButton(w,buttons[i]);
        if (fullscreen && NSIsEmptyRect(r)) continue;
        assert(!NSIsEmptyRect(r) && NSMaxX(r)<=edge);
        NSPoint p=[w.contentView convertPoint:NSMakePoint(NSMidX(r),NSMidY(r)) toView:nil];
        assert(headerHit(w,p)==SystemHit && [w standardWindowButton:buttons[i]].enabled);
    }
    NSPoint click=[w.contentView convertPoint:NSMakePoint(control.x+10,NSHeight(bounds)-15) toView:nil];
    assert(headerHit(w,click)==ControlHit);
    assert(headerHit(w,NSMakePoint(NSMidX(bounds),NSHeight(bounds)-20))==DragHit);
    assert(headerHit(w,NSMakePoint(NSMidX(bounds),NSMidY(bounds)))==SystemHit);
    int before=*events;
    mouse(w,NSEventTypeLeftMouseDown,click,1);
    mouse(w,NSEventTypeLeftMouseUp,click,1);
    assert(*events==before+2);
    checkGestures(w,events);
}

static void toggle(CNCWindow *w,BOOL enter) {
    __block BOOL done=NO;
    id observer=[NSNotificationCenter.defaultCenter addObserverForName:enter?
        NSWindowDidEnterFullScreenNotification:NSWindowDidExitFullScreenNotification
        object:w queue:nil usingBlock:^(NSNotification *n){ done=YES; }];
    for(int i=0;i<30;i++) cnc_wait(10);
    [w toggleFullScreen:nil];
    NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:6];
    while(!done && limit.timeIntervalSinceNow>0) cnc_wait(20);
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    assert(done && !!(w.styleMask & NSWindowStyleMaskFullScreen)==enter);
}

int main(int argc,char **argv) {
    @autoreleasepool {
        assert(!headerShouldZoom(2,DragHit,NSWindowStyleMaskFullScreen|NSWindowStyleMaskTitled));
        assert(!headerShouldZoom(2,SystemHit,NSWindowStyleMaskTitled));
        assert(cnc_start());
        int events=0;
        void *handle=cnc_window(&events,receive,"CNC title bar test",800,400,420,250);
        CNCWindow *w=(__bridge CNCWindow *)handle;
        assert(!(w.styleMask & NSWindowStyleMaskFullSizeContentView));
        assert(!w.titlebarAppearsTransparent && w.headerHeight==0);
        cnc_unify(w);
        cnc_show(w);
        checkHeader(w,&events,NO);
        [w setContentSize:NSMakeSize(440,320)];
        checkHeader(w,&events,NO);
        // Exercise the auto-hidden button state even without an active desktop.
        for (size_t i=0;i<3;i++) [w standardWindowButton:buttons[i]].hidden=YES;
        checkHeader(w,&events,YES);
        for (size_t i=0;i<3;i++) [w standardWindowButton:buttons[i]].hidden=NO;
        checkHeader(w,&events,NO);
        if (argc>1 && !strcmp(argv[1],"--fullscreen")) {
            toggle(w,YES);
            checkHeader(w,&events,YES);
            toggle(w,NO);
            checkHeader(w,&events,NO);
        }
        cnc_close(handle);
    }
}
