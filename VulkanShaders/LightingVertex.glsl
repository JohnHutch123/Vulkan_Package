// Inverse-transpose normal direction via cofactors. Normalization happens
// in the fragment shader, so no matrix inverse or determinant division is
// needed per vertex. The determinant sign also handles mirrored instances.
vec3 vgTransformNormal(mat4 transform, vec3 normal) {
    mat3 M = mat3(transform);
    float scale = max(max(length(M[0]), length(M[1])), length(M[2]));
    if (scale <= 0.0) return vec3(0.0);
    M /= scale;
    mat3 C = mat3(cross(M[1], M[2]), cross(M[2], M[0]), cross(M[0], M[1]));
    float det = dot(M[0], C[0]);
    vec3 result = sign(det) * (C * normal);
    float largest = max(max(abs(result.x), abs(result.y)), abs(result.z));
    return largest > 0.0 ? result / largest : vec3(0.0);
}

vec3 vgHeadlightDirection(mat4 viewProjection) {
    vec3 direction = vec3(viewProjection[0][3], viewProjection[1][3], viewProjection[2][3]);
    if (dot(direction, direction) < 1e-20)
        direction = vec3(viewProjection[0][2], viewProjection[1][2], viewProjection[2][2]);
    return direction;
}
