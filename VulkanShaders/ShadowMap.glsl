// Shadow-map sampling for the canonical fragment lighting (Lighting.glsl,
// with VG_SHADOWS defined).  Include ShadowMatrix.glsl first.  The map is a
// depth image read through a compare sampler (LESS_OR_EQUAL, white border),
// so a lookup answers "lit" (1) or "in shadow" (0) and the hardware blends
// neighbouring texels.  With shadows off the renderer binds a 1x1 map and
// clears data[1].x, and every light is fully lit.
layout(set = 0, binding = 4) uniform sampler2DShadow vgShadowMap;

// 1 lit, 0 in shadow.  worldPos is WorldOrigin-relative, as the vertex
// shader passes it on.  N, the unit surface normal, is for a normal-offset
// lookup later; the depth bias here and the pass's slope bias stop a
// surface shadowing itself for now.
float vgShadowFactor(vec3 worldPos, vec3 N) {
    vec4 params = vgShadow.data[1][0];
    if (params.x < 0.5) return 1.0;
    float texel = params.w;
    vec4 clip = vgShadow.data[0] * vec4(worldPos, 1.0);
    vec3 ndc = clip.xyz / clip.w;
    vec2 uv = ndc.xy * 0.5 + 0.5;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))) || ndc.z > 1.0)
        return 1.0;   // outside the light's box: nothing there casts onto it
    float depth = ndc.z - params.z;
    // 3x3 percentage-closer filter: soft one-texel edges.
    float sum = 0.0;
    for (int y = -1; y <= 1; ++y)
        for (int x = -1; x <= 1; ++x)
            sum += texture(vgShadowMap, vec3(uv + vec2(x, y) * texel, depth));
    return sum / 9.0;
}
