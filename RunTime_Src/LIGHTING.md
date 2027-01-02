# Lighting

`Vulkan_Components_Light` defines `TvgLightingMode`. Set `TvgObjectStore.LightingMode`
for generated PRO shaders and the supplied OBJ, glTF and DXF mesh shaders:

| Mode | Behaviour |
| --- | --- |
| `vlmUnlit` | Preserve the material, texture and vertex colour. |
| `vlmHeadlight` | Two-sided camera-aligned diffuse shading. |
| `vlmSceneLights` | Directional, point and spot lights from `Scene.Lights`. With no active lights, preserve the base colour. |

Stores default to `vlmSceneLights`. `AmbientLight` is a finite value clamped to
0..1, default 0.15. OBJ retains its historical 0.35 ambient default; its `Ambient`
property aliases `AmbientLight`. To retain OBJ's previous headlight appearance,
set `LightingMode := vlmHeadlight`. OBJ's separate `Shading` property still
selects flat or smooth normals; `osUnlit` forces unlit output.

Change store properties on the main thread. Connected pipelines rebuild when
the mode or ambient changes. Surface lighting requires normals and a triangle
topology. Lines and points without normals retain their existing appearance;
particles keep their own shaders. This is diffuse lighting with optional shadow mapping as described below,
without normal maps or metallic/roughness PBR.

PRO's `TvgShaderBuilder.Lighting` remains the hard enable switch. When enabled,
an attached object store owns mode and ambient; standalone pipelines use the
builder's `LightingMode` and `AmbientLight` properties.

## Shadows

`TvgRenderEngine.Shadows` (default off) draws a shadow from the scene's first
directional light with `CastShadows` set. `vgDirectionalLight(Direction,
Intensity, CastShadows)` makes one; add it to `TvgScene.Lights`:

```pascal
Scene.Lights.Add(vgDirectionalLight(TpvVector3D.Create(0.3, -0.5, -1)));
Renderer.Shadows := True;   // before activating, like SelectMode
```

Each frame a `Shadow` pass, ahead of the scene, draws every store that casts
into a depth map `ShadowMapSize` texels across (default 2048), from an
orthographic box fitted around the scene's data bounds
(`vgShadowLightMatrix`). Stores cast by default; set
`TvgObjectStore.CastShadows := False` for helpers such as a ground grid.
Only triangle stores with a depth test and a prebuilt `<BaseVertName>Shadow`
vertex shader cast: OBJ stores (and every store built with
`vgSetupShadedStore`) use `OBJShadow` / `OBJShadowInst`. Casters are not culled
by the camera, so a shadow from something off screen still lands in view.

The OBJ fragment shaders receive it: `ShadowMap.glsl` reads the map through a
compare sampler with a 3x3 filter, and `Lighting.glsl` (with `VG_SHADOWS`
defined) darkens the light the map was drawn from. That light has
`ConeAngles.z = 1` in its `TvgLightGPUData`. Only scene-light mode
(`vlmSceneLights`) shows shadows; headlight and unlit modes ignore them.

The shadow matrix (set 0, binding 3) and the map (binding 4) always exist,
whether `Shadows` is on or not, so the OBJ shaders' layout always matches.
With shadows off the map is 1x1, cleared to "lit", and never drawn. It rests in
`SHADER_READ_ONLY_OPTIMAL` between frames, so a renderer that records no
passes still reads it safely.

The shadow map uses its own compatible depth-only render pass, so both dynamic
and standard scene rendering support it, including the PRO comm-thread renderer.
Limits for now: one directional light and one map over the whole scene, so a
very large scene gets a coarse shadow.

