#import <QuartzCore/CATransaction.h>
#import "paint.h"
#import <simd/simd.h>

#ifdef CNC_SCROLL_BENCH
#import <mach/mach.h>
static uint64_t nowNS(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }
#define TIMER(name) uint64_t name=nowNS()
#else
#define TIMER(name)
#endif

// Rounded fills and borders are evaluated in logical units. Text textures
// contain premultiplied RGBA pixels from the same layout used for snapshots.
typedef struct { vector_float4 rect,color,info,clip; } Instance;
enum { TextureSlots = 16 };

static NSString *const shader =
@"#include <metal_stdlib>\nusing namespace metal;\n"
"struct Params {float4 rect,color,info,clip;};"
"struct Out {float4 position [[position]]; float2 uv; uint index [[flat]];};"
"vertex Out vertexMain(uint id [[vertex_id]],uint i [[instance_id]],device const Params* items [[buffer(0)]]) {"
" Params p=items[i]; float2 uv=float2(id&1,id>>1); float2 xy=(p.rect.xy+uv*p.rect.zw)/p.info.xy;"
" return {float4(xy*float2(2,-2)+float2(-1,1),0,1),uv,i}; }"
"void crop(float2 xy,float4 clip) {if(any(xy<clip.xy)||any(xy>=clip.zw)) discard_fragment();}"
"fragment float4 shape(Out in [[stage_in]],device const Params* items [[buffer(0)]]) {"
" Params p=items[in.index];"
" float r=abs(p.info.z); float2 q=abs(in.uv-0.5)*p.rect.zw-0.5*p.rect.zw+r;"
" float d=length(max(q,0.0))+min(max(q.x,q.y),0.0)-r;"
" if(p.info.z<0) {"
"   float2 v=max(q,0.0); v*=v;"
"   float norm=sqrt(sqrt(dot(v,v)))+min(max(q.x,q.y),0.0);"
"   d=norm-r;"
"   if(p.info.w>0 && 2*p.info.w<min(p.rect.z,p.rect.w)) {"
"     float inner=p.info.w<r ? norm-r+p.info.w : max(q.x,q.y)-r+p.info.w;"
"     d=max(d,-inner);"
"   }"
" } else if(p.info.w>0) d=max(d,-d-p.info.w);"
" float a=p.color.a*clamp(0.5-d/max(fwidth(d),0.001),0.0,1.0); crop(in.position.xy,p.clip); return float4(p.color.rgb*a,a); }"
"fragment float4 glyph(Out in [[stage_in]],device const Params* items [[buffer(0)]],"
" array<texture2d<float>,16> tex [[texture(0)]]) {"
" constexpr sampler s(filter::linear,address::clamp_to_edge);"
" crop(in.position.xy,items[in.index].clip); return tex[in.index].sample(s,in.uv,level(0)); }"
"struct Quad {float4 rect,uv;};"
"vertex Out layerVertex(uint id [[vertex_id]],uint i [[instance_id]],device const Params* items [[buffer(0)]],device const Quad* quads [[buffer(1)]]) {"
" Params p=items[i]; uint glyph=id/6;"
" if(glyph>=uint(p.info.w)) return {float4(0,0,0,1),float2(0),i};"
" Quad q=quads[uint(p.info.z)+glyph]; uint corner=id%6; if(corner>=3) corner=6-corner;"
" float2 uv=float2(corner&1,corner>>1); float2 xy=(p.rect.xy+q.rect.xy+uv*q.rect.zw)/p.info.xy;"
" return {float4(xy*float2(2,-2)+float2(-1,1),0,1),q.uv.xy+uv*q.uv.zw,i}; }"
"fragment float4 layerGlyph(Out in [[stage_in]],device const Params* items [[buffer(0)]],texture2d<float> page [[texture(0)]]) {"
" Params p=items[in.index]; constexpr sampler s(filter::linear,address::clamp_to_edge); crop(in.position.xy,p.clip);"
" float a=p.color.a*page.sample(s,in.uv,level(0)).r; return float4(p.color.rgb*a,a); }";

