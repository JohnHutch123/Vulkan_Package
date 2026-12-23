// vgShadowFactor, the shadow-map lookup.  The includer defines
// VG_SHADOW_DATA (the shadow UBO's two mat4s: the light's view-projection,
// then (on, unused, depth bias, texel) in [1][0]) and VG_SHADOW_MAP (the
// sampler2DShadow); ShadowMap.glsl does both for the prebuilt shaders.
// Generated shaders embed it with the names substituted (ShadowFactor.inc).
// 1 lit, 0 in shadow.  worldPos is WorldOrigin-relative, as the vertex
// shader passes it on; N is the unit surface normal.  Three things stop a
// lit surface shadowing itself ("acne"): the pass's slope-scaled depth bias,
// the small depth bias here, and looking the map up from a point moved out
// along the normal by two map texels, which covers the 3x3 filter's reach.
float vgShadowFactor(vec3 worldPos, vec3 N) {
    vec4 params = VG_SHADOW_DATA[1][0];
    if (params.x < 0.5) return 1.0;
    float texel = params.w;
    mat4 lightVP = VG_SHADOW_DATA[0];
    // One texel in world units: the box is 2 / |row 0| across.
    vec3 row0 = vec3(lightVP[0][0], lightVP[1][0], lightVP[2][0]);
    float worldTexel = 2.0 * texel / max(length(row0), 1e-20);
    vec4 clip = lightVP * vec4(worldPos + N * (2.0 * worldTexel), 1.0);
    vec3 ndc = clip.xyz / clip.w;
    vec2 uv = ndc.xy * 0.5 + 0.5;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))) || ndc.z > 1.0)
        return 1.0;   // outside the light's box: nothing there casts onto it
    float depth = ndc.z - params.z;
    // 3x3 percentage-closer filter: soft one-texel edges.
    float sum = 0.0;
    for (int y = -1; y <= 1; ++y)
        for (int x = -1; x <= 1; ++x)
            sum += texture(VG_SHADOW_MAP, vec3(uv + vec2(x, y) * texel, depth));
    return sum / 9.0;
}
