# Vulkan_Package: render process

Source snapshots: base `61485b7`, PRO `b75ae2a`, plus the shadow/subpass parity fixes described here. This guide covers the base renderer, PRO's comm-thread renderer, shared DataStore/HUD infrastructure and source-based efficiency opportunities.

Here, **static rendering** means the **classic Vulkan render-pass path**, selected with `rmStandard`. Both paths can render moving objects and changing data. An unchanged offscreen image can also be reused; that is a separate optimization from selecting the rendering API.

## 1. Components and responsibilities

| Component | Responsibility |
| --- | --- |
| `TvgScene` | Holds scene objects/stores, lights and the shared world origin; supplies camera/light data to a renderer. |
| `TvgObjectStore` / `TvgVulkanDataStore` | Describes geometry and resources; keeps CPU vertex, instance and index data, object ranges, bounds, dirty ranges and GPU buffer slots. |
| `TvgRenderEngine` | Connects the scene to pipelines and global descriptors; prepares passes and optional shadows. |
| `TvgRenderEngine_Single` / `TvgRenderWorker` | Records the scene's draw commands in worker secondary command buffers. Single uses one worker; it does not mean one frame in flight. |
| `TvgGraphicPipeline` | Connects shader stages, vertex layout, topology, raster/depth state and descriptor layouts. Immutable pipeline state can be shared across worker/frame lookups. |
| `TvgLinker` | Connects renderer, device, swapchain and window; coordinates repaint requests, frame slots, rebuilds and presentation. |
| `TvgFrame` | Owns a reusable frame slot: primary command buffer, synchronization, optional offscreen image, pass list and timing state. |
| `TvgFramePassList` | Orders image uses, validates dependencies and emits image barriers between declared passes. Buffer-upload barriers remain the DataStore's responsibility. |
| Device / swapchain / window | Execute GPU work, supply presentable images and display the result. |

A **frame slot** and a **swapchain image** are different identities. A frame slot is reused after its own previous submission completes. The swapchain independently chooses which image the next acquisition returns. A shared DataStore can additionally map a renderer's frame to its own storage slot through `FrameSlot(aFrame)`.

## 2. One frame, from repaint to screen

```mermaid
flowchart TD
    A[Repaint or camera/data change] --> B[LinkerStartPrepare: select frame slot]
    B --> C[Wait for this slot's previous fence; reset commands]
    C --> D[Acquire a swapchain image]
    D --> E{Unchanged offscreen scene?}
    E -->|Yes, when reuse is allowed| F[Reuse the slot's existing scene image]
    E -->|No| G[Prepare camera, lights and global descriptors]
    G --> H[Uploads pass: dirty geometry to GPU]
    H --> I[Optional Shadow pass: both rendering paths]
    I --> J[Scene pass: dynamic or classic rendering]
    J --> K[Provider passes: for example capture readback]
    F --> K
    K --> L[Offscreen blit or stereo composite; HUD]
    L --> M[Transition swapchain image to PRESENT_SRC]
    M --> N[Submit primary commands once; signal completion]
    N --> O[Queue present; advance/reuse frame slots]
```

The diagram is a logical ordering, not a separate queue submission for every box. On the normal base path, geometry copies, shadow drawing, scene drawing and presentation preparation are recorded into **one primary command buffer and one graphics submission**. Presentation is then a separate Vulkan queue-present operation.

1. The linker coalesces repaint requests and checks whether the swapchain needs rebuilding.
2. `StartFramePrepare` waits for the selected slot's previous work **before** acquiring into its image-available semaphore. It acquires the next presentable image and resets image-state tracking.
3. A dirty scene prepares global data and records its pass list. A reusable `RT_FRAME` image can skip scene work and be presented again. Headset HUD content can require rerendering because it modifies the eye images themselves. Providers receive an `aSceneReused` flag; capture can decline reused frames.
4. The pass list executes recording callbacks in order. Image declarations cause layout/access barriers to be generated; classic render passes also perform their own attachment transitions, whose resulting state is recorded back in the tracker.
5. `PresentFrame` submits without immediately blocking on its fence. It waits for image acquisition at color-attachment and transfer stages, covering both drawing and copying into the swapchain image.
6. A render-finished semaphore is selected for the acquired image from the frame's semaphore table. Presentation waits on it. The frame fence protects later reuse of that slot's command and buffer resources.

When acquisition fails or preparation is cancelled, the normal submit/present flow is interrupted. An acquired image abandoned after a preparation error requires rebuild/recovery rather than blindly reusing its signaled semaphore.

### Screen versus offscreen targets

