{ Generated from VulkanShaders/ShadowFactor.glsl. Run Tools/GenerateLightingInclude.ps1. }
  '// vgShadowFactor, the shadow-map lookup.  The includer defines' + #10 +
  '// VG_SHADOW_DATA (the shadow UBO''s two mat4s: the light''s view-projection,' + #10 +
  '// then (on, unused, depth bias, texel) in [1][0]) and VG_SHADOW_MAP (the' + #10 +
  '// sampler2DShadow); ShadowMap.glsl does both for the prebuilt shaders.' + #10 +
  '// Generated shaders embed it with the names substituted (ShadowFactor.inc).' + #10 +
  '// 1 lit, 0 in shadow.  worldPos is WorldOrigin-relative, as the vertex' + #10 +
  '// shader passes it on; N is the unit surface normal.  Three things stop a' + #10 +
  '// lit surface shadowing itself ("acne"): the pass''s slope-scaled depth bias,' + #10 +
  '// the small depth bias here, and looking the map up from a point moved out' + #10 +
  '// along the normal by two map texels, which covers the 3x3 filter''s reach.' + #10 +
  'float vgShadowFactor(vec3 worldPos, vec3 N) {' + #10 +
  '    vec4 params = VG_SHADOW_DATA[1][0];' + #10 +
  '    if (params.x < 0.5) return 1.0;' + #10 +
  '    float texel = params.w;' + #10 +
  '    mat4 lightVP = VG_SHADOW_DATA[0];' + #10 +
  '    // One texel in world units: the box is 2 / |row 0| across.' + #10 +
  '    vec3 row0 = vec3(lightVP[0][0], lightVP[1][0], lightVP[2][0]);' + #10 +
  '    float worldTexel = 2.0 * texel / max(length(row0), 1e-20);' + #10 +
  '    vec4 clip = lightVP * vec4(worldPos + N * (2.0 * worldTexel), 1.0);' + #10 +
  '    vec3 ndc = clip.xyz / clip.w;' + #10 +
  '    vec2 uv = ndc.xy * 0.5 + 0.5;' + #10 +
  '    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))) || ndc.z > 1.0)' + #10 +
  '        return 1.0;   // outside the light''s box: nothing there casts onto it' + #10 +
  '    float depth = ndc.z - params.z;' + #10 +
  '    // 3x3 percentage-closer filter: soft one-texel edges.' + #10 +
  '    float sum = 0.0;' + #10 +
  '    for (int y = -1; y <= 1; ++y)' + #10 +
  '        for (int x = -1; x <= 1; ++x)' + #10 +
  '            sum += texture(VG_SHADOW_MAP, vec3(uv + vec2(x, y) * texel, depth));' + #10 +
  '    return sum / 9.0;' + #10 +
  '}' + #10;
