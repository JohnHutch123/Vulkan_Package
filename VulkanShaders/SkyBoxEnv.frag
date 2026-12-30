#version 450
// Sky in environment mode (Vulkan_SkyBox.pas, skmEnvironment): the
// renderer's environment (EnvironmentFile, or the built-in studio) behind
// the scene, turned by EnvironmentRotation and as bright as
// EnvironmentIntensity, so it lines up with what the models reflect.
// No sun, moon or twilight.  Vertex shader: SkyBox.vert.
//
//   EnvSky     the panorama as a cube at about its own detail, with mip
//              levels for a wide view (vgBuildBackgroundCube); in the
//              map's axes, like vgEnvMap
//   vgEnvMap   the renderer's GGX-prefiltered cube (Environment.glsl):
//              its rough levels are the blur
#extension GL_GOOGLE_include_directive : require
#include "Environment.glsl"

layout(set = 1, binding = 0) uniform samplerCube EnvSky;

layout(location = 0) in vec2 fragNDC;
layout(location = 1) flat in vec3 fragRow0;
layout(location = 2) flat in vec3 fragRow1;
layout(location = 3) flat in vec3 fragRow2;
layout(location = 4) flat in vec3 fragRow3;
layout(location = 5) flat in vec4 fragParams;    // blur 0..1, unused, tone map, EnvSky holds the panorama
layout(location = 6) flat in vec3 fragSunDir;    // unused
layout(location = 7) flat in vec3 fragMoonDir;   // unused
layout(location = 8) flat in vec3 fragSizes;     // brightness, unused, unused

layout(location = 0) out vec4 outColor;

// Khronos PBR Neutral tone mapping, as the glTF materials use it: colours
// up to 0.76 pass (nearly) unchanged, brighter ones roll off to white.
vec3 skyToneMapNeutral(vec3 color) {
    const float startCompression = 0.8 - 0.04;
    const float desaturation = 0.15;
    float x = min(color.r, min(color.g, color.b));
    float offset = x < 0.08 ? x - 6.25 * x * x : 0.04;
    color -= offset;
    float peak = max(color.r, max(color.g, color.b));
    if (peak < startCompression) return color;
    const float d = 1.0 - startCompression;
    float newPeak = 1.0 - d * d / (peak + d - startCompression);
    color *= newPeak / peak;
    float g = 1.0 - 1.0 / (desaturation * (peak - newPeak) + 1.0);
    return mix(color, vec3(newPeak), g);
}

void main()
{
    // The world direction through this pixel - as SkyBox.frag works it out.
    vec3 d = cross(fragRow0 - fragNDC.x * fragRow3, fragRow1 - fragNDC.y * fragRow3);
    float front = dot(fragRow3, d);
    if (dot(fragRow3, fragRow3) < 1e-12)
        front = dot(fragRow2, d);
    if (front < 0.0)
        d = -d;
    float len = length(d);
    d = (len > 0.0) ? d / len : vec3(0.0, 1.0, 0.0);

    // Into the environment's own axes: EnvironmentRotation and the axis
    // convention, the turn the models' reflections use.
    vec3  m    = vgEnvToMap(d);
    float blur = clamp(fragParams.x, 0.0, 1.0);

    // The blurred environment: the prefiltered cube at the roughness the
    // blur asks for (the Khronos viewer's background blur).  Black until
    // the renderer has built it.
    vec3 col = vec3(0.0);
    if (vgEnvAvailable())
        col = textureLod(vgEnvMap, m, blur * vgEnv.data[9].y).rgb;
    if (fragParams.w > 0.5)
    {
        // Sharp: the panorama at its own detail, the mip level picked from
        // the pixel's footprint (a cube has no seam to upset it).  Faded
        // into the blurred one over the first part of the blur, or alone
        // while there is no blurred one.
        vec3  sharp = texture(EnvSky, m).rgb;
        float t     = vgEnvAvailable() ? smoothstep(0.0, 0.2, blur) : 0.0;
        col = mix(sharp, col, t);
    }

    // Brightness: EnvironmentIntensity, then the sky's own.
    col *= vgEnv.data[9].x * fragSizes.x;

    if (fragParams.z > 0.5)
        col = skyToneMapNeutral(max(col, vec3(0.0)));

    outColor = vec4(col, 1.0);
}
