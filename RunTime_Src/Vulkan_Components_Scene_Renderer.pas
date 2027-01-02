unit Vulkan_Components_Scene_Renderer;

{------------------------------------------------------------------------------
  Vulkan_Components_Scene.pas - REFACTORED VERSION
  Simplified scene and object management working with refactored DataStore
  
  KEY SIMPLIFICATIONS:
  - Objects directly track their start/count in global buffers
  - No more binding lookups - objects know their ranges
  - Removed multi-vertex-set and multi-index-set complexity
  - Simpler API - just object index + local index
------------------------------------------------------------------------------}

interface

{$INCLUDE VulkanPackage.inc}

uses
  {$IFDEF FASTMM5}
  FastMM5,
  {$ENDIF}
  System.SysUtils,
  System.Generics.Collections,
  System.Generics.Defaults,
  System.Classes,
  System.TypInfo,
  System.Math,
  System.SyncObjs,
  {$IFDEF TIMINGON}
  System.Diagnostics,
  {$ENDIF}
  Vulkan,
//  PasVulkan.Types,
  PasVulkan.Math,
  PasVulkan.Math.Double,
//  PasVulkan.Collections,
  PasVulkan.Framework,
  Vulkan_Assert,
  Vulkan_Messages,
  Vulkan_Components_Lookups,
  Vulkan_Components,
  Vulkan_ScenePlayer,
  Vulkan_Components_Descriptors,
  Vulkan_EnvironmentMap,
  Vulkan_Components_TextureInspector,
  Vulkan_Components_DataStore,
  Vulkan_FramePasses,
  Vulkan_Components_Camera,
  Vulkan_StereoViewer,
  Vulkan_Components_Light,
  Vulkan_WorldAxes,
  Vulkan_Components_PointerValidation,
  Vulkan_PixelInfo,
  Vulkan_FirstPerson,
  Vulkan_Placement;

const
  // How far from TvgScene.WorldOrigin a vertex can be while float32 still
  // holds every value with three decimals exactly: the float32 step reaches
  // 1 mm at 16,384, and past it about a quarter of millimetre values come
  // back wrong.  TvgObject.SetVertexWorldPosition asserts it.
  VG_LOCAL_COORD_LIMIT = 16384.0;

  // TvgToolManager.NavigationMode values - declared in Vulkan_FirstPerson,
  // repeated here (with the type below) so code using this unit needs no other.
  nmOrbit = Vulkan_FirstPerson.nmOrbit;
  nmFly   = Vulkan_FirstPerson.nmFly;
  nmWalk  = Vulkan_FirstPerson.nmWalk;

type
  TvgNavigationMode = Vulkan_FirstPerson.TvgNavigationMode;

{ The panorama in aFileName for image-based lighting: a Radiance .hdr
  (linear light, the usual HDRI download), or a BMP, PNG or JPEG (an
  ordinary picture, sRGB, read as light up to 1).  Equirectangular: twice as
  wide as high, the zenith along the top.  Raises EvgEnvironmentError when
  it cannot be read. }
function vgLoadEnvironmentPanorama(const aFileName: string): TvgEnvPanorama;

{ The cube and diffuse coefficients for aFileName ('' the built-in studio),
  built at most once per file and face size for the whole program: later
  calls return the same data. }
function vgEnvironmentFor(const aFileName: string; aFaceSize: Integer = 128): TvgEnvironmentData;

type
  EvgSceneEditException = class(Exception);

  // What an edit layer holds - see TvgScene.GetEditStore.
  TvgEditLayerKind = (elkPoints, elkLines, elkTriangles);

  TvgScene = Class;
  TvgObjectStore = Class;
  TvgObjectSet = Class;
  TvgSceneLoaderStorer = Class;
  TvgRenderEngine = Class;
  TvgToolManager = Class;

  TvgObject = Class(TvgObject_Base)
  private
    procedure SetCurrentVertex(const Value: Integer);

    // aWorld relative to the scene's WorldOrigin, asserting it is near
    // enough for float32 to keep millimetres (VG_LOCAL_COORD_LIMIT).
    function  LocalFromWorld(const aWorld: TpvVector3D): TpvVector3D;
    function  WorldFromLocal(const aLocal: TpvVector3): TpvVector3D;
    function  GetVertexCount: Integer;
    procedure NotifyEdited;
  protected
    fDataStore      : TvgObjectStore;
    fObjIndex       : Integer;           // Index in DataStore's object list
    
    fCurrentVertex  : Integer;     // Current local vertex index for adding
    fCurrentInstance: Integer;     // Current local instance index for adding


    Procedure SetDisabled; Override;
    Procedure SetEnabled; Override;

    // VisibleON False also stops the store drawing the object
    // (TvgVulkanDataStore.SetObjectHidden), so it is hidden everywhere: not
    // drawn, not picked, not in GetDataBounds.  Its data is kept.
    procedure SetVisibleON(const Value: Boolean); Override;

    procedure SetInstanceObjID(ID1, ID2: Cardinal);

  Public
    Constructor Create;
    // Leaves its scene's live-object list (see TvgScene.IsLiveObject).
    Destructor Destroy; Override;

    // Empties this object's vertex/instance/index ranges so it can be filled
    // again with AddVertex/AddInstance/AddIndex, without touching its store's
    // graphic pipeline - see TvgVulkanDataStore.ResetObject, which this
    // calls.  Works for any object in the store.  Also
    // resets CurrentVertex/CurrentInstance, so the object is exactly as it
    // was right after AddObject.
    procedure Reset;

    // Allocation methods
    procedure AllocateVertices(ACount: Integer;  AMode: TAllocationMode = amClear);
    procedure AllocateInstances(ACount: Integer; AMode: TAllocationMode = amClear);
    procedure AllocateIndices(ACount: Integer;   AMode: TAllocationMode = amClear);

    // Adding elements (auto-increments current index)
    function AddInstance : Integer;
    function AddVertex   : Integer;

    // Setters using current vertex/instance
    procedure SetVertexPosition(X, Y, Z: Single);

    // Real-world position: subtracts the scene's WorldOrigin in double, then
    // stores the offset as float32.  Asserts the offset is within
    // VG_LOCAL_COORD_LIMIT, beyond which three decimals no longer survive.
    procedure SetVertexWorldPosition(const aWorld: TpvVector3D);
    procedure SetVertexColor(R, G, B: Single; A: Single = 1.0);
    procedure SetVertexNormal(X, Y, Z: Single);
    procedure SetVertexTexCoord(U, V: Single);
    // The second UV set (vdtTexCoord1): only in a store that has it.
    procedure SetVertexTexCoord1(U, V: Single);
    procedure SetVertexTangent(X, Y, Z: Single);
    procedure SetVertexBiTangent(X, Y, Z: Single);
    procedure SetVertexIndex(I: Cardinal);


    procedure SetInstanceColor(R, G, B: Single; A: Single = 1.0);
    procedure SetInstanceNormal(X, Y, Z: Single);
    procedure SetInstanceTangent(X, Y, Z: Single);
    procedure SetInstanceVector(X, Y, Z: Single);
    procedure SetInstanceMatrix(M: TvgMatrix4x4S);
    procedure SetInstanceIndex(I: Cardinal);

    Procedure AddObjectID;      //will add the Object ID ie pointer to object

    // Index methods
    function AddIndex(AIndex: Cardinal): Integer; overload;
    function AddIndex(I1, I2, I3: Cardinal): Integer; overload;
    function AddIndices(const AIndices: array of Cardinal): Integer;

    procedure SetIndex(AIndexPos: Integer; AValue: Cardinal);
    procedure SetTriangle(ATriangleIndex: Integer; I1, I2, I3: Cardinal);

    Function IncCurrentVertex  :Boolean;

    // --- Editing ------------------------------------------------------------
    //
    // World coordinates, in double, as the tool manager works in.  Each call
    // rebuilds the object's bounds and ends with TvgScene.NotifyDataChanged,
    // so it is drawn as edited.  Main thread.
    //
    // An object that is LockON or FrozenON refuses every edit: the Boolean
    // ones return False and change nothing.

    { Not locked, not frozen, and still in a store. }
    function  CanEdit: Boolean;

    function  GetVertexWorldPosition(aLocal: Integer): TpvVector3D;
    { Every vertex's world position, read in one call - for walking a whole
      object, where GetVertexWorldPosition per vertex locks per vertex. }
    function  GetVertexWorldPositions: TArray<TpvVector3D>;
    function  MoveVertex(aLocal: Integer; const aWorld: TpvVector3D): Boolean;

    { Moves every vertex by aDelta. }
    function  Translate(const aDelta: TpvVector3D): Boolean;

    { TvgVulkanDataStore.RemoveObjectVertex for this object: primitives that
      used the vertex go too.  Local vertex numbers above it move down. }
    function  DeleteVertex(aLocal: Integer): Boolean;

    { Splits the segment between local vertices aFrom and aTo with a new
      vertex at aWorld, so it becomes aFrom-new-aTo.  For line objects:

        LINE_LIST, indexed - one vertex added at the end; the segment's
                             index pair becomes two.
        LINE_LIST, plain   - the segment's two vertices become four (the
                             two in the middle both at aWorld).
        LINE_STRIP         - the vertex goes in between (indexed: its index
                             does).

      The new vertex copies aFrom's attributes - colour and the rest - and
      takes aWorld as its position.  Returns its local number (the first of
      the two for a plain list); -1, changing nothing, when the object cannot
      be edited, is not a line object, or has no segment aFrom-aTo (either
      way round).  Local numbers above it move up for the plain and strip
      cases. }
    function  SplitSegment(aFrom, aTo: Integer; const aWorld: TpvVector3D): Integer;

    { Mean of the vertex positions; the origin for an object with none. }
    function  Centroid: TpvVector3D;

    { Local index of the vertex nearest aWorld and its distance; -1 if the
      object has no vertices. }
    function  NearestVertex(const aWorld: TpvVector3D; out aDistance: Double): Integer;

    { TvgObjectStore.RemoveObject(Self): the object is freed. }
    procedure Delete;

    { The object's primitives as local vertex numbers, whatever the store's
      topology and indexing: aIndices holds Result numbers per primitive -
      1 for points, 2 for line segments, 3 for triangles.  Strips and fans
      come out as separate segments / triangles; the adjacency and patch
      topologies without a simple reading come out as points.  Primitives
      naming a vertex the object does not have (a strip's restart index,
      say) are left out.  Instancing is not applied.

      Read as VulkanDraw draws the object: from its index list when it has
      one, and from its vertices in order when it has none - also in a store
      that has an index type, where such an object is drawn unindexed.  So
      what is picked, outlined or snapped to is what is on screen. }
    function  GetPrimitives(out aIndices: TArray<Integer>): Integer;

    { Everything the object holds, byte for byte, and the reverse (see
      TvgVulkanDataStore.GetObjectData).  SetData keeps this object's own ID
      in its instances, so data taken from another object - one since
      deleted - can be put back into a new one.  It rebuilds the bounds and
      notifies the scene, and ignores LockON: it is for undo. }
    function  GetData: TvgObjectData;
    procedure SetData(const aData: TvgObjectData);

    { Draws the object in aColor in place of its own colour, leaving its data
      as it is (TvgVulkanDataStore.SetObjectColorOverride) - for a layer
      colour, a highlight.  Needs the store's ColorOverrideON (the default)
      and a shader that reads the override.  Alpha 0 clears it, as does
      ClearColorOverride.  Not an edit: works on a locked or frozen object.
      Notifies once per change.  Nothing happens for an object not in a
      store. }
    procedure SetColorOverride(const aColor: TpvVector4);
    procedure ClearColorOverride;
    { False, aColor untouched, for none. }
    function  GetColorOverride(out aColor: TpvVector4): Boolean;

    { The band of distance or screen size the object is drawn in
      (TvgVulkanDataStore.SetObjectLod) - one level of a level-of-detail
      group, usually set by Vulkan_LOD.TvgLodGroup.  Not an edit: works on a
      locked or frozen object.  Notifies once per change.  Nothing happens
      for an object not in a store.  GetLod is lmNone for none. }
    procedure SetLod(const aBand: TvgLodBand);
    procedure ClearLod;
    function  GetLod: TvgLodBand;

    Property VertexCount : Integer read GetVertexCount;

    // Properties
    Property DataStore: TvgObjectStore read fDataStore;
    Property ObjIndex : Integer read fObjIndex;

    Property CurrentVertex : Integer Read fCurrentVertex write SetCurrentVertex;

  End;

  TvgObjectStore = Class(TvgVulkanDataStore)
  private
    function GetActive: Boolean;
 //   procedure SetActiveState(const Value: Boolean);

  protected
    fScene               : TvgScene;
    fObjects             : TObjectList<TvgObject>;  // Owns these objects
    fObjectSet           : TvgObjectSet;             // nil: in no set

    //Graphicpipeline properties

    fUseShaders    : TvgPipelineShaders;

    fPolygonMode   : TVkPolygonMode;
    fCullMode      : TVkCullModeFlags;
    fFrontFace     : TVkFrontFace;
    fLineWidth     : Single;
    fPointSize     : Single;
    fDefaultColor  : TpvVector4;

    fInDataBounds  : Boolean;
    fDepthTest     : Boolean;
    fColorOverrideON : Boolean;
    fPrebuiltShaderVariants : Boolean;
    fLightingMode: TvgLightingMode;
    fLightingAmbient: Single;
    fCastShadows : Boolean;
    // Depth-only pipelines for renderers' Shadow passes, one per renderer;
    // owned.  Built on first use, freed with the store's other pipelines.
    fShadowPipes : TObjectDictionary<TvgBaseRenderEngine, TvgGraphicPipeline>;
    procedure SetLightingMode(const Value: TvgLightingMode);
    procedure SetLightingAmbient(const Value: Single);
    procedure RebuildLightingPipelines;

    // Builds one object from world points for AddPoint/AddLine/AddPolyline.
    function  AddShape(const aPoints: array of TpvVector3D; aClosed: Boolean;
                       const aColor: TpvVector4): TvgObject;
    // Fills an empty aObject with the shape: vertices, indices, colour and
    // object ID as the store's layout has them.
    procedure FillShape(aObject: TvgObject; const aPoints: array of TpvVector3D;
                        aClosed: Boolean; const aColor: TpvVector4);
    procedure CheckPolyline(const aPoints: array of TpvVector3D; aClosed: Boolean);

    Procedure SetEnabled; Override;
    Procedure SetDisabled; Override;

    Procedure ObjectsListOfPipes_Update;
    Procedure ObjectsListOfPipes_Clear;

    Procedure  ConfigureGraphicPipeline(GP:TvgGraphicPipeline); Override;

    function GetEditable: Boolean;  Override;
    function GetFrozen: Boolean;  Override;
    function GetLocked: Boolean;    Override;
    function GetSelectable: Boolean; Override;
    function GetVisible: Boolean;  Override;

    // Every renderer of the scene records its frames again.
    procedure GPUBuffersReplaced; Override;

    { Appends a TvgPushConstant_ObjectColor to aPipe's push constants, once,
      with its GLSL offset set.  UpdateGraphicPipeline calls it when
      ColorOverrideON. }
    class procedure AddColorOverridePushConstant(aPipe: TvgGraphicPipeline); static;

    { The vertex shader (name without _vert.spv) this store's Shadow pass
      pipeline uses, or '' when the store casts no shadow: CastShadows off,
      no depth test, not triangles, or no such shader.  Prebuilt variants:
      BaseVertName + 'Shadow', + 'Inst' for instances with idtMatrix, when
      that file is found - OBJ stores get OBJShadow / OBJShadowInst. }
    function ShadowVertexShaderName: String; Virtual;

    Procedure FreeShadowPipeline(aRenderer: TvgBaseRenderEngine);
    Procedure FreeShadowPipelines;

  public
    constructor Create(AOwner: TComponent);  Override;
    destructor Destroy; override;

    { aRenderer's depth-only pipeline for a shadow map aSize texels across,
      built and enabled on first use (and again if the size changed).  nil
      when the store casts no shadow (ShadowVertexShaderName '') or cannot
      draw yet.  Called while a frame is being recorded. }
    Function GetShadowPipeline(aRenderer: TvgBaseRenderEngine; aSize: TvkUint32; aDepthRenderPass: TVkRenderPass = VK_NULL_HANDLE): TvgGraphicPipeline;

    // Size used for gl_PointSize when Topology is POINT_LIST.  Emitted as a
    // literal into the generated vertex shader.  Public, as in TvgVulkanDataStore.
    function GetShaderPointSizeExpression: String; Override;

    // Last word on a pipeline, after the render pass has set its depth test
    // (see DepthTest).
    Procedure UpdateGraphicPipeline(aPipe: TvgGraphicPipeline); Override;

    Procedure ClearData;
    Procedure ClearGraphicPipes;     Override;

    // Object creation
    Function AddObject(aWithInstances:Boolean): TvgObject;   // aWithInstances: the object gets instance data (AddDataObject)

    // --- Shapes from world points --------------------------------------------
    //
    // Each builds one TvgObject through SetVertexWorldPosition, colours it
    // (if the store has vdtColor), gives it an object ID so it can be picked
    // (if the store has idtObjID), and ends with TvgScene.NotifyDataChanged.
    // Main thread.  The store's Topology must suit the shape, or
    // EvgSceneEditException is raised: POINT_LIST for AddPoint, LINE_LIST or
    // LINE_STRIP for the others.  A LINE_LIST store with an index type shares
    // each inner vertex between its two segments; without one, it repeats it.
    // Without a colour, DefaultColor is used.

    Function AddPoint(const aWorld: TpvVector3D): TvgObject; overload;
    Function AddPoint(const aWorld: TpvVector3D; const aColor: TpvVector4): TvgObject; overload;
    Function AddLine(const aFrom, aTo: TpvVector3D): TvgObject; overload;
    Function AddLine(const aFrom, aTo: TpvVector3D; const aColor: TpvVector4): TvgObject; overload;

    { At least two points; aClosed joins the last back to the first, and
      needs at least three. }
    Function AddPolyline(const aPoints: array of TpvVector3D; aClosed: Boolean): TvgObject; overload;
    Function AddPolyline(const aPoints: array of TpvVector3D; aClosed: Boolean;
                         const aColor: TpvVector4): TvgObject; overload;

    { Replaces aObject's shape with a new polyline, in place: same object,
      same index, same ID.  For geometry rewritten on every mouse move - a
      rubber band - where AddPolyline would leave a tombstone per move.
      aObject must belong to this store. }
    Procedure RefillPolyline(aObject: TvgObject; const aPoints: array of TpvVector3D;
                             aClosed: Boolean); overload;
    Procedure RefillPolyline(aObject: TvgObject; const aPoints: array of TpvVector3D;
                             aClosed: Boolean; const aColor: TpvVector4); overload;

    { Replaces aObject's shape with separate segments, in place, as
      RefillPolyline does: aSegments holds them as pairs of points, 0-1, 2-3
      ...  For overlays made of many unconnected lines - a selection
      highlight, vertex handles.  Needs an indexed LINE_LIST store and an even
      number of points (none empties the object). }
    Procedure RefillSegments(aObject: TvgObject; const aSegments: array of TpvVector3D); overload;
    Procedure RefillSegments(aObject: TvgObject; const aSegments: array of TpvVector3D;
                             const aColor: TpvVector4); overload;
    { The same with a colour per point: aColors as long as aSegments (both
      ends of a segment the same colour for a plain line) - an overlay that
      tells things apart by colour in one object. }
    Procedure RefillColoredSegments(aObject: TvgObject; const aSegments: array of TpvVector3D;
                                    const aColors: array of TpvVector4);

    { Deletes aObject: its geometry stops drawing (TvgVulkanDataStore.
      DeleteDataObject), the scene forgets it - so a click on the last frame
      drawn with it cannot pick it - and the tool manager lets go of it if it
      held it.  Then frees it: aObject is invalid on return.  Every other
      object in the store keeps its ObjIndex.  Main thread. }
    Procedure RemoveObject(aObject: TvgObject);
    function GetObjectCount: Integer; Override;
    // The Index'th object this store holds, 0 .. GetObjectCount - 1.
    function GetObjectItem(Index: Integer): TvgObject;

    procedure ReleaseFromScene;

   Procedure ConnectDataToRenderer(aRenderer:TvgBaseRenderEngine);
   //create and connect graphic pipelines to Scene/RednerEngine/SubPass (SceneData OWNS the GraphicPipelines)
   //If RenderEngine ACTIVE the Activate GraphicPipeline
   //Connect ObjectStore to GraphicPipelines (SceneData OWNs ObjectStores)

   Procedure DisConnectDataFromSceneandRenderer(aRenderer:TvgBaseRenderEngine);
   //remove GraphicPipelines from SubPasses
   //Free GraphicPipelines

    // Configuration
//    Property InstanceDataON : Boolean read fInstanceDataON write SetIncInstanceData;
 //   Property ObjectSelectON : Boolean read fObjectSelectON write SetObjectSelectON ;

    // Point sprite size used when Topology is POINT_LIST.  Read by
    // GetShaderPointSizeExpression when the vertex shader is generated, so it
    // must be set before the graphic pipeline is built.
    Property PointSize : Single read fPointSize write fPointSize;

    // Rasterizer line width for LINE_LIST/LINE_STRIP topologies.  Read by
    // ConfigureGraphicPipeline, so it must be set before the graphic pipeline
    // is built.  A value other than 1.0 needs the device's wideLines feature.
    Property LineWidth : Single read fLineWidth write fLineWidth;

    // Surface lighting source, independent of flat/smooth normal selection.
    property LightingMode: TvgLightingMode read fLightingMode write SetLightingMode;
    property AmbientLight: Single read fLightingAmbient write SetLightingAmbient;

    // True (the default): the store's triangles cast a shadow when a
    // renderer has Shadows on.  False for helpers that should not - a
    // ground grid, say.  Every store receives shadows if its shaders read
    // the map (OBJ stores do).  Takes effect from the next frame.
    Property CastShadows : Boolean read fCastShadows write fCastShadows;
    // RGBA the shape builders use when no colour is given. White.
    Property DefaultColor : TpvVector4 read fDefaultColor write fDefaultColor;

    // False keeps this store out of TvgScene.GetDataBounds, and so out of
    // ZoomAll - for a store of helpers rather than data, like the preview.
    Property InDataBounds : Boolean read fInDataBounds write fInDataBounds;

    // False draws the store over whatever is already drawn: no depth test,
    // no depth write.  Default True.  Read when the pipeline is built, so set
    // it before the store is connected.
    Property DepthTest : Boolean read fDepthTest write fDepthTest;

    // True (the default) gives every pipeline of the store a
    // TvgPushConstant_ObjectColor, so an object's colour override
    // (TvgObject.SetColorOverride) reaches a shader that declares it.  Read
    // when the pipeline is built, so set it before the store is connected.
    Property ColorOverrideON : Boolean read fColorOverrideON write fColorOverrideON;

    // True for shaders built ahead of time with VG_DOUBLE / VG_PICK /
    // VG_PICK_IMAGE variants (VulkanShaders\Shader Compile.bat): the pipeline
    // then loads BaseVertName + 'Double' when its renderer has a double
    // view-projection, and BaseFragName + 'Pick' (smStorageBuffer) or
    // + 'PickImage' (smImageBuffer) when it is selectable.  A store whose
    // instances carry idtMatrix loads BaseVertName + 'Inst' (VG_INSTANCED)
    // first, so OBJ becomes OBJInst or OBJInstDouble.  Default False:
    // the names are used as they are.  Read when the pipeline is built.
    Property PrebuiltShaderVariants : Boolean read fPrebuiltShaderVariants write fPrebuiltShaderVariants;

    Property Scene: TvgScene read fScene ;
    Property Active: Boolean read GetActive write SetActiveState;

    // The object set the store was loaded into (see TvgObjectSet); nil for
    // a store added any other way.
    Property ObjectSet: TvgObjectSet read fObjectSet;
  End;

  { What places an object set: where, how turned, how scaled, and which
    point of the model goes to Position.  See TvgSetTransform. }
  TvgSetPlacement = record
    Position : TpvVector3D;    // world, double
    Rotation : TpvVector3D;    // degrees about world X, then Y, then Z
    Scale    : TpvVector3D;    // per axis, 1 = as loaded
    Pivot    : TvgPivotMode;
    // At the origin, unturned, scale 1, pivot pmOrigin.
    class function Default: TvgSetPlacement; static;
    function Same(const aOther: TvgSetPlacement): Boolean;
    // True when it moves nothing, whatever the pivot.
    function IsIdentity: Boolean;
  end;

  { An object set's placement, published so a loader streams it in a DFM.
    Changing any value calls OnChange (once for a BeginUpdate / EndUpdate
    bracket); the set rebakes its objects then.  Only values that differ
    from the defaults are stored. }
  TvgSetTransform = class(TPersistent)
  private
    fOwner    : TPersistent;
    fValues   : TvgSetPlacement;
    fUpdate   : Integer;
    fChanged  : Boolean;
    fOnChange : TNotifyEvent;
    function  GetPos(Index: Integer): Double;
    procedure SetPos(Index: Integer; const Value: Double);
    function  GetRot(Index: Integer): Double;
    procedure SetRot(Index: Integer; const Value: Double);
    function  GetScale(Index: Integer): Double;
    procedure SetScale(Index: Integer; const Value: Double);
    function  PosStored(Index: Integer): Boolean;
    function  RotStored(Index: Integer): Boolean;
    function  ScaleStored(Index: Integer): Boolean;
    procedure SetPivot(const Value: TvgPivotMode);
    procedure SetPosition(const Value: TpvVector3D);
    procedure SetRotation(const Value: TpvVector3D);
    procedure SetScaleV(const Value: TpvVector3D);
    procedure SetUniformScale(const Value: Double);
    procedure SetPlacement(const Value: TvgSetPlacement);
  protected
    procedure Changed;
    function  GetOwner: TPersistent; override;
  public
    constructor Create(aOwner: TPersistent);
    procedure Assign(Source: TPersistent); override;

    // Back to the defaults (one OnChange).
    procedure Reset;
    procedure BeginUpdate;
    procedure EndUpdate;

    { The matrix (model -> world, row vectors) placing a model whose bounds,
      in its own coordinates, are aModelMin..aModelMax - the pivot is a
      point of them.  aHasBounds False: the pivot is the model's origin. }
    function  Matrix(const aModelMin, aModelMax: TpvVector3D; aHasBounds: Boolean): TpvMatrix4x4D;

    property Position : TpvVector3D read fValues.Position write SetPosition;
    property Rotation : TpvVector3D read fValues.Rotation write SetRotation;
    property Scale    : TpvVector3D read fValues.Scale write SetScaleV;
    // All three scales at once; not stored as itself.
    property UniformScale : Double write SetUniformScale;
    // Everything at once, for undo.
    property Placement : TvgSetPlacement read fValues write SetPlacement;
    property OnChange : TNotifyEvent read fOnChange write fOnChange;
  published
    property PositionX : Double index 0 read GetPos write SetPos stored PosStored;
    property PositionY : Double index 1 read GetPos write SetPos stored PosStored;
    property PositionZ : Double index 2 read GetPos write SetPos stored PosStored;
    property RotationX : Double index 0 read GetRot write SetRot stored RotStored;
    property RotationY : Double index 1 read GetRot write SetRot stored RotStored;
    property RotationZ : Double index 2 read GetRot write SetRot stored RotStored;
    property ScaleX    : Double index 0 read GetScale write SetScale stored ScaleStored;
    property ScaleY    : Double index 1 read GetScale write SetScale stored ScaleStored;
    property ScaleZ    : Double index 2 read GetScale write SetScale stored ScaleStored;
    property Pivot     : TvgPivotMode read fValues.Pivot write SetPivot default pmOrigin;
  end;

  { TvgObjectSet: what one loader put into one scene - its stores and its
    lights - and where they are placed.

    A scene is composed of object sets: each TvgSceneLoaderStorer has one
    in its scene (TvgScene.ObjectSetFor), made the first time it loads, and
    loading it again replaces only that set, leaving the others alone.  A
    set with no loader can be made in code (TvgScene.AddObjectSet).

    The Transform places the set.  It is baked into the objects' data, in
    double precision and then relative to the scene's WorldOrigin, keeping
    each object's rest geometry (TvgObjectRest) so placing again starts
    from the original: every shader, pick, bound and writer sees placed
    geometry with nothing else to know.  Objects drawn through instance
    matrices are placed through those.  An object edited since it was
    placed has its rest geometry taken again, through the placement it had,
    before it is moved.

    BeginTransformChange / EndTransformChange bracket a change made in
    steps (a drag) so that it reaches TvgSceneExtension.
    ObjectSetTransformChanged - an undo history - once, with where it
    started.  Main thread. }
  TvgObjectSet = Class
  private
    fScene          : TvgScene;
    fLoader         : TvgSceneLoaderStorer;
    fName           : String;
    fStores         : TList<TvgObjectStore>;
    fOwnTransform   : TvgSetTransform;
    fRests          : TObjectDictionary<TvgObject, TvgObjectRest>;
    fPlaced         : TpvMatrix4x4D;      // what the objects' data shows now
    fPlacedValues   : TvgSetPlacement;    // the placement that made it
    fModelMin,
    fModelMax       : TpvVector3D;
    fHasModelBounds : Boolean;
    fRestLights     : TArray<TvgLight>;   // as loaded
    fPlacedLights   : TArray<TvgLight>;   // as in Scene.Lights now
    fChangeDepth    : Integer;
    fChangeStart    : TvgSetPlacement;
    fApplying       : Boolean;
    fHandled        : TDictionary<TvgObject, Boolean>;   // placed by an extension, this ApplyTransform
    fOwnPickWhole   : Boolean;            // PickWhole with no loader
    fForFile        : Boolean;            // made for a whole-scene load (AddObjectSetFor)

    function  GetTransform: TvgSetTransform;
    function  GetPickWhole: Boolean;
    procedure SetPickWhole(const Value: Boolean);
    function  GetName: String;
    function  GetStore(Index: Integer): TvgObjectStore;
    function  GetStoreCount: Integer;
    function  GetLightCount: Integer;
    procedure OwnTransformChanged(Sender: TObject);
    // The model's bounds in its own coordinates, worked out when missing.
    procedure EnsureModelBounds;
    // Every extension and OnObjectSetChanged: the transform went from aOld.
    procedure ReportTransform(const aOld: TvgSetPlacement);
    // Scene.Lights' placed copies of the set's lights put right for fPlaced.
    procedure PlaceLights;
  protected
    // From the scene.
    procedure StoreJoined(aStore: TvgObjectStore);
    procedure StoreLeft(aStore: TvgObjectStore);
    // Every store and light has gone (the scene's ClearScene, or this set
    // emptied): back to unplaced, keeping the transform.
    procedure DataCleared;
    // Its load has added everything (Scene.Load_End): takes the lights
    // from aFirstLight on as its own, and places the lot.
    procedure LoadFinished(aFirstLight: Integer);
    // The transform changed (the loader's or its own).
    procedure TransformChanged;
    // The loader is going but the data stays: the set keeps a copy of its
    // transform and has no loader from now.
    procedure LoaderGone;
  public
    constructor Create(aScene: TvgScene; aLoader: TvgSceneLoaderStorer; const aName: String = '');
    destructor Destroy; override;

    { Bakes the transform into every object of the set (see the class
      note).  Called by itself when the transform changes; call it after
      adding objects to the set's stores in code to place them too. }
    procedure ApplyTransform;

    { See the class note.  Nest. }
    procedure BeginTransformChange;
    procedure EndTransformChange;

    { Removes the set's stores and lights from the scene.  The set stays,
      with its transform, ready for its loader to load again. }
    procedure Clear;

    { Stands the set on the scene's floor: Pivot pmBaseCentre, and Position
      moved along vgWorldUp to the lowest point of the scene's other sets
      (0 when there are none), keeping where it is across.  One change. }
    procedure StandOnFloor;

    { The model's bounds in its own coordinates, as loaded - what the pivot
      is a point of.  False for an empty set. }
    function  GetModelBounds(out aMin, aMax: TpvVector3D): Boolean;
    { The set's bounds as placed, world coordinates.  False for none. }
    function  GetBounds(out aMin, aMax: TpvVector3D): Boolean;

    function  ObjectCount: Integer;
    function  VertexCount: Int64;
    function  ContainsStore(aStore: TvgObjectStore): Boolean;
    // nil when the object is not placed yet.
    function  RestOf(aObject: TvgObject): TvgObjectRest;
    { True if an extension placed aObject itself in the placement now
      being made (TvgSceneExtension.PlaceSetObject returned True): it has
      moved what goes with the object already.  For ObjectSetPlaced;
      False outside ApplyTransform. }
    function  PlacedByExtension(aObject: TvgObject): Boolean;

    // Model -> world as the objects' data shows it now.
    property Matrix     : TpvMatrix4x4D read fPlaced;
    property Scene      : TvgScene read fScene;
    // nil for a set made in code, or whose loader has gone.
    property Loader     : TvgSceneLoaderStorer read fLoader;
    // The loader's name, or the name the set was made with.
    property Name       : String read GetName write fName;
    // The loader's Transform; the set's own when it has no loader.
    property Transform  : TvgSetTransform read GetTransform;
    { True: a click on any of its objects picks the whole set - a model
      loaded from one file is one thing to select, move and delete - until
      the set is entered (TvgToolManager.EnterSet: a double-click) or the
      click holds Alt.  False: its objects are picked one by one.  The
      loader's PickWhole; the set's own (default True) when it has no
      loader. }
    property PickWhole  : Boolean read GetPickWhole write SetPickWhole;
    property StoreCount : Integer read GetStoreCount;
    property Stores[Index: Integer]: TvgObjectStore read GetStore;
    property LightCount : Integer read GetLightCount;
  End;

  TvgObjectSetEvent = procedure(Sender: TvgScene; aSet: TvgObjectSet) of object;



  TvgSceneMouseOverObject = procedure(Sender: TvgBaseScene; const aObject: TvgObject) of object;

  // aDataStore is the store that changed, or nil for a change to the scene
  // as a whole.
  TvgSceneDataChanged = procedure(Sender: TvgScene; aDataStore: TvgObjectStore) of object;

  { What a unit keeps on a scene about the scene's objects - Vulkan_LOD's
    level-of-detail groups.  Added with TvgScene.AddExtension, the scene
    owns it and frees it with itself.  It is told when one of the scene's
    objects leaves, when the scene is cleared, and when its stores are about
    to move to another scene.  Main thread. }
  TvgSceneExtension = class
  private
    fScene : TvgScene;
  public
    // aObject has left the scene: deleted, or its store removed or
    // extracted.  Drop every reference to it.
    procedure ObjectGone(aObject: TvgObject); virtual;
    // Every store has gone (ClearScene, so Load_Begin too).
    procedure SceneCleared; virtual;
    // The scene is ready again after its stores were freed: a load has
    // finished (Load_End), or ClearScene was called on its own.  Whatever the
    // extension keeps in the scene can be put back, with AddDataStoreLive.
    procedure SceneReady; virtual;
    // Every store of this scene is about to be moved into aTarget
    // (vgAppendSceneFile), before any of them leaves: carry over what goes
    // with them.  The objects then leave this scene (ObjectGone).
    procedure MoveTo(aTarget: TvgScene); virtual;

    // --- Object sets (TvgObjectSet) ---------------------------------------

    { aObject of aSet is about to be placed by aWorld (model -> world).
      Return True to place it yourself - a hierarchy that already moves it
      - and the set leaves its data alone.  Default False. }
    function  PlaceSetObject(aSet: TvgObjectSet; aObject: TvgObject;
                             const aWorld: TpvMatrix4x4D): Boolean; virtual;
    { aSet's objects were placed by aOld and are now placed by aNew (model
      -> world): carry over what goes with them (Vulkan_LOD moves its
      groups). }
    procedure ObjectSetPlaced(aSet: TvgObjectSet; const aOld, aNew: TpvMatrix4x4D); virtual;
    { aSet's transform has changed from aOld to what it is now - once per
      BeginTransformChange / EndTransformChange bracket, or per change made
      outside one.  For an undo history. }
    procedure ObjectSetTransformChanged(aSet: TvgObjectSet; const aOld: TvgSetPlacement); virtual;

    { aRenderer, which draws this scene, has a different environment: its
      EnvironmentFile changed, or it was linked to the scene.  The sky's
      environment mode (Vulkan_SkyBox) shows it. }
    procedure EnvironmentChanged(aRenderer: TvgBaseRenderEngine); virtual;

    property Scene : TvgScene read fScene;
  end;

  { TvgScene: WorldOrigin

    Vertex data is float32 and cannot hold survey coordinates: at six digits
    before the decimal float32 steps are 62.5 mm.  A scene therefore keeps its
    vertices RELATIVE to WorldOrigin, a double-precision point near the middle
    of the data, and the renderer adds the origin back on the CPU, in double,
    as part of the view-projection matrix.  Offsets within
    VG_LOCAL_COORD_LIMIT keep millimetres exact.

    Three coordinate spaces follow from that:
      world  - real coordinates, double: the camera, ToolManager positions
      local  - world minus WorldOrigin: vertex data, bounds, the cull volume
      clip   - what the view-projection produces

    With the default origin (0,0,0) local and world are the same, which is
    how scenes behaved before WorldOrigin existed.

    Set WorldOrigin BEFORE adding data.  Changing it would move every vertex
    already stored, so it is refused while the scene holds any object store. }

  TvgScene = Class(TvgBaseScene)
  private
    procedure SetOnMouseOver(const Value: TvgSceneMouseOverObject);
    procedure SetWorldOrigin(const Value: TpvVector3D);
    function  GetWorldOriginX: Double;
    function  GetWorldOriginY: Double;
    function  GetWorldOriginZ: Double;
    procedure SetWorldOriginX(const Value: Double);
    procedure SetWorldOriginY(const Value: Double);
    procedure SetWorldOriginZ(const Value: Double);
    procedure SetCameras(const Value: TvgCameraManager);
    function  GetDefaultCamera: String;
    procedure SetDefaultCamera(const Value: String);
    // The DFM keeps only the cameras with SaveWithForm True, as CameraList.
    function  HasSavedCameras: Boolean;
    procedure ReadCameraList(Reader: TReader);
    procedure WriteCameraList(Writer: TWriter);
    // Cameras.OnChange: repaints every window showing the scene.
    procedure CamerasChanged(Sender: TObject);

//Scene holds and owns RenderNodes in a list
 //RenderNodes are added to the renderers for use
 //disable the Scene will Free all RenderNodes Scene NOT disabled by Instance disabling
 //Nodes are added by the TvgSceneLoaderStorer during the
 //Scene will provide a NodeID which can be used in ObjectPicking

   Protected

    fSceneData   : TObjectList<TvgObjectStore>;
    fCameras     : TvgCameraManager;
    fWorldOrigin : TpvVector3D;
    fStereoViewSource : IvgStereoViewSource;
    fLights      : TList<TvgLight>;
    fNextLightIdentity: UInt64;
    fExtensions  : TObjectList<TvgSceneExtension>;

    // Object sets (TvgObjectSet), and the one being loaded with how many
    // lights the scene had when it began.
    fObjectSets      : TObjectList<TvgObjectSet>;
    fLoadingSet      : TvgObjectSet;
    fLoadingSetLights: Integer;
    fOnObjectSetChanged : TvgObjectSetEvent;

    fOnMouseOver : TvgSceneMouseOverObject;
    fOnDataChanged : TvgSceneDataChanged;

    // BeginUpdate / EndUpdate: nesting depth, and what NotifyDataChanged was
    // asked for meanwhile (fUpdateStore nil once two stores have changed).
    fUpdateDepth   : Integer;
    fUpdatePending : Boolean;
    fUpdateStore   : TvgObjectStore;

    // Every TvgObject in a store of this scene, by address.  An object ID
    // read back from the picking target is a raw address, and the object it
    // named may have been deleted since that frame was drawn - see
    // IsLiveObject.
    fLiveObjects : TDictionary<Pointer, TvgObject>;

    fEditStores       : array[TvgEditLayerKind] of TvgObjectStore;
    fEditColor        : TpvVector4;
    fEditLineWidth    : Single;
    fEditPointSize    : Single;
    fEditShaderPrefix : String;
    fDeferLiveActivation : Boolean;
    fLoadBeginning       : Boolean;   // inside Load_Begin
    fZoomAllOnLoad       : Boolean;
    fPlayer              : TvgScenePlayer;
    fZoomPending         : Boolean;   // a load ended; frame it once a window is up

    fPreviewStore     : TvgObjectStore;
    fPreviewObj       : TvgObject;
    fEditPreviewColor : TpvVector4;

    // LightsON / CamerasON: the shapes that show where the scene's lights
    // and cameras are, in a store of their own (see UpdateMarkers).
    fMarkerStore      : TvgObjectStore;
    fLightsON         : Boolean;
    fCamerasON        : Boolean;
    fMarkerSize       : Single;
    fCameraMarkerColor: TpvVector4;
    fUpdatingMarkers  : Boolean;

    // Tool managers whose Scene is this one (see GetToolManagers).
    fToolManagers     : TList<TvgToolManager>;
    procedure SetLightsON(const Value: Boolean);
    procedure SetCamerasON(const Value: Boolean);
    procedure SetMarkerSize(const Value: Single);
    function  MarkerSizeStored: Boolean;
    procedure SetCameraMarkerColor(const Value: TpvVector4);
    Procedure AttachToolManager(aManager: TvgToolManager);
    Procedure DetachToolManager(aManager: TvgToolManager);

    // Forgets an edit layer that is being freed, so GetEditStore makes a
    // new one rather than hand back a dangling pointer.
    Procedure ForgetEditStore(aDataStore: TvgObjectStore);

    // Makes the preview store and its one object if missing.  False when it
    // cannot be made now (scene state) or the scene is being destroyed.
    Function EnsurePreview: Boolean;

    Procedure NotifySceneReady;
    // aSet's stores and placed lights out of the scene.
    Procedure ClearObjectSetData(aSet: TvgObjectSet);
    // OnObjectSetChanged, when assigned.
    Procedure NotifyObjectSetChanged(aSet: TvgObjectSet);
    Procedure RegisterObject(aObject: TvgObject);
    Procedure UnregisterObject(aObject: TvgObject);
    Procedure RegisterStoreObjects(aDataStore: TvgObjectStore);
    Procedure UnregisterStoreObjects(aDataStore: TvgObjectStore);

    // Adds aDataStore to fSceneData and links it to the scene, whatever the
    // scene state.  AddDataStore and AddDataStoreLive decide when to call it.
    Procedure DoAddDataStore(aDataStore: TvgObjectStore);

    // Unlinks aDataStore from the scene and takes it out of fSceneData
    // WITHOUT freeing it.  RemoveDataStore frees it afterwards; a store being
    // freed some other way (its owner, or directly) calls this from its
    // destructor so the scene is not left holding a dangling pointer.
    // False when the store is not in this scene.
    Function DetachDataStore(aDataStore: TvgObjectStore): Boolean;
    Function DoDetachDataStore(aDataStore: TvgObjectStore; aKeepData: Boolean): Boolean;

    // The renderer whose window can give an aspect ratio now (its swap
    // chain is up), or nil.  Virtual so a test can stand in for a window.
    Function ViewingRenderer: TvgBaseRenderEngine; Virtual;
    // Runs the ZoomAll a load asked for, once ViewingRenderer has one.
    // True when it ran.
    Function RunPendingZoom: Boolean;

    procedure DefineProperties(Filer: TFiler); override;
    // LightsON / CamerasON read from the DFM: their markers.
    procedure Loaded; override;

    Function SetDisabled :Boolean; Override;
    Function SetEnabled  :Boolean; Override;

    procedure Notification(AComponent: TComponent; Operation: TOperation); override;

    Procedure ClearGraphicPipelines(aRenderer:TvgBaseRenderEngine; aSubPass:TvgSubpass);Override;
    function GetObjectStore(Index: Integer): TvgBaseObjectStore; Override;

   Function GetToolManager:TvgToolManager  ;

 Public
   //public, as in TvgBaseScene: the render engine calls these
   Procedure ConnectRenderEngine(aRenderEngine : TvgBaseRenderEngine);    Override;
   //called attaching a RenderEngine to Scene
   Procedure DisConnectRenderEngine(aRenderEngine:TvgBaseRenderEngine);   Override;
   //called attaching a RenderEngine to Scene
   Procedure ReConnectRenderEngines;          Override;

   { Every tool manager working on this scene: the linker's, and each one
     whose Scene is this one.  They are told when objects go (ForgetObject)
     and when the scene is cleared. }
   Function GetToolManagers: TArray<TvgToolManager>;


   constructor Create(AOwner: TComponent); Override;
   destructor Destroy; override;

   Function AddDataStore(aDataStore: TvgObjectStore):Boolean;

   // --- Editing a loaded scene ---------------------------------------------
   //
   // Load_Begin clears the whole scene, so a scene being edited adds and
   // removes stores with these instead.  Main thread.

   { Adds a store to a scene that is already loaded and makes it drawable
     straight away: it is activated if the scene is active, and its graphic
     pipelines are built on every active renderer (ConnectStoreLive).
     Between Load_Begin and Load_End it is the same as AddDataStore.  False
     if aDataStore is nil or the scene is neither loaded nor loading. }
   Function AddDataStoreLive(aDataStore: TvgObjectStore): Boolean;

   { Builds aDataStore's graphic pipelines on every active renderer and
     activates them - what Load_End does for every store, scoped to one.  A
     store that already has a pipeline for a renderer/subpass keeps it, so
     this is safe to repeat.  It does not change aDataStore.Active. }
   Procedure ConnectStoreLive(aDataStore: TvgObjectStore);

   { While True, AddDataStoreLive and ConnectStoreLive build a store's
     pipelines but leave them inactive, so they draw nothing and have not
     loaded their shaders yet.  For stores whose SPIR-V is generated from
     their own pipelines (a TvgBaseShaderBuilder): a pipeline activated with a
     missing or empty shader file fails in Vulkan.  Set it, add the stores
     (GetEditStore, ShowPreview...), clear it, write the shaders, then
     ConnectStoreLive each store to activate it.  Default False. }
   Property DeferLiveActivation : Boolean read fDeferLiveActivation write fDeferLiveActivation;

   { Takes a store out of the scene and frees it, waiting first for any
     frame that is drawing it.  The tool manager lets go of its objects. }
   Procedure RemoveDataStore(aDataStore: TvgObjectStore);

   { Takes a store out of the scene WITHOUT freeing it or its data, for
     another scene's AddDataStore / AddDataStoreLive - vgAppendSceneFile
     moves a staging scene's stores this way.  Its pipelines and GPU buffers
     are dropped, to be built by the next scene; its vertices, objects and
     texture descriptors stay.  The caller owns it until another scene adds
     it.  False when the store is not in this scene. }
   Function ExtractDataStore(aDataStore: TvgObjectStore): Boolean;

   { To call after changing a store's data: every renderer re-records its
     frames and repaints, and OnDataChanged fires.  The TvgObject and
     TvgVulkanDataStore edit calls already mark the data for upload; this is
     what gets it drawn.  aDataStore may be nil for a change to the scene as
     a whole. }
   Procedure NotifyDataChanged(aDataStore: TvgObjectStore = nil);

   { Brackets a group of edits that should reach the screen as one.  Each
     repaint renders a whole frame at once, so without this an edit made in
     steps is drawn after every step: a Move restores an object's start data
     and then moves it, and a frame of each showed as jitter.  Inside, a
     NotifyDataChanged still flags the frames, but the repaint and
     OnDataChanged wait for the outermost EndUpdate, which does them once.
     Nests.  TvgToolManager brackets every input event with it. }
   Procedure BeginUpdate;
   Procedure EndUpdate;

   { True if aObject is a TvgObject in one of this scene's stores right now.
     Takes any pointer, including one read back from the picking target
     whose object has since been deleted - it is never dereferenced. }
   Function IsLiveObject(aObject: Pointer): Boolean;

   { The scene's store for new geometry of one kind, made on first use and
     added with AddDataStoreLive, so while the scene is loaded or loading.
     nil in any other state.  Freed like any store by ClearScene (and so by
     Load_Begin) or RemoveDataStore; the next call makes a new one.

       elkPoints    - POINT_LIST
       elkLines     - LINE_LIST, indexed (a polyline shares its vertices)
       elkTriangles - TRIANGLE_LIST, indexed

     Each has vdtPosition and vdtColor per vertex and idtObjID per object,
     so what is drawn into it can be picked.  Its shaders are named
     EditShaderPrefix + 'Points' / 'Lines' / 'Triangles' - EditLines_vert.spv
     and EditLines_frag.spv by default - built from its layout like any
     store's (TvgBaseShaderBuilder).  EditColor, EditLineWidth and EditPointSize
     are applied when it is made. }
   Function GetEditStore(aKind: TvgEditLayerKind): TvgObjectStore;

   // --- Preview ------------------------------------------------------------
   //
   // What a tool shows while it works - the rubber band of a line being
   // drawn, say - in a store of its own: LINE_LIST, not pickable, not in
   // GetDataBounds, shaders EditShaderPrefix + 'Preview' (EditPreview_vert.spv
   // by default), colour EditPreviewColor.  Made on first use, and freed like
   // any store by ClearScene or RemoveDataStore.  One preview at a time.
   // Drawn with no depth test (DepthTest False), so it shows over the data
   // it outlines - though a store drawn after it can still cover it.

   { Shows aPoints as a polyline (closed if aClosed), replacing whatever the
     preview showed.  Fewer than two points clears it. }
   Procedure ShowPreview(const aPoints: array of TpvVector3D; aClosed: Boolean);

   // The same, as separate segments: pairs of points (see TvgObjectStore.
   // RefillSegments).  None clears it.
   Procedure ShowPreviewSegments(const aSegments: array of TpvVector3D); overload;
   // With a colour per point (TvgObjectStore.RefillColoredSegments), in
   // place of EditPreviewColor.
   Procedure ShowPreviewSegments(const aSegments: array of TpvVector3D;
                                 const aColors: array of TpvVector4); overload;
   Procedure ClearPreview;

   Procedure PrepareFrameGlobalData(aTarget  : IvgGlobalDataTarget; aFrameIndex : TvkUint32); Override;

   Function GetObjectCount : Integer; Override;
   Function GetObjectStoreCount   : Integer; Override;

   Procedure ClearScene; Override;

   // Load_End, and a ClearScene outside a load, end by telling every
   // extension (TvgSceneExtension.SceneReady).
   Function  Load_Begin: Boolean; Override;
   Procedure Load_End; Override;

 //virtual abstract from BaseScene
   Procedure ConnectDataToRenderer(aRenderEngine : TvgBaseRenderEngine);Override;
   //Called when connecting a RenderEngine
   Procedure DisConnectDataFromRenderer(aRenderEngine : TvgBaseRenderEngine);Override;
   //Called when Disconnecting a RenderEngine
   Procedure ConnectDataToVulkanDevice(aScreenDevice:TvgScreenRenderDevice); Override;
   Procedure BuildGraphicPipelinesForRenderer(aRenderer: TvgBaseRenderEngine);  Override;


   // World <-> local, in double.  Narrow to float32 only when writing vertex
   // data, ideally through TvgObject.SetVertexWorldPosition.
   Function WorldToLocal(const aWorld: TpvVector3D): TpvVector3D;
   Function LocalToWorld(const aLocal: TpvVector3D): TpvVector3D;

   { World-space bounds of every object in the scene, in double.

     Unions TvgVulkanDataStore.GetObjectWorldBounds over every object of every
     store - which rebuilds any stale box on the way - and then converts the
     two corners with LocalToWorld.  The union is taken in LOCAL space, where
     the float32 boxes already live: adding WorldOrigin to a float32 corner
     would round a survey coordinate to the nearest 62.5 mm, which is the very
     thing WorldOrigin exists to avoid.

     Objects with no usable bounds contribute nothing - an empty box, and
     cmNever, whose bounds the application has said not to trust.  Geometry a
     compute shader owns can still be included by giving it bounds through
     TvgVulkanDataStore.SetObjectBounds (cmManual).

     aVisibleOnly skips stores that are not Visible, so hiding a layer also
     takes it out of the zoom.

     Returns False when no object has usable bounds: an empty scene, or one
     built entirely from cmNever geometry.  aMin/aMax mean nothing then -
     callers must not zoom to a box they did not get. }
   Function GetDataBounds(out aMin, aMax: TpvVector3D; aVisibleOnly: Boolean = True): Boolean; Overload;

   { The same union left in LOCAL space and float32, for callers already
     working there - culling, or anything comparing against a store's own
     bounds.  aBox comes back invalid (Valid False) when there is nothing. }
   Function GetDataBounds(out aBox: TvgAABB; aVisibleOnly: Boolean = True): Boolean; Overload;

   // --- Object sets ----------------------------------------------------------
   //
   // See TvgObjectSet.  ClearScene empties every set but keeps them, so a
   // set reloaded afterwards still has its place and transform.

   { aLoader's set, made (empty) when it has none yet. }
   Function  ObjectSetFor(aLoader: TvgSceneLoaderStorer): TvgObjectSet;
   { aLoader's set; nil for none. }
   Function  FindObjectSet(aLoader: TvgSceneLoaderStorer): TvgObjectSet; Overload;
   { The set named aName (a loader's name for a loader's set); nil for none. }
   Function  FindObjectSet(const aName: String): TvgObjectSet; Overload;
   { A new empty set with no loader, for stores added in code: open it with
     BeginObjectSetLoad, Load_Begin, add the stores, Load_End,
     EndObjectSetLoad - or add stores while loading another way. }
   Function  AddObjectSet(const aName: String): TvgObjectSet;
   { A new set with no loader holding aStores - those of them in this scene
     and in no set - placed as they are: what a file loaded into the whole
     scene (a loader with ReplacesScene, vgLoadSceneFile) or appended
     (vgAppendSceneFile) becomes, so it is one model to pick, move and
     delete (TvgObjectSet.PickWhole).  Empty sets made this way before are
     removed first.  nil when none of aStores qualifies. }
   Function  AddObjectSetFor(const aName: String; const aStores: array of TvgObjectStore): TvgObjectSet;
   { The data stores in no set: not the edit layers, the preview or the
     markers. }
   Function  StoresInNoSet: TArray<TvgObjectStore>;
   { Removes aSet's data from the scene and frees it. }
   Procedure RemoveObjectSet(aSet: TvgObjectSet);
   Function  ObjectSetCount: Integer;
   Function  GetObjectSet(Index: Integer): TvgObjectSet;

   { Between these, Load_Begin clears only aSet (its stores and lights),
     every store added joins it, and Load_End places it.  Loaders do this
     themselves (TvgSceneLoaderStorer.LoadScene).  Outside them, Load_Begin
     clears the whole scene as it always has.  Do not nest. }
   Procedure BeginObjectSetLoad(aSet: TvgObjectSet);
   Procedure EndObjectSetLoad(aSet: TvgObjectSet);
   // The set being loaded; nil outside BeginObjectSetLoad / EndObjectSetLoad.
   Property  LoadingObjectSet : TvgObjectSet read fLoadingSet;

   // A set was loaded, cleared, or placed somewhere else.
   Property OnObjectSetChanged : TvgObjectSetEvent read fOnObjectSetChanged write fOnObjectSetChanged;

   Property SceneData : TObjectList<TvgObjectStore> Read fSceneData  ;

   // Punctual lights (KHR_lights_punctual) a loader found in the scene, in
   // world space.  Data only - nothing here uploads them to the GPU or
   // shades anything with them yet.  Cleared by ClearScene, same as SceneData.
   Property Lights    : TList<TvgLight> Read fLights;

   // See the note above TvgScene.  Refused while the scene holds data.
   Property WorldOrigin : TpvVector3D read fWorldOrigin write SetWorldOrigin;

   { Where a stereo window's two views come from (see TvgLinker.Stereo).  nil,
     the default: the active camera and its Stereo settings.  Main thread;
     held while assigned. }
   Property StereoViewSource : IvgStereoViewSource read fStereoViewSource write fStereoViewSource;

   { The two views aTarget draws, layer 0's first, local to WorldOrigin, and
     the cull volume holding both.  False when it draws one view: not a stereo
     target, no camera, or a camera with Stereo.Enabled False. }
   Function GetStereoViews(const aTarget: IvgGlobalDataTarget; out aFirst, aSecond: TvgEyeView;
                           out aPlanes: TvgFrustrumPlanes): Boolean;

   { Takes ownership of aExtension (see TvgSceneExtension); nil or one
     already here is ignored.  FindExtension: the first of class aClass (or
     a descendant), nil for none.  Main thread. }
   Procedure AddExtension(aExtension: TvgSceneExtension);
   Function  FindExtension(aClass: TClass): TvgSceneExtension;
   { The extensions in the order they were added, for listing them (the
     scene summary).  ExtensionCount is 0 for none. }
   Function  ExtensionCount: Integer;
   Function  GetExtension(Index: Integer): TvgSceneExtension;
   { Every extension's MoveTo(aTarget) - vgAppendSceneFile calls it before
     moving this scene's stores into aTarget. }
   Procedure MoveExtensionsTo(aTarget: TvgScene);
   { Every extension's EnvironmentChanged(aRenderer) - the renderer calls it
     when its EnvironmentFile changes or it is linked to this scene. }
   Procedure NotifyEnvironmentChanged(aRenderer: TvgBaseRenderEngine);

   Property OnMouseOver  : TvgSceneMouseOverObject read fOnMouseOver write SetOnMouseOver;

   // Fires from NotifyDataChanged.
   Property OnDataChanged : TvgSceneDataChanged read fOnDataChanged write fOnDataChanged;

   // Settings an edit layer takes when GetEditStore makes it.  Changing them
   // later does not touch a layer that already exists.
   Property EditColor        : TpvVector4 read fEditColor write fEditColor;
   Property EditLineWidth    : Single read fEditLineWidth write fEditLineWidth;
   Property EditPointSize    : Single read fEditPointSize write fEditPointSize;
   Property EditShaderPrefix : String read fEditShaderPrefix write fEditShaderPrefix;
   Property EditPreviewColor : TpvVector4 read fEditPreviewColor write fEditPreviewColor;

   // nil until the first ShowPreview.
   Property PreviewStore     : TvgObjectStore read fPreviewStore;

   // --- Light and camera markers -------------------------------------------
   //
   // With LightsON or CamerasON, every light in Lights and every camera in
   // Cameras but the one the scene draws with is shown by a small wire
   // shape at its place, turned the way it points:
   //
   //   camera       a box with a lens opening the way it looks (a straight
   //                one for an orthographic camera) and a fin on top for up
   //   point light  a small box with rays out of each face, all ways
   //   spot light   a small box with its cone, out to the outer angle, and
   //                the inner angle's circle inside it
   //   directional  a flat panel with parallel rays the way the light goes;
   //                one with no position (0,0,0) stands off the data on the
   //                side the light comes from
   //   other        a plain box
   //
   // A light is drawn in its own colour, a camera in CameraMarkerColor.
   // Their size is MarkerSize times the diagonal of the data (and markers),
   // so they suit a scene of any extent.  They are in a store of their own -
   // LINE_LIST, the EditPreview shaders, depth tested, casting no shadow -
   // that is out of GetDataBounds and ZoomAll and cannot be picked.  Only
   // the shapes: LightsON does not switch the lighting on or off.

   { Draws the markers again from Lights and Cameras.  The scene calls it
     when a load ends, the scene is cleared, an object set moves, or a
     camera is added, edited or made the default; call it after changing
     Lights yourself.  Main thread. }
   Procedure UpdateMarkers;

   // nil while neither LightsON nor CamerasON is on, or before the scene is ready.
   Property MarkerStore : TvgObjectStore read fMarkerStore;

   // Light blue by default.
   Property CameraMarkerColor : TpvVector4 read fCameraMarkerColor write SetCameraMarkerColor;

   { The active camera, after adding one named 'Default' when the scene has
     none.  A scene with no camera draws through an identity view, which
     shows almost nothing, so an enabled scene always has one. }
   Function EnsureCamera: TvgCamera;

   { Moves the active camera (EnsureCamera) back along its view direction
     until all the data is in view, for the first window showing the
     scene.  False when there is no data or no window up yet. }
   Function ZoomAll(aMargin: Double = CAMERA_DEFAULT_ZOOM_MARGIN): Boolean;

  Published
   { True: every load that ends (a loader, vgLoadSceneFile, a design-time
     Load Scene) frames all the data with the active camera.  Loaded while
     no window is up, the framing waits until the scene is enabled, so the
     window's real aspect ratio is used.  Default True. }
   Property ZoomAllOnLoad : Boolean read fZoomAllOnLoad write fZoomAllOnLoad default True;

   { The scene's animations (Vulkan_ScenePlayer): every load of a file with
     animations - a glTF file's clips, say - adds them here, and each is
     switched on and off by its own Playing.  A loader's animations go when
     it loads again, and all of them when the scene is cleared. }
   Property Player : TvgScenePlayer read fPlayer;

   { The scene's cameras (TvgCameraItem): add, remove and edit them in the
     Object Inspector's collection editor, and pick the one the scene draws
     with by IsDefault or DefaultCamera.  The DFM keeps the cameras whose
     SaveWithForm is True - not those a loader added from its file - as
     CameraList (see DefineProperties), so this is not stored itself.  An
     enabled scene always has one ('Default', see EnsureCamera). }
   Property Cameras   : TvgCameraManager read fCameras write SetCameras stored False;

   { The name of the camera the scene draws with (Cameras.ActiveName); the
     Object Inspector drops down the camera names.  Stored by the camera's
     IsDefault, not here. }
   Property DefaultCamera : String read GetDefaultCamera write SetDefaultCamera stored False;

   // WorldOrigin by component, so it can be set in the Object Inspector and
   // stored in a DFM.
   Property WorldOriginX : Double read GetWorldOriginX write SetWorldOriginX;
   Property WorldOriginY : Double read GetWorldOriginY write SetWorldOriginY;
   Property WorldOriginZ : Double read GetWorldOriginZ write SetWorldOriginZ;

   { Show where the lights and the cameras are (see UpdateMarkers): the
     shapes only, the lighting is not changed.  Default False. }
   Property LightsON   : Boolean read fLightsON write SetLightsON default False;
   Property CamerasON  : Boolean read fCamerasON write SetCamerasON default False;
   { The markers' size, as a fraction of the diagonal of the data.
     Default 0.03. }
   Property MarkerSize : Single read fMarkerSize write SetMarkerSize stored MarkerSizeStored;

  End;


TvgSceneLoaderStorer = Class(TvgBaseComponent)
 //descendants handles read/write of scene data and conversion to TvgSceneData which are then added to the Scene

  private
    procedure SetScene(const Value: TvgScene);
    procedure SetTransform(const Value: TvgSetTransform);
    procedure TransformChanged(Sender: TObject);
    function  GetObjectSet: TvgObjectSet;
    procedure SetMessageCenter(const Value: TvgMessageCenter);
 //Descendant will load /Store data To/From the Scene using the local format
   protected
     fScene             : TvgScene;
     fCurrentObjectStore: TvgObjectStore;
     fWarnings          : TArray<String>;
     fTransform         : TvgSetTransform;
     fAutoLoad          : Boolean;
     fReplacesScene     : Boolean;
     fBusyCursor        : Boolean;
     fPickWhole         : Boolean;
     fLoadDepth         : Integer;
     fSavedCursor       : THandle;
     fCursorShown       : Boolean;
     fOnLoadBegin       : TNotifyEvent;
     fOnLoadEnd         : TNotifyEvent;
     fMessageCenter     : TvgMessageCenter;
     fReported          : TArray<String>;    // ReportUnsupported's features this load

     { What LoadScene runs: reads the file into Scene between Scene.
       Load_Begin and Load_End.  Each format's loader overrides it. }
     Procedure DoLoadScene; Virtual; Abstract;

     // AutoLoad: loads once the DFM has been read.
     procedure Loaded; override;

     { Around a load other than LoadScene's (the STL loader's LoadMesh): the
       data then goes into this loader's object set as LoadScene's does. }
     Procedure BeginLoadIntoSet;
     Procedure EndLoadIntoSet;

     { The outermost of nested loads only (LoadScene, then a format's own
       BeginLoadIntoSet inside it): shows the wait cursor when BusyCursor is
       set and fires OnLoadBegin / OnLoadEnd.  Begin/EndLoadIntoSet call
       them, so every loader gets them. }
     Procedure LoadStarting;
     Procedure LoadFinished;

     // For descendants: a problem the load got past (a missing material
     // library, say).  Clear them when a load starts.
     // Each is posted to the message centre too (MessageCenter) as a
     // warning from MessageSource.
     Procedure AddWarning(const aMessage: String);
     Procedure ClearWarnings;

     { Something in the file this loader does not handle (skins, a
       compression extension...): once per load for each aFeature, however
       often it is met, as a warning 'Not supported: aFeature - aDetail' and
       an mkUnsupported message.  aDetail says what happens instead ('drawn
       in its rest pose'). }
     Procedure ReportUnsupported(const aFeature: String; const aDetail: String = '');

     { The source of this loader's messages: the format, from the class
       name ('STL', 'OBJ', 'glTF'...).  A loader can add its file name. }
     Function MessageSource: String; Virtual;
     // MessageCenter, else the shared vgMessageCenter.
     Function Messages: TvgMessageCenter;

     // Adds a new texture descriptor named aDescriptorName to
     // fCurrentObjectStore and returns it, ready for AddSharedTexture; nil if
     // there is no current store or the descriptor could not be created.
     // Shared by both AddDescriptor_Texture overloads.
     Function PrepareTextureDescriptor(aDescriptorName: String): TvgDescriptorArray_Texture;

     // Design time: takes a scene on the same form when it has none; lets
     // go of its scene when that is freed.
     procedure Notification(AComponent: TComponent; Operation: TOperation); override;

   public
     constructor Create(AOwner: TComponent); override;
     { The scene keeps the data this loader loaded (its object set loses
       its loader), except when the loader is deleted in the designer: then
       its data goes with it. }
     destructor Destroy; override;

     { Loads the file into Scene, replacing only this loader's object set
       (TvgObjectSet): other loaders' data stays, and the set is placed by
       Transform.  With ReplacesScene the whole scene is replaced instead,
       as every load did before object sets. }
     Procedure LoadScene;
     //save scene from TvgScene
     Procedure StoreScene;Virtual;Abstract;

     { Removes this loader's data from its scene, leaving the rest. }
     Procedure Unload;

     // This loader's set in Scene; nil before it first loads.
     Property ObjectSet : TvgObjectSet read GetObjectSet;

     { True: LoadScene clears the whole scene first, and the data belongs
       to no set.  vgLoadSceneFile sets it on a loader it makes for itself.
       Default False. }
     Property ReplacesScene : Boolean read fReplacesScene write fReplacesScene;

     Function AddObjectStore:TvgObjectStore;


     { Both add the texture to CurrentObjectStore, sampled with
       TvgTextureSampling.Default (repeat, every mip level), and return its
       data for a loader to change that (ApplySampling); nil if it could not
       be added. }
     Function AddDescriptor_Texture( aDescriptorName : String;
                                     aImageFileName  : String): TvgDescriptor_Data_Texture; Overload;

     // aImageStream is read (not owned/freed) - the caller frees it once this
     // returns.  For images embedded in a scene file rather than stored
     // as a file on disk.  aColorSpace: sRGB for colour whatever the file
     // marks (glTF base colour), linear for data (occlusion maps).
     Function AddDescriptor_Texture( aDescriptorName : String;
                                     aImageStream    : TStream;
                                     aColorSpace     : TvgTextureColorSpace = tcsFile): TvgDescriptor_Data_Texture; Overload;

     Property CurrentObjectStore : TvgObjectStore Read fCurrentObjectStore;

     { The published properties a load-options dialog offers before a load
       (Vulkan_SceneLoaders vgSceneLoadOptions; Vulkan_LoadOptionsVCL), in
       order.  The default: each writable published Boolean, number,
       enumeration, set or string property that the loader's class adds to
       TvgSceneLoaderStorer, other than FileName (the glTF loader's
       RecomputeNormals and CreaseAngle, say).  Empty: no dialog for this
       loader.  Override to choose or order them. }
     Class Function LoadOptionNames: TArray<String>; Virtual;
     { One line about option aName for the dialog to show under it; ''
       (the default) none - but for PickWhole, the option every loader has
       (vgSceneLoaderOptions).  An override passes the names it does not
       know to inherited. }
     Class Function LoadOptionHint(const aName: String): String; Virtual;

     // What the last LoadScene got past without failing - e.g. an OBJ's
     // material library that was not found, so its materials are grey.
     // Empty after a clean load.  vgLoadSceneFile can hand them back.
     Property Warnings : TArray<String> Read fWarnings;


   published
     Property Scene : TvgScene Read fScene write SetScene;

     { Where the loaded data is placed in the scene; see TvgSetTransform.
       Changing it moves data already loaded, without reloading. }
     Property Transform : TvgSetTransform Read fTransform write SetTransform;

     { True: loads the file as soon as the form or data module holding the
       loader has been read, at design time and run time, so a saved scene
       composed of several loaders comes back as it was.  A load that fails
       there leaves its reason in Warnings.  Default False. }
     Property AutoLoad : Boolean Read fAutoLoad write fAutoLoad default False;

     { True: the mouse pointer is the Windows wait cursor (hourglass) while
       a load runs, and goes back to what it was when the load ends.  Uses
       user32 directly, so no VCL/FMX unit is needed; does nothing off
       Windows.  Default True. }
     Property BusyCursor : Boolean Read fBusyCursor write fBusyCursor default True;

     { True: what this loader loads is picked as one - a click on any part
       of it selects the whole model (TvgObjectSet.PickWhole), and a
       double-click enters it so its parts can be picked.  False: the parts
       are picked one by one.  Offered in the load-options dialog for every
       loader (vgSceneLoaderOptions).  Default True. }
     Property PickWhole : Boolean Read fPickWhole write fPickWhole default True;

     { Fired as a load starts and once it has ended (failed or not), on the
       thread that loads.  For a progress bar, status text or disabling
       controls, which the loader itself knows nothing about.  Nested loads
       fire once. }
     Property OnLoadBegin : TNotifyEvent Read fOnLoadBegin write fOnLoadBegin;
     Property OnLoadEnd   : TNotifyEvent Read fOnLoadEnd   write fOnLoadEnd;

     { Where the loader's warnings and what it does not support are posted
       (see Vulkan_Messages); empty: the shared vgMessageCenter. }
     Property MessageCenter : TvgMessageCenter Read fMessageCenter write SetMessageCenter;

 End;

 TvgRenderEngine= Class(TvgBaseRenderEngine, IvgShadowDataTarget)
 Private
    procedure SetScene(const Value: TvgScene);
    procedure SetShadows(const Value: Boolean);
    procedure SetShadowMapSize(const Value: TvkUint32);
    procedure SetEnvironmentFile(const Value: String);
    procedure SetEnvironmentIntensity(const Value: Double);
    procedure SetEnvironmentRotation(const Value: Double);
    function  IsEnvironmentIntensityStored: Boolean;
    function  IsEnvironmentRotationStored: Boolean;

 Protected

   fScene                  : TvgScene;

   fObjectIDImage          : TvgDescriptorArray_StorageImage;
   fObjectIDBuffer         : TvgDescriptorArray_SB_2UI;
   fLightsBuffer           : TvgDescriptorArray_SB_Light;

   fShadows                : Boolean;
   fShadowMapSize          : TvkUint32;
   fShadowMatrix           : TvgDescriptorArray_UBO_4x4MatrixS;
   fShadowMap              : TvgDescriptorArray_ShadowMap;
   // Per frame slot: the scene asked for a shadow this frame (SetShadowData).
   fShadowThisFrame        : array of Boolean;

   fEnvironmentFile        : String;
   fEnvironmentIntensity   : Double;
   fEnvironmentRotation    : Double;
   fEnvMap                 : TvgDescriptorArray_Environment;
   fEnvParams              : TvgDescriptorArray_UBO_4x4MatrixS;
   fEnvData                : TvgEnvironmentData;
   fEnvLoadedFile          : String;      // what fEnvData was built from
   fEnvLoaded              : Boolean;

    Function SetDisabled :Boolean; Override;
    Function SetEnabled  :Boolean; Override;

    procedure Notification(AComponent: TComponent; Operation: TOperation); override;


    Procedure VaildateGlobalResources;     Override;
    Procedure ConfigureGraphicPipelineFromRenderPass(GP:TvgGraphicPipeline);  Override;

    { Makes the global view-projection descriptor a dmat4 or a mat4 to match
      UsesDoubleViewProjection, creating it if missing.  An existing item is
      re-typed in place, so the descriptor keeps its binding. }
    Procedure ValidateViewProjectionDescriptor;

    { Creates the global lights storage buffer if missing (unconditionally -
      unlike the ObjectID buffer/image, this does not depend on SelectMode),
      and points fLightsBuffer at it either way. }
    Procedure ValidateLightsDescriptor;

    { Creates the shadow matrix UBO and the shadow map if missing - always,
      Shadows on or off, as the OBJ shaders read both - and points
      fShadowMatrix and fShadowMap at them.  The map is ShadowMapSize across
      with Shadows on, 1 texel without. }
    Procedure ValidateShadowDescriptors;

    { Creates the environment cube and its parameter UBO if missing - always,
      like the shadow map: 1x1 black until UpdateEnvironment fills it - and
      points fEnvMap and fEnvParams at them. }
    Procedure ValidateEnvironmentDescriptors;

    { Builds the cube for EnvironmentFile (once per file: vgEnvironmentFor)
      and hands it to the cube descriptor, as the renderer is enabled.  A
      file that cannot be read is reported (vgMessageCenter) and the studio
      used instead. }
    Procedure UpdateEnvironment;

    { The parameter UBO in every frame slot: diffuse coefficients, strength,
      the cube's top mip level and the world-to-map turn (EnvironmentRotation
      and the axis convention). }
    Procedure WriteEnvironmentParams;

    //IvgShadowDataTarget
    function  ShadowsWanted : Boolean;
    procedure SetShadowData(aFrameIndex : TvkUint32; aEnabled : Boolean;
                            const aLightViewProjection : TpvMatrix4x4D);

    { The Shadow pass, ahead of the scene: every store that casts
      (TvgObjectStore.GetShadowPipeline) drawn depth-only into this frame's
      shadow map, from the light TvgScene chose. }
    Function AddPreScenePasses(aFrame : TvgFrame; aCommandBuffer : TvgCommandBuffer) : TvgFrameImage; Override;

    procedure SetViewProjectMatrix(aFrameIndex : TvkUint32; const aMat  : TpvMatrix4x4D); Override;
    procedure SetStereoViewProjectMatrices(aFrameIndex : TvkUint32; const aFirst, aSecond : TpvMatrix4x4D); Override;
    procedure WriteViewProjections(aFrameIndex : TvkUint32; const aFirst, aSecond : TpvMatrix4x4D);
    procedure SetLightData(aFrameIndex : TvkUint32; const aLights : TArray<TvgLightGPUData>); Override;



 Public

    constructor Create(AOwner: TComponent); Override;

    { The object drawn at a window position, from the picking target; the
      second at a position in one view's viewport (TvgLinker.WindowToView). }
    Function GetObjectAtLocation(aFrameIndex : TvkUint32; Shift: TShiftState; X, Y: Integer):TvgObject;  Virtual;
    Function GetObjectInView(aFrameIndex : TvkUint32; Shift: TShiftState; aView: Integer; X, Y: Double):TvgObject;

    function GetHUDCamera: TvgCamera; Override;

    { ShaderUseDouble, unless the device is known and cannot do it: a dmat4
      needs shaderFloat64 supported by the GPU and enabled on the logical
      device.  Before the device exists this cannot be known and follows
      ShaderUseDouble; SetEnabled checks again once it can.

      Falling back to a mat4 is safe for a TvgScene: the matrix it publishes
      is relative to WorldOrigin, which float32 carries to about 1 mm. }
    Function UsesDoubleViewProjection : Boolean; Override;


 Published

//   Property MVPMatrixON   : Boolean read FFlags.MVPMatrixON write SetMVPMatrixON;
//   Property ObjSelectON   : Boolean read FFlags.SelectON write SetSelectON;

   Property Scene :TvgScene Read fScene write SetScene;

   { Shadows from the scene's first directional light with CastShadows set
     (TvgScene.Lights, vgDirectionalLight): each frame a Shadow pass draws
     the stores that cast (TvgObjectStore.CastShadows) into a depth map
     ShadowMapSize texels across, fitted to the scene's data bounds, and
     the OBJ shaders darken what it hides.  Dynamic rendering only (the
     default RenderingMode); the classic render-pass path draws no shadows.
     Changing either deactivates the renderer, like SelectMode: set them
     before activating it, or activate it again. }
   Property Shadows       : Boolean   Read fShadows       write SetShadows default False;
   Property ShadowMapSize : TvkUint32 Read fShadowMapSize write SetShadowMapSize default 2048;

   { Image-based lighting: the light all round the scene, which shaders
     that include Environment.glsl reflect (vgEnvSpecular) and are lit by
     (vgEnvDiffuse) - the glTF materials in the PRO package.  An
     equirectangular panorama: a Radiance .hdr (an HDRI, the best: its
     lights are many times brighter than white) or a BMP/PNG/JPEG.  Empty
     (the default): a built-in photographic studio.  The cube is built when
     the renderer is enabled, once per file for the program; changing the
     file deactivates the renderer, like Shadows. }
   Property EnvironmentFile      : String Read fEnvironmentFile write SetEnvironmentFile;

   { The environment's brightness, 1 as it is.  Takes effect at once. }
   Property EnvironmentIntensity : Double Read fEnvironmentIntensity write SetEnvironmentIntensity stored IsEnvironmentIntensityStored;

   { Degrees the environment is turned about the world's up axis, to bring
     its lights round.  Takes effect at once. }
   Property EnvironmentRotation  : Double Read fEnvironmentRotation write SetEnvironmentRotation stored IsEnvironmentRotationStored;
 End;



 // -----------------------------------------------------------------------
  //  Sub-mode used when ToolMode = TMM_OBJECT_EDIT (or to force a specific
  //  camera gesture inside OBJECT_EDIT).
  // -----------------------------------------------------------------------
  TvgToolActionMode = (
    TAM_CAMERA_ORBIT,  // Left-drag: orbit camera around its target
    TAM_CAMERA_PAN,    // Middle or Shift+Left drag: pan camera laterally
    TAM_CAMERA_DOLLY,  // Right or Ctrl+Left drag: dolly camera forward/back
    TAM_OBJECT_SELECT, // Left click: pick object under cursor
    TAM_OBJECT_MOVE,   // Left drag on selection: move object on drag plane
    TAM_OBJECT_ADD     // Left click (no drag): request add at world position
  );

  // -----------------------------------------------------------------------
  //  Event signatures
  // -----------------------------------------------------------------------
  // Fired when the user successfully picks a scene object
  TvgObjectPickedEvent     = procedure(Sender: TObject;
                                        aObject: TvgObject) of object;

  // Fired every mouse-move frame while dragging a selected object.
  // aNewWorldPos is the recalculated world position on the drag plane;
  // the handler is responsible for applying that position to the object
  // (e.g. translate all vertices by (aNewWorldPos - previously stored pos)).
  //
  // Positions in both events are real-world coordinates, in double.  Vertex
  // data is relative to TvgScene.WorldOrigin: write it back with
  // TvgObject.SetVertexWorldPosition, or subtract the origin with
  // TvgScene.WorldToLocal first.
  TvgObjectMovedEvent      = procedure(Sender: TObject;
                                        aObject: TvgObject;
                                        const aNewWorldPos: TpvVector3D) of object;

  // Fired when the user clicks in TAM_OBJECT_ADD mode without dragging.
  // aWorldPos is the world-space ray-plane intersection point.
  TvgObjectAddRequestEvent = procedure(Sender: TObject;
                                        const aWorldPos: TpvVector3D) of object;

  // Fired before a tool deletes aObject; clear aAllow to keep it.
  TvgObjectDeletingEvent   = procedure(Sender: TObject; aObject: TvgObject;
                                        var aAllow: Boolean) of object;

  // Scene-local positions to client pixels, for one camera and viewport.
  TvgScreenProjector = record
    VP      : TpvMatrix4x4D;   // for positions relative to WorldOrigin
    W, H    : Double;
    Fwd     : TpvVector3D;     // the camera's view direction
    DepthC  : Double;          // distance along it from the eye to WorldOrigin
    // False behind a perspective camera.  aDepth: distance from the eye
    // along the view direction.
    function Project(const aLocal: TpvVector3D; out aX, aY, aDepth: Double): Boolean;
  end;

  // What TvgToolManager.PickAt found under the cursor.
  TvgPickHit = record
    Obj      : TvgObject;
    Pixels   : Double;        // from the cursor to the object, on screen
    Vertex   : Integer;       // the object's vertex nearest the cursor (local)
    World    : TpvVector3D;   // the point of the object under the cursor
  end;

  TvgMouseState = Record
    ButtonON      : Boolean;  //True if a button is currently down
    ButtonDown    : TvgMouseButton;   //Which button is down valid ONLy if fButtonON
    CaptureMouse  : Boolean;  //if true then capture ALL Mouse Moves
    MouseCaptured : Boolean;

  end;

  { One object's vertices on screen, as TvgToolManager's picking and snapping
    use them, kept from one mouse move to the next.  Good while the view (VP,
    W, H) and the store's data (ChangeStamp) are what they were: hovering over
    a big surface then costs a pass over these arrays, not a projection - and
    a read of the store - of every vertex on every move. }
  TvgObjectProjection = class
    Store    : TvgObjectStore;
    ObjIndex : Integer;
    Stamp    : Cardinal;
    VP       : TpvMatrix4x4D;
    W, H     : Double;
    Local    : TArray<TpvVector3>;   // positions relative to WorldOrigin
    SX, SY   : TArray<Double>;       // on screen
    SD       : TArray<Double>;       // depth
    OK       : TArray<Boolean>;      // False behind the camera
    HasPrims : Boolean;              // Prims / PrimSize read yet
    PrimSize : Integer;              // TvgObject.GetPrimitives
    Prims    : TArray<Integer>;
  end;

  // -----------------------------------------------------------------------
  //  TvgToolManager
  //
  //  Scene tool manager: camera control, picking and selection.  Inherits
  //  raw mouse plumbing from TvgBaseToolManager.
  //
  //  Interactive editing - edit tools, undo/redo, snapping - is added by a
  //  descendant through the virtual
  //  hooks below.  The scene talks to every tool manager through them:
  //  ForgetObject before an object is freed, StoreGone before a store is,
  //  SceneCleared when the scene's data goes.
  // -----------------------------------------------------------------------

  TvgToolManager = class(TvgBaseToolManager, IvgFirstPersonHost)
  private
    procedure SetNavigationMode(const Value: TvgNavigationMode);
    procedure SetFirstPerson(const Value: TvgFirstPersonController);
    procedure SetScene(const Value: TvgScene);
    procedure SetActionMode(const Value: TvgToolActionMode);
    procedure SetOrbitButton(const Value: TvgMouseButton);
    procedure SetPanButton(const Value: TvgMouseButton);
    procedure SetDollyButton(const Value: TvgMouseButton);
    procedure SetDragPlaneAxis(const Value: Integer);
    procedure SetRenderer(const Value: TvgRenderEngine);

  protected
    fScene         : TvgScene;
    fRenderer      : TvgRenderEngine;

    fMouseOverPtr,
    fMouseDownPtr,
    fMouseUpPtr   : TvgObject;   //pointers

    fActionMode    : TvgToolActionMode;

    // Configurable button-to-gesture bindings
    fOrbitButton   : TvgMouseButton;   // Default: vgmbLeft
    fPanButton     : TvgMouseButton;   // Default: vgmbMiddle
    fDollyButton   : TvgMouseButton;   // Default: vgmbRight
    fDollySensitivity : Single;        // Default: 1.0

    fMouseState    : TvgMouseState;

    // First-person navigation (Vulkan_FirstPerson)
    fNavigationMode : TvgNavigationMode;
    fFirstPerson    : TvgFirstPersonController;
    fGround         : IvgGroundProvider;   // set by the application
    fSceneGround    : IvgGroundProvider;   // built from the scene (AutoGround)
    fSceneGroundKey : UInt64;              // the scene data it was built from
    fAutoGround     : Boolean;

    // Object editing state
    fSelectedObject   : TvgObject;
    fDragPlaneAxis    : Integer;       // 0=horizontal, 1=front, 2=side (TvgWorldPlane order)
    fDragStartHitPt   : TpvVector3D;   // World-space ray-plane hit at pick time
    fDragPlaneValid   : Boolean;       // True when fDragStartHitPt is usable

    // Events
    fOnObjectPicked   : TvgObjectPickedEvent;
    fOnObjectMoved    : TvgObjectMovedEvent;
    fOnObjectAddReq   : TvgObjectAddRequestEvent;
    fOnSelectionChanged : TNotifyEvent;
    fPickRadius         : Integer;

    // Every selected object; SelectedObject is the last one selected.
    fSelection          : TList<TvgObject>;

    // Object sets selected whole (their objects are all in fSelection too),
    // and the set entered so its parts can be picked (nil: none).
    fSelectedSets       : TList<TvgObjectSet>;
    fEnteredSet         : TvgObjectSet;
    fOnObjectDblClick   : TvgObjectPickedEvent;
    fOnEnteredChanged   : TNotifyEvent;
    // A drag of whole sets (ActionMode TAM_OBJECT_MOVE): each set's
    // Position as the drag found it.
    fSetDragging        : Boolean;
    fSetDragSets        : TArray<TvgObjectSet>;
    fSetDragStart       : TArray<TpvVector3D>;

    fProjections        : TObjectDictionary<TvgObject, TvgObjectProjection>;
    fProjectedVertices  : Int64;     // in fProjections, to bound its memory

    // BeginInput / EndInput: nesting, and the scene whose BeginUpdate the
    // outermost one called.
    fInputDepth         : Integer;
    fInputScene         : TvgScene;

    // Every input event's scene edits reach the screen as one repaint
    // (TvgScene.BeginUpdate).  A descendant also brackets edits made from
    // code with them - Undo, Redo, DeleteSelection.
    procedure BeginInput; Override;
    procedure EndInput;   Override;

    // IvgFirstPersonHost
    function  FirstPersonCamera: TvgCamera;
    function  FirstPersonSceneSize: Double;
    function  FirstPersonGround: IvgGroundProvider;
    procedure FirstPersonMoved;
    // A fingerprint of the stores and objects BuildSceneGround reads.
    function  SceneGroundKey: UInt64;
    procedure SetGround(const Value: IvgGroundProvider);

    // Keys and focus for first-person movement; nothing in nmOrbit.
    function  DoNavigationKey(var Key: Word; Shift: TShiftState; aDown: Boolean): Boolean; Override;
    procedure DoFocusLost; Override;
    // A drag in nmFly: the orbit button looks, the dolly button moves.
    procedure DispatchFlyGesture(Shift: TShiftState; aDeltaX, aDeltaY: Single);

    // Ends an input bracket's scene update early - the scene is changing.
    procedure ReleaseInputScene;

    // Fires OnSelectionChanged.  A descendant tells its active tool first.
    procedure DoSelectionChanged; virtual;

    // --- Whole models and their parts -------------------------------------

    { EnteredSet changed (or a descendant's own level inside it): fires
      OnEnteredChanged.  A descendant drops what it keeps below the set
      first. }
    procedure DoEnteredChanged; virtual;
    { A pick of aObject is about to be made: leaves whatever was entered
      that aObject is not in (nil: everything).  The base leaves EnteredSet
      when aObject is not in it. }
    procedure LeaveLevelsFor(aObject: TvgObject); virtual;
    { A left double-click at X, Y, before the press is handled as usual
      (it then picks, inside what was just entered).  The base enters the
      set of the object under the cursor when it picks whole; otherwise
      fires OnObjectDblClick for that object - the place for a property
      dialog.  On empty space it leaves EnteredSet.  True if it did
      something. }
    function  DoDoubleClick(Shift: TShiftState; X, Y: Integer): Boolean; virtual;
    // Escape: LeaveLevel.
    function  DoKeyDown(var Key: Word; Shift: TShiftState): Boolean; Override;
    // Ends a drag of whole sets: one undoable change per set.
    procedure EndSetDrag;
    // Adds aObjects to the selection, skipping those already in it, those
    // not live and those not Selectable; True if any was added.
    function  AddToSelection(const aObjects: array of TvgObject): Boolean;
    // Takes aObjects out of the selection; True if any was in it.
    function  RemoveFromSelection(const aObjects: array of TvgObject): Boolean;
    // After objects left the selection: SelectedObject still in it, and no
    // set counted whole that has lost an object.
    procedure SelectionShrunk;

    // Picking: whether aObject takes part, and its vertices on screen.
    function  CanPick(aStore: TvgObjectStore; aObject: TvgObject): Boolean;
    function  ObjectScreenRect(const aP: TvgScreenProjector; aObject: TvgObject;
                               out aX1, aY1, aX2, aY2: Double): Boolean;
    { aObject's vertices on screen for the view aP: from the cache when
      neither the view nor the object's store has changed since, projected
      afresh otherwise.  Owned by the cache - do not free, and do not keep
      across calls that may edit the scene. }
    function  ProjectObject(const aP: TvgScreenProjector; aObject: TvgObject): TvgObjectProjection;
    // Its primitives (TvgObject.GetPrimitives), read once per projection.
    function  ProjectionPrims(aProj: TvgObjectProjection; aObject: TvgObject): Integer;
    procedure ClearProjections;
    function  MakeProjector(out aP: TvgScreenProjector): Boolean;
    // The view the mouse is in, when the window draws two (see fInputView).
    function  GetInputEye(out aEye: TvgEyeView): Boolean;

    function  GetSelectionCount: Integer;
    function  GetSelection(Index: Integer): TvgObject;

    procedure Notification(AComponent: TComponent;  Operation: TOperation); override;

    Function SetDisabled :Boolean; Override;
    Function SetEnabled  :Boolean; Override;

    // --- Camera operations ---
    procedure DoCameraOrbit(aDeltaX, aDeltaY: Single);
    procedure DoCameraPan(aDeltaX, aDeltaY: Single);
    procedure DoCameraDolly(aDelta: Single);
    procedure DoCameraZoom(aWheelDelta: Integer);

    // --- Object operations ---
    procedure DoPickObject(aFrameIndex: TvkUint32; Shift: TShiftState; X, Y: Integer);

    procedure DoDragObject(X, Y: Integer);
    procedure DoAddObjectRequest(X, Y: Integer);

    // --- Helpers ---
    function GetActiveCamera: TvgCamera;
    function GetCurrentFrameIndex: TvkUint32;
    function GetDragPlaneNormal: TpvVector3D;
    // Where a new drag plane passes through: the scene's WorldOrigin.
    function GetDragPlaneAnchor: TpvVector3D;
    function ScreenRayHitsPlane(aX, aY: Integer;
                                 const aPlaneNormal: TpvVector3D;
                                 const aPlanePoint:  TpvVector3D;
                                 out   aHitPoint:    TpvVector3D): Boolean;

    // Decides the active camera gesture from button/shift state
    procedure DispatchCameraGesture(Shift: TShiftState; aDeltaX, aDeltaY: Single);

    // --- Hooks for a descendant that adds interactive tools ---------------

    { Offered each event before the manager's own handling; True if it was
      used, which ends it there.  The base uses none.  Mouse moves arrive
      with or without a button held. }
    function  ToolMouseDown(aButton: TvgMouseButton; Shift: TShiftState; X, Y: Integer): Boolean; virtual;
    function  ToolMouseMove(Shift: TShiftState; X, Y: Integer): Boolean; virtual;
    function  ToolMouseUp  (aButton: TvgMouseButton; Shift: TShiftState; X, Y: Integer): Boolean; virtual;
    // The wheel, before the camera zooms with it.
    function  ToolMouseWheel(Shift: TShiftState; WheelDelta: Integer): Boolean; virtual;

    { A drag of aDeltaX, aDeltaY (sensitivity applied) that ToolMouseMove
      left: the camera or an object move, by ToolMode and ActionMode. }
    procedure DoCameraDrag(Shift: TShiftState; aDeltaX, aDeltaY: Single; X, Y: Integer); virtual;

    // --- Override base virtual mouse handlers ---
    procedure DoMouseDown (aButton: TvgMouseButton; Shift: TShiftState; X, Y: Integer); Override;
    procedure DoMouseMove (Shift: TShiftState; X, Y: Integer);                          Override;
    procedure DoMouseUp   (aButton: TvgMouseButton; Shift: TShiftState; X, Y: Integer); Override;
    procedure DoMouseWheel(Shift: TShiftState; WheelDelta: Integer);                    Override;

    { The HUD's world cursor: where the ray under X, Y meets the drag plane
      (DragPlaneAxis, through the scene's WorldOrigin) - the plane a picked
      object moves in. }
    function  DoHUDCursorWorld(X, Y: Integer; out aWorld: TpvVector3D): Boolean; Override;

  public
    constructor Create(AOwner: TComponent); Override;
    destructor  Destroy; override;

    { The HUD's view line: NavigationMode and the active camera's
      projection, e.g. 'Orbit, perspective'. }
    function  HUDViewModeText: string; Override;

    // Clears the selection and resets drag state
    procedure ClearSelection;

    // --- Selection --------------------------------------------------------
    //
    // A list of objects, which the editing tools act on and highlight.
    // SelectedObject is the last one selected.  A deleted object leaves it by
    // itself.  Each change fires OnSelectionChanged.  Only live, Selectable
    // objects can be selected.

    { Makes aObject the selection, or adds it with aAdd.  False if it
      cannot be selected. }
    function  SelectObject(aObject: TvgObject; aAdd: Boolean = False): Boolean;
    procedure DeselectObject(aObject: TvgObject);
    procedure ToggleSelected(aObject: TvgObject);
    function  IsSelected(aObject: TvgObject): Boolean;
    { Replaces the selection with aObjects, or adds them. }
    procedure SelectObjects(const aObjects: array of TvgObject; aAdd: Boolean = False);

    // --- Whole models -------------------------------------------------------
    //
    // A model loaded from one file is one thing to pick: a click on any of
    // its parts selects every object of its object set (TvgObjectSet.
    // PickWhole, the loader's PickWhole, default True), dragging moves the
    // set's Transform, deleting takes the lot.  A double-click enters the
    // set: its parts are then picked one by one, until Escape or a click
    // outside it leaves again.  Alt+click picks the part itself, entered or
    // not.  A descendant with a hierarchy (PRO's scene model) goes a level
    // down it per double-click (PickUnit, DoDoubleClick).

    { aObject's set; nil for an object in none (made in code, drawn by a
      tool). }
    function  ObjectSetOf(aObject: TvgObject): TvgObjectSet;
    { True if a click on an object of aSet picks the whole set now:
      PickWhole, and not the entered set. }
    function  PicksWhole(aSet: TvgObjectSet): Boolean;
    { Every live, Selectable object of aSet. }
    function  SetObjectsOf(aSet: TvgObjectSet): TArray<TvgObject>;
    { What a click on aObject selects, with Shift the click's keys: every
      live, Selectable object of its set when PicksWhole (aSet that set),
      else aObject alone (aSet nil).  Alt: aObject alone.  A descendant
      narrows it to a part of a hierarchy.  Empty for nil. }
    function  PickUnit(aObject: TvgObject; Shift: TShiftState; out aSet: TvgObjectSet): TArray<TvgObject>; virtual;
    { Selects what a click on aObject picks (PickUnit): replaces the
      selection, adds to it (aAdd) or toggles it in or out (aToggle).
      First leaves what is entered that aObject is not in.  nil (empty
      space): clears the selection unless aAdd or aToggle, and leaves
      EnteredSet.  SelectedObject is aObject, the part clicked.  False if
      nothing was selected. }
    function  SelectPicked(aObject: TvgObject; Shift: TShiftState;
                           aAdd: Boolean = False; aToggle: Boolean = False): Boolean;
    { SelectPicked for each of aObjects (a box selection): each set picked
      whole once. }
    procedure SelectPickedObjects(const aObjects: array of TvgObject; Shift: TShiftState;
                                  aAdd: Boolean = False);
    { Selects every live, Selectable object of aSet and counts the set as
      selected whole; replaces the selection, or adds with aAdd.  False if
      it has none. }
    function  SelectSet(aSet: TvgObjectSet; aAdd: Boolean = False): Boolean;
    procedure DeselectSet(aSet: TvgObjectSet);
    function  IsSetSelected(aSet: TvgObjectSet): Boolean;
    { Lets aSet's parts be picked (it must be in the scene and PickWhole);
      nil leaves.  The selection is kept.  OnEnteredChanged. }
    function  EnterSet(aSet: TvgObjectSet): Boolean;
    procedure LeaveSet;
    { One level back out (Escape): from a set entered, to the set,
      selected whole.  A descendant steps up its hierarchy first.  False
      when nothing is entered. }
    function  LeaveLevel: Boolean; virtual;

    // --- Picking on the CPU -----------------------------------------------
    //
    // From the vertex data in the stores, not the GPU's object-ID image, so
    // it needs no device and no frame drawn, reaches lines and points within
    // PickRadius pixels rather than only the exact pixels they cover, and
    // sees an edit at once.  The cost is a pass over the vertices of each
    // object whose bounds are near the cursor.  Instancing is not applied:
    // an instanced object is found where its vertices are, not its instances.

    { The object nearest the cursor within PickRadius pixels, in any store
      the scene shows (a store made inactive while the scene is active is
      hidden) other than the preview: points and lines by their distance on
      screen, a triangle when the cursor is inside it, so a line drawn on a
      surface wins over the surface.  Among equals the nearer one to the eye.
      Only Visible and Selectable objects. }
    function  PickAt(X, Y: Integer; out aHit: TvgPickHit): Boolean;
    function  PickObject(X, Y: Integer): TvgObject;

    { Every live, Visible, Selectable object with a vertex or an edge in the
      screen rectangle - for a box selection. }
    function  ObjectsInRect(X1, Y1, X2, Y2: Integer): TArray<TvgObject>;

    { aObject's vertex nearest the cursor on screen, and its distance in
      pixels; -1 if none is on screen. }
    function  NearestVertexOnScreen(aObject: TvgObject; X, Y: Integer; out aPixels: Double): Integer;

    { Where aWorld is on screen, in client pixels.  False if there is no
      camera or viewport, or it is behind a perspective camera. }
    function  WorldToScreen(const aWorld: TpvVector3D; out aX, aY: Double): Boolean;

    { The world size of one pixel at aWorld, for drawing overlays a fixed
      number of pixels across.  0 without a camera or viewport. }
    function  PixelSizeAt(const aWorld: TpvVector3D): Double;

    { A world point under client pixel X, Y, on the plane through aAnchor
      with aNormal - the plane a drag moves on. }
    function  PointOnPlane(X, Y: Integer; const aNormal, aAnchor: TpvVector3D;
                           out aWorld: TpvVector3D): Boolean;

    // --- Scene notifications (virtual, for descendants) --------------------

    // Drops every reference this tool manager holds to aObject - selection
    // included.  Called by the scene before aObject is freed.
    procedure ForgetObject(aObject: TvgObject); virtual;

    // aStore is about to be freed by the scene (after ForgetObject for each
    // of its objects).  The base holds nothing per store.
    procedure StoreGone(aStore: TvgObjectStore); virtual;

    // The scene's data is going - cleared, reloaded, or the scene itself
    // freed or replaced.  The base clears the selection.
    procedure SceneCleared; virtual;

    // aSet's transform has changed from aOld to what it is now - once per
    // TvgObjectSet.BeginTransformChange / EndTransformChange bracket, or per
    // change made outside one (the Object Inspector, code).  The base does
    // nothing; an undo history records it.
    procedure ObjectSetTransformChanged(aSet: TvgObjectSet; const aOld: TvgSetPlacement); virtual;

    // aSet is about to be freed (TvgScene.RemoveObjectSet).  Drop every
    // reference to it.  Not called when the scene itself goes: SceneCleared
    // comes first then.
    procedure ObjectSetGone(aSet: TvgObjectSet); virtual;

    // The view changed - the camera orbited, panned or zoomed - or, with
    // aPlane, the plane a descendant draws on moved.  The base does nothing;
    // a descendant redraws what its tool drew in screen-sized terms.
    procedure ViewChanged(aPlane: Boolean = False); virtual;

    // The camera the tool manager works with: the scene's active one.
    property ActiveCamera : TvgCamera read GetActiveCamera;

    { The surface nmWalk follows: a TvgMeshGround of the application's
      choosing, a Delaunay surface (PRO), anything implementing
      IvgGroundProvider.  nil (the default) with AutoGround uses the scene's
      own triangles. }
    property Ground : IvgGroundProvider read fGround write SetGround;

    { A TvgMeshGround of every visible triangle object in the scene's data
      stores (those in GetDataBounds), in world coordinates, with the package
      up axis (vgWorldUp).  nil when there is none. }
    function  BuildSceneGround: IvgGroundProvider;

    // --- Zoom to all data ----------------------------------------------
    // Moves the active camera so every object in the scene is on screen,
    // fitted to this tool manager's current viewport.  Not gestures - call
    // them from a button, a menu item, a hotkey, or right after loading data.
    //
    // aMargin is the fraction of empty space left around the data; 1.0
    // touches the data to the edge of the viewport.
    //
    // All three return False, and move nothing, when there is no scene, no
    // active camera, or no data with usable bounds (see
    // TvgScene.GetDataBounds).

    { Frames all the data without turning the camera - the current view
      direction is kept and only the eye moves. }
    function ZoomAll(aMargin: Double = CAMERA_DEFAULT_ZOOM_MARGIN): Boolean;

    { Frames all the data looking straight down: a plan view, in whichever
      world axis convention is active. }
    function ZoomAllLookDown(aMargin: Double = CAMERA_DEFAULT_ZOOM_MARGIN): Boolean;

    { Switches the active camera to orthographic and frames all the data
      looking down - the survey/map view.  Perspective foreshortening is what
      makes a plan view hard to read, so this is the combination a "look down
      at everything" button usually wants. }
    function ZoomAllPlanView(aMargin: Double = CAMERA_DEFAULT_ZOOM_MARGIN): Boolean;

    { The aspect ratio the fit is computed for: this tool manager's viewport,
      falling back to the renderer's and then to square.  Public because an
      application calling TvgCamera.ZoomAll directly needs the same number. }
    function GetViewportAspectRatio: Double;

    // Read-only: the currently selected TvgObject (nil if none) - the last
    // one selected.
    property SelectedObject : TvgObject read fSelectedObject;
    property SelectionCount : Integer read GetSelectionCount;
    property Selection[Index: Integer] : TvgObject read GetSelection;

    { The sets selected whole; SelectedSet is the last one, nil for none.
      Their objects are in Selection as well. }
    function  SelectedSetCount: Integer;
    function  SelectedSets(Index: Integer): TvgObjectSet;
    function  SelectedSet: TvgObjectSet;
    // The set whose parts are picked (EnterSet); nil for none.
    property EnteredSet : TvgObjectSet read fEnteredSet;

  published
    property Scene         : TvgScene          read fScene         write SetScene;
    Property Renderer      : TvgRenderEngine    Read fRenderer     write SetRenderer;

    property ActionMode    : TvgToolActionMode  read fActionMode   write SetActionMode  default TAM_OBJECT_SELECT;
    property OrbitButton   : TvgMouseButton     read fOrbitButton  write SetOrbitButton  default vgmbLeft;
    property PanButton     : TvgMouseButton     read fPanButton    write SetPanButton    default vgmbMiddle;
    property DollyButton   : TvgMouseButton     read fDollyButton  write SetDollyButton  default vgmbRight;

    { nmOrbit: the orbit/pan/dolly gestures above.  nmFly: first person -
      W A S D / arrows move, Q E / Page Up Down go down and up, Shift runs,
      Ctrl slows; the orbit button drag looks about the eye, the dolly
      button drag moves forward, the wheel changes speed.  Keys reach the
      tool manager while the render window has focus (click it).  Switching
      keeps the camera where it is: orbit then turns about the point the
      fly view was looking at. }
    { nmWalk: the same controls on foot - the eye stays FirstPerson.EyeHeight
      over the ground (see Ground / AutoGround), stairs up to StepHeight are
      climbed, surfaces steeper than MaxSlope refused; Q E do nothing.
      Switching to nmWalk drops the eye onto the ground below it. }
    property NavigationMode : TvgNavigationMode read fNavigationMode write SetNavigationMode default nmOrbit;
    // Speeds, look and walking settings for nmFly / nmWalk.
    property FirstPerson    : TvgFirstPersonController read fFirstPerson write SetFirstPerson;
    { True: with no Ground set, nmWalk walks on every visible triangle in the
      scene's data (BuildSceneGround), rebuilt when that data changes. }
    property AutoGround     : Boolean read fAutoGround write fAutoGround default True;
    // Dolly-button drag speed, relative to the distance to the camera target
    // so it feels the same whatever the model size.  At 1.0 (and the default
    // MouseSensitivity) about 175 pixels of drag halves or doubles that
    // distance; 2.0 is twice as fast.
    property DollySensitivity : Single          read fDollySensitivity write fDollySensitivity;
    // 0=horizontal, 1=front (vertical), 2=side (vertical), in the active world
    // axis convention (see Vulkan_WorldAxes).  Used for object drag.
    property DragPlaneAxis : Integer            read fDragPlaneAxis write SetDragPlaneAxis default 0;

    property OnObjectPicked : TvgObjectPickedEvent     read fOnObjectPicked write fOnObjectPicked;
    property OnObjectMoved  : TvgObjectMovedEvent      read fOnObjectMoved  write fOnObjectMoved;
    property OnObjectAddReq : TvgObjectAddRequestEvent read fOnObjectAddReq  write fOnObjectAddReq;

    property OnSelectionChanged : TNotifyEvent read fOnSelectionChanged write fOnSelectionChanged;

    { A double-click on an object that has nothing further to enter - a
      part of a model already entered, or an object in no set: for a
      property dialog (colour, line width...).  Sender is the tool
      manager. }
    property OnObjectDblClick : TvgObjectPickedEvent read fOnObjectDblClick write fOnObjectDblClick;
    // EnteredSet (or a descendant's level inside it) changed.
    property OnEnteredChanged : TNotifyEvent read fOnEnteredChanged write fOnEnteredChanged;

    // How near, in pixels, the cursor must be to pick a point or a line, or
    // grab a vertex.  Default 6.
    property PickRadius : Integer read fPickRadius write fPickRadius default 6;
  end;

  { A component that writes GLSL for a graphic pipeline.  The core only
    declares it, so a TvgVulkanDataModule can hold one and the session editor
    can show what it generates; a descendant supplies the implementation. }
  TvgBaseShaderBuilder = Class(TvgBaseComponent)
  Public
    { The vertex, geometry and fragment source for aGP; a stage aGP does not
      use comes back ''.  False when nothing could be built. }
    function BuildSources(aGP: TvgGraphicPipeline;
                          out aVert, aGeom, aFrag: String): Boolean; Virtual; Abstract;
  end;

  { Renderer registry.  A renderer class lives in its own package (e.g.
    TvgRenderEngine_Single), so code that only knows TvgRenderEngine - such
    as TvgVulkanDataModule.BuildSession - creates one by registered name.
    A renderer unit registers itself in its initialization section and
    unregisters in finalization, so an unloaded design package leaves no
    stale class behind. }
  TvgRenderEngineClass = class of TvgRenderEngine;

  TvgRenderEngineInfo = record
    Name        : string;
    EngineClass : TvgRenderEngineClass;
  end;

procedure vgRegisterRenderEngine(const aName: string; aClass: TvgRenderEngineClass);
procedure vgUnregisterRenderEngine(aClass: TvgRenderEngineClass);
function  vgRenderEngines: TArray<TvgRenderEngineInfo>;

{ The class registered as aName; blank gives the first one registered.  nil
  when there is no such renderer. }
function  vgFindRenderEngine(const aName: string): TvgRenderEngineClass;

{ Standard "over" alpha blending on aPipe's first colour attachment
  (colour: src*srcAlpha + dst*(1-srcAlpha); alpha: src + dst*(1-srcAlpha)),
  depth tested but not written.  TvgObjectStore.Transparent uses it. }
procedure vgSetAlphaBlending(aPipe: TvgGraphicPipeline);


implementation

uses
  Vulkan_MeshGround;

const
  // TvgScene.MarkerSize's default, a Single like the property.
  VG_MARKER_SIZE_DEFAULT : Single = 0.03;

// Object sets: a placed light found again in TvgScene.Lights (see below).
function LightSame(const A, B: TvgLight): Boolean; forward;


var
  gRenderEngines : TList<TvgRenderEngineInfo> = nil;

procedure vgRegisterRenderEngine(const aName: string; aClass: TvgRenderEngineClass);
  Var Info : TvgRenderEngineInfo;
      I    : Integer;
begin
  If (aName = '') or not assigned(aClass) then exit;

  If not assigned(gRenderEngines) then
    gRenderEngines := TList<TvgRenderEngineInfo>.Create;

  Info.Name        := aName;
  Info.EngineClass := aClass;

  //re-registering a name replaces it
  For I := 0 to gRenderEngines.Count - 1 do
    If SameText(gRenderEngines[I].Name, aName) then
    Begin
      gRenderEngines[I] := Info;
      exit;
    End;

  gRenderEngines.Add(Info);
end;

procedure vgUnregisterRenderEngine(aClass: TvgRenderEngineClass);
  Var I : Integer;
begin
  If not assigned(gRenderEngines) then exit;

  For I := gRenderEngines.Count - 1 downto 0 do
    If gRenderEngines[I].EngineClass = aClass then
      gRenderEngines.Delete(I);
end;

function vgRenderEngines: TArray<TvgRenderEngineInfo>;
begin
  If assigned(gRenderEngines) then
    Result := gRenderEngines.ToArray
  else
    Result := nil;
end;

function vgFindRenderEngine(const aName: string): TvgRenderEngineClass;
  Var Info : TvgRenderEngineInfo;
begin
  Result := nil;
  If not assigned(gRenderEngines) or (gRenderEngines.Count = 0) then exit;

  If aName = '' then
    Exit(gRenderEngines[0].EngineClass);

  For Info in gRenderEngines do
    If SameText(Info.Name, aName) then
      Exit(Info.EngineClass);
end;

procedure vgSetAlphaBlending(aPipe: TvgGraphicPipeline);
  Var CB : TvgColorBlendAttachment;
begin
  If not assigned(aPipe) then exit;
  If assigned(aPipe.ColorBlending) and (aPipe.ColorBlending.ColorAttachments.Count > 0) then
  Begin
    CB := aPipe.ColorBlending.ColorAttachments[0];
    CB.BlendEnable         := True;
    CB.ColorBlendOp        := BO_ADD;
    CB.AlphaBlendOp        := BO_ADD;
    CB.SrcColorBlendFactor := BF_SRC_ALPHA;
    CB.DstColorBlendFactor := BF_ONE_MINUS_SRC_ALPHA;
    CB.SrcAlphaBlendFactor := BF_ONE;
    CB.DstAlphaBlendFactor := BF_ONE_MINUS_SRC_ALPHA;
  End;
  If assigned(aPipe.DepthStencil) then
    aPipe.DepthStencil.DepthWriteEnable := False;
end;

{ TvgObject }

constructor TvgObject.Create;
begin
  inherited;
  fDataStore       := nil;
  fObjIndex        := -1;
  fCurrentVertex   := -1;
  fCurrentInstance := -1;

  fFlags.Selectable := True;
  fFlags.Visible    := True;

  SetUpObjectID;
end;

destructor TvgObject.Destroy;
var
  TM : TvgToolManager;
begin
  if Assigned(fDataStore) and Assigned(fDataStore.fScene) then
  begin
    // Freed without RemoveObject - with its store's ClearData, say: no tool
    // manager may keep it, and its address may come back as a new object.
    for TM in fDataStore.fScene.GetToolManagers do
      TM.ForgetObject(Self);
    fDataStore.fScene.UnregisterObject(Self);
  end;
  inherited;
end;

procedure TvgObject.Reset;
begin
  if not Assigned(fDataStore) then Exit;
  if fObjIndex = -1 then Exit;

  fDataStore.ResetObject(fObjIndex);
  fCurrentVertex   := -1;
  fCurrentInstance := -1;
end;

function TvgObject.IncCurrentVertex: Boolean;
   Var C,NewV:Integer;
begin
  Result := False;
  If not assigned(fDataStore) then exit;

  C:= fDataStore.GetObjectVertexCount(self.fObjIndex);
  NewV := fCurrentVertex;
  Inc(NewV);
  If (NewV>=0) and (NewV<C) then
  Begin
    fCurrentVertex := NewV;
    Result := True;
  End;
end;

procedure TvgObject.SetCurrentVertex(const Value: Integer);
   Var C:Integer;
begin

  If assigned(fDataStore) then
     C:= fDataStore.GetObjectVertexCount(self.fObjIndex)
  else
     C:=0;

  If (Value>=0) and (Value<C) then
    fCurrentVertex := Value;  //no checks on this
end;

procedure TvgObject.SetDisabled;
begin
  inherited;
end;

procedure TvgObject.SetEnabled;
begin
  inherited;

  SetUpObjectID;
  // Object-specific enable logic
end;

procedure TvgObject.AllocateVertices(ACount: Integer; AMode: TAllocationMode);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;

  fCurrentVertex := -1;  // Reset to allow adding
  fDataStore.AllocateVertices(fObjIndex, ACount, AMode);
end;

procedure TvgObject.AllocateInstances(ACount: Integer; AMode: TAllocationMode);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;

  fCurrentInstance := -1;  // Reset to allow adding
  fDataStore.AllocateInstances(fObjIndex, ACount, AMode);
end;

procedure TvgObject.AllocateIndices(ACount: Integer; AMode: TAllocationMode);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;

  fDataStore.AllocateIndices(fObjIndex, ACount, AMode);
end;

function TvgObject.AddVertex: Integer;
begin
  if not Assigned(fDataStore) then
  begin
    Result := -1;
    Exit;
  end;
  if fObjIndex = -1 then
  begin
    Result := -1;
    Exit;
  end;

  fCurrentVertex := fDataStore.AddObjectVertex(fObjIndex);
  Result := fCurrentVertex;
end;

function TvgObject.AddInstance: Integer;
begin
  if not Assigned(fDataStore) then
  begin
    Result := -1;
    Exit;
  end;
  if fObjIndex = -1 then
  begin
    Result := -1;
    Exit;
  end;


  fCurrentInstance := fDataStore.AddObjectInstance(fObjIndex);
  Result           := fCurrentInstance;
end;

procedure TvgObject.AddObjectID;
  Var I:Integer;
begin
  I:=AddInstance;
  If I<>-1 then
  Begin
    SetUpObjectID;
    SetInstanceObjID(fObjHigh,fObjLow);
  End;
end;

function TvgObject.AddIndex(AIndex: Cardinal): Integer;
begin
  if not Assigned(fDataStore) then
  begin
    Result := -1;
    Exit;
  end;
  if fObjIndex = -1 then
  begin
    Result := -1;
    Exit;
  end;

  Result := fDataStore.AddObjectIndex(fObjIndex, AIndex);
end;

function TvgObject.AddIndex(I1, I2, I3: Cardinal): Integer;
begin
  Result := AddIndex(I1);
  AddIndex(I2);
  AddIndex(I3);
end;

function TvgObject.AddIndices(const AIndices: array of Cardinal): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := Low(AIndices) to High(AIndices) do
  begin
    if I = Low(AIndices) then
      Result := AddIndex(AIndices[I])
    else
      AddIndex(AIndices[I]);
  end;
end;

procedure TvgObject.SetIndex(AIndexPos: Integer; AValue: Cardinal);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;

  fDataStore.SetObjectIndex(fObjIndex, AIndexPos, AValue);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetTriangle(ATriangleIndex: Integer; I1, I2, I3: Cardinal);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;

  fDataStore.SetObjectTriangle(fObjIndex, ATriangleIndex, I1, I2, I3);
  fDataStore.SetDataDirty;
end;

{ Vertex Setters - use current vertex }

procedure TvgObject.SetVertexPosition(X, Y, Z: Single);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentVertex = -1 then
    Exit;

  fDataStore.SetObjectVertexPosition(fObjIndex, fCurrentVertex, X, Y, Z);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetVertexWorldPosition(const aWorld: TpvVector3D);
var
  L : TpvVector3D;
begin
  if not Assigned(fDataStore) then
    Exit;

  L := LocalFromWorld(aWorld);
  SetVertexPosition(L.x, L.y, L.z);
end;

function TvgObject.LocalFromWorld(const aWorld: TpvVector3D): TpvVector3D;
begin
  if Assigned(fDataStore) and Assigned(fDataStore.Scene) then
    Result := fDataStore.Scene.WorldToLocal(aWorld)
  else
    Result := aWorld;

  CustomAssert((Abs(Result.x) < VG_LOCAL_COORD_LIMIT) and
               (Abs(Result.y) < VG_LOCAL_COORD_LIMIT) and
               (Abs(Result.z) < VG_LOCAL_COORD_LIMIT),
    Format('SetVertexWorldPosition: (%.3f, %.3f, %.3f) is more than %.0f from ' +
           'the scene''s WorldOrigin, so float32 cannot store it to the ' +
           'millimetre.  Move WorldOrigin nearer the data.',
           [aWorld.x, aWorld.y, aWorld.z, VG_LOCAL_COORD_LIMIT]), fDataStore);
end;

function TvgObject.WorldFromLocal(const aLocal: TpvVector3): TpvVector3D;
begin
  // Widened to double first, then shifted: adding the origin in float32
  // would round a survey coordinate.
  Result := TpvVector3D.Create(aLocal.x, aLocal.y, aLocal.z);
  if Assigned(fDataStore) and Assigned(fDataStore.Scene) then
    Result := fDataStore.Scene.LocalToWorld(Result);
end;

function TvgObject.GetVertexCount: Integer;
begin
  Result := 0;
  if Assigned(fDataStore) and (fObjIndex >= 0) then
    Result := fDataStore.GetObjectVertexCount(fObjIndex);
end;

procedure TvgObject.NotifyEdited;
begin
  if Assigned(fDataStore) and Assigned(fDataStore.Scene) then
    fDataStore.Scene.NotifyDataChanged(fDataStore);
end;

procedure TvgObject.SetVisibleON(const Value: Boolean);
begin
  if Value = VisibleON then Exit;
  inherited SetVisibleON(Value);

  // Not in a store (yet, or any more): the flag is all there is.  A deleted
  // object's record is a tombstone that draws nothing anyway.
  if not Assigned(fDataStore) or (fObjIndex < 0) or
     fDataStore.IsObjectDeleted(fObjIndex) then
    Exit;

  fDataStore.SetObjectHidden(fObjIndex, not Value);
  // The data did not change, but the frames must be recorded again without
  // (or with) the object.
  NotifyEdited;
end;

procedure TvgObject.SetColorOverride(const aColor: TpvVector4);
var
  Before : Cardinal;
begin
  if not Assigned(fDataStore) or (fObjIndex < 0) or
     fDataStore.IsObjectDeleted(fObjIndex) then
    Exit;

  Before := fDataStore.GetObjectColorOverridePacked(fObjIndex);
  fDataStore.SetObjectColorOverride(fObjIndex, aColor);
  if fDataStore.GetObjectColorOverridePacked(fObjIndex) <> Before then
    NotifyEdited;   // recorded again with the new colour
end;

procedure TvgObject.ClearColorOverride;
begin
  SetColorOverride(TpvVector4.Create(0, 0, 0, 0));
end;

procedure TvgObject.SetLod(const aBand: TvgLodBand);
var
  Before : TvgLodBand;
begin
  if not Assigned(fDataStore) or (fObjIndex < 0) or
     fDataStore.IsObjectDeleted(fObjIndex) then
    Exit;

  Before := fDataStore.GetObjectLod(fObjIndex);
  // Field by field: the padding after Metric is not always zeroed.
  if (Before.Metric = aBand.Metric) and (Before.Centre.x = aBand.Centre.x) and
     (Before.Centre.y = aBand.Centre.y) and (Before.Centre.z = aBand.Centre.z) and
     (Before.Radius = aBand.Radius) and (Before.Min = aBand.Min) and
     (Before.Max = aBand.Max) then
    Exit;
  fDataStore.SetObjectLod(fObjIndex, aBand);
  NotifyEdited;   // recorded again with the new band
end;

procedure TvgObject.ClearLod;
begin
  SetLod(Default(TvgLodBand));
end;

function TvgObject.GetLod: TvgLodBand;
begin
  if Assigned(fDataStore) and (fObjIndex >= 0) and
     not fDataStore.IsObjectDeleted(fObjIndex) then
    Result := fDataStore.GetObjectLod(fObjIndex)
  else
    Result := Default(TvgLodBand);
end;

function TvgObject.GetColorOverride(out aColor: TpvVector4): Boolean;
begin
  Result := Assigned(fDataStore) and (fObjIndex >= 0) and
            not fDataStore.IsObjectDeleted(fObjIndex) and
            fDataStore.GetObjectColorOverride(fObjIndex, aColor);
end;

function TvgObject.CanEdit: Boolean;
begin
  Result := Assigned(fDataStore) and (fObjIndex >= 0) and
            not LockON and not FrozenON;
end;

function TvgObject.GetVertexWorldPosition(aLocal: Integer): TpvVector3D;
begin
  if not Assigned(fDataStore) or (fObjIndex < 0) then
    raise EvgSceneEditException.Create('GetVertexWorldPosition: object is not in a store');
  Result := WorldFromLocal(fDataStore.GetObjectVertexPosition(fObjIndex, aLocal));
end;

function TvgObject.GetVertexWorldPositions: TArray<TpvVector3D>;
var
  L : TArray<TpvVector3>;
  I : Integer;
begin
  Result := nil;
  if not Assigned(fDataStore) or (fObjIndex < 0) then Exit;
  L := fDataStore.GetObjectVertexPositions(fObjIndex);
  SetLength(Result, Length(L));
  for I := 0 to High(L) do
    Result[I] := WorldFromLocal(L[I]);
end;

function TvgObject.MoveVertex(aLocal: Integer; const aWorld: TpvVector3D): Boolean;
var
  L : TpvVector3D;
begin
  Result := False;
  if not CanEdit then Exit;
  if (aLocal < 0) or (aLocal >= GetVertexCount) then Exit;

  L := LocalFromWorld(aWorld);
  fDataStore.SetObjectVertexPosition(fObjIndex, aLocal, L.x, L.y, L.z);

  // A position write only ever grows the bounds; a move has to rescan.
  fDataStore.RebuildObjectBounds(fObjIndex);
  NotifyEdited;
  Result := True;
end;

function TvgObject.Translate(const aDelta: TpvVector3D): Boolean;
var
  I    : Integer;
  P    : TArray<TpvVector3>;
  W    : TpvVector3D;
  L    : TpvVector3D;
begin
  Result := False;
  if not CanEdit then Exit;

  P := fDataStore.GetObjectVertexPositions(fObjIndex);
  for I := 0 to High(P) do
  begin
    // Through world coordinates, in double, so the local limit is checked
    // where the vertex lands - the same rule as every other world write.
    W := WorldFromLocal(P[I]) + aDelta;
    L := LocalFromWorld(W);
    fDataStore.SetObjectVertexPosition(fObjIndex, I, L.x, L.y, L.z);
  end;

  fDataStore.RebuildObjectBounds(fObjIndex);
  NotifyEdited;
  Result := True;
end;

function TvgObject.DeleteVertex(aLocal: Integer): Boolean;
begin
  Result := False;
  if not CanEdit then Exit;
  if (aLocal < 0) or (aLocal >= GetVertexCount) then Exit;

  fDataStore.RemoveObjectVertex(fObjIndex, aLocal);   // rebuilds the bounds

  // The vertex CurrentVertex named may be gone, or renumbered.
  if fCurrentVertex >= GetVertexCount then
    fCurrentVertex := GetVertexCount - 1;

  NotifyEdited;
  Result := True;
end;

function TvgObject.SplitSegment(aFrom, aTo: Integer; const aWorld: TpvVector3D): Integer;
var
  D          : TvgObjectData;
  VC, IC     : Integer;
  VS, IS_    : Integer;     // bytes per vertex / per index
  Indexed    : Boolean;
  K          : Integer;
  Pos        : Integer;     // where the segment is: index entry or vertex
  NewV       : Integer;

  function Idx(aEntry: Integer): Integer;
  begin
    if IS_ = 2 then
      Result := PWord(@D.Indices[aEntry * 2])^
    else
      Result := Integer(PCardinal(@D.Indices[aEntry * 4])^);
  end;

  function IndexBytes(aValue: Integer): TBytes;
  begin
    SetLength(Result, IS_);
    if IS_ = 2 then
      PWord(@Result[0])^ := Word(aValue)
    else
      PCardinal(@Result[0])^ := Cardinal(aValue);
  end;

  function VertexBytes(aVertex: Integer): TBytes;
  begin
    SetLength(Result, VS);
    Move(D.Vertices[aVertex * VS], Result[0], VS);
  end;

  // aBytes inserted into aArray at byte offset aAt.
  procedure InsertBytes(var aArray: TBytes; aAt: Integer; const aBytes: TBytes);
  var
    Old : Integer;
  begin
    Old := Length(aArray);
    SetLength(aArray, Old + Length(aBytes));
    if aAt < Old then
      Move(aArray[aAt], aArray[aAt + Length(aBytes)], Old - aAt);
    Move(aBytes[0], aArray[aAt], Length(aBytes));
  end;

  function IsPair(A, B: Integer): Boolean;
  begin
    Result := ((A = aFrom) and (B = aTo)) or ((A = aTo) and (B = aFrom));
  end;

begin
  Result := -1;
  if not CanEdit then Exit;
  if not (fDataStore.Topology in [LINE_LIST, LINE_STRIP]) then Exit;
  VC := GetVertexCount;
  if (aFrom < 0) or (aFrom >= VC) or (aTo < 0) or (aTo >= VC) or (aFrom = aTo) then Exit;

  D       := GetData;
  VS      := Length(D.Vertices) div VC;
  IC      := fDataStore.GetObjectIndexCount(fObjIndex);
  // Per object, as the draw decides: one with no indices is a plain list or
  // strip even in a store that has an index type.
  Indexed := (fDataStore.GetIndexType <> itNONE) and (IC > 0);
  IS_     := 0;
  if Indexed and (IC > 0) then
    IS_ := Length(D.Indices) div IC;
  if Indexed and (IS_ = 0) then Exit;

  // Find the segment.
  Pos := -1;
  if Indexed then
  begin
    if fDataStore.Topology = LINE_LIST then
    begin
      K := 0;
      while (Pos < 0) and (K + 1 < IC) do
      begin
        if IsPair(Idx(K), Idx(K + 1)) then Pos := K;
        Inc(K, 2);
      end;
    end
    else
      for K := 0 to IC - 2 do
        if (Pos < 0) and IsPair(Idx(K), Idx(K + 1)) then
          Pos := K;
  end
  else
  begin
    if fDataStore.Topology = LINE_LIST then
    begin
      K := 0;
      while (Pos < 0) and (K + 1 < VC) do
      begin
        if IsPair(K, K + 1) then Pos := K;
        Inc(K, 2);
      end;
    end
    else
      for K := 0 to VC - 2 do
        if (Pos < 0) and IsPair(K, K + 1) then
          Pos := K;
  end;
  if Pos < 0 then Exit;

  if Indexed then
  begin
    // The new vertex at the end; nothing else renumbers.
    NewV := VC;
    InsertBytes(D.Vertices, Length(D.Vertices), VertexBytes(aFrom));
    if fDataStore.Topology = LINE_LIST then
    begin
      // The pair P Q becomes P N N Q: P-N and N-Q, either way round.
      InsertBytes(D.Indices, (Pos + 1) * IS_, IndexBytes(NewV));
      InsertBytes(D.Indices, (Pos + 1) * IS_, IndexBytes(NewV));
    end
    else
      InsertBytes(D.Indices, (Pos + 1) * IS_, IndexBytes(NewV));
  end
  else
  begin
    if fDataStore.Topology = LINE_LIST then
    begin
      // A B -> A N N B: two copies in the middle.
      NewV := Pos + 1;
      InsertBytes(D.Vertices, (Pos + 1) * VS, VertexBytes(aFrom));
      InsertBytes(D.Vertices, (Pos + 1) * VS, VertexBytes(aFrom));
    end
    else
    begin
      NewV := Pos + 1;
      InsertBytes(D.Vertices, (Pos + 1) * VS, VertexBytes(aFrom));
    end;
  end;

  SetData(D);

  // The copies took aFrom's position; now the new one's.  The instances and
  // bounds are right already (SetData).
  MoveVertex(NewV, aWorld);
  if not Indexed and (fDataStore.Topology = LINE_LIST) then
    MoveVertex(NewV + 1, aWorld);     // its twin

  Result := NewV;
end;

function TvgObject.Centroid: TpvVector3D;
var
  I : Integer;
  W : TArray<TpvVector3D>;
begin
  Result := TpvVector3D.Create(0, 0, 0);
  W := GetVertexWorldPositions;
  if Length(W) = 0 then Exit;

  for I := 0 to High(W) do
    Result := Result + W[I];
  Result := Result * (1.0 / Length(W));
end;

function TvgObject.NearestVertex(const aWorld: TpvVector3D; out aDistance: Double): Integer;
var
  I : Integer;
  D : Double;
  W : TArray<TpvVector3D>;
begin
  Result    := -1;
  aDistance := 0;
  W := GetVertexWorldPositions;
  for I := 0 to High(W) do
  begin
    D := (W[I] - aWorld).Length;
    if (Result < 0) or (D < aDistance) then
    begin
      Result    := I;
      aDistance := D;
    end;
  end;
end;

procedure TvgObject.Delete;
begin
  if Assigned(fDataStore) then
    fDataStore.RemoveObject(Self);
end;

function TvgObject.GetData: TvgObjectData;
begin
  if not Assigned(fDataStore) or (fObjIndex < 0) then
    raise EvgSceneEditException.Create('GetData: object is not in a store');
  Result := fDataStore.GetObjectData(fObjIndex);
end;

procedure TvgObject.SetData(const aData: TvgObjectData);
var
  I : Integer;
begin
  if not Assigned(fDataStore) or (fObjIndex < 0) then
    raise EvgSceneEditException.Create('SetData: object is not in a store');

  fDataStore.SetObjectData(fObjIndex, aData);

  // The instances name the object they came from; they must name this one.
  if fDataStore.IsInstanceTypeSet(idtObjID) then
  begin
    SetUpObjectID;
    for I := 0 to fDataStore.GetObjectInstanceCount(fObjIndex) - 1 do
      fDataStore.SetObjectInstanceObjID(fObjIndex, I, fObjHigh, fObjLow);
  end;

  fCurrentVertex   := fDataStore.GetObjectVertexCount(fObjIndex) - 1;
  fCurrentInstance := fDataStore.GetObjectInstanceCount(fObjIndex) - 1;
  NotifyEdited;
end;

function TvgObject.GetPrimitives(out aIndices: TArray<Integer>): Integer;
var
  VC, N, I, K, C : Integer;
  Src            : TArray<Integer>;
  Raw            : TArray<Cardinal>;

  procedure Put(const aPrim: array of Integer);
  var
    J : Integer;
  begin
    for J := 0 to High(aPrim) do
      if (aPrim[J] < 0) or (aPrim[J] >= VC) then
        Exit;               // a restart index, or data that is not there
    for J := 0 to High(aPrim) do
    begin
      aIndices[C] := aPrim[J];
      Inc(C);
    end;
  end;

begin
  aIndices := nil;
  Result   := 1;
  if not Assigned(fDataStore) or (fObjIndex < 0) then Exit;

  VC := fDataStore.GetObjectVertexCount(fObjIndex);

  // The vertex numbers in draw order: the index list, or 0..VC-1.  Decided
  // per object, as VulkanDraw decides it: an object with no indices is drawn
  // from its vertices in order even in a store that has an index type.
  if (fDataStore.GetIndexType <> itNONE) and
     (fDataStore.GetObjectIndexCount(fObjIndex) > 0) then
  begin
    // All at once: a call per index takes the store's lock per index.
    Raw := fDataStore.GetObjectIndices(fObjIndex);
    N   := Length(Raw);
    SetLength(Src, N);
    for I := 0 to N - 1 do
      Src[I] := Integer(Raw[I] and $7FFFFFFF);
  end
  else
  begin
    N := VC;
    SetLength(Src, N);
    for I := 0 to N - 1 do
      Src[I] := I;
  end;

  case fDataStore.Topology of
    LINE_LIST, LINE_STRIP, LINE_LIST_WITH_ADJACENCY, LINE_STRIP_WITH_ADJACENCY:
      Result := 2;
    TRIANGLE_LIST, TRIANGLE_STRIP, TRIANGLE_FAN, TRIANGLE_LIST_WITH_ADJACENCY:
      Result := 3;
  else
    Result := 1;
  end;

  // No primitive has more corners than the source has entries.
  SetLength(aIndices, Result * N);
  C := 0;

  case fDataStore.Topology of
    LINE_LIST:
      for K := 0 to (N div 2) - 1 do
        Put([Src[2 * K], Src[2 * K + 1]]);
    LINE_STRIP:
      for K := 0 to N - 2 do
        Put([Src[K], Src[K + 1]]);
    LINE_LIST_WITH_ADJACENCY:
      for K := 0 to (N div 4) - 1 do
        Put([Src[4 * K + 1], Src[4 * K + 2]]);
    LINE_STRIP_WITH_ADJACENCY:
      for K := 1 to N - 3 do
        Put([Src[K], Src[K + 1]]);
    TRIANGLE_LIST:
      for K := 0 to (N div 3) - 1 do
        Put([Src[3 * K], Src[3 * K + 1], Src[3 * K + 2]]);
    TRIANGLE_STRIP:
      for K := 0 to N - 3 do
        Put([Src[K], Src[K + 1], Src[K + 2]]);
    TRIANGLE_FAN:
      for K := 1 to N - 2 do
        Put([Src[0], Src[K], Src[K + 1]]);
    TRIANGLE_LIST_WITH_ADJACENCY:
      for K := 0 to (N div 6) - 1 do
        Put([Src[6 * K], Src[6 * K + 2], Src[6 * K + 4]]);
  else
    for K := 0 to N - 1 do
      Put([Src[K]]);
  end;

  SetLength(aIndices, C);
end;

procedure TvgObject.SetVertexColor(R, G, B: Single; A: Single);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentVertex = -1 then
    Exit;

  fDataStore.SetObjectVertexColor(fObjIndex, fCurrentVertex, R, G, B, A);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetVertexNormal(X, Y, Z: Single);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentVertex = -1 then
    Exit;

  fDataStore.SetObjectVertexNormal(fObjIndex, fCurrentVertex, X, Y, Z);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetVertexTexCoord(U, V: Single);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentVertex = -1 then
    Exit;

  fDataStore.SetObjectVertexTexCoord(fObjIndex, fCurrentVertex, U, V);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetVertexTexCoord1(U, V: Single);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentVertex = -1 then
    Exit;

  fDataStore.SetObjectVertexTexCoord1(fObjIndex, fCurrentVertex, U, V);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetVertexTangent(X, Y, Z: Single);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentVertex = -1 then
    Exit;

  fDataStore.SetObjectVertexTangent(fObjIndex, fCurrentVertex, X, Y, Z);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetVertexBiTangent(X, Y, Z: Single);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentVertex = -1 then
    Exit;

  fDataStore.SetObjectVertexBiTangent(fObjIndex, fCurrentVertex, X, Y, Z);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetVertexIndex(I: Cardinal);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentVertex = -1 then
    Exit;

  fDataStore.SetObjectVertexIndex(fObjIndex, fCurrentVertex, I);
  fDataStore.SetDataDirty;
end;

{ Instance Setters - use current instance }

procedure TvgObject.SetInstanceObjID(ID1, ID2: Cardinal);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentInstance = -1 then
    Exit;

  fDataStore.SetObjectInstanceObjID(fObjIndex, fCurrentInstance, ID1, ID2);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetInstanceColor(R, G, B: Single; A: Single);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentInstance = -1 then
    Exit;

  fDataStore.SetObjectInstanceColor(fObjIndex, fCurrentInstance, R, G, B, A);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetInstanceNormal(X, Y, Z: Single);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentInstance = -1 then
    Exit;

  fDataStore.SetObjectInstanceNormal(fObjIndex, fCurrentInstance, X, Y, Z);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetInstanceTangent(X, Y, Z: Single);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentInstance = -1 then
    Exit;

  fDataStore.SetObjectInstanceTangent(fObjIndex, fCurrentInstance, X, Y, Z);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetInstanceVector(X, Y, Z: Single);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentInstance = -1 then
    Exit;

  fDataStore.SetObjectInstanceVector(fObjIndex, fCurrentInstance, X, Y, Z);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetInstanceMatrix(M: TvgMatrix4x4S);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentInstance = -1 then
    Exit;

  fDataStore.SetObjectInstanceMatrix(fObjIndex, fCurrentInstance, M);
  fDataStore.SetDataDirty;
end;

procedure TvgObject.SetInstanceIndex(I: Cardinal);
begin
  if not Assigned(fDataStore) then
    Exit;
  if fObjIndex = -1 then
    Exit;
  if fCurrentInstance = -1 then
    Exit;

  fDataStore.SetObjectInstanceIndex(fObjIndex, fCurrentInstance, I);
  fDataStore.SetDataDirty;
end;

{ TvgObjectStore }

constructor TvgObjectStore.Create(AOwner: TComponent);
begin
  inherited Create(aOwner);
  fObjects        := TObjectList<TvgObject>.Create(True);  // Owns objects

  fUseShaders    := [PS_VERTEX, PS_FRAGMENT];           // TvgPipelineShaders;
  fPolygonMode   := VK_POLYGON_MODE_FILL;               // TVkPolygonMode;
  fCullMode      := TVkCullModeFlags(VK_CULL_MODE_NONE);// TVkCullModeFlags;
  fFrontFace     := VK_FRONT_FACE_CLOCKWISE ;           // TVkFrontFace;
  fLineWidth     := 5;// Single;
  fPointSize     := 5;// Single;
  fDefaultColor  := TpvVector4.Create(1, 1, 1, 1);
  fLightingMode := vlmSceneLights;
  fLightingAmbient := 0.15;
  fInDataBounds  := True;
  fDepthTest     := True;
  fColorOverrideON := True;
  fCastShadows   := True;
  fShadowPipes   := TObjectDictionary<TvgBaseRenderEngine, TvgGraphicPipeline>.Create([doOwnsValues]);


//  fInstanceDataON   := False;

  fScene := nil;

end;

destructor TvgObjectStore.Destroy;
begin
  // A store freed by anything other than its scene (a TComponent owner, or a
  // direct Free) must leave the scene's owning list, or ClearScene later
  // runs ClearData on the freed store.  A no-op when the scene is the one
  // freeing it.
  If assigned(fScene) then
    fScene.DetachDataStore(Self);

  ReleaseFromScene;
  FreeAndNil(fObjects);

  FreeShadowPipelines;
  FreeAndNil(fShadowPipes);

  inherited;
end;

function TvgObjectStore.ShadowVertexShaderName: String;
begin
  Result := '';
  If not fCastShadows or not fDepthTest or fTransparent then exit;
  If not (Topology in [TRIANGLE_LIST, TRIANGLE_STRIP, TRIANGLE_FAN]) then exit;
  If not fPrebuiltShaderVariants or (fShaderBaseVertName = '') then exit;

  Result := fShaderBaseVertName + 'Shadow';
  If IsInstanceTypeSet(idtMatrix) then
    Result := Result + 'Inst';
  If vgFindShaderFile(Result + '_vert.spv') = '' then
    Result := '';
end;

Function TvgObjectStore.GetShadowPipeline(aRenderer: TvgBaseRenderEngine; aSize: TvkUint32; aDepthRenderPass: TVkRenderPass): TvgGraphicPipeline;
  Var GP       : TvgGraphicPipeline;
      VertName : String;
      I: Integer;
begin
  Result := nil;
  If not assigned(aRenderer) or (aSize = 0) or not assigned(fShadowPipes) then exit;

  If fShadowPipes.TryGetValue(aRenderer, GP) then
  Begin
    If assigned(GP) and GP.Active and (GP.DepthOnlySize = aSize) then
      Exit(GP);
    FreeShadowPipeline(aRenderer);   //the map changed size: build again
  End;

  If not Active then exit;
  If not (assigned(aRenderer.RenderPass) and assigned(aRenderer.RenderPass.SubPasses) and
          (aRenderer.RenderPass.SubPasses.Count > 0)) then exit;
  VertName := ShadowVertexShaderName;
  If VertName = '' then exit;

  GP := TvgGraphicPipeline.Create(nil);
  Try
    GP.ObjectStore   := Self;
    // Never added to the subpass's list: the scene pass must not draw it.
    GP.SubPass       := aRenderer.RenderPass.SubPasses.Items[0];
    GP.Renderer      := aRenderer;
    GP.DepthOnlySize := aSize;
    GP.DepthOnlyRenderPass := aDepthRenderPass;
    CustomAssert(GP.BuildShaderNames(VertName, '', ''), 'Shadow shader file name not assigned', GP);
    GP.UseShaders    := [PS_VERTEX];

    GP.InputAssembly.Topology := Topology;
    GP.Rasterizer.PolygonMode := POLYGON_FILL;
    // Both faces: open meshes and single-sided walls still cast.  The bias
    // keeps a lit surface from shadowing itself (acne); slope-scaled for
    // surfaces turned away from the light.
    GP.Rasterizer.CullMode    := CULL_NONE;
    GP.Rasterizer.DepthBiasEnable         := True;
    GP.Rasterizer.DepthBiasConstantFactor := 1.25;
    GP.Rasterizer.DepthBiasSlopeFactor    := 1.75;
    GP.SetUpDepthStencilState(True, False, VK_COMPARE_OP_LESS_OR_EQUAL);

    // The store's vertex layout - the shader reads only some of it.
    UpdateGraphicPipeBindingAndAttributeDescriptions(GP);
    // Depth shaders consume position and (when instanced) only the matrix.
    // Retain buffer strides, but do not expose unused color/normal/ID inputs.
    for I := GP.VertexInput.Attributes.Count - 1 downto 0 do
      if (GP.VertexInput.Attributes[I].Location <> 0) and
         not (IsInstanceTypeSet(idtMatrix) and
              (GP.VertexInput.Attributes[I].AttType = AT_MATRIX)) then
        GP.VertexInput.Attributes.Delete(I);

    GP.ValidStructure := True;
    GP.Active         := True;
  Except
    GP.Free;
    raise;
  End;

  fShadowPipes.AddOrSetValue(aRenderer, GP);
  Result := GP;
end;

Procedure TvgObjectStore.FreeShadowPipeline(aRenderer: TvgBaseRenderEngine);
  Var GP : TvgGraphicPipeline;
begin
  If not assigned(fShadowPipes) then exit;
  If not fShadowPipes.TryGetValue(aRenderer, GP) then exit;
  If assigned(GP) and GP.Active then
    GP.Active := False;
  fShadowPipes.Remove(aRenderer);   //doOwnsValues frees it
end;

Procedure TvgObjectStore.FreeShadowPipelines;
  Var Keys : TArray<TvgBaseRenderEngine>;
      R    : TvgBaseRenderEngine;
begin
  If not assigned(fShadowPipes) or (fShadowPipes.Count = 0) then exit;
  Keys := fShadowPipes.Keys.ToArray;
  For R in Keys do
    FreeShadowPipeline(R);
end;

procedure TvgObjectStore.DisConnectDataFromSceneandRenderer( aRenderer: TvgBaseRenderEngine);
var
  Pair          : TPair<TvgGraphicPipeRecord, TvgGraphicPipeline>;
  GP            : TvgGraphicPipeline;
  SP            : TvgSubPass;
  ToRemove      : TList<TvgGraphicPipeRecord>;
  J             : Integer;

begin
  //Its Shadow pass pipeline, if it has one for this renderer.
  If assigned(fShadowPipes) and fShadowPipes.ContainsKey(aRenderer) then
  Begin
    FinishFramesInFlight;
    FreeShadowPipeline(aRenderer);
  End;

  if not assigned(fGraphicPipes) or (fGraphicPipes.Count = 0) then exit;

  //Frees this store's pipeline(s) and GPU buffers, which a frame still
  //recording or executing uses - a live PointSize change comes this way
  //(a descendant rebuilding its pipeline, say).
  FinishFramesInFlight;

  ToRemove := TList<TvgGraphicPipeRecord>.Create;
  try
    for Pair in fGraphicPipes do
    begin
      if Pair.Key.Renderer <> aRenderer then continue;
      GP := Pair.Value;
      SP := Pair.Key.SubPass;
      if assigned(SP) and assigned(GP) then
        SP.RemoveGraphicPipe(GP);
      if assigned(GP) then
      begin
        if GP.Active then GP.Active := False;
        for J := 0 to fObjects.Count - 1 do
          fObjects.Items[J].DisconnectGraphicPipeline(GP);
      end;
      ToRemove.Add(Pair.Key);
    end;
    for var R in ToRemove do
      fGraphicPipes.Remove(R);
  finally
    ToRemove.Free;
  end;


  DeleteVulkanDataBuffers;   // frees TpvVulkanBuffer handles
  SetDataDirty;


end;


procedure TvgObjectStore.SetEnabled;
  var I:Integer;
begin
  inherited;
  fActive := True;

  ObjectsListOfPipes_Update;

  CustomAssert(assigned(fScene), 'Scene NOT assigned');

   FVulkanDevice := fScene.GetVulkanDevice;

   If assigned(FVulkanDevice) and (fObjects.Count>0)  then
     For I:=0 to fObjects.count-1 do
           fObjects.Items[I].Active := True;
end;

procedure TvgObjectStore.SetDisabled;
  Var I:Integer;
begin
  Inherited;
  fActive := False;

  FreeShadowPipelines;

   FVulkanDevice := Nil;

  // Skip child deactivation when scene is in a global tear-down.
  if Assigned(fScene) and
     (csDestroying in fScene.ComponentState) and
     (fScene.fSceneState = SS_READY) then
  begin
    if Assigned(fObjects) and (fObjects.Count > 0) then
      for I := 0 to fObjects.Count - 1 do
        fObjects.Items[I].Active := False;
  end;


end;

function TvgObjectStore.GetObjectCount: Integer;
begin
  Result := fObjects.Count;
end;

function TvgObjectStore.GetObjectItem(Index: Integer): TvgObject;
begin
  Result := fObjects.Items[Index];
end;

function TvgObjectStore.GetSelectable: Boolean;
  Var I,L:Integer;
begin
  Result := False;
  L:= self.fObjects.Count;
  If L=0 then exit;
  For I:=0 to L-1 do
    If fObjects.Items[I].Selectable then
    Begin
      Result := True;
      Exit;
    End;
end;

function TvgObjectStore.GetVisible: Boolean;
  Var I,L:Integer;
begin
  Result := False;
  L:= self.fObjects.Count;
  If L=0 then exit;
  For I:=0 to L-1 do
    If fObjects.Items[I].VisibleON then
    Begin
      Result := True;
      Exit;
    End;
end;

function TvgObjectStore.GetActive: Boolean;
begin
  Result := fActive;
end;

function TvgObjectStore.GetEditable: Boolean;
  Var I,L:Integer;
begin
  Result := False;
  L:= self.fObjects.Count;
  If L=0 then exit;
  For I:=0 to L-1 do
    If fObjects.Items[I].EditON then
    Begin
      Result := True;
      Exit;
    End;
end;

function TvgObjectStore.GetFrozen: Boolean;
  Var I,L:Integer;
begin
  Result := False;
  L:= self.fObjects.Count;
  If L=0 then exit;
  For I:=0 to L-1 do
    If fObjects.Items[I].FrozenON then
    Begin
      Result := True;
      Exit;
    End;
end;

function TvgObjectStore.GetLocked: Boolean;
  Var I,L:Integer;
begin
  Result := False;
  L:= self.fObjects.Count;
  If L=0 then exit;
  For I:=0 to L-1 do
    If fObjects.Items[I].LockON then
    Begin
      Result := True;
      Exit;
    End;
end;


function TvgObjectStore.AddObject(aWithInstances:Boolean): TvgObject;
var
  Obj: TvgObject;
begin
  Obj            := TvgObject.Create;
  Obj.fDataStore := Self;
  
  // Add to data store and get index
  Obj.fObjIndex  := AddDataObject(aWithInstances);

  // Add to our object list
  fObjects.Add(Obj);

  if Assigned(fScene) then
    fScene.RegisterObject(Obj);

  Result := Obj;
end;

procedure TvgObjectStore.RemoveObject(aObject: TvgObject);
var
  TM : TvgToolManager;
begin
  if not Assigned(aObject) then
    Exit;
  if fObjects.IndexOf(aObject) < 0 then
    Exit;    // not ours

  // Before anything is freed: from here on a click that lands on the last
  // frame drawn with this object must not find it, and no tool may still
  // be holding it.
  if Assigned(fScene) then
  begin
    fScene.UnregisterObject(aObject);
    for TM in fScene.GetToolManagers do
      TM.ForgetObject(aObject);
  end;

  // Its geometry stops drawing.  The record stays as a tombstone, so every
  // other object's ObjIndex still holds.
  if aObject.fObjIndex >= 0 then
    DeleteDataObject(aObject.fObjIndex);

  // TvgBaseObject.Destroy requires it inactive.  Freeing it at once is safe
  // for rendering: a draw reads the store's records, never TvgObjects.
  aObject.Active := False;
  aObject.fObjIndex  := -1;
  aObject.fDataStore := nil;
  fObjects.Remove(aObject);   // owned: frees it

  if Assigned(fScene) then
    fScene.NotifyDataChanged(Self);
end;

procedure TvgObjectStore.FillShape(aObject: TvgObject; const aPoints: array of TpvVector3D;
                                   aClosed: Boolean; const aColor: TpvVector4);
var
  N, I     : Integer;
  Colour   : Boolean;
  Indexed  : Boolean;

  procedure V(const P: TpvVector3D);
  begin
    aObject.AddVertex;
    aObject.SetVertexWorldPosition(P);
    if Colour then
      aObject.SetVertexColor(aColor.x, aColor.y, aColor.z, aColor.w);
  end;

begin
  N := Length(aPoints);

  Colour   := IsVertexTypeSet(vdtColor);
  Indexed  := GetIndexType <> itNONE;

  // An object in a store with instance data must have an instance, or the
  // draw has nothing to bind - so a pickable store's objects get their ID.
  if IsInstanceTypeSet(idtObjID) then
    aObject.AddObjectID;

  case Topology of
    POINT_LIST:
      for I := 0 to N - 1 do
        V(aPoints[I]);

    LINE_STRIP:
      begin
        for I := 0 to N - 1 do
          V(aPoints[I]);
        if aClosed then
          V(aPoints[0]);
      end;

    LINE_LIST:
      if Indexed then
      begin
        // Each inner vertex once, shared by the two segments meeting there.
        for I := 0 to N - 1 do
          V(aPoints[I]);
        for I := 0 to N - 2 do
          aObject.AddIndices([I, I + 1]);
        if aClosed then
          aObject.AddIndices([N - 1, 0]);
      end
      else
      begin
        for I := 0 to N - 2 do
        begin
          V(aPoints[I]);
          V(aPoints[I + 1]);
        end;
        if aClosed then
        begin
          V(aPoints[N - 1]);
          V(aPoints[0]);
        end;
      end;
  else
    raise EvgSceneEditException.CreateFmt(
      'AddShape: a %s store cannot hold points or lines',
      [GetEnumName(TypeInfo(TvgPrimitiveTopology), Ord(Topology))]);
  end;
end;

function TvgObjectStore.AddShape(const aPoints: array of TpvVector3D; aClosed: Boolean;
                                 const aColor: TpvVector4): TvgObject;
begin
  Result := AddObject(IsInstanceTypeSet(idtObjID));
  try
    FillShape(Result, aPoints, aClosed, aColor);
  except
    RemoveObject(Result);
    raise;
  end;

  if Assigned(fScene) then
    fScene.NotifyDataChanged(Self);
end;

procedure TvgObjectStore.CheckPolyline(const aPoints: array of TpvVector3D; aClosed: Boolean);
begin
  if not (Topology in [LINE_LIST, LINE_STRIP]) then
    raise EvgSceneEditException.Create('AddLine/AddPolyline need a LINE_LIST or LINE_STRIP store');
  if Length(aPoints) < 2 then
    raise EvgSceneEditException.Create('AddPolyline needs at least two points');
  if aClosed and (Length(aPoints) < 3) then
    raise EvgSceneEditException.Create('A closed polyline needs at least three points');
end;

procedure TvgObjectStore.RefillPolyline(aObject: TvgObject; const aPoints: array of TpvVector3D;
                                        aClosed: Boolean);
begin
  RefillPolyline(aObject, aPoints, aClosed, fDefaultColor);
end;

procedure TvgObjectStore.RefillPolyline(aObject: TvgObject; const aPoints: array of TpvVector3D;
                                        aClosed: Boolean; const aColor: TpvVector4);
begin
  if not Assigned(aObject) or (fObjects.IndexOf(aObject) < 0) then
    raise EvgSceneEditException.Create('RefillPolyline: the object is not in this store');
  CheckPolyline(aPoints, aClosed);

  aObject.Reset;     // empty ranges, same object; see TvgVulkanDataStore.ResetObject
  FillShape(aObject, aPoints, aClosed, aColor);

  if Assigned(fScene) then
    fScene.NotifyDataChanged(Self);
end;

procedure TvgObjectStore.RefillSegments(aObject: TvgObject; const aSegments: array of TpvVector3D);
begin
  RefillSegments(aObject, aSegments, fDefaultColor);
end;

procedure TvgObjectStore.RefillColoredSegments(aObject: TvgObject; const aSegments: array of TpvVector3D;
                                               const aColors: array of TpvVector4);
var
  I      : Integer;
  Colour : Boolean;
begin
  if not Assigned(aObject) or (fObjects.IndexOf(aObject) < 0) then
    raise EvgSceneEditException.Create('RefillColoredSegments: the object is not in this store');
  if (Topology <> LINE_LIST) or (GetIndexType = itNONE) then
    raise EvgSceneEditException.Create('RefillColoredSegments needs an indexed LINE_LIST store');
  if Odd(Length(aSegments)) then
    raise EvgSceneEditException.Create('RefillColoredSegments needs pairs of points');
  if Length(aColors) <> Length(aSegments) then
    raise EvgSceneEditException.Create('RefillColoredSegments needs a colour for each point');

  Colour := IsVertexTypeSet(vdtColor);

  aObject.Reset;
  if Length(aSegments) > 0 then
  begin
    if IsInstanceTypeSet(idtObjID) then
      aObject.AddObjectID;

    for I := 0 to High(aSegments) do
    begin
      aObject.AddVertex;
      aObject.SetVertexWorldPosition(aSegments[I]);
      if Colour then
        aObject.SetVertexColor(aColors[I].x, aColors[I].y, aColors[I].z, aColors[I].w);
    end;
    for I := 0 to (Length(aSegments) div 2) - 1 do
      aObject.AddIndices([2 * I, 2 * I + 1]);
  end;

  if Assigned(fScene) then
    fScene.NotifyDataChanged(Self);
end;

procedure TvgObjectStore.RefillSegments(aObject: TvgObject; const aSegments: array of TpvVector3D;
                                        const aColor: TpvVector4);
var
  I      : Integer;
  Colour : Boolean;
begin
  if not Assigned(aObject) or (fObjects.IndexOf(aObject) < 0) then
    raise EvgSceneEditException.Create('RefillSegments: the object is not in this store');
  if (Topology <> LINE_LIST) or (GetIndexType = itNONE) then
    raise EvgSceneEditException.Create('RefillSegments needs an indexed LINE_LIST store');
  if Odd(Length(aSegments)) then
    raise EvgSceneEditException.Create('RefillSegments needs pairs of points');

  Colour := IsVertexTypeSet(vdtColor);

  aObject.Reset;
  if Length(aSegments) > 0 then
  begin
    if IsInstanceTypeSet(idtObjID) then
      aObject.AddObjectID;

    for I := 0 to High(aSegments) do
    begin
      aObject.AddVertex;
      aObject.SetVertexWorldPosition(aSegments[I]);
      if Colour then
        aObject.SetVertexColor(aColor.x, aColor.y, aColor.z, aColor.w);
    end;
    for I := 0 to (Length(aSegments) div 2) - 1 do
      aObject.AddIndices([2 * I, 2 * I + 1]);
  end;

  if Assigned(fScene) then
    fScene.NotifyDataChanged(Self);
end;

function TvgObjectStore.AddPoint(const aWorld: TpvVector3D): TvgObject;
begin
  Result := AddPoint(aWorld, fDefaultColor);
end;

function TvgObjectStore.AddPoint(const aWorld: TpvVector3D; const aColor: TpvVector4): TvgObject;
begin
  if Topology <> POINT_LIST then
    raise EvgSceneEditException.Create('AddPoint needs a POINT_LIST store');
  Result := AddShape([aWorld], False, aColor);
end;

function TvgObjectStore.AddLine(const aFrom, aTo: TpvVector3D): TvgObject;
begin
  Result := AddLine(aFrom, aTo, fDefaultColor);
end;

function TvgObjectStore.AddLine(const aFrom, aTo: TpvVector3D; const aColor: TpvVector4): TvgObject;
begin
  Result := AddPolyline([aFrom, aTo], False, aColor);
end;

function TvgObjectStore.AddPolyline(const aPoints: array of TpvVector3D; aClosed: Boolean): TvgObject;
begin
  Result := AddPolyline(aPoints, aClosed, fDefaultColor);
end;

function TvgObjectStore.AddPolyline(const aPoints: array of TpvVector3D; aClosed: Boolean;
                                    const aColor: TpvVector4): TvgObject;
begin
  CheckPolyline(aPoints, aClosed);
  Result := AddShape(aPoints, aClosed, aColor);
end;

procedure TvgObjectStore.ReleaseFromScene;
var
  I : Integer;
 // Renderer : TvgBaseRenderEngine;
begin
  if not Assigned(fObjects) then Exit;

  if Assigned(fScene) and assigned(fScene.RendererList) then
    for I := 0 to fScene.RendererList.Count - 1 do
      if Assigned(fScene.RendererList.Items[I]) then
        DisConnectDataFromSceneandRenderer(fScene.RendererList.Items[I]);

  // Assert the invariant: fGraphicPipes must be empty after disconnect loop
  CustomAssert(fGraphicPipes.Count = 0, 'Pipelines remain after full renderer disconnect');

  try ClearAll(True); except end;
  try fObjects.Clear; except end;
  fActive := False;
end;


procedure TvgObjectStore.ClearData;
  Var J,I:Integer;
begin

// ClearGraphicPipes is unsafe � use DisConnectDataFromSceneandRenderer instead
  // which calls SP.RemoveGraphicPipe before clearing the dictionary.
  If assigned(fScene) and assigned(fScene.fRendererList) then
    for J := 0 to fScene.fRendererList.Count-1 do
      DisConnectDataFromSceneandRenderer(fScene.fRendererList.Items[J]);

  If assigned(fObjects ) then
  Begin
    If fObjects.Count>0 then
      For I:=0 to fObjects.Count-1 do
        fObjects.Items[I].Active := False;

    fObjects.Clear;
  End;

  ClearAll(True);

end;

procedure TvgObjectStore.ClearGraphicPipes;
begin
  inherited;

end;

function TvgObjectStore.GetShaderPointSizeExpression: String;
begin
  if fPointSize > 0 then
    // Fixed decimals give a clean GLSL float literal; FloatToStr would spell a
    // Single out as its full binary expansion (6.30000019073486).  Invariant
    // settings so the result never picks up a comma decimal separator from
    // the machine's locale.
    Result := Format('%.4f', [fPointSize], TFormatSettings.Invariant)
  else
    Result := inherited GetShaderPointSizeExpression;
end;

procedure TvgObjectStore.ConfigureGraphicPipeline(GP: TvgGraphicPipeline);
var
  SHS: TvgShaderSpecialisationItem;
  VertName, FragName: String;
begin

    // Shader files � ObjectStore owns these; prebuilt variants per renderer
    VertName := fShaderBaseVertName;
    FragName := fShaderBaseFragName;
    If fPrebuiltShaderVariants and assigned(GP.Renderer) then
    Begin
      If (VertName <> '') and IsInstanceTypeSet(idtMatrix) then
        VertName := VertName + 'Inst';
      If (VertName <> '') and GP.Renderer.UsesDoubleViewProjection then
        VertName := VertName + 'Double';
      If (FragName <> '') and GP.SelectON then
        Case GP.Renderer.SelectMode of
          smStorageBuffer : FragName := FragName + 'Pick';
          smImageBuffer   : FragName := FragName + 'PickImage';
        end;
    End;
    // A window drawing a stereo pair wants the variant that picks each eye's
    // view-projection.  Without one the store still draws, the first eye's
    // view in both halves.
    If (VertName <> '') and assigned(GP.Renderer) and assigned(GP.Renderer.Linker) and
       GP.Renderer.Linker.StereoActive and
       (vgFindShaderFile(VertName + 'Stereo_vert.spv') <> '') then
      VertName := VertName + 'Stereo';
    // And a fragment shader that picks has to keep the eyes apart: without
    // its variant both write over the first eye's part of the target.
    If (FragName <> '') and assigned(GP.Renderer) and assigned(GP.Renderer.Linker) and
       GP.Renderer.Linker.StereoActive and GP.SelectON and
       (vgFindShaderFile(FragName + 'Stereo_frag.spv') <> '') then
      FragName := FragName + 'Stereo';
    CustomAssert(GP.BuildShaderNames(VertName, fShaderBaseGeomName, FragName),  'Shader file names not assigned', GP);

    GP.UseShaders         := fUseShaders;        // new property, not hardcoded [PS_VERTEX, PS_FRAGMENT]

    // Topology � ObjectStore owns this
    GP.InputAssembly.Topology := GetVGPrimitiveTopology(fTopology);

    if GP.InputAssembly.Topology = POINT_LIST then
    begin
      SHS := GP.VertexS.SpecialConst.Add;
      SHS.Name := SC_POINT_SIZE_ON;
      SHS.SpecType := TS_BOOLEAN;
      SHS.SpecTValue := 'TRUE';
      SHS.ConstantID := CI_POINT_SIZE_ON;
    end;

    // Rasterizer � ObjectStore owns these (new properties)
    GP.Rasterizer.PolygonMode := GetVGPolygonMode(fPolygonMode);   // default POLYGON_FILL
    GP.Rasterizer.CullMode    := GetVGCullMode(fCullMode);      // default CULL_BACK (not NONE)
    GP.Rasterizer.FrontFace   := GetVGFrontFace(fFrontFace);     // default FF_CLOCKWISE
    GP.Rasterizer.LineWidth   := fLineWidth;     // default 1.0

end;

procedure TvgObjectStore.GPUBuffersReplaced;
var
  I : Integer;
begin
  inherited;
  // Not NotifyDataChanged: this is the middle of an edit, which notifies
  // when it is done.  Only the recorded frames cannot wait for that.
  if Assigned(fScene) and Assigned(fScene.RendererList) then
    for I := 0 to fScene.RendererList.Count - 1 do
      if Assigned(fScene.RendererList.Items[I]) then
        fScene.RendererList.Items[I].FlagRebuildALLFrames;
end;

procedure TvgObjectStore.SetLightingMode(const Value: TvgLightingMode);
begin
  if Value = fLightingMode then Exit;
  fLightingMode := Value;
  RebuildLightingPipelines;
end;

procedure TvgObjectStore.SetLightingAmbient(const Value: Single);
begin
  if IsNan(Value) or IsInfinite(Value) then
    raise EArgumentOutOfRangeException.Create('AmbientLight must be finite');
  if fLightingAmbient = EnsureRange(Value, 0, 1) then Exit;
  fLightingAmbient := EnsureRange(Value, 0, 1);
  RebuildLightingPipelines;
end;

procedure TvgObjectStore.RebuildLightingPipelines;
var I: Integer;
begin
  if not Assigned(fGraphicPipes) or (fGraphicPipes.Count = 0) or
     not Assigned(fScene) or not Assigned(fScene.RendererList) then Exit;
  for I := 0 to fScene.RendererList.Count - 1 do
    if Assigned(fScene.RendererList[I]) then
      DisConnectDataFromSceneandRenderer(fScene.RendererList[I]);
  fScene.ConnectStoreLive(Self);
  fScene.NotifyDataChanged(Self);
end;

procedure TvgObjectStore.UpdateGraphicPipeline(aPipe: TvgGraphicPipeline);
  procedure Constant(ID: Integer; const Name: String;
    Kind: TvgSpecialisationType; const Value: String);
  var I: Integer; Item: TvgShaderSpecialisationItem;
  begin
    Item := nil;
    for I := 0 to aPipe.FragmentS.SpecialConst.Count - 1 do
      if aPipe.FragmentS.SpecialConst[I].ConstantID = ID then Item := aPipe.FragmentS.SpecialConst[I];
    if not Assigned(Item) then Item := aPipe.FragmentS.SpecialConst.Add;
    Item.Name := Name; Item.ConstantID := ID;
    Item.SpecType := Kind; Item.SpecTValue := Value;
  end;
begin
  inherited UpdateGraphicPipeline(aPipe);
  if not Assigned(aPipe) then Exit;

  if IsVertexTypeSet(vdtNormal) and
     (Topology in [TRIANGLE_LIST, TRIANGLE_STRIP, TRIANGLE_FAN]) then
  begin
    Constant(11, 'VG_LIGHTING_MODE', TS_INTEGER, IntToStr(Ord(fLightingMode)));
    Constant(10, 'VG_AMBIENT', TS_SINGLE, FloatToStr(fLightingAmbient));
  end;

  // After the renderer's ConfigureGraphicPipelineFromRenderPass, which turns
  // the depth test on for every pipeline of a render pass with a depth
  // buffer.
  if not fDepthTest then
  begin
    aPipe.DepthStencil.DepthTestEnable  := False;
    aPipe.DepthStencil.DepthWriteEnable := False;
  end;

  // Transparent: blended over what is behind by its alpha, and tested
  // against depth but not writing it, so what is drawn after it (other
  // transparent stores) still shows through.
  if fTransparent and (aPipe.DepthOnlySize = 0) then
    vgSetAlphaBlending(aPipe);

  // Last, after the renderer's push constants: theirs are declared at
  // offset 0 in their shaders, so nothing may go in front of them.
  if fColorOverrideON then
    AddColorOverridePushConstant(aPipe);
end;

class procedure TvgObjectStore.AddColorOverridePushConstant(aPipe: TvgGraphicPipeline);
var
  Off    : TVkUInt32;
  Stages : TVkShaderStageFlags;
  PCI    : TvgPushConstantItem;
begin
  if not Assigned(aPipe) or not Assigned(aPipe.PushConstantCol) then Exit;
  // Once: the pipeline may be updated again.
  if TvgVulkanDataStore.FindObjectColorPushConstant(aPipe, Off, Stages) then Exit;

  PCI := aPipe.PushConstantCol.Add;
  PCI.Name             := 'inObjectColor';
  PCI.PushConstantName := TvgPushConstant_ObjectColor.GetPropertyName;
  aPipe.PushConstantCol.UpdateOffsets;
  if PCI.PushConstant is TvgPushConstant_ObjectColor then
    TvgPushConstant_ObjectColor(PCI.PushConstant).Offset := PCI.Offset;
end;

procedure TvgObjectStore.ConnectDataToRenderer(aRenderer: TvgBaseRenderEngine);

begin

end;

procedure TvgObjectStore.ObjectsListOfPipes_Update;
begin
  // Update graphics pipelines for all objects
  // This would connect objects to their respective pipelines
  UpdateGraphicPipelines;
end;

procedure TvgObjectStore.ObjectsListOfPipes_Clear;
begin
  // Clear pipeline connections
  // This would disconnect objects from pipelines
end;


{ TvgScene }

Function TvgScene.AddDataStore(aDataStore: TvgObjectStore):Boolean;
begin
  Result := False;

  If not (fSceneState = SS_LOADING   ) then exit;
  If not assigned( aDataStore) then exit;

  DoAddDataStore(aDataStore);

  Result := True;

end;

Procedure TvgScene.DoAddDataStore(aDataStore: TvgObjectStore);
begin
  CustomAssert(Assigned(fSceneData),'Scene Data list NOT created',self);

  If fSceneData.IndexOf(aDataStore)=-1 then
    Begin

      fSceneData.Add(aDataStore);
      aDataStore.fScene     := Self;
      aDataStore.fBaseScene := self;  //important

      aDataStore.FVulkanDevice :=  GetVulkanDevice;

      // A store filled before it joined the scene brings its objects along.
      RegisterStoreObjects(aDataStore);

      // Loading an object set: the store is part of it.
      If assigned(fLoadingSet) and (fSceneState = SS_LOADING) and
         not assigned(aDataStore.fObjectSet) then
        fLoadingSet.StoreJoined(aDataStore);
    End;
end;

Function TvgScene.AddDataStoreLive(aDataStore: TvgObjectStore): Boolean;
begin
  Result := False;
  If not assigned(aDataStore) then exit;

  Case fSceneState of
    SS_LOADING : Begin
                   // Load_End builds and activates it with everything else.
                   Result := AddDataStore(aDataStore);
                   exit;
                 End;
    SS_READY   : ;
  else
    exit;
  End;

  DoAddDataStore(aDataStore);

  // What Load_End does for every store, for this one: TvgScene.SetEnabled
  // activates each store of an active scene.
  If Active and not aDataStore.Active then
    aDataStore.Active := True;

  ConnectStoreLive(aDataStore);
  NotifyDataChanged(aDataStore);

  Result := True;
end;

Procedure TvgScene.ConnectStoreLive(aDataStore: TvgObjectStore);
  Var I, J : Integer;
      RE   : TvgBaseRenderEngine;
      SP   : TvgSubPass;
      GP   : TvgGraphicPipeline;
begin
  If not assigned(aDataStore) then exit;
  If not assigned(fRendererList) then exit;

  For I := 0 to fRendererList.Count - 1 do
  Begin
    RE := fRendererList.Items[I];
    If not (assigned(RE) and RE.Active) then Continue;
    If not assigned(RE.RenderPass) then Continue;

    For J := 0 to RE.RenderPass.SubPasses.Count - 1 do
    Begin
      SP := RE.RenderPass.SubPasses.Items[J];
      If not assigned(SP) then Continue;

      // Returns the existing pipe if there is one - the same idempotent call
      // BuildGraphicPipelinesForRenderer makes for every store.
      GP := aDataStore.BuildAGraphicPipeline(RE, SP);

      // Only this store's pipe: TvgBaseRenderEngine.ActivateGraphicPipeLines
      // would activate every store's, and the same "skip if already active"
      // check TvgSubPass.ActivateGraphicPipelines makes per pipe.
      If assigned(GP) and not GP.Active and not fDeferLiveActivation then
        GP.Active := True;
    End;
  End;
end;

Procedure TvgScene.RemoveDataStore(aDataStore: TvgObjectStore);
begin
  If not DetachDataStore(aDataStore) then exit;

  aDataStore.Free;   // detached, so its destructor finds nothing left to undo
end;

Function TvgScene.DetachDataStore(aDataStore: TvgObjectStore): Boolean;
begin
  Result := DoDetachDataStore(aDataStore, False);
end;

Function TvgScene.ExtractDataStore(aDataStore: TvgObjectStore): Boolean;
begin
  Result := DoDetachDataStore(aDataStore, True);
end;

Function TvgScene.DoDetachDataStore(aDataStore: TvgObjectStore; aKeepData: Boolean): Boolean;
  Var I  : Integer;
      TM : TvgToolManager;
begin
  Result := False;
  If not assigned(aDataStore) then exit;
  // Nil while the scene is being destroyed: FreeAndNil clears the field
  // before the list frees its stores.
  If not assigned(fSceneData) then exit;
  // The list takes an item out before freeing it, so a store freed by
  // ClearScene or RemoveDataStore is no longer found here.
  If fSceneData.IndexOf(aDataStore) < 0 then exit;

  // Out of its object set while its objects are still alive.
  If assigned(aDataStore.fObjectSet) then
    aDataStore.fObjectSet.StoreLeft(aDataStore);

  // A frame may be recording or executing from this store's pipelines and
  // buffers.
  FinishFramesInFlight;

  For TM in GetToolManagers do
  Begin
    If assigned(aDataStore.fObjects) then
      For I := 0 to aDataStore.fObjects.Count - 1 do
        TM.ForgetObject(aDataStore.fObjects.Items[I]);
    // Its commands must not find a later store at the same address.
    TM.StoreGone(aDataStore);
  End;

  UnregisterStoreObjects(aDataStore);

  // As ClearScene does for every store: off every renderer, then ClearData,
  // which also deactivates the objects - TvgBaseObject.Destroy requires it -
  // before freeing them.
  If assigned(fRendererList) then
    For I := 0 to fRendererList.Count - 1 do
      If assigned(fRendererList.Items[I]) then
        aDataStore.DisConnectDataFromSceneandRenderer(fRendererList.Items[I]);

  If aKeepData then
    // Its pipelines went with the renderers above; the buffers too unless
    // it had none.  The CPU data and objects stay for the next scene.
    aDataStore.DeleteVulkanDataBuffers
  else
    aDataStore.ClearData;
  aDataStore.Active := False;
  ForgetEditStore(aDataStore);

  fSceneData.Extract(aDataStore);   // out of the owning list, not freed

  If aKeepData then
  Begin
    // Belongs to no scene until another adds it, so its destructor does not
    // come back here.
    aDataStore.fScene     := nil;
    aDataStore.fBaseScene := nil;
  End;

  NotifyDataChanged(nil);
  Result := True;
end;

Procedure TvgScene.NotifyDataChanged(aDataStore: TvgObjectStore);
  Var I  : Integer;
      RE : TvgBaseRenderEngine;
begin
  If assigned(fRendererList) then
    For I := 0 to fRendererList.Count - 1 do
    Begin
      RE := fRendererList.Items[I];
      If not assigned(RE) then Continue;

      // An offscreen target re-blits its last image unless its frames are
      // flagged; a data edit is invisible without this.
      RE.FlagRebuildALLFrames;
      If RE.Active and (fUpdateDepth = 0) then
        RE.TriggerWindowRepaint;
    End;

  If fUpdateDepth > 0 then
  Begin
    // Once for the lot, at EndUpdate.
    If not fUpdatePending then
      fUpdateStore := aDataStore
    else If fUpdateStore <> aDataStore then
      fUpdateStore := nil;
    fUpdatePending := True;
    exit;
  End;

  If assigned(fOnDataChanged) then
    fOnDataChanged(Self, aDataStore);
end;

Procedure TvgScene.BeginUpdate;
begin
  Inc(fUpdateDepth);
end;

Procedure TvgScene.EndUpdate;
  Var Store : TvgObjectStore;
begin
  If fUpdateDepth <= 0 then exit;
  Dec(fUpdateDepth);
  If (fUpdateDepth > 0) or not fUpdatePending then exit;

  fUpdatePending := False;
  Store          := fUpdateStore;
  fUpdateStore   := nil;
  // A store removed meanwhile is not passed on.
  If assigned(Store) and (fSceneData.IndexOf(Store) < 0) then
    Store := nil;
  NotifyDataChanged(Store);
end;

Procedure TvgScene.RegisterObject(aObject: TvgObject);
begin
  If assigned(aObject) and assigned(fLiveObjects) then
    fLiveObjects.AddOrSetValue(Pointer(aObject), aObject);
end;

Procedure TvgScene.UnregisterObject(aObject: TvgObject);
  Var I : Integer;
begin
  If assigned(aObject) and assigned(fLiveObjects) then
    fLiveObjects.Remove(Pointer(aObject));
  If assigned(aObject) and assigned(fExtensions) then
    For I := 0 to fExtensions.Count - 1 do
      fExtensions[I].ObjectGone(aObject);
end;

{ TvgSceneExtension }

procedure TvgSceneExtension.ObjectGone(aObject: TvgObject);
begin
end;

procedure TvgSceneExtension.SceneCleared;
begin
end;

procedure TvgSceneExtension.SceneReady;
begin
end;

procedure TvgSceneExtension.MoveTo(aTarget: TvgScene);
begin
end;

function TvgSceneExtension.PlaceSetObject(aSet: TvgObjectSet; aObject: TvgObject;
  const aWorld: TpvMatrix4x4D): Boolean;
begin
  Result := False;
end;

procedure TvgSceneExtension.ObjectSetPlaced(aSet: TvgObjectSet; const aOld, aNew: TpvMatrix4x4D);
begin
end;

procedure TvgSceneExtension.ObjectSetTransformChanged(aSet: TvgObjectSet; const aOld: TvgSetPlacement);
begin
end;

procedure TvgSceneExtension.EnvironmentChanged(aRenderer: TvgBaseRenderEngine);
begin
end;

{ TvgSetPlacement }

class function TvgSetPlacement.Default: TvgSetPlacement;
begin
  Result.Position := TpvVector3D.Create(0, 0, 0);
  Result.Rotation := TpvVector3D.Create(0, 0, 0);
  Result.Scale    := TpvVector3D.Create(1, 1, 1);
  Result.Pivot    := pmOrigin;
end;

function TvgSetPlacement.Same(const aOther: TvgSetPlacement): Boolean;
begin
  Result := (Position.x = aOther.Position.x) and (Position.y = aOther.Position.y) and (Position.z = aOther.Position.z) and
            (Rotation.x = aOther.Rotation.x) and (Rotation.y = aOther.Rotation.y) and (Rotation.z = aOther.Rotation.z) and
            (Scale.x    = aOther.Scale.x)    and (Scale.y    = aOther.Scale.y)    and (Scale.z    = aOther.Scale.z)    and
            (Pivot = aOther.Pivot);
end;

function TvgSetPlacement.IsIdentity: Boolean;
begin
  Result := (Position.x = 0) and (Position.y = 0) and (Position.z = 0) and
            (Rotation.x = 0) and (Rotation.y = 0) and (Rotation.z = 0) and
            (Scale.x = 1) and (Scale.y = 1) and (Scale.z = 1) and
            (Pivot = pmOrigin);
end;

{ TvgSetTransform }

constructor TvgSetTransform.Create(aOwner: TPersistent);
begin
  inherited Create;
  fOwner  := aOwner;
  fValues := TvgSetPlacement.Default;
end;

function TvgSetTransform.GetOwner: TPersistent;
begin
  Result := fOwner;
end;

procedure TvgSetTransform.Changed;
begin
  If fUpdate > 0 then
  Begin
    fChanged := True;
    exit;
  End;
  fChanged := False;
  If assigned(fOnChange) then
    fOnChange(Self);
end;

procedure TvgSetTransform.BeginUpdate;
begin
  Inc(fUpdate);
end;

procedure TvgSetTransform.EndUpdate;
begin
  If fUpdate <= 0 then exit;
  Dec(fUpdate);
  If (fUpdate = 0) and fChanged then
    Changed;
end;

procedure TvgSetTransform.Assign(Source: TPersistent);
begin
  If Source is TvgSetTransform then
    SetPlacement(TvgSetTransform(Source).fValues)
  else
    inherited;
end;

procedure TvgSetTransform.Reset;
begin
  SetPlacement(TvgSetPlacement.Default);
end;

procedure TvgSetTransform.SetPlacement(const Value: TvgSetPlacement);
begin
  If fValues.Same(Value) then exit;
  fValues := Value;
  Changed;
end;

function TvgSetTransform.GetPos(Index: Integer): Double;
begin
  Case Index of
    0 : Result := fValues.Position.x;
    1 : Result := fValues.Position.y;
  else  Result := fValues.Position.z;
  End;
end;

procedure TvgSetTransform.SetPos(Index: Integer; const Value: Double);
  Var V : TpvVector3D;
begin
  V := fValues.Position;
  Case Index of
    0 : V.x := Value;
    1 : V.y := Value;
  else  V.z := Value;
  End;
  SetPosition(V);
end;

function TvgSetTransform.GetRot(Index: Integer): Double;
begin
  Case Index of
    0 : Result := fValues.Rotation.x;
    1 : Result := fValues.Rotation.y;
  else  Result := fValues.Rotation.z;
  End;
end;

procedure TvgSetTransform.SetRot(Index: Integer; const Value: Double);
  Var V : TpvVector3D;
begin
  V := fValues.Rotation;
  Case Index of
    0 : V.x := Value;
    1 : V.y := Value;
  else  V.z := Value;
  End;
  SetRotation(V);
end;

function TvgSetTransform.GetScale(Index: Integer): Double;
begin
  Case Index of
    0 : Result := fValues.Scale.x;
    1 : Result := fValues.Scale.y;
  else  Result := fValues.Scale.z;
  End;
end;

procedure TvgSetTransform.SetScale(Index: Integer; const Value: Double);
  Var V : TpvVector3D;
begin
  V := fValues.Scale;
  Case Index of
    0 : V.x := Value;
    1 : V.y := Value;
  else  V.z := Value;
  End;
  SetScaleV(V);
end;

function TvgSetTransform.PosStored(Index: Integer): Boolean;
begin
  Result := GetPos(Index) <> 0;
end;

function TvgSetTransform.RotStored(Index: Integer): Boolean;
begin
  Result := GetRot(Index) <> 0;
end;

function TvgSetTransform.ScaleStored(Index: Integer): Boolean;
begin
  Result := GetScale(Index) <> 1;
end;

procedure TvgSetTransform.SetPivot(const Value: TvgPivotMode);
begin
  If fValues.Pivot = Value then exit;
  fValues.Pivot := Value;
  Changed;
end;

procedure TvgSetTransform.SetPosition(const Value: TpvVector3D);
  Var P : TvgSetPlacement;
begin
  P := fValues;
  P.Position := Value;
  SetPlacement(P);
end;

procedure TvgSetTransform.SetRotation(const Value: TpvVector3D);
  Var P : TvgSetPlacement;
begin
  P := fValues;
  P.Rotation := Value;
  SetPlacement(P);
end;

procedure TvgSetTransform.SetScaleV(const Value: TpvVector3D);
  Var P : TvgSetPlacement;
begin
  P := fValues;
  P.Scale := Value;
  SetPlacement(P);
end;

procedure TvgSetTransform.SetUniformScale(const Value: Double);
begin
  SetScaleV(TpvVector3D.Create(Value, Value, Value));
end;

function TvgSetTransform.Matrix(const aModelMin, aModelMax: TpvVector3D; aHasBounds: Boolean): TpvMatrix4x4D;
  Var Pivot : TpvVector3D;
begin
  If fValues.IsIdentity then
    Exit(vgIdentityD);

  If aHasBounds then
    Pivot := vgPivotPoint(fValues.Pivot, aModelMin, aModelMax)
  else
    Pivot := TpvVector3D.Create(0, 0, 0);

  Result := vgPlacementMatrixD(Pivot, fValues.Position, fValues.Rotation, fValues.Scale);
end;

{ TvgObjectSet }

// Two lights the same light: what a placed copy is found by in Scene.Lights.
function LightSame(const A, B: TvgLight): Boolean;
begin
  Result := (A.Identity <> 0) and (A.Identity = B.Identity);
end;

function PlaceLight(const aLight: TvgLight; const aWorld: TpvMatrix4x4D): TvgLight;
  Var L : Double;
begin
  Result := aLight;
  Result.Position  := aWorld.MulHomogen(aLight.Position);
  Result.Direction := aWorld.MulBasis(aLight.Direction);
  L := Result.Direction.Length;
  If L > 0 then
    Result.Direction := Result.Direction / L;
end;

constructor TvgObjectSet.Create(aScene: TvgScene; aLoader: TvgSceneLoaderStorer; const aName: String);
begin
  inherited Create;
  fScene  := aScene;
  fLoader := aLoader;
  fName   := aName;
  fStores := TList<TvgObjectStore>.Create;
  fRests  := TObjectDictionary<TvgObject, TvgObjectRest>.Create([doOwnsValues]);
  fOwnTransform := TvgSetTransform.Create(nil);
  fOwnTransform.OnChange := OwnTransformChanged;
  fPlaced       := vgIdentityD;
  fPlacedValues := TvgSetPlacement.Default;
  fOwnPickWhole := True;
end;

destructor TvgObjectSet.Destroy;
  Var S : TvgObjectStore;
begin
  // Stores still in the scene stop naming it.
  If assigned(fStores) then
    For S in fStores do
      If assigned(S) and (S.fObjectSet = Self) then
        S.fObjectSet := nil;
  FreeAndNil(fStores);
  FreeAndNil(fRests);
  FreeAndNil(fOwnTransform);
  inherited;
end;

function TvgObjectSet.GetTransform: TvgSetTransform;
begin
  If assigned(fLoader) then
    Result := fLoader.fTransform
  else
    Result := fOwnTransform;
end;

function TvgObjectSet.GetPickWhole: Boolean;
begin
  If assigned(fLoader) then
    Result := fLoader.fPickWhole
  else
    Result := fOwnPickWhole;
end;

procedure TvgObjectSet.SetPickWhole(const Value: Boolean);
begin
  If assigned(fLoader) then
    fLoader.fPickWhole := Value
  else
    fOwnPickWhole := Value;
end;

function TvgObjectSet.GetName: String;
begin
  If assigned(fLoader) and (fLoader.Name <> '') then
    Result := fLoader.Name
  else
    Result := fName;
end;

function TvgObjectSet.GetStore(Index: Integer): TvgObjectStore;
begin
  Result := fStores[Index];
end;

function TvgObjectSet.GetStoreCount: Integer;
begin
  Result := fStores.Count;
end;

function TvgObjectSet.GetLightCount: Integer;
begin
  Result := Length(fRestLights);
end;

function TvgObjectSet.ContainsStore(aStore: TvgObjectStore): Boolean;
begin
  Result := fStores.IndexOf(aStore) >= 0;
end;

function TvgObjectSet.ObjectCount: Integer;
  Var S : TvgObjectStore;
begin
  Result := 0;
  For S in fStores do
    If assigned(S.fObjects) then
      Inc(Result, S.fObjects.Count);
end;

function TvgObjectSet.VertexCount: Int64;
  Var S : TvgObjectStore;
      I : Integer;
begin
  Result := 0;
  For S in fStores do
    If assigned(S.fObjects) then
      For I := 0 to S.fObjects.Count - 1 do
        Inc(Result, S.fObjects[I].VertexCount);
end;

function TvgObjectSet.RestOf(aObject: TvgObject): TvgObjectRest;
begin
  If not fRests.TryGetValue(aObject, Result) then
    Result := nil;
end;

procedure TvgObjectSet.StoreJoined(aStore: TvgObjectStore);
begin
  If fStores.IndexOf(aStore) < 0 then
    fStores.Add(aStore);
  aStore.fObjectSet := Self;
end;

procedure TvgObjectSet.StoreLeft(aStore: TvgObjectStore);
  Var Keys : TArray<TvgObject>;
      O    : TvgObject;
begin
  fStores.Remove(aStore);
  If aStore.fObjectSet = Self then
    aStore.fObjectSet := nil;
  // Its objects' rest geometry goes with it.
  Keys := fRests.Keys.ToArray;
  For O in Keys do
    If not assigned(fScene) or not fScene.IsLiveObject(O) or (O.DataStore = aStore) then
      fRests.Remove(O);
end;

procedure TvgObjectSet.DataCleared;
  Var S : TvgObjectStore;
begin
  For S in fStores do
    If assigned(S) and (S.fObjectSet = Self) then
      S.fObjectSet := nil;
  fStores.Clear;
  fRests.Clear;
  fRestLights   := nil;
  fPlacedLights := nil;
  fPlaced       := vgIdentityD;
  fPlacedValues := TvgSetPlacement.Default;
  fHasModelBounds := False;
end;

procedure TvgObjectSet.LoadFinished(aFirstLight: Integer);
  Var I : Integer;
      L : TvgLight;
begin
  fRests.Clear;
  fPlaced         := vgIdentityD;
  fPlacedValues   := TvgSetPlacement.Default;
  fHasModelBounds := False;

  fRestLights   := nil;
  fPlacedLights := nil;
  If assigned(fScene) and assigned(fScene.fLights) then
    For I := aFirstLight to fScene.fLights.Count - 1 do
    Begin
      L := fScene.fLights[I];
      Inc(fScene.fNextLightIdentity);
      L.Identity := fScene.fNextLightIdentity;
      fScene.fLights[I] := L;
      fRestLights := fRestLights + [L];
    End;
  fPlacedLights := Copy(fRestLights);

  ApplyTransform;
end;

procedure TvgObjectSet.LoaderGone;
begin
  If not assigned(fLoader) then exit;
  If fName = '' then
    fName := fLoader.Name;
  fOwnTransform.OnChange := nil;
  fOwnTransform.Assign(fLoader.fTransform);
  fOwnTransform.OnChange := OwnTransformChanged;
  fOwnPickWhole := fLoader.fPickWhole;
  fLoader := nil;
end;

procedure TvgObjectSet.OwnTransformChanged(Sender: TObject);
begin
  TransformChanged;
end;

procedure TvgObjectSet.TransformChanged;
  Var Old : TvgSetPlacement;
begin
  Old := fPlacedValues;
  ApplyTransform;
  If fChangeDepth = 0 then
    ReportTransform(Old);
end;

procedure TvgObjectSet.BeginTransformChange;
begin
  Inc(fChangeDepth);
  If fChangeDepth = 1 then
    fChangeStart := Transform.Placement;
end;

procedure TvgObjectSet.EndTransformChange;
begin
  If fChangeDepth <= 0 then exit;
  Dec(fChangeDepth);
  If fChangeDepth = 0 then
    ReportTransform(fChangeStart);
end;

procedure TvgObjectSet.ReportTransform(const aOld: TvgSetPlacement);
  Var I  : Integer;
      TM : TvgToolManager;
begin
  If aOld.Same(Transform.Placement) then exit;
  If not assigned(fScene) then exit;
  If assigned(fScene.fExtensions) then
    For I := 0 to fScene.fExtensions.Count - 1 do
      fScene.fExtensions[I].ObjectSetTransformChanged(Self, aOld);
  For TM in fScene.GetToolManagers do
    TM.ObjectSetTransformChanged(Self, aOld);
  fScene.NotifyObjectSetChanged(Self);
end;

procedure TvgObjectSet.StandOnFloor;
  Var I      : Integer;
      Other  : TvgObjectSet;
      Lo, Hi : TpvVector3D;
      Floor  : Double;
      Found  : Boolean;
      Up     : TpvVector3D;
      P      : TvgSetPlacement;
begin
  If not assigned(fScene) then exit;
  Up    := vgWorldUp;
  Floor := 0;
  Found := False;
  For I := 0 to fScene.ObjectSetCount - 1 do
  Begin
    Other := fScene.GetObjectSet(I);
    If (Other = Self) or not Other.GetBounds(Lo, Hi) then Continue;
    If not Found or (Lo.Dot(Up) < Floor) then
      Floor := Lo.Dot(Up);
    Found := True;
  End;

  P := Transform.Placement;
  P.Pivot    := pmBaseCentre;
  P.Position := P.Position + Up * (Floor - P.Position.Dot(Up));
  Transform.Placement := P;
end;

procedure TvgObjectSet.Clear;
begin
  If assigned(fScene) then
    fScene.ClearObjectSetData(Self);
end;

procedure TvgObjectSet.EnsureModelBounds;
  Var S     : TvgObjectStore;
      I     : Integer;
      Box   : TvgAABB;
      Lo, Hi: TpvVector3D;
      Valid : Boolean;
      Rest  : TvgObjectRest;
      Origin: TpvVector3D;
begin
  If fHasModelBounds then exit;
  Valid  := False;
  Origin := fScene.WorldOrigin;
  For S in fStores do
  Begin
    If not assigned(S.fObjects) then Continue;
    For I := 0 to S.fObjects.Count - 1 do
    Begin
      If S.fObjects[I].ObjIndex < 0 then Continue;
      Rest := RestOf(S.fObjects[I]);
      If assigned(Rest) then
        Rest.GrowBounds(Lo, Hi, Valid)
      else
      Begin
        // Not placed yet: its data is in model coordinates through fPlaced,
        // which is the identity for anything not placed since loading.
        Box := S.GetObjectWorldBounds(S.fObjects[I].ObjIndex);
        If not Box.Valid then Continue;
        vgGrowBoxThrough(TpvVector3D.Create(Box.Min.x, Box.Min.y, Box.Min.z) + Origin,
                         TpvVector3D.Create(Box.Max.x, Box.Max.y, Box.Max.z) + Origin,
                         fPlaced.Inverse, Lo, Hi, Valid);
      End;
    End;
  End;
  fHasModelBounds := Valid;
  If Valid then
  Begin
    fModelMin := Lo;
    fModelMax := Hi;
  End;
end;

function TvgObjectSet.GetModelBounds(out aMin, aMax: TpvVector3D): Boolean;
begin
  EnsureModelBounds;
  Result := fHasModelBounds;
  aMin := fModelMin;
  aMax := fModelMax;
end;

function TvgObjectSet.PlacedByExtension(aObject: TvgObject): Boolean;
begin
  Result := assigned(fHandled) and fHandled.ContainsKey(aObject);
end;

function TvgObjectSet.GetBounds(out aMin, aMax: TpvVector3D): Boolean;
  Var S     : TvgObjectStore;
      I     : Integer;
      Box   : TvgAABB;
      Origin: TpvVector3D;
begin
  Result := False;
  Origin := fScene.WorldOrigin;
  For S in fStores do
  Begin
    If not assigned(S.fObjects) then Continue;
    For I := 0 to S.fObjects.Count - 1 do
    Begin
      If S.fObjects[I].ObjIndex < 0 then Continue;
      Box := S.GetObjectWorldBounds(S.fObjects[I].ObjIndex);
      If not Box.Valid then Continue;
      If not Result then
      Begin
        aMin := TpvVector3D.Create(Box.Min.x, Box.Min.y, Box.Min.z);
        aMax := TpvVector3D.Create(Box.Max.x, Box.Max.y, Box.Max.z);
        Result := True;
      End
      else
      Begin
        aMin.x := Min(aMin.x, Double(Box.Min.x)); aMin.y := Min(aMin.y, Double(Box.Min.y)); aMin.z := Min(aMin.z, Double(Box.Min.z));
        aMax.x := Max(aMax.x, Double(Box.Max.x)); aMax.y := Max(aMax.y, Double(Box.Max.y)); aMax.z := Max(aMax.z, Double(Box.Max.z));
      End;
    End;
  End;
  If Result then
  Begin
    aMin := aMin + Origin;
    aMax := aMax + Origin;
  End;
end;

procedure TvgObjectSet.PlaceLights;
  Var I, J : Integer;
      L    : TvgLight;
begin
  If not assigned(fScene) or not assigned(fScene.fLights) then exit;
  For I := 0 to High(fRestLights) do
  Begin
    L := PlaceLight(fRestLights[I], fPlaced);
    If I <= High(fPlacedLights) then
      For J := 0 to fScene.fLights.Count - 1 do
        If LightSame(fScene.fLights[J], fPlacedLights[I]) then
        Begin
          fScene.fLights[J] := L;
          Break;
        End;
    If I <= High(fPlacedLights) then
      fPlacedLights[I] := L;
  End;
end;

procedure TvgObjectSet.ApplyTransform;
  Var NewM, OldM : TpvMatrix4x4D;
      Origin     : TpvVector3D;
      S          : TvgObjectStore;
      I, E       : Integer;
      Obj        : TvgObject;
      Rest       : TvgObjectRest;
      D          : TvgObjectData;
      Live       : TDictionary<TvgObject, Boolean>;
      Keys       : TArray<TvgObject>;
      Handled    : Boolean;
begin
  If fApplying then exit;
  If not assigned(fScene) then exit;
  If not (fScene.SceneState in [SS_READY, SS_LOADING]) then exit;

  EnsureModelBounds;
  NewM := Transform.Matrix(fModelMin, fModelMax, fHasModelBounds);

  // Nothing to move: never placed and still not, or no change at all.
  If vgMatrixSame(NewM, fPlaced) then
  Begin
    fPlacedValues := Transform.Placement;
    exit;
  End;

  fApplying  := True;
  fHandled   := TDictionary<TvgObject, Boolean>.Create;
  Origin := fScene.WorldOrigin;
  Live   := TDictionary<TvgObject, Boolean>.Create;
  fScene.BeginUpdate;
  Try
    For S in fStores do
    Begin
      If not assigned(S.fObjects) then Continue;
      For I := 0 to S.fObjects.Count - 1 do
      Begin
        Obj := S.fObjects[I];
        If not assigned(Obj) or (Obj.ObjIndex < 0) then Continue;
        Live.AddOrSetValue(Obj, True);

        Handled := False;
        If assigned(fScene.fExtensions) then
          For E := 0 to fScene.fExtensions.Count - 1 do
            If fScene.fExtensions[E].PlaceSetObject(Self, Obj, NewM) then
            Begin
              Handled := True;
              Break;
            End;
        If Handled then
        Begin
          fHandled.AddOrSetValue(Obj, True);
          Continue;
        End;

        // Rest geometry: taken through where the data is placed now, when
        // there is none or the object has been edited since.
        Rest := RestOf(Obj);
        If not assigned(Rest) then
        Begin
          Rest := TvgObjectRest.Create;
          fRests.Add(Obj, Rest);
          Rest.Capture(S, Obj.ObjIndex, Origin, fPlaced);
        End
        else
        If not Rest.Matches(S, Obj.ObjIndex, Origin, fPlaced) then
        Begin
          Rest.Capture(S, Obj.ObjIndex, Origin, fPlaced);
        End;

        If Rest.Bake(S, Obj.ObjIndex, Origin, NewM, D) then
          Obj.SetData(D);
      End;
    End;

    // Objects gone since: their rest geometry too.
    Keys := fRests.Keys.ToArray;
    For Obj in Keys do
      If not Live.ContainsKey(Obj) then
        fRests.Remove(Obj);

    OldM          := fPlaced;
    fPlaced       := NewM;
    fPlacedValues := Transform.Placement;
    PlaceLights;
    // Their markers follow, step by step through a drag.
    If fScene.LightsON then
      fScene.UpdateMarkers;

    // The model bounds stay as loaded, edits or not: the pivot is a point
    // of them, and moving it would make the whole set jump the next time
    // it is placed.

    If assigned(fScene.fExtensions) then
      For E := 0 to fScene.fExtensions.Count - 1 do
        fScene.fExtensions[E].ObjectSetPlaced(Self, OldM, NewM);

    fScene.NotifyDataChanged(nil);
  Finally
    fScene.EndUpdate;
    Live.Free;
    FreeAndNil(fHandled);
    fApplying := False;
  End;
end;


Procedure TvgScene.AddExtension(aExtension: TvgSceneExtension);
begin
  If not assigned(aExtension) or not assigned(fExtensions) then exit;
  If fExtensions.IndexOf(aExtension) >= 0 then exit;
  aExtension.fScene := Self;
  fExtensions.Add(aExtension);
end;

Function TvgScene.FindExtension(aClass: TClass): TvgSceneExtension;
  Var I : Integer;
begin
  Result := nil;
  If not assigned(fExtensions) then exit;
  For I := 0 to fExtensions.Count - 1 do
    If fExtensions[I] is aClass then
      Exit(fExtensions[I]);
end;

Function TvgScene.ExtensionCount: Integer;
begin
  If assigned(fExtensions) then
    Result := fExtensions.Count
  else
    Result := 0;
end;

Function TvgScene.GetExtension(Index: Integer): TvgSceneExtension;
begin
  If (Index >= 0) and (Index < ExtensionCount) then
    Result := fExtensions[Index]
  else
    Result := nil;
end;

Procedure TvgScene.MoveExtensionsTo(aTarget: TvgScene);
  Var I : Integer;
begin
  If not assigned(fExtensions) or not assigned(aTarget) or (aTarget = Self) then exit;
  For I := 0 to fExtensions.Count - 1 do
    fExtensions[I].MoveTo(aTarget);
  If assigned(fPlayer) then
     fPlayer.MoveTo(aTarget.Player);
end;

Procedure TvgScene.NotifyEnvironmentChanged(aRenderer: TvgBaseRenderEngine);
  Var I : Integer;
begin
  If not assigned(fExtensions) or (csDestroying in ComponentState) then exit;
  For I := 0 to fExtensions.Count - 1 do
    fExtensions[I].EnvironmentChanged(aRenderer);
end;

Procedure TvgScene.RegisterStoreObjects(aDataStore: TvgObjectStore);
  Var I : Integer;
begin
  If not assigned(aDataStore.fObjects) then exit;
  For I := 0 to aDataStore.fObjects.Count - 1 do
    RegisterObject(aDataStore.fObjects.Items[I]);
end;

Procedure TvgScene.UnregisterStoreObjects(aDataStore: TvgObjectStore);
  Var I : Integer;
begin
  If not assigned(aDataStore.fObjects) then exit;
  For I := 0 to aDataStore.fObjects.Count - 1 do
    UnregisterObject(aDataStore.fObjects.Items[I]);
end;

Function TvgScene.IsLiveObject(aObject: Pointer): Boolean;
begin
  Result := assigned(aObject) and assigned(fLiveObjects) and
            fLiveObjects.ContainsKey(aObject);
end;

Procedure TvgScene.ForgetEditStore(aDataStore: TvgObjectStore);
  Var K : TvgEditLayerKind;
begin
  For K := Low(TvgEditLayerKind) to High(TvgEditLayerKind) do
    If fEditStores[K] = aDataStore then
      fEditStores[K] := nil;

  If fPreviewStore = aDataStore then
  Begin
    fPreviewStore := nil;
    fPreviewObj   := nil;
  End;

  If fMarkerStore = aDataStore then
    fMarkerStore := nil;
end;

Function TvgScene.EnsurePreview: Boolean;
begin
  Result := False;
  If csDestroying in ComponentState then exit;

  If not assigned(fPreviewStore) then
  Begin
    If not (fSceneState in [SS_READY, SS_LOADING]) then exit;

    fPreviewStore := TvgObjectStore.Create(nil);   // the scene owns it once added
    fPreviewStore.SetupVertexAttributes([vdtPosition, vdtColor]);
    fPreviewStore.SetIndexType(itUInt32);
    fPreviewStore.Topology     := LINE_LIST;
    fPreviewStore.BaseVertName := fEditShaderPrefix + 'Preview';
    fPreviewStore.BaseFragName := fEditShaderPrefix + 'Preview';
    fPreviewStore.LineWidth    := fEditLineWidth;
    fPreviewStore.DefaultColor := fEditPreviewColor;
    fPreviewStore.InDataBounds := False;
    fPreviewStore.DepthTest    := False;    // over what it outlines

    If not AddDataStoreLive(fPreviewStore) then
    Begin
      FreeAndNil(fPreviewStore);
      exit;
    End;
  End;

  // One object, refilled in place, so a rubber band redrawn on every mouse
  // move leaves no tombstones behind.
  If not assigned(fPreviewObj) then
    fPreviewObj := fPreviewStore.AddObject(False);

  Result := True;
end;

Procedure TvgScene.ShowPreview(const aPoints: array of TpvVector3D; aClosed: Boolean);
begin
  If Length(aPoints) < 2 then
  Begin
    ClearPreview;
    exit;
  End;
  If aClosed and (Length(aPoints) < 3) then
    aClosed := False;

  If not EnsurePreview then exit;
  fPreviewStore.RefillPolyline(fPreviewObj, aPoints, aClosed);
end;

Procedure TvgScene.ShowPreviewSegments(const aSegments: array of TpvVector3D);
begin
  If Length(aSegments) < 2 then
  Begin
    ClearPreview;
    exit;
  End;

  If not EnsurePreview then exit;
  fPreviewStore.RefillSegments(fPreviewObj, aSegments);
end;

Procedure TvgScene.ShowPreviewSegments(const aSegments: array of TpvVector3D;
                                       const aColors: array of TpvVector4);
begin
  If Length(aSegments) < 2 then
  Begin
    ClearPreview;
    exit;
  End;

  If not EnsurePreview then exit;
  fPreviewStore.RefillColoredSegments(fPreviewObj, aSegments, aColors);
end;

Procedure TvgScene.ClearPreview;
begin
  If csDestroying in ComponentState then exit;
  If not (assigned(fPreviewStore) and assigned(fPreviewObj)) then exit;
  If fPreviewObj.VertexCount = 0 then exit;

  fPreviewObj.Reset;
  NotifyDataChanged(fPreviewStore);
end;

{ --- Light and camera markers --------------------------------------------- }

type
  TvgMarkerFrame = record
    O, F, R, U : TpvVector3D;   // origin; forward, right, up (unit)
  end;

  // One marker: its segments (pairs of points) and colour.
  TvgMarkerShape = record
    Segs  : TArray<TpvVector3D>;
    Color : TpvVector4;
  end;

const
  VG_MARKER_MAX_CONE : Double = 1.3962634015954636;   // 80 degrees: wider draws no cone

// aValue held to aLo..aHi, in Double whatever the arguments' types.
function vgMarkerClamp(aValue, aLo, aHi: Double): Double;
begin
  If aValue < aLo then
    Result := aLo
  else if aValue > aHi then
    Result := aHi
  else
    Result := aValue;
end;

function vgMarkerFrame(const aOrigin, aForward, aUpHint: TpvVector3D): TvgMarkerFrame;
  Var Ref : TpvVector3D;
begin
  Result.O := aOrigin;
  If aForward.Length > 1e-12 then
    Result.F := aForward.Normalize
  else
    Result.F := vgWorldForward;

  // Any up that is not along the forward direction will do.
  Ref := aUpHint;
  If (Ref.Length <= 1e-12) or (Abs(Result.F.Dot(Ref.Normalize)) > 0.99) then
    Ref := vgWorldUp;
  If Abs(Result.F.Dot(Ref)) > 0.99 then
    Ref := vgWorldForward;
  If Abs(Result.F.Dot(Ref)) > 0.99 then
    Ref := vgWorldRight;

  Result.R := Result.F.Cross(Ref).Normalize;
  Result.U := Result.R.Cross(Result.F).Normalize;
end;

// The point aX right, aY up and aZ forward of the frame's origin.
function vgMarkerAt(const aFrame: TvgMarkerFrame; aX, aY, aZ: Double): TpvVector3D;
begin
  Result := aFrame.O + aFrame.R * aX + aFrame.U * aY + aFrame.F * aZ;
end;

procedure vgMarkerSeg(aList: TList<TpvVector3D>; const A, B: TpvVector3D);
begin
  aList.Add(A);
  aList.Add(B);
end;

// The twelve edges of a box about aZ forward of the frame's origin, aHX
// right, aHY up and aHZ forward each way.
procedure vgMarkerBox(aList: TList<TpvVector3D>; const aFrame: TvgMarkerFrame;
                      aZ, aHX, aHY, aHZ: Double);
  Var C   : array[0..7] of TpvVector3D;
      I   : Integer;
begin
  For I := 0 to 7 do
    C[I] := vgMarkerAt(aFrame,
                       IfThen(I and 1 <> 0, aHX, -aHX),
                       IfThen(I and 2 <> 0, aHY, -aHY),
                       aZ + IfThen(I and 4 <> 0, aHZ, -aHZ));
  // Along X, along Y, along Z.
  For I := 0 to 7 do
  Begin
    If I and 1 = 0 then vgMarkerSeg(aList, C[I], C[I or 1]);
    If I and 2 = 0 then vgMarkerSeg(aList, C[I], C[I or 2]);
    If I and 4 = 0 then vgMarkerSeg(aList, C[I], C[I or 4]);
  End;
end;

// A circle of aRadius about aZ forward of the frame's origin, facing it.
procedure vgMarkerCircle(aList: TList<TpvVector3D>; const aFrame: TvgMarkerFrame;
                         aZ, aRadius: Double; aSides: Integer);
  Var I    : Integer;
      A, B : Double;
begin
  For I := 0 to aSides - 1 do
  Begin
    A := 2 * Pi * I / aSides;
    B := 2 * Pi * (I + 1) / aSides;
    vgMarkerSeg(aList, vgMarkerAt(aFrame, aRadius * Cos(A), aRadius * Sin(A), aZ),
                       vgMarkerAt(aFrame, aRadius * Cos(B), aRadius * Sin(B), aZ));
  End;
end;

// An arrow from the frame's origin aLength forward.
procedure vgMarkerArrow(aList: TList<TpvVector3D>; const aFrame: TvgMarkerFrame;
                        aX, aY, aLength, aHead: Double);
  Var Tip : TpvVector3D;
begin
  Tip := vgMarkerAt(aFrame, aX, aY, aLength);
  vgMarkerSeg(aList, vgMarkerAt(aFrame, aX, aY, 0), Tip);
  vgMarkerSeg(aList, Tip, vgMarkerAt(aFrame, aX + aHead, aY, aLength - aHead));
  vgMarkerSeg(aList, Tip, vgMarkerAt(aFrame, aX - aHead, aY, aLength - aHead));
  vgMarkerSeg(aList, Tip, vgMarkerAt(aFrame, aX, aY + aHead, aLength - aHead));
  vgMarkerSeg(aList, Tip, vgMarkerAt(aFrame, aX, aY - aHead, aLength - aHead));
end;

{ A light's shape, aSize across or so, at aWhere. }
procedure vgLightMarker(aList: TList<TpvVector3D>; const aLight: TvgLight;
                        const aWhere: TpvVector3D; aSize: Double);
  Var Fr    : TvgMarkerFrame;
      L, A  : Double;
      I     : Integer;
begin
  Fr := vgMarkerFrame(aWhere, aLight.Direction, vgWorldUp);
  Case aLight.LightType of
    ltPoint:
      Begin
        // A small box shining every way: a ray out of each face.
        vgMarkerBox(aList, Fr, 0, 0.2 * aSize, 0.2 * aSize, 0.2 * aSize);
        vgMarkerSeg(aList, vgMarkerAt(Fr,  0.2 * aSize, 0, 0), vgMarkerAt(Fr,  0.6 * aSize, 0, 0));
        vgMarkerSeg(aList, vgMarkerAt(Fr, -0.2 * aSize, 0, 0), vgMarkerAt(Fr, -0.6 * aSize, 0, 0));
        vgMarkerSeg(aList, vgMarkerAt(Fr, 0,  0.2 * aSize, 0), vgMarkerAt(Fr, 0,  0.6 * aSize, 0));
        vgMarkerSeg(aList, vgMarkerAt(Fr, 0, -0.2 * aSize, 0), vgMarkerAt(Fr, 0, -0.6 * aSize, 0));
        vgMarkerSeg(aList, vgMarkerAt(Fr, 0, 0,  0.2 * aSize), vgMarkerAt(Fr, 0, 0,  0.6 * aSize));
        vgMarkerSeg(aList, vgMarkerAt(Fr, 0, 0, -0.2 * aSize), vgMarkerAt(Fr, 0, 0, -0.6 * aSize));
      End;

    ltSpot:
      Begin
        // A small box with its cone, out to the outer angle, and the inner
        // angle's circle inside it.
        vgMarkerBox(aList, Fr, -0.15 * aSize, 0.15 * aSize, 0.15 * aSize, 0.15 * aSize);
        L := 1.2 * aSize;
        A := L * Tan(vgMarkerClamp(aLight.OuterConeAngle, 0.02, VG_MARKER_MAX_CONE));
        For I := 0 to 3 do
          vgMarkerSeg(aList, Fr.O, vgMarkerAt(Fr, A * Cos(I * Pi / 2), A * Sin(I * Pi / 2), L));
        vgMarkerCircle(aList, Fr, L, A, 24);
        If (aLight.InnerConeAngle > 0) and (aLight.InnerConeAngle < aLight.OuterConeAngle) then
          vgMarkerCircle(aList, Fr, L, L * Tan(vgMarkerClamp(aLight.InnerConeAngle, 0, VG_MARKER_MAX_CONE)), 16);
      End;

    ltDirectional:
      Begin
        // A flat panel with parallel rays the way the light goes.
        vgMarkerBox(aList, Fr, 0, 0.4 * aSize, 0.4 * aSize, 0.03 * aSize);
        vgMarkerArrow(aList, Fr, 0, 0, 1.2 * aSize, 0.15 * aSize);
        vgMarkerArrow(aList, Fr,  0.25 * aSize,  0.25 * aSize, 0.8 * aSize, 0.1 * aSize);
        vgMarkerArrow(aList, Fr, -0.25 * aSize,  0.25 * aSize, 0.8 * aSize, 0.1 * aSize);
        vgMarkerArrow(aList, Fr,  0.25 * aSize, -0.25 * aSize, 0.8 * aSize, 0.1 * aSize);
        vgMarkerArrow(aList, Fr, -0.25 * aSize, -0.25 * aSize, 0.8 * aSize, 0.1 * aSize);
      End;
  else
    vgMarkerBox(aList, Fr, 0, 0.25 * aSize, 0.25 * aSize, 0.25 * aSize);
  End;
end;

{ A camera's shape: a box behind its eye, a lens opening the way it looks
  (straight for an orthographic camera), and a fin on top for up. }
procedure vgCameraMarker(aList: TList<TpvVector3D>; aCamera: TvgCamera; aSize: Double);
  Var Fr        : TvgMarkerFrame;
      L, H0, H, W, Asp : Double;
      I         : Integer;
      Near, Far : array[0..3] of TpvVector3D;
begin
  Fr := vgMarkerFrame(aCamera.Position, aCamera.Target - aCamera.Position, aCamera.UpVector);

  // The body, behind the eye.
  vgMarkerBox(aList, Fr, -0.35 * aSize, 0.2 * aSize, 0.25 * aSize, 0.35 * aSize);

  // The lens: from a small square at the eye out by L.
  Asp := aCamera.AspectRatio;
  If not (Asp > 0) then Asp := 4 / 3;     // NaN too
  Asp := vgMarkerClamp(Asp, 0.25, 4);
  L  := 0.6 * aSize;
  H0 := 0.12 * aSize;
  If aCamera.ProjectionType = ptOrthographic then
    H := H0
  else
    H := H0 + L * Tan(vgMarkerClamp(aCamera.FieldOfView, 1, 150) * (Pi / 360));   // half the angle, in radians
  W := H * Asp;
  For I := 0 to 3 do
  Begin
    Near[I] := vgMarkerAt(Fr, IfThen(I in [0, 3], -H0 * Asp, H0 * Asp), IfThen(I < 2, -H0, H0), 0);
    Far[I]  := vgMarkerAt(Fr, IfThen(I in [0, 3], -W, W),             IfThen(I < 2, -H, H),   L);
  End;
  For I := 0 to 3 do
  Begin
    vgMarkerSeg(aList, Near[I], Near[(I + 1) mod 4]);
    vgMarkerSeg(aList, Far[I],  Far[(I + 1) mod 4]);
    vgMarkerSeg(aList, Near[I], Far[I]);
  End;

  // The fin on top: up.
  vgMarkerSeg(aList, vgMarkerAt(Fr, -0.12 * aSize, 0.25 * aSize, -0.35 * aSize),
                     vgMarkerAt(Fr,  0,            0.45 * aSize, -0.35 * aSize));
  vgMarkerSeg(aList, vgMarkerAt(Fr,  0,            0.45 * aSize, -0.35 * aSize),
                     vgMarkerAt(Fr,  0.12 * aSize, 0.25 * aSize, -0.35 * aSize));
end;

// A light's colour at full strength, so a dim light still shows.
function vgLightMarkerColor(const aLight: TvgLight): TpvVector4;
  Var M : Double;
begin
  M := aLight.Color.x;
  If aLight.Color.y > M then M := aLight.Color.y;
  If aLight.Color.z > M then M := aLight.Color.z;
  If (aLight.LightType = ltNone) or not (M > 1e-6) then
    Exit(TpvVector4.Create(0.8, 0.8, 0.8, 1));
  Result := TpvVector4.Create(vgMarkerClamp(aLight.Color.x / M, 0, 1),
                              vgMarkerClamp(aLight.Color.y / M, 0, 1),
                              vgMarkerClamp(aLight.Color.z / M, 0, 1), 1);
end;

procedure TvgScene.Loaded;
begin
  inherited;
  UpdateMarkers;
end;

procedure TvgScene.SetLightsON(const Value: Boolean);
begin
  If fLightsON = Value then exit;
  fLightsON := Value;
  UpdateMarkers;
end;

procedure TvgScene.SetCamerasON(const Value: Boolean);
begin
  If fCamerasON = Value then exit;
  fCamerasON := Value;
  UpdateMarkers;
end;

procedure TvgScene.SetMarkerSize(const Value: Single);
begin
  If (Value <= 0) or (fMarkerSize = Value) then exit;
  fMarkerSize := Value;
  UpdateMarkers;
end;

function TvgScene.MarkerSizeStored: Boolean;
begin
  // Against a Single: 0.03 as a literal is Extended, and never equal.
  Result := fMarkerSize <> VG_MARKER_SIZE_DEFAULT;
end;

procedure TvgScene.SetCameraMarkerColor(const Value: TpvVector4);
begin
  fCameraMarkerColor := Value;
  UpdateMarkers;
end;

Procedure TvgScene.UpdateMarkers;
  Var Markers  : TList<TvgMarkerShape>;
      Segs     : TList<TpvVector3D>;
      M        : TvgMarkerShape;
      I        : Integer;
      Lt       : TvgLight;
      Cam      : TvgCamera;
      Active   : TvgCamera;
      Lo, Hi   : TpvVector3D;
      HaveData : Boolean;
      Box      : TvgAABB;
      Centre   : TpvVector3D;
      Diag     : Double;
      Size     : Double;
      Where    : TpvVector3D;
      Obj      : TvgObject;
      None     : TArray<TpvVector3D>;

  procedure Grow(const P: TpvVector3D);
  begin
    Box.GrowPoint(P.x, P.y, P.z);
  end;

begin
  If fUpdatingMarkers then exit;
  If (csDestroying in ComponentState) or (csLoading in ComponentState) then exit;
  If TThread.CurrentThread.ThreadID <> MainThreadID then exit;

  If not (fLightsON or fCamerasON) then
  Begin
    // Off: nothing left in the scene.
    If assigned(fMarkerStore) and assigned(fSceneData) and
       (fSceneData.IndexOf(fMarkerStore) >= 0) then
    Begin
      fUpdatingMarkers := True;
      try
        RemoveDataStore(fMarkerStore);    // ForgetEditStore clears the field
      finally
        fUpdatingMarkers := False;
      end;
    End;
    fMarkerStore := nil;
    exit;
  End;

  // A load puts them back when it ends (NotifySceneReady).
  If fSceneState <> SS_READY then exit;

  fUpdatingMarkers := True;
  Markers := TList<TvgMarkerShape>.Create;
  Segs    := TList<TpvVector3D>.Create;
  BeginUpdate;
  try
    // How big to draw them: from the data, with the markers themselves for
    // a scene that has none, or whose lights stand well away from it.
    Box.Reset;
    HaveData := GetDataBounds(Lo, Hi);
    If HaveData then
    Begin
      Grow(Lo);
      Grow(Hi);
    End;
    Active := nil;
    If assigned(fCameras) then
      Active := fCameras.GetActiveCamera;
    If fLightsON and assigned(fLights) then
      For I := 0 to fLights.Count - 1 do
        If fLights[I].LightType <> ltDirectional then
          Grow(fLights[I].Position);
    If fCamerasON and assigned(fCameras) then
      For I := 0 to fCameras.Count - 1 do
      Begin
        Cam := fCameras[I].Camera;
        If assigned(Cam) and (Cam <> Active) then
          Grow(Cam.Position);
      End;
    Diag := 0;
    If Box.Valid then
      Diag := 2 * Box.Radius;
    If not (Diag > 1e-9) then
      Diag := 1;
    Size := fMarkerSize * Diag;
    If HaveData then
      Centre := (Lo + Hi) * 0.5
    else if Box.Valid then
      Centre := TpvVector3D.Create(Box.Centre.x, Box.Centre.y, Box.Centre.z)
    else
      Centre := TpvVector3D.Create(0, 0, 0);

    If fLightsON and assigned(fLights) then
      For I := 0 to fLights.Count - 1 do
      Begin
        Lt    := fLights[I];
        Where := Lt.Position;
        // A directional light has a direction and no place.  One with no
        // position stands off the data on the side the light comes from.
        If (Lt.LightType = ltDirectional) and (Where.Length = 0) then
        Begin
          If Lt.Direction.Length > 1e-12 then
            Where := Centre - Lt.Direction.Normalize * (0.5 * Diag + 2 * Size)
          else
            Where := Centre;
        End;
        Segs.Clear;
        vgLightMarker(Segs, Lt, Where, Size);
        M.Segs  := Segs.ToArray;
        M.Color := vgLightMarkerColor(Lt);
        Markers.Add(M);
      End;

    If fCamerasON and assigned(fCameras) then
      For I := 0 to fCameras.Count - 1 do
      Begin
        Cam := fCameras[I].Camera;
        // Not the one the scene is seen through: it would sit on the eye.
        If not assigned(Cam) or (Cam = Active) then Continue;
        Segs.Clear;
        vgCameraMarker(Segs, Cam, Size);
        M.Segs  := Segs.ToArray;
        M.Color := fCameraMarkerColor;
        Markers.Add(M);
      End;

    If not assigned(fMarkerStore) then
    Begin
      If Markers.Count = 0 then exit;

      fMarkerStore := TvgObjectStore.Create(nil);   // the scene owns it once added
      fMarkerStore.SetupVertexAttributes([vdtPosition, vdtColor]);
      fMarkerStore.SetIndexType(itUInt32);
      fMarkerStore.Topology     := LINE_LIST;
      fMarkerStore.BaseVertName := fEditShaderPrefix + 'Preview';
      fMarkerStore.BaseFragName := fEditShaderPrefix + 'Preview';
      fMarkerStore.LineWidth    := fEditLineWidth;
      fMarkerStore.InDataBounds := False;     // not data: out of ZoomAll
      fMarkerStore.CastShadows  := False;
      If not AddDataStoreLive(fMarkerStore) then
      Begin
        FreeAndNil(fMarkerStore);
        exit;
      End;
    End;

    // One object per marker, refilled in place; any left over emptied.
    For I := 0 to Markers.Count - 1 do
    Begin
      If I < fMarkerStore.GetObjectCount then
        Obj := fMarkerStore.GetObjectItem(I)
      else
        Obj := fMarkerStore.AddObject(False);
      Obj.Selectable := False;
      fMarkerStore.RefillSegments(Obj, Markers[I].Segs, Markers[I].Color);
    End;
    None := nil;
    For I := Markers.Count to fMarkerStore.GetObjectCount - 1 do
    Begin
      Obj := fMarkerStore.GetObjectItem(I);
      If Obj.VertexCount > 0 then
        fMarkerStore.RefillSegments(Obj, None);
    End;
  finally
    EndUpdate;
    Segs.Free;
    Markers.Free;
    fUpdatingMarkers := False;
  end;
end;

Function TvgScene.GetEditStore(aKind: TvgEditLayerKind): TvgObjectStore;
  Const
    NAMES : array[TvgEditLayerKind] of String = ('Points', 'Lines', 'Triangles');
    TOPOS : array[TvgEditLayerKind] of TvgPrimitiveTopology = (POINT_LIST, LINE_LIST, TRIANGLE_LIST);
begin
  Result := fEditStores[aKind];
  If assigned(Result) then exit;

  If not (fSceneState in [SS_READY, SS_LOADING]) then exit;

  Result := TvgObjectStore.Create(nil);   // the scene owns it once added
  Result.SetupVertexAttributes([vdtPosition, vdtColor]);
  Result.SetupInstanceAttributes([idtObjID]);
  If aKind <> elkPoints then
    Result.SetIndexType(itUInt32)
  else
    Result.SetIndexType(itNONE);
  Result.Topology     := TOPOS[aKind];
  Result.BaseVertName := fEditShaderPrefix + NAMES[aKind];
  Result.BaseFragName := fEditShaderPrefix + NAMES[aKind];
  Result.LineWidth    := fEditLineWidth;
  Result.PointSize    := fEditPointSize;
  Result.DefaultColor := fEditColor;

  If not AddDataStoreLive(Result) then
  Begin
    Result.Free;
    Result := nil;
    exit;
  End;

  fEditStores[aKind] := Result;
end;

procedure TvgScene.BuildGraphicPipelinesForRenderer(aRenderer: TvgBaseRenderEngine);
var
  J, K  : Integer;
  SP    : TvgSubPass;
  ObjStr: TvgObjectStore;
begin
  if not assigned(aRenderer) then exit;
  if not assigned(aRenderer.RenderPass) then exit;
  if aRenderer.RenderPass.SubPasses.Count = 0 then exit;
  if not assigned(fSceneData) or (fSceneData.Count = 0) then exit;

  for J := 0 to aRenderer.RenderPass.SubPasses.Count - 1 do
  begin
    SP := aRenderer.RenderPass.SubPasses.Items[J];
    if not assigned(SP) then continue;

    for K := 0 to fSceneData.Count - 1 do
    begin
      ObjStr := fSceneData.Items[K];
      if assigned(ObjStr) then
      begin
        ObjStr.BuildAGraphicPipeline(aRenderer, SP);
        // Note: do NOT activate here � ActivateGraphicPipeLines does that
        // Note: do NOT set ObjStr.Active := True here � it may already be active
        //       for another renderer and its SetEnabled would re-run UpdateGraphicPipelines
      end;
    end;
  end;
end;

procedure TvgScene.ClearGraphicPipelines(aRenderer: TvgBaseRenderEngine;  aSubPass: TvgSubpass);
  Var I:Integer;
    // OS:TvgObjectStore;
begin
  CustomAssert(assigned(aRenderer),'Renderer NOT assigned',self);
  CustomAssert(assigned(aSubPass),'SubPass NOT assigned',self);

  If self.fSceneData.Count=0 then exit;

  For I:=0 to  fSceneData.count-1 do
    fSceneData.items[I].FreeGraphicPipeline(aRenderer ,aSubPass);

end;

Function TvgScene.Load_Begin: Boolean;
begin
  // Loading one object set: only that set is cleared.
  If assigned(fLoadingSet) then
  Begin
    Result := False;
    If not (fSceneState = SS_READY) then exit;
    SetActiveState(False);
    ClearObjectSetData(fLoadingSet);
    fLoadingSetLights := fLights.Count;
    fSceneState := SS_LOADING;
    Result := True;
    exit;
  End;

  // Its ClearScene is the start of a load: the extensions hear SceneReady
  // from Load_End instead.
  fLoadBeginning := True;
  try
    Result := inherited;
  finally
    fLoadBeginning := False;
  end;
end;

procedure TvgScene.Load_End;
  Var LoadedSet : TvgObjectSet;
begin
  // A set is placed before its pipelines are built, so its data goes up
  // to the GPU once, already placed.
  LoadedSet := nil;
  If assigned(fLoadingSet) and (fSceneState = SS_LOADING) then
  Begin
    LoadedSet := fLoadingSet;
    LoadedSet.LoadFinished(fLoadingSetLights);
  End;

  inherited;

  If fZoomAllOnLoad then
  Begin
    fZoomPending := True;
    RunPendingZoom;
  End;

  If assigned(LoadedSet) then
    NotifyObjectSetChanged(LoadedSet)
  else
    NotifySceneReady;
end;

procedure TvgScene.SetCameras(const Value: TvgCameraManager);
begin
  If assigned(Value) and (Value <> fCameras) then
    fCameras.Assign(Value);
end;

function TvgScene.GetDefaultCamera: String;
begin
  Result := '';
  If assigned(fCameras) then
    Result := fCameras.ActiveName;
end;

procedure TvgScene.SetDefaultCamera(const Value: String);
begin
  If not assigned(fCameras) then exit;
  If not assigned(fCameras.FindItem(Value)) then exit;   // not a camera of ours
  fCameras.ActiveName := Value;
  CamerasChanged(fCameras);
end;

function TvgScene.HasSavedCameras: Boolean;
  Var I : Integer;
begin
  Result := False;
  If not assigned(fCameras) then exit;
  For I := 0 to fCameras.Count - 1 do
    If fCameras[I].SaveWithForm then
      Exit(True);
end;

procedure TvgScene.DefineProperties(Filer: TFiler);
begin
  inherited DefineProperties(Filer);
  Filer.DefineProperty('CameraList', ReadCameraList, WriteCameraList, HasSavedCameras);
end;

procedure TvgScene.ReadCameraList(Reader: TReader);
  Var Active : TvgCamera;
begin
  Reader.ReadValue;                 // vaCollection
  Reader.ReadCollection(fCameras);  // replaces what is there
  Active := fCameras.GetActiveCamera;   // Assigned() needs a variable
  If (fCameras.Count > 0) and not assigned(Active) then
    fCameras.AddBaseCamera('Default');   // makes the first one active
end;

procedure TvgScene.WriteCameraList(Writer: TWriter);
  Var Saved  : TvgCameraManager;
      Item   : TvgCameraItem;
      Active : TvgCamera;
      I      : Integer;
begin
  // A copy holding only the cameras to keep: a collection writes all its
  // items.
  Saved := TvgCameraManager.Create(nil);
  try
    Active := fCameras.GetActiveCamera;
    For I := 0 to fCameras.Count - 1 do
      If fCameras[I].SaveWithForm then
      Begin
        Item := Saved.Add;
        Item.Assign(fCameras[I]);
        If fCameras[I].Camera = Active then
          Item.IsDefault := True;
      End;
    Writer.WriteCollection(Saved);
  finally
    Saved.Free;
  end;
end;

procedure TvgScene.CamerasChanged(Sender: TObject);
  Var I  : Integer;
      RE : TvgBaseRenderEngine;
begin
  If (csLoading in ComponentState) or (csDestroying in ComponentState) then exit;
  // A loader may add cameras off the main thread; the window repaints on
  // its next frame then.
  If TThread.CurrentThread.ThreadID <> MainThreadID then exit;
  // A camera added, edited or made the default (the one drawn with is
  // the one not marked).
  UpdateMarkers;
  If not assigned(fRendererList) then exit;
  For I := 0 to fRendererList.Count - 1 do
  Begin
    RE := fRendererList.Items[I];
    If not assigned(RE) then Continue;
    RE.FlagRebuildALLFrames;
    If RE.Active and (fUpdateDepth = 0) then
      RE.TriggerWindowRepaint;
  End;
end;

Function TvgScene.EnsureCamera: TvgCamera;
begin
  Result := nil;
  If not assigned(fCameras) then exit;
  fCameras.AddBaseCamera('Default');     //adds one only when there is none
  Result := fCameras.GetActiveCamera;
end;

Function TvgScene.ViewingRenderer: TvgBaseRenderEngine;
  Var I  : Integer;
      RE : TvgBaseRenderEngine;
begin
  Result := nil;
  If not assigned(fRendererList) then exit;
  For I := 0 to fRendererList.Count - 1 do
  Begin
    RE := fRendererList.Items[I];
    If assigned(RE) and assigned(RE.Linker) and
       assigned(RE.Linker.SwapChain) and
       assigned(RE.Linker.SwapChain.VulkanSwapChain) then
      Exit(RE);
  End;
end;

Function TvgScene.ZoomAll(aMargin: Double): Boolean;
  Var Cam       : TvgCamera;
      RE        : TvgBaseRenderEngine;
      BMin,BMax : TpvVector3D;
      Target    : IvgGlobalDataTarget;
begin
  Result := False;
  RE := ViewingRenderer;
  If not assigned(RE) then exit;
  //GetViewportAspect is protected on the engine, public on its interface
  If not Supports(RE, IvgGlobalDataTarget, Target) then exit;
  If not GetDataBounds(BMin, BMax) then exit;
  Cam := EnsureCamera;
  If not assigned(Cam) then exit;
  Result := Cam.ZoomAll(BMin, BMax, Target.GetViewportAspect, aMargin);
end;

Function TvgScene.RunPendingZoom: Boolean;
  Var I  : Integer;
      RE : TvgBaseRenderEngine;
begin
  Result := False;
  If not fZoomPending then exit;
  RE := ViewingRenderer;
  If not assigned(RE) then exit;   //still pending

  //no data (an empty file, or cleared) is nothing to frame: done either way
  fZoomPending := False;
  Result := ZoomAll;
  If not Result then exit;

  //the frames already recorded used the old view
  If assigned(fRendererList) then
    For I := 0 to fRendererList.Count - 1 do
    Begin
      RE := fRendererList.Items[I];
      If assigned(RE) and RE.Active then
      Begin
        RE.FlagRebuildALLFrames;
        RE.TriggerWindowRepaint;
      End;
    End;
end;

Procedure TvgScene.ClearObjectSetData(aSet: TvgObjectSet);
  Var Stores : TArray<TvgObjectStore>;
      S      : TvgObjectStore;
      I, J   : Integer;
begin
  If not assigned(aSet) then exit;

  Stores := aSet.fStores.ToArray;
  For S in Stores do
    RemoveDataStore(S);       // leaves the set on the way out

  // Its lights, as placed.
  If assigned(fLights) then
    For I := 0 to High(aSet.fPlacedLights) do
      For J := fLights.Count - 1 downto 0 do
        If LightSame(fLights[J], aSet.fPlacedLights[I]) then
        Begin
          fLights.Delete(J);
          Break;
        End;

  aSet.DataCleared;
  NotifyDataChanged(nil);
end;

Procedure TvgScene.NotifyObjectSetChanged(aSet: TvgObjectSet);
begin
  // Loaded, cleared or moved: its lights with it.
  UpdateMarkers;
  If assigned(fOnObjectSetChanged) then
    fOnObjectSetChanged(Self, aSet);
end;

Function TvgScene.ObjectSetFor(aLoader: TvgSceneLoaderStorer): TvgObjectSet;
begin
  Result := FindObjectSet(aLoader);
  If assigned(Result) or not assigned(aLoader) then exit;
  Result := TvgObjectSet.Create(Self, aLoader, aLoader.Name);
  fObjectSets.Add(Result);
end;

Function TvgScene.FindObjectSet(aLoader: TvgSceneLoaderStorer): TvgObjectSet;
  Var I : Integer;
begin
  Result := nil;
  If not assigned(aLoader) or not assigned(fObjectSets) then exit;
  For I := 0 to fObjectSets.Count - 1 do
    If fObjectSets[I].fLoader = aLoader then
      Exit(fObjectSets[I]);
end;

Function TvgScene.FindObjectSet(const aName: String): TvgObjectSet;
  Var I : Integer;
begin
  Result := nil;
  If not assigned(fObjectSets) then exit;
  For I := 0 to fObjectSets.Count - 1 do
    If SameText(fObjectSets[I].Name, aName) then
      Exit(fObjectSets[I]);
end;

Function TvgScene.AddObjectSet(const aName: String): TvgObjectSet;
begin
  Result := TvgObjectSet.Create(Self, nil, aName);
  fObjectSets.Add(Result);
end;

Function TvgScene.StoresInNoSet: TArray<TvgObjectStore>;
  Var S : TvgObjectStore;
      I : Integer;
      K : TvgEditLayerKind;
      Edit : Boolean;
begin
  Result := nil;
  If not assigned(fSceneData) then exit;
  For I := 0 to fSceneData.Count - 1 do
  Begin
    S := fSceneData[I];
    If not assigned(S) or assigned(S.fObjectSet) then Continue;
    If (S = fPreviewStore) or (S = fMarkerStore) then Continue;
    Edit := False;
    For K := Low(TvgEditLayerKind) to High(TvgEditLayerKind) do
      If fEditStores[K] = S then Edit := True;
    If Edit then Continue;
    Result := Result + [S];
  End;
end;

Function TvgScene.AddObjectSetFor(const aName: String; const aStores: array of TvgObjectStore): TvgObjectSet;
  Var I : Integer;
      S : TvgObjectStore;
begin
  Result := nil;
  If not assigned(fObjectSets) or not assigned(fSceneData) then exit;

  // The sets earlier whole-scene loads made, emptied since (ClearScene).
  For I := fObjectSets.Count - 1 downto 0 do
    If fObjectSets[I].fForFile and (fObjectSets[I].StoreCount = 0) then
      RemoveObjectSet(fObjectSets[I]);

  For S in aStores do
    If assigned(S) and not assigned(S.fObjectSet) and (fSceneData.IndexOf(S) >= 0) then
    Begin
      If not assigned(Result) then
      Begin
        Result := AddObjectSet(aName);
        Result.fForFile := True;
      End;
      Result.StoreJoined(S);
    End;
  // Placed where they are (identity), its model bounds taken; the scene's
  // lights stay the scene's.
  If assigned(Result) then
    Result.LoadFinished(fLights.Count);
end;

Procedure TvgScene.RemoveObjectSet(aSet: TvgObjectSet);
  Var TM : TvgToolManager;
begin
  If not assigned(aSet) or not assigned(fObjectSets) then exit;
  If fObjectSets.IndexOf(aSet) < 0 then exit;
  If fLoadingSet = aSet then
    fLoadingSet := nil;
  If fSceneState = SS_READY then
    ClearObjectSetData(aSet)
  else
    aSet.DataCleared;
  If assigned(fPlayer) and assigned(aSet.fLoader) then
     fPlayer.RemoveFor(aSet.fLoader);
  NotifyObjectSetChanged(aSet);
  For TM in GetToolManagers do
    TM.ObjectSetGone(aSet);
  fObjectSets.Remove(aSet);       // frees it
end;

Function TvgScene.ObjectSetCount: Integer;
begin
  If assigned(fObjectSets) then
    Result := fObjectSets.Count
  else
    Result := 0;
end;

Function TvgScene.GetObjectSet(Index: Integer): TvgObjectSet;
begin
  Result := fObjectSets[Index];
end;

Procedure TvgScene.BeginObjectSetLoad(aSet: TvgObjectSet);
begin
  If assigned(aSet) and (aSet.fScene = Self) then
    fLoadingSet := aSet;
end;

Procedure TvgScene.EndObjectSetLoad(aSet: TvgObjectSet);
begin
  If fLoadingSet = aSet then
    fLoadingSet := nil;
end;

Procedure TvgScene.NotifySceneReady;
  Var I : Integer;
begin
  UpdateMarkers;
  If not assigned(fExtensions) then exit;
  For I := 0 to fExtensions.Count - 1 do
    fExtensions[I].SceneReady;
end;

// CORRECTED ClearScene implementation

procedure TvgScene.ClearScene;
var
  I, J : Integer;
  SD   : TvgObjectStore;
  R    : TvgBaseRenderEngine;
  TM   : TvgToolManager;
begin
  If NOT (fSceneState = SS_READY) then exit;

  // Cleared unconditionally (unlike fSceneData below): a scene with lights
  // but no mesh data must not carry them over into the next Load_Begin.
  If assigned(fLights) then
     fLights.Clear;

  // Every object set is emptied too, but kept with its transform.
  If assigned(fObjectSets) then
    For I := 0 to fObjectSets.Count - 1 do
      fObjectSets[I].DataCleared;

  // Likewise whatever the extensions hold of the objects.
  If assigned(fExtensions) then
    For I := 0 to fExtensions.Count - 1 do
      fExtensions[I].SceneCleared;

  // And the animations that moved them.
  If assigned(fPlayer) then
     fPlayer.Clear;

  CustomAssert(Assigned(fSceneData), 'Scene Data List NOT assigned',self);
  if fSceneData.Count = 0 then Exit;

  //A renderer recording on its own thread may be drawing these stores.
  FinishFramesInFlight;

  SetActiveState(False);

  // Selection, a tool's preview, its history: all name the stores.
  For TM in GetToolManagers do
     TM.SceneCleared;

  // STEP 1: Disconnect all stores from all renderers
  if Assigned(fRendererList) then
    for J := 0 to fRendererList.Count - 1 do
      for I := 0 to fSceneData.Count - 1 do
      begin
        SD := fSceneData.Items[I];
        if Assigned(SD) then
          SD.DisConnectDataFromSceneandRenderer(fRendererList.Items[J]);
      end;

  // STEP 2: Clear each store safely
  for I := 0 to fSceneData.Count - 1 do
  begin
    SD := fSceneData.Items[I];
    if Assigned(SD) then
      SD.ClearData;   // handles objects + GPU buffers + pipes
  end;

  // STEP 3: Destroy stores (OwnsObjects = True)
  fSceneData.Clear;
  FillChar(fEditStores, SizeOf(fEditStores), 0);
  fPreviewStore := nil;
  fPreviewObj   := nil;
  fMarkerStore  := nil;

  // STEP 4: Request rebuild of ALL frames
  if Assigned(fRendererList) then
    for J := 0 to fRendererList.Count - 1 do
    begin
      R := fRendererList.Items[J];
      if Assigned(R) then
      Begin
        R.FlagRebuildALLFrames;
        If R.Active then
           R.TriggerWindowRepaint;
      End;
    end;

  // Cleared on its own, not as the start of a load: ready again already.
  If not fLoadBeginning then
    NotifySceneReady;

end;


procedure TvgScene.ConnectDataToRenderer(  aRenderEngine: TvgBaseRenderEngine);
  Var I:Integer;
begin
  If not assigned(aRenderEngine) then exit;
  CustomAssert(assigned(fSceneData),'Scene Data List NOT created',self);
  If fSceneData.Count=0 then exit;
  CustomAssert(assigned(fRendererList),'Renderers List NOT created',self);

  For I:=0 to fSceneData.Count-1 do
    fSceneData.Items[I].ConnectDataToRenderer(aRenderEngine)  ;

end;

procedure TvgScene.ConnectDataToVulkanDevice( aScreenDevice: TvgScreenRenderDevice);
  Var I:Integer;
begin
  CustomAssert(assigned(aScreenDevice),'Screen Device NOT supplied',self) ;
  CustomAssert(aScreenDevice.Active,'Screen Device NOT active',self) ;
  CustomAssert(assigned(aScreenDevice.VulkanDevice),'VULKAN Screen Device NOT supplied',self) ;

  If fSceneData.Count=0 then exit;

  For I:= 0 to  fSceneData.Count-1 do
     fSceneData.Items[I].FVulkanDevice := GetVulkanDevice;

end;

procedure TvgScene.ConnectRenderEngine(aRenderEngine: TvgBaseRenderEngine);
begin
  inherited;

  // The base refuses an engine already linked to another scene, so only take
  // it if the link was really made.  Scene and BaseScene then agree however
  // the engine was connected: through Scene, BaseScene, or the design-time
  // auto-link when both sit on one form.
  If  (aRenderEngine is TvgRenderEngine) and (aRenderEngine.BaseScene=self) and
      (TvgRenderEngine(aRenderEngine).fScene=nil) then
      TvgRenderEngine(aRenderEngine).fScene:= self;
end;

constructor TvgScene.Create(AOwner: TComponent);
begin
  inherited;

  fSceneData             := TObjectList<TvgObjectStore>.Create;
  fSceneData.OwnsObjects := True;
  //important

  fCameras   := TvgCameraManager.Create(Self);
  fCameras.OnChange := CamerasChanged;
  fLights    := TList<TvgLight>.Create;
  fExtensions := TObjectList<TvgSceneExtension>.Create(True);
  fObjectSets := TObjectList<TvgObjectSet>.Create(True);

  fLiveObjects := TDictionary<Pointer, TvgObject>.Create;

  fEditColor        := TpvVector4.Create(1, 1, 0, 1);    // yellow
  fEditLineWidth    := 1.0;
  fEditPointSize    := 5.0;
  fEditShaderPrefix := 'Edit';
  fEditPreviewColor := TpvVector4.Create(1, 1, 1, 1);    // white

  fMarkerSize        := VG_MARKER_SIZE_DEFAULT;
  fCameraMarkerColor := TpvVector4.Create(0.3, 0.8, 1, 1);   // light blue

  fZoomAllOnLoad    := True;

  fPlayer := TvgScenePlayer.Create(Self);
  fPlayer.SetSubComponent(True);
  fPlayer.Name := 'Player';
  fPlayer.SetUpdateHooks(BeginUpdate, EndUpdate);

end;

destructor TvgScene.Destroy;
  Var TM : TvgToolManager;
      I  : Integer;
begin
  // The animations stop before anything they move goes.
  If assigned(fPlayer) then
     fPlayer.Clear;

  SetActiveState(False);   //disables the nodes

  // Whatever the tool managers hold of this scene goes with it, loaded or
  // not (ClearScene below only runs on a loaded one).
  For TM in GetToolManagers do
    TM.SceneCleared;

  // The extensions go first, so freeing the objects below tells nobody.
  If assigned(fExtensions) then
     FreeAndNil(fExtensions);

  // The sets let go of their stores while the stores are still alive.
  If assigned(fObjectSets) then
    For I := 0 to fObjectSets.Count - 1 do
      fObjectSets[I].DataCleared;

  //not when the constructor failed before making the list: the reason it
  //failed is the error to show, not ClearScene's assertion
  if assigned(fSceneData) then
     ClearScene;  //clears the scene

  if assigned(fSceneData) then
     FreeAndNil(fSceneData);

  // The stores are gone, whichever way they went (ClearScene only runs on a
  // loaded scene).  A tool manager told of this scene's end afterwards -
  // TComponent sends the notices after this destructor - may still ask for
  // the preview to be cleared.
  FillChar(fEditStores, SizeOf(fEditStores), 0);
  fPreviewStore := nil;
  fPreviewObj   := nil;
  fMarkerStore  := nil;

  If assigned(fCameras) then
     FreeAndNil(fCameras);

  If assigned(fLights) then
     FreeAndNil(fLights);

  // After the stores: a store freed above no longer names its set.
  fLoadingSet := nil;
  If assigned(fObjectSets) then
     FreeAndNil(fObjectSets);

  // Last: freeing fSceneData above frees objects, which leave this list.
  If assigned(fLiveObjects) then
     FreeAndNil(fLiveObjects);

  If assigned(fToolManagers) then
     FreeAndNil(fToolManagers);

  inherited;
end;

procedure TvgScene.SetWorldOrigin(const Value: TpvVector3D);
var
  HasData : Boolean;
begin
  if (Value.x = fWorldOrigin.x) and
     (Value.y = fWorldOrigin.y) and
     (Value.z = fWorldOrigin.z) then
    Exit;

  // Vertex data is stored relative to the origin, so moving the origin
  // would move everything already loaded.  Same set-before-loading rule as
  // vgSetAxisConvention.
  HasData := Assigned(fSceneData) and (fSceneData.Count > 0);
  CustomAssert(not HasData, 'TvgScene.WorldOrigin cannot change while the scene holds object stores: ' +
                            'their vertices are relative to the current origin.  Set it before ' +
                            'adding data, or clear the scene first.', Self);
  if HasData then
    Exit;

  fWorldOrigin := Value;
end;

function TvgScene.GetWorldOriginX: Double;
begin
  Result := fWorldOrigin.x;
end;

function TvgScene.GetWorldOriginY: Double;
begin
  Result := fWorldOrigin.y;
end;

function TvgScene.GetWorldOriginZ: Double;
begin
  Result := fWorldOrigin.z;
end;

procedure TvgScene.SetWorldOriginX(const Value: Double);
begin
  SetWorldOrigin(TpvVector3D.Create(Value, fWorldOrigin.y, fWorldOrigin.z));
end;

procedure TvgScene.SetWorldOriginY(const Value: Double);
begin
  SetWorldOrigin(TpvVector3D.Create(fWorldOrigin.x, Value, fWorldOrigin.z));
end;

procedure TvgScene.SetWorldOriginZ(const Value: Double);
begin
  SetWorldOrigin(TpvVector3D.Create(fWorldOrigin.x, fWorldOrigin.y, Value));
end;

function TvgScene.WorldToLocal(const aWorld: TpvVector3D): TpvVector3D;
begin
  Result := aWorld - fWorldOrigin;
end;

function TvgScene.LocalToWorld(const aLocal: TpvVector3D): TpvVector3D;
begin
  Result := aLocal + fWorldOrigin;
end;

Function TvgScene.GetDataBounds(out aBox: TvgAABB; aVisibleOnly: Boolean): Boolean;
  Var I, J    : Integer;
      Store   : TvgObjectStore;
      Obj     : TvgObject;
begin
  aBox.Reset;
  Result := False;

  If not assigned(fSceneData) then exit;     //nil during the scene's destroy

  For I:=0 to fSceneData.Count-1 do
  Begin
    Store := fSceneData.Items[I];
    If not assigned(Store) then Continue;
    If not assigned(Store.fObjects) then Continue;
    If not Store.fInDataBounds then Continue;    // helpers, not data

    For J:=0 to Store.fObjects.Count-1 do
    Begin
      Obj := Store.fObjects.Items[J];
      If not assigned(Obj) then Continue;

      // Per object, not per store: a store reports itself visible when ANY of
      // its objects is, so filtering at store level would drag hidden objects
      // back into the box.
      If aVisibleOnly and (not Obj.VisibleON) then Continue;

      // cmNever means the application has said its bounds cannot be trusted -
      // typically geometry a compute shader owns.  Including them would zoom
      // to a box built from whatever the CPU last happened to write.  Such an
      // object can still take part by supplying bounds through
      // SetObjectBounds, which switches it to cmManual.
      If Store.GetObjectCullMode(Obj.ObjIndex) = cmNever then Continue;

      // An object with no bounds yet returns an empty box, and growing by an
      // empty box is a no-op - so it contributes nothing rather than dragging
      // the union onto the local origin.
      aBox.GrowAABB( Store.GetObjectWorldBounds(Obj.ObjIndex) );
    End;
  End;

  Result := aBox.Valid;
end;

Function TvgScene.GetDataBounds(out aMin, aMax: TpvVector3D; aVisibleOnly: Boolean): Boolean;
  Var Box : TvgAABB;
begin
  Result := GetDataBounds(Box, aVisibleOnly);
  If not Result then exit;

  // The union happened in local float32, where the stores' boxes live.  Only
  // now, on two corners, does it become double and absolute - so a survey
  // coordinate is never held in a float32 that cannot carry it.
  aMin := LocalToWorld(TpvVector3D.Create(Box.Min.x, Box.Min.y, Box.Min.z));
  aMax := LocalToWorld(TpvVector3D.Create(Box.Max.x, Box.Max.y, Box.Max.z));
end;

procedure TvgScene.DisConnectDataFromRenderer( aRenderEngine: TvgBaseRenderEngine);
  Var I:Integer;
begin
  If not assigned(aRenderEngine) then exit;

  If not assigned(fSceneData) then exit;     //may be nil during the DESTROY of the Scene
  If fSceneData.Count=0 then exit;

  For I:=0 to fSceneData.Count-1 do
    fSceneData.Items[I].DisConnectDataFromSceneandRenderer(aRenderEngine)  ;

  If (csDestroying in aRenderEngine.componentState) then
    DisConnectRenderEngine( aRenderEngine);

  If (fRendererList.count=0) or
     (assigned(fScreenDevice) and (fScreenDevice.StateChanging)) then
  Begin
     SetActiveState(False);
  End;

end;

procedure TvgScene.DisConnectRenderEngine(aRenderEngine: TvgBaseRenderEngine);
begin
  inherited;

  If  (aRenderEngine is TvgRenderEngine) and (TvgRenderEngine(aRenderEngine).fScene=self) then
      TvgRenderEngine(aRenderEngine).fScene:= nil;
end;

function TvgScene.GetObjectCount: Integer;
  Var I:Integer;
begin
  Result := 0;
  If fSceneData.Count=0 then exit;


  For I:=0 to fSceneData.Count-1 do
  Begin
    Result := Result + fSceneData.Items[I].GetObjectCount;
  End;
end;

function TvgScene.GetObjectStore(Index: Integer): TvgBaseObjectStore;
begin
  If (Index>=0) and (Index<fSceneData.Count) then
     Result := fSceneData.Items[Index]
  else
     Result := Nil;
end;

function TvgScene.GetObjectStoreCount: Integer;
begin
  Result := fSceneData.count;
end;

Procedure TvgScene.AttachToolManager(aManager: TvgToolManager);
begin
  If not assigned(aManager) or (csDestroying in ComponentState) then exit;
  If not assigned(fToolManagers) then
    fToolManagers := TList<TvgToolManager>.Create;
  If fToolManagers.IndexOf(aManager) < 0 then
    fToolManagers.Add(aManager);
end;

Procedure TvgScene.DetachToolManager(aManager: TvgToolManager);
begin
  If assigned(fToolManagers) then
    fToolManagers.Remove(aManager);
end;

Function TvgScene.GetToolManagers: TArray<TvgToolManager>;
  Var L  : TList<TvgToolManager>;
      TM : TvgToolManager;
begin
  L := TList<TvgToolManager>.Create;
  try
    TM := GetToolManager;
    If assigned(TM) then
      L.Add(TM);
    If assigned(fToolManagers) then
      For TM in fToolManagers do
        If L.IndexOf(TM) < 0 then
          L.Add(TM);
    Result := L.ToArray;
  finally
    L.Free;
  end;
end;

function TvgScene.GetToolManager: TvgToolManager;
begin
 If assigned(fLinker) and
    assigned(fLinker.ToolManager) and
    (fLinker.ToolManager is TvgToolManager) then
    Result := TvgToolManager(fLinker.ToolManager)
 else
    Result := nil;

end;

procedure TvgScene.Notification(AComponent: TComponent; Operation: TOperation);
  Var R:TvgBaseRenderEngine;
begin
  inherited Notification(AComponent, Operation);
  If aComponent=self then exit;

  Case Operation of
     opInsert : Begin
                  If aComponent=self then exit;
                  If not vgLinkable(aComponent) then exit;   //still being constructed: told again once it is

                  If NotificationTestON and Not (csDesigning in ComponentState) then exit;     //don't mess with links at runtime

                  If (aComponent is TvgRenderEngine) and (Not assigned(TvgRenderEngine(aComponent).Scene)) then
                     ConnectRenderEngine(TvgBaseRenderEngine(aComponent)) ;

                End;
     opRemove : Begin

                  If (aComponent is TvgRenderEngine) and (TvgRenderEngine(aComponent).fScene=self)  then
                  Begin
                    R:= TvgBaseRenderEngine(aComponent);

                    DisConnectDataFromRenderer(R);
                    DisConnectRenderEngine(R);
                  End;

                end;
  End;

end;

function TvgScene.GetStereoViews(const aTarget: IvgGlobalDataTarget; out aFirst, aSecond: TvgEyeView;
  out aPlanes: TvgFrustrumPlanes): Boolean;
var
  Cam    : TvgCamera;
  Stereo : IvgStereoDataTarget;
  Aspect : Double;
  T1, T2 : TvgEyeTangents;
  E1, E2 : TvgEye;
begin
  Result := False;
  if not Supports(aTarget, IvgStereoDataTarget, Stereo) or not Stereo.DrawsStereo then Exit;
  if not Assigned(fCameras) then Exit;
  Cam := fCameras.GetActiveCamera;
  if not Assigned(Cam) then Exit;

  Aspect := aTarget.GetViewportAspect;
  // Layer 0 is always the first half of the window; SwapEyes puts the other
  // eye in it.
  E1 := eyLeft;
  E2 := eyRight;
  if Cam.Stereo.SwapEyes then
  begin
    E1 := eyRight;
    E2 := eyLeft;
  end;

  if Assigned(fStereoViewSource) and fStereoViewSource.StereoActive then
  begin
    if Cam.Stereo.SwapEyes then
      fStereoViewSource.GetEyeViews(Aspect, fWorldOrigin, aSecond, aFirst)
    else
      fStereoViewSource.GetEyeViews(Aspect, fWorldOrigin, aFirst, aSecond);
    aPlanes := fStereoViewSource.GetStereoCullVolume(Aspect, fWorldOrigin);
    Exit(True);
  end;

  // Behind lenses even a flat view has to be drawn for them.
  if Stereo.GetLensTangents(T1, T2) then
  begin
    aFirst.Proj  := Cam.GetEyeProjectionMatrixForTangents(T1);
    aSecond.Proj := Cam.GetEyeProjectionMatrixForTangents(T2);
    if Cam.Stereo.Enabled then
    begin
      aFirst.View  := Cam.GetEyeViewMatrixForOrigin(E1, fWorldOrigin);
      aSecond.View := Cam.GetEyeViewMatrixForOrigin(E2, fWorldOrigin);
      aFirst.Eye   := Cam.EyePosition(E1);
      aSecond.Eye  := Cam.EyePosition(E2);
    end
    else
    begin
      aFirst.View  := Cam.GetViewMatrixForOrigin(fWorldOrigin);
      aSecond.View := aFirst.View;
      aFirst.Eye   := Cam.Position;
      aSecond.Eye  := Cam.Position;
    end;
    aPlanes := Cam.GetStereoFrustumPlanesForTangents(T1, T2, fWorldOrigin);
    Exit(True);
  end;

  if not Cam.Stereo.Enabled then Exit;
  aFirst.View  := Cam.GetEyeViewMatrixForOrigin(E1, fWorldOrigin);
  aFirst.Proj  := Cam.GetEyeProjectionMatrixForAspect(E1, Aspect);
  aFirst.Eye   := Cam.EyePosition(E1);
  aSecond.View := Cam.GetEyeViewMatrixForOrigin(E2, fWorldOrigin);
  aSecond.Proj := Cam.GetEyeProjectionMatrixForAspect(E2, Aspect);
  aSecond.Eye  := Cam.EyePosition(E2);
  aPlanes := Cam.GetStereoFrustumPlanesForAspect(Aspect, fWorldOrigin);
  Result  := True;
end;

Procedure TvgScene.PrepareFrameGlobalData(aTarget : IvgGlobalDataTarget; aFrameIndex : TvkUint32);

var
  Cam       : TvgCamera;
  Aspect    : Single;
  First     : TvgEyeView;
  Second    : TvgEyeView;
  Planes    : TvgFrustrumPlanes;
  Lens1     : TvgEyeTangents;
  Lens2     : TvgEyeTangents;
  Stereo    : IvgStereoDataTarget;
  Shadow    : IvgShadowDataTarget;
  ShadowIdx : Integer;
  BMin,
  BMax      : TpvVector3D;
  GPULights : TArray<TvgLightGPUData>;
  I         : Integer;
  LodView   : TvgLodView;
begin
  // Lights are already world-space (see TvgLight); narrowed to GPU layout
  // and made WorldOrigin-relative here, same as the VP matrix and vertex
  // data, so the shader never sees a survey-sized number.
  if Assigned(fLights) then
  begin
    SetLength(GPULights, fLights.Count);
    for I := 0 to fLights.Count - 1 do
      GPULights[I] := TvgLightToGPUData(fLights[I], fWorldOrigin);
  end;

  // The shadow: from the first directional light that casts one, over the
  // whole of the data, when the renderer draws shadows.  Every frame, on or
  // off, so a frame slot never keeps an older frame's.
  Shadow := nil;
  if Supports(aTarget, IvgShadowDataTarget, Shadow) then
  begin
    ShadowIdx := -1;
    if Shadow.ShadowsWanted and Assigned(fLights) then
      for I := 0 to Min(fLights.Count, MaxGlobalLights) - 1 do
        if (fLights[I].LightType = ltDirectional) and fLights[I].CastShadows then
        begin
          ShadowIdx := I;
          Break;
        end;
    if (ShadowIdx >= 0) and GetDataBounds(BMin, BMax) then
    begin
      GPULights[ShadowIdx].ConeAngles[2] := 1;
      Shadow.SetShadowData(aFrameIndex, True,
        vgShadowLightMatrix(fLights[ShadowIdx].Direction, BMin - fWorldOrigin, BMax - fWorldOrigin));
    end
    else
      Shadow.SetShadowData(aFrameIndex, False,
        TpvMatrix4x4D.Create(1, 0, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1));
  end;

  aTarget.SetLightData(aFrameIndex, GPULights);

  // No camera means no cull volume.  PrepareGlobalAndSceneDescriptors has
  // already invalidated the previous one, so leaving now draws everything -
  // which is the only safe answer when we cannot say what is in view.
  if not Assigned(fCameras) then exit;

  Cam := fCameras.GetActiveCamera;
  if not Assigned(Cam) then exit;

  // Ask this renderer for its own current aspect ratio.
  // Every renderer calling PrepareFrameGlobalData gets its own value here,
  // so a scene shared across a 16:9 window and a 4:3 window is handled
  // correctly with no coordination between renderers required.
  Aspect := aTarget.GetViewportAspect;

  // Build a VP matrix correct for this renderer's viewport.
  // FAspectRatio on the camera is NEVER written � it remains the camera's
  // "design" aspect (used for tools, ray-casting, frustum culling etc.)
  // Each renderer gets its own freshly-computed projection every frame.
  //
  // The vertices are relative to WorldOrigin, so the matrix is too: it maps
  // local coordinates to clip space, with the origin added in double here
  // on the CPU.  The GPU never sees a survey-sized number.
  //
  // A stereo window gets one per eye, and a cull volume holding both.  The
  // level-of-detail view below stays the camera's own, midway between the
  // eyes, so both see the same levels.
  if GetStereoViews(aTarget, First, Second, Planes) then
    (aTarget as IvgStereoDataTarget).SetStereoViewProjectMatrices(aFrameIndex,
      First.ViewProjection, Second.ViewProjection)
  else
  begin
    aTarget.SetViewProjectMatrix(aFrameIndex,  Cam.GetViewProjectionMatrixForAspect(Aspect, fWorldOrigin));
    Planes := Cam.GetFrustumPlanesForAspect(Aspect, fWorldOrigin);
  end;

  // Cull volume for this renderer, from the SAME aspect the VP above uses.
  // Building it from any other aspect - the camera's own stored FAspectRatio,
  // say - would cull geometry that this renderer is about to draw on screen.
  // Same origin too: the planes come out in local coordinates, which is the
  // space the data stores build their float32 bounds in.
  aTarget.SetFrustumPlanes(Planes);

  // Level-of-detail view: the same camera, local like the planes.  The
  // projection's Y scale - the aspect never changes it - per half viewport
  // height; the renderer makes it pixels with its own height.
  LodView.Eye   := Cam.Position - fWorldOrigin;
  LodView.Ortho := Cam.ProjectionType = ptOrthographic;
  LodView.Bias  := 1.0;
  if LodView.Ortho then
  begin
    if Cam.OrthTop <> Cam.OrthBottom then
      LodView.PixelScale := 2 / Abs(Cam.OrthTop - Cam.OrthBottom)
    else
      LodView.PixelScale := 1;
  end
  else
    LodView.PixelScale := 1 / Tan(DegToRad(Cam.FieldOfView) / 2);
  // Lenses set the field of view instead.
  if not LodView.Ortho and Supports(aTarget, IvgStereoDataTarget, Stereo) and
     Stereo.GetLensTangents(Lens1, Lens2) and (Lens1.Height > 0) then
    LodView.PixelScale := 2 / Lens1.Height;
  // A capture tile is a part of a taller picture: size things as that
  // picture would, so the tiles agree on their levels.
  LodView.PixelScale := LodView.PixelScale * Cam.CaptureWindowScale;
  aTarget.SetLodView(LodView);

  // Future global data � each also receives the correct per-renderer context:
  // aTarget.SetTimeData(aFrameIndex, fTimeAccumulator);
end;

procedure TvgScene.ReConnectRenderEngines;
begin
  inherited;

end;

Function TvgScene.SetDisabled:Boolean;
  Var I:Integer;
begin

  Inherited;
  Result := True;

  If (csDestroying in ComponentState) then exit;

  CustomAssert(assigned(fSceneData),'Scene Data List NOT available',self);

  If  fSceneData.Count>0 then
    For I:=0 to fSceneData.Count-1 do
      fSceneData.Items[I].Active := False;

  If fCameras.GetCameraCount>0 then
  Begin
    //maybe need to deactivate cameras
  End;

end;

Function TvgScene.SetEnabled:Boolean;

 var I : Integer;
     ObjStr : TvgObjectStore;

begin
  Result := inherited;
  If not Result then exit;   //the base could not enable: don't report success

  //never draw through an identity view
  EnsureCamera;

  CustomAssert(assigned(fSceneData),'Scene Data List NOT available',self);
  CustomAssert(assigned(fRendererList),'Renderer List NOT available',self);

 // If fRendererList.count=0 then exit;

  If fSceneData.Count>0 then
    For I:=0 to fSceneData.count-1 do
    Begin
      ObjStr := fSceneData.items[I];
      If assigned(ObjStr) then
        ObjStr.Active := True;
    End;

  //loaded while no window was up: frame it now the swap chain gives an aspect
  RunPendingZoom;

end;


procedure TvgScene.SetOnMouseOver(const Value: TvgSceneMouseOverObject);
begin
  fOnMouseOver := Value;
end;

{ TvgSceneLoaderStorer }

Procedure TvgSceneLoaderStorer.AddWarning(const aMessage: String);
begin
  fWarnings := fWarnings + [aMessage];
  Messages.Warning(MessageSource, aMessage);
end;

Procedure TvgSceneLoaderStorer.ReportUnsupported(const aFeature: String; const aDetail: String);
  Var F, Text : String;
begin
  For F in fReported do
    If SameText(F, aFeature) then exit;
  fReported := fReported + [aFeature];
  Text := aFeature;
  If aDetail <> '' then
    Text := Text + ' - ' + aDetail;
  fWarnings := fWarnings + ['Not supported: ' + Text];
  Messages.Unsupported(MessageSource, Text);
end;

Class Function TvgSceneLoaderStorer.LoadOptionNames: TArray<String>;
  Var List, BaseList : PPropList;
      Count, BaseCount, I, J : Integer;
      Name  : String;
      Taken : Boolean;
begin
  Result := nil;
  Count := GetPropList(PTypeInfo(Self.ClassInfo), List);
  Try
    BaseCount := GetPropList(PTypeInfo(TvgSceneLoaderStorer.ClassInfo), BaseList);
    Try
      For I := 0 to Count - 1 do
      Begin
        If not (List^[I]^.PropType^^.Kind in [tkInteger, tkInt64, tkFloat,
                tkEnumeration, tkSet, tkString, tkLString, tkUString, tkWString]) then
          Continue;
        If not assigned(List^[I]^.SetProc) then Continue;
        Name := String(List^[I]^.Name);
        If SameText(Name, 'FileName') then Continue;
        Taken := False;
        For J := 0 to BaseCount - 1 do
          If SameText(String(BaseList^[J]^.Name), Name) then
          Begin
            Taken := True;
            Break;
          End;
        If not Taken then
          Result := Result + [Name];
      End;
    Finally
      If BaseCount > 0 then FreeMem(BaseList);
    End;
  Finally
    If Count > 0 then FreeMem(List);
  End;
end;

Class Function TvgSceneLoaderStorer.LoadOptionHint(const aName: String): String;
begin
  If SameText(aName, 'PickWhole') then
    Result := 'Select the model as one; double-click it to pick its parts.'
  else
    Result := '';
end;

Function TvgSceneLoaderStorer.MessageSource: String;
  Const Prefixes : array[0..3] of String = ('TvgSceneLoaderStorer_', 'TvgSceneLoader_', 'Tvg', 'T');
  Var P : String;
begin
  Result := ClassName;
  For P in Prefixes do
    If Result.StartsWith(P, True) then
    Begin
      Result := Copy(Result, Length(P) + 1, MaxInt);
      Break;
    End;
end;

procedure TvgSceneLoaderStorer.SetMessageCenter(const Value: TvgMessageCenter);
begin
  If fMessageCenter = Value then exit;
  If assigned(fMessageCenter) then
    fMessageCenter.RemoveFreeNotification(Self);
  fMessageCenter := Value;
  If assigned(fMessageCenter) then
    fMessageCenter.FreeNotification(Self);
end;

Function TvgSceneLoaderStorer.Messages: TvgMessageCenter;
begin
  If assigned(fMessageCenter) then
    Result := fMessageCenter
  else
    Result := vgMessageCenter;
end;

Procedure TvgSceneLoaderStorer.ClearWarnings;
begin
  fWarnings := nil;
end;

Function TvgSceneLoaderStorer.PrepareTextureDescriptor(aDescriptorName: String): TvgDescriptorArray_Texture;
   Var R:TvgResourceUse;
      DI:TvgDescriptorItem;
      S: String;
begin
  Result := nil;

  If not assigned(fCurrentObjectStore) then exit;
  If (aDescriptorName='') then exit;
  If not assigned(fCurrentObjectStore.ObjectStoreRes) then exit;

  If not (RU_OBJECTSTORE in fCurrentObjectStore.ResourceUse) then
  Begin
     R:=  fCurrentObjectStore.ResourceUse;
     Include(R, RU_OBJECTSTORE);
     fCurrentObjectStore.ResourceUse:=R;
  End;

  DI := fCurrentObjectStore.ObjectStoreRes.Descriptors.Add;
  If not assigned(DI) then exit;

  S := TvgDescriptorArray_Texture.GetPropertyName;
  DI.DescriptorName := S;

  If not assigned(DI.Descriptor) then exit;
  DI.Name := aDescriptorName;

  If not (DI.Descriptor is TvgDescriptorArray_Texture) then exit;

  Result              := TvgDescriptorArray_Texture(DI.Descriptor);
  Result.Name         := aDescriptorName;
  Result.ResourceType := RT_GROUPTEX;
  Result.FrameCount   := 1;
  Result.BindingCount := 1;
end;

Function TvgSceneLoaderStorer.AddDescriptor_Texture(aDescriptorName : String;
                                                     aImageFileName  : String): TvgDescriptor_Data_Texture;
   Var Tex:TvgDescriptorArray_Texture;
       I  :Integer;
begin
  Result := nil;
  If (aImageFileName='') then exit;

  Tex := PrepareTextureDescriptor(aDescriptorName);
  If not assigned(Tex) then exit;
  I := Tex.AddSharedTexture(aDescriptorName, aImageFileName);
  If I < 0 then exit;
  Result := Tex.TextureData[I];
  If assigned(Result) then
    Result.ApplySampling(TvgTextureSampling.Default);
end;

Function TvgSceneLoaderStorer.AddDescriptor_Texture(aDescriptorName : String;
                                                     aImageStream    : TStream;
                                                     aColorSpace     : TvgTextureColorSpace): TvgDescriptor_Data_Texture;
   Var Tex:TvgDescriptorArray_Texture;
       I  :Integer;
begin
  Result := nil;
  If not assigned(aImageStream) then exit;

  Tex := PrepareTextureDescriptor(aDescriptorName);
  If not assigned(Tex) then exit;
  I := Tex.AddSharedTexture(aDescriptorName, aImageStream, aColorSpace);
  If I < 0 then exit;
  Result := Tex.TextureData[I];
  If assigned(Result) then
    Result.ApplySampling(TvgTextureSampling.Default);
end;

function TvgSceneLoaderStorer.AddObjectStore: TvgObjectStore;
begin
  Result := TvgObjectStore.Create(nil);
  fCurrentObjectStore := Result;

  If assigned(fScene) then
     fScene.AddDataStore(Result) ;
end;

{$IFDEF MSWINDOWS}
// Declared here rather than using Winapi.Windows, so the busy cursor brings
// in no unit.  IDC_WAIT is the standard wait cursor resource (32514).
function vgWinSetCursor(aCursor: THandle): THandle; stdcall;
  external 'user32.dll' name 'SetCursor';
function vgWinLoadCursor(aInstance: THandle; aCursorName: PWideChar): THandle; stdcall;
  external 'user32.dll' name 'LoadCursorW';
const
  vgIDC_WAIT = 32514;
{$ENDIF}

constructor TvgSceneLoaderStorer.Create(AOwner: TComponent);
begin
  inherited;
  fBusyCursor := True;
  fPickWhole  := True;
  fTransform := TvgSetTransform.Create(Self);
  fTransform.OnChange := TransformChanged;
end;

destructor TvgSceneLoaderStorer.Destroy;
  Var S : TvgObjectSet;
begin
  If assigned(fScene) then
  Begin
    S := fScene.FindObjectSet(Self);
    If assigned(S) then
    Begin
      // Deleted in the designer: its data goes with it.  Otherwise (a form
      // closing, a loader freed in code) the data stays in the scene.
      If (csDesigning in ComponentState) and
         not (assigned(Owner) and (csDestroying in Owner.ComponentState)) then
        fScene.RemoveObjectSet(S)
      else
        S.LoaderGone;
    End;
    fScene.RemoveFreeNotification(Self);
    fScene := nil;
  End;
  If assigned(fTransform) then
    FreeAndNil(fTransform);
  inherited;
end;

Procedure TvgSceneLoaderStorer.LoadScene;
begin
  BeginLoadIntoSet;
  Try
    DoLoadScene;
  Finally
    EndLoadIntoSet;
  End;
end;

Procedure TvgSceneLoaderStorer.BeginLoadIntoSet;
begin
  Try
    LoadStarting;
    // What this loader loaded before, its animations included, is replaced.
    If assigned(fScene) and (fLoadDepth = 1) then
      If fReplacesScene then
        fScene.Player.Clear
      else
        fScene.Player.RemoveFor(Self);
    If assigned(fScene) and not fReplacesScene then
      fScene.BeginObjectSetLoad(fScene.ObjectSetFor(Self));
  Except
    LoadFinished;
    raise;
  End;
end;

Procedure TvgSceneLoaderStorer.EndLoadIntoSet;
  Var S        : TvgObjectSet;
      FileProp : PPropInfo;
      SetName  : String;
begin
  Try
    If assigned(fScene) and not fReplacesScene then
      fScene.EndObjectSetLoad(fScene.FindObjectSet(Self));
    // A whole-scene load: what it loaded is still one model to pick - a
    // set of its own with no loader (the loader may be a throwaway one,
    // as vgLoadSceneFile's is), named after the file.
    If assigned(fScene) and fReplacesScene and (fLoadDepth = 1) then
    Begin
      SetName := '';
      FileProp := GetPropInfo(Self, 'FileName');
      If assigned(FileProp) and (FileProp^.PropType^.Kind in [tkString, tkLString, tkUString, tkWString]) then
        SetName := ExtractFileName(GetStrProp(Self, FileProp));
      If SetName = '' then
        SetName := MessageSource;
      S := fScene.AddObjectSetFor(SetName, fScene.StoresInNoSet);
      If assigned(S) then
        S.PickWhole := fPickWhole;
    End;
  Finally
    LoadFinished;
  End;
end;

Procedure TvgSceneLoaderStorer.LoadStarting;
begin
  Inc(fLoadDepth);
  If fLoadDepth > 1 then exit;
  fReported := nil;
  {$IFDEF MSWINDOWS}
  fCursorShown := fBusyCursor;
  If fCursorShown then
    fSavedCursor := vgWinSetCursor(vgWinLoadCursor(0, PWideChar(NativeUInt(vgIDC_WAIT))));
  {$ENDIF}
  If assigned(fOnLoadBegin) then
    fOnLoadBegin(Self);
end;

Procedure TvgSceneLoaderStorer.LoadFinished;
begin
  If fLoadDepth <= 0 then exit;
  Dec(fLoadDepth);
  If fLoadDepth > 0 then exit;
  Try
    If assigned(fOnLoadEnd) then
      fOnLoadEnd(Self);
  Finally
    {$IFDEF MSWINDOWS}
    // The saved cursor may be 0 (none): put that back too.
    If fCursorShown then
    Begin
      fCursorShown := False;
      vgWinSetCursor(fSavedCursor);
    End;
    {$ENDIF}
  End;
end;

Procedure TvgSceneLoaderStorer.Unload;
  Var S : TvgObjectSet;
begin
  S := GetObjectSet;
  If assigned(S) then
    S.Clear;
end;

function TvgSceneLoaderStorer.GetObjectSet: TvgObjectSet;
begin
  If assigned(fScene) then
    Result := fScene.FindObjectSet(Self)
  else
    Result := nil;
end;

procedure TvgSceneLoaderStorer.SetTransform(const Value: TvgSetTransform);
begin
  fTransform.Assign(Value);
end;

procedure TvgSceneLoaderStorer.TransformChanged(Sender: TObject);
  Var S : TvgObjectSet;
begin
  S := GetObjectSet;
  If assigned(S) then
    S.TransformChanged;
end;

procedure TvgSceneLoaderStorer.Loaded;
begin
  inherited;
  If not fAutoLoad or not assigned(fScene) then exit;
  Try
    LoadScene;
  Except
    // Never stop the form opening: the reason is kept.
    On E: Exception do
      AddWarning(E.Message);
  End;
end;

procedure TvgSceneLoaderStorer.SetScene(const Value: TvgScene);
  Var S : TvgObjectSet;
begin
  if fScene = Value then exit;

  // Leaving a scene takes this loader's data out of it, and nothing else.
  if assigned(fScene) then
  begin
     S := fScene.FindObjectSet(Self);
     If assigned(S) then
       fScene.RemoveObjectSet(S);
     fScene.RemoveFreeNotification(Self);
  end;

  fScene := Value;

  //told when the scene is freed, even when it lives on another form
  if assigned(fScene) then
     fScene.FreeNotification(Self);
end;

procedure TvgSceneLoaderStorer.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  If aComponent = Self then exit;

  Case Operation of
     opInsert : Begin
                  If not vgLinkable(aComponent) then exit;   //still being constructed: told again once it is
                  If NotificationTestON and Not (csDesigning in ComponentState) then exit;     //don't mess with links at runtime

                  If (aComponent is TvgScene) and not assigned(fScene) then
                    SetScene(TvgScene(aComponent));
                End;

     opRemove : Begin
                  //not SetScene: the scene is going, there is nothing to clear
                  If aComponent = fScene then
                    fScene := nil;
                  If aComponent = fMessageCenter then
                    fMessageCenter := nil;
                End;
  End;
end;


{ TvgToolManager }

constructor TvgToolManager.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  fScene          := nil;
  fActionMode     := TAM_OBJECT_SELECT;
  fOrbitButton    := vgmbLeft;
  fPanButton      := vgmbMiddle;
  fDollyButton    := vgmbRight;
  fDollySensitivity := 1.0;
  fSelectedObject := nil;
  fDragPlaneAxis  := 0;
  fDragStartHitPt := TpvVector3.Create(0, 0, 0);
  fDragPlaneValid := False;
  fSelection      := TList<TvgObject>.Create;
  fSelectedSets   := TList<TvgObjectSet>.Create;
  fPickRadius     := 6;
  fProjections    := TObjectDictionary<TvgObject, TvgObjectProjection>.Create([doOwnsValues]);
  fNavigationMode := nmOrbit;
  fAutoGround     := True;
  fFirstPerson    := TvgFirstPersonController.Create(Self);
end;

destructor TvgToolManager.Destroy;
begin
  // First: its tick thread must not call back into a half-destroyed self.
  FreeAndNil(fFirstPerson);
  fGround      := nil;
  fSceneGround := nil;
  fSelectedObject := nil;   // not owned
  fEnteredSet     := nil;   // not owned
  FreeAndNil(fSelection);
  FreeAndNil(fSelectedSets);
  FreeAndNil(fProjections);
  if Assigned(fScene) then
    fScene.DetachToolManager(Self);
  fScene          := nil;
  inherited Destroy;
end;

// ---------------------------------------------------------------------------
//  Private setters
// ---------------------------------------------------------------------------

procedure TvgToolManager.BeginInput;
begin
  Inc(fInputDepth);
  If (fInputDepth = 1) and Assigned(fScene) and not (csDestroying in fScene.ComponentState) then
  Begin
    fInputScene := fScene;
    fInputScene.BeginUpdate;
  End;
end;

procedure TvgToolManager.EndInput;
begin
  If fInputDepth <= 0 then exit;
  Dec(fInputDepth);
  If fInputDepth = 0 then
    ReleaseInputScene;
end;

procedure TvgToolManager.ReleaseInputScene;
  Var S : TvgScene;
begin
  S           := fInputScene;
  fInputScene := nil;
  If Assigned(S) and not (csDestroying in S.ComponentState) then
    S.EndUpdate;
end;

procedure TvgToolManager.SetScene(const Value: TvgScene);
begin
  If fScene = Value then exit;
  // An input event still open on the old scene: its edits are drawn now,
  // while it is still there to draw them.
  If fInputScene = fScene then
    ReleaseInputScene;
  // Whatever was held of the old scene - the selection, and in a descendant
  // a tool's preview and its history - goes while it can still be cleared
  // there.
  SceneCleared;
  ClearProjections;
  If Assigned(fScene) then
  Begin
    fScene.DetachToolManager(Self);
    fScene.RemoveFreeNotification(Self);
  End;
  fScene := Value;
  If Assigned(fScene) then
  Begin
    fScene.FreeNotification(Self);
    fScene.AttachToolManager(Self);
  End;

end;

procedure TvgToolManager.SetActionMode(const Value: TvgToolActionMode);
begin
  If fActionMode = Value then exit;
  fActionMode := Value;
  ClearSelection;
end;

procedure TvgToolManager.SetOrbitButton(const Value: TvgMouseButton);
begin
  fOrbitButton := Value;
end;

procedure TvgToolManager.SetPanButton(const Value: TvgMouseButton);
begin fPanButton := Value; end;

procedure TvgToolManager.SetRenderer(const Value: TvgRenderEngine);
begin
   If fRenderer = Value then exit;
   SetActiveState(False) ;
  If Assigned(fRenderer) then
    fRenderer.RemoveFreeNotification(Self);
  fRenderer := Value;
  If Assigned(fRenderer) then
    fRenderer.FreeNotification(Self);
  ClearSelection;
end;

procedure TvgToolManager.SetDollyButton(const Value: TvgMouseButton);
begin fDollyButton := Value; end;

procedure TvgToolManager.SetDragPlaneAxis(const Value: Integer);
begin
  fDragPlaneAxis := EnsureRange(Value, 0, 2);
  fDragPlaneValid := False;
end;

function TvgToolManager.SetEnabled: Boolean;
begin
  Inherited;
  Result := True;

end;

procedure TvgToolManager.Notification(AComponent: TComponent;
                                       Operation: TOperation);
begin
  inherited  Notification(AComponent, Operation);;

  Case Operation of
     opInsert:
     Begin
       If not vgLinkable(AComponent) then exit;   //still being constructed: told again once it is

       If (AComponent is TvgScene) and not assigned(fScene) then
       Begin
         Scene := TvgScene(AComponent) ;
       End;

       If (AComponent is TvgRenderEngine) and not assigned(fRenderer) then
       Begin
         Renderer := TvgRenderEngine(AComponent) ;
       End;
     End;

     opRemove:
     Begin
       If (AComponent is TvgScene) and (fScene = TvgScene(AComponent)) then
       Begin
         Scene := Nil;
       End;

       If (AComponent is TvgRenderEngine) and (fRenderer = TvgRenderEngine(AComponent)) then
       Begin
         Renderer := Nil ;
       End;

     End;
  End;

end;

Function TvgToolManager.SetDisabled:Boolean;
begin
  inherited;
  Result := True;
  ClearSelection;
  If Assigned(fFirstPerson) then
    fFirstPerson.ReleaseAll;
end;

// ---------------------------------------------------------------------------
//  First-person navigation
// ---------------------------------------------------------------------------

function TvgToolManager.DoHUDCursorWorld(X, Y: Integer; out aWorld: TpvVector3D): Boolean;
begin
  Result := ScreenRayHitsPlane(X, Y, GetDragPlaneNormal, GetDragPlaneAnchor, aWorld);
end;

function TvgToolManager.HUDViewModeText: string;
  Var Cam : TvgCamera;
begin
  Case fNavigationMode of
    nmOrbit : Result := 'Orbit';
    nmFly   : Result := 'Fly';
    nmWalk  : Result := 'Walk';
  else
    Result := '';
  End;

  Cam := GetActiveCamera;
  If Assigned(Cam) then
    Case Cam.ProjectionType of
      ptPerspective  : Result := Result + ', perspective';
      ptOrthographic : Result := Result + ', orthographic';
    End;
end;

procedure TvgToolManager.SetNavigationMode(const Value: TvgNavigationMode);
begin
  If fNavigationMode = Value then exit;
  If Assigned(fFirstPerson) then
    fFirstPerson.ReleaseAll;
  fNavigationMode := Value;
  If Assigned(fLinker) then
    fLinker.HUDContentChanged;

  // Not while loading from the DFM: there is no camera or data yet, and the
  // walk would start (BeginWalk) from wherever the camera happens to be.
  If Assigned(fFirstPerson) and not (csLoading in ComponentState) then
    Case Value of
      nmFly  : fFirstPerson.Mode := nmFly;
      nmWalk : Begin
                 // Start from the scene as it is now, not a stale ground.
                 fSceneGround := nil;
                 // Re-entering walk from walk-via-fly must re-find the ground.
                 If fFirstPerson.Mode = nmWalk then
                   fFirstPerson.BeginWalk
                 else
                   fFirstPerson.Mode := nmWalk;
               End;
    End;
end;

procedure TvgToolManager.SetGround(const Value: IvgGroundProvider);
begin
  fGround := Value;
  If (fNavigationMode = nmWalk) and Assigned(fFirstPerson) then
    fFirstPerson.BeginWalk;
end;

function TvgToolManager.SceneGroundKey: UInt64;
  Var I, J, Vis : Integer;
      Store     : TvgObjectStore;
      Obj       : TvgObject;

  procedure Mix(aValue: UInt64);
  Begin
    // FNV-1a over the 8 bytes, enough to notice any change.
    Result := (Result xor aValue) * UInt64(1099511628211);
  End;

begin
  Result := UInt64(14695981039346656037);
  If not Assigned(fScene) or not Assigned(fScene.SceneData) then exit;
  For I := 0 to fScene.SceneData.Count - 1 do
  Begin
    Store := fScene.SceneData.Items[I];
    If not Assigned(Store) or not Store.fInDataBounds then Continue;
    Mix(UInt64(NativeUInt(Store)));
    Mix(Store.ChangeStamp);
    // Showing or hiding an object does not touch the data's stamp.
    Vis := 0;
    If Assigned(Store.fObjects) then
      For J := 0 to Store.fObjects.Count - 1 do
      Begin
        Obj := Store.fObjects.Items[J];
        If Assigned(Obj) and Obj.VisibleON then
          Inc(Vis);
      End;
    Mix(UInt64(Vis));
  End;
end;

function TvgToolManager.BuildSceneGround: IvgGroundProvider;
  Var I, J    : Integer;
      Store   : TvgObjectStore;
      Obj     : TvgObject;
      Prims   : TArray<Integer>;
      Verts   : TArray<TpvVector3D>;
      MG      : TvgMeshGround;
begin
  Result := nil;
  If not Assigned(fScene) or not Assigned(fScene.SceneData) then exit;

  MG := TvgMeshGround.Create(vgWorldUp);
  Result := MG;    // the interface owns it from here
  For I := 0 to fScene.SceneData.Count - 1 do
  Begin
    Store := fScene.SceneData.Items[I];
    // The stores GetDataBounds counts: data, not helpers (the sky, previews).
    If not Assigned(Store) or not Store.fInDataBounds then Continue;
    If not Assigned(Store.fObjects) then Continue;
    If not Store.IsVertexTypeSet(vdtPosition) then Continue;

    For J := 0 to Store.fObjects.Count - 1 do
    Begin
      Obj := Store.fObjects.Items[J];
      If not Assigned(Obj) or (Obj.fObjIndex < 0) or not Obj.VisibleON then Continue;
      If Store.IsObjectDeleted(Obj.fObjIndex) then Continue;
      If Store.GetObjectVertexCount(Obj.fObjIndex) = 0 then Continue;
      // Triangles only: points and lines are not ground.
      If Obj.GetPrimitives(Prims) <> 3 then Continue;
      Verts := Obj.GetVertexWorldPositions;
      MG.AddMesh(Verts, Prims);
    End;
  End;

  If MG.TriangleCount = 0 then
    Result := nil;
end;

function TvgToolManager.FirstPersonGround: IvgGroundProvider;
  Var Key : UInt64;
begin
  Result := fGround;
  If Assigned(Result) or not fAutoGround then exit;

  // Rebuilt only when the scene's data has changed since.
  Key := SceneGroundKey;
  If not Assigned(fSceneGround) or (Key <> fSceneGroundKey) then
  Begin
    fSceneGround    := BuildSceneGround;
    fSceneGroundKey := Key;
  End;
  Result := fSceneGround;
end;

procedure TvgToolManager.SetFirstPerson(const Value: TvgFirstPersonController);
begin
  If Assigned(Value) and Assigned(fFirstPerson) then
    fFirstPerson.Assign(Value);
end;

function TvgToolManager.FirstPersonCamera: TvgCamera;
begin
  Result := GetActiveCamera;
end;

function TvgToolManager.FirstPersonSceneSize: Double;
  Var BMin, BMax : TpvVector3D;
begin
  Result := 0;
  If Assigned(fScene) and fScene.GetDataBounds(BMin, BMax) then
    Result := (BMax - BMin).Length;
end;

procedure TvgToolManager.FirstPersonMoved;
begin
  ViewChanged;
  // Rendering is on demand: a key-driven move has no mouse event to redraw it.
  If Assigned(fLinker) then
    fLinker.TriggerDraw;
end;

function TvgToolManager.DoNavigationKey(var Key: Word; Shift: TShiftState; aDown: Boolean): Boolean;
begin
  Result := False;
  If not (fNavigationMode in [nmFly, nmWalk]) or not Assigned(fFirstPerson) then exit;
  // Alt combinations belong to the form (menus).
  If ssAlt in Shift then exit;

  // A mode streamed in from a DFM skipped the controller (csLoading).
  If fFirstPerson.Mode <> fNavigationMode then
    fFirstPerson.Mode := fNavigationMode;

  If aDown then
    Result := fFirstPerson.KeyDown(Key, Shift)
  else
    Result := fFirstPerson.KeyUp(Key, Shift);
end;

procedure TvgToolManager.DoFocusLost;
begin
  If Assigned(fFirstPerson) then
    fFirstPerson.ReleaseAll;
end;

procedure TvgToolManager.DispatchFlyGesture(Shift: TShiftState; aDeltaX, aDeltaY: Single);
begin
  If not Assigned(fFirstPerson) then exit;

  // The pan button pans, as in orbit mode - flying only: a pan would lift
  // a walker off the ground.
  If fPanButton in fMouseButtons then
  Begin
    If fNavigationMode = nmFly then
      DoCameraPan(aDeltaX, aDeltaY);
    exit;
  End;

  // Dolly button: forward/back.  aDeltaY is (scaled) pixels, dragging up
  // negative; a pixel moves a hundredth of a second's travel.
  If fDollyButton in fMouseButtons then
  Begin
    fFirstPerson.MoveForward(-aDeltaY * 0.01 * fFirstPerson.EffectiveSpeed);
    exit;
  End;

  If fOrbitButton in fMouseButtons then
    fFirstPerson.Look(aDeltaX, aDeltaY);
end;

// ---------------------------------------------------------------------------
//  Public helpers
// ---------------------------------------------------------------------------

procedure TvgToolManager.ClearSelection;
var
  Had : Boolean;
begin
  Had := Assigned(fSelectedObject) or (Assigned(fSelection) and (fSelection.Count > 0));
  fSelectedObject := nil;
  if Assigned(fSelection) then
    fSelection.Clear;
  if Assigned(fSelectedSets) then
    fSelectedSets.Clear;
  fDragPlaneValid := False;
  if Had then
    DoSelectionChanged;
end;

procedure TvgToolManager.ForgetObject(aObject: TvgObject);
var
  Was : Boolean;
begin
  if not Assigned(aObject) then Exit;

  Was := Assigned(fSelection) and (fSelection.Remove(aObject) >= 0);
  if fSelectedObject = aObject then
  begin
    fSelectedObject := nil;
    if Assigned(fSelection) and (fSelection.Count > 0) then
      fSelectedObject := fSelection.Last;
    fDragPlaneValid := False;
    Was := True;
  end;

  // A set selected whole stays so while any of its objects is selected.
  if Was then
    SelectionShrunk;

  if fMouseOverPtr = aObject then fMouseOverPtr := nil;
  if fMouseDownPtr = aObject then fMouseDownPtr := nil;
  if fMouseUpPtr   = aObject then fMouseUpPtr   := nil;

  if Assigned(fProjections) and fProjections.ContainsKey(aObject) then
  begin
    Dec(fProjectedVertices, Length(fProjections[aObject].Local));
    fProjections.Remove(aObject);
  end;

  if Was then
    DoSelectionChanged;
end;

procedure TvgToolManager.StoreGone(aStore: TvgObjectStore);
begin
  // Nothing held per store here; a descendant may override.
end;

procedure TvgToolManager.SceneCleared;
begin
  fSetDragging := False;
  fSetDragSets := nil;
  ClearSelection;
  if Assigned(fEnteredSet) then
  begin
    fEnteredSet := nil;
    DoEnteredChanged;
  end;
end;

procedure TvgToolManager.ObjectSetTransformChanged(aSet: TvgObjectSet; const aOld: TvgSetPlacement);
begin
  // Nothing recorded here; a descendant with an undo history overrides.
end;

procedure TvgToolManager.ObjectSetGone(aSet: TvgObjectSet);
var
  I : Integer;
begin
  for I := High(fSetDragSets) downto 0 do
    if fSetDragSets[I] = aSet then
    begin
      Delete(fSetDragSets, I, 1);
      Delete(fSetDragStart, I, 1);
    end;
  if Assigned(fSelectedSets) and (fSelectedSets.Remove(aSet) >= 0) then
    DoSelectionChanged;
  if fEnteredSet = aSet then
  begin
    fEnteredSet := nil;
    DoEnteredChanged;
  end;
end;

procedure TvgToolManager.ViewChanged(aPlane: Boolean);
begin
  // Nothing drawn in screen terms here; a descendant may override.
end;

// ---------------------------------------------------------------------------
//  Selection
// ---------------------------------------------------------------------------

procedure TvgToolManager.DoSelectionChanged;
begin
  if csDestroying in ComponentState then Exit;
  if Assigned(fOnSelectionChanged) then
    fOnSelectionChanged(Self);
end;

function TvgToolManager.GetSelectionCount: Integer;
begin
  Result := 0;
  if Assigned(fSelection) then
    Result := fSelection.Count;
end;

function TvgToolManager.GetSelection(Index: Integer): TvgObject;
begin
  Result := fSelection[Index];
end;

function TvgToolManager.IsSelected(aObject: TvgObject): Boolean;
begin
  Result := Assigned(aObject) and Assigned(fSelection) and (fSelection.IndexOf(aObject) >= 0);
end;

function TvgToolManager.SelectObject(aObject: TvgObject; aAdd: Boolean): Boolean;
begin
  Result := False;
  if not Assigned(aObject) or not Assigned(fScene) or not Assigned(fSelection) then Exit;
  if not fScene.IsLiveObject(aObject) then Exit;
  if not aObject.Selectable then Exit;

  if not aAdd then
  begin
    fSelection.Clear;
    fSelectedSets.Clear;
  end;
  if fSelection.IndexOf(aObject) < 0 then
    fSelection.Add(aObject);
  fSelectedObject := aObject;
  Result := True;
  DoSelectionChanged;
end;

procedure TvgToolManager.SelectObjects(const aObjects: array of TvgObject; aAdd: Boolean);
var
  I : Integer;
  O : TvgObject;
begin
  if not Assigned(fScene) or not Assigned(fSelection) then Exit;

  if not aAdd then
  begin
    fSelection.Clear;
    fSelectedSets.Clear;
    fSelectedObject := nil;
  end;

  AddToSelection(aObjects);
  // The last of aObjects that made it in.
  for I := High(aObjects) downto 0 do
  begin
    O := aObjects[I];
    if Assigned(O) and IsSelected(O) then
    begin
      fSelectedObject := O;
      Break;
    end;
  end;
  DoSelectionChanged;
end;

procedure TvgToolManager.DeselectObject(aObject: TvgObject);
begin
  if not IsSelected(aObject) then Exit;
  fSelection.Remove(aObject);
  // Its set is no longer selected whole.
  fSelectedSets.Remove(ObjectSetOf(aObject));
  SelectionShrunk;
  DoSelectionChanged;
end;

procedure TvgToolManager.ToggleSelected(aObject: TvgObject);
begin
  if IsSelected(aObject) then
    DeselectObject(aObject)
  else
    SelectObject(aObject, True);
end;

function TvgToolManager.AddToSelection(const aObjects: array of TvgObject): Boolean;
var
  Have : TDictionary<TvgObject, Boolean>;
  O    : TvgObject;
  I    : Integer;
begin
  Result := False;
  if not Assigned(fScene) or not Assigned(fSelection) then Exit;
  // A whole model can be thousands of objects: look them up in a hash, not
  // the list.
  Have := TDictionary<TvgObject, Boolean>.Create;
  try
    for O in fSelection do
      Have.AddOrSetValue(O, True);
    for I := 0 to High(aObjects) do
    begin
      O := aObjects[I];
      if Assigned(O) and not Have.ContainsKey(O) and fScene.IsLiveObject(O) and O.Selectable then
      begin
        fSelection.Add(O);
        Have.Add(O, True);
        Result := True;
      end;
    end;
  finally
    Have.Free;
  end;
end;

function TvgToolManager.RemoveFromSelection(const aObjects: array of TvgObject): Boolean;
var
  Drop : TDictionary<TvgObject, Boolean>;
  I    : Integer;
begin
  Result := False;
  if not Assigned(fSelection) or (Length(aObjects) = 0) then Exit;
  Drop := TDictionary<TvgObject, Boolean>.Create;
  try
    for I := 0 to High(aObjects) do
      if Assigned(aObjects[I]) then
        Drop.AddOrSetValue(aObjects[I], True);
    for I := fSelection.Count - 1 downto 0 do
      if Drop.ContainsKey(fSelection[I]) then
      begin
        fSelection.Delete(I);
        Result := True;
      end;
  finally
    Drop.Free;
  end;
end;

procedure TvgToolManager.SelectionShrunk;
var
  I, J  : Integer;
  S     : TvgObjectSet;
  Found : Boolean;
begin
  if Assigned(fSelectedObject) and not IsSelected(fSelectedObject) then
    fSelectedObject := nil;
  if not Assigned(fSelectedObject) and Assigned(fSelection) and (fSelection.Count > 0) then
    fSelectedObject := fSelection.Last;
  if not Assigned(fSelectedSets) then Exit;
  // A set with none of its objects selected any more is not selected.
  for I := fSelectedSets.Count - 1 downto 0 do
  begin
    S := fSelectedSets[I];
    Found := False;
    for J := 0 to fSelection.Count - 1 do
      if ObjectSetOf(fSelection[J]) = S then
      begin
        Found := True;
        Break;
      end;
    if not Found then
      fSelectedSets.Delete(I);
  end;
end;

// ---------------------------------------------------------------------------
//  Whole models
// ---------------------------------------------------------------------------

function TvgToolManager.ObjectSetOf(aObject: TvgObject): TvgObjectSet;
begin
  Result := nil;
  if Assigned(aObject) and Assigned(aObject.fDataStore) then
    Result := aObject.fDataStore.fObjectSet;
end;

function TvgToolManager.PicksWhole(aSet: TvgObjectSet): Boolean;
begin
  Result := Assigned(aSet) and aSet.PickWhole and (aSet <> fEnteredSet);
end;

function TvgToolManager.SetObjectsOf(aSet: TvgObjectSet): TArray<TvgObject>;
var
  St   : TvgObjectStore;
  I    : Integer;
  O    : TvgObject;
  List : TList<TvgObject>;
begin
  Result := nil;
  if not Assigned(aSet) or not Assigned(fScene) then Exit;
  List := TList<TvgObject>.Create;
  try
    for St in aSet.fStores do
      if Assigned(St) and Assigned(St.fObjects) then
        for I := 0 to St.fObjects.Count - 1 do
        begin
          O := St.fObjects[I];
          if Assigned(O) and O.Selectable and fScene.IsLiveObject(O) then
            List.Add(O);
        end;
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TvgToolManager.PickUnit(aObject: TvgObject; Shift: TShiftState;
                                 out aSet: TvgObjectSet): TArray<TvgObject>;
var
  S    : TvgObjectSet;
  All  : TArray<TvgObject>;
begin
  aSet := nil;
  Result := nil;
  if not Assigned(aObject) then Exit;
  Result := [aObject];
  if ssAlt in Shift then Exit;
  S := ObjectSetOf(aObject);
  if not PicksWhole(S) then Exit;
  All := SetObjectsOf(S);
  if Length(All) = 0 then Exit;
  aSet   := S;
  Result := All;
end;

function TvgToolManager.SelectPicked(aObject: TvgObject; Shift: TShiftState;
                                     aAdd, aToggle: Boolean): Boolean;
var
  S     : TvgObjectSet;
  Units : TArray<TvgObject>;
  O     : TvgObject;
  All   : Boolean;
begin
  Result := False;
  LeaveLevelsFor(aObject);
  if not Assigned(aObject) then
  begin
    if not (aAdd or aToggle) then
      ClearSelection;
    Exit;
  end;

  Units := PickUnit(aObject, Shift, S);
  if Length(Units) = 0 then Exit;

  if Assigned(S) then
  begin
    if aToggle and IsSetSelected(S) then
    begin
      DeselectSet(S);
      Exit;
    end;
    Result := SelectSet(S, aAdd or aToggle);
  end
  else if Length(Units) = 1 then
  begin
    if aToggle then
    begin
      ToggleSelected(aObject);
      Exit(IsSelected(aObject));
    end;
    Exit(SelectObject(aObject, aAdd));
  end
  else
  begin
    // A part made of several objects (a descendant's hierarchy).
    All := True;
    for O in Units do
      if not IsSelected(O) then
      begin
        All := False;
        Break;
      end;
    if aToggle and All then
    begin
      if RemoveFromSelection(Units) then
      begin
        SelectionShrunk;
        DoSelectionChanged;
      end;
      Exit;
    end;
    SelectObjects(Units, aAdd or aToggle);
    Result := SelectionCount > 0;
  end;

  // The part clicked is the one a drag holds on to.
  if Result and IsSelected(aObject) and (fSelectedObject <> aObject) then
  begin
    fSelectedObject := aObject;
    DoSelectionChanged;
  end;
end;

procedure TvgToolManager.SelectPickedObjects(const aObjects: array of TvgObject;
                                             Shift: TShiftState; aAdd: Boolean);
var
  I     : Integer;
  S     : TvgObjectSet;
  Units : TArray<TvgObject>;
  Sets  : TList<TvgObjectSet>;
  All   : TList<TvgObject>;
  O     : TvgObject;
begin
  if not Assigned(fScene) or not Assigned(fSelection) then Exit;
  Sets := TList<TvgObjectSet>.Create;
  All  := TList<TvgObject>.Create;
  try
    for I := 0 to High(aObjects) do
    begin
      O := aObjects[I];
      if not Assigned(O) then Continue;
      // A set already taken whole needs no second look.
      S := ObjectSetOf(O);
      if Assigned(S) and (Sets.IndexOf(S) >= 0) then Continue;
      Units := PickUnit(O, Shift, S);
      if Assigned(S) then
        Sets.Add(S);
      All.AddRange(Units);
    end;
    SelectObjects(All.ToArray, aAdd);
    for S in Sets do
      if fSelectedSets.IndexOf(S) < 0 then
        fSelectedSets.Add(S);
    if Sets.Count > 0 then
      DoSelectionChanged;
  finally
    All.Free;
    Sets.Free;
  end;
end;

function TvgToolManager.SelectSet(aSet: TvgObjectSet; aAdd: Boolean): Boolean;
var
  Units : TArray<TvgObject>;
begin
  Result := False;
  if not Assigned(aSet) or not Assigned(fScene) or not Assigned(fSelection) then Exit;
  Units := SetObjectsOf(aSet);
  if Length(Units) = 0 then Exit;

  if not aAdd then
  begin
    fSelection.Clear;
    fSelectedSets.Clear;
  end;
  AddToSelection(Units);
  if fSelectedSets.IndexOf(aSet) < 0 then
    fSelectedSets.Add(aSet);
  fSelectedObject := Units[High(Units)];
  Result := True;
  DoSelectionChanged;
end;

procedure TvgToolManager.DeselectSet(aSet: TvgObjectSet);
var
  Was : Boolean;
begin
  if not Assigned(aSet) or not Assigned(fSelectedSets) then Exit;
  Was := fSelectedSets.Remove(aSet) >= 0;
  if RemoveFromSelection(SetObjectsOf(aSet)) then
    Was := True;
  if not Was then Exit;
  SelectionShrunk;
  DoSelectionChanged;
end;

function TvgToolManager.IsSetSelected(aSet: TvgObjectSet): Boolean;
begin
  Result := Assigned(aSet) and Assigned(fSelectedSets) and (fSelectedSets.IndexOf(aSet) >= 0);
end;

function TvgToolManager.SelectedSetCount: Integer;
begin
  Result := 0;
  if Assigned(fSelectedSets) then
    Result := fSelectedSets.Count;
end;

function TvgToolManager.SelectedSets(Index: Integer): TvgObjectSet;
begin
  Result := fSelectedSets[Index];
end;

function TvgToolManager.SelectedSet: TvgObjectSet;
begin
  Result := nil;
  if Assigned(fSelectedSets) and (fSelectedSets.Count > 0) then
    Result := fSelectedSets.Last;
end;

procedure TvgToolManager.DoEnteredChanged;
begin
  if csDestroying in ComponentState then Exit;
  if Assigned(fOnEnteredChanged) then
    fOnEnteredChanged(Self);
end;

function TvgToolManager.EnterSet(aSet: TvgObjectSet): Boolean;
begin
  Result := False;
  if aSet = fEnteredSet then Exit(Assigned(aSet));
  if Assigned(aSet) then
  begin
    if not aSet.PickWhole then Exit;
    if not Assigned(fScene) or (aSet.Scene <> fScene) then Exit;
  end;
  fEnteredSet := aSet;
  // Inside it the set is no longer one thing; its objects stay selected.
  if Assigned(aSet) and Assigned(fSelectedSets) and (fSelectedSets.Remove(aSet) >= 0) then
    DoSelectionChanged;
  DoEnteredChanged;
  Result := Assigned(aSet);
end;

procedure TvgToolManager.LeaveSet;
begin
  EnterSet(nil);
end;

function TvgToolManager.LeaveLevel: Boolean;
var
  S : TvgObjectSet;
begin
  Result := Assigned(fEnteredSet);
  if not Result then Exit;
  S := fEnteredSet;
  LeaveSet;
  SelectSet(S);
end;

procedure TvgToolManager.LeaveLevelsFor(aObject: TvgObject);
begin
  if Assigned(fEnteredSet) and (ObjectSetOf(aObject) <> fEnteredSet) then
    LeaveSet;
end;

function TvgToolManager.DoDoubleClick(Shift: TShiftState; X, Y: Integer): Boolean;
var
  Obj : TvgObject;
  S   : TvgObjectSet;
begin
  Result := False;
  Obj := PickObject(X, Y);
  if not Assigned(Obj) then
  begin
    if Assigned(fEnteredSet) then
    begin
      LeaveSet;
      Result := True;
    end;
    Exit;
  end;

  LeaveLevelsFor(Obj);
  S := ObjectSetOf(Obj);
  if PicksWhole(S) and not (ssAlt in Shift) then
    Result := EnterSet(S)
  else if Assigned(fOnObjectDblClick) then
  begin
    fOnObjectDblClick(Self, Obj);
    Result := True;
  end;
end;

function TvgToolManager.DoKeyDown(var Key: Word; Shift: TShiftState): Boolean;
begin
  Result := inherited DoKeyDown(Key, Shift);
  if Result then Exit;
  if (Key = VGK_ESCAPE) and (Shift * [ssShift, ssCtrl, ssAlt] = []) then
    Result := LeaveLevel;
end;

procedure TvgToolManager.EndSetDrag;
var
  S : TvgObjectSet;
begin
  if not fSetDragging then Exit;
  fSetDragging := False;
  for S in fSetDragSets do
    S.EndTransformChange;
  fSetDragSets  := nil;
  fSetDragStart := nil;
end;

// ---------------------------------------------------------------------------
//  Picking on the CPU
// ---------------------------------------------------------------------------

function TvgScreenProjector.Project(const aLocal: TpvVector3D; out aX, aY, aDepth: Double): Boolean;
var
  C : TpvVector4D;
begin
  C := VP * TpvVector4D.Create(aLocal.x, aLocal.y, aLocal.z, 1.0);
  // w is the eye depth for a perspective camera, 1 for an orthographic one.
  Result := C.w > 1e-12;
  if not Result then
  begin
    aX := 0; aY := 0; aDepth := 0;
    Exit;
  end;
  aX     := (C.x / C.w + 1.0) * 0.5 * W;
  aY     := (C.y / C.w + 1.0) * 0.5 * H;
  aDepth := Fwd.Dot(aLocal) + DepthC;
end;

// Distance from P to segment AB on screen; aT is where along AB (0..1).
function vgScreenSegDist(PX, PY, AX, AY, BX, BY: Double; out aT: Double): Double;
var
  DX, DY, L2 : Double;
begin
  DX := BX - AX;
  DY := BY - AY;
  L2 := DX * DX + DY * DY;
  if L2 <= 0 then
    aT := 0
  else
    aT := EnsureRange(((PX - AX) * DX + (PY - AY) * DY) / L2, 0.0, 1.0);
  Result := Hypot(PX - (AX + aT * DX), PY - (AY + aT * DY));
end;

// Barycentric weights of P in triangle ABC on screen; False outside it (or
// for a triangle seen edge-on).
function vgScreenInTriangle(PX, PY, AX, AY, BX, BY, CX, CY: Double;
                            out aU, aV, aW: Double): Boolean;
var
  D : Double;
begin
  D := (BY - CY) * (AX - CX) + (CX - BX) * (AY - CY);
  Result := Abs(D) > 1e-12;
  if not Result then Exit;
  aU := ((BY - CY) * (PX - CX) + (CX - BX) * (PY - CY)) / D;
  aV := ((CY - AY) * (PX - CX) + (AX - CX) * (PY - CY)) / D;
  aW := 1.0 - aU - aV;
  Result := (aU >= 0) and (aV >= 0) and (aW >= 0);
end;

// Whether segment AB crosses or lies in the rectangle (Liang-Barsky).
function vgScreenSegInRect(AX, AY, BX, BY, X1, Y1, X2, Y2: Double): Boolean;
var
  T0, T1 : Double;

  function Clip(P, Q: Double): Boolean;
  var
    R : Double;
  begin
    Result := True;
    if P = 0 then
      Result := Q >= 0
    else
    begin
      R := Q / P;
      if P < 0 then
      begin
        if R > T1 then Result := False
        else if R > T0 then T0 := R;
      end
      else
      begin
        if R < T0 then Result := False
        else if R < T1 then T1 := R;
      end;
    end;
  end;

begin
  T0 := 0;
  T1 := 1;
  Result := Clip(-(BX - AX), AX - X1) and Clip(BX - AX, X2 - AX) and
            Clip(-(BY - AY), AY - Y1) and Clip(BY - AY, Y2 - AY);
end;

function TvgToolManager.MakeProjector(out aP: TvgScreenProjector): Boolean;
var
  Cam  : TvgCamera;
  W, H : Integer;
  Eye  : TvgEyeView;
begin
  Result := False;
  aP.W := 0; aP.H := 0;
  if not Assigned(fScene) then Exit;
  Cam := GetActiveCamera;
  if not Assigned(Cam) then Exit;
  if not GetViewportSize(W, H) or (W <= 0) or (H <= 0) then Exit;

  aP.W := W;
  aP.H := H;
  if GetInputEye(Eye) then
  begin
    aP.VP     := Eye.ViewProjection;
    // The view's own axis and eye: its third row is minus the direction.
    aP.Fwd    := TpvVector3D.Create(-Eye.View.RawComponents[0, 2], -Eye.View.RawComponents[1, 2],
                                    -Eye.View.RawComponents[2, 2]).Normalize;
    aP.DepthC := -Eye.View.RawComponents[3, 2];
  end
  else
  begin
    aP.VP     := Cam.GetViewProjectionMatrixForAspect(W / H, fScene.WorldOrigin);
    aP.Fwd    := Cam.ForwardVector.Normalize;
    aP.DepthC := aP.Fwd.Dot(fScene.WorldOrigin - Cam.Position);
  end;
  Result := True;
end;

function TvgToolManager.GetInputEye(out aEye: TvgEyeView): Boolean;
var
  A, B   : TvgEyeView;
  Planes : TvgFrustrumPlanes;
  Target : IvgGlobalDataTarget;
begin
  Result := Assigned(fScene) and Assigned(fRenderer) and Assigned(fLinker) and fLinker.StereoActive and
            Supports(fRenderer, IvgGlobalDataTarget, Target) and
            fScene.GetStereoViews(Target, A, B, Planes);
  if not Result then Exit;
  if fInputView = 0 then
    aEye := A
  else
    aEye := B;
end;

function TvgToolManager.WorldToScreen(const aWorld: TpvVector3D; out aX, aY: Double): Boolean;
var
  P : TvgScreenProjector;
  D : Double;
begin
  aX := 0; aY := 0;
  Result := MakeProjector(P) and P.Project(aWorld - fScene.WorldOrigin, aX, aY, D);
end;

function TvgToolManager.PointOnPlane(X, Y: Integer; const aNormal, aAnchor: TpvVector3D;
                                     out aWorld: TpvVector3D): Boolean;
begin
  Result := ScreenRayHitsPlane(X, Y, aNormal, aAnchor, aWorld);
end;

function TvgToolManager.PixelSizeAt(const aWorld: TpvVector3D): Double;
var
  Cam    : TvgCamera;
  SX, SY : Double;
  A, B   : TpvVector3D;
  IX, IY : Integer;
begin
  Result := 0;
  Cam := GetActiveCamera;
  if not Assigned(Cam) then Exit;
  if not WorldToScreen(aWorld, SX, SY) then Exit;

  // Two pixels ten apart, on the plane through aWorld facing the camera.
  IX := Round(SX);
  IY := Round(SY);
  if ScreenRayHitsPlane(IX, IY, Cam.ForwardVector, aWorld, A) and
     ScreenRayHitsPlane(IX + 10, IY, Cam.ForwardVector, aWorld, B) then
    Result := (B - A).Length / 10.0;
end;

function TvgToolManager.CanPick(aStore: TvgObjectStore; aObject: TvgObject): Boolean;
begin
  Result := Assigned(aObject) and (aObject.fObjIndex >= 0) and
            aObject.VisibleON and aObject.Selectable and
            aStore.IsVertexTypeSet(vdtPosition) and
            not aStore.IsObjectDeleted(aObject.fObjIndex) and
            (aStore.GetObjectVertexCount(aObject.fObjIndex) > 0);
end;

function TvgToolManager.ObjectScreenRect(const aP: TvgScreenProjector; aObject: TvgObject;
                                         out aX1, aY1, aX2, aY2: Double): Boolean;
var
  B       : TvgAABB;
  I       : Integer;
  C       : TpvVector3D;
  X, Y, D : Double;
begin
  // False when the box cannot rule the object out: no bounds, or a corner
  // behind the camera.
  Result := False;
  B := aObject.fDataStore.GetObjectLocalBounds(aObject.fObjIndex);
  if not B.Valid then Exit;

  for I := 0 to 7 do
  begin
    if (I and 1) = 0 then C.x := B.Min.x else C.x := B.Max.x;
    if (I and 2) = 0 then C.y := B.Min.y else C.y := B.Max.y;
    if (I and 4) = 0 then C.z := B.Min.z else C.z := B.Max.z;
    if not aP.Project(C, X, Y, D) then Exit;
    if I = 0 then
    begin
      aX1 := X; aX2 := X; aY1 := Y; aY2 := Y;
    end
    else
    begin
      aX1 := Min(aX1, X); aX2 := Max(aX2, X);
      aY1 := Min(aY1, Y); aY2 := Max(aY2, Y);
    end;
  end;
  Result := True;
end;

const
  // Vertices the projection cache may hold, all objects together (about 40
  // bytes each).  Past it the cache starts again.
  VG_MAX_PROJECTED_VERTICES = 8 * 1024 * 1024;

procedure TvgToolManager.ClearProjections;
begin
  if Assigned(fProjections) then
    fProjections.Clear;
  fProjectedVertices := 0;
end;

function TvgToolManager.ProjectObject(const aP: TvgScreenProjector; aObject: TvgObject): TvgObjectProjection;
var
  I, N  : Integer;
  Store : TvgObjectStore;
begin
  Store := aObject.fDataStore;

  // Still good: same object in the same place, nothing in its store changed,
  // same view.  The address alone could be a new object's, hence the rest.
  if fProjections.TryGetValue(aObject, Result) then
  begin
    if (Result.Store = Store) and (Result.ObjIndex = aObject.fObjIndex) and
       (Result.Stamp = Store.ChangeStamp) and (Result.W = aP.W) and (Result.H = aP.H) and
       CompareMem(@Result.VP, @aP.VP, SizeOf(aP.VP)) then
      Exit;
    Dec(fProjectedVertices, Length(Result.Local));
    fProjections.Remove(aObject);
  end;

  Result := TvgObjectProjection.Create;
  try
    Result.Store    := Store;
    Result.ObjIndex := aObject.fObjIndex;
    Result.Stamp    := Store.ChangeStamp;
    Result.VP       := aP.VP;
    Result.W        := aP.W;
    Result.H        := aP.H;
    Result.Local    := Store.GetObjectVertexPositions(aObject.fObjIndex);

    N := Length(Result.Local);
    SetLength(Result.SX, N);
    SetLength(Result.SY, N);
    SetLength(Result.SD, N);
    SetLength(Result.OK, N);
    for I := 0 to N - 1 do
      Result.OK[I] := aP.Project(TpvVector3D.Create(Result.Local[I].x, Result.Local[I].y,
                                                    Result.Local[I].z),
                                 Result.SX[I], Result.SY[I], Result.SD[I]);
  except
    Result.Free;
    raise;
  end;

  if fProjectedVertices + N > VG_MAX_PROJECTED_VERTICES then
    ClearProjections;
  fProjections.Add(aObject, Result);
  Inc(fProjectedVertices, N);
end;

function TvgToolManager.ProjectionPrims(aProj: TvgObjectProjection; aObject: TvgObject): Integer;
begin
  if not aProj.HasPrims then
  begin
    aProj.PrimSize := aObject.GetPrimitives(aProj.Prims);
    aProj.HasPrims := True;
  end;
  Result := aProj.PrimSize;
end;

function TvgToolManager.PickAt(X, Y: Integer; out aHit: TvgPickHit): Boolean;
var
  P                  : TvgScreenProjector;
  I, J, K, Q, N      : Integer;
  Store              : TvgObjectStore;
  Obj                : TvgObject;
  SX, SY, SD         : TArray<Double>;
  OK                 : TArray<Boolean>;
  Prim               : TArray<Integer>;
  R, PX, PY          : Double;
  X1, Y1, X2, Y2     : Double;
  Dist, Depth, T     : Double;
  U, V, W            : Double;
  A, B, C            : Integer;
  BestDist, BestDepth: Double;
  BestWorld          : TpvVector3D;
  Pts                : array[0..2] of TpvVector3D;
  Proj               : TvgObjectProjection;
  Loc                : TArray<TpvVector3>;

  function Better(aDist, aDepth: Double): Boolean;
  begin
    Result := (aHit.Obj = nil) or (aDist < BestDist - 1e-9) or
              ((Abs(aDist - BestDist) <= 1e-9) and (aDepth < BestDepth));
  end;

  procedure Take(aDist, aDepth: Double; const aWorld: TpvVector3D);
  begin
    aHit.Obj  := Obj;
    BestDist  := aDist;
    BestDepth := aDepth;
    BestWorld := aWorld;
  end;

  function LocalOf(aVertex: Integer): TpvVector3D;
  begin
    Result := TpvVector3D.Create(Loc[aVertex].x, Loc[aVertex].y, Loc[aVertex].z);
  end;

begin
  Result          := False;
  aHit.Obj        := nil;
  aHit.Pixels     := 0;
  aHit.Vertex     := -1;
  aHit.World      := TpvVector3D.Create(0, 0, 0);
  BestDist        := 0;
  BestDepth       := 0;
  if not MakeProjector(P) then Exit;

  R  := Max(fPickRadius, 0);
  PX := X;
  PY := Y;

  for I := 0 to fScene.SceneData.Count - 1 do
  begin
    Store := fScene.SceneData.Items[I];
    if not Assigned(Store) or (Store = fScene.fPreviewStore) then
      Continue;
    // A store the scene has hidden - a layer switched off.  A scene not
    // running on a device yet has every store inactive.
    if fScene.Active and not Store.Active then
      Continue;

    for J := 0 to Store.fObjects.Count - 1 do
    begin
      Obj := Store.fObjects.Items[J];
      if not CanPick(Store, Obj) then Continue;

      // Most objects are nowhere near the cursor: their bounds say so.
      if ObjectScreenRect(P, Obj, X1, Y1, X2, Y2) and
         ((PX < X1 - R) or (PX > X2 + R) or (PY < Y1 - R) or (PY > Y2 + R)) then
        Continue;

      Proj := ProjectObject(P, Obj);
      SX   := Proj.SX;
      SY   := Proj.SY;
      SD   := Proj.SD;
      OK   := Proj.OK;
      Loc  := Proj.Local;
      K    := ProjectionPrims(Proj, Obj);
      Prim := Proj.Prims;
      N    := Length(Prim) div K;

      for Q := 0 to N - 1 do
        case K of
          1:
            begin
              A := Prim[Q];
              if not OK[A] then Continue;
              Dist := Hypot(PX - SX[A], PY - SY[A]);
              if (Dist <= R) and Better(Dist, SD[A]) then
                Take(Dist, SD[A], LocalOf(A));
            end;
          2:
            begin
              A := Prim[2 * Q];
              B := Prim[2 * Q + 1];
              if not (OK[A] and OK[B]) then Continue;
              Dist  := vgScreenSegDist(PX, PY, SX[A], SY[A], SX[B], SY[B], T);
              Depth := SD[A] + (SD[B] - SD[A]) * T;
              if (Dist <= R) and Better(Dist, Depth) then
              begin
                Pts[0] := LocalOf(A);
                Pts[1] := LocalOf(B);
                Take(Dist, Depth, Pts[0] + (Pts[1] - Pts[0]) * T);
              end;
            end;
          3:
            begin
              A := Prim[3 * Q];
              B := Prim[3 * Q + 1];
              C := Prim[3 * Q + 2];
              if not (OK[A] and OK[B] and OK[C]) then Continue;
              if not vgScreenInTriangle(PX, PY, SX[A], SY[A], SX[B], SY[B],
                                        SX[C], SY[C], U, V, W) then
                Continue;
              // A surface only wins when no point or line is in range.
              Depth := U * SD[A] + V * SD[B] + W * SD[C];
              if Better(R, Depth) then
              begin
                Pts[0] := LocalOf(A);
                Pts[1] := LocalOf(B);
                Pts[2] := LocalOf(C);
                Take(R, Depth, Pts[0] * U + Pts[1] * V + Pts[2] * W);
              end;
            end;
        end;
    end;
  end;

  Result := Assigned(aHit.Obj);
  if not Result then Exit;

  aHit.Pixels := BestDist;
  aHit.World  := fScene.LocalToWorld(BestWorld);
  aHit.Vertex := NearestVertexOnScreen(aHit.Obj, X, Y, Dist);
end;

function TvgToolManager.PickObject(X, Y: Integer): TvgObject;
var
  H : TvgPickHit;
begin
  if PickAt(X, Y, H) then
    Result := H.Obj
  else
    Result := nil;
end;

function TvgToolManager.NearestVertexOnScreen(aObject: TvgObject; X, Y: Integer;
                                              out aPixels: Double): Integer;
var
  P          : TvgScreenProjector;
  Proj       : TvgObjectProjection;
  SX, SY     : TArray<Double>;
  OK         : TArray<Boolean>;
  I          : Integer;
  D          : Double;
begin
  Result  := -1;
  aPixels := 0;
  if not Assigned(aObject) or not Assigned(aObject.fDataStore) or (aObject.fObjIndex < 0) then Exit;
  if not MakeProjector(P) then Exit;

  Proj := ProjectObject(P, aObject);
  SX   := Proj.SX;
  SY   := Proj.SY;
  OK   := Proj.OK;
  for I := 0 to High(OK) do
    if OK[I] then
    begin
      D := Hypot(X - SX[I], Y - SY[I]);
      if (Result < 0) or (D < aPixels) then
      begin
        Result  := I;
        aPixels := D;
      end;
    end;
end;

function TvgToolManager.ObjectsInRect(X1, Y1, X2, Y2: Integer): TArray<TvgObject>;
var
  P                  : TvgScreenProjector;
  I, J, K, Q, N, M   : Integer;
  Store              : TvgObjectStore;
  Obj                : TvgObject;
  Proj               : TvgObjectProjection;
  SX, SY             : TArray<Double>;
  OK                 : TArray<Boolean>;
  Prim               : TArray<Integer>;
  L, T, Rt, Bm       : Double;
  BX1, BY1, BX2, BY2 : Double;
  Hit                : Boolean;
  A, B               : Integer;
  Res                : TList<TvgObject>;
begin
  Result := nil;
  if not MakeProjector(P) then Exit;

  L  := Min(X1, X2);  Rt := Max(X1, X2);
  T  := Min(Y1, Y2);  Bm := Max(Y1, Y2);

  Res := TList<TvgObject>.Create;
  try
    for I := 0 to fScene.SceneData.Count - 1 do
    begin
      Store := fScene.SceneData.Items[I];
      if not Assigned(Store) or (Store = fScene.fPreviewStore) then
        Continue;
      if fScene.Active and not Store.Active then
        Continue;

      for J := 0 to Store.fObjects.Count - 1 do
      begin
        Obj := Store.fObjects.Items[J];
        if not CanPick(Store, Obj) then Continue;
        if ObjectScreenRect(P, Obj, BX1, BY1, BX2, BY2) and
           ((BX2 < L) or (BX1 > Rt) or (BY2 < T) or (BY1 > Bm)) then
          Continue;

        Proj := ProjectObject(P, Obj);
        SX   := Proj.SX;
        SY   := Proj.SY;
        OK   := Proj.OK;

        // A vertex in the box...
        Hit := False;
        for M := 0 to High(OK) do
          if OK[M] and (SX[M] >= L) and (SX[M] <= Rt) and (SY[M] >= T) and (SY[M] <= Bm) then
          begin
            Hit := True;
            Break;
          end;

        // ...or an edge through it.
        if not Hit then
        begin
          K    := ProjectionPrims(Proj, Obj);
          Prim := Proj.Prims;
          if K > 1 then
          begin
            N := Length(Prim) div K;
            for Q := 0 to N - 1 do
            begin
              for M := 0 to K - 1 do
              begin
                A := Prim[K * Q + M];
                B := Prim[K * Q + ((M + 1) mod K)];
                if OK[A] and OK[B] and
                   vgScreenSegInRect(SX[A], SY[A], SX[B], SY[B], L, T, Rt, Bm) then
                begin
                  Hit := True;
                  Break;
                end;
                if K = 2 then Break;   // a segment has one edge
              end;
              if Hit then Break;
            end;
          end;
        end;

        if Hit then
          Res.Add(Obj);
      end;
    end;
    Result := Res.ToArray;
  finally
    Res.Free;
  end;
end;

// ---------------------------------------------------------------------------
//  Zoom to all data
// ---------------------------------------------------------------------------

function TvgToolManager.GetViewportAspectRatio: Double;
  Var W, H : Integer;
begin
  If Assigned(fRenderer) and Assigned(fRenderer.Linker) and
     fRenderer.Linker.StereoActive then
    Result := fRenderer.GetViewportAspect     // one eye's, not the window's
  else
  If GetViewportSize(W, H) and (H > 0) then
    Result := W / H
  else
  If Assigned(fRenderer) then
    // No surface yet - during start-up, say.  The renderer reads the swap
    // chain instead, which may already be sized.
    Result := fRenderer.GetViewportAspect
  else
    Result := 1.0;   // square: the same safe default GetViewportAspect uses

  If Result <= 0 then
    Result := 1.0;
end;

function TvgToolManager.ZoomAll(aMargin: Double): Boolean;
  Var Cam       : TvgCamera;
      BMin,BMax : TpvVector3D;
begin
  Result := False;

  Cam := GetActiveCamera;
  If not Assigned(Cam) then exit;
  If not Assigned(fScene) then exit;

  // World coordinates in double - the space the camera works in.
  If not fScene.GetDataBounds(BMin, BMax) then exit;

  Result := Cam.ZoomAll(BMin, BMax, GetViewportAspectRatio, aMargin);
end;

function TvgToolManager.ZoomAllLookDown(aMargin: Double): Boolean;
  Var Cam       : TvgCamera;
      BMin,BMax : TpvVector3D;
begin
  Result := False;

  Cam := GetActiveCamera;
  If not Assigned(Cam) then exit;
  If not Assigned(fScene) then exit;

  If not fScene.GetDataBounds(BMin, BMax) then exit;

  Result := Cam.ZoomAllLookDown(BMin, BMax, GetViewportAspectRatio, aMargin);
end;

function TvgToolManager.ZoomAllPlanView(aMargin: Double): Boolean;
  Var Cam       : TvgCamera;
      BMin,BMax : TpvVector3D;
begin
  Result := False;

  Cam := GetActiveCamera;
  If not Assigned(Cam) then exit;
  If not Assigned(fScene) then exit;

  If not fScene.GetDataBounds(BMin, BMax) then exit;

  // Switch the projection BEFORE fitting: TvgCamera.FitToBounds reads
  // ProjectionType to decide whether it is solving for a distance or for an
  // orthographic extent, so doing it the other way round would fit the camera
  // as a perspective one and then change the projection out from under it.
  Cam.ProjectionType := ptOrthographic;

  Result := Cam.ZoomAllLookDown(BMin, BMax, GetViewportAspectRatio, aMargin);
end;

// ---------------------------------------------------------------------------
//  Private helpers
// ---------------------------------------------------------------------------

function TvgToolManager.GetActiveCamera: TvgCamera;
begin
  Result := nil;
  If not Assigned(fScene) then exit;
  If not Assigned(fScene.Cameras) then exit;
  Result := fScene.Cameras.GetActiveCamera;
end;

function TvgToolManager.GetCurrentFrameIndex: TvkUint32;
begin
  Result := 0;
  If Assigned(fLinker) then
    Result := TvkUint32(Max(0, fLinker.PresentFrameIndex));
end;

function TvgToolManager.GetDragPlaneNormal: TpvVector3D;
begin
  // DragPlaneAxis follows TvgWorldPlane, so "horizontal" is the ground plane
  // in whichever world axis convention is active.
  case fDragPlaneAxis of
    1 : Result := vgPlaneNormal(wpFront);     // vertical, facing the default camera
    2 : Result := vgPlaneNormal(wpSide);      // vertical, facing +X
  else
    Result := vgPlaneNormal(wpHorizontal);    // ground plane
  end;
end;

function TvgToolManager.GetDragPlaneAnchor: TpvVector3D;
begin
  // Was the world origin (0,0,0).  With survey coordinates that is a plane
  // at elevation 0 through the grid origin, possibly hundreds of kilometres
  // from the data; the scene's WorldOrigin sits in the middle of it.
  if Assigned(fScene) then
    Result := fScene.WorldOrigin
  else
    Result := TpvVector3D.Create(0, 0, 0);
end;

function TvgToolManager.ScreenRayHitsPlane(aX, aY: Integer;
                                            const aPlaneNormal: TpvVector3D;
                                            const aPlanePoint:  TpvVector3D;
                                            out   aHitPoint:    TpvVector3D): Boolean;
  Var
    Cam   : TvgCamera;
    Ray   : TpvVector3D;
    Orig  : TpvVector3D;
    Eye   : TvgEyeView;
    W, H  : Integer;
    Denom : Double;
    T     : Double;
    Diff  : TpvVector3D;
begin
  Result    := False;
  aHitPoint := TpvVector3D.Create(0, 0, 0);

  Cam := GetActiveCamera;
  If not Assigned(Cam) then exit;
  If not GetViewportSize(W, H) then exit;
  If (W <= 0) or (H <= 0) then exit;

  // The ray's own origin, not Cam.Position: for an orthographic camera every
  // pixel's ray starts somewhere different.
  if GetInputEye(Eye) then
  begin
    Eye.Ray(aX / W, aY / H, Orig, Ray);
    Orig := Orig + fScene.WorldOrigin;
  end
  else
    Ray := Cam.ScreenToWorldRay(aX, aY, W, H, Orig);

  // Ray�plane intersection:  t = dot(planePoint - rayOrigin, planeNormal)
  //                              / dot(ray, planeNormal)
  Denom := aPlaneNormal.x * Ray.x +
           aPlaneNormal.y * Ray.y +
           aPlaneNormal.z * Ray.z;

  If Abs(Denom) < 1e-6 then exit;  // Ray nearly parallel to plane

  Diff.x := aPlanePoint.x - Orig.x;
  Diff.y := aPlanePoint.y - Orig.y;
  Diff.z := aPlanePoint.z - Orig.z;

  T := (aPlaneNormal.x * Diff.x +
        aPlaneNormal.y * Diff.y +
        aPlaneNormal.z * Diff.z) / Denom;

  If T < 0 then exit;  // Intersection behind camera

  aHitPoint.x := Orig.x + Ray.x * T;
  aHitPoint.y := Orig.y + Ray.y * T;
  aHitPoint.z := Orig.z + Ray.z * T;

  // On an axis-aligned plane the hit's own coordinate is the plane's, exactly:
  // computed, it carries rounding (1e-17 off a plane at 0), and points meant
  // to be at one elevation would then differ in their last bits.
  If Abs(aPlaneNormal.x) = 1 then aHitPoint.x := aPlanePoint.x;
  If Abs(aPlaneNormal.y) = 1 then aHitPoint.y := aPlanePoint.y;
  If Abs(aPlaneNormal.z) = 1 then aHitPoint.z := aPlanePoint.z;
  Result := True;
end;

// ---------------------------------------------------------------------------
//  DispatchCameraGesture
//  Centralises the logic: which button + shift ? which camera action.
//  Called from DoMouseMove with the scaled pixel deltas.
// ---------------------------------------------------------------------------
procedure TvgToolManager.DispatchCameraGesture(Shift: TShiftState;
                                                aDeltaX, aDeltaY: Single);
begin
  If fNavigationMode in [nmFly, nmWalk] then
  Begin
    DispatchFlyGesture(Shift, aDeltaX, aDeltaY);
    exit;
  End;

  // Shift+button or middle button ? pan
  If (fPanButton in fMouseButtons) or
     ((fOrbitButton in fMouseButtons) and (ssShift in Shift)) then
  Begin
    DoCameraPan(aDeltaX, aDeltaY);
    exit;
  End;

  // Ctrl+button or dolly button ? dolly
  If (fDollyButton in fMouseButtons) or
     ((fOrbitButton in fMouseButtons) and (ssCtrl in Shift)) then
  Begin
    DoCameraDolly(aDeltaY);
    exit;
  End;

  // Orbit button (plain) ? orbit
  If fOrbitButton in fMouseButtons then
    DoCameraOrbit(aDeltaX, aDeltaY);
end;

// ---------------------------------------------------------------------------
//  Camera operations
// ---------------------------------------------------------------------------

procedure TvgToolManager.DoCameraOrbit(aDeltaX, aDeltaY: Single);
  Var Cam : TvgCamera;
begin
  Cam := GetActiveCamera;
  If not Assigned(Cam) then exit;
  // Orbit: yaw = horizontal mouse, pitch = vertical mouse.
  // Sensitivity is already baked into the delta by the caller.
  // Camera yaw uses the opposite sign from screen-space X: dragging right
  // should rotate the view toward the right, as in the usual orbit control.
  Cam.Orbit(-aDeltaX, aDeltaY, True);
end;

procedure TvgToolManager.DoCameraPan(aDeltaX, aDeltaY: Single);
  Var Cam : TvgCamera;
begin
  Cam := GetActiveCamera;
  If not Assigned(Cam) then exit;
  // TvgCamera.Pan already scales by distance * 0.01 internally,
  // so we pass the raw (sensitivity-scaled) pixel delta.
  Cam.Pan(aDeltaX, aDeltaY);
end;

procedure TvgToolManager.DoCameraDolly(aDelta: Single);
  Var Cam : TvgCamera;
begin
  Cam := GetActiveCamera;
  If not Assigned(Cam) then exit;
  // aDelta: positive = forward into the scene.  A fixed world distance per
  // pixel crawls on a large model and leaps past a small one, so the drag
  // scales the distance to the target instead, by Exp(-aDelta * 0.01 *
  // DollySensitivity).  Zoom sets distance * (1 - D * 0.1), hence D.
  Cam.Zoom(10 * (1 - Exp(-aDelta * 0.01 * fDollySensitivity)));
end;

procedure TvgToolManager.DoCameraZoom(aWheelDelta: Integer);
  Var Cam        : TvgCamera;
      NormDelta  : Single;
begin
  Cam := GetActiveCamera;
  If not Assigned(Cam) then exit;
  // Standard Windows wheel: 120 units per notch.
  // TvgCamera.Zoom uses (1 - delta * 0.1), so 1 notch ? 10% distance change.
  NormDelta := aWheelDelta / 120.0;
  Cam.Zoom(NormDelta);
end;

// ---------------------------------------------------------------------------
//  Object operations
// ---------------------------------------------------------------------------

procedure TvgToolManager.DoPickObject(aFrameIndex: TvkUint32; Shift: TShiftState; X, Y: Integer);
  Var
    Obj       : TvgObject;
    PlaneNorm : TpvVector3D;
    W, H      : Integer;

begin
  If not Assigned(fLinker)           then exit;
  If not Assigned(fRenderer)         then exit;
  If not Assigned(fScene)            then exit;

  // A captured drag can report positions outside the viewport; there is no
  // object-ID pixel to read there.
  If not GetViewportSize(W, H)       then exit;
  If (X < 0) or (Y < 0) or (X >= W) or (Y >= H) then exit;

  // Query the object-ID storage image at this pixel
  if fLinker.StereoActive then
    Obj := fRenderer.GetObjectInView(aFrameIndex, Shift, fInputView, X, Y)
  else
    Obj := fRenderer.GetObjectAtLocation(aFrameIndex, Shift, X, Y);

  If Assigned(Obj) then
  Begin

    If Assigned(Obj) and Obj.Selectable then
    Begin
      // The whole model, or the part (see PickUnit).
      SelectPicked(Obj, Shift);

      // Pre-compute the world-space hit point on the drag plane so that
      // DoDragObject can track deltas without per-frame camera queries.
      PlaneNorm       := GetDragPlaneNormal;
      fDragPlaneValid := ScreenRayHitsPlane(X, Y, PlaneNorm,
                                             GetDragPlaneAnchor,
                                             fDragStartHitPt);

      If Assigned(fOnObjectPicked) then
        fOnObjectPicked(Self, fSelectedObject);
    End;
  End
  else
  Begin
    // Clicked on background - deselect, and leave what was entered.
    SelectPicked(nil, Shift);
  End;
end;

procedure TvgToolManager.DoDragObject(X, Y: Integer);
  Var
    PlaneNorm : TpvVector3D;
    HitPoint  : TpvVector3D;
    NewPos    : TpvVector3D;
    I         : Integer;
begin
  If not Assigned(fSelectedObject) then exit;
  If not fDragPlaneValid           then exit;

  PlaneNorm := GetDragPlaneNormal;

  // A whole model held: the sets selected whole move, by their Transform -
  // one undoable change each when the drag ends (EndSetDrag).
  If IsSetSelected(ObjectSetOf(fSelectedObject)) then
  Begin
    If not ScreenRayHitsPlane(X, Y, PlaneNorm, fDragStartHitPt, HitPoint) then exit;
    If not fSetDragging then
    Begin
      fSetDragging  := True;
      fSetDragSets  := fSelectedSets.ToArray;
      SetLength(fSetDragStart, Length(fSetDragSets));
      For I := 0 to High(fSetDragSets) do
      Begin
        fSetDragSets[I].BeginTransformChange;
        fSetDragStart[I] := fSetDragSets[I].Transform.Position;
      End;
    End;
    For I := 0 to High(fSetDragSets) do
      fSetDragSets[I].Transform.Position := fSetDragStart[I] + (HitPoint - fDragStartHitPt);
    exit;
  End;

  // Re-intersect the current mouse ray with the same drag plane.
  // fDragStartHitPt is used as the plane anchor so the plane stays fixed.
  If ScreenRayHitsPlane(X, Y, PlaneNorm, fDragStartHitPt, HitPoint) then
  Begin
    // Translate: new position = start position + movement delta on plane
    NewPos.x := fDragStartHitPt.x + (HitPoint.x - fDragStartHitPt.x);
    NewPos.y := fDragStartHitPt.y + (HitPoint.y - fDragStartHitPt.y);
    NewPos.z := fDragStartHitPt.z + (HitPoint.z - fDragStartHitPt.z);

    // The handler receives the running world position.
    // It should apply:  object.translate(newPos - lastPos) on each call, or
    // store the initial vertex centroid and set absolute position.
    If Assigned(fOnObjectMoved) then
      fOnObjectMoved(Self, fSelectedObject, NewPos);
  End;
end;

procedure TvgToolManager.DoAddObjectRequest(X, Y: Integer);
  Var
    PlaneNorm : TpvVector3D;
    HitPoint  : TpvVector3D;
begin
  PlaneNorm := GetDragPlaneNormal;
  If ScreenRayHitsPlane(X, Y, PlaneNorm, GetDragPlaneAnchor, HitPoint) then
  Begin
    If Assigned(fOnObjectAddReq) then
      fOnObjectAddReq(Self, HitPoint);
  End;
end;

// ---------------------------------------------------------------------------
//  Virtual mouse handler overrides
// ---------------------------------------------------------------------------

function TvgToolManager.ToolMouseDown(aButton: TvgMouseButton; Shift: TShiftState; X, Y: Integer): Boolean;
begin
  Result := False;
end;

function TvgToolManager.ToolMouseMove(Shift: TShiftState; X, Y: Integer): Boolean;
begin
  Result := False;
end;

function TvgToolManager.ToolMouseUp(aButton: TvgMouseButton; Shift: TShiftState; X, Y: Integer): Boolean;
begin
  Result := False;
end;

function TvgToolManager.ToolMouseWheel(Shift: TShiftState; WheelDelta: Integer): Boolean;
begin
  Result := False;
end;

procedure TvgToolManager.DoMouseDown(aButton: TvgMouseButton; Shift: TShiftState; X, Y: Integer);
begin

  fMouseState.ButtonON   := True;
  fMouseState.ButtonDown := aButton;
  If fMouseState.CaptureMouse then
  Begin
    fMouseState.MouseCaptured:=True;


  End;

  // In the form designer only the camera moves (see DesignNavigation on
  // the window): no tool, no pick.
  If csDesigning in ComponentState then
    exit;

  // A double-click enters a whole model (or opens a part: OnObjectDblClick).
  // The press then goes on as usual, picking inside what was entered.
  If (aButton = vgmbLeft) and (ssDouble in Shift) and (fToolMode = TMM_OBJECT_EDIT) then
    DoDoubleClick(Shift, X, Y);

  // A descendant's tool first; what it leaves falls through to the camera.
  If ToolMouseDown(aButton, Shift, X, Y) then
    exit;




  case fToolMode of

    TMM_CAMERA:
      ; // Camera dragging starts on MouseMove; nothing to do on Down.

    TMM_OBJECT_EDIT:
    begin
      // In object-edit mode, a left-button press picks an object immediately
      // (so we have selection before any drag begins).
      If aButton = vgmbLeft then
      Begin
        case fActionMode of
          TAM_OBJECT_SELECT,
          TAM_OBJECT_MOVE:
            DoPickObject(GetCurrentFrameIndex, Shift, X, Y);

          TAM_OBJECT_ADD:
            ; // Handled on MouseUp so accidental micro-moves don't trigger

          TAM_CAMERA_ORBIT,
          TAM_CAMERA_PAN,
          TAM_CAMERA_DOLLY:
            ; // Camera-gesture sub-modes - handled in DoMouseMove
        end;
      End;
    end;
  end;
end;

procedure TvgToolManager.DoMouseMove(Shift: TShiftState; X, Y: Integer);
  Var
    dX, dY : Single;
begin

  // In the form designer every held-button drag is a camera gesture,
  // whatever the ActionMode: nothing is selected or edited there.
  If csDesigning in ComponentState then
  Begin
    If fMouseButtons = [] then exit;
    dX := (X - fLastMouseX) * fMouseSensitivity;
    dY := (Y - fLastMouseY) * fMouseSensitivity;
    If (dX <> 0.0) or (dY <> 0.0) then
      DispatchCameraGesture(Shift, dX, dY);
    exit;
  End;

  // A descendant's tool sees every move, button or not, so it can follow
  // the cursor between clicks.
  If ToolMouseMove(Shift, X, Y) then
    exit;

  // Mouse movement without a held button is not a camera gesture.  The base
  // manager tracks buttons across down/move/up events, which also works when
  // the platform's Shift state omits a button during captured movement.
  If fMouseButtons = [] then exit;

  // Scale pixel deltas by global sensitivity
  dX := (X - fLastMouseX) * fMouseSensitivity;
  dY := (Y - fLastMouseY) * fMouseSensitivity;

  If (dX = 0.0) and (dY = 0.0) then exit;

  DoCameraDrag(Shift, dX, dY, X, Y);
end;

procedure TvgToolManager.DoCameraDrag(Shift: TShiftState; aDeltaX, aDeltaY: Single; X, Y: Integer);
begin
  case fToolMode of

    TMM_CAMERA:
      DispatchCameraGesture(Shift, aDeltaX, aDeltaY);

    TMM_OBJECT_EDIT:
    begin
      case fActionMode of

        TAM_CAMERA_ORBIT,
        TAM_CAMERA_PAN,
        TAM_CAMERA_DOLLY:
          // Camera gesture sub-modes used while staying in OBJECT_EDIT
          DispatchCameraGesture(Shift, aDeltaX, aDeltaY);

        TAM_OBJECT_SELECT:
          // Selection is click-only; allow camera pan with middle button
          If fPanButton in fMouseButtons then
            DoCameraPan(aDeltaX, aDeltaY);

        TAM_OBJECT_MOVE:
        Begin
          If (fOrbitButton in fMouseButtons) and Assigned(fSelectedObject) then
            // Left drag on a selected object - move it
            DoDragObject(X, Y)
          else
            // Otherwise treat as camera gesture (pan/dolly with other buttons)
            DispatchCameraGesture(Shift, aDeltaX, aDeltaY);
        End;

        TAM_OBJECT_ADD:
          // Allow camera panning while hovering in add mode
          If fPanButton in fMouseButtons then
            DoCameraPan(aDeltaX, aDeltaY);

      end;  // case fActionMode
    end;    // TMM_OBJECT_EDIT

  end;  // case fToolMode
end;

procedure TvgToolManager.DoMouseUp(aButton: TvgMouseButton;
                                    Shift: TShiftState; X, Y: Integer);
begin
  If csDesigning in ComponentState then
    exit;

  If ToolMouseUp(aButton, Shift, X, Y) then
    exit;

  case fToolMode of

    TMM_OBJECT_EDIT:
    begin
      // Fire add-request on left-button release only when no drag occurred
      If (aButton = vgmbLeft) and
         (fActionMode = TAM_OBJECT_ADD) and
         (not fIsDragging) then
        DoAddObjectRequest(X, Y);

      // Reset drag plane validity when button is released
      If aButton = vgmbLeft then
      Begin
        fDragPlaneValid := False;
        EndSetDrag;
      End;
    end;
  end;
end;

procedure TvgToolManager.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer);
begin
  // A descendant's tool first (Add Line sets the camera plane's depth with
  // it); otherwise the wheel zooms, whatever the mode.  In the form
  // designer only the zoom.
  If not (csDesigning in ComponentState) and
     ToolMouseWheel(Shift, WheelDelta) then
    exit;

  // Flying or walking, the wheel sets the speed: zooming towards a target
  // means nothing when the view turns about the eye.
  If (fNavigationMode in [nmFly, nmWalk]) and Assigned(fFirstPerson) then
  Begin
    fFirstPerson.Wheel(WheelDelta);
    exit;
  End;

  DoCameraZoom(WheelDelta);
  ViewChanged;
end;



{ TvgRenderEngine }

procedure TvgRenderEngine.VaildateGlobalResources;

//called in Create
 var     DI   : TvgDescriptorItem;
           DA  :TvgDescriptorArray;
         FC : Integer;
         GI : Integer;
   NextFree : Integer;

    // Freeing the item frees its descriptor too.  The engine is inactive
    // here (every caller deactivates first), so nothing holds it.
    Procedure RemoveGlobal(const aName: String);
      Var RI : TvgDescriptorItem;
    Begin
      RI := fGlobalRes.GetDescriptorItem(aName);
      If not assigned(RI) then exit;
      If assigned(fObjectIDBuffer) and (RI.Descriptor = fObjectIDBuffer) then
        fObjectIDBuffer := nil;
      If assigned(fObjectIDImage) and (RI.Descriptor = fObjectIDImage) then
        fObjectIDImage := nil;
      RI.Free;
    End;

    Procedure SetUpForStorageImage;
       var     SI  : TvgDescriptorArray_StorageImage;
               SID : TvgDescriptor_Data_StorageImage;

    Begin
    //tidy up
        DI := fGlobalRes.GetDescriptorItem(GlobalObjectIDDescriptorBuf);
        if Assigned(DI) and assigned(fObjectIDBuffer) and (fObjectIDBuffer.ClassType = DI.ClassType) then
           FreeAndNil(fObjectIDBuffer);   //will free from TCollection

        DI := fGlobalRes.GetDescriptorItem(GlobalObjectIDDescriptorImg);
        If not assigned(DI) then
          DI               := fGlobalRes.Descriptors.Add ;

        if Assigned(DI) and
           (DI.Descriptor is TvgDescriptorArray_SB_2UI)
           and assigned(fObjectIDBuffer) then
        Begin
          fObjectIDBuffer.free;
          fObjectIDBuffer:=nil;
        End;

        If assigned(DI) then
        Begin
          DI.Name          := GlobalObjectIDDescriptorImg;
          If assigned(fLinker) then
              DI.Device    := fLinker.ScreenDevice;

          DI.DescriptorName := TvgDescriptorArray_StorageImage.GetPropertyName;
          DA:= DI.Descriptor;

          If assigned(DA) then
          Begin

            DA.ResourceType := RT_STORAGEIMAGE;
            DA.DataFlow     := [DF_DOWN, DF_SAMPLING];
            DA.SetStageFlags(TVkShaderStageFlags(VK_SHADER_STAGE_FRAGMENT_BIT));
            DA.FrameCount   := FC;
            DA.BindingMode  := vgdbmSingle;

            If DA is TvgDescriptorArray_StorageImage then
            Begin
              SI := TvgDescriptorArray_StorageImage(DA);
              SI.ImageFormat := R32G32_UINT;

              SID := TvgDescriptor_Data_StorageImage.Create;

           //   image width  set to swap chain size with WindowSync ON
              SID.WindowSync  := True;
              SID.PixelSample := True;
              SID.PixRadius   := psr_1x1;

              if SI.AddStorageImage(SID) < 0 then
              Begin
                SID.Free;
                raise EInvalidOperation.Create(
                  'Unable to create the global ObjectID storage image descriptor');
              End;
              fObjectIDImage := SI;

            End;
          end;
        End;

        DI := fGlobalRes.GetDescriptorItem(GlobalObjectIDDescriptorImg);
        if Assigned(DI) and
           (DI.Descriptor is TvgDescriptorArray_StorageImage) then
          fObjectIDImage := TvgDescriptorArray_StorageImage(DI.Descriptor);

    End;

    Procedure SetUpForStorageBuffer;
      Var SB:TvgDescriptorArray_SB_2UI;
          DD:TvgDescriptorData_SB_2UI;

    Begin

    //tidy up
        DI := fGlobalRes.GetDescriptorItem(GlobalObjectIDDescriptorImg);
        if Assigned(DI) and assigned(fObjectIDImage) and  (fObjectIDImage.ClassType = DI.ClassType) then
           FreeAndNil(fObjectIDImage);

        DI := fGlobalRes.GetDescriptorItem(GlobalObjectIDDescriptorBuf);
        If not assigned(DI) then
          DI               := fGlobalRes.Descriptors.Add ;


        If assigned(DI) then
        Begin
          DI.Name          := GlobalObjectIDDescriptorBuf;
          If assigned(fLinker) then
              DI.Device    := fLinker.ScreenDevice;

          DI.DescriptorName := TvgDescriptorArray_SB_2UI.GetPropertyName;
          DA:= DI.Descriptor;

          If assigned(DA) then
          Begin

            DA.ResourceType := RT_SELECTVEC2;
            DA.DataFlow     := [ DF_DOWN, DF_SAMPLING];
            DA.SetStageFlags(TVkShaderStageFlags(VK_SHADER_STAGE_FRAGMENT_BIT));
            DA.FrameCount   := FC;
            DA.BindingMode  := vgdbmSingle;

            If DA is TvgDescriptorArray_SB_2UI then
            Begin

              SB := TvgDescriptorArray_SB_2UI(DA);

              DD := SB.AddBuffer;
              If assigned(DD) then
              Begin
                DD.WindowSync := True;   //important to track render window size
                DD.SamplingON := True;
              //  DD.SamplingDimension :=  esdGrid2D;   not needed

              End;


            End;
          end;
        End;

        DI := fGlobalRes.GetDescriptorItem(GlobalObjectIDDescriptorBuf);
        if Assigned(DI) and
           (DI.Descriptor is TvgDescriptorArray_SB_2UI) then
        Begin
          fObjectIDBuffer := TvgDescriptorArray_SB_2UI(DI.Descriptor);
        end;



    End;


begin
  CustomAssert(assigned(fGlobalRes),'Global Resource not assigned',Self);

  fObjectIDImage :=nil;
  fObjectIDBuffer:=nil;
  fLightsBuffer  :=nil;
  fShadowMatrix  :=nil;
  fShadowMap     :=nil;
  fEnvMap        :=nil;
  fEnvParams     :=nil;

  //simple Model/View/Proj Matrix
  //Should to the initial Model/View/Project multiplation in Dpouble precision in CPU
  If assigned(fLinker) then
  Begin
    FC:= fLinker.FrameCount  ;
  end else
    FC:=MaxFramesInFlight;


  ValidateViewProjectionDescriptor;
  ValidateLightsDescriptor;
  ValidateShadowDescriptors;
  ValidateEnvironmentDescriptors;


  If SelectON  then     //all OK
  Begin

    Case fFlags.SelectMode of
       smImageBuffer  :  SetUpForStorageImage;
       smStorageBuffer:  SetUpForStorageBuffer;
       smCustom: Begin
       End;
    End;

  end;

  // Only the current mode's object-ID target stays; with selection off,
  // neither.  Both share GlobalBindingObjectID, so a leftover from the last
  // mode would be a duplicate binding.  (The "tidy up" in the SetUp
  // procedures compares a descriptor's class with an item's, so it never
  // removed anything.)  smCustom is left as the caller set it up.
  If fFlags.SelectMode <> smCustom then
  Begin
    If not (SelectON and (fFlags.SelectMode = smStorageBuffer)) then
      RemoveGlobal(GlobalObjectIDDescriptorBuf);
    If not (SelectON and (fFlags.SelectMode = smImageBuffer)) then
      RemoveGlobal(GlobalObjectIDDescriptorImg);
  End;

  // Fixed bindings, whatever SelectMode is: 0 view-projection, 1 object-ID
  // target, 2 lights, 3 shadow matrix, 4 shadow map, 5 environment cube,
  // 6 environment parameters.  A binding is only
  // stamped (from the item's Index) when an item is made, and items come
  // and go as SelectMode changes; the
  // layout, the writes and the generated shaders all read Binding, so it is
  // set here every time.  Anything else takes the next free one from
  // GlobalBindingFirstFree.
  NextFree := GlobalBindingFirstFree;
  For GI := 0 to fGlobalRes.Descriptors.Count - 1 do
  Begin
    DI := fGlobalRes.Descriptors.Items[GI];
    If not (assigned(DI) and assigned(DI.Descriptor)) then Continue;

    If SameText(DI.Name, GlobalViewProjectDescriptor) then
      DI.Descriptor.Binding := GlobalBindingViewProject
    else If SameText(DI.Name, GlobalObjectIDDescriptorBuf) or
            SameText(DI.Name, GlobalObjectIDDescriptorImg) then
      DI.Descriptor.Binding := GlobalBindingObjectID
    else If SameText(DI.Name, GlobalLightsDescriptor) then
      DI.Descriptor.Binding := GlobalBindingLights
    else If SameText(DI.Name, GlobalShadowDescriptor) then
      DI.Descriptor.Binding := GlobalBindingShadow
    else If SameText(DI.Name, GlobalShadowMapDescriptor) then
      DI.Descriptor.Binding := GlobalBindingShadowMap
    else If SameText(DI.Name, GlobalEnvMapDescriptor) then
      DI.Descriptor.Binding := GlobalBindingEnvMap
    else If SameText(DI.Name, GlobalEnvDescriptor) then
      DI.Descriptor.Binding := GlobalBindingEnvironment
    else
    Begin
      DI.Descriptor.Binding := NextFree;
      Inc(NextFree);
    End;
  End;

end;

procedure TvgRenderEngine.ConfigureGraphicPipelineFromRenderPass( GP: TvgGraphicPipeline);
   Var SHS : TvgShaderSpecialisationItem;
       PCI:TvgPushConstantItem;
       PCUI: TvgPushConstant_2UI;
begin
  // MSAA from RenderPass
  if fRenderPass.MSAAOn then
  begin
    GP.Multisampling.SampleShadingEnable    := True;
    GP.Multisampling.RasterizationSamples   := fRenderPass.MSAASample;
  end;

  // Depth from RenderPass (SubPass may have already disabled this above)
  if fRenderPass.DepthBufOn and GP.DepthStencil.DepthTestEnable then
    GP.SetUpDepthStencilState(True, fRenderPass.StencilBufOn, fRenderPass.DepthCompare);

  // Feature flags are owned by the renderer and propagated to each pipeline.
  if SelectON then
  begin

    SHS := GP.VertexS.SpecialConst.add;    //vertex
    If assigned(SHS) then
    Begin
      SHS.Name       := SC_USE_OBJECTID;
      SHS.SpecType   := TS_BOOLEAN;
      SHS.SpecTValue := 'TRUE';
      SHS.ConstantID := CI_USE_OBJECTID;
    end;

    SHS := GP.FragmentS.SpecialConst.add;  //Fragment
    If assigned(SHS) then
    Begin
      SHS.Name       := SC_USE_OBJECTID;
      SHS.SpecType   := TS_BOOLEAN;
      SHS.SpecTValue := 'TRUE';
      SHS.ConstantID := CI_USE_OBJECTID;
    end;

    If fFlags.SelectMode = smStorageBuffer then
    Begin
      PCI:=GP.PushConstantCol.add;
      PCI.Name := 'inScreenSize';

      If assigned(PCI) then
      Begin
        PCI.PushConstantName := TvgPushConstant_2UI.GetPropertyName;

        If assigned(PCI.PushConstant) and (PCI.PushConstant is  TvgPushConstant_2UI) then
        Begin
          PCUI := TvgPushConstant_2UI(PCI.PushConstant);
          PCUI.ShaderFlags := [SS_FRAGMENT_BIT];
        End;
      End;
    End;
  end;

  if UsesDoubleViewProjection then
  begin
    SHS := GP.VertexS.SpecialConst.add;    //vertex only
    If assigned(SHS) then
    Begin
      SHS.Name       := SC_USE_DOUBLE;
      SHS.SpecType   := TS_BOOLEAN;
      SHS.SpecTValue := 'TRUE';
      SHS.ConstantID := CI_USE_DOUBLE;
    end;
  end;


end;

function TvgRenderEngine.GetObjectAtLocation(aFrameIndex: TvkUint32; Shift: TShiftState; X, Y: Integer): TvgObject;
var
  View   : Integer;
  PX, PY : Double;
begin
  View := 0;
  PX   := X;
  PY   := Y;
  if Assigned(fLinker) then
  begin
    View := fLinker.ViewAt(X, Y);
    fLinker.WindowToView(View, X, Y, PX, PY);
  end;
  Result := GetObjectInView(aFrameIndex, Shift, View, PX, PY);
end;

function TvgRenderEngine.GetObjectInView(aFrameIndex: TvkUint32; Shift: TShiftState; aView: Integer;
                                         X, Y: Double): TvgObject;
var
  Candidate: TObject;
  SampleX, SampleY: Integer;
      ObjectAddress: UInt64;


  // The picking target's pixel: the middle of the window pixel's share of the
  // view's image, and the views one under the other.
  Function FindSample : Boolean;
    Var W, H : Integer;
  Begin
    SampleX := 0;
    SampleY := 0;
    Result  := Assigned(fLinker);
    If not Result then exit;
    fLinker.GetViewportSize(W, H);
    Result := (W > 0) and (H > 0) and (X >= 0) and (Y >= 0) and (X < W) and (Y < H);
    If not Result then exit;
    SampleX := Min(Trunc((X + 0.5) * fLinker.RenderWidth / W),  Integer(fLinker.RenderWidth) - 1);
    SampleY := Min(Trunc((Y + 0.5) * fLinker.RenderHeight / H), Integer(fLinker.RenderHeight) - 1) +
               aView * Integer(fLinker.RenderHeight);
  End;

  Procedure HandleImageLookup;
  Var
      DD: TvgDescriptor_Data_StorageImage;
      Pixel: TvgPixelData;

  Begin
       CustomAssert(Assigned(fObjectIDImage), 'Object Select image NOT created', self);

       If not FindSample then exit;

       DD := fObjectIDImage.StorageImageData[0];    //MUST be zero
       if not Assigned(DD) or
          not DD.GetPixelData(aFrameIndex, Shift, SampleX, SampleY, Pixel) then
         Exit;

       ObjectAddress := Combine32BitTo64Bit(UInt64(Pixel.R32G32_UINT.G), UInt64(Pixel.R32G32_UINT.R));   //low/high  CHECK
  End;

  Procedure HandleBufferLookup;
    Var DD: TvgDescriptorData_SB_2UI;
        aData:Pointer;
        aDataSize:TvkUint32;
        Vec2 : TvgVector2I;

  Begin
       CustomAssert(Assigned(fObjectIDBuffer), 'Object Select BUFFER NOT created', self);

       If not FindSample then exit;

       DD := TvgDescriptorData_SB_2UI(fObjectIDBuffer.SB_Descriptor[0]);    //MUST be zero
       if Assigned(DD) and
          DD.GetElementData2D(aFrameIndex,  SampleX, SampleY, aData, aDataSize) and
          (aDataSize=SizeOf(TvgVector2I)) then
       Begin
          Vec2:= TvgVector2I(aData^);
          ObjectAddress := Combine32BitTo64Bit(UInt64(Vec2.Y), UInt64(Vec2.X));   //low/high  CHECK
       End;

  End;

  Procedure HandleCustomLookup;
  Begin


  End;
begin
  Result := Nil;

  If State = vgcsInactive then exit;
  if not SelectON then exit;
  If not assigned(fScene) or (fScene.GetObjectCount=0) then exit;

  ObjectAddress:=0;

 // fix image/buffer

  case self.FFlags.SelectMode of
      smImageBuffer   : HandleImageLookup;      //use an image buffer to manage Object IDs
      smStorageBuffer : HandleBufferLookup;    /// use a storage Buffer to manage Object IDs
      smCustom        : HandleCustomLookup;            //use a costom method


  end;


 if ObjectAddress = 0 then
   Exit;

 Candidate := TObject(Pointer(NativeUInt(ObjectAddress)));

 // The address was written when that frame was drawn; the object may have
 // been deleted since, and its memory reused.  The scene's live-object list
 // answers without touching the memory, where IsValidObjectOfClass would
 // have to read it.
 if fScene.IsLiveObject(Pointer(Candidate)) then
   Result := TvgObject(Candidate);
end;

procedure TvgRenderEngine.Notification(AComponent: TComponent;  Operation: TOperation);
begin
    inherited Notification(AComponent, Operation);     //important

    Case Operation of
       opInsert : Begin
                    If aComponent=self then exit;
                    If not vgLinkable(aComponent) then exit;   //still being constructed: told again once it is
                    If NotificationTestON and Not (csDesigning in ComponentState) then exit;     //don't mess with links at runtime

                    If (aComponent is TvgScene) and (fScene=Nil) then
                      SetScene(TvgScene(aComponent) );
                  End;

       opRemove : Begin

                    If (aComponent is TvgScene) and (fScene=aComponent) then
                      SetScene(nil );
                  end;

    End;
end;

function TvgRenderEngine.SetDisabled: Boolean;
begin
  Result := Inherited;


end;

function TvgRenderEngine.SetEnabled: Boolean;
begin
  // The device exists by now, so this is the first point at which
  // UsesDoubleViewProjection can see whether shaderFloat64 is available.
  // Re-type the descriptor before the global resources go live and before
  // any pipeline generates a shader against it.
  //
  // All the global descriptors, not just that one: a renderer read from a
  // DFM has the items the DFM held (Create's are replaced), with no data
  // and with bindings that are not streamed.  The lights buffer must be at
  // binding 2 for the OBJ fragment shaders, or the pipeline layout lacks
  // it (VUID-VkGraphicsPipelineCreateInfo-layout-07988; NVIDIA's driver
  // crashes building the pipeline).  fLightsBuffer is re-pointed too: it
  // still named Create's descriptor, freed when the DFM was read.
  VaildateGlobalResources;
  // The device is there: the environment's cube can be built and made.
  UpdateEnvironment;

  Result := Inherited;
end;

function TvgRenderEngine.UsesDoubleViewProjection: Boolean;
var
  Dev : TvgScreenRenderDevice;
  PD  : TvgPhysicalDevice;
begin
  Result := Inherited;          // ShaderUseDouble
  if not Result then
    Exit;

  if not Assigned(fLinker) then
    Exit;
  Dev := fLinker.ScreenDevice;
  if not Assigned(Dev) or not Assigned(Dev.Features) or not Dev.Features.Active then
    Exit;
  PD := GetPhysicalDevice;
  if not Assigned(PD) or not Assigned(PD.VulkanPhysicalDevice) then
    Exit;

  // Requested on the device AND supported by the GPU - the same AND that
  // TvgFeatures applies when it builds the device's feature records.
  Result := Dev.Features.ShaderFloat64 and
            (PD.VulkanPhysicalDevice.Features.shaderFloat64 <> VK_FALSE);
end;

function TvgRenderEngine.GetHUDCamera: TvgCamera;
begin
  Result := nil;
  if Assigned(fScene) and Assigned(fScene.Cameras) then
    Result := fScene.Cameras.GetActiveCamera;
end;

constructor TvgRenderEngine.Create(AOwner: TComponent);
begin
  // Before inherited: its Create validates the global resources, which
  // size the shadow map.
  fShadowMapSize := 2048;
  fEnvironmentIntensity := 1.0;
  inherited;
end;

procedure TvgRenderEngine.SetShadows(const Value: Boolean);
begin
  If fShadows = Value then exit;
  SetActiveState(False);
  fShadows := Value;
  // Read from a DFM: SetEnabled validates once the global items are in.
  If not (csLoading in ComponentState) then
    VaildateGlobalResources;
  FlagRebuildALLFrames;
end;

procedure TvgRenderEngine.SetShadowMapSize(const Value: TvkUint32);
  Var V : TvkUint32;
begin
  V := Value;
  If V < 16 then V := 16;
  If V > 16384 then V := 16384;
  If fShadowMapSize = V then exit;
  SetActiveState(False);
  fShadowMapSize := V;
  If not (csLoading in ComponentState) then
    VaildateGlobalResources;
  FlagRebuildALLFrames;
end;

procedure TvgRenderEngine.ValidateShadowDescriptors;
var
  DI  : TvgDescriptorItem;
  DA  : TvgDescriptorArray;
  DD  : TvgDescriptor_Data_ShadowMap;
  FC  : TvkUint32;
  Off : TpvMatrix4x4D;
begin
  if not Assigned(fGlobalRes) then
    Exit;

  If assigned(fLinker) then
    FC := fLinker.FrameCount
  else
    FC := MaxFramesInFlight;

  // The matrix and its parameters: two mat4s, as ShadowMatrix.glsl.
  // As for the view-projection: an item read from a DFM has no data yet.
  DI := fGlobalRes.GetDescriptorItem(GlobalShadowDescriptor);
  if not (Assigned(DI) and Assigned(DI.Descriptor) and
          (DI.Descriptor is TvgDescriptorArray_UBO_4x4MatrixS) and
          Assigned(DI.Descriptor.DescriptorData[0])) then
  begin
    if not Assigned(DI) then
    begin
      DI := fGlobalRes.Descriptors.Add;
      if not Assigned(DI) then
        Exit;
      DI.Name := GlobalShadowDescriptor;
    end;
    DI.DescriptorName := TvgDescriptorArray_UBO_4x4MatrixS.GetPropertyName;
    If assigned(fLinker) then
      DI.Device := fLinker.ScreenDevice;
    DA := DI.Descriptor;
    if not Assigned(DA) then
      Exit;
    DA.DescriptorItem := DI;
    DA.ResourceType   := RT_SHADOWMATRIX;
    DA.SetStageFlags(TVkShaderStageFlags(VK_SHADER_STAGE_VERTEX_BIT) or
                     TVkShaderStageFlags(VK_SHADER_STAGE_FRAGMENT_BIT));
    DA.FrameCount     := FC;
    // Identity in every slot: data[1][0].x is then 1, not 0 - so write
    // "off" into each frame at once, before any shader reads it.
    TvgDescriptorArray_UBO_4x4MatrixS(DA).AddMatrix(2);
    Off := TpvMatrix4x4D.Create(1, 0, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1);
    fShadowMatrix := TvgDescriptorArray_UBO_4x4MatrixS(DA);
    SetLength(fShadowThisFrame, 0);
    if FC > 0 then
      for var F := 0 to Integer(FC) - 1 do
        SetShadowData(F, False, Off);
    DA.SetUploadFlags;
  end;
  fShadowMatrix := TvgDescriptorArray_UBO_4x4MatrixS(DI.Descriptor);

  // The depth map, one per frame slot.
  DI := fGlobalRes.GetDescriptorItem(GlobalShadowMapDescriptor);
  if not (Assigned(DI) and Assigned(DI.Descriptor) and
          (DI.Descriptor is TvgDescriptorArray_ShadowMap) and
          Assigned(DI.Descriptor.DescriptorData[0])) then
  begin
    if not Assigned(DI) then
    begin
      DI := fGlobalRes.Descriptors.Add;
      if not Assigned(DI) then
        Exit;
      DI.Name := GlobalShadowMapDescriptor;
    end;
    DI.DescriptorName := TvgDescriptorArray_ShadowMap.GetPropertyName;
    If assigned(fLinker) then
      DI.Device := fLinker.ScreenDevice;
    DA := DI.Descriptor;
    if not Assigned(DA) then
      Exit;
    DA.DescriptorItem := DI;
    DA.BindingMode    := vgdbmSingle;
    DA.FrameCount     := FC;
    TvgDescriptorArray_ShadowMap(DA).AddShadowMap;
    DA.SetUploadFlags;
  end;
  fShadowMap := TvgDescriptorArray_ShadowMap(DI.Descriptor);

  // Full size only when it will be drawn.
  DD := fShadowMap.ShadowMapData[0];
  if Assigned(DD) then
    if fShadows then
      DD.MapSize := fShadowMapSize
    else
      DD.MapSize := 1;
end;

{ image-based lighting }

var
  gEnvCache : TArray<TvgEnvironmentData>;
  gEnvKeys  : TArray<String>;
  gEnvLock  : TCriticalSection;

function vgLoadEnvironmentPanorama(const aFileName: string): TvgEnvPanorama;
var
  S      : TFileStream;
  W, H   : Integer;
  Pixels : TBytes;
  RGB    : TBytes;
  I      : Integer;
begin
  if not FileExists(aFileName) then
    raise EvgEnvironmentError.CreateFmt('Environment: file not found: %s', [aFileName]);
  if SameText(ExtractFileExt(aFileName), '.hdr') then
    Exit(vgReadRadianceHDR(aFileName));
  S := TFileStream.Create(aFileName, fmOpenRead or fmShareDenyWrite);
  try
    if not vgDecodeTextureScaled(S, 8192, W, H, Pixels, True) then
      raise EvgEnvironmentError.CreateFmt('Environment: cannot read the image %s ' +
        '(.hdr, BMP, PNG or JPEG).', [aFileName]);
  finally
    S.Free;
  end;
  SetLength(RGB, W * H * 3);
  for I := 0 to W * H - 1 do
  begin
    RGB[I * 3]     := Pixels[I * 4];
    RGB[I * 3 + 1] := Pixels[I * 4 + 1];
    RGB[I * 3 + 2] := Pixels[I * 4 + 2];
  end;
  Result := vgPanoramaFromRGB8(W, H, RGB, 1.0);
end;

function vgEnvironmentFor(const aFileName: string; aFaceSize: Integer): TvgEnvironmentData;
var
  Key  : String;
  I    : Integer;
  Pano : TvgEnvPanorama;
begin
  Key := IntToStr(aFaceSize) + '|';
  if aFileName <> '' then
    Key := Key + AnsiUpperCase(ExpandFileName(aFileName));
  gEnvLock.Enter;
  try
    for I := 0 to High(gEnvKeys) do
      if gEnvKeys[I] = Key then
        Exit(gEnvCache[I]);
  finally
    gEnvLock.Leave;
  end;
  if aFileName = '' then
    Pano := vgStudioPanorama(512)
  else
    Pano := vgLoadEnvironmentPanorama(aFileName);
  // A cube in the panorama's own axes: the shader turns world directions
  // into it (WriteEnvironmentParams), so a turn needs no rebuild.
  Result := vgBuildEnvironment(Pano, aFaceSize, 6, False, 0, 1, 64);
  gEnvLock.Enter;
  try
    gEnvKeys  := gEnvKeys + [Key];
    gEnvCache := gEnvCache + [Result];
  finally
    gEnvLock.Leave;
  end;
end;

procedure TvgRenderEngine.SetEnvironmentFile(const Value: String);
begin
  If fEnvironmentFile = Value then exit;
  SetActiveState(False);
  fEnvironmentFile := Value;
  FlagRebuildALLFrames;
  // A sky showing the environment follows it.
  If assigned(fScene) and not (csLoading in ComponentState) then
    fScene.NotifyEnvironmentChanged(Self);
end;

procedure TvgRenderEngine.SetEnvironmentIntensity(const Value: Double);
begin
  If SameValue(fEnvironmentIntensity, Value) then exit;
  fEnvironmentIntensity := Max(0.0, Value);
  WriteEnvironmentParams;
  FlagRebuildALLFrames;
end;

procedure TvgRenderEngine.SetEnvironmentRotation(const Value: Double);
begin
  If SameValue(fEnvironmentRotation, Value) then exit;
  fEnvironmentRotation := Value;
  WriteEnvironmentParams;
  FlagRebuildALLFrames;
end;

function TvgRenderEngine.IsEnvironmentIntensityStored: Boolean;
begin
  Result := not SameValue(fEnvironmentIntensity, 1.0);
end;

function TvgRenderEngine.IsEnvironmentRotationStored: Boolean;
begin
  Result := not SameValue(fEnvironmentRotation, 0.0);
end;

procedure TvgRenderEngine.ValidateEnvironmentDescriptors;
var
  DI  : TvgDescriptorItem;
  DA  : TvgDescriptorArray;
  FC  : TvkUint32;
  DD  : TvgDescriptor_Data_Environment;
begin
  if not Assigned(fGlobalRes) then
    Exit;

  If assigned(fLinker) then
    FC := fLinker.FrameCount
  else
    FC := MaxFramesInFlight;

  // The parameters: four mat4s, read as vec4 data[16] (Environment.glsl).
  // An item read from a DFM has no data yet, as for the shadow matrix.
  DI := fGlobalRes.GetDescriptorItem(GlobalEnvDescriptor);
  if not (Assigned(DI) and Assigned(DI.Descriptor) and
          (DI.Descriptor is TvgDescriptorArray_UBO_4x4MatrixS) and
          Assigned(DI.Descriptor.DescriptorData[0])) then
  begin
    if not Assigned(DI) then
    begin
      DI := fGlobalRes.Descriptors.Add;
      if not Assigned(DI) then
        Exit;
      DI.Name := GlobalEnvDescriptor;
    end;
    DI.DescriptorName := TvgDescriptorArray_UBO_4x4MatrixS.GetPropertyName;
    If assigned(fLinker) then
      DI.Device := fLinker.ScreenDevice;
    DA := DI.Descriptor;
    if not Assigned(DA) then
      Exit;
    DA.DescriptorItem := DI;
    DA.ResourceType   := RT_ENVIRONMENT;
    DA.SetStageFlags(TVkShaderStageFlags(VK_SHADER_STAGE_FRAGMENT_BIT));
    DA.FrameCount     := FC;
    TvgDescriptorArray_UBO_4x4MatrixS(DA).AddMatrix(4);
    fEnvParams := TvgDescriptorArray_UBO_4x4MatrixS(DA);
    WriteEnvironmentParams;
    DA.SetUploadFlags;
  end;
  fEnvParams := TvgDescriptorArray_UBO_4x4MatrixS(DI.Descriptor);

  // The cube.
  DI := fGlobalRes.GetDescriptorItem(GlobalEnvMapDescriptor);
  if not (Assigned(DI) and Assigned(DI.Descriptor) and
          (DI.Descriptor is TvgDescriptorArray_Environment) and
          Assigned(DI.Descriptor.DescriptorData[0])) then
  begin
    if not Assigned(DI) then
    begin
      DI := fGlobalRes.Descriptors.Add;
      if not Assigned(DI) then
        Exit;
      DI.Name := GlobalEnvMapDescriptor;
    end;
    DI.DescriptorName := TvgDescriptorArray_Environment.GetPropertyName;
    If assigned(fLinker) then
      DI.Device := fLinker.ScreenDevice;
    DA := DI.Descriptor;
    if not Assigned(DA) then
      Exit;
    DA.DescriptorItem := DI;
    DA.BindingMode    := vgdbmSingle;
    DA.FrameCount     := FC;
    DD := TvgDescriptorArray_Environment(DA).AddEnvironment;
    // A new item (or one from a DFM): give it what is built already.
    if Assigned(DD) and fEnvLoaded then
      DD.Environment := fEnvData;
    DA.SetUploadFlags;
  end;
  fEnvMap := TvgDescriptorArray_Environment(DI.Descriptor);
end;

procedure TvgRenderEngine.UpdateEnvironment;
var
  DD : TvgDescriptor_Data_Environment;
begin
  If not (fEnvLoaded and (fEnvLoadedFile = fEnvironmentFile)) then
  Begin
    try
      fEnvData := vgEnvironmentFor(fEnvironmentFile);
    except
      on E: Exception do
      begin
        vgMessageCenter.Warning(Name, E.Message + ' The studio environment is used instead.');
        fEnvData := vgEnvironmentFor('');
      end;
    end;
    fEnvLoadedFile := fEnvironmentFile;
    fEnvLoaded     := True;
    If assigned(fEnvMap) then
    Begin
      DD := fEnvMap.EnvironmentData[0];
      If assigned(DD) then
        DD.Environment := fEnvData;
    End;
  End;
  WriteEnvironmentParams;
end;

procedure TvgRenderEngine.WriteEnvironmentParams;
var
  M      : array[0..3] of TpvMatrix4x4D;
  Rows   : TvgEnvMatrix3;
  F, K, I: Integer;
  Count  : Integer;

  procedure Put(aIndex: Integer; aX, aY, aZ, aW: Double);
  begin
    M[aIndex div 4].RawComponents[aIndex mod 4, 0] := aX;
    M[aIndex div 4].RawComponents[aIndex mod 4, 1] := aY;
    M[aIndex div 4].RawComponents[aIndex mod 4, 2] := aZ;
    M[aIndex div 4].RawComponents[aIndex mod 4, 3] := aW;
  end;

begin
  if not Assigned(fEnvParams) then exit;
  for I := 0 to 3 do
    M[I] := TpvMatrix4x4D.Create(0, 0, 0, 0,  0, 0, 0, 0,  0, 0, 0, 0,  0, 0, 0, 0);
  // data[0..8]: the diffuse polynomial's coefficients (rgb).
  if fEnvLoaded then
    for K := 0 to 8 do
      Put(K, fEnvData.SH[K].X, fEnvData.SH[K].Y, fEnvData.SH[K].Z, 0);
  // data[9]: strength, the cube's top mip level, 1 once there is a cube.
  if fEnvLoaded then
    Put(9, fEnvironmentIntensity, Max(0, fEnvData.MipCount - 1), 1, 0)
  else
    Put(9, fEnvironmentIntensity, 0, 0, 0);
  // data[10..12]: world direction -> map direction, row by row.
  Rows := vgEnvironmentWorldToMap(vgAxisConvention = acZUp, fEnvironmentRotation);
  for K := 0 to 2 do
    Put(10 + K, Rows[K].X, Rows[K].Y, Rows[K].Z, 0);

  Count := Integer(fEnvParams.FrameCount);
  for F := 0 to Count - 1 do
  begin
    for I := 0 to 3 do
      fEnvParams.UpdateMatrixValues(0, F, I, M[I]);
    fEnvParams.SetUploadFlag(F, 0, True);
  end;
end;

function TvgRenderEngine.ShadowsWanted: Boolean;
begin
  Result := fShadows;
end;

procedure TvgRenderEngine.SetShadowData(aFrameIndex: TvkUint32; aEnabled: Boolean;
  const aLightViewProjection: TpvMatrix4x4D);
var
  Params  : TpvMatrix4x4D;
  Texel   : Double;
begin
  if Integer(aFrameIndex) >= Length(fShadowThisFrame) then
    SetLength(fShadowThisFrame, Integer(aFrameIndex) + 1);
  fShadowThisFrame[aFrameIndex] := aEnabled and fShadows;

  if not Assigned(fShadowMatrix) then exit;

  // data[1][0]: (on, unused, depth bias, one texel in UV).  The bias is in
  // light depth (0..1 across the scene's sphere); the pass's slope bias
  // does most of the work.
  If fShadowMapSize > 0 then
    Texel := 1.0 / fShadowMapSize
  else
    Texel := 1.0;
  Params := TpvMatrix4x4D.Create(0, 0, 0, 0,  0, 0, 0, 0,  0, 0, 0, 0,  0, 0, 0, 0);
  if fShadowThisFrame[aFrameIndex] then
    Params.RawComponents[0, 0] := 1;
  Params.RawComponents[0, 2] := 0.0005;
  Params.RawComponents[0, 3] := Texel;

  fShadowMatrix.UpdateMatrixValues(0, aFrameIndex, 0, aLightViewProjection);
  fShadowMatrix.UpdateMatrixValues(0, aFrameIndex, 1, Params);
  fShadowMatrix.SetUploadFlag(aFrameIndex, 0, True);
end;

function TvgRenderEngine.AddPreScenePasses(aFrame: TvgFrame; aCommandBuffer: TvgCommandBuffer): TvgFrameImage;
const
  ShadowImageName = 'ShadowMap';
var
  FI     : Integer;
  DD     : TvgDescriptor_Data_ShadowMap;
  Map    : TvgDescriptor_PerFrame_ShadowMap;
  Img    : TvgFrameImage;
  Pass   : TvgFramePass;
  Stores : TArray<TvgObjectStore>;
  Pipes  : TArray<TvgGraphicPipeline>;
  Store  : TvgObjectStore;
  Pipe   : TvgGraphicPipeline;
  I, N   : Integer;
  CB     : TvgCommandBuffer;
begin
  Result := nil;
  If not fShadows then exit;
  If not (assigned(aFrame) and assigned(aFrame.FramePasses) and assigned(aCommandBuffer)) then exit;
  If not assigned(fShadowMap) then exit;
  DD := fShadowMap.ShadowMapData[0];
  If not assigned(DD) then exit;

  FI  := aFrame.FrameIndex;
  Map := DD.ShadowMapFrame(FI);
  If not (assigned(Map) and Map.Active and assigned(Map.Image) and assigned(Map.ImageView)) then exit;

  // The frame's record of the map.  A map made again (the renderer was
  // enabled again) is a new image; every map is made resting in
  // SHADER_READ_ONLY_OPTIMAL, cleared.
  Img := aFrame.FramePasses.FindImage(ShadowImageName);
  If not assigned(Img) then
    Img := aFrame.FramePasses.AddImage(ShadowImageName, TVkImageAspectFlags(VK_IMAGE_ASPECT_DEPTH_BIT));
  If Img.Image <> Map.Image.Handle then
    Img.Reset(Map.Image.Handle, 1, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
              TVkPipelineStageFlags(VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT), 0, True);
  Result := Img;    // the scene reads it, drawn this frame or not

  // No light casts this frame: the map keeps its last picture, which the
  // shaders ignore (data[1][0].x is 0).
  If (FI >= Length(fShadowThisFrame)) or not fShadowThisFrame[FI] or (Map.Size <= 1) then exit;

  Map.EnsureDepthRenderPass;

  // Pipelines are built here, before recording starts, not in the pass.
  N := 0;
  If assigned(fScene) and assigned(fScene.fSceneData) then
  Begin
    SetLength(Stores, fScene.fSceneData.Count);
    SetLength(Pipes,  fScene.fSceneData.Count);
    For I := 0 to fScene.fSceneData.Count - 1 do
    Begin
      Store := fScene.fSceneData.Items[I];
      If not (assigned(Store) and Store.Active) then Continue;
      Pipe := Store.GetShadowPipeline(Self, Map.Size, Map.DepthRenderPass);
      If not (assigned(Pipe) and Pipe.Active) then Continue;
      Stores[N] := Store;
      Pipes[N]  := Pipe;
      Inc(N);
    End;
  End;
  SetLength(Stores, N);
  SetLength(Pipes,  N);

  CB := aCommandBuffer;
  Pass := aFrame.FramePasses.AddPass('Shadow',
    procedure(aPass: TvgFramePass)
      Var Info: TVkRenderPassBeginInfo;
          Clear: TVkClearValue;
          K, C: Integer;
    begin
      Clear := Default(TVkClearValue);
      Clear.depthStencil.depth := 1.0;
      Info := Default(TVkRenderPassBeginInfo);
      Info.sType := VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO;
      Info.renderPass := Map.DepthRenderPass;
      Info.framebuffer := Map.DepthFramebuffer;
      Info.renderArea.extent.width := Map.Size;
      Info.renderArea.extent.height := Map.Size;
      Info.clearValueCount := 1;
      Info.pClearValues := @Clear;
      CB.CmdBeginRenderPass(@Info, VK_SUBPASS_CONTENTS_INLINE);
      C := 0;
      For K := 0 to High(Pipes) do
      Begin
        Pipes[K].BindPipeline(CB, 0, TvkUint32(FI));
        Stores[K].RecordVulkanCommand(CB, Pipes[K], TvkUint32(FI), C);
      End;
      CB.CmdEndRenderPass;
    end);
  Pass.UseImage(Img, iuDepthAttachment, True);
end;

procedure TvgRenderEngine.ValidateViewProjectionDescriptor;
var
  DI       : TvgDescriptorItem;
  DA       : TvgDescriptorArray;
  WantType : TvgDescriptorArrayType;
begin
  if not Assigned(fGlobalRes) then
    Exit;

  if UsesDoubleViewProjection then
    WantType := TvgDescriptorArray_UBO_4x4MatrixD
  else
    WantType := TvgDescriptorArray_UBO_4x4MatrixS;

  // An item read from a DFM has the right type but no data (descriptor data
  // isn't streamed), which left binding 0 unwritten: only an item that
  // already holds its matrices is complete.
  DI := fGlobalRes.GetDescriptorItem(GlobalViewProjectDescriptor);
  if Assigned(DI) and Assigned(DI.Descriptor) and
     (DI.Descriptor.ClassType = WantType) and
     Assigned(DI.Descriptor.DescriptorData[0]) then
    Exit;

  if not Assigned(DI) then
  begin
    DI := fGlobalRes.Descriptors.Add;
    if not Assigned(DI) then
      Exit;
    DI.Name := GlobalViewProjectDescriptor;
  end;

  // Setting DescriptorName replaces the item's descriptor array with one of
  // the new type.
  DI.DescriptorName := WantType.GetPropertyName;

  If assigned(fLinker) then
    DI.Device := fLinker.ScreenDevice;

  DA := DI.Descriptor;
  if not Assigned(DA) then
    Exit;

  DA.DescriptorItem := DI;
  DA.ResourceType   := RT_VIEWPROJECTMAT;
  If assigned(fLinker) then
    DA.FrameCount := fLinker.FrameCount
  else
    DA.FrameCount := MaxFramesInFlight;

  // AddMatrix fills every frame slot with the identity.  Always two - one per
  // eye of a stereo pair - so nothing has to be rebuilt when stereo is
  // switched.  Mono shaders declare one matrix and read the first.
  if DA is TvgDescriptorArray_UBO_4x4MatrixD then
    TvgDescriptorArray_UBO_4x4MatrixD(DA).AddMatrix(2)
  else if DA is TvgDescriptorArray_UBO_4x4MatrixS then
    TvgDescriptorArray_UBO_4x4MatrixS(DA).AddMatrix(2);

  DA.SetUploadFlags;
end;

procedure TvgRenderEngine.ValidateLightsDescriptor;
var
  DI : TvgDescriptorItem;
  DA : TvgDescriptorArray;
  SB : TvgDescriptorArray_SB_Light;
  DD : TvgDescriptorData_SB_Light;
begin
  if not Assigned(fGlobalRes) then
    Exit;

  // As for the view-projection: an item read from a DFM has no buffer yet.
  DI := fGlobalRes.GetDescriptorItem(GlobalLightsDescriptor);
  if Assigned(DI) and Assigned(DI.Descriptor) and
     (DI.Descriptor is TvgDescriptorArray_SB_Light) and
     Assigned(DI.Descriptor.DescriptorData[0]) then
  begin
    fLightsBuffer := TvgDescriptorArray_SB_Light(DI.Descriptor);
    Exit;
  end;

  if not Assigned(DI) then
  begin
    DI := fGlobalRes.Descriptors.Add;
    if not Assigned(DI) then
      Exit;
    DI.Name := GlobalLightsDescriptor;
  end;

  DI.DescriptorName := TvgDescriptorArray_SB_Light.GetPropertyName;

  If assigned(fLinker) then
    DI.Device := fLinker.ScreenDevice;

  DA := DI.Descriptor;
  if not Assigned(DA) then
    Exit;

  DA.DescriptorItem := DI;
  DA.ResourceType   := RT_LIGHTSBUFFER;
  DA.DataFlow       := [DF_UP];     // CPU -> GPU; DF_DOWN (read-back) never uploads
  DA.SetStageFlags(TVkShaderStageFlags(VK_SHADER_STAGE_FRAGMENT_BIT));
  DA.BindingMode    := vgdbmSingle;   // one buffer holding every light, not one binding per light
  If assigned(fLinker) then
    DA.FrameCount := fLinker.FrameCount
  else
    DA.FrameCount := MaxFramesInFlight;

  if DA is TvgDescriptorArray_SB_Light then
  begin
    SB := TvgDescriptorArray_SB_Light(DA);
    DD := SB.AddBuffer;
    if Assigned(DD) then
    begin
      // Fixed size: with ElementCount 0 no VkBuffer is made, so the binding
      // was never written and any shader reading it hit an unbound slot.
      DD.ElementCount := MaxGlobalLights;
      // Plain data, not a picking target: without this the default (on)
      // builds a pixel sampler for it now that ElementCount is non-zero.
      DD.SamplingON   := False;
      fLightsBuffer := SB;
    end;
  end;

  DA.SetUploadFlags;
end;

procedure TvgRenderEngine.SetScene(const Value: TvgScene);
begin
  If fScene=Value then exit;
  SetActiveState(False);

  If assigned(fScene) then
  Begin
     fScene.RemoveFreeNotification(self) ;
     fScene.DisConnectRenderEngine(Self);
  End;

  fScene := Value;

  If assigned(fScene) then
  Begin
     fScene.FreeNotification(self) ;
     fScene.ConnectRenderEngine(Self);
     If not (csLoading in ComponentState) then
       fScene.NotifyEnvironmentChanged(Self);
  End;
end;

procedure TvgRenderEngine.SetViewProjectMatrix(aFrameIndex: TvkUint32; const aMat: TpvMatrix4x4D);
begin
  // Both eyes: a stereo window without a stereo view this frame (no parallax,
  // or a camera with Stereo.Enabled False) shows the same image twice.
  WriteViewProjections(aFrameIndex, aMat, aMat);
end;

procedure TvgRenderEngine.SetStereoViewProjectMatrices(aFrameIndex: TvkUint32;
  const aFirst, aSecond: TpvMatrix4x4D);
begin
  WriteViewProjections(aFrameIndex, aFirst, aSecond);
end;

procedure TvgRenderEngine.WriteViewProjections(aFrameIndex: TvkUint32; const aFirst, aSecond: TpvMatrix4x4D);
var
  DI   : TvgDescriptorItem;
begin

  if not Assigned(fGlobalRes) then exit;

  DI := fGlobalRes.GetDescriptorItem(GlobalViewProjectDescriptor);

  if not Assigned(DI)            then exit;
  if not Assigned(DI.Descriptor) then exit;

  // Whichever precision ValidateViewProjectionDescriptor chose.  The mat4
  // path narrows here and nowhere earlier.
  if DI.Descriptor is TvgDescriptorArray_UBO_4x4MatrixD then
  begin
    TvgDescriptorArray_UBO_4x4MatrixD(DI.Descriptor).UpdateMatrixValues(0, aFrameIndex, 0, aFirst);
    TvgDescriptorArray_UBO_4x4MatrixD(DI.Descriptor).UpdateMatrixValues(0, aFrameIndex, 1, aSecond);
  end
  else if DI.Descriptor is TvgDescriptorArray_UBO_4x4MatrixS then
  begin
    TvgDescriptorArray_UBO_4x4MatrixS(DI.Descriptor).UpdateMatrixValues(0, aFrameIndex, 0, aFirst);
    TvgDescriptorArray_UBO_4x4MatrixS(DI.Descriptor).UpdateMatrixValues(0, aFrameIndex, 1, aSecond);
  end
  else
    exit;

  DI.Descriptor.SetUploadFlag(aFrameIndex, 0, True);

end;

procedure TvgRenderEngine.SetLightData(aFrameIndex: TvkUint32; const aLights: TArray<TvgLightGPUData>);
var
  DD : TvgDescriptor_Data_StorageBuffer<TvgLightGPUData>;
  DF : TvgDescriptor_PerFrame_StorageBuffer<TvgLightGPUData>;
  I  : Integer;
begin
  if not Assigned(fGlobalRes)   then exit;
  if not Assigned(fLightsBuffer) then exit;

  DD := fLightsBuffer.SB_Descriptor[0];
  if not Assigned(DD) then exit;

  DF := DD.StorageBufferFrameData[aFrameIndex];
  if not Assigned(DF) then exit;

  // Always exactly MaxGlobalLights entries, matching the fixed-size
  // VkBuffer: uploading more would write past it.  Live lights first, the
  // rest zeroed - LightType 0 is None - so a scene with fewer lights than
  // last frame leaves no stale entries behind.  lights.length() in GLSL is
  // the slot count, not the live count; shaders skip type-None slots.
  DF.Data.Clear;
  DF.Data.SetItemCapacity(MaxGlobalLights);
  for I := 0 to MaxGlobalLights - 1 do
    if I < Length(aLights) then
      DF.Data[I] := aLights[I]
    else
      DF.Data[I] := Default(TvgLightGPUData);

  fLightsBuffer.SetUploadFlag(aFrameIndex, 0, True);
end;


initialization

  gEnvLock := TCriticalSection.Create;

finalization
  FreeAndNil(gRenderEngines);
  FreeAndNil(gEnvLock);

end.

