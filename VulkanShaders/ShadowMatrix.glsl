// The shadow of the first directional light that casts one
// (TvgRenderEngine.Shadows).  Written by TvgRenderEngine.SetShadowData.
//   data[0]     light view-projection: WorldOrigin-relative positions to
//               Vulkan clip space (depth 0..1), orthographic
//   data[1][0]  x 1 when shadows are on, else 0; y unused;
//               z depth bias in light depth units; w one texel in UV
layout(set = 0, binding = 3, std140) uniform ShadowMatrix { mat4 data[2]; } vgShadow;
