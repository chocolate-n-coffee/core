#import <QuartzCore/QuartzCore.h>
#import "paint.h"
#import <CoreText/CoreText.h>

@implementation CNCTextKey {
    NSArray *_fields;
    NSUInteger _hash;
}
+(instancetype)key:(NSArray*)fields {
    CNCTextKey *key=[self new];
    key->_fields=[fields copy];
    key->_hash=[fields.firstObject hash];
    return key;
}
-(NSUInteger)hash { return _hash; }
-(BOOL)isEqual:(id)other {
    return self==other || ([other isKindOfClass:CNCTextKey.class] &&
        [_fields isEqualToArray:((CNCTextKey*)other)->_fields]);
}
-(id)copyWithZone:(NSZone*)zone { return self; }
@end

// Match the shader's x^4 + y^4 = r^4 contour. Parameterizing by
// angle keeps samples near both tangencies even for very small radii.
static void continuousPath(NSBezierPath *path, CGRect rect, CGFloat r) {
    if(CGRectIsEmpty(rect)) return;
    if(r<=0) { [path appendBezierPathWithRect:rect]; return; }
    int count=MAX(8,ceil(sqrt(r)*3));
    for(int corner=0;corner<4;corner++) {
        CGFloat cx=corner==0 || corner==3 ? CGRectGetMaxX(rect)-r : CGRectGetMinX(rect)+r;
        CGFloat cy=corner<2 ? CGRectGetMaxY(rect)-r : CGRectGetMinY(rect)+r;
        for(int i=0;i<=count;i++) {
            double a=(corner+(double)i/count)*M_PI_2;
            double x=cos(a), y=sin(a);
            double scale=r/sqrt(sqrt(x*x*x*x+y*y*y*y));
            NSPoint p=NSMakePoint(cx+x*scale,cy+y*scale);
            if(!corner && !i) [path moveToPoint:p]; else [path lineToPoint:p];
        }
    }
    [path closePath];
}

