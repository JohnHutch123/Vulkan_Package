#version 450
// A stereo pair for red/cyan glasses (Vulkan_StereoComposite): red is the
// left eye's brightness, green and blue are the right eye's own.  Taking only
// the left eye's red would make a blue or green object vanish from that eye.
layout(set = 0, binding = 0) uniform sampler2DArray eyes;
layout(push_constant) uniform Window {
    vec4 map;        // window pixel -> image, 0..1: scale x, y, unused
} window;
layout(location = 0) out vec4 outColor;

void main()
{
    vec2 uv    = gl_FragCoord.xy * window.map.xy;
    vec3 left  = textureLod(eyes, vec3(uv, 0.0), 0.0).rgb;
    vec3 right = textureLod(eyes, vec3(uv, 1.0), 0.0).rgb;
    outColor = vec4(dot(left, vec3(0.299, 0.587, 0.114)), right.gb, 1.0);
}
