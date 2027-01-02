### What this repo is
A **Delphi/Object Pascal Vulkan component package** (mainly VCL-oriented) built on top of **PasVulkan** bindings/framework.

The root `README.md` is minimal, so most real documentation is in `RunTime_Src/*.md` and `Tests/README.md`.

See [lighting modes and transforms](RunTime_Src/LIGHTING.md) for the shared public/PRO surface-lighting API and shader deployment.

---

### What is in it
Instance/device/swapchain/pipeline components, descriptors, data stores, the scene and
render engine base, `TvgRenderEngine_Single`, camera, lights, HUD, compute, the shader
compiler, VCL/SDL2/FMX windows and the hand-built shaders (`VulkanShaders/`).
`TvgToolManager` gives camera control, CPU/GPU picking, selection and zoom to all.
`TvgSceneLoaderStorer` is the abstract scene loader base, with `TvgSceneLoader_OBJ`
(OBJ geometry and materials) and `TvgSceneLoaderStorer_STL` (STL read and write).

`TvgToolManager` exposes virtual hooks (`ToolMouseDown/Move/Up`,
`DoCameraDrag`, `DoSelectionChanged`, `ForgetObject`, `StoreGone`,
`SceneCleared`) so a descendant can add interactive tools without the scene
knowing about them.

Every package name ends with the version of the Delphi release it is built with:

| Delphi | Core runtime | Core design | VCL runtime | VCL design | SDL2 | FMX |
|---|---|---|---|---|---|---|
| XE8 | `VulkanPkgR220` | `VulkanPkgD220` | `VulkanPkg_VCLR220` | `VulkanPkg_VCLD220` | `VulkanPkg_SDL2_220D` | `VulkanPkg_FMXR220` |
| 12 | `VulkanPkgR290` | `VulkanPkgD290` | `VulkanPkg_VCLR290` | `VulkanPkg_VCLD290` | `VulkanPkg_SDL2R290` | `VulkanPkg_FMXR290` |
| 13 | `VulkanPkgR370` | `VulkanPkgD370` | `VulkanPkg_VCLR370` | `VulkanPkg_VCLD370` | `VulkanPkg_SDL2R370` | `VulkanPkg_FMXR370` |

### Setting up
Run `SetupDependencies.bat` once, with Delphi closed. It fetches PasVulkan and checks the Vulkan SDK
(see [Tools/Deps](Tools/Deps/README.md)), and adds `RunTime_Src` and the PasVulkan source folders to
the Library Path of every Delphi installed (Win32 and Win64). A component dropped on a form adds its
units to the `uses` clause; with those folders on the Library Path every project finds them, with no
search path of its own. `SetupDependencies.bat check` reports any that are missing.

### Licence
This package is released under the **zlib licence** - see `LICENSE`.
It may be used in closed-source and commercial applications.

---

### Vulkan session data module (`TvgVulkanDataModule`)
A `TDataModule` descendant that holds a whole Vulkan session -
`TvgInstance` -> `TvgPhysicalDevice` -> `TvgScreenRenderDevice` -> `TvgLinker` -
and connects it to a `TvgWindowVCL` on any form.

- **Create one:** File > New > Other > Delphi Files > *Vulkan Session Data Module*.
- **Build the session:** right-click the module > *Build Vulkan Session* (adds and wires the components).
- **Connect the window:** set the module's `Window` property to a `TvgWindowVCL`.
- **Enable / disable at design time:** right-click > *Enable/Disable Vulkan Session*, or toggle `SessionActive`.
- **More windows:** right-click > *Add Linker* (or drop a `TvgLinker` and set its `ScreenDevice`), then set
  the second `TvgWindowVCL`'s `VulkanLink` to it. Every linker connected under the instance is part of the
  session.
- **Connect in the Object Inspector:** `PhysicalDevice.Instance`, `ScreenDevice.PhysicalDevice`,
  `Linker.ScreenDevice` and `VulkanWindow.VulkanLink` drop down the matching components in every open
  form/module, as a dataset's `Connection` does.
- **Test like a dataset:** set `Active` to True on any session component (instance, device, linker or
  window) at design time to start the whole session it belongs to; the reason is shown if it can't start.