#ifdef CNC_GPU_SMOKE
static bool pixelsOK;
// An explicit probe for progress with the AppKit thread blocked.
static dispatch_semaphore_t committed;
void cnc_test_arm_worker(void) { committed=dispatch_semaphore_create(0); }
bool cnc_test_worker(void) {
    BOOL ok=dispatch_semaphore_wait(committed,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC))==0;
    return ok;
}
bool cnc_test_pixels(void) { return pixelsOK; }
#endif

@interface CNCRefreshClock : NSObject
@property(atomic) double last;
@end
@implementation CNCRefreshClock
@end

// Single-sample Metal fragments are evaluated at pixel centers. For a
// half-open edge x the first covered pixel i satisfies i + 0.5 >= x.
// The shader clip below enforces the same bounds for every pipeline,
// including atlas quads that extend beyond their label's layout box.
static CGRect sampleBounds(CGRect r,CGSize density) {
    CGFloat x=ceil(r.origin.x*density.width-0.5);
    CGFloat y=ceil(r.origin.y*density.height-0.5);
    return CGRectMake(x,y,ceil(CGRectGetMaxX(r)*density.width-0.5)-x,
                      ceil(CGRectGetMaxY(r)*density.height-0.5)-y);
}

// Move shapes across text only when they cannot write the same pixel.
// Preserve the relative order of labels and the original display list.
static NSArray<CNCPaint*> *batchCommands(NSArray<CNCPaint*> *commands,CGSize density) {
    NSMutableArray *result=nil;
    CGRect pending=CGRectNull;
    NSUInteger start=0;
    for(NSUInteger i=0;i<commands.count;i++) {
        CNCPaint *cmd=commands[i];
        if(cmd.label) {
            pending=CGRectUnion(pending,sampleBounds(cmd.rect,density));
            continue;
        }
        if(!CGRectIsNull(pending) && !CGRectIntersectsRect(pending,sampleBounds(cmd.rect,density))) {
            if(!result) {
                result=[NSMutableArray arrayWithCapacity:commands.count];
                for(NSUInteger j=0;j<start;j++) [result addObject:commands[j]];
            }
            [result addObject:cmd];
            continue;
        }
        if(result) {
            for(NSUInteger j=start;j<i;j++) if(commands[j].label) [result addObject:commands[j]];
            [result addObject:cmd];
        }
        start=i+1;
        pending=CGRectNull;
    }
    if(!result) return commands;
    for(NSUInteger j=start;j<commands.count;j++) if(commands[j].label) [result addObject:commands[j]];
    return result;
}

#ifdef CNC_GPU_SMOKE
bool cnc_test_batches(void) {
    CNCPaint *a=[CNCPaint new], *b=[CNCPaint new], *c=[CNCPaint new], *d=[CNCPaint new];
    a.label=c.label=[[NSAttributedString alloc] initWithString:@"item"];
    a.rect=CGRectMake(0,0,50,20);
    b.rect=c.rect=CGRectMake(0,20,50,20);
    d.rect=CGRectMake(10,10,5,5);
    CGSize one=CGSizeMake(1,1),two=CGSizeMake(2,2);
    if(![batchCommands(@[a,b,c,d],one) isEqualToArray:@[b,a,c,d]] ||
       ![batchCommands(@[d,a,b,c],one) isEqualToArray:@[d,b,a,c]]) return false;
    // Adjacent f32 cells can have a small logical intersection. A real
    // shared sample at a higher backing scale must still stop reordering.
    a.rect=CGRectMake(16.2f,0,5.4f,5);
    b.rect=CGRectMake(21.6f,0,5,5);
    if(![batchCommands(@[a,b],one) isEqualToArray:@[b,a]]) return false;
    a.rect=CGRectMake(0,0,4.4,5);
    b.rect=CGRectMake(4.1,0,5,5);
    return [batchCommands(@[a,b],one) isEqualToArray:@[b,a]] &&
           [batchCommands(@[a,b],two) isEqualToArray:@[a,b]] &&
           CGRectEqualToRect(sampleBounds(CGRectMake(0.5,0.5,2,2),one),CGRectMake(0,0,2,2));
}
#endif