@implementation CNCPaint
-(void)drawLabel:(CGRect)rect inContext:(CGContextRef)ctx {
    if(_wrap) {
        [_label drawWithRect:rect options:NSStringDrawingUsesLineFragmentOrigin context:nil];
        return;
    }
    if(!_label.length) return;
    NSFont *font=[_label attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
    CTLineRef line=(__bridge CTLineRef)_shapedLine;
    if(!line) return;
    CTLineRef truncated=NULL;
    if(CTLineGetTypographicBounds(line,NULL,NULL,NULL)>rect.size.width) {
        NSAttributedString *dots=[[NSAttributedString alloc] initWithString:@"…" attributes:[_label attributesAtIndex:0 effectiveRange:NULL]];
        CTLineRef token=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)dots);
        truncated=CTLineCreateTruncatedLine(line,rect.size.width,kCTLineTruncationEnd,token);
        CFRelease(token);
        if(truncated) line=truncated;
    }
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx,rect);
    CGContextTranslateCTM(ctx,rect.origin.x,rect.origin.y+ceil(font.ascender));
    CGContextScaleCTM(ctx,1,-1);
    CGContextSetTextMatrix(ctx,CGAffineTransformIdentity);
    CGContextSetTextPosition(ctx,0,0);
    CGContextSetFillColorWithColor(ctx,_color.CGColor);
    CTLineDraw(line,ctx);
    CGContextRestoreGState(ctx);
    if(truncated) CFRelease(truncated);
}
-(void)draw {
    if(_label) {
        [self drawLabel:_rect inContext:NSGraphicsContext.currentContext.CGContext];
    } else if(_radius<0) {
        NSBezierPath *path=[NSBezierPath bezierPath];
        path.windingRule=NSWindingRuleEvenOdd;
        continuousPath(path,_rect,-_radius);
        if(_stroke>0 && 2*_stroke<MIN(_rect.size.width,_rect.size.height))
            continuousPath(path,CGRectInset(_rect,_stroke,_stroke),-_radius-_stroke);
        [_color setFill];
        [path fill];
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

@interface CNCLayout : NSObject
// Intern the latest immutable paint key for this shaped string. The
// layout cache already distinguishes font, line height and wrapping.
@property(strong) CNCTextKey *paintKey;
@property CGSize paintSize;
@property unsigned paintTint;
@property(strong) NSAttributedString *label;
@property(strong) id line;
@property CGSize bounds;
@end
@implementation CNCLayout
@end

// The window's CNCView retains all input, first-responder and accessibility
// responsibilities. These views only replay slices of the CNC display list.
@interface CNCGlassSlice : NSObject
@property NSRange range;
@property CGRect rect,clip;
@property CGFloat radius;
@property(strong) NSColor *surface;
@end
@implementation CNCGlassSlice
@end

@interface CNCDisplayList : NSView
@property(copy) NSArray<CNCPaint*> *commands;
@property CGPoint origin;
@end
@implementation CNCDisplayList
-(BOOL)isFlipped { return YES; }
-(NSView*)hitTest:(NSPoint)p { return nil; }
-(void)drawRect:(NSRect)dirty {
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,-_origin.x,-_origin.y);
    for(CNCPaint *cmd in _commands) {
        CGContextSaveGState(ctx);
        CGContextClipToRect(ctx,cmd.clip);
        [cmd draw];
        CGContextRestoreGState(ctx);
    }
    CGContextRestoreGState(ctx);
}
@end

@interface CNCGlassClip : NSView
@end
@implementation CNCGlassClip
-(BOOL)isFlipped { return YES; }
-(NSView*)hitTest:(NSPoint)p { return nil; }
@end

@interface CNCOverlay : NSObject
@property(strong) CALayer *layer;
@property uint64_t revision;
@property BOOL used;
@end
@implementation CNCOverlay
@end

@interface CNCCanvas : NSObject
@property(strong) NSMutableDictionary<NSNumber*,CNCOverlay*> *overlays;
@property NSUInteger order;
@property(strong) NSFont *primary,*secondary;
@property(strong) NSCache *metrics,*fonts,*styles;
@property(strong) NSArray<CNCPaint*> *previous;
@property(strong) NSMutableArray<CNCPaint*> *commands;
@property(strong) NSMutableArray<CNCGlassSlice*> *slices;
@property(strong) NSMutableArray<NSView*> *planes;
@property(weak) NSWindow *window;
@property(strong) CNCMetal *metal;
@property(strong) CALayer *fallbackLayer;
@property BOOL fallback;
@property(strong) NSBitmapImageRep *snapshot;
@property CGSize size;
@property CGRect clip;
@property CGFloat scale;
@end
@implementation CNCCanvas
-(void)dealloc { [_metal drain]; }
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
    c.metrics=[NSCache new]; c.metrics.countLimit=2048; c.metrics.totalCostLimit=1024*1024;
    c.fonts=[NSCache new]; c.fonts.countLimit=32;
    c.styles=[NSCache new]; c.styles.countLimit=128;
    return c.primary?(__bridge_retained void*)c:NULL;
}
void cnc_prepare_drawable(CNCCanvas *c) { [c.metal prefetch]; }
int cnc_begin(CNCCanvas *c,NSWindow *win,float w,float h,float scale,bool gpu,bool animated,bool expired) {
    c.window=win; c.size=CGSizeMake(w,h); c.clip=CGRectMake(0,0,w,h); c.scale=scale;
    if(gpu && win && !c.metal) c.metal=[[CNCMetal alloc] initWithView:win.contentView animated:animated];
    // Pending requests must not advance retained paint history.
    c.fallback=c.metal && ![c.metal beginFrame:c.size scale:scale];
    if(c.fallback && !expired) return 2;
    [c.slices removeAllObjects];
    c.previous=c.commands; c.commands=[NSMutableArray new];
    return c.metal && !c.fallback?1:0;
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
bool cnc_begin_glass(CNCCanvas *c,float x,float y,float w,float h,float radius,unsigned color) {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if(@available(macOS 26.0,*)) {
        if(!c.window || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency) return false;
        CNCGlassSlice *slice=[CNCGlassSlice new];
        slice.range=NSMakeRange(c.commands.count,0);
        slice.rect=CGRectMake(x,y,w,h);
        slice.clip=CGRectIntersection(c.clip,slice.rect);
        slice.radius=radius;
        slice.surface=rgba(color);
        if(!c.slices) c.slices=[NSMutableArray new];
        [c.slices addObject:slice];
        return true;
    }
#endif
    return false;
}
void cnc_end_glass(CNCCanvas *c) {
    CNCGlassSlice *slice=c.slices.lastObject;
    NSUInteger start=slice.range.location;
    slice.range=NSMakeRange(start,c.commands.count-start);
}

static void trimPlanes(CNCCanvas *c,NSUInteger used) {
    while(c.planes.count>used) {
        [c.planes.lastObject removeFromSuperview];
        [c.planes removeLastObject];
    }
}

// Reuse views by paint order. A plain run after a material (e.g. a menu)
// must be above it, even when the base canvas is a Metal drawable.
static NSArray *compositeGlass(CNCCanvas *c) {
    if(!c.slices.count) {
        if(c.planes.count) trimPlanes(c,0);
        return c.commands;
    }
    NSView *root=c.window.contentView;
    if(!c.planes) c.planes=[NSMutableArray new];
    NSUInteger used=0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if(@available(macOS 26.0,*)) {
        NSUInteger cursor=c.slices.firstObject.range.location;
        for(NSUInteger i=0; i<=c.slices.count; i++) {
            CNCGlassSlice *slice=i<c.slices.count?c.slices[i]:nil;
            NSUInteger next=slice?slice.range.location:c.commands.count;
            if(next>cursor) {
                if(used<c.planes.count && ![c.planes[used] isKindOfClass:CNCDisplayList.class]) {
                    trimPlanes(c,used);
                }
                if(used==c.planes.count) {
                    CNCDisplayList *overlay=[CNCDisplayList new];
                    [root addSubview:overlay];
                    [c.planes addObject:overlay];
                }
                CNCDisplayList *overlay=(id)c.planes[used++];
                overlay.frame=root.bounds;
                overlay.commands=[c.commands subarrayWithRange:NSMakeRange(cursor,next-cursor)];
                overlay.needsDisplay=YES;
            }
            if(!slice) break;
            if(used<c.planes.count && ![c.planes[used] isKindOfClass:CNCGlassClip.class]) {
                trimPlanes(c,used);
            }
            if(used==c.planes.count) {
                CNCGlassClip *clip=[CNCGlassClip new];
                clip.wantsLayer=YES;
                clip.layer.masksToBounds=YES;
                NSGlassEffectView *glass=[NSGlassEffectView new];
                glass.contentView=[CNCDisplayList new];
                [clip addSubview:glass];
                [root addSubview:clip];
                [c.planes addObject:clip];
            }
            CNCGlassClip *clip=(id)c.planes[used++];
            CGRect frame=slice.clip;
            if(!root.isFlipped) frame.origin.y=NSHeight(root.bounds)-CGRectGetMaxY(frame);
            clip.frame=frame;
            NSGlassEffectView *glass=(id)clip.subviews.firstObject;
            glass.frame=CGRectOffset(slice.rect,-slice.clip.origin.x,-slice.clip.origin.y);
            glass.cornerRadius=slice.radius;
            glass.appearance=[NSAppearance appearanceNamed:slice.surface.brightnessComponent<0.5?
                NSAppearanceNameDarkAqua:NSAppearanceNameAqua];
            glass.tintColor=[slice.surface colorWithAlphaComponent:0.22];
            CNCDisplayList *content=glass.contentView;
            content.origin=slice.rect.origin;
            content.commands=[c.commands subarrayWithRange:slice.range];
            content.needsDisplay=YES;
            cursor=NSMaxRange(slice.range);
        }
    }
#endif
    trimPlanes(c,used);
    [CATransaction commit];
    return [c.commands subarrayWithRange:NSMakeRange(0,c.slices.firstObject.range.location)];
}

void cnc_rect(CNCCanvas *c,float x,float y,float w,float h,float radius,float stroke,unsigned color) {
    if(w<=0 || h<=0 || !(color>>24)) return;
    CGRect r=CGRectMake(x,y,w,h);
    if(!CGRectIntersectsRect(c.clip,r)) return;
    radius=copysignf(MIN(fabsf(radius),MIN(w,h)/2),radius);
    NSUInteger i=c.commands.count;
    CNCPaint *old=i<c.previous.count?c.previous[i]:nil;
    if(old && !old.label && old.tint==color && old.radius==radius && old.stroke==stroke &&
       CGRectEqualToRect(old.rect,r) && CGRectEqualToRect(old.clip,c.clip)) {
        [c.commands addObject:old];
        return;
    }
    CNCPaint *cmd=[CNCPaint new];
    cmd.tint=color;
    cmd.rect=r; cmd.clip=c.clip; cmd.radius=radius;
    cmd.stroke=stroke; cmd.color=rgba(color);
    [c.commands addObject:cmd];
}
void cnc_text(CNCCanvas *c,const void *bytes,long n,int face,float size,float x,float y,float width,float height,float spacing,unsigned color,bool wrap,bool paint,float *w,float *h) {
    if(size<=0) return;
    // A stable single-line label can reuse its measurements and command
    // even after eviction from the shaping cache. Compare the original
    // UTF-8 bytes, never a pointer into an Odin arena.
    NSUInteger i=c.commands.count;
    CNCPaint *old=paint && i<c.previous.count?c.previous[i]:nil;
    if(old.shapedLine && !wrap && n>0 && n<=128 && old.tint==color &&
       old.face==face && old.pointSize==size && old.spacing==spacing &&
       old.rect.origin.x==x && old.rect.origin.y==y && CGRectEqualToRect(old.clip,c.clip)) {
        NSString *previous=old.label.string;
        if([previous lengthOfBytesUsingEncoding:NSUTF8StringEncoding]==n &&
           !memcmp(previous.UTF8String,bytes,n) &&
           old.rect.size.width==MIN(width,old.measured.width+2) &&
           old.rect.size.height==MIN(height,old.measured.height+1)) {
            *w=old.measured.width;
            *h=old.measured.height;
            [c.commands addObject:old];
            return;
        }
    }
    NSArray *fontKey=@[@(face),@(size)];
    NSFont *font=[c.fonts objectForKey:fontKey];
    if(!font) {
        if(face==2 || face==4) {
            font=[NSFont monospacedSystemFontOfSize:size weight:face==4?NSFontWeightBold:NSFontWeightRegular];
        } else if(face==3) {
            font=[NSFont boldSystemFontOfSize:size];
        } else {
            NSFont *base=face==1?c.secondary:c.primary;
            font=CFBridgingRelease(CTFontCreateCopyWithAttributes((__bridge CTFontRef)base,size,NULL,NULL));
        }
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
    // Single lines take their tint from the context, sharing glyph runs
    // between measurement and painting. AppKit paragraphs bake in color.
    NSNumber *tint=@(wrap?color:0);
    CNCTextKey *key=[CNCTextKey key:@[s,fontKey,@(wrap?width:-1),@(line),@(wrap),tint]];
    CNCLayout *cached=[c.metrics objectForKey:key];
    if(!cached) {
        NSArray *styleKey=@[fontKey,@(line),@(wrap),tint];
        NSDictionary *attributes=[c.styles objectForKey:styleKey];
        if(!attributes) {
            NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];
            style.minimumLineHeight=style.maximumLineHeight=line;
            style.lineBreakMode=wrap?NSLineBreakByWordWrapping:NSLineBreakByTruncatingTail;
            attributes=wrap ?
                @{NSFontAttributeName:font,NSParagraphStyleAttributeName:[style copy],NSForegroundColorAttributeName:rgba(color)} :
                @{NSFontAttributeName:font,NSParagraphStyleAttributeName:[style copy],
                  (__bridge NSString*)kCTForegroundColorFromContextAttributeName:@YES};
            [c.styles setObject:attributes forKey:styleKey];
        }
        cached=[CNCLayout new];
        NSAttributedString *label=[[NSAttributedString alloc] initWithString:s attributes:attributes];
        cached.label=label;
        CGSize bounds;
        if(wrap) {
            bounds=[label boundingRectWithSize:NSMakeSize(MAX(1,width),CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin].size;
        } else {
            CTLineRef row=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)label);
            bounds=CGSizeMake(CTLineGetTypographicBounds(row,NULL,NULL,NULL),line);
            cached.line=CFBridgingRelease(row);
        }
        cached.bounds=bounds;
        if(s.length<=1024) [c.metrics setObject:cached forKey:key cost:128+s.length*32];
    }
    *w=ceil(cached.bounds.width); *h=MAX(line,ceil(cached.bounds.height));
    if(!paint || width<=0 || height<=0 || !(color>>24)) return;
    CGRect rect=CGRectMake(x,y,wrap?width:MIN(width,*w+2),MIN(height,*h+1));
    if(!CGRectIntersectsRect(c.clip,rect)) return;
    if(old.label==cached.label && old.tint==color && old.face==face && old.pointSize==size &&
       old.spacing==spacing && CGRectEqualToRect(old.rect,rect) && CGRectEqualToRect(old.clip,c.clip)) {
        [c.commands addObject:old];
        return;
    }
    CNCPaint *cmd=[CNCPaint new]; cmd.tint=color; cmd.label=cached.label; cmd.shapedLine=cached.line; cmd.color=rgba(color); cmd.wrap=wrap;
    cmd.measured=CGSizeMake(*w,*h);
    cmd.face=face; cmd.pointSize=size; cmd.spacing=spacing;
    // Use logical bounds as fractional width affects wrapping and truncation.
    // Position and clipping are applied independently by the encoder.
    if(!cached.paintKey || cached.paintTint!=color || !CGSizeEqualToSize(cached.paintSize,rect.size)) {
        cached.paintKey=[CNCTextKey key:@[s,fontKey,@(line),@(wrap),@(color),@(rect.size.width),@(rect.size.height)]];
        cached.paintTint=color;
        cached.paintSize=rect.size;
    }
    cmd.labelKey=cached.paintKey;
    cmd.rect=rect; cmd.clip=c.clip;
    [c.commands addObject:cmd];
}
double cnc_refresh_phase(CNCCanvas *c,double period) {
    return c.metal ? [c.metal refreshPhase:period] : -1;
}
void cnc_present_interactive(CNCCanvas *c) { if(!c.fallback) c.metal.interactive=YES; }
// Decorative overlays are outside hit testing. The backing image is
// immutable after upload. Core Animation owns interpolation between targets.
int cnc_overlay(CNCCanvas *c,uint64_t key,uint64_t revision,float x,float y,float w,float h,
                 float opacity,float duration,CNCCanvas *source) {
    CALayer *parent=c.window.contentView.layer;
    if(!parent || !key || !(w>0 && h>0)) return false;
    NSNumber *token=@(key);
    CNCOverlay *entry=c.overlays[token];
    if(entry.used) return false;
    if(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) duration=0;
    if(!entry || entry.revision!=revision || entry.layer.contentsScale!=c.scale ||
       !CGSizeEqualToSize(entry.layer.bounds.size,CGSizeMake(w,h))) {
        if(!source) return -1;
        if(!source.snapshot) return 0;
        if(!entry) {
            if(!c.overlays) c.overlays=[NSMutableDictionary new];
            entry=[CNCOverlay new];
            entry.layer=[CALayer layer];
            c.overlays[token]=entry;
        }
        entry.revision=revision;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        entry.layer.bounds=CGRectMake(0,0,w,h);
        entry.layer.contentsScale=c.scale;
        entry.layer.contents=(__bridge id)source.snapshot.CGImage;
        [CATransaction commit];
    }
    entry.used=YES;
    CALayer *layer=entry.layer;
    CGPoint target=CGPointMake(x+w/2,parent.geometryFlipped?y+h/2:parent.bounds.size.height-y-h/2);
    BOOL move=!CGPointEqualToPoint(layer.position,target);
    BOOL fade=layer.opacity!=opacity;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.zPosition=++c.order;
    if(duration<=0) [layer removeAllAnimations];
    if(layer.superlayer && duration>0 && (move || fade)) {
        CALayer *visible=layer.presentationLayer?:layer;
        for(NSString *path in @[@"position",@"opacity"]) {
            if([path isEqual:@"position"] ? !move : !fade) continue;
            CABasicAnimation *animation=[CABasicAnimation animationWithKeyPath:path];
            animation.duration=duration;
            animation.fromValue=[visible valueForKey:path];
            animation.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [layer addAnimation:animation forKey:path];
        }
    }
    layer.position=target;
    layer.opacity=opacity;
    if(!layer.superlayer) [parent addSublayer:layer];
    [CATransaction commit];
    return true;
}

