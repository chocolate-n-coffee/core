#import "paint.h"

// A scrolling list can produce unbounded unique strings. Reuse labels from
// the last frame and drop anything that has scrolled out of view. Metal
// retains the resources referenced by a submitted command buffer.
@implementation CNCLabelCache {
    id<MTLDevice> _device;
    CGColorSpaceRef _colorSpace;
    NSDictionary<NSArray*, id<MTLTexture>> *_previous;
    CGFloat _scale;
}

-(instancetype)initWithDevice:(id<MTLDevice>)device {
    if(!(self=[super init])) return nil;
    _device=device;
    _colorSpace=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    return self;
}

-(void)dealloc { CGColorSpaceRelease(_colorSpace); }

-(NSArray*)prepare:(NSArray<CNCPaint*>*)commands scale:(CGFloat)scale {
    if(_scale!=scale) { _previous=nil; _scale=scale; }
    NSMutableDictionary *visible=[NSMutableDictionary dictionaryWithCapacity:_previous.count];
    NSMutableArray *textures=[NSMutableArray arrayWithCapacity:_previous.count];
    NSUInteger remaining=8*1024*1024;
    _hits=_misses=0;
    for(CNCPaint *cmd in commands) {
        if(!cmd.label) continue;
        NSArray *key=cmd.labelKey;
        id<MTLTexture> texture=visible[key];
        if(!texture) {
            texture=_previous[key];
            if(!texture) {
                texture=[self texture:cmd scale:scale];
                _misses++;
            } else {
                _hits++;
            }
            if(texture && texture.allocatedSize<=remaining) {
                visible[key]=texture;
                remaining-=texture.allocatedSize;
            }
        } else {
            _hits++;
        }
        // Preserve the index even if an oversized texture cannot be allocated.
        [textures addObject:texture ?: (id)NSNull.null];
    }
    _previous=visible;
    return textures;
}

-(id<MTLTexture>)texture:(CNCPaint*)cmd scale:(CGFloat)scale {
    CGSize size=cmd.rect.size;
    NSInteger w=ceil(size.width*scale),h=ceil(size.height*scale);
    if(w<1 || h<1 || w>16384 || h>16384 || w*h>16777216) return nil;
    CGContextRef ctx=CGBitmapContextCreate(NULL,w,h,8,w*4,_colorSpace,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    if(!ctx) return nil;
    CGContextTranslateCTM(ctx,0,h); CGContextScaleCTM(ctx,scale,-scale);
    // Only wrapped paragraphs use AppKit. CTLineDraw accepts the context directly.
    if(cmd.wrap) {
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:YES];
    }
    [cmd drawLabel:(CGRect){CGPointZero,size} inContext:ctx];
    if(cmd.wrap) [NSGraphicsContext restoreGraphicsState];
    MTLTextureDescriptor *desc=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:w height:h mipmapped:NO];
    desc.storageMode=MTLStorageModeShared;
    id<MTLTexture> texture=[_device newTextureWithDescriptor:desc];
    [texture replaceRegion:MTLRegionMake2D(0,0,w,h) mipmapLevel:0 withBytes:CGBitmapContextGetData(ctx) bytesPerRow:w*4];
    CGContextRelease(ctx);
    return texture;
}
@end