@implementation CNCMetal {
    // Per-window FIFO. Only immutable display lists cross this boundary.
    dispatch_queue_t _render;
    CNCRefreshClock *_clock;
    CAMetalLayer *_layer;
    id<MTLCommandQueue> _queue;
    id<MTLRenderPipelineState> _shape,_glyph,_atlas;
    CNCLabelCache *_labels;
    CNCDrawableSource *_source;
    CNCReservation *_reservation;
    // Match the drawable source's in-flight limit. The queue completes in
    // submission order, so each slot is idle before the CPU reuses it.
    id<MTLBuffer> _instances[2];
    // Hold each geometry slot until the corresponding instance buffer
    // is safe to reuse. The encoder owns allocation and release.
    NSArray *_inFlight[2], *_geometry[2];
    CGSize _sizes[2];
    CGFloat _scales[2];
    NSUInteger _slot, _slots;
#ifdef CNC_SCROLL_BENCH
    NSUInteger _acquired;
    NSUInteger _retained;
    NSUInteger _frame,_hits,_misses,_written,_draws,_total;
    uint64_t _waitNS,_textureNS,_encodeNS,_limitNS,_acquisitionNS;
#endif
}
-(instancetype)initWithView:(NSView*)view animated:(BOOL)animated {
    if(!(self=[super init])) return nil;
    id<MTLDevice> device=MTLCreateSystemDefaultDevice();
    _render=dispatch_queue_create("cnc.metal.render",dispatch_queue_attr_make_with_qos_class(
        DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INTERACTIVE,0));
    _queue=[device newCommandQueue];
    NSError *error=nil;
    id<MTLLibrary> lib=[device newLibraryWithSource:shader options:nil error:&error];
    if(!lib || !_queue) { NSLog(@"CNC Metal: %@",error); return nil; }
    MTLRenderPipelineDescriptor *p=[MTLRenderPipelineDescriptor new];
    p.vertexFunction=[lib newFunctionWithName:@"vertexMain"];
    MTLRenderPipelineColorAttachmentDescriptor *a=p.colorAttachments[0];
    a.pixelFormat=MTLPixelFormatBGRA8Unorm; a.blendingEnabled=YES;
    a.sourceRGBBlendFactor=a.sourceAlphaBlendFactor=MTLBlendFactorOne;
    a.destinationRGBBlendFactor=a.destinationAlphaBlendFactor=MTLBlendFactorOneMinusSourceAlpha;
    p.fragmentFunction=[lib newFunctionWithName:@"shape"];
    _shape=[device newRenderPipelineStateWithDescriptor:p error:&error];
    p.fragmentFunction=[lib newFunctionWithName:@"glyph"];
    _glyph=[device newRenderPipelineStateWithDescriptor:p error:&error];
    p.vertexFunction=[lib newFunctionWithName:@"layerVertex"];
    p.fragmentFunction=[lib newFunctionWithName:@"layerGlyph"];
    _atlas=[device newRenderPipelineStateWithDescriptor:p error:&error];
    if(!_shape || !_glyph || !_atlas) { NSLog(@"CNC pipeline: %@",error); return nil; }
    _labels=[[CNCLabelCache alloc] initWithDevice:device];
    _layer=[CAMetalLayer layer]; _layer.device=device; _layer.pixelFormat=a.pixelFormat;
#ifdef CNC_GPU_SMOKE
    _layer.framebufferOnly=NO;
#endif
    _slots=animated?2:1;
    // A spare drawable allows acquisition while the compositor still
    // owns the previous image. GPU work remains bounded by _slots.
    _layer.maximumDrawableCount=3;
    _layer.frame=view.bounds; _layer.autoresizingMask=kCALayerWidthSizable|kCALayerHeightSizable;
    _source=[[CNCDrawableSource alloc] initWithLayer:_layer animated:animated];
    // Keep the base canvas below native glass views.
    [view.layer insertSublayer:_layer atIndex:0];
    return self;
}
// Both timestamps use the Core Animation host clock. Stale samples
// cannot predict the next refresh after a display change or a long idle.
-(double)refreshPhase:(double)period {
    if(!_clock) return -1;
    double age=CACurrentMediaTime()-_clock.last;
    return age>=0 && age<0.25 && period>0 ? fmod(age,period) : -1;
}
-(void)prefetch { [_source prefetch]; }
-(BOOL)beginFrame:(CGSize)size scale:(CGFloat)scale {
    TIMER(start);
    _reservation=[_source takeForSize:size scale:scale];
#ifdef CNC_SCROLL_BENCH
    // Include both the initial request and all polls for this frame.
    if(_acquired>=10) _acquisitionNS+=nowNS()-start;
    if(_reservation) _acquired++;
#endif
    return _reservation!=nil;
}

