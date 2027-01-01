#import "paint.h"

#import <CoreText/CoreText.h>
#import <simd/simd.h>

@interface CNCGlyphLayer ()
@property(strong) NSMutableIndexSet *pool;
@property NSUInteger slot;
@end
@implementation CNCGlyphLayer
-(void)dealloc { [_pool addIndex:_slot]; }
@end

// A page is populated once, before submission. Never modify a texture
// that could still be sampled by a previous in-flight command buffer.
enum { Printable = 95, Columns = 16, Rows = 6, MaxGlyphs = 32, LayerSlots = 128, ShortGlyphs = 4, ShortSlots = 1024 };
typedef struct { vector_float4 rect, uv; } GlyphQuad;

@interface CNCGlyphPage : NSObject {
@public
    CGGlyph glyphs[Printable];
    CGRect bounds[Printable];
}
@property(strong) id<MTLTexture> texture;
@property(strong) NSMutableIndexSet *pool,*shortPool;
@property(strong) id<MTLBuffer> quads;
@property NSUInteger cellWidth,cellHeight;
@end

@implementation CNCGlyphPage
-(instancetype)initWithFont:(CTFontRef)font scale:(CGFloat)scale device:(id<MTLDevice>)device {
    if(!(self=[super init])) return nil;
    UniChar chars[Printable];
    for(int i=0;i<Printable;i++) chars[i]=32+i;
    if(!CTFontGetGlyphsForCharacters(font,chars,glyphs,Printable)) return nil;
    CTFontGetBoundingRectsForGlyphs(font,kCTFontOrientationHorizontal,glyphs,bounds,Printable);
    for(int i=0;i<Printable;i++) {
        CGRect r=bounds[i];
        r=CGRectIntegral(CGRectApplyAffineTransform(r,CGAffineTransformMakeScale(scale,scale)));
        r=CGRectInset(r,-2,-2);
        if(!(r.size.width<=96 && r.size.height<=96)) return nil;
        bounds[i]=r;
        _cellWidth=MAX(_cellWidth,r.size.width);
        _cellHeight=MAX(_cellHeight,r.size.height);
    }
    NSUInteger w=_cellWidth*Columns,h=_cellHeight*Rows;
    CGContextRef ctx=CGBitmapContextCreate(NULL,w,h,8,w,NULL,(CGBitmapInfo)kCGImageAlphaOnly);
    if(!ctx) return nil;
    CGContextScaleCTM(ctx,scale,scale);
    CGContextSetTextMatrix(ctx,CGAffineTransformIdentity);
    CGPoint positions[Printable];
    for(int i=0;i<Printable;i++) {
        positions[i]=CGPointMake(((i%Columns)*_cellWidth-bounds[i].origin.x)/scale,
            (h-(i/Columns)*_cellHeight-CGRectGetMaxY(bounds[i]))/scale);
    }
    CTFontDrawGlyphs(font,glyphs,positions,Printable,ctx);
    MTLTextureDescriptor *desc=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR8Unorm width:w height:h mipmapped:NO];
    desc.storageMode=MTLStorageModeShared;
    _texture=[device newTextureWithDescriptor:desc];
    [_texture replaceRegion:MTLRegionMake2D(0,0,w,h) mipmapLevel:0 withBytes:CGBitmapContextGetData(ctx) bytesPerRow:w];
    CGContextRelease(ctx);
    _quads=[device newBufferWithLength:(LayerSlots*MaxGlyphs+ShortSlots*ShortGlyphs)*sizeof(GlyphQuad) options:MTLResourceStorageModeShared];
    _pool=[NSMutableIndexSet indexSet];
    for(NSUInteger i=0;i<LayerSlots;i++) [_pool addIndex:i*MaxGlyphs];
    _shortPool=[NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0,ShortSlots)];
    return _texture && _quads?self:nil;
}
@end

// A scrolling list can produce unbounded unique strings. Reuse labels from
// the last frame and drop anything that has scrolled out of view. Metal
// retains the resources referenced by a submitted command buffer.
@implementation CNCLabelCache {
    id<MTLDevice> _device;
    CGColorSpaceRef _colorSpace;
    NSDictionary<CNCTextKey*, id> *_previous;
    NSMutableDictionary<NSFont*, CNCGlyphPage*> *_pages;
    CGFloat _scale;
}

-(instancetype)initWithDevice:(id<MTLDevice>)device {
    if(!(self=[super init])) return nil;
    _device=device;
    _colorSpace=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    return self;
}

-(void)dealloc { CGColorSpaceRelease(_colorSpace); }

