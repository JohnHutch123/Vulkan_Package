#version 450
#extension GL_GOOGLE_include_directive : require
#include "LightingVertex.glsl"
// Public OBJ loader layout: position, colour, normal, UV, tangent, bitangent,
// per-instance ID. The world normal, origin-relative position and a headlight
// direction go to OBJ.frag for its SHADING modes; the tangent frame is
// retained for normal maps, not used yet.
// Variants (Shader Compile.bat): -DVG_DOUBLE for a double view-projection;
// -DVG_INSTANCED for a store whose instances also carry idtMatrix (OBJInst*);
// -DVG_STEREO for a window drawing a stereo pair (the two eyes' matrices).
#ifdef VG_DOUBLE
#extension GL_ARB_gpu_shader_fp64 : require
#define VG_MAT dmat4
#else
#define VG_MAT mat4
#endif
#ifdef VG_STEREO
#extension GL_EXT_multiview : require
layout(set = 0, binding = 0, std140) uniform ViewProjection { VG_MAT matrix[2]; } vp;
#define VG_VP vp.matrix[gl_ViewIndex]
#else
layout(set = 0, binding = 0, std140) uniform ViewProjection { VG_MAT matrix; } vp;
#define VG_VP vp.matrix
#endif
layout(location = 0) in vec3 inPosition;
layout(location = 1) in vec4 inColor;
layout(location = 2) in vec3 inNormal;
layout(location = 3) in vec2 inUV;
layout(location = 4) in vec3 inTangent;     // along +U, unit, perpendicular to the normal
layout(location = 5) in vec3 inBiTangent;   // along +V (normal x tangent, mirrored with the UVs)
layout(location = 6) in uvec2 inObjectID;
#ifdef VG_INSTANCED
layout(location = 7) in mat4 inInstanceMatrix;   // per instance, locations 7..10
#endif
layout(location = 0) out vec4 color;
layout(location = 1) out vec2 uv;
layout(location = 2) flat out uvec2 objectID;
// Positions and normals include the instance transform. Positions remain
// WorldOrigin-relative, matching the scene light buffer.
layout(location = 3) out vec3 normal;
layout(location = 4) out vec3 modelPosition;
layout(location = 5) out vec3 lightDir;
void main() {
#ifdef VG_INSTANCED
    vec4 position = inInstanceMatrix * vec4(inPosition, 1.0);
#else
    vec4 position = vec4(inPosition, 1.0);
#endif
#ifdef VG_DOUBLE
    gl_Position = vec4(VG_VP * dvec4(position));
#else
    gl_Position = VG_VP * position;
#endif
    gl_PointSize = 1.0;
    color = inColor;
    uv = inUV;
    objectID = inObjectID;
#ifdef VG_INSTANCED
    normal = vgTransformNormal(inInstanceMatrix, inNormal);
#else
    normal = inNormal;
#endif
    modelPosition = position.xyz;
    lightDir = vgHeadlightDirection(mat4(VG_VP));
}
