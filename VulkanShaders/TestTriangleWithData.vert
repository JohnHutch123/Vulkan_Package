#version 450
// Test triangle with vertex data (Tests\Test Vulkan): position, colour, UV,
// per-instance object ID.
// Variants (Shader Compile.bat): -DVG_DOUBLE for a double view-projection.
#ifdef VG_DOUBLE
#extension GL_ARB_gpu_shader_fp64 : require
#define VG_MAT dmat4
#else
#define VG_MAT mat4
#endif
// -DVG_STEREO for a window drawing a stereo pair (the two eyes' matrices).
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
layout(location = 2) in vec2 inTexCoord;
layout(location = 3) in uvec2 inObjID;     // per instance

layout(location = 0) out vec4 fragColor;
layout(location = 1) out vec2 fragTexCoord;
layout(location = 2) flat out uvec2 fragObjectID;

void main()
{
#ifdef VG_DOUBLE
    gl_Position = vec4(VG_VP * dvec4(inPosition, 1.0));
#else
    gl_Position = VG_VP * vec4(inPosition, 1.0);
#endif
    fragColor    = inColor;
    fragTexCoord = inTexCoord;
    fragObjectID = inObjID;
}
