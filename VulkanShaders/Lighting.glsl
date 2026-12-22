// Canonical fragment lighting. Generated shaders embed the same source.
// The caller provides TvgLightGPUData and VG_LIGHTS (an array expression);
// with VG_SHADOWS defined, also vgShadowFactor (ShadowMap.glsl).
vec3 vgSafeNormal(vec3 value) {
    float n2 = dot(value, value);
    return n2 > 1e-20 ? value * inversesqrt(n2) : vec3(0.0);
}

vec4 vgApplyLights(vec4 baseColor, vec3 normal, vec3 worldPos,
                   vec3 headlightDirection, int mode, float ambient) {
    if (mode == 0) return baseColor; // Unlit
    vec3 N = vgSafeNormal(normal);
    if (dot(N, N) == 0.0) return baseColor;
    if (mode == 1) { // Two-sided, camera-aligned headlight
        vec3 H = vgSafeNormal(headlightDirection);
        float d = dot(H, H) > 0.0 ? abs(dot(N, H)) : 1.0;
        return vec4(baseColor.rgb * (ambient + (1.0 - ambient) * d), baseColor.a);
    }
    vec3 lit = vec3(0.0);
    bool anyLight = false;
    for (int i = 0; i < VG_LIGHTS.length(); ++i) {
        TvgLightGPUData L = VG_LIGHTS[i];
        int type = int(L.DirectionType.w + 0.5);
        if (type < 1 || type > 3) continue;
        anyLight = true;
        vec3 toLight;
        float atten = 1.0;
        if (type == 1) toLight = -vgSafeNormal(L.DirectionType.xyz);
        else {
            vec3 d = L.PositionRange.xyz - worldPos;
            float dist = max(length(d), 1e-4);
            toLight = d / dist;
            atten = 1.0 / (dist * dist);
            float range = L.PositionRange.w;
            if (range > 0.0) {
                float r = dist / range;
                float w = clamp(1.0 - r * r * r * r, 0.0, 1.0);
                atten *= w * w;
            }
            if (type == 3) {
                float cd = dot(-toLight, vgSafeNormal(L.DirectionType.xyz));
                float outer = L.ConeAngles.y;
                float inner = max(L.ConeAngles.x, outer + 1e-4);
                atten *= smoothstep(outer, inner, cd);
            }
        }
#ifdef VG_SHADOWS
        // ConeAngles.z: this is the light the shadow map was drawn from.
        if (L.ConeAngles.z > 0.5) atten *= vgShadowFactor(worldPos, N);
#endif
        float NdotL = max(dot(N, toLight), 0.0);
        lit += L.ColorIntensity.rgb * L.ColorIntensity.w * NdotL * atten;
    }
    if (!anyLight) return baseColor;
    return vec4(baseColor.rgb * (ambient + lit), baseColor.a);
}