- **Scene:** drop a renderer (e.g. `TvgRenderEngine_Single`) and set the module's `Renderer`, then
  right-click > *Add Scene*. *Load Scene File...* picks a file and loads it with a registered scene loader:
  `SceneLoaderType` drops down the registered loaders (blank = choose by file extension), `SceneFileName`
  has a file-open button, and `LoadSceneOnEnable` reloads it whenever the session is enabled, at design
  time too. Any `TvgScene` also gets *Load Scene File...* / *Clear Scene* on its menu. In code:
  `DM.LoadScene('model.obj')`.
- **Tool manager:** right-click > *Add Tool Manager* creates a `TvgToolManager` (camera orbit mode) connected
  to the primary linker, scene and renderer, so the window can be orbited/picked; `ZoomAllOnLoad` (default on)
  frames each loaded scene. Any `TvgToolManager` descendant can be assigned to `ToolManager` instead. Each extra
  window gets its own tool manager: set its linker's `ToolManager` (or the tool manager's `Linker`).
- **Scene loaders** register themselves in `Vulkan_SceneLoaders` (core package), e.g. the STL unit:
  `RegisterSceneLoader(TvgSceneLoaderStorer_STL, 'STL', 'STL mesh', '.stl', 'FileName');`
  where the last argument is the loader's published file-name property.
- **Edit everything:** right-click > *Edit Vulkan Session...* opens an editor showing the session as it is
  connected (Instance > devices > linkers > windows, plus anything not yet connected) and the published
  properties of each component (read only while the session runs).
- **At run time:** call `EnableSession` once the window's form is showing (e.g. in `OnShow`),
  `DisableSession` to shut down.

See [`RunTime_Src/DATA_MODULE_GUIDE.md`](RunTime_Src/DATA_MODULE_GUIDE.md) for a step-by-step guide.

Files: `RunTime_Src/Vulkan_DataModule.pas` (runtime base class, in the VCL runtime package, e.g.
`VulkanPkg_VCLR290`), and `Design_Src/VulkanPkg_DataModuleReg.pas` and `Design_Src/VulkanDataModuleEditFM.pas/.dfm`
(IDE side, in the core design package with the other session components, e.g. `VulkanPkgD290`,
which therefore requires the VCL runtime package).

---

### SDL2 window (`TvgSDL2Window`)

`TvgSDL2Window` presents a session in an SDL2 window instead of a VCL control. It is created in code and
linked like `TvgWindowVCL`:

```pascal
Window := TvgSDL2Window.Create(Self);
Window.Caption    := 'Model';
Window.VulkanLink := Linker1;
Instance1.Active  := True;      // creates the SDL window and its surface
```

- **Events:** call `TvgSDL2Window.ProcessEvents` regularly (`Application.OnIdle`, a timer or your own loop).
  It forwards mouse, wheel and keys to the linker and its tool manager, rebuilds the swap chain on resize and
  repaints on expose.
- **Closing** fires `OnClose`; unless it refuses, that window's linker is disabled and the SDL window
  destroyed, while other windows keep running. `Active := True` opens it again.
- **SDL** is started with the first window and stopped with the last, so linking the unit alone does not
  touch it. Needs SDL 2.0.6 or later.
- **Package:** `VulkanPkg_SDL2Rxxx` (runtime, requires the matching `VulkanPkgRxxx`; `VulkanPkg_SDL2_220D` for XE8) builds with `PasVulkanUseSDL2`,
  `PasVulkanUseSDL2WithVulkanSupport` and `PasVulkanUseSDL2WithStaticVulkanSupport`. `PasVulkan.SDL2`
  links against `sdl2.dll` on Win32 but `sdl264.dll` on Win64, so a Win64 application has to ship SDL2.dll
  under that name.

File: `RunTime_Src/Vulkan_WindowSDL2.pas`.

---

### Key technologies
- **Language:** Object Pascal (Delphi)
- **Graphics API:** Vulkan (`Vulkan.pas`, `TVk*` types)
- **Core dependency:** **PasVulkan** (`PasVulkan.Math`, `PasVulkan.Framework`, etc.). See
  [PASVULKAN.md](PASVULKAN.md) for the tested version, the fixes it needs, and which units the package uses.
- **UI/frameworks:** VCL (primary), plus optional SDL2 windowing
- **Shader path:** GLSL → SPIR-V via `glslangValidator` (`VULKAN_SDK`)

---

