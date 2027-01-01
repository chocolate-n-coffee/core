#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>

// NSArray keys of equal length can have the same hash regardless of
// their text. Hash by text, then compare every layout or texture input.
@interface CNCTextKey : NSObject <NSCopying>
+(instancetype)key:(NSArray*)fields;
@end

@interface CNCPaint : NSObject
@property CGRect rect,clip;
@property CGFloat radius,stroke;
@property unsigned tint;
@property CGSize measured;
@property int face;
@property float pointSize,spacing;
@property(strong) NSColor *color;
@property(strong) NSAttributedString *label;
// A cached Core Text line owns the shaped glyph runs for unwrapped text.
@property(strong) id shapedLine;
@property BOOL wrap;
@property(strong) CNCTextKey *labelKey;
-(void)draw;
-(void)drawLabel:(CGRect)rect inContext:(CGContextRef)ctx;
@end

// Immutable local geometry. The encoder supplies position, tint and clip.
@interface CNCGlyphLayer : NSObject
@property(strong) id<MTLTexture> page;
@property(strong) id<MTLBuffer> quads;
@property NSUInteger count,first;
@end

// Entries follow label order and contain a texture, glyph layer or NSNull.
@interface CNCLabelCache : NSObject
-(instancetype)initWithDevice:(id<MTLDevice>)device;
-(NSArray*)prepare:(NSArray<CNCPaint*>*)commands scale:(CGFloat)scale;
@property(readonly) NSUInteger hits, misses;
@end

// One semaphore ticket follows its drawable from acquisition through
// encoding. Dropping an unsubmitted reservation returns the ticket.
@interface CNCReservation : NSObject
@property(readonly,strong) id<CAMetalDrawable> drawable;
-(void)submitTo:(id<MTLCommandBuffer>)buffer;
#ifdef CNC_SIDEBAR_BENCH
@property(copy) void (^trace)(id<CAMetalDrawable>,id<MTLCommandBuffer>);
#endif
@end
#ifdef CNC_SIDEBAR_BENCH
void cnc_trace_frame(CNCReservation *reservation);
#endif

@interface CNCDrawableSource : NSObject
-(void)prefetch;
-(instancetype)initWithLayer:(CAMetalLayer*)layer animated:(BOOL)animated;
-(CNCReservation*)takeForSize:(CGSize)size scale:(CGFloat)scale;
#ifdef CNC_SCROLL_BENCH
@property(readonly) uint64_t slotNS,drawableNS;
#endif
@end

@interface CNCMetal : NSObject
@property BOOL interactive;
-(void)drain;
-(void)prefetch;
-(double)refreshPhase:(double)period;
-(BOOL)beginFrame:(CGSize)size scale:(CGFloat)scale;
-(instancetype)initWithView:(NSView*)view animated:(BOOL)animated;
-(BOOL)present:(NSArray<CNCPaint*>*)commands size:(CGSize)size scale:(CGFloat)scale;
@end