// Accelerate repeated numeric labels. Core Text still supplies glyph IDs
// and positions. Truncation, ligatures, fallback runs and emoji use CTLineDraw.
-(CNCGlyphLayer*)layerFor:(CNCPaint*)cmd {
    NSString *text=cmd.label.string;
    NSUInteger n=text.length;
    if(!cmd.shapedLine || cmd.wrap || n<1 || n>MaxGlyphs) return nil;
    UniChar chars[MaxGlyphs];
    [text getCharacters:chars range:NSMakeRange(0,n)];
    BOOL numeric=NO;
    for(NSUInteger i=0;i<n;i++) {
        if(chars[i]<32 || chars[i]>126) return nil;
        numeric |= chars[i]>='0' && chars[i]<='9';
    }
    if(!numeric) return nil;
    CTLineRef line=(__bridge CTLineRef)cmd.shapedLine;
    CFArrayRef runs=CTLineGetGlyphRuns(line);
    if(CFArrayGetCount(runs)!=1 || CTLineGetTypographicBounds(line,NULL,NULL,NULL)>cmd.rect.size.width) return nil;
    CTRunRef run=CFArrayGetValueAtIndex(runs,0);
    if(CTRunGetGlyphCount(run)!=n || CTRunGetStatus(run)!=0) return nil;
    NSFont *font=[cmd.label attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
    CTFontRef actual=CFDictionaryGetValue(CTRunGetAttributes(run),kCTFontAttributeName);
    if(!actual || !CFEqual(actual,(__bridge CTFontRef)font) || font.pointSize*_scale>64 ||
       (CTFontGetSymbolicTraits(actual)&kCTFontColorGlyphsTrait)) return nil;
    CNCGlyphPage *page=_pages[font];
    if(!page) {
        if(_pages.count>=4) return nil;
        page=[[CNCGlyphPage alloc] initWithFont:actual scale:_scale device:_device];
        if(!page) return nil;
        _pages[font]=page;
    }
    CGGlyph ids[MaxGlyphs];
    CGPoint positions[MaxGlyphs];
    CTRunGetGlyphs(run,CFRangeMake(0,n),ids);
    CTRunGetPositions(run,CFRangeMake(0,n),positions);
    GlyphQuad quads[MaxGlyphs];
    NSUInteger count=0;
    CGFloat baseline=ceil(font.ascender),w=page.texture.width,h=page.texture.height;
    for(NSUInteger i=0;i<n;i++) {
        int slot=chars[i]-32;
        if(ids[i]!=page->glyphs[slot]) return nil;
        if(!slot) continue;
        CGRect r=page->bounds[slot];
        quads[count++]=(GlyphQuad){
            {(round(positions[i].x*_scale)+r.origin.x)/_scale,
             (round((baseline-positions[i].y)*_scale)-CGRectGetMaxY(r))/_scale,
             r.size.width/_scale,r.size.height/_scale},
            {(slot%Columns)*page.cellWidth/w,(slot/Columns)*page.cellHeight/h,r.size.width/w,r.size.height/h}
        };
    }
    CNCGlyphLayer *layer=[CNCGlyphLayer new];
    layer.page=page.texture;
    layer.count=count;
    BOOL compact=count<=ShortGlyphs;
    layer.pool=compact?page.shortPool:page.pool;
    layer.slot=layer.pool.firstIndex;
    if(layer.slot==NSNotFound) { layer.pool=nil; return nil; }
    [layer.pool removeIndex:layer.slot];
    NSUInteger first=compact?LayerSlots*MaxGlyphs+layer.slot*ShortGlyphs:layer.slot;
    layer.first=first;
    layer.quads=page.quads;
    memcpy((GlyphQuad*)page.quads.contents+first,quads,sizeof(GlyphQuad)*count);
    return layer;
}

-(NSArray*)prepare:(NSArray<CNCPaint*>*)commands scale:(CGFloat)scale {
    if(_scale!=scale) { _previous=nil; _pages=[NSMutableDictionary new]; _scale=scale; }
    NSMutableDictionary *visible=[NSMutableDictionary dictionaryWithCapacity:_previous.count];
    NSMutableArray *textures=[NSMutableArray arrayWithCapacity:_previous.count];
    NSUInteger remaining=8*1024*1024;
    _hits=_misses=0;
    for(CNCPaint *cmd in commands) {
        if(!cmd.label) continue;
        CNCTextKey *key=cmd.labelKey;
        id texture=visible[key];
        if(!texture) {
            texture=_previous[key];
            if(!texture) {
                texture=[self layerFor:cmd] ?: [self texture:cmd scale:scale];
                _misses++;
            } else {
                _hits++;
            }
            NSUInteger cost=[texture isKindOfClass:CNCGlyphLayer.class] ?
                sizeof(GlyphQuad)*(((CNCGlyphLayer*)texture).count<=ShortGlyphs?ShortGlyphs:MaxGlyphs) : ((id<MTLTexture>)texture).allocatedSize;
            if(texture && cost<=remaining) {
                visible[key]=texture;
                remaining-=cost;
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
