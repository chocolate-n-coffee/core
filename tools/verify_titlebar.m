// A real AppKit window with synthetic clicks. Run on a logged-in Mac.
#import "../packages/platform/macos/host.m"
#include <assert.h>
#include <stdio.h>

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
    for (NSNumber *type in @[@(NSEventTypeLeftMouseDown),@(NSEventTypeLeftMouseUp)]) {
        [w sendEvent:[NSEvent mouseEventWithType:type.integerValue location:click modifierFlags:0
            timestamp:0 windowNumber:w.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1]];
    }
    assert(*events==before+2);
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