### Repository structure
- `/home/runner/work/Vulkan_Package/Vulkan_Package/RunTime_Src`  
  Main runtime units (core engine/components). Key files:
  - `Vulkan_Components.pas` (base component/state model and shared types)
  - `Vulkan_Components_Scene_Renderer.pas` (scene/object-store/render flow)
  - `Vulkan_Renderer_Single.pas` (`TvgRenderEngine_Single`, the simple renderer: one worker, all on the main thread; on the palette with the other components)
  - `Vulkan_Components_DataStore.pas` (vertex/index/instance storage model)
  - `Vulkan_Components_Camera.pas`, `Vulkan_WorldAxes.pas`, descriptors/compute/etc.
- `/home/runner/work/Vulkan_Package/Vulkan_Package/Design_Src`  
  Delphi design-time editors, property editors, and component icons.
- `/home/runner/work/Vulkan_Package/Vulkan_Package/VulkanShaders`  
  Hand-built GLSL shaders and where the package looks for them.
- `/home/runner/work/Vulkan_Package/Vulkan_Package/Tests`  
  Console `.dpr` tests (no external test framework), run by `RunTests.bat`.
- `/home/runner/work/Vulkan_Package/Vulkan_Package/Tools/VulkanEnumCheck`  
  Console tool run after a PasVulkan update: checks the short published enums in
  `Vulkan_Components_Lookups.pas` against `Vulkan.pas` and can add new values
  (see its [README](Tools/VulkanEnumCheck/README.md)).
- `/home/runner/work/Vulkan_Package/Vulkan_Package/Delphi 12`, `Delphi 13`, `Delphi XE8`  
  Version-specific Delphi package/project files (`.dpk`, `.dproj`, `.groupproj`).

---

### How the code is organized conceptually
It’s a **component-oriented architecture**:
- Base classes derive from `TComponent` (`TvgBaseComponent` etc.)
- Scene/object/data-store abstractions manage geometry and renderer linkage
- Vulkan wrappers handle descriptors/pipelines/device-level resources
- Window adapters (VCL/SDL2) expose platform surface callbacks
- Design-time packages expose these components/editors inside Delphi IDE

---

### Build/test expectations
- CI (`.github/workflows/delphi-tests.yml`) is designed for a **self-hosted Windows runner** with Delphi installed.
- Tests are CPU-focused and compile/run real runtime units via `dcc32`.
- Repo expects an external PasVulkan checkout in a folder named `Vulkan` beside this repo. Every project and
  package uses relative paths, so the parent folder and drive do not matter:

  ```
  <parent>\Vulkan               PasVulkan (patched, see PASVULKAN.md)
  <parent>\Vulkan_Package       this repo
  <parent>\Vulkan_Package_PRO   optional, the PRO extras
  ```

  The same layout works as git submodules inside another repo (`external\Vulkan`, `external\Vulkan_Package` ...).
  FastMM5 is optional (`{$DEFINE FASTMM5}` in `VulkanPackage.inc`); to use it, set a `FASTMM5` environment
  variable (Tools > Options > IDE > Environment Variables) to its folder.

### Simple OBJ loading

The public runtime includes a load-only OBJ loader. See [OBJ loader](RunTime_Src/OBJ_LOADER.md) for usage and the supported subset.

### STL loading and saving

STL files (binary or ASCII) load into a scene and a scene saves as STL. The file format unit also works on its own, without Vulkan. See [STL loading and saving](RunTime_Src/STL_LOADER.md).

### Animation (`Scene.Player`)

Every scene owns an animation player, `Scene.Player` (`Vulkan_ScenePlayer`). A loader whose file has
animations adds one entry per clip to `Scene.Player.Animations` while it loads, so nothing needs
setting up, whether the file was loaded by a loader component or by `vgLoadSceneFile`. Each animation
is switched on and off by its own `Playing`, and has `Loop`, `Speed` and `Time` (seconds; setting it
shows that moment, playing or not). With `AutoPlay` (the default) the first clip of each file starts
playing. `Interval` sets the step in milliseconds; `OnStep` fires after each step on the main thread.

```pascal
vgLoadSceneFile(Scene, FileName);
Scene.Player.Animations[0].Playing := False;   // or Scene.Player.Find('Spin')
```