| Target | Scene color destination | Following work |
| --- | --- | --- |
| `RT_SCREEN` | Acquired swapchain image, or MSAA color resolved into it | Optional HUD; final present transition. No offscreen scene blit. |
| `RT_FRAME` | Frame-owned offscreen image, or MSAA color resolved into it | Optional readback; blit/downsample to the swapchain, or stereo composition; HUD; present transition. |

`FrameResolution` scales offscreen rendering dimensions, so increasing both width and height increases pixel work approximately with the square of that scale. Stereo adds view/layer work and composition. Neither choice changes how a DataStore supplies its geometry.

## 3. Dynamic and classic (static) rendering

```mermaid
flowchart TD
    A[Renderer enabled: build attachment/subpass configuration] --> B{Dynamic requested, feature granted, compatible subpass count?}
    B -->|Yes| C[Latch dynamic mode]
    B -->|No| D[Latch standard/classic mode]
    C --> E[PipelineRenderingCreateInfo; dynamic secondary inheritance]
    D --> F[VkRenderPass and VkFramebuffer; classic secondary inheritance]
    E --> G[Generated transitions; CmdBeginRendering]
    F --> H[CmdBeginRenderPass; attachment/subpass dependencies]
    G --> I[Execute worker scene draw commands]
    H --> J[Execute draws in subpasses; NextSubpass where required]
    I --> K[CmdEndRendering; resolve/track final image state]
    J --> L[CmdEndRenderPass; track attachment final layouts]
    K --> M[Common provider, composition, HUD and presentation stages]
    L --> M
```

| Detail | Dynamic: `rmDynamic` | Classic: `rmStandard` |
| --- | --- | --- |
| Vulkan rendering scope | `vkCmdBeginRendering` / `vkCmdEndRendering` | `vkCmdBeginRenderPass` / `vkCmdEndRenderPass` |
| Attachments | Supplied through rendering attachment structures | Declared by a render pass and selected through a framebuffer |
| Graphics pipeline compatibility | Attachment formats, sample count and view mask via dynamic-rendering information | Render-pass/subpass compatibility |
| Secondary commands | Dynamic-rendering inheritance describes attachment compatibility | Render-pass inheritance describes the render pass/subpass |
| Subpasses | Current base dynamic path uses a compatible single-subpass configuration | Supports classic subpass sequencing |
| Geometry consumption | Same stores, uploads, bindings and draw calls | Same stores, uploads, bindings and draw calls |
| Scene lighting | Supported by compatible shaders | Supported by compatible shaders |
| Built-in shadow pass | Supported when enabled and a light/caster qualifies | Supported with a separate compatible depth-only render pass |

`RenderingMode` is the request. `ActiveRenderingMode` / `UseDynamicRendering` describe the chosen path. Dynamic is the default request, with fallback to standard if the required feature/commands are unavailable, device configuration disables it, or the subpass configuration requires the classic path.

The result is **latched for the renderer's active lifetime** so pipeline creation, secondary inheritance and frame recording agree. Changing structural options can disable/rebuild the renderer; it is not a per-draw switch.

Dynamic rendering does not eliminate render configuration, image barriers, depth buffers or pipeline creation. It replaces Vulkan render-pass/framebuffer objects for the rendering scope. It also does not mean dynamic vertex data: both APIs use the same dirty-data upload mechanism.

## 4. How a DataStore becomes pixels

```mermaid
flowchart TD
    A[Loader, mesh builder or application edits] --> B[CPU vertex, instance and index arrays]
    B --> C[Object ranges, bounds, dirty ranges and revisions]
    C --> D[UploadFrameData: resolve storage slot; ensure GPU capacity]
    D --> E[Copy dirty bytes into staging buffers]
    E --> F[Record buffer copies into primary command buffer]
    F --> G[TRANSFER_WRITE to VERTEX_ATTRIBUTE_READ / INDEX_READ barriers]
    G --> H[Bind pipeline and descriptor sets]
    H --> I[RecordVulkanCommand calls VulkanDraw]
    I --> J[Filter objects: deleted/empty, LOD and camera culling]
    J --> K[Bind vertex, instance and index ranges; push object data]
    K --> L[Draw or DrawIndexed, including instances]
    L --> M[Vertex shader transforms positions and normals]
    M --> N[Rasterization, depth test and fragment shading]
    N --> O[Color/depth attachments; later composition and presentation]
```

### CPU storage and GPU copies

A store holds packed geometry arrays plus object records describing where each object's vertices, indices and instances live. An index stream refers to vertex data; an instance stream supplies per-instance attributes such as transforms and identifiers. A store's binding/attribute descriptions tell the pipeline how to interpret those bytes.

