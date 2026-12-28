# VulkanShaders

Hand-built GLSL shaders for the public package (sources, and the compiled
`.spv` files).

## Where the package looks for them

Only in this folder. `ShaderFolderPath` (`RunTime_Src/Vulkan_Components.pas`)
starts out empty and is filled in with this folder - the `VulkanShaders` whose
sibling `RunTime_Src` holds `Vulkan_Components.pas` - found by walking up from:

1. the module the package is in (the exe it is linked into, or its BPL)
2. the exe
3. the current directory

At each level both `<dir>\VulkanShaders` and a sibling checkout's
`<dir>\Vulkan_Package\VulkanShaders` are tried, so builds anywhere in this
checkout (the IDE's `Tests\Test Vulkan\23.0\Win64\Debug`, `Tests\Win32`) and in
another project's checkout beside it find this folder with no setup.
Failing those, a `VulkanShaders` folder next to the exe is used (a deployed
application: ship this folder beside it).

In the IDE the BPLs live outside the checkout, so the design package finds the
folder from the projects open in the IDE (above or beside them), then from the
IDE library path, the first time a shader is looked up.

`TvgShaderModule` resolves a shader file name with `vgFindShaderFile`: this
folder itself, then its subfolders. ProgramData, Program Files, Documents, TEMP
and the exe folder are not searched. Found paths are cached (and re-checked to
still exist); a miss is not cached, so a shader added later is found.
`vgClearShaderFileCache` forgets the cache. A missing shader is reported with
its name and the folders searched (`CustomAssert`: logged, and raised in
`DEBUG` builds).

To use another folder, set it before any shader module is enabled (setting it
back to `''` finds this folder again):

```pascal
ShaderFolderPath := 'D:\MyApp\Shaders\';
```

Another package's own shaders go in
`AdditionalShaderFolders`, searched after `ShaderFolderPath`:

```pascal
AdditionalShaderFolders := ['D:\MyPackage\VulkanShaders'];
```

Shaders generated at run time (by a `TvgBaseShaderBuilder` descendant) are
written to `ShaderFolderPath`, i.e. into this folder.

## Compiling

Run `Shader Compile.bat` (set `NOPAUSE=1` to skip its closing pause). It
compiles every shader in this folder in place with `glslangValidator` and checks
each with `spirv-val` (both from `%VULKAN_SDK%\Bin`), and reports any that fail.
Shaders can also be compiled at run time by `Vulkan_Components_ShaderCompiler`.

### Prebuilt shader variants

Each prebuilt shader is a single `.vert` / `.frag` source whose variants are
`#ifdef` blocks, compiled by the bat to the names a store loads:

| Variant | Define | File | Loaded when |
|---|---|---|---|
| vertex | - | `<Name>_vert.spv` | float view-projection |
| vertex | `VG_DOUBLE` | `<Name>Double_vert.spv` | the renderer's `ShaderUseDouble` |
| vertex | `VG_INSTANCED` | `<Name>Inst_vert.spv`, `<Name>InstDouble_vert.spv` | the store's instances carry `idtMatrix` (`call :VertInst`) |
| vertex | `VG_STEREO` | `<any of the above>Stereo_vert.spv` | the window draws a stereo pair (`TvgLinker.Stereo`): both eyes' view-projections, picked by `gl_ViewIndex` |
| fragment | - | `<Name>_frag.spv` | the pipeline is not selectable |
| fragment | `VG_PICK` | `<Name>Pick_frag.spv` | `SelectMode = smStorageBuffer` (object IDs to the storage buffer, screen size push constant at offset 0) |
| fragment | `VG_PICK_IMAGE` | `<Name>PickImage_frag.spv` | `SelectMode = smImageBuffer` (object IDs to the `rg32ui` image) |
| fragment | either, `VG_STEREO` | `<Name>PickStereo_frag.spv`, `<Name>PickImageStereo_frag.spv` | picking in a stereo window: the second eye's part of the target is under the first's |

A store picks the variant itself when `TvgObjectStore.PrebuiltShaderVariants`
is True: `BaseVertName` / `BaseFragName` are the `<Name>`, and the pipeline
gets the suffix matching its renderer. With it False (the default) the names
are used as they are - for shaders generated for one pipeline.

The `Stereo` suffix is the exception: any store's vertex shader gets it, when
the window is in stereo and the file exists (and a picking fragment shader
likewise). Without the file the store still draws, the first eye's view in
both halves, and picks in the first half only.

`EditLinesStereo_vert` and `EditPreviewStereo_vert` have no GLSL source, as
their mono originals have none: they are the originals with the matrix made an
array indexed by `gl_ViewIndex`. `TvgShaderBuilder` (PRO) writes both kinds.

`StereoComposite.vert` with `StereoDistort.frag` or `StereoAnaglyph.frag` puts
the eyes together in the window (`Vulkan_StereoComposite`), for headset lenses
and red/cyan glasses. They are not store shaders.

To add a shader, write its source with the same switches and add one
line per stage to the bat:

```
call :Vert  MyShader  MyShader.vert
call :Frag  MyShader  MyShader.frag
```

A shader that can draw instanced copies declares `in mat4 inInstanceMatrix`
under `#ifdef VG_INSTANCED`, at the first location after its other instance
attributes (the DataStore lays them out in `TInstanceDataType` order, the
matrix taking four locations), and uses `call :VertInst` instead of `:Vert`.

A fourth argument adds a define of the shader's own, built as a separate set
(`call :Frag OBJTexture OBJ.frag -DOBJ_TEXTURE`). `call :Plain <Name>` compiles
a shader with no variants (`TestTriangle`).

Bindings follow the renderer's fixed layout: set 0 binding 0 view-projection,
binding 1 the object-ID target, binding 2 lights, binding 3 the shadow matrix
(`ShadowMatrix.glsl`), binding 4 the shadow map (`ShadowMap.glsl`, which
includes the lookup from `ShadowFactor.glsl`), bindings 5 and 6 the
environment cube and its parameters (`Environment.glsl`: `vgEnvDiffuse`,
`vgEnvSpecular`); set 1 is
the store's own (e.g. its texture at binding 0).

## OBJ loader

A deployed application needs all `OBJ*.spv` files beside the others. `OBJ.vert` and
`OBJ.frag` provide diffuse colour/texture display with the shared
[lighting modes](../RunTime_Src/LIGHTING.md) for `TvgSceneLoader_OBJ`.
Material specular and emissive properties remain imported data.
Its stores set `PrebuiltShaderVariants`, so the float/double view-projection
and no-selection, storage-buffer-selection or image-selection variants are
picked automatically. A store given an instance matrix
(`ChangeInstanceAttributes([idtObjID, idtMatrix])`) loads `OBJInst` /
`OBJInstDouble`, whose matrix is at locations 7..10.

`OBJ` and `OBJTexture` (`-DOBJ_TEXTURE`, the diffuse map) are built from these
sources like every prebuilt shader, by `Shader Compile.bat`.
`OBJShadow.vert` builds `OBJShadow_vert.spv` and `OBJShadowInst_vert.spv`
(`-DVG_INSTANCED`): position only, through the light's matrix, for the
renderer's depth-only Shadow pass (no fragment shader, no stereo or double
variant). `OBJ.frag` reads the shadow map; see
[Shadows](../RunTime_Src/LIGHTING.md#shadows).
Diffuse UV transforms and brightness/contrast use specialization constants;
source UVs remain intact for future shaders using other material maps.
