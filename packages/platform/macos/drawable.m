#import "paint.h"

extern void cnc_wake(void);

// Only the worker blocks on the GPU. It never borrows the Odin host or its
// window. Closing the window while a request is in flight is safe.
@implementation CNCDrawableSource {
    CAMetalLayer *_layer;
    dispatch_semaphore_t _slots;
    id<CAMetalDrawable> _ready;
    BOOL _pending;
}

-(instancetype)initWithLayer:(CAMetalLayer*)layer animated:(BOOL)animated {
    if(!(self=[super init])) return nil;
    _layer=layer;
    _slots=dispatch_semaphore_create(animated?2:1);
    return self;
}

-(void)dealloc {
    // The worker holds the source until publication. If the window closed
    // before takeForSize:, no command buffer will return this reservation.
    if(_ready) dispatch_semaphore_signal(_slots);
}

-(void)request {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE,0), ^{
        @autoreleasepool {
#ifdef CNC_SCROLL_BENCH
            uint64_t start=clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
#endif
            dispatch_semaphore_wait(self->_slots, DISPATCH_TIME_FOREVER);
#ifdef CNC_SCROLL_BENCH
            uint64_t granted=clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
#endif
            id<CAMetalDrawable> drawable=[self->_layer nextDrawable];
            if(!drawable) dispatch_semaphore_signal(self->_slots);
            @synchronized(self) {
#ifdef CNC_SCROLL_BENCH
                self->_slotNS=granted-start;
                self->_drawableNS=clock_gettime_nsec_np(CLOCK_UPTIME_RAW)-granted;
#endif
                self->_ready=drawable;
                self->_pending=NO;
            }
            cnc_wake();
        }
    });
}

// Main thread only. Check after every wake, including wakes from other windows.
// A size change during acquisition invalidates the previous backing texture.
-(id<CAMetalDrawable>)takeForSize:(CGSize)size scale:(CGFloat)scale {
    CGSize pixels=CGSizeMake(ceil(size.width*scale),ceil(size.height*scale));
    @synchronized(self) {
        if(_pending) return nil;
        if(_ready) {
            id<CAMetalDrawable> result=_ready;
            _ready=nil;
            if(result.texture.width==pixels.width && result.texture.height==pixels.height &&
               _layer.contentsScale==scale) return result;
            dispatch_semaphore_signal(_slots);
        }
        _pending=YES;
    }
    if(_layer.contentsScale!=scale) _layer.contentsScale=scale;
    if(!CGSizeEqualToSize(_layer.drawableSize,pixels)) _layer.drawableSize=pixels;
    [self request];
    return nil;
}

-(void)releaseSlotAfter:(id<MTLCommandBuffer>)buffer {
    dispatch_semaphore_t slots=_slots;
    if(!buffer) { dispatch_semaphore_signal(slots); return; }
    [buffer addCompletedHandler:^(id<MTLCommandBuffer> cb) { dispatch_semaphore_signal(slots); }];
}
@end
