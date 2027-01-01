#import "view.h"
// A background test runner may never receive activation. Let the synthetic
// first click reach the test view through the regular AppKit dispatch path.
@implementation CNCView (ProbeInput)
-(BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
@end

void cnc_test_key(NSWindow *w, unsigned short ch) {
    NSString *s=[NSString stringWithCharacters:&ch length:1];
    NSEvent *event=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:w.windowNumber context:nil characters:s charactersIgnoringModifiers:s isARepeat:NO keyCode:0];
    [NSApp postEvent:event atStart:NO];
}
bool cnc_test_text(NSWindow *w) {
    CNCView *v=(CNCView*)w.contentView;
    if(!v.editing) return false;
    [v setMarkedText:@"é" selectedRange:NSMakeRange(0,0) replacementRange:NSMakeRange(NSNotFound,0)];
    [v insertText:@"Café" replacementRange:NSMakeRange(NSNotFound,0)];
    return true;
}
void cnc_test_visible(NSWindow *window,bool visible) {
    if(visible) [window orderFront:nil];
    else [window orderOut:nil];
}
void cnc_test_resize(NSWindow *w,int x,int y) { [w setContentSize:NSMakeSize(x,y)]; }

void cnc_wait(int);
void cnc_wait_for_layout(NSWindow *,bool);
void cnc_flush_divider(NSWindow *);

static NSEvent *mouse(NSWindow *w,NSEventType type,float x,float y) {
    return [NSEvent mouseEventWithType:type location:NSMakePoint(x,w.contentView.bounds.size.height-y)
        modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber
        context:nil eventNumber:1 clickCount:1 pressure:1];
}

static void dispatchTestEvent(NSEvent *event) {
    [NSApp postEvent:event atStart:YES];
    cnc_wait(0);
}

bool cnc_test_divider(NSWindow *w,float x,float y) {
    CNCView *v=(CNCView*)w.contentView;
    dispatchTestEvent(mouse(w,NSEventTypeLeftMouseDown,x,y));
    // A queued burst before acquisition also delivers only the latest move.
    [NSApp postEvent:mouse(w,NSEventTypeLeftMouseDragged,x+20,y) atStart:YES];
    dispatchTestEvent(mouse(w,NSEventTypeLeftMouseDragged,x-20,y));
    cnc_wait_for_layout(w,true);
    for(int i=0;i<100;i++)
        dispatchTestEvent(mouse(w,NSEventTypeLeftMouseDragged,x+(i%2?60:-80),y));
    BOOL ok=v.deferred.count==0 && v.pendingDivider.locationInWindow.x==x+60;
    cnc_flush_divider(w);
    dispatchTestEvent(mouse(w,NSEventTypeLeftMouseDragged,x+90,y));
    dispatchTestEvent(mouse(w,NSEventTypeLeftMouseUp,x-40,y));
    ok=ok && v.deferred.count==0 && v.pendingDivider.type==NSEventTypeLeftMouseUp;
    // Neither a key nor stale motion may replace the pending release.
    NSEvent *key=[NSEvent keyEventWithType:NSEventTypeKeyUp location:NSZeroPoint modifierFlags:0
        timestamp:0 windowNumber:w.windowNumber context:nil characters:@"a" charactersIgnoringModifiers:@"a"
        isARepeat:NO keyCode:0];
    dispatchTestEvent(key);
    dispatchTestEvent(mouse(w,NSEventTypeLeftMouseDragged,x+100,y));
    ok=ok && v.deferred.count==2 && v.deferred.firstObject.type==NSEventTypeKeyUp &&
        v.deferred.lastObject.type==NSEventTypeLeftMouseDragged;
    cnc_flush_divider(w);
    cnc_wait_for_layout(w,false);
    cnc_wait(0);
    cnc_wait(0);
    return ok;
}