-(BOOL)present:(NSArray<CNCPaint*>*)commands size:(CGSize)size scale:(CGFloat)scale {
    CNCReservation *reservation=_reservation;
    _reservation=nil;
    BOOL interactive=self.interactive;
    self.interactive=NO;
    // Transaction presentation and snapshot handoff must be ordered with
    // AppKit on the main thread. Drain older commits before changing mode.
    BOOL handoff=_layer.superlayer.contents!=nil;
    BOOL synchronous=interactive || handoff;
#ifdef CNC_SIDEBAR_BENCH
    cnc_trace_frame(reservation);
#endif
    if(synchronous || _layer.presentsWithTransaction!=interactive) {
        [self drain];
        if(_layer.presentsWithTransaction!=interactive) _layer.presentsWithTransaction=interactive;
    }
    if(synchronous) {
        BOOL ok=[self encode:commands reservation:reservation size:size scale:scale interactive:interactive];
        if(ok && handoff) _layer.superlayer.contents=nil;
        return ok;
    }
    // The drawable reservation bounds queued work. No window, view,
    // or pointer into the Odin frame arena is borrowed by this commit.
    NSArray *scene=[commands copy];
    dispatch_async(_render,^{
        @autoreleasepool {
            if(![self encode:scene reservation:reservation size:size scale:scale interactive:NO])
                NSLog(@"CNC Metal could not encode a committed frame");
        }
    });
    return YES;
}

-(void)drain {
    dispatch_sync(_render,^{});
}