static void finishOverlays(CNCCanvas *c) {
    if(!c.overlays.count) return;
    for(NSNumber *key in c.overlays.allKeys) {
        CNCOverlay *entry=c.overlays[key];
        if(entry.used) { entry.used=NO; continue; }
        [entry.layer removeFromSuperlayer];
        [c.overlays removeObjectForKey:key];
    }
    c.order=0;
}

bool cnc_finish(CNCCanvas *c) {
    finishOverlays(c);
    @autoreleasepool {
        c.previous=nil;
        NSArray *base=compositeGlass(c);
        if(c.metal && !c.fallback) {
            // Publish the recovering drawable and remove its cover atomically.
            if(c.fallbackLayer) {
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                c.metal.interactive=YES;
            }
            BOOL ok=[c.metal present:base size:c.size scale:c.scale];
            if(c.fallbackLayer) {
                if(ok) { [c.fallbackLayer removeFromSuperlayer]; c.fallbackLayer=nil; }
                [CATransaction commit];
            }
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
        for(CNCPaint *cmd in base) {
            CGContextSaveGState(ctx.CGContext);
            CGContextClipToRect(ctx.CGContext,cmd.clip);
            [cmd draw];
            CGContextRestoreGState(ctx.CGContext);
        }
        [NSGraphicsContext restoreGraphicsState];
        if(!c.window) c.snapshot=image;
        if(c.window) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            CALayer *target=c.window.contentView.layer;
            if(c.fallback) {
#ifdef CNC_SIDEBAR_BENCH
                extern void cnc_sidebar_snapshot(void);
                cnc_sidebar_snapshot();
#endif
                // Keep Metal attached so outstanding acquisition can recover.
                if(!c.fallbackLayer) {
                    c.fallbackLayer=[CALayer layer];
                    [target insertSublayer:c.fallbackLayer atIndex:1];
                }
                c.fallbackLayer.frame=target.bounds;
                c.fallbackLayer.contentsScale=c.scale;
                target=c.fallbackLayer;
            }
            target.contents=(__bridge id)image.CGImage;
            [CATransaction commit];
#ifdef CNC_FIRST_FRAME
            static BOOL measured;
            if(!measured) {
                measured=YES;
                fprintf(stderr,"first %llu\n",clock_gettime_nsec_np(CLOCK_UPTIME_RAW));
            }
#endif
        }
        return true;
    }
}
bool cnc_png(CNCCanvas *c,const char *path) {
    return [[c.snapshot representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(path) atomically:NO];
}

#ifdef CNC_GPU_SMOKE
bool cnc_test_snapshot(CNCCanvas *c) { return c.fallbackLayer.superlayer && c.fallbackLayer.contents; }
double cnc_overlay_position(CNCCanvas *c,uint64_t key) {
    [CATransaction flush];
    CALayer *layer=c.overlays[@(key)].layer;
    return layer.presentationLayer ? layer.presentationLayer.position.x : -1;
}

bool cnc_test_overlay(CNCCanvas *c) {
    NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,300,180)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    window.contentView.wantsLayer=YES;
    c.window=window;
    c.scale=1;
    CNCCanvas *source=[CNCCanvas new];
    source.snapshot=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:20 pixelsHigh:20
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:32];
    if(!cnc_overlay(c,1,1,0,0,20,20,1,0,source)) return false;
    CALayer *layer=c.overlays[@1].layer;
    id image=layer.contents;
    if(!image || cnc_overlay(c,1,1,10,0,20,20,1,0,nil)) return false;
    finishOverlays(c);
    if(!cnc_overlay(c,1,1,40,0,20,20,0.5,0.2,nil)) return false;
    if(layer.contents!=image || layer.position.x!=50 || layer.opacity!=0.5) return false;
    if(!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion &&
       (![layer animationForKey:@"position"] || ![layer animationForKey:@"opacity"])) return false;
    finishOverlays(c);
    if(cnc_overlay(c,1,2,40,0,20,20,1,0,nil)!=-1) return false;
    if(!cnc_overlay(c,1,2,40,0,20,20,1,0,source)) return false;
    finishOverlays(c);
    c.scale=2;
    if(cnc_overlay(c,1,2,40,0,20,20,1,0,nil)!=-1) return false;
    finishOverlays(c);
    return !layer.superlayer && !c.overlays.count;
}

