struct TvgLightGPUData {
    vec4 PositionRange;
    vec4 DirectionType;
    vec4 ColorIntensity;
    vec4 ConeAngles;
};
layout(set = 0, binding = 2, std430) readonly buffer LightsBlock {
    TvgLightGPUData values[];
} Lights;
#define VG_LIGHTS Lights.values
layout(constant_id = 11) const int VG_LIGHTING_MODE = 2;
layout(constant_id = 10) const float VG_AMBIENT = 0.15;