Edits mark affected data ranges dirty. `PrepareSceneObjectData` walks the render-pass pipeline/store connections and deduplicates stores so one store need not be uploaded repeatedly because it appears in several connections. `UploadFrameData` chooses the appropriate storage slot and ensures its GPU buffers have enough capacity.

`TvgVulkanDataStore.UploadAllDataUsingCommand` records copies for the dirty vertex, instance and index ranges. Staging storage and destination buffers are managed per storage slot. The upload records buffer barriers from transfer writes to the vertex/index consumers before drawing.

An unchanged, already initialized slot does not need its geometry copied again. New/grown slots can need broader uploads. Upload bookkeeping uses submission receipts so merely recording a copy and then abandoning its command buffer does not falsely leave that slot marked initialized.

### Bindings and drawing

On the single-worker renderer, a `TvgRenderTask` supplies the frame, subpass, pipeline/store and resources. The worker records secondary commands, binds the appropriate pipeline and resources, and calls:

`ObjectStore.RecordVulkanCommand(...)` → `TvgVulkanDataStore.VulkanDraw(...)` → Vulkan buffer bindings and draw commands.

The draw loop chooses the current storage slot's buffers, rejects unusable/empty records, applies LOD selection and camera-frustum culling where enabled, and emits indexed or non-indexed draws with the relevant instance count. Large eligible stores can use the dynamic AABB tree to visit visible candidates. Successive draws can reuse buffer bindings when their ranges permit it.

Shaders receive two different kinds of input:

| Input | How the GPU receives it |
| --- | --- |
| Positions, normals, UVs, colors and instance attributes | Vertex/instance buffers, interpreted by pipeline attribute descriptions |
| Connectivity | Index buffer for indexed draws |
| Camera/view-projection, lights and shadow data | Renderer-global descriptors; prebuilt shaders use set 0 |
| Scene/store/material resources such as textures | Additional descriptor sets and bindings defined by that pipeline's resource layout |
| Small per-object state, where declared | Push constants, for example the object color override |

The vertex shader transforms positions and normals. Rasterization produces fragments. The fragment shader combines material/texture/vertex color with the selected lighting mode. Depth/stencil and blending determine what reaches the attachments. The CPU DataStore itself is not read directly by the GPU: commands bind its uploaded GPU buffers and descriptor resources.

## 5. Lighting: data preparation and shading

The scene prepares lights for each renderer/frame through `PrepareGlobalAndSceneDescriptors` and the scene's global-data update. CPU positions are converted into **WorldOrigin-relative coordinates**, matching the geometry and camera conventions. This keeps the shader from working directly with very large world-coordinate values.

For the prebuilt surface shaders, set 0 binding 2 is a storage buffer of `TvgLightGPUData`: position/range, direction/type, color/intensity and cone parameters. The renderer uploads the current frame's global resources before their shaders consume them. GPU light capacity is bounded by the global descriptor configuration (`MaxGlobalLights`).

| Lighting mode | Fragment behavior |
| --- | --- |
| `vlmUnlit` | Returns the base material/texture/vertex color. |
| `vlmHeadlight` | Two-sided camera-aligned diffuse shading, using the absolute normal/light dot product and ambient contribution. |
| `vlmSceneLights` | Adds active directional, point and spot-light contributions plus ambient. With no active lights, returns the base color. |

Directional lights use a direction independent of distance. Point lights use distance attenuation with an optional range fade. Spot lights additionally attenuate across inner/outer cone angles. The shared shader normalizes normals safely; a missing/zero normal falls back to the base color.

Instanced normals use a cofactor-based transform equivalent in direction to inverse transpose, including nonuniform and mirrored scaling. `LightingMode` and ambient select behavior; normal generation/flat-versus-smooth shading is a separate geometry/shader concern. The supplied shared lighting is diffuse shading, not a complete metallic/roughness PBR implementation.

PRO's generated shaders can embed the same lighting and shadow lookup functions. Its supplied glTF and DXF shaders also participate when built/deployed with matching base shader resources.

## 6. Shadow creation and use

```mermaid
flowchart TD
    A[Shadows enabled: dynamic or classic scene] --> B[Select first eligible directional light]
    B --> C[Fit orthographic light matrix to scene data bounds]
    C --> D[Upload light matrix and parameters; flag the shadowed light]
    D --> E[Select this frame slot's depth map and caster pipelines]
    E --> F[Shadow pass: clear depth to 1; draw eligible stores depth-only]
    F --> G[Barrier: depth attachment writes to fragment shader reads]
    G --> H[Scene fragment shader projects position into light space]
    H --> I[Biased depth comparisons through sampler2DShadow; 3x3 PCF]
    I --> J[Attenuate this directional light; combine with other lighting]
```

