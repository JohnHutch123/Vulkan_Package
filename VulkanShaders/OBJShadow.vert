#version 450
// Depth only, from the first shadow-casting directional light, for the
// renderer's Shadow pass.  The OBJ store layout's position (and with
// -DVG_INSTANCED its instance matrix); the other attributes are bound but
// not read.  No fragment shader: the pass writes depth only.
#extension GL_GOOGLE_include_directive : require
#include "ShadowMatrix.glsl"
layout(location = 0) in vec3 inPosition;
#ifdef VG_INSTANCED
layout(location = 7) in mat4 inInstanceMatrix;   // per instance, locations 7..10
#endif
void main() {
#ifdef VG_INSTANCED
    vec4 position = inInstanceMatrix * vec4(inPosition, 1.0);
#else
    vec4 position = vec4(inPosition, 1.0);
#endif
    gl_Position = vgShadow.data[0] * position;
    gl_PointSize = 1.0;
}
