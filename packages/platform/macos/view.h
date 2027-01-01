#import <AppKit/AppKit.h>
// The Odin event loop owns the surfaces. AppKit callbacks borrow them only
// until window teardown, and never free a window during event dispatch.
typedef struct {
    int kind, key, scan, mods, button, clicks, repeat, start, length;
    float x,y,dx,dy;
    const char *text;
} Input;
typedef bool (*Receiver)(void *,Input *);
enum { Move, Down, Up, Enter, Leave, Scroll, KeyDown, KeyUp, Text, Editing,
       Focus, Blur, Close, Scale, Theme, Clipboard, DropBegin, DropPosition,
       DropFile, DropText, DropComplete, Redraw, QueryDivider, Occluded, Revealed };
@interface CNCView : NSView <NSTextInputClient,NSWindowDelegate,NSDraggingDestination>
@property void *host;
@property Receiver receive;
@property BOOL editing;
@property BOOL waitingForLayout;
@property(strong) NSEvent *pendingDivider;
@property(strong) NSMutableArray<NSEvent*> *deferred;
@property NSRect caret,dragArea;
@property(copy) NSString *marked;
@property NSRange selection;
@property(strong) NSTrackingArea *tracking;
@end