1. `TvgRenderEngine.Shadows` must be enabled and the active path must support the built-in shadow pass. The first directional light in the eligible uploaded light range with `CastShadows` is selected. No qualifying light/bounds means shadows are disabled for that frame.
2. `vgShadowLightMatrix` fits an orthographic light view-projection around the scene's data bounds, expressed relative to `WorldOrigin`. The renderer writes the matrix and parameters and flags the corresponding GPU light through `ConeAngles.z`.
3. A depth map and compatible depth-only render pass/framebuffer are maintained per frame slot. `ShadowMapSize` defaults to 2048. With shadows off, the descriptor has a small cleared fallback map and an off flag, keeping shader bindings valid.
4. `AddPreScenePasses` registers a `Shadow` pass between uploads and the scene. Stores qualify through `CastShadows`, depth testing, triangle topology and an available prebuilt `<BaseVertName>Shadow` shader; instanced stores use the corresponding instance variant. `GetShadowPipeline` supplies a depth-only pipeline and the pass consumes the same uploaded geometry through `RecordVulkanCommand`.
5. The pass clears depth to 1 and writes nearest light-space depth. It uses an inline depth-only classic render pass, without a color attachment or fragment shader, independently of whether the scene itself uses dynamic rendering. This also works when the device cannot enable dynamic rendering. Camera-frustum culling is disabled for shadow draws because an offscreen object can still cast a visible shadow. The draw implementation can still apply its LOD rules.
6. The pass graph transitions the map from depth-attachment use to shader-read use before scene fragments sample it. The prebuilt layout uses set 0 binding 3 for matrix/parameters and binding 4 for the comparison sampler/map.
7. The fragment shader projects the surface into light space and performs biased depth comparisons with a 3x3 percentage-closer filter. Raster depth bias and a normal-based lookup offset reduce self-shadowing artifacts. The shadow factor attenuates the marked directional light; it does not darken all lights or the ambient term indiscriminately.

Current built-in limits: one selected directional light, one scene-wide map, and supported caster shaders. Both classic and dynamic scene paths record the shadow pass. Point/spot shadow maps and cascades are not generated here. A large scene-wide light box spreads the available texels over more area, reducing shadow detail. Unlit and headlight modes do not use scene-light shadows.

## 7. Synchronization, lifetime and cost

| Mechanism | What it protects or costs |
| --- | --- |
| Frame-slot fence | CPU reuse of that slot's commands and GPU resources; wait at slot reuse rather than immediately after every submit. |
| Image-available semaphore | Orders swapchain-image use after acquisition; color and transfer consumers must be covered. |
| Render-finished semaphore | Orders presentation after rendering/composition completes. |
| Pass image barriers | Layout changes and memory ordering between image producers/consumers. They do not replace upload-buffer barriers. |
| Provider retention | Keeps registered pass providers alive through recording/submission or cancellation; removal drains users and waits for GPU work before resources can be freed. Unregister outside provider callbacks. |
| Shared graphics pipeline | One immutable pipeline handle per pipeline object can serve worker/frame lookups; descriptor data remains frame-specific. |
| Dirty-range uploads | Reduce transfer volume; capacity changes and newly initialized slots can still need full copies. |
| Frustum/LOD selection | Reduces draw/vertex work; shadow drawing deliberately uses different camera-culling rules. |
| Offscreen resolution, MSAA and stereo | Increase attachment memory, bandwidth, pixel work and/or composition work. |
| Shadows | Add a depth pass, caster draw work, map memory and filtered lookups in the scene shader. |
| `GPUTiming` | Adds timestamp sections around recorded passes; compare GPU measurements with CPU preparation time to identify the actual bottleneck. |

Descriptor, buffer and pipeline lifetime must outlast both command recording and GPU execution. A pass list describes order; recording a pass does not itself submit or finish it.

## 8. PRO rendering and the threaded renderer

PRO extends the base package rather than replacing its GPU storage and window system. Loaders, scene models, edit tools and shader generation add content and resources. The renderer chosen by the application determines how that content is recorded. A PRO scene can use the base `TvgRenderEngine_Single`; importing PRO does not automatically make rendering threaded.

The concrete threaded implementation discussed here is **`TvgCommThread_RenderEngine`**, in PRO's `Samples/Renderers/Vulkan_Renderer_CommThread.pas`, with queue infrastructure in `CommThread.pas`. This section includes the parity fixes against PRO `b75ae2a`. The separate `TvgOMNIRenderer` in `RunTime_Src/Vulkan_OMNIThread_Renderer.pas` contains substantial stub/empty methods in this checkout; it should not be treated as an equivalent complete rendering implementation.

### Thread ownership and handoff