A loader's animations go when it loads again or its object set is removed, and every one when the scene
is cleared or replaced; they stay when only the loader is freed. The player knows nothing about file
formats: a loader gives each animation a `TvgAnimationSource` that shows the clip at a time.

### Texture decoding (`vgSystemTextureDecoder`)

PasVulkan decodes BMP, PNG, baseline JPEG, TGA, QOI, DDS, KTX and HDR
itself. Two cases need more: a texture bigger than `vgMaxTextureSize` or the
device limit, which is shrunk before upload, and a JPEG that is not baseline
(progressive, common in .glb files), which PasVulkan cannot read. Both go to
`vgSystemTextureDecoder` (`Vulkan_Components_TextureInspector`):

- Windows: WIC, which reads every JPEG and scales while it decodes.
- Android, macOS, iOS, Linux with FireMonkey: `Vulkan_TextureDecoderFMX`
  (FMX package) sets FireMonkey's codecs. `Vulkan_WindowFMX` uses it, so an
  app with a `TvgWindowFMX` has it already.
- Anything else: set `vgSystemTextureDecoder` to your own `TvgTextureDecoder`.

PasVulkan's Delphi JPEG decoder swaps the width and height of a JPEG that
is not square; `Patches\0009` fixes it (run SetupDependencies again).
Until then such JPEGs are sent to the system decoder too
(`vgPasVulkanJPEGSizeOK`).

With no system decoder, oversized BMP, PNG and baseline JPEG textures are
still decoded by PasVulkan and averaged down (`vgDecodeTexturePascal`); a
progressive JPEG then raises an error saying which decoder it needs.