-(BOOL)encode:(NSArray<CNCPaint*>*)commands reservation:(CNCReservation*)reservation
         size:(CGSize)size scale:(CGFloat)scale interactive:(BOOL)interactive {
    id<CAMetalDrawable> drawable=reservation.drawable;
    CGSize pixels=CGSizeMake(drawable.texture.width,drawable.texture.height);
    TIMER(preparing);
    NSArray *textures=[_labels prepare:commands scale:scale];
    NSUInteger labelIndex=0;
    TIMER(prepared);
    CGSize density=CGSizeMake(pixels.width/size.width,pixels.height/size.height);
    commands=batchCommands(commands,density);
    MTLRenderPassDescriptor *pass=[MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture=drawable.texture;
    pass.colorAttachments[0].loadAction=MTLLoadActionClear;
    pass.colorAttachments[0].storeAction=MTLStoreActionStore;
    id<MTLCommandBuffer> buffer=[_queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder=[buffer renderCommandEncoderWithDescriptor:pass];
    if(!encoder) { return NO; }
    NSUInteger bytes=commands.count*sizeof(Instance);
    id<MTLBuffer> storage=_instances[_slot];
    // Match each persistent draw record with its immutable CPU command.
    // Backing changes, a resized buffer or skipped textures invalidate reuse.
    NSArray *prior=_geometry[_slot], *resources=_inFlight[_slot];
    if(_scales[_slot]!=scale || !CGSizeEqualToSize(_sizes[_slot],size)) prior=nil;
    if(storage.length<bytes) {
        prior=nil;
        storage=[_layer.device newBufferWithLength:(bytes+4095)&~4095UL options:MTLResourceStorageModeShared];
        if(!storage) { [encoder endEncoding]; return NO; }
        _instances[_slot]=storage;
    }
    NSUInteger slot=_slot;
    _scales[slot]=scale;
    _sizes[slot]=size;
    _geometry[slot]=commands;
    _inFlight[slot]=textures;
    _slot=(_slot+1)%_slots;
    Instance *items=storage.contents;
    NSUInteger count=0, first=0;
    id<MTLTexture> bound[TextureSlots];
    BOOL glyphs=NO;
    CNCGlyphLayer *batch=nil;
    NSUInteger longest=0;
    // Flush only contiguous runs. A texture array permits distinct labels
    // in the same draw without sorting overlapping commands.
    for(NSUInteger i=0;i<=commands.count;i++) {
        CNCPaint *cmd=i<commands.count?commands[i]:nil;
        id texture=cmd.label?textures[labelIndex++]:nil;
        if(texture==NSNull.null) {
            prior=nil;
            _geometry[slot]=nil;
            continue;
        }
        CNCGlyphLayer *layer=[texture isKindOfClass:CNCGlyphLayer.class]?texture:nil;
        if(count>first && (!cmd || batch.page!=layer.page || glyphs!=(texture!=nil) ||
                          (glyphs && !batch && count-first==TextureSlots))) {
            NSUInteger offset=first*sizeof(Instance);
            [encoder setRenderPipelineState:batch?_atlas:(glyphs?_glyph:_shape)];
            [encoder setVertexBuffer:storage offset:offset atIndex:0];
            [encoder setFragmentBuffer:storage offset:offset atIndex:0];
            if(batch) {
                [encoder setVertexBuffer:batch.quads offset:0 atIndex:1];
                [encoder setFragmentTexture:batch.page atIndex:0];
            } else if(glyphs) {
                for(NSUInteger j=count-first;j<TextureSlots;j++) bound[j]=bound[0];
                [encoder setFragmentTextures:bound withRange:NSMakeRange(0,TextureSlots)];
            }
            [encoder drawPrimitives:batch?MTLPrimitiveTypeTriangle:MTLPrimitiveTypeTriangleStrip
                        vertexStart:0 vertexCount:batch?longest*6:4 instanceCount:count-first];
            longest=0;
#ifdef CNC_SCROLL_BENCH
            if(_frame>=10) _draws++;
#endif
            first=count;
        }
        if(!cmd) break;
        batch=layer;
        if(layer) longest=MAX(longest,layer.count);
        glyphs=texture!=nil;
        if(glyphs && !layer) bound[count-first]=texture;
        if(i<prior.count && prior[i]==cmd &&
           (!texture || (labelIndex<=resources.count && resources[labelIndex-1]==texture))) {
#ifdef CNC_SCROLL_BENCH
            if(_frame>=10) _retained++;
#endif
            count++;
            continue;
        }
        CGRect r=cmd.rect,clip=cmd.clip;
        CGRect samples=sampleBounds(r,density);
        NSColor *c=glyphs && !layer?nil:cmd.color;
        Instance next={
            {r.origin.x,r.origin.y,r.size.width,r.size.height},
            {c.redComponent,c.greenComponent,c.blueComponent,c.alphaComponent},
            {size.width,size.height,layer?layer.first:cmd.radius,layer?layer.count:cmd.stroke},
            {MAX(samples.origin.x,floor(clip.origin.x*scale)),
             MAX(samples.origin.y,floor(clip.origin.y*scale)),
             MIN(CGRectGetMaxX(samples),ceil(CGRectGetMaxX(clip)*scale)),
             MIN(CGRectGetMaxY(samples),ceil(CGRectGetMaxY(clip)*scale))}
        };
        // Shared storage: unchanged records require no CPU write or blit.
        if(memcmp(&items[count],&next,sizeof(next))) {
            items[count]=next;
#ifdef CNC_SCROLL_BENCH
            if(_frame>=10) _written+=sizeof(next);
#endif
        }
        count++;
    }
#ifdef CNC_SCROLL_BENCH
    if(_frame>=10) _total+=count;
#endif
    [encoder endEncoding];
#ifdef CNC_GPU_SMOKE
    // The test reads these flags only after window teardown drains the queue.

    // Read the completed BGRA frame before presentation. No readback in app builds.
    NSUInteger width=drawable.texture.width,height=drawable.texture.height;
    NSUInteger row=(width*4+255)&~255UL;
    id<MTLBuffer> readback=[_layer.device newBufferWithLength:row*height options:MTLResourceStorageModeShared];
    id<MTLBlitCommandEncoder> blit=[buffer blitCommandEncoder];
    [blit copyFromTexture:drawable.texture sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0,0,0)
               sourceSize:MTLSizeMake(width,height,1) toBuffer:readback destinationOffset:0
      destinationBytesPerRow:row destinationBytesPerImage:row*height];
    [blit endEncoding];
#endif
    if(interactive) {
        // Capture only the per-window clock. A late callback must never
        // touch the host, which may already have closed.
        if(!_clock) _clock=[CNCRefreshClock new];
        CNCRefreshClock *clock=_clock;
        [drawable addPresentedHandler:^(id<MTLDrawable> shown) {
            if(shown.presentedTime>0) clock.last=shown.presentedTime;
        }];
    }
    if(!interactive) [buffer presentDrawable:drawable];
    TIMER(encoded);
#ifdef CNC_SCROLL_BENCH
    if(_frame>=10) {
        _waitNS+=_source.drawableNS;
        _encodeNS+=encoded-prepared;
        _limitNS+=_source.slotNS;
        _textureNS+=prepared-preparing;
        _hits+=_labels.hits;
        _misses+=_labels.misses;
    }
    if(++_frame==130) {
        task_vm_info_data_t info={0};
        mach_msg_type_number_t count=TASK_VM_INFO_COUNT;
        task_info(mach_task_self(),TASK_VM_INFO,(task_info_t)&info,&count);
        fprintf(stderr,"Instances %lu draws %lu changed bytes %lu of %lu\n",
            (unsigned long)_total,(unsigned long)_draws,(unsigned long)_written,(unsigned long)(_total*sizeof(Instance)));
        fprintf(stderr,"Reused GPU records %lu\n",(unsigned long)_retained);
        double divisor=(_frame-10)*1e6;
        fprintf(stderr,"Metal means (ms): drawable %.3f encode %.3f labels %.3f semaphore %.3f hits %lu misses %lu final footprint %.2f MiB UI acquisition %.4f ms\n",
            _waitNS/divisor,_encodeNS/divisor,_textureNS/divisor,_limitNS/divisor,
            (unsigned long)_hits,(unsigned long)_misses,info.phys_footprint/1048576.,_acquisitionNS/divisor);
    }
#endif
    [reservation submitTo:buffer];
#ifdef CNC_SIDEBAR_BENCH
    reservation.trace(drawable,buffer);
#endif
    [buffer commit];
    if(interactive) {
        // Transaction presentation needs the GPU work scheduled before
        // publishing the drawable. Never wait for GPU completion here.
        [buffer waitUntilScheduled];
        [drawable present];
        [CATransaction flush];
    }
#ifdef CNC_GPU_SMOKE
    [buffer waitUntilCompleted];
    if(!NSThread.isMainThread && buffer.status==MTLCommandBufferStatusCompleted && committed)
        dispatch_semaphore_signal(committed);
    unsigned char *data=readback.contents;
    NSUInteger bright=0, outside=0, longLine=0, shortLine=0;
    for(NSUInteger y=0;y<height;y++) for(NSUInteger x=0;x<width;x++) {
        if(data[y*row+x*4+1]>180) {
            if(y>=60*scale && y<84*scale && x>60*scale) longLine++;
            if(y>=90*scale && y<114*scale) {
                if(x>44*scale) outside++;
                else shortLine++;
            }
        }
        if(data[y*row+x*4]>180) {
            bright++;
            // The smoke scene clips its white label at 30 x 26 points.
            if(x>=ceil(30*scale) || y>=ceil(26*scale)) outside++;
        }
    }
    unsigned char *bg=data+row*(height/2)+4*(width/2);
    // Narrow stroked capsule in the smoke scene, with a clamped radius.
    // The stroke covers the top center but leaves the middle untouched.
    if(width<=220*scale || height<=85*scale) { pixelsOK=false; return YES; }
    unsigned char *edge=data+row*(NSUInteger)(80*scale)+4*(NSUInteger)(220*scale);
    unsigned char *inside=data+row*(NSUInteger)(85*scale)+4*(NSUInteger)(220*scale);
    pixelsOK=edge[2]==255 && inside[2]==180 &&
        buffer.status==MTLCommandBufferStatusCompleted && bright>20 && longLine>10 && shortLine>10 && !outside &&
        bg[0]==12 && bg[1]==50 && bg[2]==180 && bg[3]==255;
#endif
    return YES;
}
@end
