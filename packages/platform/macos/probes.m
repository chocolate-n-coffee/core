#import "view.h"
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
void cnc_test_resize(NSWindow *w,int x,int y) { [w setContentSize:NSMakeSize(x,y)]; }