A loader's textures (`TvgSceneLoaderStorer.AddDescriptor_Texture`) are
sampled with `TvgTextureSampling.Default`: repeat, linear filtering,
every mip level and 16x anisotropic filtering (`vgTextureAnisotropy`; 1
turns it off). Anisotropic filtering keeps a texture seen edge-on from
shimmering, which MSAA can't do because it only smooths triangle edges.
The sampler uses no more than the GPU allows, and none where the device
lacks the `samplerAnisotropy` feature. A loader changes that per texture with
`TvgDescriptor_Data_Texture.ApplySampling` (a glTF sampler's wrap and
filter modes, an OBJ map's `-clamp`).

### Messages and command line (`vgMessageCenter`)

`Vulkan_Messages` is an AutoCAD-style message log and command line, with no
user interface of its own. Anything can post a message (`Info`, `Warning`,
`Unsupported`, `Error`). The scene loaders post their warnings and what
they don't support yet, each once a load, for example
`[GLTF] Not supported: skins - drawn in the rest pose`. The same text stays
in the loader's `Warnings`.

Typed input goes to `Execute`. It either runs a command registered with
`RegisterCommand`, or answers the prompt that a command left open:

```pascal
vgMessageCenter.RegisterCommand('Circle', ['C'], 'Draws a circle',
  procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
  begin
    aCenter.PromptPoint('Specify center point',
      procedure(aC: TvgMessageCenter; aX, aY, aZ: Double)
      begin
        aC.PromptNumber('Specify radius', 1.0,
          procedure(aC2: TvgMessageCenter; aRadius: Double)
          begin
            // draw it
          end);
      end);
  end);
```

An empty line repeats the last command, or takes a prompt's default.
`CancelPrompt` is Esc. HELP and CLEAR are built in.

To show it, drop a `TvgCommandLineVCL` (VCL package, on the palette) on a
form. It shows the log coloured by kind, with the prompt and an input line
under it: Enter runs the line, Esc cancels, and Up and Down step through
the history. `TvgCommandLineFMX` (FMX package) does the same for FireMonkey,
created at run time. Both show the shared `vgMessageCenter` unless their
`MessageCenter` names a `TvgMessageCenter` of your own; dropped on the
same form in the IDE, in either order, they link to it (and
`TvgViewCommands` to it and to the form's tool manager). A loader's
`MessageCenter` works the same way. Messages posted from another thread
reach the log on the main thread.

Settings can be variables, as AutoCAD's system variables are: typing the name
alone asks `Enter new value for NAME <now>:`, and the name with a value sets it.
`RegisterNumberVariable`, `RegisterSwitchVariable` (1/0, ON/OFF, T to toggle),
`RegisterChoiceVariable` and `RegisterVariable` (text) make them. `SETVAR name
value` sets one by name and `SETVAR ?` lists them all. `PromptOptions` asks with
keywords, as in `Zoom [All/Extents] <Extents>:`. Any unambiguous start of a
keyword picks it, and `PromptChoices` lists them for a user interface.
`Suggest` gives the commands that a half-typed name could be.

`TvgViewCommands` (palette, `Vulkan_ViewCommands`) registers view commands
for a tool manager. Set its `ToolManager` property and it adds:

| Command | Does |
| --- | --- |
| `ZOOM` (`Z`) | `All`/`Extents` frames everything, and a number zooms by that factor (`2`, `0.5X`) |
| `PLAN` | looks straight down at everything |
| `VIEW` (`-VIEW`, `V`) | `Top`, `Bottom`, `Front`, `Back`, `Left`, `Right`, `SWiso`, `SEiso`, `NEiso`, `NWiso` |
| `PLAY` [name], `STOP`, `ANIMATIONS` | the scene's animations |
| `STATUS` | lists the camera and environment settings |
| `REGEN` | rebuilds the renderer's frames |
| `PERSPECTIVE` | variable: 1 perspective, 0 orthographic |
| `FOV`, `NEARPLANE` (`NEAR`), `FARPLANE` (`FAR`) | variables: the camera's |
| `ENVINTENSITY`, `ENVROTATION`, `ENVFILE`, `SHADOWS` | variables: the renderer's (`ENVFILE STUDIO` for the built-in studio) |

`ZOOM`, `PLAN` and `VIEW` fit the near and far planes to the data again, so set
`NEARPLANE` after them.

As you type a command's name, the command line lists the commands it could be,
each with its help (a variable also shows its value). When a prompt has keywords,
it lists them. Up and Down move through the list, Tab takes the highlighted
entry (or completes the name when no list shows), Enter runs it once you have
moved to it, Esc closes the list, and a click takes an entry. `ShowSuggestions`
and `MaxSuggestions` control the list.

Quick keys run a command line from a key: a function key, or any key with Ctrl
or Alt. They live in the message centre's `KeyBindings` (`F8=PERSPECTIVE T`).
`BINDKEY Ctrl+E ZOOM E` adds one, `UNBINDKEY` removes one and `KEYS` lists them.
F1 runs HELP, and `TvgViewCommands` adds F7 `PLAN`, F8 `PERSPECTIVE T` and F9
`ZOOM E` unless those keys are already bound. They work while the input line
has the focus. To use them while the 3D window has it, set the form's
`KeyPreview` and call the command line's `HandleKey` from the form's
`OnKeyDown`:

```pascal
procedure TForm1.FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  vgCommandLineVCL1.HandleKey(Key, Shift);
end;
```

### Load options dialog (`vgUseLoadOptionsDialog`)

Each loader can offer options to set before a file loads: the glTF loader's
`RecomputeNormals` and `CreaseAngle`, the STL loader's `WeldVertices` and
`WeldTolerance`, the OBJ loader's `SmoothWhenNoNormals`. By default they are
the writable published properties a loader class adds (Boolean, number,
enumeration, set or string, not its file name); a loader overrides the
class functions `LoadOptionNames` to choose or order them, and
`LoadOptionHint` to describe each. A loader with none shows no dialog.

```pascal
uses Vulkan_SceneLoaders, Vulkan_LoadOptionsVCL;

vgUseLoadOptionsDialog;              // once, e.g. in FormCreate
vgLoadSceneFile(Scene, FileName);    // asks first, when the loader has options
```

The dialog (`TvgLoadOptionsForm`) is built from the loader's RTTI. Cancel
raises `EvgSceneLoadCancelled`, an `EAbort`, so VCL shows no message, and
the scene is left as it was. OK keeps the choice per loader type for the
session, so the next file of that type starts from it. A loader dropped on
a form keeps its own settings. To use your own dialog, or another framework,
set `vgSceneLoadOptions` to a function that returns False to cancel. It
can use `vgSceneLoaderOptions`, `vgLoadOptionText` and `vgSetLoadOptionText`.

### Sky (`vgSkyBox`)

`vgSkyBox(Scene).Visible := True` (`Vulkan_SkyBox`) draws a sky behind the scene: a day panorama with
clouds and a night one with stars and the Milky Way, both generated, blended by the sun's height, with
twilight, the sun and a moon with the right phase. `Mode` is `skmAuto` (follows the clock), `skmDay` or
`skmNight`; the sun and moon are placed for `Latitude`/`Longitude` and the system time, or a `DateTime`
of your own, or by hand with `SetSunPosition`. Call `Refresh` from a timer to keep up with the clock.

The sky is at infinity rather than a box of some size, so it fits a scene of any extent and needs no
resizing as the scene grows or shrinks. It works in both axis conventions, survives `ClearScene` and
scene loads, and stays out of zoom-to-all and picking. An orthographic camera looks the same way at
every pixel, so there it is the one colour of the sky in that direction. It needs a depth buffer. `DayTextureFile`/`NightTextureFile` take equirectangular images of your own.

The sky's up is the package's axis convention; `UpAxis` (`skuWorld`, `skuYUp`, `skuZUp`) sets it by hand
for a model whose own up axis is the other one. Follow it with `AlignCamera`, which turns the camera to
the sky's up; on its own a turned sky is seen side-on.

`Mode := skmEnvironment` shows the renderer's environment instead (`EnvironmentFile`, or the built-in
studio): the HDRI the models are lit by and reflect, with no sun or moon, turned by
`EnvironmentRotation` and as bright as `EnvironmentIntensity`, so the background lines up with the
reflections. It is drawn from a cube of its own at about the panorama's detail (up to
`EnvironmentResolution`, 1024 a face); `EnvironmentBlur` (0..1) softens it as the Khronos viewer's
background blur does, and `EnvironmentToneMapping` (on) matches the glTF materials' tone mapping.
Changing the renderer's `EnvironmentFile` brings the sky round to the new file.