bool cnc_test_glass(CNCCanvas *c) {
    if(cnc_begin_glass(c,0,0,50,30,8,0xffffffff)) return false;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if(@available(macOS 26.0,*)) {
        [NSApplication sharedApplication];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,320,160)
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView.wantsLayer=YES;
        cnc_begin(c,window,320,160,1,false,false,false);
        cnc_rect(c,0,0,320,160,0,0,0xffffffff);
        cnc_clip(c,20,10,100,80);
        bool active=cnc_begin_glass(c,10,10,110,50,12,0xffffffff);
        if(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency) return !active;
        if(!active) return false;
        cnc_rect(c,30,20,60,30,4,0,0xff0000ff);
        cnc_end_glass(c);
        cnc_rect(c,50,30,40,20,0,0,0xffeeeeee);
        if(!cnc_finish(c) || c.planes.count!=2) return false;
        NSView *clip=c.planes.firstObject;
        NSGlassEffectView *glass=(id)clip.subviews.firstObject;
        CNCDisplayList *controls=glass.contentView;
        CNCDisplayList *overlay=(id)c.planes.lastObject;
        if(controls.commands.count!=1 || overlay.commands.count!=1 || glass.cornerRadius!=12 ||
           clip.frame.size.width!=100 || glass.frame.origin.x!=-10 || [clip hitTest:NSMakePoint(25,25)]) return false;
        cnc_begin(c,window,320,160,1,false,false,false);
        if(!cnc_begin_glass(c,12,16,140,74,12,0xffffffff)) return false;
        cnc_end_glass(c);
        if(!cnc_finish(c) || c.planes.firstObject!=clip || c.planes.count!=1 || glass.frame.size.height!=74) return false;
        cnc_begin(c,window,320,160,1,false,false,false);
        return cnc_finish(c) && !clip.superview && !c.planes.count;
    }