The lookup itself, `vgShadowFactor`, is in `ShadowFactor.glsl`, written against
two names, `VG_SHADOW_DATA` (the shadow UBO's `mat4[2]`) and `VG_SHADOW_MAP`
(the `sampler2DShadow`). `ShadowMap.glsl` points them at its own declarations
for the prebuilt shaders. A shader generator embeds it with
`vgShadowFactorGLSL(DataExpression, MapName)`, defines `VG_SHADOWS`, and puts
both ahead of `vgLightingGLSL`.

## Environment (image-based lighting)

Light is worked out in linear units and the window shows it through an sRGB
format, which applies the display's gamma: a `TvgSwapChain` with `SRGB` set
(the default) takes the first 8-bit sRGB format in its `ImagesColorSpaces`
that the GPU offers (the linker fills that list with every surface format),
or in the surface's own list (`vgChooseSurfaceFormat`), even when, as on
Windows, `B8G8R8A8_UNORM` comes first. Set `SRGB` to False for a UNORM
window. In a UNORM window lit scenes look too dark
and too saturated.

The light all round the scene, which physically based shaders reflect and are
lit by: the way a polished metal gets its look. The renderer always has one:

```pascal
Renderer.EnvironmentFile      := 'C:\HDRI\studio_small_09_2k.hdr'; // '' = built-in studio
Renderer.EnvironmentIntensity := 1.0;   // at once
Renderer.EnvironmentRotation  := 45;    // degrees about up, at once
```

`EnvironmentFile` is an equirectangular panorama (twice as wide as high, the
zenith along the top): a Radiance `.hdr`, the usual HDRI download and the best
choice since its lights are many times brighter than white, or a BMP, PNG or
JPEG read as light up to 1. Empty (the default) is a built-in photographic
studio: a soft backdrop over a darker floor, a key softbox front left, a fill
on the right, a rim behind and a strip overhead. Changing the file deactivates
the renderer, like `Shadows`; intensity and rotation take effect at once. A
file that can't be read is reported through `vgMessageCenter` and the studio
used instead.

When the renderer is enabled `Vulkan_EnvironmentMap` (pure Pascal, no Vulkan)
builds, once per file for the program (`vgEnvironmentFor`):

- a cube map, RGBA 16-bit float, 128 texels a face, 6 mip levels: level 0 the
  environment, each smaller level importance-sampled with the GGX lobe of a
  rougher surface, so level `roughness * 5` is what a surface that rough
  reflects;
- nine spherical-harmonic coefficients for the diffuse light.

The cube is set 0 binding 5 (`samplerCube`), its parameters binding 6 (a UBO,
`vec4 data[16]`: the coefficients, the strength, the top mip level and the
world-to-map turn that applies `EnvironmentRotation` and the axis
convention). Both always exist, a 1x1 black cube until the renderer is
enabled. Shaders include `Environment.glsl` and call `vgEnvDiffuse(N)` and
`vgEnvSpecular(R, roughness)` (multiply the latter by the split-sum BRDF,
`F0 * A + B`). The PRO package's glTF materials use them; the OBJ shaders
don't.

To see the environment behind the scene, set the sky to environment mode:

```pascal
vgSkyBox(Scene).Mode            := skmEnvironment;   // Vulkan_SkyBox
vgSkyBox(Scene).EnvironmentBlur := 0;                // 0 sharp .. 1 fully rough
vgSkyBox(Scene).Visible         := True;
```

It shows the scene's first renderer's environment, turned and scaled the same
way (it reads the parameters at binding 6), from a cube of its own at about
the panorama's detail (`vgBuildBackgroundCube`, at most
`EnvironmentResolution` a face) since the lighting cube's 128 texels are too
soft for a background. The blur reads the lighting cube's rough levels.

## Transforms and ownership

Instanced normals use a shared cofactor transform, equivalent in direction to
the inverse transpose. It handles nonuniform scale and negative determinants
without a per-vertex matrix inverse. Singular transforms return a zero normal.
The fragment shader normalizes the interpolated result. Custom shader generators
using `GetShaderVertexNormalExpression` must also include `vgLightingVertexGLSL`.

Object-set loads assign scene-local light identities. Placement, unloading and
reloading use these identities, so lights with identical names and transforms
remain independently owned. Do not edit `TvgLight.Identity`; it is CPU ownership
metadata and is absent from `TvgLightGPUData`.

## Showing where the lights and cameras are

`TvgScene.LightsON` and `CamerasON` (published, default False) draw a small
wire shape at every light in `Lights` and every camera in `Cameras` except
the one the scene is drawn with. They show position and direction only:
LightsON does not change the lighting.

| Marker | Shape |
|---|---|
| Point light | small box with a ray out of each face |
| Spot light | small box with its cone out to the outer angle, inner angle as a circle |
| Directional light | flat panel with parallel arrows the way the light goes; with no position it stands off the data on the side the light comes from |
| Other (`ltNone`) | plain box |
| Camera | box behind the eye, lens opening the way it looks (straight when orthographic), fin on top for up |

Lights are drawn in their own colour, cameras in `CameraMarkerColor`. Size is
`MarkerSize` (default 0.03) times the diagonal of the data. The markers live
in `MarkerStore` (LINE_LIST, EditPreview shaders, depth tested), which is out
of `GetDataBounds` / `ZoomAll`, casts no shadow and cannot be picked. They
are rebuilt when a load ends, the scene is cleared, an object set moves, or a
camera is added, edited or made the default; call `UpdateMarkers` after
editing `Lights` yourself.

## Shader sources and deployment

`VulkanShaders/Lighting.glsl`, `LightingVertex.glsl` and `ShadowFactor.glsl` are the canonical sources
shared by both repositories. `LightingBuffer.glsl` declares the prebuilt shader
light buffer. Fragment specialization constants 10 (`VG_AMBIENT`) and 11
(`VG_LIGHTING_MODE`) are reserved for these surface shaders.

After changing the common functions, run:

```powershell
Tools/GenerateLightingInclude.ps1
Tools/GenerateLightingInclude.ps1 -Check
& 'VulkanShaders/Shader Compile.bat'
```

Rebuild PRO shaders against the matching public checkout using `VULKAN_PACKAGE`
or the standard sibling checkout layout. Ship the rebuilt SPIR-V files from both
repositories together. Generated shaders embed the checked-in Pascal includes;
deployed applications do not need the GLSL source files.

`LightOwnershipTest` covers identical lights across placement, reordering,
unload and reload. PRO's `DynamicRenderingGPUTest lighting` checks all three
modes for generated, OBJ, glTF and DXF shaders with nonuniform and mirrored
instances, plus live mode changes.
