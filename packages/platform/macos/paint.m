#import <QuartzCore/QuartzCore.h>
#import "paint.h"
#import <CoreText/CoreText.h>

@implementation CNCPaint
-(void)drawLabel:(CGRect)rect inContext:(CGContextRef)ctx {
    if(_wrap) {
        [_label drawWithRect:rect options:NSStringDrawingUsesLineFragmentOrigin context:nil];
        return;
    }
    if(!_label.length) return;
    NSFont *font=[_label attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
    CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)_label);
    if(CTLineGetTypographicBounds(line,NULL,NULL,NULL)>rect.size.width) {
        NSAttributedString *dots=[[NSAttributedString alloc] initWithString:@"…" attributes:[_label attributesAtIndex:0 effectiveRange:NULL]];
        CTLineRef token=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)dots);
        CTLineRef shortLine=CTLineCreateTruncatedLine(line,rect.size.width,kCTLineTruncationEnd,token);
        CFRelease(token);
        if(shortLine) { CFRelease(line); line=shortLine; }
    }
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx,rect);
    CGContextTranslateCTM(ctx,rect.origin.x,rect.origin.y+ceil(font.ascender));
    CGContextScaleCTM(ctx,1,-1);
    CGContextSetTextMatrix(ctx,CGAffineTransformIdentity);
    CGContextSetTextPosition(ctx,0,0);
    CTLineDraw(line,ctx);
    CGContextRestoreGState(ctx);
    CFRelease(line);
}
-(void)draw {
    if(_label) {
        [self drawLabel:_rect inContext:NSGraphicsContext.currentContext.CGContext];
    } else if(_stroke) {
        [_color setStroke];
        NSBezierPath *p=[NSBezierPath bezierPathWithRect:NSInsetRect(_rect,_stroke/2,_stroke/2)];
        p.lineWidth=_stroke; [p stroke];
    } else {
        [_color setFill];
        [[NSBezierPath bezierPathWithRoundedRect:_rect xRadius:_radius yRadius:_radius] fill];
    }
}
@end

@interface CNCCanvas : NSObject
@property(strong) NSFont *primary,*secondary;
@property(strong) NSCache *metrics,*fonts,*styles;
@property(strong) NSArray<CNCPaint*> *previous;
@property(strong) NSMutableArray<CNCPaint*> *commands;
@property(weak) NSWindow *window;
@property(strong) CNCMetal *metal;
@property(strong) NSBitmapImageRep *snapshot;
@property CGSize size;
@property CGRect clip;
@property CGFloat scale;
@end
@implementation CNCCanvas
@end