```mermaid
sequenceDiagram
    participant Main as Main/UI thread
    participant Manager as PRO manager thread
    participant Workers as Recording workers
    participant GPU as GPU / presentation
    Main->>Main: Acquire frame; prepare globals, uploads, descriptors, draw list and HUD snapshot
    Main->>Manager: FJ_PREPAREFRAME_START(frame, draws)
    Manager->>Manager: Execute shared pass graph: shadow, then dynamic/classic scene
    Manager->>Workers: For each scene subpass: begin distinct secondary, bind/draw, end
    Workers-->>Manager: Completion messages
    Manager->>Manager: Join/execute secondaries in order; NextSubpass where needed; shared tail
    Manager-->>Main: Completion dispatched through TThread.Queue
    Main->>Main: FinishFramePrepare and shared linker completion
    Main->>GPU: Submit frame primary; queue present
    GPU-->>Main: Slot fence makes later reuse safe
```

| Stage | Base `TvgRenderEngine_Single` | PRO `TvgCommThread_RenderEngine` |
| --- | --- | --- |
| Global/camera/light preparation | In the base frame-preparation path | `PrepareFrameOnMainThread`, before handoff |
| Geometry uploads | `Uploads` pass in the base pass list | Recorded on the main thread into the primary before the manager receives it |
| Resource/descriptor preparation | Base/worker preparation on the single-renderer call path | Pipeline resources and the pipeline/store draw list are prepared on the main thread |
| Scene command recording | One worker, invoked synchronously by the base renderer | Manager plus either its local worker or multiple recording threads |
| Primary command ownership | Base preparation records it | Main starts it, then hands it to the manager; the manager continues it without resetting away the uploads |
| Scene scope | Shared `RecordPreparedFrame` / `Scene` pass | Manager calls the same `RecordPreparedFrame`; scene callbacks dispatch subpass worker jobs |
| Post-scene work | Shared providers, composition, HUD and present passes | Same shared frame graph; no separate handwritten scene/tail orchestration |
| Completion/submission | Base completion chain | Queued main-thread callback rejoins that completion chain; the shared frame submits/presents |

`TM_SINGLE` in PRO still moves recording to the **manager thread**; tasks execute using that manager's local render worker. It is distinct from the base single renderer. `TM_MULTITASK` creates recording-worker threads. The manager sends begin-recording, pipeline-bind, store-draw and end-recording tasks to them for the current scene subpass.

The draw list contains **pipeline/store pairs**, not one task per individual object. Each store draw can iterate many objects. Workers receive contiguous runs of that list, allocated by draw-list index. After every participating worker finishes a subpass, the manager executes their secondaries in worker order before the shared classic scene loop advances with `CmdNextSubpass`. Draw-list entries carry their subpass index; each callback selects only its own entries. The slowest run determines when that subpass join can complete.

These are CPU recording threads. They do not imply separate GPU queues for every worker, parallel GPU submissions, or simultaneous unsynchronized writes into one primary command buffer. Primary ownership is handed off serially; each worker records its own secondary and pool resources.

The main thread remains important: it prepares data and descriptors, captures the HUD and dispatches the completion that submits the result. Long UI callbacks or blocked queued completions can therefore delay presentation after recording has finished. Shutdown and resource changes must bring frames home before freeing stores, workers or pipelines. PRO's `FinishFrameInFlight` processes queued completions during teardown; provider removal also allows queued main-thread completions to run while it drains users.

### Shared shadow and subpass orchestration

The base and comm-thread renderers now use the same frame-pass orchestration. Main-thread PRO preparation records geometry uploads, captures UI/HUD inputs, and builds the pre-scene pass list (including shadow caster pipeline/resource preparation). The manager continues the primary through `RecordPreparedFrame`: shadow writes and their shader-read transition precede the scene, followed by the shared provider/composition/HUD/presentation tail.

- **Shadows:** both dynamic and standard scenes use a compatible depth-only render pass for the shadow map. Dynamic-rendering support is not a prerequisite for that depth pass. PRO prebuilt glTF/DXF and generated receiver shaders retain their existing lighting support. Generated stores still need a compatible depth-only caster shader before they can cast.
- **Subpasses:** the base single renderer now draws only the requested subpass's stores. PRO tags its snapshot draw list by subpass, joins that subpass's workers, executes their secondary buffers in worker order, and lets the shared classic loop advance to the next subpass. Empty subpasses still advance normally. Multiple scene subpasses select the standard scene path even when dynamic rendering was requested.
- **Secondary lifetime:** every worker has a distinct secondary for each frame-slot/subpass pair. Recording a later subpass must not reset the earlier secondary already referenced by the primary. These buffers are reused after the owning frame-slot fence completes.
- **Custom structures:** the render-pass enable path honors `OnRenderPassBuild`. Attachment collection copies preserve the actual attachment reference and layout, allowing compatible custom subpasses to be built without copying incomplete metadata.
- **Timing:** shadow, scene and tail pass sections use the shared graph. PRO geometry uploads are still recorded before the main-to-manager handoff; the shared `Uploads` callback is therefore a no-op there. Do not treat that label as a measurement of PRO's main-thread staging/copy-recording time. Measure main preparation separately.
- **Errors:** worker failures return an error completion so the main thread cancels the frame and requests rebuild, rather than presenting partial recording. The registry/resource lifetime requirements in section 7 continue to apply.

