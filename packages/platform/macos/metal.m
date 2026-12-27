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
static NSString *const shader =
@"#include <metal_stdlib>\nusing namespace metal;\n"
"struct Params {float4 rect,color,info;};"
"struct Out {float4 position [[position]]; float2 uv;};"
"vertex Out vertexMain(uint id [[vertex_id]],constant Params& p [[buffer(0)]]) {"
" float2 uv=float2(id&1,id>>1); float2 xy=(p.rect.xy+uv*p.rect.zw)/p.info.xy;"
" return {float4(xy*float2(2,-2)+float2(-1,1),0,1),uv}; }"
"fragment float4 shape(Out in [[stage_in]],constant Params& p [[buffer(0)]]) {"
" float r=p.info.z; float2 q=abs(in.uv-0.5)*p.rect.zw-0.5*p.rect.zw+r;"
" float d=length(max(q,0.0))+min(max(q.x,q.y),0.0)-r;"
" if(p.info.w>0) d=max(d,-d-p.info.w);"
" float a=p.color.a*clamp(0.5-d/max(fwidth(d),0.001),0.0,1.0); return float4(p.color.rgb*a,a); }"
"fragment float4 glyph(Out in [[stage_in]],texture2d<float> tex [[texture(0)]]) {"
" constexpr sampler s(filter::linear,address::clamp_to_edge); return tex.sample(s,in.uv); }";

#ifdef CNC_GPU_SMOKE
static bool pixelsOK;
bool cnc_test_pixels(void) { return pixelsOK; }
#endif

@implementation CNCMetal {
    CAMetalLayer *_layer;
    id<MTLCommandQueue> _queue;
    id<MTLRenderPipelineState> _shape,_glyph;
    CNCLabelCache *_labels;
    CNCDrawableSource *_source;
    id<CAMetalDrawable> _drawable;
#ifdef CNC_SCROLL_BENCH
    NSUInteger _frame,_hits,_misses;
    uint64_t _waitNS,_textureNS,_encodeNS,_limitNS,_acquisitionNS;
#endif
}
-(instancetype)initWithView:(NSView*)view animated:(BOOL)animated {
    if(!(self=[super init])) return nil;
    id<MTLDevice> device=MTLCreateSystemDefaultDevice();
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
    if(!_shape || !_glyph) { NSLog(@"CNC pipeline: %@",error); return nil; }
    _labels=[[CNCLabelCache alloc] initWithDevice:device];
    _layer=[CAMetalLayer layer]; _layer.device=device; _layer.pixelFormat=a.pixelFormat;
#ifdef CNC_GPU_SMOKE
    _layer.framebufferOnly=NO;
#endif
    _layer.maximumDrawableCount=animated?3:2;
    _layer.frame=view.bounds; _layer.autoresizingMask=kCALayerWidthSizable|kCALayerHeightSizable;
    _source=[[CNCDrawableSource alloc] initWithLayer:_layer animated:animated];
    // Keep the base canvas below native glass views.
    [view.layer insertSublayer:_layer atIndex:0];
    return self;
}
-(BOOL)beginFrame:(CGSize)size scale:(CGFloat)scale {
    TIMER(start);
    _drawable=[_source takeForSize:size scale:scale];
#ifdef CNC_SCROLL_BENCH
    // Include both the initial request and all polls for this frame.
    if(_frame>=10) _acquisitionNS+=nowNS()-start;
#endif
    return _drawable!=nil;
}

-(BOOL)present:(NSArray<CNCPaint*>*)commands size:(CGSize)size scale:(CGFloat)scale {
    id<CAMetalDrawable> drawable=_drawable;
    _drawable=nil;
    CGSize pixels=CGSizeMake(drawable.texture.width,drawable.texture.height);
    TIMER(preparing);
    NSArray *textures=[_labels prepare:commands scale:scale];
    NSUInteger labelIndex=0;
    TIMER(prepared);
    MTLRenderPassDescriptor *pass=[MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture=drawable.texture;
    pass.colorAttachments[0].loadAction=MTLLoadActionClear;
    pass.colorAttachments[0].storeAction=MTLStoreActionStore;
    id<MTLCommandBuffer> buffer=[_queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder=[buffer renderCommandEncoderWithDescriptor:pass];
    if(!encoder) { [_source releaseSlotAfter:nil]; return NO; }
    for(CNCPaint *cmd in commands) {
        id texture=cmd.label?textures[labelIndex++]:nil;
        if(texture==NSNull.null) continue;
        CGRect r=cmd.rect,clip=cmd.clip;
        NSUInteger x=floor(clip.origin.x*scale),y=floor(clip.origin.y*scale);
        NSUInteger right=MIN(pixels.width,ceil(CGRectGetMaxX(clip)*scale));
        NSUInteger bottom=MIN(pixels.height,ceil(CGRectGetMaxY(clip)*scale));
        if(right<=x || bottom<=y) continue;
        [encoder setScissorRect:(MTLScissorRect){x,y,right-x,bottom-y}];
        NSColor *c=cmd.color;
        vector_float4 params[3]={{r.origin.x,r.origin.y,r.size.width,r.size.height},
            {c.redComponent,c.greenComponent,c.blueComponent,c.alphaComponent},
            {size.width,size.height,cmd.radius,cmd.stroke}};
        [encoder setVertexBytes:params length:sizeof(params) atIndex:0];
        if(cmd.label) {
            [encoder setRenderPipelineState:_glyph];
            [encoder setFragmentTexture:texture atIndex:0];
        } else {
            [encoder setRenderPipelineState:_shape];
            [encoder setFragmentBytes:params length:sizeof(params) atIndex:0];
        }
        [encoder drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
    }
    [encoder endEncoding];
#ifdef CNC_GPU_SMOKE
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
    [buffer presentDrawable:drawable];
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
        double divisor=(_frame-10)*1e6;
        fprintf(stderr,"Metal means (ms): drawable %.3f encode %.3f labels %.3f semaphore %.3f hits %lu misses %lu final footprint %.2f MiB UI acquisition %.4f ms\n",
            _waitNS/divisor,_encodeNS/divisor,_textureNS/divisor,_limitNS/divisor,
            (unsigned long)_hits,(unsigned long)_misses,info.phys_footprint/1048576.,_acquisitionNS/divisor);
    }
#endif
    [_source releaseSlotAfter:buffer];
    [buffer commit];
#ifdef CNC_GPU_SMOKE
    [buffer waitUntilCompleted];
    unsigned char *data=readback.contents;
    NSUInteger bright=0;
    for(NSUInteger y=0;y<height;y++) for(NSUInteger x=0;x<width;x++) {
        if(data[y*row+x*4]>180) bright++;
    }
    unsigned char *bg=data+row*(height/2)+4*(width/2);
    pixelsOK=buffer.status==MTLCommandBufferStatusCompleted && bright>20 &&
        bg[0]==12 && bg[1]==50 && bg[2]==180 && bg[3]==255;
#endif
    if(_layer.superlayer.contents) _layer.superlayer.contents=nil;
    return YES;
}
@end