### High-resolution capture (`vgCaptureScene`)

`vgCaptureScene(Linker, Width, Height, BandProc, Error)` (`Vulkan_Capture`) draws the scene again at any
size - far past the window and the device's largest image - for print or an image file, and hands it back
a band of RGBA rows at a time, so a sheet at 300 dpi is never held whole. `vgCaptureSceneToPNG` writes it
straight to a PNG; `vgCaptureSceneToRGBA` returns one buffer.

The linker must draw offscreen (`RenderTarget = RT_FRAME`) and in mono. The picture is drawn as tiles the
size of the frame image (window size x `FrameResolution`): `TvgCamera.SetCaptureWindow` narrows the camera
to each tile while keeping the whole picture's shape, so tiles meet without seams for perspective and
orthographic cameras, and culling and level of detail follow the tile. The HUD is not in the picture;
the background is the window's clear colour.

Each tile is copied to host memory inside the frame that draws it: `TvgFrameReadback` adds a `Readback`
pass after the scene (the frame image as a transfer source, a copy, a host barrier), so no second submit
is needed and the blit to the window reuses the same barrier. Any code can add passes to every frame the
same way: derive from `TvgFramePassProvider` and register it with `Linker.AddFramePassProvider`.

Shadows: set `Renderer.Shadows := True` and add a directional light with
`Scene.Lights.Add(vgDirectionalLight(Direction))`. A `Shadow` pass draws a depth map ahead of the scene,
and the OBJ shaders darken what it hides. See [Shadows](RunTime_Src/LIGHTING.md#shadows).

Image-based lighting: `Renderer.EnvironmentFile` (an HDRI `.hdr` panorama, or '' for a built-in studio),
`EnvironmentIntensity` and `EnvironmentRotation`. The renderer builds a GGX-prefiltered cube map and diffuse
coefficients (`Vulkan_EnvironmentMap`) and binds them for any shader that includes `Environment.glsl`. See
[Environment](RunTime_Src/LIGHTING.md#environment-image-based-lighting).

Transparency: `Store.Transparent := True` (before the store is connected) blends the store over what is
behind it by its colour's alpha. Each subpass draws its transparent stores after the opaque ones; they test
depth but don't write it, and cast no shadow.

For drawings to scale, `TvgCamera.SetOrthographicScale(ViewWidthMm, ViewHeightMm, MmPerUnit)` sets an
orthographic view in paper millimetres. `Vulkan_CaptureMath` (no Vulkan needed) has the arithmetic:
model units, `vgMmPerModelUnit`, `vgFitStandardScale` (the largest standard scale that fits), `vgScaleText`,
`vgPixelsForMm` for a dpi, the tile layout, and `TvgPNGWriter`.
