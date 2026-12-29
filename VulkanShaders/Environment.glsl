// Image-based lighting: the light all round the scene
// (TvgRenderEngine.EnvironmentFile, Vulkan_EnvironmentMap), set 0
// bindings 5 and 6, always present.
//
//   vgEnvMap      a cube map, prefiltered for GGX: mip level
//                 roughness * data[9].y holds the environment as a surface
//                 that rough reflects it
//   data[0..8]    the diffuse light's coefficients (rgb), in the map's axes
//   data[9]       x strength (EnvironmentIntensity), y the cube's top mip
//                 level, z 1 once a cube is there (0: none yet, black)
//   data[10..12]  rows of the turn from world directions to the map's
//                 (EnvironmentRotation and the axis convention)
//
// Both functions return light in the units the scene lights use (a white
// matte surface facing a light of 1 reads 1), times the strength.
layout(set = 0, binding = 5) uniform samplerCube vgEnvMap;
layout(set = 0, binding = 6, std140) uniform EnvironmentParams { vec4 data[16]; } vgEnv;

vec3 vgEnvToMap(vec3 aWorld) {
    return vec3(dot(vgEnv.data[10].xyz, aWorld),
                dot(vgEnv.data[11].xyz, aWorld),
                dot(vgEnv.data[12].xyz, aWorld));
}

// True once a cube has been built (the renderer is enabled).
bool vgEnvAvailable() {
    return vgEnv.data[9].z > 0.5;
}

// The diffuse light arriving at a surface with world normal aN (unit).
vec3 vgEnvDiffuse(vec3 aN) {
    vec3 n = vgEnvToMap(aN);
    vec3 c = vgEnv.data[0].rgb
           + vgEnv.data[1].rgb * n.y
           + vgEnv.data[2].rgb * n.z
           + vgEnv.data[3].rgb * n.x
           + vgEnv.data[4].rgb * (n.x * n.y)
           + vgEnv.data[5].rgb * (n.y * n.z)
           + vgEnv.data[6].rgb * (3.0 * n.z * n.z - 1.0)
           + vgEnv.data[7].rgb * (n.x * n.z)
           + vgEnv.data[8].rgb * (n.x * n.x - n.y * n.y);
    return max(c, vec3(0.0)) * vgEnv.data[9].x;
}

// The light reflected along world direction aR by a surface of perceptual
// roughness aRoughness (0..1, the glTF value): to be multiplied by the
// split-sum BRDF term (F0 * A + B).
vec3 vgEnvSpecular(vec3 aR, float aRoughness) {
    float lod = clamp(aRoughness, 0.0, 1.0) * vgEnv.data[9].y;
    return textureLod(vgEnvMap, vgEnvToMap(aR), lod).rgb * vgEnv.data[9].x;
}