The GPU parity matrix exercises base single, PRO manager-local single recording and two-worker recording; standard/dynamic requests; one or three scene subpasses; and real shadow-depth readback. The classic shadow path is exercised even with a standard scene. Broader behavior remains covered by the existing screen/offscreen, MSAA, HUD, draw-order, picking, live-edit, resize and teardown tests.

## 9. HUD: inputs, rasterization and composition

The HUD is implemented in the **base package** and reused by PRO. `TvgHUDManager` exposes selectable lines/options through `Linker.HUD`; the linker gathers a `TvgHUDInfo` record. Inputs include view/camera state, frame/render statistics, optional GPU timing, text, crosshair and gizmo information. PRO tools can contribute status such as the active edit tool and world/work-plane cursor information.

```mermaid
flowchart TD
    A[Main-thread camera, window, statistics and PRO tool state] --> B[GatherHUDInfo / CaptureHUD snapshot]
    B --> C[Pure CPU vgRasterizeHUD]
    C --> D[RGBA atlas pixels: 480 by 176]
    D --> E[Map staging; copy pixels; flush; unmap]
    E --> F[Copy buffer into HUD image; transition to transfer source]
    F --> G{Composition target}
    G -->|Normal window| H[Overlay panel and crosshair on swapchain image]
    G -->|Headset| I[Overlay into eye layers before stereo distortion/composition]
    H --> J[Presentable image]
    I --> J
```

### Base and PRO behavior

On the base synchronous path, the overlay can gather inputs when it records. PRO's `PrepareFrameOnMainThread` calls `CaptureHUD` first: it snapshots the HUD enable flag and input record, and initializes atlas resources if necessary. The manager can then rasterize that snapshot without asking the window or camera for live UI state. `HUDEnabledForFrame` uses the captured flag, keeping scene-end transitions and the actual overlay consistent for that frame.

`RecordHUDOverlay` calls the pure rasterizer, maps a per-frame staging buffer, copies pixels and records an upload into a transfer-capable HUD image. It then overlays the atlas onto the current destination using transfer operations. This implementation is **not a text draw call through the scene's material pipeline**.

- An opaque panel can use a rectangular blit.
- A transparent panel/crosshair is represented as runs of nonzero-alpha pixels. `BlitOpaqueSpans` scans rows, builds `VkImageBlit` regions and batches regions into a blit command. It preserves holes rather than providing general fractional-alpha text blending.
- Overlapping panel/crosshair writes are ordered by a transfer-write barrier where needed.
- For ordinary window output the overlay follows scene drawing or the offscreen blit. Window stereo composition gets the HUD afterward where appropriate.
- For a headset the HUD is drawn into the eye images before they are distorted/composited, so it follows the eyes. Because this changes the cached eye image, repeated overlays must not accumulate; the frame-reuse logic forces scene refresh when required.

### HUD costs and improvement options

The atlas is `480 × 176 × 4 = 337,920` bytes (330 KiB). The current overlay rasterizes and copies a full atlas into staging each time it records, even if only a small label changes. At 60 overlays/second, that staging copy alone represents about 20.3 MB/s of pixel data, excluding rasterization, GPU transfers, region construction and any extra views. This is an arithmetic scale estimate, not a measured bottleneck.

Possible improvements are to cache unchanged content, split static glyph/graphics data from changing text, upload changed rectangles, reuse pixel/region scratch arrays, and keep staging mapped where the allocator and synchronization rules permit. Keep revisions **per frame slot**, because each slot owns resources that may still be in flight. Frequently changing counters/GPU timing can defeat whole-HUD caching; update those lines at a lower display rate if acceptable.

For complex transparent overlays, compare the span-blit path against a small textured-quad/instanced-glyph renderer with alpha blending. It may reduce region-building CPU work, but adds pipeline/descriptors and rendering-scope transitions; measure the crossover rather than assuming it wins for this small atlas.

## 10. Bottlenecks and improvement priorities

