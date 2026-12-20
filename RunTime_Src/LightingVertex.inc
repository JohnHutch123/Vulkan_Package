{ Generated from VulkanShaders/LightingVertex.glsl. Run Tools/GenerateLightingInclude.ps1. }
  '// Inverse-transpose normal direction via cofactors. Normalization happens' + #10 +
  '// in the fragment shader, so no matrix inverse or determinant division is' + #10 +
  '// needed per vertex. The determinant sign also handles mirrored instances.' + #10 +
  'vec3 vgTransformNormal(mat4 transform, vec3 normal) {' + #10 +
  '    mat3 M = mat3(transform);' + #10 +
  '    float scale = max(max(length(M[0]), length(M[1])), length(M[2]));' + #10 +
  '    if (scale <= 0.0) return vec3(0.0);' + #10 +
  '    M /= scale;' + #10 +
  '    mat3 C = mat3(cross(M[1], M[2]), cross(M[2], M[0]), cross(M[0], M[1]));' + #10 +
  '    float det = dot(M[0], C[0]);' + #10 +
  '    vec3 result = sign(det) * (C * normal);' + #10 +
  '    float largest = max(max(abs(result.x), abs(result.y)), abs(result.z));' + #10 +
  '    return largest > 0.0 ? result / largest : vec3(0.0);' + #10 +
  '}' + #10 +
  '' + #10 +
  'vec3 vgHeadlightDirection(mat4 viewProjection) {' + #10 +
  '    vec3 direction = vec3(viewProjection[0][3], viewProjection[1][3], viewProjection[2][3]);' + #10 +
  '    if (dot(direction, direction) < 1e-20)' + #10 +
  '        direction = vec3(viewProjection[0][2], viewProjection[1][2], viewProjection[2][2]);' + #10 +
  '    return direction;' + #10 +
  '}' + #10;
