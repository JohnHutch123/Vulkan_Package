# Tests

`LightOwnershipTest` checks independent placement, reordering, unload and reload
of object-set lights with identical names and transforms.

Console test programs that compile the real runtime units and assert against
them. Each one is a plain `.dpr` with no test framework to install: it prints a
line per check and exits non-zero if any check failed.

## Running

```
Tests\RunTests.bat
```

The script finds `dcc32.exe` and PasVulkan on its own where it can. Override
either if it cannot:

```
set BDS=C:\Program Files (x86)\Embarcadero\Studio\23.0
set PASVULKAN=D:\Vulkan
Tests\RunTests.bat
```

Build output and logs go to `Tests\Win32\`, which is ignored by git.

To run a single test, build it the same way and run the exe, or just run
`Tests\Win32\AABBTest.exe` after a full run.

The optional storage GPU smoke test runs separately:

```powershell
powershell -ExecutionPolicy Bypass -File Tests\RunStorageGpuTest.ps1
```

It detects the same Delphi and PasVulkan locations as the console runner, or
accepts `-BdsPath` and `-PasVulkanPath`. `-Test` builds and runs another GPU
test the same way:

```powershell
powershell -ExecutionPolicy Bypass -File Tests\RunStorageGpuTest.ps1 -Test PipelineCacheGpuTest
```

`PipelineCacheGpuTest` enables a device and checks it has a pipeline cache that
`vgPipelineCacheFor` finds, that disabling writes
`PipelineCache_<vendor>_<device>.bin`, that the next enable loads it, that a
damaged file is ignored (an empty cache is used and a good file replaces it),
and that `PipelineCacheON = False` gives no cache. It writes only to a temporary
`vgUserDataRoot`, never to the real per-user folder.

`GPUTimerGpuTest` attaches a `TvgGPUFrameTimer` to a command buffer, records two
named sections around 64 MB buffer fills, submits, and records again: the
second recording reads the first one's timestamps back (both sections above 0
and inside the total, no validation errors), and a recording that was never
submitted is not read back. On a GPU whose graphics queue has no timestamps it
only checks that the timer reports itself unsupported. It builds with `dcc64` and writes to
`Tests\Win64`. A Vulkan device is required; no window or swapchain is created.
The test requests Khronos synchronization validation and prints whether the
layer is actually active. Install the matching 64-bit SDK layer to validate.
It checks independent buffers for frame objects with the same local index,
reverse submission order, two stores uploaded by one primary command,
abandoned-recording retries, partial-copy offsets and adding more window
frames than `NumFrames` without replacing existing buffers. Validation
errors fail the test. This does not test actual presentation or frame rate.


## What is covered

| Program | Unit under test | Covers |
|---|---|---|
| `StorageUploadTest.dpr` | `Vulkan_Components`, `Vulkan_Components_DataStore` | CPU regressions for distinct window/frame slots, slot reuse, independent vertex/instance/index dirty ranges, upload submission receipts and retries, atomic restore/batch/triangle rejection, and consistent 16-bit index validation. Included in `RunTests.bat`. |
| `FrustumTest.dpr` | `Vulkan_Components_Camera` | Frustum plane extraction: normalisation, signed distance to the near and far planes, and inside/outside for points straddling each of the six planes. Runs perspective at two aspect ratios, the camera's own aspect, and orthographic. |
| `AABBTest.dpr` | `Vulkan_Components_Camera` | `TvgAABB` growth, union, centre/extent/size/radius, and `Transform` under identity, translation, scale and rotation. Then `vgFrustumTestAABB` against boxes behind the camera, past the far plane, off each side, straddling the near plane, enclosing the frustum, and centred outside the frustum while still overlapping it. |
| `BoundsTest.dpr` | `Vulkan_Components_DataStore` | The per-object bounds the store maintains: accumulation from vertex writes, the union over instance matrices, the three cull modes, that two objects sharing the interleaved vertex array keep separate boxes, and the whole thing tested against a real camera frustum. Drives the store with no Vulkan device, since bounds live in its CPU arrays. |
| `DataStoreEditTest.dpr` | `Vulkan_Components_DataStore` | Editing a store after it is built, with no Vulkan device, checking every time that an edit to one object leaves every other object's vertices, indices and object IDs exactly as they were. Growing an object that is not the last one in the shared arrays moves it to the end instead of overwriting the next object (vertices, indices and instances), and a tail object still grows in place. `ResetObject` works on any object and can be refilled. `DeleteDataObject` leaves a tombstone so every other object keeps its index, the deleted object has no range and no bounds, and any further write, add, reset or second delete raises; deleting the tail object gives its space straight back. Writes past the end of an object raise instead of landing in its neighbour. `RemoveObjectVertex` drops the primitives that used the vertex and renumbers the rest for indexed line lists, triangle lists and strips, removes the whole primitive for non-indexed lists, and rescans the bounds. `SetObjectVertexCount`/`SetObjectIndexCount` shrink and grow in place or by relocating. `Compact` removes every kind of waste while keeping object indices, contents and object IDs, packs the ranges in object order, and leaves the store usable; automatic compaction triggers past its ratio and minimum and not below. `ClearAll` followed by new data no longer writes past the end of the emptied arrays. `SetObjectHidden`: a hidden object is skipped by the draw (`ShouldSkipObject`, the loop's own decision) but keeps its data and bounds, and stays hidden through relocation, `RemoveObjectVertex`, `SetObjectVertexCount`, `SetObjectData`, `ResetObject` and `Compact`; hiding a deleted object raises. `SetObjectColorOverride`: packed RGBA8 with red in the low byte (what GLSL `unpackUnorm4x8` reads), channels clamped, alpha 0 for none, the object's data untouched, the override kept through relocation, `SetObjectData`, `ResetObject` and `Compact`, and refused for a deleted object. |
| `SceneEditTest.dpr` | `Vulkan_Components_Scene_Renderer`, `Vulkan_Components_DataStore` | Editing a loaded `TvgScene` with no Vulkan device. The scene's live-object list: objects added while loading are on it, so are those of a store filled before it joined, and nil or any other object is not. `TvgObjectStore.RemoveObject` takes the object off that list (so a pick of the last frame drawn with it finds nothing), deletes its data, leaves every other object's index and vertices as they were, shrinks `GetDataBounds`, fires `OnDataChanged` once for the store, and ignores nil and another store's object. `AddDataStoreLive` adds a store to a READY scene without clearing it, registers its objects and later ones, is idempotent, is plain `AddDataStore` while loading, and is refused in any other state. `RemoveDataStore` frees the store and its objects, leaves the others, and ignores a store the scene does not hold. `NotifyDataChanged` fires `OnDataChanged` with or without a renderer, and freeing a scene full of objects, including mid-load and with a removed object's tombstone, is clean. Edit layers (`GetEditStore`): one store per kind, made once, with the documented topology, index type, vertex colour, object ID and shader name, taking `EditLineWidth`/`EditColor`/`EditShaderPrefix`; made again after `RemoveDataStore` or a reload; none while storing. `AddLine`/`AddPolyline`/`AddPoint` at survey coordinates through a `WorldOrigin` round-trip to the millimetre, carry the object's address as its object ID, notify, and grow the scene bounds; polylines share vertices in an indexed `LINE_LIST`, repeat them in an unindexed one, and close up in a `LINE_STRIP`; the wrong shape for a store, a one-point polyline and a closed two-point one raise and add nothing. `TvgObject` edits: `MoveVertex` rescans the bounds so they shrink back, `Translate` moves every vertex and the bounds, `Centroid`, `NearestVertex`, `DeleteVertex`, out-of-range and locked/frozen refusals leaving the data as it was, one notification per edit, and `Delete`. `TvgObject.VisibleON` False hides the object in its store as well as from `GetDataBounds`, keeps its data and edits, notifies once per change and once per `BeginUpdate`/`EndUpdate` group, and True shows it again. `TvgObject.SetColorOverride` reaches the store, notifies once per change and works on a locked object; `TvgObjectStore.UpdateGraphicPipeline` adds the `TvgPushConstant_ObjectColor` once, last, in the vertex stage, at offset 8 after a screen-size push constant (0 alone), with that offset in its GLSL, and not at all with `ColorOverrideON` False. An object built without indices in a store that has an index type (the default) is read as the draw draws it - its vertices in order - so `GetPrimitives` gives its segments, it is picked, and `SplitSegment` splits it as a plain list. Building pipelines on a real renderer (`ConnectStoreLive`) needs a device. |
| `CullTest.dpr` | `Vulkan_Components`, `Vulkan_Components_Scene_Renderer`, `Vulkan_Components_DataStore` | Culling end to end without a device: publishing a cull volume onto a renderer, the scene publishing one for its renderer's own aspect, the renderer's own per-frame step (`PrepareGlobalAndSceneDescriptors`) leaving that volume in place for the workers, the master switch, and every branch of the per-object decision `VulkanDraw` makes. Also covers one scene feeding two differently shaped viewports. |
| `AxisConventionTest.dpr` | `Vulkan_WorldAxes`, `Vulkan_Components_Camera` | The world axis convention, run once as Y-up and once as Z-up: the basis is right-handed, the Y-up conversion is a rotation (determinant +1) that round-trips, the drag planes are horizontal/vertical, the default camera is above the ground and its centre ray lands on the target, orbit yaw keeps height and distance, pitch stops short of the poles with a finite view matrix, and the convention cannot change while a camera is alive. Under Y-up it also pins the old defaults, so existing users see no change. |
| `CameraTest.dpr` | `Vulkan_Components_Camera` | The cached view-projection stays current whichever getter runs first. `ScreenToWorldRay` and `WorldToScreenPoint` round-trip a pixel exactly and agree with the matrix the renderer draws with, near the origin, far from it and at survey coordinates, perspective and orthographic, with a viewport aspect different from the camera's. Screen up is world up for both projections. `Zoom` moves by the documented step. `ViewUpVector` is the screen's up: level it is the reference up; pitched 30 degrees it tilts by exactly that, at right angles to the view and the right vector, while `UpVector` stays put; a step along it moves straight up the screen; yaw alone keeps it level. First person: `Look` turns the view about the eye (left for positive yaw, Z-up and Y-up), keeps the target distance and the eye, raises the view by the pitch with no roll, stops at +/-89 degrees and keeps the pitch through a yaw; `Translate` moves eye and target together, exact to the millimetre at survey coordinates. Stereo pair (`TvgStereoSettings`, S0): defaults, Revision bumped only by a real change, clamping, Assign; at survey coordinates the eyes sit EyeSeparation apart along RightVector either side of Position; a point anywhere on the convergence plane has the same x in both eyes and no eye has vertical parallax; at infinity the eyes differ by the projection shift, nearer points are crossed and further ones uncrossed; the eyes average to mono; separation 0 and orthographic give the mono matrices; the stereo cull volume holds 2000 random points of each eye's frustum and mono's, and the far corners, yet excludes a point just outside the right eye's left edge beyond Convergence. |
| `StereoTest.dpr` | `Vulkan_Components_Scene_Renderer`, `Vulkan_Components` (`TvgLinker.Stereo`) | Stereo without a GPU. What a scene publishes to a target drawing a pair: one view-projection per eye and the cull volume holding both, one level-of-detail eye; exactly the mono matrix and volume for a target drawing one view, one that does not know of stereo, or a camera with `Stereo.Enabled` False; `SwapEyes`; an orthographic camera (both eyes mono); a `StereoViewSource` replacing the camera's eyes. The renderer's view-projection buffer holds two matrices, float or double. The linker's views: nothing changes until it is enabled, then two views, mask 3, drawn offscreen, and each layout's sizes and places, odd window sizes included. Headset viewers: presets, the lens distortion both ways, what each eye sees, and a scene drawn for lenses. Window position to view position and back for every display; a tool manager projecting, picking and casting rays in the half the mouse is in, a drag keeping its view. Every prebuilt shader has its `Stereo` variant. |
| `FirstPersonTest.dpr` | `Vulkan_FirstPerson`, `Vulkan_MeshGround`, `Vulkan_Components_Scene_Renderer` | Walking: `TvgMeshGround` finds the highest surface under a point no higher than a limit (a deck over a floor, the floor under it). It skips vertical walls, interpolates a slope with its normal, is exact at survey coordinates and with Y up, and matches the exact plane at 2000 random points on a 5000-triangle grid. `nmWalk` drops the eye to 1.7 over the ground and walks level whatever the pitch, with no up/down. It follows a 14 degree ramp and refuses a 63 degree slope even in tiny steps. It climbs a 0.3 step, refuses a 0.5 one, and stops at the edge (or floats on with `ebFloat`, grounded again when back over it). It stays under a bridge and lands on the deck when dropped from above. Smoothing lags a step and settles on key-up. With no ground it keeps its height. `TvgToolManager` walks on the scene's own triangles and follows an edit to them; in `nmOrbit` W is not a navigation key. Flying: | `TvgFirstPersonController` with a fake host and no window. Held keys move the camera along the view at Speed x seconds; a diagonal is no faster; opposite keys cancel and redraw nothing; E goes up along world up; Shift runs and Ctrl slows (the platform's modifier state wins on a direction key); looking up, forward climbs; a stalled tick is clamped to 0.25 s. Automatic speed is a twentieth of the data size per second (1/s when unknown); the wheel scales it by 1.25 a notch. Mouse look turns the right way and `InvertY` flips it. A short tap still moves (key-up finishes the step). The real tick thread moves the camera while a key is held, stops on release, and the controller frees cleanly with a tick queued. |
| `ZoomAllTest.dpr` | `Vulkan_Components_Camera`, `Vulkan_Components_Scene_Renderer` | Zoom to all data, run once as Y-up and once as Z-up, with no Vulkan device. `TvgCamera.ZoomAll`/`ZoomAllLookDown`/`ZoomAllFromDirection` are measured by pushing all eight corners of the box through the same view-projection the renderer would draw with: every corner lands inside NDC, between the near and far planes, and touches the margin on whichever screen axis binds - so a camera parked uselessly far back fails. Perspective and orthographic, at 16:9, 1:1 and 9:16, for a cube, a flat slab, a tall column and a box a long way off the origin. Look-down produces a finite view matrix (the naive world-up choice gives NaN), puts the data centre at the centre of the screen, and has screen up pointing north with east to the right. The target lands on the data centre, so orbiting afterwards pivots on the data. Degenerate input: an empty box is refused and the camera is untouched, a single point and a zero-thickness plane still yield a finite matrix and a near plane greater than zero, and the near/far range tracks the scene size rather than being fixed. `TvgScene.GetDataBounds` unions several stores, skips invisible objects and `cmNever` ones, reports False for an empty scene, and returns doubles exact to the millimetre at survey coordinates through a `WorldOrigin`. The `TvgToolManager` entry points reach all of it and `ZoomAllPlanView` really does switch to orthographic. |
| `DynamicRenderingTest.dpr` | `Vulkan_Components`, `Vulkan_Components_Scene_Renderer` | The render-path decision behind dynamic rendering, with no Vulkan device: the defaults (`RenderingMode = rmDynamic`, instance API 1.3, device `DynamicRenderingON`); switching `RenderingMode` between Dynamic and Standard before enabling, with `ActiveRenderingMode` and the render pass following it; each reason Dynamic falls back to Standard - no linker, no screen device, the device request off, two subpasses (dynamic rendering has no `NextSubpass`); the device reporting only its request before a Vulkan device exists; and a standalone render pass with no handle and no dynamic path. Whether the device really grants the feature, the latch taken in `SetEnabled`, and the recording itself need a GPU - see *GPU tests* above. |
| `SceneLinkTest.dpr` | `Vulkan_Components`, `Vulkan_Components_Scene_Renderer` | The link between a `TvgRenderEngine` and its `TvgScene`, with no Vulkan device. Three things must agree: `Scene`, `BaseScene`, and the scene listing the renderer exactly once in `RendererList`. They are checked after assigning `Scene`, after assigning `BaseScene`, and after `TvgScene.ConnectRenderEngine` (what the design-time auto-link calls), each time through connect, reconnect to the same scene, move to a second scene, and clear. A second scene cannot claim an engine that is already linked, and freeing either end clears the other. A DFM round trip through `WriteComponent`/`ReadComponent`, with the scene ahead of the engine and behind it, writes `Scene` and restores the whole link. So does a DFM saved before the fix, which holds only `BaseScene`. Also the renderer's global descriptors: fixed bindings (0 view-projection, 1 object-ID target, 2 lights) through every `SelectMode`, the last mode's object-ID item removed on each switch, and the lights buffer - always `MaxGlobalLights` slots, uploaded, live lights first and the rest type None, extra lights dropped. |
| `DropOrderTest.dpr` | `Vulkan_Components`, `Vulkan_Components_Scene_Renderer`, `Vulkan_Loader_OBJ` | Design-time auto-linking whichever order components are dropped in, on a designing owner with no Vulkan device: scene and linker, tool manager and scene, tool manager and linker, renderer and scene, renderer and linker, instance, physical device, screen device and linker, and a scene loader and scene, each both ways round. A second scene does not displace the first. Nothing links at run time, nothing new links while the owner loads, and a loader forgets a freed scene. |
| `SceneSummaryTest.dpr` | `Vulkan_SceneSummary`, `Vulkan_SceneSummaryVCL` | The scene summary with no Vulkan device, on an OBJ with a PNG texture loaded by its loader, a live store of seven lines, two cameras and a light. Overview lists only the groups and their counts; Standard adds a node per store (topology, objects, vertices, bounds), per texture (format, size, file, and its encoded image for the viewer), per camera (the active one marked) and per light, and the loader's branch with its published properties; Full adds the objects a page at a time (`vgSummaryPageSize`), each page made when its node is expanded and the last "more" node replaced by the next page. Providers and sections are applied and, once unregistered, gone. The RTTI dump formats integers, strings and vectors and survives a getter that raises. The VCL dialog builds its tree, rebuilds at another detail level, and drops the summary when the scene is freed under it. |
| `ObjectSetTest.dpr` | `Vulkan_Components_Scene_Renderer`, `Vulkan_Placement`, `Vulkan_SceneLoaders` | A scene composed of object sets with no Vulkan device: two OBJ loaders on one scene each keep their own set, and reloading one leaves the other; a 0..100 cube placed at 1/100 on its base centre in a room's corner lands exactly there; turned twenty times and back its vertices are where they were (rest geometry, no drift); an object edited after placing keeps the edit when the set is scaled again; a drag bracketed by BeginTransformChange / EndTransformChange reaches an extension once with where it started, and setting that back undoes it; Unload takes one set; a load with no loader replaces the whole scene and keeps the sets empty; a loader leaving its scene takes its set. A data module with two AutoLoad loaders, saved as DFM text (only non-default transform values) and read back, reloads both and places the bear again. The placement matrix: scale, then X, Y, Z turns, pivot onto position. A load shows the wait cursor and fires OnLoadBegin / OnLoadEnd once each, a failed load still ends and puts the cursor back, and with BusyCursor off the cursor is left alone. |
| `SceneCameraTest.dpr` | `Vulkan_Components_Scene_Renderer` | A scene always has a camera and a load frames what it loaded, with no Vulkan device. `EnsureCamera` adds 'Default' once when the scene has none and keeps a camera the application added; `ZoomAllOnLoad` is on by default. A load with no window up waits (no camera made, nothing moved), and once a window can give an aspect the data is framed: every corner on screen and between near and far, once only. A load with a window up frames at once; `ZoomAllOnLoad` False leaves the camera alone; `TvgScene.ZoomAll` refuses with no window or no data. |
| `SceneCamerasTest.dpr` | `Vulkan_Components_Camera`, `Vulkan_Components_Scene_Renderer` | `TvgScene.Cameras` as the Object Inspector and a DFM see it, with no Vulkan device. `AddBaseCamera` makes 'Default' (saved, active); the collection's `Add` names Camera1, Camera2; `IsDefault` and `DefaultCamera` switch the active camera (unknown names ignored); duplicate or empty names are refused; published settings reach the camera and switching to orthographic keeps the view's size at the target; `AddCamera` from code is not saved, replaces a camera of the same name and renames a camera already held; removing the active camera makes another active; a DFM round trip keeps only `SaveWithForm` cameras, their settings and the default. |
| `HUDManagerTest.dpr` | `Vulkan_HUD`, `Vulkan_Components`, `Vulkan_Components_Scene_Renderer` | The HUD settings as the subcomponent `Linker.HUD` (`TvgHUDManager`), with no Vulkan device. The linker owns it with the old defaults and its `HUDEnabled`/`HUDText`/`HUDPanelOpaque`/`HUDMouseMoveThreshold` still work through it; changes are reported (on/off apart from the rest) only when a value changes; a DFM stores the settings under `HUD`, and an older DFM with the linker properties still loads them; the rasterizer closes the panel up around hidden lines, draws no panel when nothing is shown and keeps room for the axis gizmo; the tool manager gives the tool mode, view mode (navigation and projection) and the world point under the cursor on the drag plane. |
| `PipelineCacheTest.dpr` | `Vulkan_Components` | The pipeline cache settings with no Vulkan device. `vgUserDataFolder` is `TPath.GetCachePath` (on Windows `%LOCALAPPDATA%`) plus the exe name, `vgUserDataRoot` replaces it, and only `aCreate` makes the folder. Device defaults: `PipelineCacheON` True, no handle and nothing loaded before enabling, `vgPipelineCacheFor(nil)` is `VK_NULL_HANDLE`. `PipelineCacheFileName` is '' with no file set and no physical device, joins a relative `PipelineCacheFile` to the user folder and keeps a rooted one. DFM: nothing written for the defaults, both properties written when changed. Creating, loading and saving a real cache: `PipelineCacheGpuTest` (see below). |
| `GPUTimingTest.dpr` | `Vulkan_GPUTimer`, `Vulkan_Components`, `Vulkan_HUD` | GPU timing with no Vulkan device. `TvgGPUTimingStats`: sections in first-seen order then `Total`, a name repeated in one frame adds up, a section missing from a frame counts as 0, only the last 30 frames count, `LastMs` from the newest, `Clear`, and `Summary` (total, then sections largest first). `TvgLinker.GPUTiming`: off by default, switching on starts afresh, written to the DFM only when on. HUD: `hiGPUTiming` is a default item, its line is drawn only with text, and every item with it still fits the panel. Real timestamps: `GPUTimerGpuTest` (see below). |
| `CullTreeTest.dpr` | `Vulkan_CullTree`, `Vulkan_Components_DataStore`, `Vulkan_Components_Camera` | Culling through PasVulkan's dynamic AABB tree, with no Vulkan device. `TvgCullTree` on 10,000 random boxes gives exactly the frustum and ray results of testing every box: when built, after moves, removes, empty boxes, always-visible objects, `Truncate` and regrowing. `vgRayHitsAABB` edge cases (inside, parallel, corner miss). `TvgVulkanDataStore.QueryFrustumObjects` / `QueryRayObjects` above `CullTreeThreshold` agree with the tree off and with `ShouldCullObject` after vertex writes, instance matrices, deletes, `cmNever`, `SetObjectBounds` and leaving `cmManual`; a small store after `ClearAll` too. |
| `ShadowMathTest.dpr` | `Vulkan_Components_Light` | The shadow's CPU side, with no Vulkan device. `vgDirectionalLight` (normalised, casts by default, white). `vgShadowLightMatrix` puts every corner of the data bounds inside clip space (x, y in -1..1, depth 0..1) for lights straight down, straight up, along an axis, slanted, far from the origin and over a flat plate; nearer the light means smaller depth; orthographic `w = 1`; a zero direction gives the identity and a single point stays finite. |
| `ScenePlayerTest.dpr` | `Vulkan_ScenePlayer`, `Vulkan_Components_Scene_Renderer` | The scene's animation player (`TvgScene.Player`), with no Vulkan device. An animation advances, loops, stops at its end without `Loop`, plays backwards and shows a time it is set to; each is switched on and off by its own `Playing`, and the real timer moves a playing one. While the main thread is busy for many intervals only one step waits for it (the old timer queued one per interval, about 140 in the test, which held up the mouse). `AutoPlay` and the loader's `aAutoStart` decide what a load starts. A loader's animations go when it loads again or its set is removed, all of them when the scene is replaced, and they stay when only the loader is freed. `vgAppendSceneFile` brings an appended file's animations along. The player's settings are saved in the DFM, its animations are not. |
| `FramePassTest.dpr` | `Vulkan_FramePasses` | The frame as passes, with no Vulkan device: barriers go to a recorder and are checked one by one. The use table; when a barrier is needed (layout change, write to order after, write after read) and when not (read after read, the same use asked for again before anything ran); discard from `UNDEFINED`, queue-family release, `Assume`, `MarkUsed`, depth aspects. One batched barrier per pass in the pass's own timing section, disabled passes skipped, `Validate` refusing a read nothing wrote (naming pass and image). Today's frame recorded the way `TvgFrame` and the render engine record it: offscreen + dynamic rendering + HUD, screen + dynamic rendering + HUD, screen + classic render pass with and without HUD, a frame reusing the last offscreen render, and an offscreen frame with a provider's `Readback` pass (one barrier to `TRANSFER_SRC` after the scene, the blit then needing none for the frame image; a readback of an image nothing drew refused). The `Shadow` pass: the map from rest into a depth attachment (discarded), then to shader reads in the scene's batch after the depth tests, and a frame with no shadow pass reading it with no barrier. Real frames: the GPU suite. |
| `AttachmentLoadTest.dpr` | `Vulkan_Components` | Render pass attachments read back from a DFM, with no Vulkan device. Format, usage and samples are not streamed, so a render pass saved after being enabled at design time read its attachments back with no usage bits (an Intel driver then failed with "A framebuffer attachment needs an attachment usage bit"). For depth/stencil, colour, MSAA and frame attachments, in a structure saved with `StoreStructure`: the usage is empty after a stream round trip, `RestoreFormatForType` (called from `SetEnabled`) fills it in for the type, keeps the name read back, and leaves a set-up attachment alone. |
| `DfmStorageTest.dpr` | `Vulkan_Components` | What a DFM keeps, with no Vulkan device. State a design-time enable fills in, and that is worked out again on every enable, is not saved, and what an older DFM holds is ignored: a render pass's built structure is saved only with `StoreStructure` and dropped on load without it; an extension's or layer's mode is saved only when the user set it, not when a component set it itself; a scene's `SceneState` is never saved and an older DFM's state is ignored. |
| `SkyBoxTest.dpr` | `Vulkan_SkyBox`, `Vulkan_Components_Scene_Renderer` | The sky, with no Vulkan device. `vgSunDirection` against known skies: solar noon at Greenwich and Sydney on a solstice, midnight below the northern horizon, sunrise due east and the sun overhead at the equator on an equinox. `vgMoonDirection` opposite the sun at a full moon, beside it at a new one, at right angles at first quarter. Azimuth/elevation round trips and `vgSkyToWorld` in both axis conventions. The generated panoramas are BMP files of the size asked for (a width rounded down to a power of two), join up at the seam, and come out the same every time. On a `TvgScene`: `vgSkyBox` makes one sky per scene, `Visible` adds and removes its store (one object, three vertices, two textures, not selectable, never culled, out of `GetDataBounds`); day and night modes, the sun set by hand and by the sky's own clock; the store is freed by `Load_Begin` and back after `Load_End` (`TvgSceneExtension.SceneReady`), back after `ClearScene` on its own, forgotten when the scene removes it, and stays off through a load when switched off. Environment mode (`skmEnvironment`): one cube in place of the two panoramas, shared by every frame, the studio at `EnvironmentResolution` (rounded down to a power of two), `EnvironmentBlur` clamped to 0..1; it follows the renderer's `EnvironmentFile` as it changes, as the renderer is unlinked (the studio) and linked again, and through a switch to day and back. `SkyBoxTest <folder>` also writes both panoramas there to look at. Drawing it needs a device. |
| `CaptureTest.dpr` | `Vulkan_Components_Camera`, `Vulkan_CaptureMath`, `Vulkan_Capture` | High-resolution capture, with no Vulkan device. `vgApplyProjectionWindow`: the whole window changes nothing, and a tile's projection puts every point where the whole picture would, moved and stretched to the tile, for perspective and orthographic and for a tile that overhangs the picture, with depth untouched. `TvgCamera.SetCaptureWindow`: the viewport's aspect is ignored for the whole picture's, the view-projection and cull planes follow the tile, `CaptureWindowScale` is the whole height over the tile's, `Revision` moves, `ClearCaptureWindow` draws as before, and a bad window is refused. `SetOrthographicScale`: metres at 1:50 on a 200 x 100 mm viewport is 10 x 5 units, edges landing on NDC +/-1, near and far kept. Units to mm, mm per unit at a scale, `vgFitStandardScale` (exact fit kept, 1:25 but not 1:2.5, enlargement to 2:1, height binding, empty input), `vgScaleText`, `vgPixelsForMm` (A4 and A1 at 300 dpi). Tile layout: counts, the clipped last tile, overhanging windows, tiles covering the picture once, neighbours sharing an edge. `TvgPNGWriter` in two calls: signature, IHDR and its CRC, IEND, nothing else in the file, and the rows inflating back with filter 0. `vgPixelsToRGBA` for BGRA, RGBA and both 10-bit packings, and refusing other formats. Drawing and reading back tiles needs a device. |

## Why these exist

They back the CPU-side frustum culling work. Culling is the kind of change
whose failure mode is *geometry silently disappearing* at certain camera
angles - easy to miss in a demo, hard to attribute later. The checks that earn
their keep are the ones asserting the culler does **not** reject something
visible:

- `AABBTest`: *centre outside, box overlaps* - a box whose centre is outside
  the frustum but which still pokes into view. A centre-only test passes every
  other check in the file and fails this one.
- `AABBTest`: *empty box is kept* - an object with no bounds must be drawn, not
  skipped.
- `FrustumTest`: signed distances, not just signs. Sign-only tests pass even
  with unnormalised planes; anything comparing a distance against a bounding
  volume's extent does not.
- `BoundsTest`: *manual Min/Max survives a vertex write* - an object whose
  bounds the application supplied, because a compute shader owns its
  geometry, must not have them quietly replaced by stale CPU positions.
- `BoundsTest`: *union Min/Max* over instance matrices. `TvgMatrix4x4S` is
  reinterpreted as a `TpvMatrix4x4` when the store reads an instance
  transform back; if that layout assumption were wrong the boxes would not
  move, or would move along the wrong axis, and these checks say which.
- `CullTest`: *no camera leaves the volume invalid* - a frame that cannot
  produce a cull volume must draw everything, not keep culling against the
  previous frame's camera.
- `CullTest`: *cut on the square viewport* / *drawn on the wide viewport* -
  one scene, two viewport shapes, one object that is genuinely visible in one
  and not the other. A single shared cull volume passes every other check and
  fails this pair.
- `CullTest`: *camera: volume valid after the frame* - runs the renderer's
  real per-frame step rather than its parts. It used to invalidate the
  volume after the scene published it, so nothing was ever culled while
  every check on the parts still passed.
- `CullTest`: *moved object still drawn (bounds only grow)* - pins a real
  limitation rather than hiding it. See below.

`CameraTest` backs the double-precision work
(`RunTime_Src/DOUBLE_PRECISION.md`), where the failure mode is geometry that
is drawn but in slightly the wrong place, or picking that misses, and only far
from the origin:

- `CameraTest`: *centred when ...ForAspect ran first* - the cached
  view-projection used to be rebuilt only by the constructor.
- `CameraTest`: *pixel -> ray -> pixel* at survey coordinates - the old ray
  started at the world origin, which looks right near (0,0,0) and nowhere else.
- `CameraTest`: *orthographic: a point above the target is in the top half* -
  orthographic cameras drew upside down.
- `PrecisionTest`: *no origin ... is over 10 mm* - proves the sweep can see
  float32 world coordinates fail, so the sub-millimetre results mean something.
- `PrecisionTest`: *20000 positions within the limit read back exactly* -
  fails if vertices go beyond `VG_LOCAL_COORD_LIMIT` (16,384) from the origin.
- `PrecisionTest`: *ShaderUseDouble switches it to a dmat4* - re-typing the
  descriptor used to raise `EComponentError`.

`ZoomAllTest` backs zoom to all data (`RunTime_Src/ZOOM_ALL_PLAN.md`), where
the failure mode is a view that looks fine on the developer's monitor and
clips the data on someone else's, or a plan view that renders nothing at all:

- *every corner on screen* **and** *fit is tight, not merely safe*, together.
  Either alone is trivially satisfiable - stand a mile back, or don't move -
  and it takes the pair to mean anything. They are measured through
  `GetViewProjectionMatrixForAspect`, the matrix the renderer actually draws
  with, not through the fit's own arithmetic.
- *fitted at 1:1* for the orthographic cases. `BuildProjectionForAspect`
  discards the stored left/right and re-derives width from the stored height,
  so an ortho fit that solves for width frames correctly at exactly one aspect
  ratio and clips at every other. Checking three aspects is what catches it.
- *look down: view matrix is finite*. Looking straight down with the obvious
  up vector - world up - makes `RecalculateViewMatrix` cross two parallel
  vectors, and every subsequent frame is NaN. The check is for a *finite*
  matrix rather than a plausible one, because that is the actual failure.
- *look down: screen up points north* / *east is to the right*. A plan view
  that is upside down or mirrored passes every framing check in the file.
- *target is the centre of the data*. The fit could place the eye correctly
  and leave the target behind, which looks right until the user orbits and the
  view swings away from what they just zoomed to.
- *near plane greater than zero* on a single point and on a zero-thickness
  plane - a contour set or a survey with one station. A fit that scales the
  near plane from the box size gives zero or negative here and the depth
  buffer collapses.
- *near/far follows the scene size* rather than being fixed: the same fit has
  to serve a 1 m object and a 10 km site without z-fighting on one or clipping
  the other.
- *empty box is refused and the camera is untouched*. `GetDataBounds` returns
  False for a scene with nothing in it, and the camera must stay where it was
  rather than jump somewhere meaningless.
- *skips invisible objects* and *skips cmNever objects*. Bounds are taken per
  object, not per store: `TvgObjectStore.GetVisible` is True if *any* object in
  it is visible, so a store-level filter silently zooms out to include hidden
  geometry. `RecomputeWorldBounds` only special-cases `cmManual`, so `cmNever`
  objects still carry a valid box and have to be excluded explicitly.
- *survey bounds: min is exact to 1 mm*. The union is taken in local float32
  and only the two final corners are converted to double through
  `LocalToWorld`. Adding `WorldOrigin` to a float32 corner instead rounds to
  the nearest 62.5 mm at six-digit coordinates, and the camera then frames a
  box that is not quite the data's.
- *ZoomAllPlanView switches to orthographic* - the projection has to be set
  before the fit runs, since the fit reads it to choose its branch.

Both conventions are run because the look-down direction, the plan view's up
vector and the survey-coordinate axis all change with `vgSetAxisConvention`,
and under Z-up two opposite corners of a Y-up box are no longer its min and
max - which is what `vgRangeFromYUp` is for.

## Known behaviour: bounds only grow

`SetObjectVertexPosition` accumulates bounds per write, so rewriting a vertex
to a new position extends the box to cover both the old and new places rather
than moving it. The error is in the safe direction - the culler keeps drawing
something it could have skipped - but an object animated by rewriting its
vertices accumulates a box that widens until it is never culled at all.

`TvgVulkanDataStore.RebuildObjectBounds` rescans the vertices and replaces the
box. Call it once after moving or rebuilding a mesh in place. Objects built
once and left alone never need it. `CullTest` asserts both halves: the moved
object is still drawn, and the rebuild culls it again.

## Adding a test

Copy the shape of an existing one: a `Check`-style helper that increments a
failure counter, one `procedure` per area, and `ExitCode := 1` if anything
failed. Then add its name to the `for %%T in (...)` list in `RunTests.bat`.

## Known numeric caveat

With a near/far ratio around 100000 (for example near 0.01, far 1000) the far
plane's extraction cancels two nearly equal numbers in `w - z`. In float32
that put the far plane about 0.5% too far away. The camera now builds its
matrices and planes in double, where the error is gone, and `FrustumTest`
asserts the far plane to 0.001 for that range too.

The float32 limits that remain are on the GPU side: vertex offsets within
16,384 of `TvgScene.WorldOrigin` keep three decimals, and a float32 `mat4`
view-projection places them to about 1 mm.

## OBJLoaderTest

Loads temporary OBJ files through the real loader and registry without a Vulkan device. Checks positions, bounds, indexed triangle winding, quad triangulation, negative indices, optional face attribute syntax, whitespace/comments, locale-independent decimals, homogeneous vertices, `v x y z r g b` vertex colours, the real `Samples/OBJ Files/TeaPot.obj` (skipped if absent), reload replacement, malformed input preserving the scene, missing files and rejected saving. Included in RunTests.bat.

## OBJMaterialTest

Loads temporary OBJ/MTL files and generated BMP/PNG/JPEG textures without a
Vulkan device. Checks scene-owned lighting/material data, relative texture paths,
bindings and retained image sources, UV seams, separate negative attribute
indices, smooth/flat normals, concave triangulation, lines/points, continuations,
missing/corrupt inputs preserving the scene, and data surviving a temporary
registry loader. It also checks PNG chunk lengths/dimensions and selects the
float/double and buffer/image-picking shader variants without activating them.
Warnings: none for a clean load; a missing library named as written (also an
unquoted name with spaces) with its material; only the missing one of two
libraries; a missing material once however often it is used; cleared by the
next load; and handed back by `vgLoadSceneFile`. Then the shipped
`Samples/OBJ Files/Plant Monstera 01.obj` with `Plants 190.mtl` (skipped if the
OBJ is absent): no warnings, its purple and black materials, Ns/Ks/opacity
from a tab-indented 3ds Max export, the colour in the vertices, the
triangle counts, and an orthonormal tangent frame at every vertex. Tangent
frames: tangent along +U and bitangent along +V, mirrored and rotated UVs, a
non-unit `vn`, no UVs, lines and points, a smooth-shaded bend whose shared
tangent leans between its faces, and the object ID at location 6 where
`OBJ.vert` reads it. Instancing: a loaded store given an instance matrix keeps
its object ID, gives existing and added copies an identity matrix, culls
against the union of its copies and selects `OBJInst` / `OBJInstDouble`.
Included in RunTests.bat. Uses the repository's VulkanShaders folder; pass an
alternative folder as its first argument when building elsewhere.

## STLTest

`Vulkan_STL` and `Vulkan_LoaderStorer_STL` without a Vulkan device. The
format: a box's area, volume (positive, so facing out), bounds and normals;
welding to eight corners without touching the source mesh, a tolerance weld,
a collapsed triangle dropped, open edges counted; smoothing a copy (the
source untouched, still watertight); parts largest first, a loose triangle
removed by count or by size, nothing removed under the limits; binary round trip, size,
name, attribute word, a binary header starting "solid" still read as binary,
a truncated file refused, empty meshes; ASCII round trip exact under a comma
locale, upper case, CRLF, several solids, a quad facet fanned, and malformed
files refused; a 200 000 triangle strip welded through the hash. The scene
side: `.stl` registered, welded and unwelded loads (vertex counts, smooth or
flat shading), `StoreScene` binary and ASCII giving the same triangles back,
`LoadMesh` and `SceneMesh`, hidden objects left out, and a missing or bad
file leaving the scene as it was. The format half also builds with Free
Pascal: `fpc -Mdelphi -Fu../RunTime_Src STLTest.dpr`. Included in
RunTests.bat.

## MeshBuilderTest

`Vulkan_MeshBuilder` without a Vulkan device: triangle lists, strips (winding
kept) and fans expanded, degenerate triangles dropped on request, line strips
to segments; a mesh written into a shaded store and read back (positions,
indices, made normals, default colour, zero UVs, given colours and UVs kept),
bad indices and normal counts refused; a scene walk that skips hidden
objects unless asked, filters by topology and gives world positions.
Crease normals (`Vulkan_MeshUtils.vgCreaseNormals`, `vgCreaseMeshNormals`):
a 90 degree fold keeps each face's own normal at a 40 degree crease and is
smoothed at 100, a copy of a vertex at the same position (a UV seam) does
not crease, shared vertices split with their UVs, and lines are left alone.
`TvgTextureTransform`: identity, and KHR_texture_transform's offset,
rotation and scale, by `Apply` and by its matrix.
Included in RunTests.bat.

## TextureScaleTest

The texture size limit in `Vulkan_Components_TextureInspector`, without a
device. `vgFitTextureSize` shrinks wide, tall and square sizes keeping their
shape and leaves sizes that fit alone; `vgDecodeTextureScaled` decodes a
3000 x 1000 BMP straight to 1000 x 333 RGBA with WIC (colours checked in
RGBA order), skips an image that already fits and refuses data that is not
an image. A progressive JPEG (which PasVulkan's decoder cannot read) is
flagged `NeedsSystemDecoder` by `InspectTexture`, with its size from the
frame header, and `aEvenIfFits` decodes it at its own size with WIC; a
baseline JPEG is not flagged. 32-bit builds check that `vgMaxTextureSize`
defaults to 4096. `vgShrinkTextureRGBA` averages each block of pixels. With
`vgSystemTextureDecoder` set to nil (as outside Windows with no FireMonkey)
the BMP still shrinks to 1000 x 333 and a square baseline JPEG decodes and
shrinks with PasVulkan's decoders, while a progressive JPEG returns False
rather than raising. On Windows the system decoder is WIC. PasVulkan's
Delphi JPEG decoder swaps a non-square image's sides unless
`Patches\0009` is applied: the test prints `vgPasVulkanJPEGSizeOK`, and a
64 x 32 JPEG must then decode correctly (fixed) or be refused and flagged
`NeedsSystemDecoder` (unfixed), never come out scrambled.
Included in RunTests.bat.

## TextureDecoderFMXTest

`Vulkan_TextureDecoderFMX` compiled and wired: on Windows WIC stays the
system texture decoder, elsewhere FireMonkey's codecs take over. No stream
gives False. Decoding through `TBitmapCodecManager` needs FireMonkey's
platform services, so it is tried on a device. `Vulkan_CommandLineFMX` is
compiled here too.
Included in RunTests.bat.

## MessageCenterTest

`Vulkan_Messages` with no window. Messages are kept (the oldest dropped past
`MaxMessages`), each listener is told, `ToString` gives
`[glTF] Not supported: skins`, and a message posted from a thread arrives on
the main thread (`CheckSynchronize`). Commands: names and aliases without
regard to case, quoted words kept together, the line echoed after its prompt
and kept in `History`, an empty line repeating the last command (unless
`RepeatOnEmpty` is off), an unknown command, HELP, CLS, and a command that
raises. Prompts: a CIRCLE command asks for a point, then a radius with a
default; bad input is asked again, an empty line takes the default, Esc
(`CancelPrompt`) runs the cancel handler. A loader's `AddWarning` and
`ReportUnsupported` (each feature once a load) reach its `MessageCenter`,
or the shared `vgMessageCenter`, and a freed centre is let go.
`Vulkan_CommandLineVCL` is compiled here too.
Included in RunTests.bat.

## LoadOptionsTest

Load options before a scene file loads. The OBJ loader's options come from
its published properties (not `FileName` or the base class's), the STL
loader chooses its own. Values go to text and back, and a bad one is refused
naming the option. `vgLoadSceneFile` calls `vgSceneLoadOptions` once with the
file and uses its change; Cancel raises `EvgSceneLoadCancelled` and leaves
the scene. The last choice is remembered per loader type. The VCL dialog's
editors, `Apply` (a bad value writes nothing) and Defaults are tested
without showing it.
Included in RunTests.bat.

## EnvironmentMapTest

Image-based lighting without a device. `Vulkan_EnvironmentMap`: half
floats; a uniform panorama gives 1 on every cube face and level and a
diffuse light of 1; sky over a black floor lights up, not down, half
sideways, on the right faces Y up and Z up; a bright spot lands on the face
it faces and moves with the turn; a turned build equals a plain one read
through `vgEnvironmentWorldToMap` (as the shader does); the studio; the
sky's background cube (`vgBuildBackgroundCube`: face sizes, every level,
level 0 the same as the lighting cube's); a
Radiance .hdr read run-length coded and flat, from a stream and a file. The
renderer: cube and parameters at global bindings 5 and 6 (also after a DFM
round trip), no cube built until enabled, then the studio's coefficients and
top mip level; `EnvironmentIntensity` and `EnvironmentRotation` reach the
parameters at once; an unreadable file falls back to the studio; the
properties stream, defaults not stored.
Included in RunTests.bat.

## SceneMarkersTest

`TvgScene.LightsON` / `CamerasON` without a device. Nothing is made while
both are off. LightsON gives one marker per light, each light type its own
shape (point: box and six rays, other: plain box, spot and directional
different again), in a LINE_LIST store that casts no shadow, is out of
`GetDataBounds` and whose objects cannot be picked; `UpdateMarkers` follows
`Lights`. CamerasON adds every camera but the one in use, also after another
is made the default, and a removed camera goes. The markers come back after
`Load_End` and `ClearScene`; both off takes the store out of the scene. The
properties are stored in a DFM only when set.
Included in RunTests.bat.

## InstancingTest

`Vulkan_Instancing` without a device. The placement matrix: pivot onto the
position, a turn about up and about another axis, scale, tilt to a given up.
The scatter: the same seed gives the same matrices, every copy on the surface
inside the region, upright within the scale range, points a sampler rejects
drawn again, minimum spacing kept, level surfaces stay upright with
AlignToSlope. A `TvgInstanceSet` over two stores: model bounds and base pivot,
the same copies in both with each store's own object ID, no vertex copying,
the world bound over every copy, fewer copies, none (drawn as nothing) and
back with the ID kept, a freed store leaving the set, and a prebuilt shader
with no `Inst` variant refused. Runs Y up, then the flat scatter Z up, with
a Y-up model stood up by `ModelUp` and its base pivot along that axis.
Included in RunTests.bat.

## AppendSceneTest

`vgAppendSceneFile` without a device, on OBJ files. A file appended to a
scene that already has a store: the store is returned, both are in the scene
and the new one belongs to it, the first keeps its vertices, the new geometry
is where the file put it, object IDs are set and distinct, and the material's
texture descriptor came across. Appending again adds another set. A bad file
raises and leaves the scene as it was. A loader already on a scene is refused
(pointing it elsewhere would clear that scene); a given loader with none is
used and let go. Appended stores take instanced copies, and the scene frees
them with its own. Included in RunTests.bat.

## ShaderFileNameTest

Checks that shader names are retained, replaced and cleared without requiring
files to exist during scene/store configuration. Verifies all three pipeline
stage filenames and that missing/empty shader files cannot enable a shader.
Also covers the shader file lookup (`vgFindShaderFile`): `ShaderFolderPath`
starts as this package's `VulkanShaders` (found from the exe, and from a
sibling `Vulkan_Package` checkout) and is the only folder searched -
not the exe folder or TEMP; its subfolders after the folder itself; a cached
hit re-checked when the file is deleted; a miss not cached;
`AdditionalShaderFolders` after `ShaderFolderPath`; a new `ShaderFolderPath`
taking effect at once and `''` finding the package folder again.
And `TvgObjectStore.PrebuiltShaderVariants`: off, the names are used as given;
on, a double view-projection adds `Double` to the vertex shader and storage-
buffer / image picking add `Pick` / `PickImage` to the fragment shader, with
the base names for a float, unselectable or renderer-less pipeline; and every
variant `Shader Compile.bat` should build is in `VulkanShaders`.
Runs without a Vulkan device; included in RunTests.bat.


FrameProviderLifetimeTest runs without a Vulkan device. It unregisters a provider
on another thread while two frames retain it, checks that new frames cannot
retain it, and checks removal completes only after both frames release it.
Provider removal must run outside provider callbacks. Removal waits for recording
and submission, then uses the device's thread-safe idle wait before callers may
free provider-owned GPU resources; normal frames keep nonblocking submission.
