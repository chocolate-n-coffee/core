#import "paint.h"

extern void cnc_wake(void);

#ifdef CNC_GPU_SMOKE
// Consumed on the main thread when issuing the next request.
static BOOL stallNext;
void cnc_test_stall_drawable(void) { stallNext=YES; }
#endif

@implementation CNCReservation {
    dispatch_semaphore_t _ticket;
}
-(instancetype)initWithDrawable:(id<CAMetalDrawable>)drawable ticket:(dispatch_semaphore_t)ticket {
    if(!(self=[super init])) return nil;
    _drawable=drawable;
    _ticket=ticket;
    return self;
}
-(void)dealloc {
    if(_ticket) dispatch_semaphore_signal(_ticket);
}
-(void)submitTo:(id<MTLCommandBuffer>)buffer {
    dispatch_semaphore_t ticket=_ticket;
    _ticket=nil;
    [buffer addCompletedHandler:^(id<MTLCommandBuffer> cb) { dispatch_semaphore_signal(ticket); }];
}
@end

// Only the worker blocks on the GPU. It never borrows the Odin host or its
// window. Closing the window while a request is in flight is safe.
@implementation CNCDrawableSource {
    CAMetalLayer *_layer;
    dispatch_semaphore_t _slots;
    CNCReservation *_ready;
    BOOL _pending;
}

-(instancetype)initWithLayer:(CAMetalLayer*)layer animated:(BOOL)animated {
    if(!(self=[super init])) return nil;
    _layer=layer;
    _slots=dispatch_semaphore_create(animated?2:1);
    return self;
}

// A burst can acquire the next texture while waiting for its display
// deadline. takeForSize still validates the result after a resize.
-(void)prefetch {
    @synchronized(self) {
        if(_pending || _ready) return;
        _pending=YES;
    }
    [self request];
}

-(void)request {
#ifdef CNC_GPU_SMOKE
    BOOL stall=stallNext;
    stallNext=NO;
#endif
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE,0), ^{
        @autoreleasepool {
#ifdef CNC_SCROLL_BENCH
            uint64_t start=clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
#endif
            dispatch_semaphore_wait(self->_slots, DISPATCH_TIME_FOREVER);
#ifdef CNC_SCROLL_BENCH
            uint64_t granted=clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
#endif
#ifdef CNC_GPU_SMOKE
            if(stall) [NSThread sleepForTimeInterval:1];
#endif
            id<CAMetalDrawable> drawable=[self->_layer nextDrawable];
            if(!drawable) dispatch_semaphore_signal(self->_slots);
            @synchronized(self) {
#ifdef CNC_SCROLL_BENCH
                self->_slotNS=granted-start;
                self->_drawableNS=clock_gettime_nsec_np(CLOCK_UPTIME_RAW)-granted;
#endif
                self->_ready=drawable ? [[CNCReservation alloc] initWithDrawable:drawable ticket:self->_slots] : nil;
                self->_pending=NO;
            }
            cnc_wake();
        }
    });
}

// Main thread only. Check after every wake, including wakes from other windows.
// A size change during acquisition invalidates the previous backing texture.
-(CNCReservation*)takeForSize:(CGSize)size scale:(CGFloat)scale {
    CGSize pixels=CGSizeMake(ceil(size.width*scale),ceil(size.height*scale));
    @synchronized(self) {
        if(_pending) return nil;
        if(_ready) {
            CNCReservation *result=_ready;
            _ready=nil;
            if(result.drawable.texture.width==pixels.width && result.drawable.texture.height==pixels.height &&
               _layer.contentsScale==scale) return result;
            // A stale reservation is released here, before the next acquisition.
        }
        _pending=YES;
    }
    if(_layer.contentsScale!=scale) _layer.contentsScale=scale;
    if(!CGSizeEqualToSize(_layer.drawableSize,pixels)) _layer.drawableSize=pixels;
    [self request];
    return nil;
}

@end
