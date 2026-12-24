#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>

@interface CNCPaint : NSObject
@property CGRect rect,clip;
@property CGFloat radius,stroke;
@property(strong) NSColor *color;
@property(strong) NSAttributedString *label;
@property BOOL wrap;
@property(copy) NSArray *labelKey;
-(void)draw;
-(void)drawLabel:(CGRect)rect inContext:(CGContextRef)ctx;
@end

// Per-window resources. Returned textures follow label order in the frame.
@interface CNCLabelCache : NSObject
-(instancetype)initWithDevice:(id<MTLDevice>)device;
-(NSArray*)prepare:(NSArray<CNCPaint*>*)commands scale:(CGFloat)scale;
@property(readonly) NSUInteger hits, misses;
@end

@interface CNCDrawableSource : NSObject
-(instancetype)initWithLayer:(CAMetalLayer*)layer animated:(BOOL)animated;
-(id<CAMetalDrawable>)takeForSize:(CGSize)size scale:(CGFloat)scale;
-(void)releaseSlotAfter:(id<MTLCommandBuffer>)buffer;
#ifdef CNC_SCROLL_BENCH
@property(readonly) uint64_t slotNS,drawableNS;
#endif
@end

@interface CNCMetal : NSObject
-(BOOL)beginFrame:(CGSize)size scale:(CGFloat)scale;
-(instancetype)initWithView:(NSView*)view animated:(BOOL)animated;
-(BOOL)present:(NSArray<CNCPaint*>*)commands size:(CGSize)size scale:(CGFloat)scale;
@end