The items below are source-based candidates. No new GPU/CPU timing measurements were taken for this guide. Fix correctness/parity gaps before interpreting performance differences as renderer speedups.

| Area | Source-visible cost or limitation | Improvement and validation |
| --- | --- | --- |
| Shared orchestration and subpass joins | Scene subpasses impose serial boundaries even with multiple recording workers | Keep the common graph and validated ordering; optimize work inside a subpass rather than executing later-subpass commands early. |
| Main-thread preparation | Geometry staging, descriptor updates, draw-list construction and HUD capture happen before PRO hands off recording | Measure each phase. Cache stable draw/resource structures by revision; keep dirty uploads narrow. Move work only after producing immutable snapshots and establishing resource lifetime. |
| Manager polling | Manager uses zero-timeout polling while active and `Sleep(1)` when idle | Consider event-driven waits, batched completion notifications and coalesced wakeups. Preserve reset-before-drain ordering and wake on shutdown/new work. Measure CPU usage and wake-to-submit latency. |
| Task granularity | A bind task and draw task are queued per pipeline/store pair, plus begin/end/completion traffic | Batch a contiguous range into one worker task. Keep bind/draw ownership on the same worker and preserve secondary execution order. |
| Unbalanced work | Equal counts of pipeline/store pairs need not represent equal object/draw costs; one large store remains one store task | Partition contiguous ranges using measured or estimated recording cost. Consider safe object-range recording for a dominant store only after defining immutable snapshots and disjoint command ownership. |
| Store lock contention | `VulkanDraw` holds a store critical section while inspecting objects and recording draws | Multiple workers/windows using the same store can serialize. Profile lock wait; reduce lock scope with versioned draw snapshots rather than removing protection. |
| Completion latency | Manager completion returns through `TThread.Queue` to the main thread before submission | Keep UI callbacks short, instrument queue delay, coalesce status/log messages. A dedicated submission thread is a larger design change requiring explicit queue/window/lifetime ownership. |
| Queue capacity and failed sends | Thread queues have finite capacity; task production can grow with the scene | Check/enforce send success and backpressure, with cancellation/error completion. Increasing capacity alone does not guarantee correctness or throughput. |
| Pass and temporary allocations | Pass objects, closures, draw lists, deduplication maps, HUD pixels/regions and query results can allocate during preparation | Cache stable structures or reuse bounded scratch storage; invalidate by revision and keep storage per frame/worker where needed. Do not retain closures that capture stale frame resources. |
| Geometry upload bandwidth | Large dirty ranges, rebaked geometry and growth/reinitialization increase staging/copy work | Prefer per-instance transforms for repeated/moving geometry where appropriate; batch edits, retain capacity and verify submission-receipt handling on cancellation. |
| GPU pixel cost | Supersampling, MSAA, stereo and overdraw can dominate regardless of CPU recording threads | Sweep resolution/MSAA/shadow settings independently. Reduce avoidable full-screen copies and draw work; preserve required resolves/layout transitions. |
| Shadow rendering | Casters add depth draws and filtered shadow lookups; one scene-wide map may have poor detail | Consider light-volume caster culling, revision-based map reuse, or tighter/cascaded maps when justified. Invalidate on light, caster, transform, origin and scene-bound changes. Camera-only motion need not always redraw a fixed light-space map. |
| HUD | Full rasterization/staging, span scans and atlas transfers recur | Profile opaque/transparent modes and headset HUD separately; apply the caching/upload options above. |
| Resource creation and rebuilds | Pipeline/shader/descriptor creation and device-idle waits stall interactive work | Keep structural changes outside hot loops, use the pipeline cache/shared handles, prepare needed variants early, and reserve device-wide waits for safe removal/rebuild paths. |

Adding threads primarily helps when **CPU scene-command recording** is a large enough fraction of frame time. It cannot remove serial main-thread preparation or GPU pixel/shadow work, and synchronization/queue overhead can make small scenes slower. Start with a modest worker count and benchmark; do not assume one worker per logical CPU is optimal.

## 11. A practical profiling plan

