{ Generated from VulkanShaders/Lighting.glsl. Run Tools/GenerateLightingInclude.ps1. }
  '// Canonical fragment lighting. Generated shaders embed the same source.' + #10 +
  '// The caller provides TvgLightGPUData and VG_LIGHTS (an array expression);' + #10 +
  '// with VG_SHADOWS defined, also vgShadowFactor (ShadowMap.glsl).' + #10 +
  'vec3 vgSafeNormal(vec3 value) {' + #10 +
  '    float n2 = dot(value, value);' + #10 +
  '    return n2 > 1e-20 ? value * inversesqrt(n2) : vec3(0.0);' + #10 +
  '}' + #10 +
  '' + #10 +
  'vec4 vgApplyLights(vec4 baseColor, vec3 normal, vec3 worldPos,' + #10 +
  '                   vec3 headlightDirection, int mode, float ambient) {' + #10 +
  '    if (mode == 0) return baseColor; // Unlit' + #10 +
  '    vec3 N = vgSafeNormal(normal);' + #10 +
  '    if (dot(N, N) == 0.0) return baseColor;' + #10 +
  '    if (mode == 1) { // Two-sided, camera-aligned headlight' + #10 +
  '        vec3 H = vgSafeNormal(headlightDirection);' + #10 +
  '        float d = dot(H, H) > 0.0 ? abs(dot(N, H)) : 1.0;' + #10 +
  '        return vec4(baseColor.rgb * (ambient + (1.0 - ambient) * d), baseColor.a);' + #10 +
  '    }' + #10 +
  '    vec3 lit = vec3(0.0);' + #10 +
  '    bool anyLight = false;' + #10 +
  '    for (int i = 0; i < VG_LIGHTS.length(); ++i) {' + #10 +
  '        TvgLightGPUData L = VG_LIGHTS[i];' + #10 +
  '        int type = int(L.DirectionType.w + 0.5);' + #10 +
  '        if (type < 1 || type > 3) continue;' + #10 +
  '        anyLight = true;' + #10 +
  '        vec3 toLight;' + #10 +
  '        float atten = 1.0;' + #10 +
  '        if (type == 1) toLight = -vgSafeNormal(L.DirectionType.xyz);' + #10 +
  '        else {' + #10 +
  '            vec3 d = L.PositionRange.xyz - worldPos;' + #10 +
  '            float dist = max(length(d), 1e-4);' + #10 +
  '            toLight = d / dist;' + #10 +
  '            atten = 1.0 / (dist * dist);' + #10 +
  '            float range = L.PositionRange.w;' + #10 +
  '            if (range > 0.0) {' + #10 +
  '                float r = dist / range;' + #10 +
  '                float w = clamp(1.0 - r * r * r * r, 0.0, 1.0);' + #10 +
  '                atten *= w * w;' + #10 +
  '            }' + #10 +
  '            if (type == 3) {' + #10 +
  '                float cd = dot(-toLight, vgSafeNormal(L.DirectionType.xyz));' + #10 +
  '                float outer = L.ConeAngles.y;' + #10 +
  '                float inner = max(L.ConeAngles.x, outer + 1e-4);' + #10 +
  '                atten *= smoothstep(outer, inner, cd);' + #10 +
  '            }' + #10 +
  '        }' + #10 +
  '#ifdef VG_SHADOWS' + #10 +
  '        // ConeAngles.z: this is the light the shadow map was drawn from.' + #10 +
  '        if (L.ConeAngles.z > 0.5) atten *= vgShadowFactor(worldPos, N);' + #10 +
  '#endif' + #10 +
  '        float NdotL = max(dot(N, toLight), 0.0);' + #10 +
  '        lit += L.ColorIntensity.rgb * L.ColorIntensity.w * NdotL * atten;' + #10 +
  '    }' + #10 +
  '    if (!anyLight) return baseColor;' + #10 +
  '    return vec4(baseColor.rgb * (ambient + lit), baseColor.a);' + #10 +
  '}' + #10;