static NSFont *loadFont(const void *bytes,long length) {
    if(!bytes || length<=0) return nil;
    NSData *data=[NSData dataWithBytes:bytes length:length];
    CGDataProviderRef provider=CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    CGFontRef cg=CGFontCreateWithDataProvider(provider);
    CGDataProviderRelease(provider);
    if(!cg) return nil;
    CTFontRef font=CTFontCreateWithGraphicsFont(cg,14,NULL,NULL);
    CGFontRelease(cg);
    return CFBridgingRelease(font);
}
void *cnc_canvas(const void *font,long n,const void *secondary,long m) {
    CNCCanvas *c=[CNCCanvas new];
    c.primary=loadFont(font,n);
    c.secondary=loadFont(secondary,m)?:c.primary;
    c.metrics=[NSCache new]; c.metrics.countLimit=512;
    c.fonts=[NSCache new]; c.fonts.countLimit=32;
    c.styles=[NSCache new]; c.styles.countLimit=128;
    return c.primary?(__bridge_retained void*)c:NULL;
}
int cnc_begin(CNCCanvas *c,NSWindow *win,float w,float h,float scale,bool gpu,bool animated) {
    c.window=win; c.size=CGSizeMake(w,h); c.clip=CGRectMake(0,0,w,h); c.scale=scale;
    if(gpu && win && !c.metal) c.metal=[[CNCMetal alloc] initWithView:win.contentView animated:animated];
    // Pending requests must not advance retained paint history.
    if(c.metal && ![c.metal beginFrame:c.size scale:scale]) return 2;
    c.previous=c.commands; c.commands=[NSMutableArray new];
    return c.metal?1:0;
}
long cnc_count(CNCCanvas *c) { return c.commands.count; }
bool cnc_replay(CNCCanvas *c,long first,long end) {
    if(first<0 || end<=first || end>c.previous.count) return false;
    for(long i=first;i<end;i++) [c.commands addObject:c.previous[i]];
    return true;
}
void cnc_clip(CNCCanvas *c,float x,float y,float w,float h) {
    CGRect viewport=CGRectMake(0,0,c.size.width,c.size.height);
    c.clip=w<0?viewport:CGRectIntersection(viewport,CGRectMake(x,y,w,h));
}
static NSColor *rgba(unsigned v) {
    return [NSColor colorWithSRGBRed:(v&255)/255. green:((v>>8)&255)/255. blue:((v>>16)&255)/255. alpha:(v>>24)/255.];
}
void cnc_rect(CNCCanvas *c,float x,float y,float w,float h,float radius,float stroke,unsigned color) {
    if(w<=0 || h<=0 || !(color>>24)) return;
    CGRect r=CGRectMake(x,y,w,h);
    if(!CGRectIntersectsRect(c.clip,r)) return;
    CNCPaint *cmd=[CNCPaint new];
    cmd.rect=r; cmd.clip=c.clip; cmd.radius=MIN(radius,MIN(w,h)/2);
    cmd.stroke=stroke; cmd.color=rgba(color);
    [c.commands addObject:cmd];
}
void cnc_text(CNCCanvas *c,const void *bytes,long n,bool secondary,float size,float x,float y,float width,float height,float spacing,unsigned color,bool wrap,bool paint,float *w,float *h) {
    if(size<=0) return;
    NSNumber *fontKey=@(secondary?-size:size);
    NSFont *font=[c.fonts objectForKey:fontKey];
    if(!font) {
        NSFont *base=secondary?c.secondary:c.primary;
        font=CFBridgingRelease(CTFontCreateCopyWithAttributes((__bridge CTFontRef)base,size,NULL,NULL));
        [c.fonts setObject:font forKey:fontKey];
    }
    CGFloat line=spacing>0?spacing:ceil(font.ascender-font.descender+font.leading);
    *h=line; *w=0;
    if(!n) return;
    NSString *s=[[NSString alloc] initWithBytes:bytes length:n encoding:NSUTF8StringEncoding];
    if(!s) return;
    if(!wrap) {
        NSRange br=[s rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet];
        if(br.location!=NSNotFound) s=[s substringToIndex:br.location];
    }
    NSArray *key=@[s,fontKey,@(wrap?width:-1),@(line),@(wrap)];
    NSValue *cached=[c.metrics objectForKey:key];
    NSAttributedString *label=nil;
    if(!cached || paint) {
        NSArray *styleKey=@[fontKey,@(line),@(wrap),@(color)];
        NSDictionary *attributes=[c.styles objectForKey:styleKey];
        if(!attributes) {
            NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];
            style.minimumLineHeight=style.maximumLineHeight=line;
            style.lineBreakMode=wrap?NSLineBreakByWordWrapping:NSLineBreakByTruncatingTail;
            attributes=@{NSFontAttributeName:font,NSParagraphStyleAttributeName:[style copy],
                         NSForegroundColorAttributeName:rgba(color)};
            [c.styles setObject:attributes forKey:styleKey];
        }
        label=[[NSAttributedString alloc] initWithString:s attributes:attributes];
    }
    if(!cached) {
        CGSize bounds;
        if(wrap) {
            bounds=[label boundingRectWithSize:NSMakeSize(MAX(1,width),CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin].size;
        } else {
            CTLineRef row=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)label);
            bounds=CGSizeMake(CTLineGetTypographicBounds(row,NULL,NULL,NULL),line);
            CFRelease(row);
        }
        cached=[NSValue valueWithSize:bounds]; [c.metrics setObject:cached forKey:key];
    }
    *w=ceil(cached.sizeValue.width); *h=MAX(line,ceil(cached.sizeValue.height));
    if(!paint || width<=0 || height<=0 || !(color>>24)) return;
    CGRect rect=CGRectMake(x,y,wrap?width:MIN(width,*w+2),MIN(height,*h+1));
    if(!CGRectIntersectsRect(c.clip,rect)) return;
    CNCPaint *cmd=[CNCPaint new]; cmd.label=label; cmd.wrap=wrap;
    // Use logical bounds as fractional width affects wrapping and truncation.
    // Position and clipping are applied independently by the encoder.
    cmd.labelKey=@[s,fontKey,@(line),@(wrap),@(color),@(rect.size.width),@(rect.size.height)];
    cmd.rect=rect; cmd.clip=c.clip;
    [c.commands addObject:cmd];
}
bool cnc_finish(CNCCanvas *c) {
    @autoreleasepool {
        c.previous=nil;
        if(c.metal) {
            BOOL ok=[c.metal present:c.commands size:c.size scale:c.scale];
            if(ok) c.snapshot=nil;
            return ok;
        }
        NSInteger w=ceil(c.size.width*c.scale), h=ceil(c.size.height*c.scale);
        NSBitmapImageRep *image=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:32];
        if(!image) return false;
        NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithBitmapImageRep:image];
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithCGContext:ctx.CGContext flipped:YES];
        CGContextTranslateCTM(ctx.CGContext,0,h);
        CGContextScaleCTM(ctx.CGContext,c.scale,-c.scale);
        for(CNCPaint *cmd in c.commands) {
            CGContextSaveGState(ctx.CGContext);
            CGContextClipToRect(ctx.CGContext,cmd.clip);
            [cmd draw];
            CGContextRestoreGState(ctx.CGContext);
        }
        [NSGraphicsContext restoreGraphicsState];
        if(!c.window) c.snapshot=image;
        if(c.window) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            c.window.contentView.layer.contents=(__bridge id)image.CGImage;
            [CATransaction commit];
        }
        return true;
    }
}
bool cnc_png(CNCCanvas *c,const char *path) {
    return [[c.snapshot representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(path) atomically:NO];
}

#ifdef CNC_GPU_SMOKE
// Exercise real command keys, including fractional bounds and backing scale.
bool cnc_test_label_reuse(CNCCanvas *c) {
    CNCLabelCache *cache=[[CNCLabelCache alloc] initWithDevice:MTLCreateSystemDefaultDevice()];
    if(!cache) return false;
    id (^label)(float,float,float,unsigned) = ^id(float x,float width,float scale,unsigned rgba) {
        cnc_begin(c,nil,320,160,scale,false,false);
        float w,h;
        cnc_text(c,"Example",7,false,16,x,0,width,40,0,rgba,false,true,&w,&h);
        return [cache prepare:c.commands scale:scale].firstObject;
    };
    id first=label(0,32,1,0xffffffff);
    if(!first || first==NSNull.null || label(20,32,1,0xffffffff)!=first) return false;
    id narrow=label(20,31.75,1,0xffffffff);
    id tinted=label(20,31.75,1,0xffccbbff);
    id retina=label(20,31.75,2,0xffccbbff);
    if(!narrow || !tinted || !retina || narrow==first || tinted==narrow || retina==tinted) return false;
    [cache prepare:@[] scale:2];
    return label(20,31.75,2,0xffccbbff)!=retina && cache.misses==1;
}
#endif