1. Use one fixed camera/scene and identical output resolution, lighting, shadows, HUD, MSAA and stereo settings. Record which renderer and active API path are actually selected; verify both renderers record the same shadows and compatible subpass structure.
2. Compare base single, PRO `TM_SINGLE`, and PRO `TM_MULTITASK` at several worker counts. Include a mostly static scene, many small stores, one very large store and a frequently edited/animated scene.
3. Measure the CPU stages separately: fence/acquire wait, globals/descriptors, upload preparation, draw-list/HUD snapshot, worker recording, manager join/tail, completion-queue delay and submit/present call time. Record lock waits, task counts and queue failures.
4. Use GPU timestamp sections for uploads, shadows, scene, composition and HUD where the renderer actually records those sections. CPU API call duration does not measure GPU execution. Scene/shadow/tail labels now use the shared graph, but PRO main-thread uploads are recorded before its graph executes; instrument that phase separately.
5. Change one candidate at a time: HUD off/on, opaque/transparent, shadow map size, frame resolution, MSAA, worker count, stable versus edited geometry. Capture median and high-percentile frame times, CPU utilization, upload bytes, draw counts and GPU pass time after warmup.
6. Validate the optimized path with dynamic/classic, screen/offscreen, stereo/headset where available, capture, shared stores/windows, cancellation and teardown. Keep bounds, LOD, transparency/draw order, resource lifetime and synchronization correct while reducing work.

A useful CPU critical-path model for the threaded renderer is:

`main preparation + handoff + slowest worker run/manager coordination + manager tail + queued-completion delay + submit/present overhead`

The GPU then has its own pass execution and presentation timing. CPU and GPU work can overlap across frame slots, so neither summing all thread CPU durations nor adding CPU and GPU frame totals directly predicts displayed frame time.

## 12. Source map

| Topic | Source and entry points |
| --- | --- |
| Frame orchestration and synchronization | [Vulkan_Components.pas](../RunTime_Src/Vulkan_Components.pas): `TvgLinker.LinkerStartPrepare`, `TvgFrame.StartFramePrepare`, `PresentFrame`, `AddPresentPasses` |
| Dynamic/classic scene recording | [Vulkan_Components.pas](../RunTime_Src/Vulkan_Components.pas): `StartRenderEnginePrepare`, `CmdBeginDynamicRendering`, `CmdEndDynamicRendering`, `RecordClassicScene` |
| Worker drawing | [Vulkan_Renderer_Single.pas](../RunTime_Src/Vulkan_Renderer_Single.pas): `AddSceneRenderCommands`; [Vulkan_Components.pas](../RunTime_Src/Vulkan_Components.pas): `TvgRenderWorker`, `RecordVulkanCommand` |
| Geometry storage/upload/draw | [Vulkan_Components_DataStore.pas](../RunTime_Src/Vulkan_Components_DataStore.pas): `UploadFrameData`, `UploadAllDataUsingCommand`, `VulkanDraw`, `FrameSlot` |
| Pass declarations and image barriers | [Vulkan_FramePasses.pas](../RunTime_Src/Vulkan_FramePasses.pas): `TvgFramePassList.Execute`, `vgPlanImageBarrier` |
| Lighting and shadow preparation | [Vulkan_Components_Scene_Renderer.pas](../RunTime_Src/Vulkan_Components_Scene_Renderer.pas): `SetLightData`, `SetShadowData`, `GetShadowPipeline`, `AddPreScenePasses` |
| Light packing and light matrix math | [Vulkan_Components_Light.pas](../RunTime_Src/Vulkan_Components_Light.pas): `TvgLightToGPUData`, `vgShadowLightMatrix` |
| Fragment lighting and shadow lookup | [Lighting.glsl](../VulkanShaders/Lighting.glsl), [ShadowFactor.glsl](../VulkanShaders/ShadowFactor.glsl), [ShadowMatrix.glsl](../VulkanShaders/ShadowMatrix.glsl), [ShadowMap.glsl](../VulkanShaders/ShadowMap.glsl) |
| PRO threaded renderer | [Vulkan_Renderer_CommThread.pas](../../Vulkan_Package_PRO/Samples/Renderers/Vulkan_Renderer_CommThread.pas): `PrepareFrameOnMainThread`, `StartPrepare`, `Render_Draws`, `FinishPrepare`, `HandlePrepareFrameMessage` |
| PRO queue implementation | [CommThread.pas](../../Vulkan_Package_PRO/Samples/Renderers/CommThread.pas): task queues, events and `TThread.Queue` completion dispatch |
| HUD rasterization and inputs | [Vulkan_HUD.pas](../RunTime_Src/Vulkan_HUD.pas): `TvgHUDManager`, `vgRasterizeHUD`; [Vulkan_Components.pas](../RunTime_Src/Vulkan_Components.pas): `GatherHUDInfo`, `CaptureHUD`, `RecordHUDOverlay` |
| Related guides | [Dynamic rendering](../RunTime_Src/DYNAMIC_RENDERING.md), [Lighting](../RunTime_Src/LIGHTING.md), [Capture](../RunTime_Src/Vulkan_Capture.pas), [GPU timing](../RunTime_Src/Vulkan_GPUTimer.pas) |

The HTML companion renders the six diagrams without external libraries. The Markdown file keeps their editable Mermaid source.