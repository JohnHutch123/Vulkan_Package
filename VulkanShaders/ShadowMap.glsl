// Shadow-map sampling for the canonical fragment lighting (Lighting.glsl,
// with VG_SHADOWS defined).  Include ShadowMatrix.glsl first.  The map is a
// depth image read through a compare sampler (LESS_OR_EQUAL, white border),
// so a lookup answers "lit" (1) or "in shadow" (0) and the hardware blends
// neighbouring texels.  With shadows off the renderer binds a 1x1 map and
// clears data[1].x, and every light is fully lit.
layout(set = 0, binding = 4) uniform sampler2DShadow vgShadowMap;

// ShadowFactor.glsl reads the matrices and the map through these two names,
// so generated shaders can point them at their own declarations
// (vgShadowFactorGLSL in Vulkan_Components_Light).
#define VG_SHADOW_DATA vgShadow.data
#define VG_SHADOW_MAP vgShadowMap
#include "ShadowFactor.glsl"
