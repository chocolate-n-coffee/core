#include <metal_stdlib>
using namespace metal;

struct CanvasVertex {
    float2 position [[attribute(0)]];
    float3 uv_mode [[attribute(1)]];
    float4 color [[attribute(2)]];
};

struct CanvasFragment {
    float4 position [[position]];
    float3 uv_mode;
    float4 color;
};

vertex CanvasFragment canvas_vertex(CanvasVertex input [[stage_in]]) {
    return {float4(input.position, 0.0, 1.0), input.uv_mode, input.color};
}

fragment float4 canvas_fragment(CanvasFragment input [[stage_in]],
                                texture2d<float> atlas [[texture(0)]],
                                sampler atlas_sampler [[sampler(0)]]) {
    float4 texel = atlas.sample(atlas_sampler, input.uv_mode.xy);
    float3 rgb = mix(input.color.rgb * texel.a, texel.rgb, input.uv_mode.z);
    return float4(rgb * input.color.a, input.color.a * texel.a);
}
