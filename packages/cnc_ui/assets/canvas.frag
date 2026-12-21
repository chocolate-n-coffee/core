#version 450

layout(set = 2, binding = 0) uniform sampler2D atlas;
layout(location = 0) in vec3 uv_mode;
layout(location = 1) in vec4 color;
layout(location = 0) out vec4 result;

void main() {
    vec4 texel = texture(atlas, uv_mode.xy);
    vec3 rgb = mix(color.rgb * texel.a, texel.rgb, uv_mode.z);
    result = vec4(rgb * color.a, color.a * texel.a);
}