#endif
    return true;
}

// Exercise real command keys, including fractional bounds and backing scale.
bool cnc_test_label_reuse(CNCCanvas *c) {
    CNCLabelCache *cache=[[CNCLabelCache alloc] initWithDevice:MTLCreateSystemDefaultDevice()];
    if(!cache) return false;
    id (^label)(float,float,float,unsigned) = ^id(float x,float width,float scale,unsigned rgba) {
        cnc_begin(c,nil,320,160,scale,false,false,false);
        float w,h;
        cnc_text(c,"Example",7,false,16,x,0,width,40,0,rgba,false,true,&w,&h);
        return [cache prepare:c.commands scale:scale].firstObject;
    };
    id first=label(0,32,1,0xffffffff);
    id shaped=c.commands.firstObject.shapedLine;
    if(!shaped || !first || first==NSNull.null || label(20,32,1,0xffffffff)!=first) return false;
    id narrow=label(20,31.75,1,0xffffffff);
    id tinted=label(20,31.75,1,0xffccbbff);
    if(c.commands.firstObject.shapedLine!=shaped) return false;
    id retina=label(20,31.75,2,0xffccbbff);
    if(!narrow || !tinted || !retina || narrow==first || tinted==narrow || retina==tinted) return false;
    [cache prepare:@[] scale:2];
    if(label(20,31.75,2,0xffccbbff)==retina || cache.misses!=1) return false;
    id (^number)(float,float,float) = ^id(float x,float width,float scale) {
        cnc_begin(c,nil,320,160,scale,false,false,false);
        float w,h;
        cnc_text(c,"Record 42",9,false,16,x,0,width,40,0,0xffffffff,false,true,&w,&h);
        return [cache prepare:c.commands scale:scale].firstObject;
    };
    CNCGlyphLayer *layer=number(0,180,2);
    if(![layer isKindOfClass:CNCGlyphLayer.class] || layer.count!=8 || number(12,180,2)!=layer) return false;
    if([number(0,20,2) isKindOfClass:CNCGlyphLayer.class]) return false;
    CNCGlyphLayer *small=number(0,180,1);
    if(![small isKindOfClass:CNCGlyphLayer.class] || small.page==layer.page) return false;
    CNCPaint *stable=c.commands.firstObject;
    [c.metrics removeAllObjects];
    if(number(0,180,1)!=small || c.commands.firstObject!=stable) return false;
    cnc_begin(c,nil,320,160,1,false,false,false);
    float tw,th;
    cnc_text(c,"Record 43",9,false,16,0,0,180,40,0,0xffffffff,false,true,&tw,&th);
    if(c.commands.firstObject==stable || ![c.commands.firstObject.label.string isEqual:@"Record 43"]) return false;
    // An older frame still owns "small". A full page must fall back to
    // whole-label textures without overwriting any live geometry.
    cnc_begin(c,nil,320,160,1,false,false,false);
    for(int i=0;i<130;i++) {
        char text[16];
        int length=snprintf(text,sizeof(text),"Item %d",i);
        float w,h;
        cnc_text(c,text,length,false,16,0,0,180,40,0,0xffffffff,false,true,&w,&h);
    }
    NSArray *items=[cache prepare:c.commands scale:1];
    NSMutableIndexSet *slots=[NSMutableIndexSet indexSetWithIndex:small.first];
    for(id entry in items) {
        if([entry isKindOfClass:CNCGlyphLayer.class]) {
            CNCGlyphLayer *item=entry;
            if(item.page!=small.page || [slots containsIndex:item.first]) return false;
            [slots addIndex:item.first];
        } else if(![entry conformsToProtocol:@protocol(MTLTexture)]) return false;
    }
    return items.count==130 && slots.count==128;
}
#endif
