unit Vulkan_Components_Camera;

{
  Vulkan_Components_Camera.pas

  A generic, flexible 3D camera implementation compatible with:
  - glTF camera structures (perspective/orthographic)
  - Standard graphics APIs (OpenGL, Vulkan, DirectX conventions)
  - PasVulkan.Math.Double structures
  - Delphi/FreePascal serialization

  Precision:
  - Everything the camera owns - position, target, up, lens parameters and
    every cached matrix - is double precision (PasVulkan.Math.Double).  World
    coordinates here can be survey values with six digits before the decimal,
    where float32 steps are 62.5 mm; the view matrix's translation is exactly
    such a value.
  - TvgAABB stays single: it is built from vertex data, which the data stores
    keep in float32.
  - PasVulkan.Math.Double converts double types to single IMPLICITLY, so code
    that assigns a camera result to a TpvVector3/TpvMatrix4x4 still compiles
    and silently drops back to float32.  Keep camera results in the D types.

  Features:
  - Perspective and orthographic projection modes
  - View matrix (position, target, up vector)
  - Projection matrix with Vulkan clip space (-1 to +1, inverted Y)
  - Interactive controls: orbit, pan, zoom, dolly
  - Far/near plane management
  - Aspect ratio / FOV controls
  - Thread-safe matrix caching
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.SyncObjs,
  System.Generics.Collections,
  PasVulkan.Math,
  PasVulkan.Math.Double,
  PasVulkan.Types,
  Vulkan_StereoViewer,
  Vulkan_WorldAxes;


const
  CAMERA_DEFAULT_FOV     = 45.0;
  CAMERA_DEFAULT_NEAR    = 0.01;
  CAMERA_DEFAULT_FAR     = 10000.0;
  CAMERA_DEFAULT_ASPECT  = 16.0 / 9.0;

  // Smallest near plane the fit methods will produce.  SetPerspective and
  // SetOrthographic already clamp to 0.0001; this is the same floor applied
  // before the far plane is derived from it, so a degenerate dataset cannot
  // ask for a near of zero and get a far of 0.1 back.
  CAMERA_MIN_NEAR        = 0.0001;

  // TvgStereoSettings defaults: an average adult's eye separation, in metres
  // (scene units - see EyeSeparation), and the zero-parallax distance.
  STEREO_DEFAULT_SEPARATION  = 0.064;
  STEREO_DEFAULT_CONVERGENCE = 10.0;

  // Default empty space left around the data by the ZoomAll family: 1.0
  // touches the data to the edge of the viewport, 1.05 leaves 5%.
  CAMERA_DEFAULT_ZOOM_MARGIN = 1.05;

  // Index of each plane within TvgFrustrumPlanes.Planes.
  //
  // These are the planes produced by the standard Gribb/Hartmann extraction,
  // named for the clip-space bound each one comes from.  Note that a
  // projection with a negated Y (which is how Vulkan clip space is normally
  // reached, and what GetViewProjectionMatrixForAspect builds) swaps which
  // of TOP/BOTTOM is geometrically above the other.  The six planes still
  // bound exactly the same volume, so culling is unaffected; only the labels
  // would read backwards if you inspected them individually.
  FRUSTUM_PLANE_LEFT   = 0;
  FRUSTUM_PLANE_RIGHT  = 1;
  FRUSTUM_PLANE_BOTTOM = 2;
  FRUSTUM_PLANE_TOP    = 3;
  FRUSTUM_PLANE_NEAR   = 4;
  FRUSTUM_PLANE_FAR    = 5;

type
  TvgCamera = class;

  TCameraProjectionType = (ptNone, ptPerspective, ptOrthographic);

  TCameraUpdateFlags = set of (
    cfViewDirty,
    cfProjectionDirty,
    cfFrustumDirty,
    // FViewProjectionMatrix is older than FViewMatrix or FProjectionMatrix.
    // Set by the Recalculate* that rebuild either one, cleared only when the
    // product is rebuilt.  Needed as a flag of its own: GetViewProjection-
    // MatrixForAspect rebuilds the view and clears cfViewDirty without
    // touching the cached product, so testing the other two flags cannot
    // tell whether the product is current.
    cfViewProjectionDirty
  );

  { Six world-space clipping planes of a view frustum.

    Each plane is stored as (A,B,C,D) where the normal (A,B,C) points INWARD,
    so a point P is on the inside of the plane when
    A*P.x + B*P.y + C*P.z + D >= 0.  (A,B,C) is unit length, which makes the
    value of that expression the true signed distance from P to the plane.
    Culling code depends on that: testing a bounding volume compares the
    distance against the volume's radius/extent, which is only meaningful if
    the plane really is normalised.

    Double precision: D is the plane's distance from the coordinate origin,
    so for a camera at survey coordinates it is a six or seven digit number
    that float32 would round to the nearest 1/16 or worse. }
  TvgFrustrumPlanes = Record
     Planes :  array [0..5] of TpvVector4D;
  end;

  { What level-of-detail bands are measured against, for the frame being
    recorded: published with the cull volume, from the same camera, and in
    the same space - local to TvgScene.WorldOrigin.  See TvgLodBand.

      Eye        - the camera position.
      PixelScale - turns a size into pixels on screen.  Perspective:
                   pixels = size * PixelScale / distance.  Orthographic
                   (Ortho True): pixels = size * PixelScale.
      Bias       - the renderer's LodBias: distances are multiplied by it
                   (orthographic sizes divided by it), so above 1 coarser
                   levels come in sooner, and 0 always draws the finest. }
  TvgLodView = Record
     Eye        : TpvVector3D;
     PixelScale : Double;
     Ortho      : Boolean;
     Bias       : Double;
  end;

  { Axis-aligned bounding box, used to cull an object without touching its
    geometry.  Whatever space the box is built in is the space it must be
    tested in; for frustum culling that means world space.

    Valid is False until at least one point has been added, and Min/Max mean
    nothing while it is False - an EMPTY box is not the same as a box at the
    origin, and treating one as the other would cull objects sitting near
    (0,0,0).  A zero-filled record is already a correct empty box, so a
    FillChar'd owner needs no extra initialisation.

    Single precision on purpose: boxes are built from vertex positions, which
    the data stores hold in float32, so a double box would only carry digits
    its source never had. }
  TvgAABB = Record
  Public
    Min, Max : TpvVector3;
    Valid    : Boolean;

    procedure Reset;

    // Extend to include a point or another box.  Growing by an empty box is
    // a no-op; growing an empty box makes it exactly that point/box.
    procedure GrowPoint(const aPoint: TpvVector3);        Overload;
    procedure GrowPoint(aX, aY, aZ: Single);              Overload;
    procedure GrowAABB(const aBox: TvgAABB);

    // Adopt explicit bounds.  For geometry whose vertices the CPU never sees
    // - anything a compute shader writes - this is the only way to get a
    // usable box.  Components are ordered, so the caller may pass corners
    // either way round.
    procedure SetBounds(const aMin, aMax: TpvVector3);

    function  Centre  : TpvVector3;   // undefined unless Valid
    function  Extents : TpvVector3;   // HALF the size, undefined unless Valid
    function  Size    : TpvVector3;
    function  Radius  : Single;       // bounding sphere about Centre

    { Box enclosing this box transformed by aMatrix (Arvo's method: transform
      the centre, and scale the extents by the absolute value of the basis).
      The result is a bound on the transformed box, not a tight fit - for a
      rotation it can be up to sqrt(3) times the volume, which costs a little
      culling accuracy and never correctness.

      aMatrix is applied as aMatrix * point, and is assumed affine (the usual
      model/instance transform); a projective matrix would need a w divide
      that no bounding box can represent anyway. }
    function  Transform(const aMatrix: TpvMatrix4x4): TvgAABB;
  end;

  // Which eye of a stereo pair.
  TvgEye = (eyLeft, eyRight);

  // One eye of a stereo pair, for a frame.
  TvgEyeView = record
    View, Proj : TpvMatrix4x4D;   // local to the origin asked for
    Eye        : TpvVector3D;     // world
    function ViewProjection : TpvMatrix4x4D;   // Proj applied after View
    { The ray through the image point (aU, aV), 0..1 from its left and top:
      where it starts (local to the origin) and its unit direction. }
    procedure Ray(aU, aV: Double; out aOrigin, aDirection: TpvVector3D);
  end;

  { Supplies the stereo pair's views instead of the camera and its Stereo
    settings - a headset runtime, with a tracked head and its own lenses.
    See TvgScene.StereoViewSource. }
  IvgStereoViewSource = interface
    ['{5E0C2B7A-93D1-4C46-8F3B-61A7D2E4905C}']
    // False: use the camera this frame.
    function  StereoActive: Boolean;
    // aAspect is one eye's width / height.
    procedure GetEyeViews(aAspect: Double; const aOrigin: TpvVector3D;
                          out aLeft, aRight: TvgEyeView);
    // A volume, local to aOrigin, holding everything either eye can see.
    function  GetStereoCullVolume(aAspect: Double; const aOrigin: TpvVector3D): TvgFrustrumPlanes;
  end;

  { Stereo pair settings, owned by a TvgCamera (TvgCamera.Stereo).

    The eyes sit either side of the camera's Position along RightVector, with
    PARALLEL view axes (not toed in: toe-in gives vertical parallax at the
    sides and eye strain).  Each eye's projection is off-axis, shifted so the
    two frusta share one window at Convergence: things at that distance have
    no parallax (they appear at the screen), nearer ones come out of it,
    further ones go behind it.

    Whether a window shows a stereo pair at all is TvgLinker.Stereo.  Enabled
    is this camera's own say: False gives both eyes the mono view, flat, while
    the window stays split.  The eye functions (EyePosition,
    GetEyeViewMatrixForOrigin, ...) use these values whatever Enabled says.
    An orthographic camera has no parallax: its eye functions return the mono
    matrices. }
  TvgStereoSettings = class(TPersistent)
  private
    fEnabled       : Boolean;
    fEyeSeparation : Double;
    fConvergence   : Double;
    fSwapEyes      : Boolean;
    fOnChange      : TNotifyEvent;
    procedure SetEnabled(const Value: Boolean);
    procedure SetEyeSeparation(const Value: Double);
    procedure SetConvergence(const Value: Double);
    procedure SetSwapEyes(const Value: Boolean);
    function  IsSeparationStored: Boolean;
    function  IsConvergenceStored: Boolean;
  protected
    procedure Changed; virtual;
  public
    constructor Create;
    procedure Assign(Source: TPersistent); override;
    // -1 for the left eye, +1 for the right: the eye's offset along
    // RightVector in units of EyeSeparation / 2.
    class function EyeSign(aEye: TvgEye): Double; static;
    // After any property changes.  TvgCamera uses it to bump its Revision.
    property OnChange: TNotifyEvent read fOnChange write fOnChange;
  published
    // False: a stereo window shows this camera's mono view to both eyes.
    property Enabled       : Boolean read fEnabled       write SetEnabled default True;
    { Distance between the eyes in SCENE units (0.064 = 64 mm for a scene in
      metres).  0 gives two identical eyes.  Negative values are made 0. }
    property EyeSeparation : Double  read fEyeSeparation write SetEyeSeparation
                                     stored IsSeparationStored;
    { Zero-parallax distance from the eyes, in scene units, along the view.
      Values at or below the near plane are allowed but uncomfortable; 0 or
      less is made the default. }
    property Convergence   : Double  read fConvergence   write SetConvergence
                                     stored IsConvergenceStored;
    { Show the right eye's image on the left: for cross-eyed free viewing or
      a device that is wired the other way.  Only where the images go - the
      eye maths do not change. }
    property SwapEyes      : Boolean read fSwapEyes      write SetSwapEyes default False;
  end;

  { TvgCamera: Main camera class }
  TvgCamera = class
  private
    FCriticalSection    : TCriticalSection;

    // --- Position & Orientation ---
    FPosition           : TpvVector3D;
    FTarget             : TpvVector3D;
    FUpVector           : TpvVector3D;

    // --- Projection Parameters ---
    FProjectionType     : TCameraProjectionType;
    FFieldOfView        : Double; // In degrees, for perspective
    FNearPlane          : Double;
    FFarPlane           : Double;
    FAspectRatio        : Double;

    // --- Orthographic Parameters ---
    FOrthLeft           : Double;
    FOrthRight          : Double;
    FOrthTop            : Double;
    FOrthBottom         : Double;

    // --- Capture window (see SetCaptureWindow) ---
    FCaptureWindowOn    : Boolean;
    FCaptureAspect      : Double;
    FCaptureLeft        : Double;
    FCaptureTop         : Double;
    FCaptureRight       : Double;
    FCaptureBottom      : Double;

    // --- Cached Matrices ---
    FViewMatrix              : TpvMatrix4x4D;
    FProjectionMatrix        : TpvMatrix4x4D;
    FViewProjectionMatrix    : TpvMatrix4x4D;
    FInverseViewMatrix       : TpvMatrix4x4D;
    FInverseProjectionMatrix : TpvMatrix4x4D;

    // --- Update Tracking ---
    FUpdateFlags: TCameraUpdateFlags;
    FRevision: UInt64;
    FName: string;

    FStereo : TvgStereoSettings;

    function GetRevision: UInt64;
    procedure SetStereo(const Value: TvgStereoSettings);
    procedure StereoChanged(Sender: TObject);

    // --- Setters with dirty marking ---
    procedure SetPosition(const Value: TpvVector3D);
    procedure SetTarget(const Value: TpvVector3D);
    procedure SetUpVector(const Value: TpvVector3D);
    procedure SetFieldOfView(const Value: Double);
    procedure SetNearPlane(const Value: Double);
    procedure SetFarPlane(const Value: Double);
    procedure SetAspectRatio(const Value: Double);
    procedure SetProjectionType(const Value: TCameraProjectionType);
 //   procedure SetOrthBounds(aLeft, aRight, aTop, aBottom: Double);

    // --- Matrix Builders ---
    procedure RecalculateViewMatrix;
    procedure RecalculateProjectionMatrix;
    procedure RecalculateViewProjectionMatrix;
    procedure InvalidateMatrices(aFlags: TCameraUpdateFlags);

    { Brings every cached matrix up to date.
      CALLER MUST HOLD FCriticalSection. }
    procedure UpdateMatrices;

    { Builds a projection matrix for aAspect into a stack variable, leaving
      FProjectionMatrix, FAspectRatio and FUpdateFlags untouched.
      CALLER MUST HOLD FCriticalSection. }
    function  BuildProjectionForAspect(aAspect: Double): TpvMatrix4x4D;

    { The view matrix for geometry measured from aOrigin instead of from
      (0,0,0): the same rotation, translated by the eye's offset from aOrigin.
      CALLER MUST HOLD FCriticalSection, with the view matrix current. }
    function  BuildViewForOrigin(const aOrigin: TpvVector3D): TpvMatrix4x4D;

    { One eye's view and projection, as BuildViewForOrigin /
      BuildProjectionForAspect but for aEye of the stereo pair.  The view
      only adds the eye's offset to the translation, in double, after the
      origin is subtracted; the projection adds the off-axis shift.
      Orthographic: the mono matrices.
      CALLER MUST HOLD FCriticalSection, with the view matrix current. }
    function  BuildEyeViewForOrigin(aEye: TvgEye; const aOrigin: TpvVector3D): TpvMatrix4x4D;
    function  BuildEyeProjectionForAspect(aEye: TvgEye; aAspect: Double): TpvMatrix4x4D;

    { Places the eye so the box aMin..aMax fills a viewport of aAspect, looking
      along aDirection with aUp as the screen's up.  Shared by every ZoomAll
      entry point; they differ only in where the direction comes from.
      MUST NOT be called holding FCriticalSection - it ends in LookAt and
      SetPerspective/SetOrthographic, which take it themselves. }
    function  FitToBounds(const aMin, aMax, aDirection, aUp: TpvVector3D;
                          aAspect, aMargin: Double): Boolean;

    // --- Helpers ---
    function GetForwardVector: TpvVector3D;
    function GetRightVector: TpvVector3D;
    function GetViewUpVector: TpvVector3D;
    function GetCameraDistance: Double;

  public
    constructor Create;
    destructor Destroy; override;

    // --- Initialization ---
    procedure InitializeAsDefault;
    // Scene loaders that import cameras build them with
    // SetPerspective/SetOrthographic/LookAt below.
    procedure InitializeFromParameters(const aPosition,
                                             aTarget,
                                             aUpVector: TpvVector3D;
                                            aFOV: Double = CAMERA_DEFAULT_FOV;
                                            aNear: Double = CAMERA_DEFAULT_NEAR;
                                            aFar: Double = CAMERA_DEFAULT_FAR;
                                            aAspect: Double = CAMERA_DEFAULT_ASPECT);

    // --- View Matrix Access (thread-safe) ---
    function GetViewMatrix                  : TpvMatrix4x4D;
    function GetProjectionMatrix            : TpvMatrix4x4D;
    function GetViewProjectionMatrix        : TpvMatrix4x4D;
    function GetInverseViewMatrix           : TpvMatrix4x4D;
    function GetInverseProjectionMatrix     : TpvMatrix4x4D;

    // --- Interactive Controls ---
    { Orbit: Rotate camera around target }
    procedure Orbit(aYaw, aPitch: Double; aUseWorldUp: Boolean = True);

    { Pan: Move camera and target together in local plane }
    procedure Pan(aDeltaX, aDeltaY: Double);

    { Zoom: Move toward/away from target (dolly) }
    procedure Zoom(aDeltaZoom: Double);

    { Dolly: Move forward/backward in camera direction }
    procedure Dolly(aDistance: Double);

    { Look: turn the view about the EYE - the first-person counterpart of
      Orbit, which turns the eye about the target.  The target swings round
      the position at its current distance.  aYaw turns about UpVector
      (positive: anticlockwise seen from above, so to the left); aPitch
      raises (positive) or lowers the view direction, stopping 1 degree short
      of straight up or down for the same reason Orbit does. }
    procedure Look(aYaw, aPitch: Double);

    { Translate: move position and target together by aDelta (world units),
      keeping the view direction and distance. }
    procedure Translate(const aDelta: TpvVector3D);

    { Look At: Set camera to look at target from position }
    procedure LookAt(const aPosition, aTarget, aUpVector: TpvVector3D);

    { Move: Directly set camera position }
    procedure Move(const aNewPosition: TpvVector3D);

    { Set Target: Directly set look-at target }
    procedure SetLookAtTarget(const aTarget: TpvVector3D);

    // --- Projection utilities ---
    procedure SetPerspective(aFOVDegrees, aAspect, aNear, aFar: Double);
    procedure SetOrthographic(aLeft, aRight, aTop, aBottom, aNear, aFar: Double);

    { True-scale orthographic view, for a drawing printed at a known scale.
      A viewport aViewWidthMm x aViewHeightMm on paper, with aMmPerUnit paper
      millimetres per model unit, sees (aViewWidthMm / aMmPerUnit) x
      (aViewHeightMm / aMmPerUnit) model units centred on the view axis.
      Example: a model in metres at 1:50 is 1000 / 50 = 20 mm per unit (see
      vgMmPerModelUnit in Vulkan_Capture).  Keeps the near and far planes.
      The renderer keeps the stored HEIGHT and takes the width from its
      viewport's aspect, so render into an image of the same shape as the
      paper viewport (vgCaptureScene does). }
    procedure SetOrthographicScale(aViewWidthMm, aViewHeightMm, aMmPerUnit: Double);

    { --- Capture window ------------------------------------------------------
      Draws one tile of a larger picture.  While set, every projection built
      for a viewport (GetViewProjectionMatrixForAspect, the frustum planes,
      ScreenToWorldRay ...) ignores the aspect passed in and uses
      aFullAspect - the shape of the WHOLE picture - and then shows only the
      part aLeft..aRight x aTop..aBottom of it, as fractions of the whole
      picture's width and height, 0,0 at the top left.  The fractions may run
      past 1 for a last tile that overhangs the picture.  The culling volume
      follows the tile, so each tile draws only what it shows.

      Works for perspective and orthographic alike, so tiles join without
      seams.  Mono only: the stereo eye projections add their shift on top.
      Bumps Revision, so a linker redraws.  ClearCaptureWindow puts the camera
      back to drawing whole viewports. }
    procedure SetCaptureWindow(aFullAspect, aLeft, aTop, aRight, aBottom: Double);
    procedure ClearCaptureWindow;
    property  CaptureWindowOn: Boolean read FCaptureWindowOn;
    { Whole picture height / tile height while a capture window is set, else
      1: what a size in pixels measured on the tile is multiplied by.  The
      level-of-detail view uses it so tiles pick the levels the whole
      picture would. }
    function  CaptureWindowScale: Double;

    // --- Zoom to fit ---------------------------------------------------
    // The box these take is in WORLD coordinates and double precision - see
    // TvgScene.GetDataBounds, which produces exactly that.  Do not pass a
    // TvgAABB's corners from a scene with a WorldOrigin: those are local, and
    // adding the origin back in float32 is the rounding WorldOrigin exists
    // to avoid.
    //
    // aAspect is the viewport's width/height.  Pass the value the renderer
    // actually draws with - TvgBaseRenderEngine.GetViewportAspect - not the
    // camera's own stored AspectRatio, or the fit is correct for a window
    // shape nobody is looking at.  AspectRatio is never written by these.
    //
    // aMargin is the fraction of empty space left around the data.
    //
    // All three return False and change nothing when the box is empty
    // (aMax < aMin on any axis), which is what TvgScene.GetDataBounds
    // reports for a scene with no usable bounds.
    //
    // The fit is exact when the box is seen square on - the data touches the
    // margin on whichever screen axis binds.  Seen obliquely it is
    // conservative: the corner furthest out perpendicular to the view may be
    // at the BACK of the box, where perspective shrinks it, so everything is
    // on screen with some margin to spare.  Erring the other way would clip
    // the data, which is the one thing these must not do.

    { Frames all of aMin..aMax without turning the camera: keeps the current
      view direction and up vector, and only moves the eye - and, for an
      orthographic camera, widens the extent. }
    function ZoomAll(const aMin, aMax: TpvVector3D;
                     aAspect: Double;
                     aMargin: Double = CAMERA_DEFAULT_ZOOM_MARGIN): Boolean;

    { The same fit looking straight down the world up axis - a plan view.
      The screen's up becomes vgWorldForward: vgWorldUp is the view direction
      here, and an up vector parallel to the view direction collapses the
      cross products in RecalculateViewMatrix to zero. }
    function ZoomAllLookDown(const aMin, aMax: TpvVector3D;
                             aAspect: Double;
                             aMargin: Double = CAMERA_DEFAULT_ZOOM_MARGIN): Boolean;

    { Fit along a caller-supplied direction, for a named view - front, side,
      an isometric.  aDirection is the way the camera LOOKS, from the eye
      towards the data; it need not be normalised.  aUp is only a hint: the
      part of it along aDirection is removed, so a rough value works.  A caller
      passing an up vector parallel to aDirection gets False rather than a
      view matrix full of NaN. }
    function ZoomAllFromDirection(const aMin, aMax, aDirection, aUp: TpvVector3D;
                                  aAspect: Double;
                                  aMargin: Double = CAMERA_DEFAULT_ZOOM_MARGIN): Boolean;

    { World-space frustum planes of this camera's own projection, i.e. built
      with the stored FAspectRatio.  Indexed by FRUSTUM_PLANE_*.

      For CULLING, prefer GetFrustumPlanesForAspect: a renderer draws with
      GetViewProjectionMatrixForAspect(<its own viewport aspect>), and culling
      against a frustum built from a different aspect ratio will discard
      geometry that is actually on screen. }
    function GetFrustumPlanes : TvgFrustrumPlanes;

    { World-space frustum planes for the projection the caller actually
      renders with.  Pass the same aAspect handed to
      GetViewProjectionMatrixForAspect so the cull volume and the draw agree.
      Does not mutate any cached camera state, so it is safe to call
      concurrently from several renderer threads. }
    function GetFrustumPlanesForAspect(aAspect: Double) : TvgFrustrumPlanes; overload;

    { The same planes in coordinates relative to aOrigin, to cull geometry
      stored relative to it - see TvgScene.WorldOrigin. }
    function GetFrustumPlanesForAspect(aAspect: Double; const aOrigin: TpvVector3D) : TvgFrustrumPlanes; overload;

    { Screen-to-world ray through pixel (aScreenX, aScreenY) of a viewport
      aViewportWidth x aViewportHeight, y = 0 at the top.

      Built from the projection the renderer draws with - the viewport's own
      aspect, see GetViewProjectionMatrixForAspect - so the ray passes through
      whatever is on screen at that pixel even when the camera's stored
      AspectRatio differs from the window's.

      Returns the unit direction.  The overload with aOrigin also returns
      where the ray starts, on the near plane: for a perspective camera that
      is next to Position, but an orthographic camera's rays are parallel and
      start somewhere different for every pixel, so ray-casting code should
      use aOrigin rather than Position. }
    function ScreenToWorldRay(aScreenX, aScreenY: Double; aViewportWidth, aViewportHeight: Double): TpvVector3D; overload;
    function ScreenToWorldRay(aScreenX, aScreenY: Double; aViewportWidth, aViewportHeight: Double;
                              out aOrigin: TpvVector3D): TpvVector3D; overload;

    { World-to-screen projection: the inverse of ScreenToWorldRay.  Returns
      the pixel in x, y (y = 0 at the top) and the NDC depth in z. }
    function WorldToScreenPoint(const aWorldPoint: TpvVector3D; aViewportWidth, aViewportHeight: Double): TpvVector3D;

{ Returns VP matrix computed with aAspect substituted for FAspectRatio.
       Does NOT mutate FAspectRatio, FProjectionMatrix, or FUpdateFlags.
       Safe to call simultaneously from multiple renderer threads. }
    function GetViewProjectionMatrixForAspect(aAspect: Double): TpvMatrix4x4D; overload;

    { For geometry stored relative to aOrigin (see TvgScene.WorldOrigin): maps
      a LOCAL position to clip space.  Equivalent to
      Projection * View * Translate(aOrigin), but the eye's offset from the
      origin is taken before it enters the matrix, so a camera and data at
      survey coordinates produce only small translation terms - small enough
      that the result survives narrowing to a float32 mat4. }
    function GetViewProjectionMatrixForAspect(aAspect: Double; const aOrigin: TpvVector3D): TpvMatrix4x4D; overload;

    // --- Stereo (see TvgStereoSettings) ------------------------------------
    // Thread-safe like the mono getters, and none mutates cached state.
    // aAspect is ONE EYE's viewport aspect (half the window's for full
    // side-by-side).  An orthographic camera returns the mono results.

    { Where aEye is in the world: Position -/+ RightVector * EyeSeparation/2. }
    function EyePosition(aEye: TvgEye): TpvVector3D;

    // The mono view for geometry relative to aOrigin.
    function GetViewMatrixForOrigin(const aOrigin: TpvVector3D): TpvMatrix4x4D;

    { aEye's view for geometry relative to aOrigin: the mono view's axes
      (parallel eyes), moved to the eye. }
    function GetEyeViewMatrixForOrigin(aEye: TvgEye; const aOrigin: TpvVector3D): TpvMatrix4x4D;

    { aEye's off-axis projection: the mono projection for aAspect with its
      window shifted by -/+ (EyeSeparation/2) * Near / Convergence, so both
      eyes see the same window at Convergence.  Same Y field of view, depth
      range and Y flip as the mono projection. }
    function GetEyeProjectionMatrixForAspect(aEye: TvgEye; aAspect: Double): TpvMatrix4x4D;

    { Projection * View for aEye, local to aOrigin: what the renderer hands
      the GPU for that eye (the stereo GetViewProjectionMatrixForAspect). }
    function GetEyeViewProjectionMatrixForAspect(aEye: TvgEye; aAspect: Double;
                                                 const aOrigin: TpvVector3D): TpvMatrix4x4D;

    { One cull volume holding both eyes' frusta, local to aOrigin, so nothing
      either eye sees is culled.  Top, bottom, near and far are shared by the
      eyes.  The side planes are not simply each eye's outer plane: the two
      left planes cross at Convergence, and beyond it the RIGHT eye's is the
      outer one.  So the left plane is the right eye's, moved over to pass
      through the left eye (and the right plane the mirror of that) - outside
      both frusta at every distance. }
    function GetStereoFrustumPlanesForAspect(aAspect: Double; const aOrigin: TpvVector3D): TvgFrustrumPlanes;

    { The same for a viewer whose lenses set what each eye sees (see
      TvgViewerProfile): the projection is the given tangents instead of the
      camera's field of view and the convergence shift, with the camera's
      near and far planes.  Not for an orthographic camera, which returns the
      mono results for a projection of the tangents' shape. }
    function GetEyeProjectionMatrixForTangents(const aTangents: TvgEyeTangents): TpvMatrix4x4D;
    function GetStereoFrustumPlanesForTangents(const aLeft, aRight: TvgEyeTangents;
                                               const aOrigin: TpvVector3D): TvgFrustrumPlanes;

    // --- Properties ---
    property Position: TpvVector3D read FPosition write SetPosition;
    property Target: TpvVector3D read FTarget write SetTarget;
    property UpVector: TpvVector3D read FUpVector write SetUpVector;

    property ProjectionType: TCameraProjectionType read FProjectionType write SetProjectionType;
    property FieldOfView: Double read FFieldOfView write SetFieldOfView;
    property NearPlane: Double read FNearPlane write SetNearPlane;
    property FarPlane: Double read FFarPlane write SetFarPlane;
    property AspectRatio: Double read FAspectRatio write SetAspectRatio;

    property OrthLeft: Double read FOrthLeft;
    property OrthRight: Double read FOrthRight;
    property OrthTop: Double read FOrthTop;
    property OrthBottom: Double read FOrthBottom;

    property ForwardVector: TpvVector3D read GetForwardVector;
    property RightVector: TpvVector3D read GetRightVector;
    { The screen's up direction in the world: at right angles to the view
      and to RightVector, so it tilts as the camera pitches.  UpVector is
      the reference the camera orbits about, and stays put. }
    property ViewUpVector: TpvVector3D read GetViewUpVector;
    property Distance: Double read GetCameraDistance;
    { Bumped whenever view or projection inputs change.  Used by the HUD
      frame path to treat camera motion as a scene rebuild. }
    property Revision: UInt64 read GetRevision;

    property Name: string read FName write FName;

    { The stereo pair: eye separation, convergence, on/off.  Owned; assigning
      copies.  Changing it bumps Revision. }
    property Stereo: TvgStereoSettings read FStereo write SetStereo;
  end;

  TvgCameraManager = class;

  { One camera of a scene, as the Object Inspector and a DFM see it: a
    TvgCamera (owned) with its settings published.  TvgScene.Cameras is a
    collection of these, so the IDE's collection editor adds, removes and
    edits cameras, and IsDefault picks the one the scene draws with.

    SaveWithForm: whether the camera is kept in the form's DFM.  True for a
    camera made in the collection editor, or by AddBaseCamera ('Default');
    False for one handed over in code (AddCamera) - a loader's glTF camera or
    VRML Viewpoint comes back from the file, so a DFM does not keep it.  Set
    it True to keep such a camera.  Default True. }
  TvgCameraItem = class(TCollectionItem)
  private
    fCamera       : TvgCamera;
    fName         : string;
    fSaveWithForm : Boolean;
    fUpRead       : TpvVector3D;   // up as a DFM sets it, one part at a time
    function  GetManager: TvgCameraManager;
    procedure SetName(const Value: string);
    function  GetIsDefault: Boolean;
    procedure SetIsDefault(const Value: Boolean);
    function  GetPos(Index: Integer): Double;
    procedure SetPos(Index: Integer; const Value: Double);
    function  GetTargetPos(Index: Integer): Double;
    procedure SetTargetPos(Index: Integer; const Value: Double);
    function  GetUp(Index: Integer): Double;
    procedure SetUp(Index: Integer; const Value: Double);
    function  GetProjectionType: TCameraProjectionType;
    procedure SetProjectionType(const Value: TCameraProjectionType);
    function  GetFieldOfView: Double;
    procedure SetFieldOfView(const Value: Double);
    function  GetNearPlane: Double;
    procedure SetNearPlane(const Value: Double);
    function  GetFarPlane: Double;
    procedure SetFarPlane(const Value: Double);
    function  GetOrthoHeight: Double;
    procedure SetOrthoHeight(const Value: Double);
    function  GetStereo: TvgStereoSettings;
    procedure SetStereo(const Value: TvgStereoSettings);
    function  FovStored: Boolean;
    function  NearStored: Boolean;
    function  FarStored: Boolean;
    function  OrthoStored: Boolean;
  protected
    function  GetDisplayName: string; override;
    // Holds aCamera in place of the camera it has, which is freed.
    procedure TakeCamera(aCamera: TvgCamera);
    // Copies every setting of aSource onto this item's camera.
    procedure CopyCamera(aSource: TvgCamera);
  public
    constructor Create(Collection: TCollection); override;
    destructor Destroy; override;
    // Name, SaveWithForm and every camera setting; not IsDefault.
    procedure Assign(Source: TPersistent); override;

    property Camera  : TvgCamera read fCamera;
    property Manager : TvgCameraManager read GetManager;
  published
    // Unique within the scene (any case).  GetCamera looks cameras up by it.
    property Name         : string  read fName write SetName;
    // The camera the scene draws with (GetActiveCamera).  Setting it True
    // makes this one the default; there is always exactly one.
    property IsDefault    : Boolean read GetIsDefault write SetIsDefault stored GetIsDefault;
    property SaveWithForm : Boolean read fSaveWithForm write fSaveWithForm default True;

    // World coordinates (double).
    property PositionX : Double index 0 read GetPos write SetPos;
    property PositionY : Double index 1 read GetPos write SetPos;
    property PositionZ : Double index 2 read GetPos write SetPos;
    property TargetX   : Double index 0 read GetTargetPos write SetTargetPos;
    property TargetY   : Double index 1 read GetTargetPos write SetTargetPos;
    property TargetZ   : Double index 2 read GetTargetPos write SetTargetPos;
    property UpX       : Double index 0 read GetUp write SetUp;
    property UpY       : Double index 1 read GetUp write SetUp;
    property UpZ       : Double index 2 read GetUp write SetUp;

    { Switching to ptOrthographic sizes the view (OrthoHeight) to what the
      perspective view showed at the target, so the picture keeps its scale. }
    property ProjectionType : TCameraProjectionType read GetProjectionType write SetProjectionType default ptPerspective;
    // Degrees, vertical; perspective only.
    property FieldOfView    : Double read GetFieldOfView write SetFieldOfView stored FovStored;
    // Height of the orthographic view in scene units; the width follows the
    // window.  Setting it keeps the projection type.
    property OrthoHeight    : Double read GetOrthoHeight write SetOrthoHeight stored OrthoStored;
    property NearPlane      : Double read GetNearPlane write SetNearPlane stored NearStored;
    property FarPlane       : Double read GetFarPlane write SetFarPlane stored FarStored;
    property Stereo         : TvgStereoSettings read GetStereo write SetStereo;
  end;

  { A scene's cameras: a collection of TvgCameraItem, so it can be published
    (TvgScene.Cameras) and edited in the IDE.  Each item owns its TvgCamera.
    The camera methods (AddCamera, GetCamera, GetActiveCamera ...) are as they
    were when this was a dictionary; names are now matched in any case.

    OnChange fires after an item is added, removed or edited through its
    published properties - the scene repaints on it. }
  TvgCameraManager = class(TOwnedCollection)
  private
    FActiveCamera    : TvgCamera;
    FCriticalSection : TCriticalSection;
    FOnChange        : TNotifyEvent;
    function  GetItem(Index: Integer): TvgCameraItem;
    function  GetActiveName: string;
    procedure SetActiveName(const Value: string);
    // Inside BeginUpdate / EndUpdate - while a DFM is read, for one.
    // (TCollection.UpdateCount is protected.)
    function  IsUpdating: Boolean;
    // Makes the first camera other than aExcept's active (nil for none).
    procedure PickActiveExcept(aExcept: TvgCameraItem);
  protected
    procedure Update(Item: TCollectionItem); override;
  public
    constructor Create(aOwner: TPersistent = nil);
    destructor Destroy; override;
    // The active (default) camera is matched by name.
    procedure Assign(Source: TPersistent); override;

    // A new item with a new default camera, named Camera1, Camera2 ...
    function  Add: TvgCameraItem;
    // The item named aName (any case), or nil.
    function  FindItem(const aName: string): TvgCameraItem;
    // The item holding aCamera, or nil.
    function  ItemOf(aCamera: TvgCamera): TvgCameraItem;
    // aBase when no item has that name, else aBase1, aBase2 ...
    function  UniqueName(const aBase: string): string;

    Procedure AddBaseCamera(aName:String);
    //Only adds a camera if none exist (and then makes the first one active
    //if none is)

    { Hands aCamera to the scene, named aName: the manager owns it from now
      on.  A camera already called aName is replaced (and freed).  A camera
      the manager already holds is renamed.  Its SaveWithForm is False. }
    procedure AddCamera(const aName: string; aCamera: TvgCamera);
    function GetCamera(const aName: string): TvgCamera;
    procedure RemoveCamera(const aName: string);
    function GetCameraCount: Integer;
    // Every camera's name, sorted - for listing them (the scene summary).
    function GetCameraNames: TArray<string>;

    procedure SetActiveCamera(const aName: string);
    function GetActiveCamera: TvgCamera;

    Procedure SetAspectRatio(aWidth, aHeight :Integer);

    procedure ClearAll;

    property Items[Index: Integer]: TvgCameraItem read GetItem; default;
    // The active camera's name; setting it makes that camera active.
    property ActiveName: string read GetActiveName write SetActiveName;
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
  end;

{ Reports whether aProjection maps the near plane to z_ndc = 0 (the Vulkan
  convention) or to z_ndc = -1 (the OpenGL convention).  See the body for why
  this is probed rather than assumed. }
function vgProjectionIsZeroToOneDepth(const aProjection: TpvMatrix4x4D;
                                            aNearPlane : Double): Boolean;

{ Standard Gribb/Hartmann frustum plane extraction from a combined
  view-projection matrix, returning planes indexed by FRUSTUM_PLANE_*.
  Use vgProjectionIsZeroToOneDepth to decide aZeroToOneDepth. }
function vgExtractFrustumPlanes(const aVP: TpvMatrix4x4D;
                                      aZeroToOneDepth: Boolean): TvgFrustrumPlanes;

{ True if aBox might be visible inside aFrustum, False only when it is
  definitely outside and can be skipped.

  Conservative by design and in one direction only: it can return True for a
  box that turns out to be off screen (which merely wastes a draw), and must
  never return False for one that is on screen (which would make geometry
  disappear).  An empty box therefore tests as visible - a caller that has no
  bounds for an object has to draw it.

  aFrustum's planes must be normalised, which vgExtractFrustumPlanes
  guarantees; the test compares a plane distance against a box extent, so
  unnormalised planes would reject visible geometry. }
function vgFrustumTestAABB(const aFrustum: TvgFrustrumPlanes;
                           const aBox    : TvgAABB): Boolean;

{ aProjection narrowed to the window aLeft..aRight x aTop..aBottom of the
  picture it draws, as fractions of its width and height (0,0 top left, as
  Vulkan's NDC with the Y-flipped projections of TvgCamera).  The window then
  fills the viewport.  Applied in clip space, so it is exact for perspective
  and orthographic projections alike, and depth is unchanged.  A degenerate
  window returns aProjection unchanged. }
function vgApplyProjectionWindow(const aProjection: TpvMatrix4x4D;
                                 aLeft, aTop, aRight, aBottom: Double): TpvMatrix4x4D;

implementation

function vgApplyProjectionWindow(const aProjection: TpvMatrix4x4D;
                                 aLeft, aTop, aRight, aBottom: Double): TpvMatrix4x4D;
var
  X0, X1, Y0, Y1 : Double;
  SX, TX, SY, TY : Double;
  C              : Integer;
begin
  Result := aProjection;
  if (aRight <= aLeft) or (aBottom <= aTop) then exit;

  // The window in NDC: x -1 left .. +1 right, y -1 top .. +1 bottom.
  X0 := 2 * aLeft   - 1;
  X1 := 2 * aRight  - 1;
  Y0 := 2 * aTop    - 1;
  Y1 := 2 * aBottom - 1;

  // ndc' = S * ndc + T maps the window onto -1..+1.  In clip space, before
  // the divide by w, that is x' = S * x + T * w: row 0 (and row 1 for y)
  // becomes S times itself plus T times row 3.  RawComponents[column, row].
  SX := 2 / (X1 - X0);
  TX := -(X1 + X0) / (X1 - X0);
  SY := 2 / (Y1 - Y0);
  TY := -(Y1 + Y0) / (Y1 - Y0);
  for C := 0 to 3 do
  begin
    Result.RawComponents[C, 0] := SX * aProjection.RawComponents[C, 0] +
                                  TX * aProjection.RawComponents[C, 3];
    Result.RawComponents[C, 1] := SY * aProjection.RawComponents[C, 1] +
                                  TY * aProjection.RawComponents[C, 3];
  end;
end;

{ Reports whether aProjection maps the near plane to z_ndc = 0 (the Vulkan
  convention) or to z_ndc = -1 (the OpenGL convention), by projecting a point
  that sits exactly on the near plane and looking at where it lands.

  This is probed rather than assumed because the projections built in this
  unit are NOT consistent: the perspective path produces -1..1 while the
  orthographic path produces 0..1.  Probing keeps frustum extraction correct
  either way, and keeps it correct if that inconsistency is resolved later. }
function vgProjectionIsZeroToOneDepth(const aProjection: TpvMatrix4x4D;
                                            aNearPlane : Double): Boolean;
var
  NearPoint : TpvVector4D;
begin
  // Eye space looks down -Z, so the near plane sits at z = -aNearPlane.
  NearPoint := aProjection * TpvVector4D.Create(0, 0, -aNearPlane, 1);

  if SameValue(NearPoint.w, 0.0) then
  begin
    // Degenerate projection; assume the Vulkan convention rather than divide.
    Result := True;
    Exit;
  end;

  // z_ndc is ~0 for a 0..1 clip volume and ~-1 for a -1..1 one, so the
  // midpoint -0.5 separates them with plenty of margin for FP error.
  Result := (NearPoint.z / NearPoint.w) > -0.5;
end;

{ Standard Gribb/Hartmann plane extraction from a combined view-projection
  matrix, returning planes indexed by FRUSTUM_PLANE_*.

  aZeroToOneDepth selects the near-plane clip bound: the Vulkan convention
  clips at z_clip >= 0, the OpenGL one at z_clip >= -w_clip.  Use
  vgProjectionIsZeroToOneDepth to decide.

  Rows, not columns: aVP is used with the column-vector convention
  (clip := aVP * world), so each clip-space bound comes from a ROW of aVP.
  TpvMatrix4x4D stores column-major - RawComponents[c,r] - so indexing it as
  [row,col] silently extracts the planes of the TRANSPOSED matrix.
  TpvMatrix4x4 has a Rows[] property that hides this; TpvMatrix4x4D does not,
  so MatrixRow below reads the row out explicitly. }
function vgExtractFrustumPlanes(const aVP: TpvMatrix4x4D;
                                      aZeroToOneDepth: Boolean): TvgFrustrumPlanes;

  function MatrixRow(aRow: Integer): TpvVector4D;
  begin
    Result := TpvVector4D.Create(aVP.RawComponents[0, aRow],
                                 aVP.RawComponents[1, aRow],
                                 aVP.RawComponents[2, aRow],
                                 aVP.RawComponents[3, aRow]);
  end;

var
  RowX, RowY, RowZ, RowW : TpvVector4D;
  I      : Integer;
  Len    : Double;

begin
  RowX := MatrixRow(0);
  RowY := MatrixRow(1);
  RowZ := MatrixRow(2);
  RowW := MatrixRow(3);

  // -w <= x <= w   ->  inside when (w + x) >= 0 and (w - x) >= 0
  Result.Planes[FRUSTUM_PLANE_LEFT]   := RowW + RowX;
  Result.Planes[FRUSTUM_PLANE_RIGHT]  := RowW - RowX;

  // -w <= y <= w
  Result.Planes[FRUSTUM_PLANE_BOTTOM] := RowW + RowY;
  Result.Planes[FRUSTUM_PLANE_TOP]    := RowW - RowY;

  // Near bound differs by depth convention; the far bound (z <= w) does not.
  if aZeroToOneDepth then
    Result.Planes[FRUSTUM_PLANE_NEAR] := RowZ            // 0 <= z
  else
    Result.Planes[FRUSTUM_PLANE_NEAR] := RowW + RowZ;    // -w <= z

  Result.Planes[FRUSTUM_PLANE_FAR]    := RowW - RowZ;

  // Normalise by the length of the NORMAL (xyz) only.
  //
  // TpvVector4D.Normalize divides by the length of all four components, which
  // leaves the plane geometrically correct - any uniform scale preserves the
  // sign of A*x+B*y+C*z+D - but destroys the magnitude.  Culling tests compare
  // that value against a bounding volume's radius, so it has to be a real
  // distance, which means scaling by 1/|(A,B,C)|.
  for I := 0 to 5 do
  begin
    Len := Sqrt(Sqr(Result.Planes[I].x) +
                Sqr(Result.Planes[I].y) +
                Sqr(Result.Planes[I].z));

    if Len > 1e-12 then
    begin
      Result.Planes[I].x := Result.Planes[I].x / Len;
      Result.Planes[I].y := Result.Planes[I].y / Len;
      Result.Planes[I].z := Result.Planes[I].z / Len;
      Result.Planes[I].w := Result.Planes[I].w / Len;
    end;
    // A zero-length normal means a degenerate projection (a zero FOV or an
    // empty ortho box).  Leaving the plane as-is keeps the result finite;
    // every point then tests as inside it, which fails safe by drawing.
  end;
end;

{ ============================================================================ }
{ TvgAABB                                                                      }
{ ============================================================================ }

procedure TvgAABB.Reset;
begin
  Min   := TpvVector3.Create(0, 0, 0);
  Max   := TpvVector3.Create(0, 0, 0);
  Valid := False;
end;

procedure TvgAABB.GrowPoint(const aPoint: TpvVector3);
begin
  if Valid then
  begin
    Min := Min.Min(aPoint);   // component-wise
    Max := Max.Max(aPoint);
  end
  else
  begin
    Min   := aPoint;
    Max   := aPoint;
    Valid := True;
  end;
end;

procedure TvgAABB.GrowPoint(aX, aY, aZ: Single);
begin
  GrowPoint(TpvVector3.Create(aX, aY, aZ));
end;

procedure TvgAABB.GrowAABB(const aBox: TvgAABB);
begin
  if not aBox.Valid then Exit;   // nothing to add

  if Valid then
  begin
    Min := Min.Min(aBox.Min);
    Max := Max.Max(aBox.Max);
  end
  else
  begin
    Self := aBox;
  end;
end;

procedure TvgAABB.SetBounds(const aMin, aMax: TpvVector3);
begin
  // Order the components rather than trusting the caller, so a box passed in
  // with its corners swapped does not come out inside-out and cull wrongly.
  Min   := aMin.Min(aMax);
  Max   := aMin.Max(aMax);
  Valid := True;
end;

function TvgAABB.Centre: TpvVector3;
begin
  Result := (Min + Max) * 0.5;
end;

function TvgAABB.Extents: TpvVector3;
begin
  Result := (Max - Min) * 0.5;
end;

function TvgAABB.Size: TpvVector3;
begin
  if Valid then
    Result := Max - Min
  else
    Result := TpvVector3.Create(0, 0, 0);
end;

function TvgAABB.Radius: Single;
begin
  if Valid then
    Result := Extents.Length
  else
    Result := 0.0;
end;

function TvgAABB.Transform(const aMatrix: TpvMatrix4x4): TvgAABB;
var
  C, E : TpvVector3;
  TC   : TpvVector4;
begin
  if not Valid then
  begin
    Result.Reset;
    Exit;
  end;

  C := Centre;
  E := Extents;

  // Centre goes through the full transform (rotation, scale AND translation).
  TC := aMatrix * TpvVector4.Create(C.x, C.y, C.z, 1.0);

  // Extents go through the absolute value of the 3x3 basis only: translation
  // must not move a half-size, and the absolute value is what makes the
  // result enclose the rotated box rather than slice through it.
  E := aMatrix.MulAbsBasis(E);

  Result.Min   := TpvVector3.Create(TC.x - E.x, TC.y - E.y, TC.z - E.z);
  Result.Max   := TpvVector3.Create(TC.x + E.x, TC.y + E.y, TC.z + E.z);
  Result.Valid := True;
end;

{ ============================================================================ }
{ Frustum / AABB intersection                                                  }
{ ============================================================================ }

function vgFrustumTestAABB(const aFrustum: TvgFrustrumPlanes;
                           const aBox    : TvgAABB): Boolean;
var
  C, E : TpvVector3D;
  I    : Integer;
  D, R : Double;
  N    : TpvVector4D;
begin
  // No bounds means no basis on which to reject it - draw it.
  if not aBox.Valid then
    Exit(True);

  C := aBox.Centre;
  E := aBox.Extents;

  for I := 0 to 5 do
  begin
    N := aFrustum.Planes[I];

    // Signed distance from the box centre to the plane.  Positive is inside,
    // because the plane normals point into the frustum.
    D := (N.x * C.x) + (N.y * C.y) + (N.z * C.z) + N.w;

    // How far the box can reach towards the plane from its centre: the
    // extent projected onto the plane normal.  Using abs(N) with the extents
    // picks whichever corner is furthest out without testing all eight.
    R := (System.Abs(N.x) * E.x) +
         (System.Abs(N.y) * E.y) +
         (System.Abs(N.z) * E.z);

    // Even the nearest corner is on the outside of this plane, so the whole
    // box is - one plane is enough to reject.
    if D < -R then
      Exit(False);
  end;

  // Inside, or straddling a plane.  Note this can also return True for a box
  // in one of the corner regions outside two planes but outside neither one
  // on its own; that is the known false positive of plane-by-plane testing
  // and costs a draw, never a missing object.
  Result := True;
end;

{ ============================================================================ }
{ TvgCamera Implementation                                                    }
{ ============================================================================ }

constructor TvgCamera.Create;
begin
  inherited Create;
  FCriticalSection := TCriticalSection.Create;

  // The defaults below depend on the world axis convention, so hold it fixed
  // for as long as this camera lives.
  vgRetainAxisConvention;

  // Back from the origin, looking at it horizontally.  Both position and up
  // follow the convention: moving only the up vector would leave a Z-up
  // camera looking straight along its own up axis.
  FPosition        := vgFromYUp(0, 0, 5);
  FTarget          := TpvVector3D.Create(0, 0, 0);
  FUpVector        := vgWorldUp;

  FProjectionType := ptPerspective;
  FFieldOfView    := CAMERA_DEFAULT_FOV;
  FNearPlane      := CAMERA_DEFAULT_NEAR;
  FFarPlane       := CAMERA_DEFAULT_FAR;
  FAspectRatio    := CAMERA_DEFAULT_ASPECT;

  FOrthLeft       := -1.0;
  FOrthRight      := 1.0;
  FOrthTop        := 1.0;
  FOrthBottom     := -1.0;

  FUpdateFlags    := [cfViewDirty, cfProjectionDirty, cfFrustumDirty];
  FRevision       := 1;

  FName           := 'Camera_' + IntToStr(Integer(Self));

  FStereo          := TvgStereoSettings.Create;
  FStereo.OnChange := StereoChanged;

  RecalculateViewMatrix;
  RecalculateProjectionMatrix;
  RecalculateViewProjectionMatrix;
end;

destructor TvgCamera.Destroy;
begin
  FStereo.Free;
  FCriticalSection.Free;
  vgReleaseAxisConvention;
  inherited Destroy;
end;

procedure TvgCamera.InitializeAsDefault;
begin
  LookAt(
    vgFromYUp(0, 2, 5),
    TpvVector3D.Create(0, 0, 0),
    vgWorldUp
  );
  SetPerspective(CAMERA_DEFAULT_FOV, CAMERA_DEFAULT_ASPECT, CAMERA_DEFAULT_NEAR, CAMERA_DEFAULT_FAR);
end;
procedure TvgCamera.InitializeFromParameters(const aPosition, aTarget, aUpVector: TpvVector3D;
  aFOV: Double; aNear: Double; aFar: Double; aAspect: Double);
begin
  LookAt(aPosition, aTarget, aUpVector);
  SetPerspective(aFOV, aAspect, aNear, aFar);
end;

Function Vec_Equals(Vec1, Vec2:TpvVector3D):Boolean;
Begin
  Result := False;
  If IsZero(Vec1.x-vec2.x) and
     IsZero(Vec1.y-vec2.y) and
     IsZero(Vec1.z-vec2.z) then result := True;
End;

procedure TvgCamera.SetPosition(const Value: TpvVector3D);
begin
  FCriticalSection.Enter;
  try
    if not Vec_Equals(fPosition, Value) then
    begin
      FPosition := Value;
      InvalidateMatrices([cfViewDirty, cfFrustumDirty]);
    end;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.SetTarget(const Value: TpvVector3D);
begin
  FCriticalSection.Enter;
  try
    if not Vec_Equals(FTarget, Value) then
    begin
      FTarget := Value;
      InvalidateMatrices([cfViewDirty, cfFrustumDirty]);
    end;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.SetUpVector(const Value: TpvVector3D);
begin
  FCriticalSection.Enter;
  try
    if not Vec_Equals(FUpVector, Value) then
    begin
      FUpVector := Value.Normalize;
      InvalidateMatrices([cfViewDirty, cfFrustumDirty]);
    end;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.SetFieldOfView(const Value: Double);
begin
  FCriticalSection.Enter;
  try
    if not SameValue(FFieldOfView, Value) then
    begin
      FFieldOfView := EnsureRange(Value, 1.0, 179.0);
      InvalidateMatrices([cfProjectionDirty, cfFrustumDirty]);
    end;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.SetNearPlane(const Value: Double);
begin
  FCriticalSection.Enter;
  try
    if not SameValue(FNearPlane, Value) then
    begin
      FNearPlane := Max(0.0001, Value);
      if FNearPlane >= FFarPlane then
        FFarPlane := FNearPlane * 2;
      InvalidateMatrices([cfProjectionDirty, cfFrustumDirty]);
    end;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.SetFarPlane(const Value: Double);
begin
  FCriticalSection.Enter;
  try
    if not SameValue(FFarPlane, Value) then
    begin
      FFarPlane := Max(FNearPlane + 0.1, Value);
      InvalidateMatrices([cfProjectionDirty, cfFrustumDirty]);
    end;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.SetAspectRatio(const Value: Double);
begin
  FCriticalSection.Enter;
  try
    if not SameValue(FAspectRatio, Value) then
    begin
      FAspectRatio := Max(0.1, Value);
      InvalidateMatrices([cfProjectionDirty, cfFrustumDirty]);
    end;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.SetProjectionType(const Value: TCameraProjectionType);
begin
  FCriticalSection.Enter;
  try
    if FProjectionType <> Value then
    begin
      FProjectionType := Value;
      InvalidateMatrices([cfProjectionDirty, cfFrustumDirty]);
    end;
  finally
    FCriticalSection.Leave;
  end;
end;
procedure TvgCamera.InvalidateMatrices(aFlags: TCameraUpdateFlags);
begin
  FUpdateFlags := FUpdateFlags + aFlags;
  Inc(FRevision);
end;

{ TvgEyeView }

procedure TvgEyeView.Ray(aU, aV: Double; out aOrigin, aDirection: TpvVector3D);
var
  InvProj, InvView : TpvMatrix4x4D;
  N, F             : TpvVector3D;

  // Clip-space point back to eye space, perspective divide included.
  function Unproject(aZ: Double): TpvVector3D;
  var
    P : TpvVector4D;
  begin
    P      := InvProj * TpvVector4D.Create(2 * aU - 1, 2 * aV - 1, aZ, 1.0);
    Result := TpvVector3D.Create(P.x / P.w, P.y / P.w, P.z / P.w);
  end;

begin
  InvProj := Proj.Inverse;
  InvView := View.Inverse;
  // Depth 0 and 1 are both on the line whichever depth range Proj has.
  N := Unproject(0);
  F := Unproject(1);
  aOrigin    := InvView.MulHomogen(N);
  aDirection := InvView.MulBasis(F - N).Normalize;
end;

function TvgEyeView.ViewProjection: TpvMatrix4x4D;
begin
  // Proj * View, spelled View * Proj - see TvgCamera.RecalculateViewProjectionMatrix.
  Result := View * Proj;
end;

{ TvgStereoSettings }

constructor TvgStereoSettings.Create;
begin
  inherited Create;
  fEnabled       := True;
  fEyeSeparation := STEREO_DEFAULT_SEPARATION;
  fConvergence   := STEREO_DEFAULT_CONVERGENCE;
end;

procedure TvgStereoSettings.Assign(Source: TPersistent);
var
  S : TvgStereoSettings;
begin
  if Source is TvgStereoSettings then
  begin
    S := TvgStereoSettings(Source);
    fEnabled       := S.fEnabled;
    fEyeSeparation := S.fEyeSeparation;
    fConvergence   := S.fConvergence;
    fSwapEyes      := S.fSwapEyes;
    Changed;
  end
  else
    inherited Assign(Source);
end;

procedure TvgStereoSettings.Changed;
begin
  if Assigned(fOnChange) then
    fOnChange(Self);
end;

class function TvgStereoSettings.EyeSign(aEye: TvgEye): Double;
begin
  if aEye = eyLeft then Result := -1.0 else Result := 1.0;
end;

procedure TvgStereoSettings.SetEnabled(const Value: Boolean);
begin
  if Value = fEnabled then exit;
  fEnabled := Value;
  Changed;
end;

procedure TvgStereoSettings.SetEyeSeparation(const Value: Double);
var
  V : Double;
begin
  V := Max(0.0, Value);
  if V = fEyeSeparation then exit;
  fEyeSeparation := V;
  Changed;
end;

procedure TvgStereoSettings.SetConvergence(const Value: Double);
var
  V : Double;
begin
  // 0 or less would divide by zero (or put the window behind the eyes).
  if Value > 0 then V := Value else V := STEREO_DEFAULT_CONVERGENCE;
  if V = fConvergence then exit;
  fConvergence := V;
  Changed;
end;

procedure TvgStereoSettings.SetSwapEyes(const Value: Boolean);
begin
  if Value = fSwapEyes then exit;
  fSwapEyes := Value;
  Changed;
end;

function TvgStereoSettings.IsSeparationStored: Boolean;
begin
  Result := fEyeSeparation <> STEREO_DEFAULT_SEPARATION;
end;

function TvgStereoSettings.IsConvergenceStored: Boolean;
begin
  Result := fConvergence <> STEREO_DEFAULT_CONVERGENCE;
end;

{ TvgCamera }

procedure TvgCamera.SetStereo(const Value: TvgStereoSettings);
begin
  FStereo.Assign(Value);
end;

procedure TvgCamera.StereoChanged(Sender: TObject);
begin
  // Nothing cached depends on the stereo settings (the eye matrices are
  // built on request), but anything watching Revision must redraw.
  FCriticalSection.Enter;
  try
    InvalidateMatrices([]);
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.BuildEyeViewForOrigin(aEye: TvgEye; const aOrigin: TpvVector3D): TpvMatrix4x4D;
begin
  Result := BuildViewForOrigin(aOrigin);
  if FProjectionType <> ptPerspective then exit;
  // The eye is at Position + Sign * Sep/2 along the view's own X axis, so in
  // view space everything is Sign * Sep/2 the other way: only the X
  // translation changes, and the rotation stays the mono one (parallel axes).
  Result.RawComponents[3, 0] := Result.RawComponents[3, 0] -
                                TvgStereoSettings.EyeSign(aEye) * FStereo.EyeSeparation * 0.5;
end;

function TvgCamera.BuildEyeProjectionForAspect(aEye: TvgEye; aAspect: Double): TpvMatrix4x4D;
var
  f : Double;
begin
  Result := BuildProjectionForAspect(aAspect);
  if FProjectionType <> ptPerspective then exit;
  if aAspect <= 0 then aAspect := 1.0;    // as BuildProjectionForAspect
  // Off-axis: the window at the near plane moves by
  // -Sign * (Sep/2) * Near / Convergence, which in clip space is the z
  // column's x term - (r + l) / (r - l) of a general frustum - with
  // r - l = 2 * Near * aAspect / f.  A point Convergence ahead of the mono
  // camera then lands at the same x in both eyes (zero parallax), and one at
  // infinity at x = -that term.
  f := Cos(DegToRad(FFieldOfView) / 2) / Sin(DegToRad(FFieldOfView) / 2);
  Result.RawComponents[2, 0] := -TvgStereoSettings.EyeSign(aEye) *
                                FStereo.EyeSeparation * 0.5 * f /
                                (aAspect * FStereo.Convergence);
end;

function TvgCamera.EyePosition(aEye: TvgEye): TpvVector3D;
begin
  FCriticalSection.Enter;
  try
    if cfViewDirty in FUpdateFlags then
      RecalculateViewMatrix;
    Result := FPosition;
    if FProjectionType = ptPerspective then
      // Row 0 of the view rotation is the right axis - the one the eye
      // offset in BuildEyeViewForOrigin is measured along.
      Result := Result + TpvVector3D.Create(FViewMatrix.RawComponents[0, 0],
                                            FViewMatrix.RawComponents[1, 0],
                                            FViewMatrix.RawComponents[2, 0]) *
                         (TvgStereoSettings.EyeSign(aEye) * FStereo.EyeSeparation * 0.5);
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetViewMatrixForOrigin(const aOrigin: TpvVector3D): TpvMatrix4x4D;
begin
  FCriticalSection.Enter;
  try
    if cfViewDirty in FUpdateFlags then
      RecalculateViewMatrix;
    Result := BuildViewForOrigin(aOrigin);
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetEyeViewMatrixForOrigin(aEye: TvgEye; const aOrigin: TpvVector3D): TpvMatrix4x4D;
begin
  FCriticalSection.Enter;
  try
    if cfViewDirty in FUpdateFlags then
      RecalculateViewMatrix;
    Result := BuildEyeViewForOrigin(aEye, aOrigin);
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetEyeProjectionMatrixForAspect(aEye: TvgEye; aAspect: Double): TpvMatrix4x4D;
begin
  FCriticalSection.Enter;
  try
    Result := BuildEyeProjectionForAspect(aEye, aAspect);
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetEyeViewProjectionMatrixForAspect(aEye: TvgEye; aAspect: Double;
  const aOrigin: TpvVector3D): TpvMatrix4x4D;
begin
  FCriticalSection.Enter;
  try
    if cfViewDirty in FUpdateFlags then
      RecalculateViewMatrix;
    // Proj * View, spelled View * Proj - see RecalculateViewProjectionMatrix.
    Result := BuildEyeViewForOrigin(aEye, aOrigin) * BuildEyeProjectionForAspect(aEye, aAspect);
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetStereoFrustumPlanesForAspect(aAspect: Double;
  const aOrigin: TpvVector3D): TvgFrustrumPlanes;
var
  ProjL, ProjR : TpvMatrix4x4D;
  VPL, VPR     : TpvMatrix4x4D;
  EyeL, EyeR   : TpvVector3D;
  Right        : TpvVector3D;
  Half         : Double;
  NearDist     : Double;
  Persp        : Boolean;
  PL, PR       : TvgFrustrumPlanes;
  N            : TpvVector4D;
begin
  FCriticalSection.Enter;
  try
    if cfViewDirty in FUpdateFlags then
      RecalculateViewMatrix;
    ProjL    := BuildEyeProjectionForAspect(eyLeft,  aAspect);
    ProjR    := BuildEyeProjectionForAspect(eyRight, aAspect);
    VPL      := BuildEyeViewForOrigin(eyLeft,  aOrigin) * ProjL;
    VPR      := BuildEyeViewForOrigin(eyRight, aOrigin) * ProjR;
    NearDist := FNearPlane;
    Persp    := FProjectionType = ptPerspective;
    Right    := TpvVector3D.Create(FViewMatrix.RawComponents[0, 0],
                                   FViewMatrix.RawComponents[1, 0],
                                   FViewMatrix.RawComponents[2, 0]);
    Half     := FStereo.EyeSeparation * 0.5;
    // The eyes relative to aOrigin, subtracted first as everywhere else.
    EyeL     := (FPosition - aOrigin) - Right * Half;
    EyeR     := (FPosition - aOrigin) + Right * Half;
  finally
    FCriticalSection.Leave;
  end;

  // Outside the lock, like GetFrustumPlanesForAspect.
  PL := vgExtractFrustumPlanes(VPL, vgProjectionIsZeroToOneDepth(ProjL, NearDist));
  if not Persp then
    exit(PL);    // orthographic: both eyes are the mono view
  PR := vgExtractFrustumPlanes(VPR, vgProjectionIsZeroToOneDepth(ProjR, NearDist));

  // Top, bottom, near and far: the same plane for both eyes (each contains
  // the line through the eyes).  Sides: the steeper (outer-at-distance) of
  // each pair, re-anchored on the outer eye.  A side plane passes through
  // its eye, so D = -(normal . eye); the normals are unit (inward).
  Result := PL;
  N := PR.Planes[FRUSTUM_PLANE_LEFT];
  N.w := -(N.x * EyeL.x + N.y * EyeL.y + N.z * EyeL.z);
  Result.Planes[FRUSTUM_PLANE_LEFT] := N;
  N := PL.Planes[FRUSTUM_PLANE_RIGHT];
  N.w := -(N.x * EyeR.x + N.y * EyeR.y + N.z * EyeR.z);
  Result.Planes[FRUSTUM_PLANE_RIGHT] := N;
end;

function TvgCamera.GetEyeProjectionMatrixForTangents(const aTangents: TvgEyeTangents): TpvMatrix4x4D;
begin
  FCriticalSection.Enter;
  try
    // Depth, and the orthographic case, as every other projection.
    Result := BuildProjectionForAspect(aTangents.Aspect);
    if (FProjectionType = ptPerspective) and (aTangents.Width > 0) and (aTangents.Height > 0) then
    begin
      // A general frustum, Y negated for Vulkan as in BuildProjectionForAspect.
      Result.RawComponents[0, 0] := 2 / aTangents.Width;
      Result.RawComponents[1, 1] := -2 / aTangents.Height;
      Result.RawComponents[2, 0] := (aTangents.Right - aTangents.Left) / aTangents.Width;
      Result.RawComponents[2, 1] := -(aTangents.Top - aTangents.Bottom) / aTangents.Height;
    end;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetStereoFrustumPlanesForTangents(const aLeft, aRight: TvgEyeTangents;
  const aOrigin: TpvVector3D): TvgFrustrumPlanes;
var
  U        : TvgEyeTangents;
  Proj     : TpvMatrix4x4D;
  PL, PR   : TvgFrustrumPlanes;
  NearDist : Double;
begin
  // Both eyes with the widest of each side.  The same shape, so each eye's
  // own outer plane is outside the other's at every distance.
  U.Left   := Max(aLeft.Left,   aRight.Left);
  U.Right  := Max(aLeft.Right,  aRight.Right);
  U.Top    := Max(aLeft.Top,    aRight.Top);
  U.Bottom := Max(aLeft.Bottom, aRight.Bottom);

  Proj := GetEyeProjectionMatrixForTangents(U);
  PL   := vgExtractFrustumPlanes(GetEyeViewMatrixForOrigin(eyLeft, aOrigin) * Proj,
            vgProjectionIsZeroToOneDepth(Proj, FNearPlane));
  NearDist := FNearPlane;
  PR   := vgExtractFrustumPlanes(GetEyeViewMatrixForOrigin(eyRight, aOrigin) * Proj,
            vgProjectionIsZeroToOneDepth(Proj, NearDist));
  Result := PL;
  Result.Planes[FRUSTUM_PLANE_RIGHT] := PR.Planes[FRUSTUM_PLANE_RIGHT];
end;

function TvgCamera.GetRevision: UInt64;
begin
  FCriticalSection.Enter;
  try
    Result := FRevision;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.RecalculateViewMatrix;
var
  zaxis, xaxis, yaxis: TpvVector3D;
begin
  // Standard LookAt matrix (RH coordinate system, Vulkan-style)
  zaxis := (FPosition - FTarget).Normalize;
  xaxis := FUpVector.Cross(zaxis).Normalize;
  yaxis := zaxis.Cross(xaxis).Normalize;

  FViewMatrix.Columns[0] := TpvVector4D.Create(xaxis.X, yaxis.X, zaxis.X, 0);
  FViewMatrix.Columns[1] := TpvVector4D.Create(xaxis.Y, yaxis.Y, zaxis.Y, 0);
  FViewMatrix.Columns[2] := TpvVector4D.Create(xaxis.Z, yaxis.Z, zaxis.Z, 0);
  FViewMatrix.Columns[3] := TpvVector4D.Create(-xaxis.Dot(FPosition),
                                             -yaxis.Dot(FPosition),
                                             -zaxis.Dot(FPosition),  1 );

  // The inverse of a rigid transform, written down rather than computed:
  // the camera's axes are its columns and its position the translation.
  // A general Inverse would divide cofactors made of these million-unit
  // translations by the determinant, and throw away digits doing it.
  FInverseViewMatrix.Columns[0] := TpvVector4D.Create(xaxis.X, xaxis.Y, xaxis.Z, 0);
  FInverseViewMatrix.Columns[1] := TpvVector4D.Create(yaxis.X, yaxis.Y, yaxis.Z, 0);
  FInverseViewMatrix.Columns[2] := TpvVector4D.Create(zaxis.X, zaxis.Y, zaxis.Z, 0);
  FInverseViewMatrix.Columns[3] := TpvVector4D.Create(FPosition.X, FPosition.Y, FPosition.Z, 1);

  Exclude(FUpdateFlags, cfViewDirty);
  Include(FUpdateFlags, cfViewProjectionDirty);
end;

procedure TvgCamera.RecalculateProjectionMatrix;
var
  fovy, f, invDepth: Double;
begin
  case FProjectionType of
    ptPerspective:
    begin
      fovy := DegToRad(FFieldOfView) / 2;
      f := Cos(fovy) / Sin(fovy);
      invDepth := 1.0 / (FNearPlane - FFarPlane);

      FProjectionMatrix := TpvMatrix4x4D.Create(
        f / FAspectRatio, 0, 0, 0,
        0, f, 0, 0,
        0, 0, (FFarPlane + FNearPlane) * invDepth, -1,
        0, 0, 2 * FFarPlane * FNearPlane * invDepth, 0
      );
    end;

    ptOrthographic:
    begin
      invDepth := 1.0 / (FNearPlane - FFarPlane);

      FProjectionMatrix := TpvMatrix4x4D.Create(
        2 / (FOrthRight - FOrthLeft), 0, 0, 0,
        0, 2 / (FOrthTop - FOrthBottom), 0, 0,
        0, 0, invDepth, 0,
        -(FOrthRight + FOrthLeft) / (FOrthRight - FOrthLeft),
        -(FOrthTop + FOrthBottom) / (FOrthTop - FOrthBottom),
        FNearPlane * invDepth,
        1
      );
    end;
  end;

  FInverseProjectionMatrix := FProjectionMatrix.Inverse;
  Exclude(FUpdateFlags, cfProjectionDirty);
  Include(FUpdateFlags, cfViewProjectionDirty);
end;

procedure TvgCamera.RecalculateViewProjectionMatrix;
begin
  // Operand order looks backwards but is not: TpvMatrix4x4D's '*' multiplies
  // the RAW (column-major) arrays as if they were row-major, so 'A * B'
  // evaluates to B*A in normal matrix notation.  'View * Projection' is
  // therefore the one that yields Projection*View, i.e. the matrix a shader
  // applies as clip := VP * vec4(worldPos, 1).
  //
  // This matches PasVulkan's own convention - see TpvFrustum.Init in
  // PasVulkan.Frustum.pas, which builds aViewMatrix*aProjectionMatrix.
  FViewProjectionMatrix := FViewMatrix * FProjectionMatrix;
  Exclude(FUpdateFlags, cfViewProjectionDirty);
end;

procedure TvgCamera.UpdateMatrices;
begin
  // The getters used to rebuild the view or projection first - which clears
  // its dirty flag - and then test those same flags to decide whether the
  // product needed rebuilding.  It never did, so FViewProjectionMatrix stayed
  // whatever the constructor built.  cfViewProjectionDirty records it instead.
  if cfViewDirty in FUpdateFlags then
    RecalculateViewMatrix;
  if cfProjectionDirty in FUpdateFlags then
    RecalculateProjectionMatrix;
  if cfViewProjectionDirty in FUpdateFlags then
    RecalculateViewProjectionMatrix;
end;

function TvgCamera.GetViewMatrix: TpvMatrix4x4D;
begin
  FCriticalSection.Enter;
  try
    UpdateMatrices;
    Result := FViewMatrix;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetProjectionMatrix: TpvMatrix4x4D;
begin
  FCriticalSection.Enter;
  try
    UpdateMatrices;
    Result := FProjectionMatrix;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetViewProjectionMatrix: TpvMatrix4x4D;
begin
  FCriticalSection.Enter;
  try
    UpdateMatrices;
    Result := FViewProjectionMatrix;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.BuildProjectionForAspect(aAspect: Double): TpvMatrix4x4D;
var
  fovy, f    : Double;
  invDepth   : Double;
begin
  // This is identical to RecalculateProjectionMatrix but returns a stack
  // value, leaving FProjectionMatrix, FAspectRatio and FUpdateFlags alone.
  // Caller holds FCriticalSection.

  // A capture tile is drawn with the shape of the whole picture, whatever
  // the viewport's own shape - see SetCaptureWindow.
  if FCaptureWindowOn then aAspect := FCaptureAspect;

  // Guard against a bad viewport.  Applied to BOTH projection types: the
  // orthographic path divides by halfH * aAspect, so a zero aspect is a hard
  // divide-by-zero there rather than merely a wrong-looking image.
  if aAspect <= 0 then aAspect := 1.0;

  case FProjectionType of

    ptPerspective:
    begin
      fovy     := DegToRad(FFieldOfView) / 2;
      f        := Cos(fovy) / Sin(fovy);
      invDepth := 1.0 / (FNearPlane - FFarPlane);

      Result := TpvMatrix4x4D.Create(
        f / aAspect,  0,  0,  0,
        0,            -f, 0,  0,    // negated Y for Vulkan clip space
        0,            0,  (FFarPlane + FNearPlane) * invDepth, -1,
        0,            0,  2 * FFarPlane * FNearPlane * invDepth, 0
      );
    end;

    ptOrthographic:
    begin
      // For ortho the caller's aspect scales the horizontal extent;
      // we derive new left/right bounds while preserving the stored height.
      var halfH : Double := (FOrthTop - FOrthBottom) * 0.5;

      // An empty ortho box would divide by zero below.  Fall back to a unit
      // box so the caller gets a usable matrix instead of an exception.
      if SameValue(halfH, 0.0) then halfH := 1.0;

      var halfW : Double := halfH * aAspect;
      invDepth := 1.0 / (FNearPlane - FFarPlane);

      // Y negated for Vulkan clip space, as in the perspective branch.  It
      // was not, so an orthographic camera drew upside down compared with a
      // perspective one looking the same way.
      Result := TpvMatrix4x4D.Create(
        1 / halfW,  0,          0,          0,
        0,          -1 / halfH, 0,          0,
        0,          0,          invDepth,   0,
        0,          0,          FNearPlane * invDepth, 1
      );
    end;

  else
    // TpvMatrix4x4D has no Identity constant.
    Result := TpvMatrix4x4D.Create(1, 0, 0, 0,
                                   0, 1, 0, 0,
                                   0, 0, 1, 0,
                                   0, 0, 0, 1);
  end;

  if FCaptureWindowOn then
    Result := vgApplyProjectionWindow(Result, FCaptureLeft, FCaptureTop,
                                      FCaptureRight, FCaptureBottom);
end;

function TvgCamera.BuildViewForOrigin(const aOrigin: TpvVector3D): TpvMatrix4x4D;
var
  Eye : TpvVector3D;
  R   : Integer;
begin
  // Rows 0..2 of the rotation are the camera's axes, and the translation is
  // minus each axis dotted with the eye - the same arithmetic as
  // RecalculateViewMatrix, so an origin of (0,0,0) reproduces FViewMatrix
  // exactly.  Subtracting the origin FIRST is the point: the eye and the
  // origin are both survey-sized and nearly equal, and their difference is
  // exact in double, where the matrix product View * Translate(aOrigin)
  // would add and cancel million-unit terms.
  Result := FViewMatrix;
  Eye    := FPosition - aOrigin;
  for R := 0 to 2 do
    Result.RawComponents[3, R] := -((Result.RawComponents[0, R] * Eye.x) +
                                    (Result.RawComponents[1, R] * Eye.y) +
                                    (Result.RawComponents[2, R] * Eye.z));
end;

function TvgCamera.GetViewProjectionMatrixForAspect(aAspect: Double): TpvMatrix4x4D;
begin
  Result := GetViewProjectionMatrixForAspect(aAspect, TpvVector3D.Create(0, 0, 0));
end;

function TvgCamera.GetViewProjectionMatrixForAspect(aAspect: Double; const aOrigin: TpvVector3D): TpvMatrix4x4D;
var
  LocalProj  : TpvMatrix4x4D;
begin
  FCriticalSection.Enter;
  try
    // 1. Rebuild the view matrix if dirty (normal lazy path)
    if cfViewDirty in FUpdateFlags then
      RecalculateViewMatrix;

    // 2. Build a projection for the caller's aspect, touching no cached state
    LocalProj := BuildProjectionForAspect(aAspect);

    // 3. VP = Proj*View - see RecalculateViewProjectionMatrix for why that is
    //    spelled View * Proj with TpvMatrix4x4D's reversed '*'.
    Result := BuildViewForOrigin(aOrigin) * LocalProj;

  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetInverseViewMatrix: TpvMatrix4x4D;
begin
  FCriticalSection.Enter;
  try
    if cfViewDirty in FUpdateFlags then
      RecalculateViewMatrix;
    Result := FInverseViewMatrix;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetInverseProjectionMatrix: TpvMatrix4x4D;
begin
  FCriticalSection.Enter;
  try
    if cfProjectionDirty in FUpdateFlags then
      RecalculateProjectionMatrix;
    Result := FInverseProjectionMatrix;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetForwardVector: TpvVector3D;
begin
  FCriticalSection.Enter;
  try
    Result := (FTarget - FPosition).Normalize;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetRightVector: TpvVector3D;
begin
  FCriticalSection.Enter;
  try
    Result := ForwardVector.Cross(FUpVector).Normalize;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetViewUpVector: TpvVector3D;
begin
  FCriticalSection.Enter;
  try
    Result := RightVector.Cross(ForwardVector).Normalize;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.GetCameraDistance: Double;
begin
  FCriticalSection.Enter;
  try
    Result := (FTarget - FPosition).Length;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.LookAt(const aPosition, aTarget, aUpVector: TpvVector3D);
begin
  FCriticalSection.Enter;
  try
    FPosition := aPosition;
    FTarget := aTarget;
    FUpVector := aUpVector.Normalize;
    InvalidateMatrices([cfViewDirty, cfFrustumDirty]);
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.Move(const aNewPosition: TpvVector3D);
begin
  Position := aNewPosition;
end;

procedure TvgCamera.SetLookAtTarget(const aTarget: TpvVector3D);
begin
  Target := aTarget;
end;

procedure TvgCamera.Orbit(aYaw, aPitch: Double; aUseWorldUp: Boolean = True);
const
  // Degrees above or below the target the eye may reach.  At 90 the view
  // direction lines up with FUpVector, the cross products that build the view
  // matrix collapse to zero, and the matrix fills with NaN.
  MAX_ELEVATION = 89.0;
var
  direction: TpvVector3D;
  distance: Double;
  elevation: Double;
  cosYaw, sinYaw, cosPitch, sinPitch: Double;
  newDir: TpvVector3D;
  right, up: TpvVector3D;
begin
  FCriticalSection.Enter;
  try
    distance := (FPosition - FTarget).Length;
    if distance < 0.01 then distance := 0.01;

    direction := (FPosition - FTarget).Normalize;

    if aUseWorldUp then
    begin
      right := FUpVector.Cross(direction).Normalize;
      up := direction.Cross(right).Normalize;

      // up leans towards FUpVector, so positive pitch raises the eye.  Trim
      // the pitch so the eye stops short of the pole instead of passing it.
      elevation := RadToDeg(ArcSin(EnsureRange(direction.Dot(FUpVector), -1.0, 1.0)));
      aPitch := EnsureRange(elevation + aPitch, -MAX_ELEVATION, MAX_ELEVATION) - elevation;
    end
    else
    begin
      right := RightVector;
      up := ForwardVector.Cross(right).Normalize;
    end;

    // Apply pitch (rotation around right axis)
    cosPitch := Cos(DegToRad(aPitch));
    sinPitch := Sin(DegToRad(aPitch));
    newDir := direction * cosPitch + up * sinPitch;

    // Apply yaw: rotate about world up (Rodrigues).  The last term keeps the
    // part of newDir along the up axis, so yawing never changes the eye's
    // height above the target.
    cosYaw := Cos(DegToRad(aYaw));
    sinYaw := Sin(DegToRad(aYaw));
    direction := newDir * cosYaw +
                 FUpVector.Cross(newDir) * sinYaw +
                 FUpVector * (FUpVector.Dot(newDir) * (1.0 - cosYaw));

    FPosition := FTarget + direction * distance;
    InvalidateMatrices([cfViewDirty, cfFrustumDirty]);
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.Pan(aDeltaX, aDeltaY: Double);
var
  right, up: TpvVector3D;
  panAmount: Double;
begin
  FCriticalSection.Enter;
  try
    panAmount := Distance * 0.01; // Pan speed relative to distance
    right := RightVector;
    up := FUpVector;

    FPosition := FPosition + right * aDeltaX * panAmount - up * aDeltaY * panAmount;
    FTarget := FTarget + right * aDeltaX * panAmount - up * aDeltaY * panAmount;
    InvalidateMatrices([cfViewDirty, cfFrustumDirty]);
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.Zoom(aDeltaZoom: Double);
var
  distance: Double;
  newDistance: Double;
begin
  FCriticalSection.Enter;
  try
    // Not 'distance := Distance': the local variable hides the property, so
    // that line read the uninitialised local back into itself.
    distance := (FPosition - FTarget).Length;
    newDistance := distance * (1.0 - aDeltaZoom * 0.1);
    newDistance := EnsureRange(newDistance, 0.1, 100000.0);

    FPosition := FTarget + (FPosition - FTarget).Normalize * newDistance;
    InvalidateMatrices([cfViewDirty, cfFrustumDirty]);
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.Dolly(aDistance: Double);
begin
  FCriticalSection.Enter;
  try
    FPosition := FPosition + ForwardVector * aDistance;
    InvalidateMatrices([cfViewDirty, cfFrustumDirty]);
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.Look(aYaw, aPitch: Double);
const
  // As Orbit: at 90 the view direction lines up with FUpVector and the view
  // matrix's cross products collapse.
  MAX_ELEVATION = 89.0;
var
  direction : TpvVector3D;
  distance  : Double;
  elevation : Double;
  right, up : TpvVector3D;
  newDir    : TpvVector3D;
  cosYaw, sinYaw, cosPitch, sinPitch: Double;
begin
  FCriticalSection.Enter;
  try
    distance := (FTarget - FPosition).Length;
    if distance < 1e-9 then exit;   // no direction to turn

    // Orbit's maths with the roles swapped: the direction runs from the eye
    // to the target, and it is the target that moves.
    direction := (FTarget - FPosition) * (1.0 / distance);

    right := direction.Cross(FUpVector);
    if right.Length < 1e-12 then exit;   // looking straight along up
    right := right.Normalize;
    up    := right.Cross(direction).Normalize;

    // up leans towards FUpVector, so positive pitch raises the view.
    elevation := RadToDeg(ArcSin(EnsureRange(direction.Dot(FUpVector), -1.0, 1.0)));
    aPitch    := EnsureRange(elevation + aPitch, -MAX_ELEVATION, MAX_ELEVATION) - elevation;

    cosPitch := Cos(DegToRad(aPitch));
    sinPitch := Sin(DegToRad(aPitch));
    newDir   := direction * cosPitch + up * sinPitch;

    // Yaw about world up (Rodrigues); the last term keeps the up component,
    // so yawing never tilts the view.
    cosYaw := Cos(DegToRad(aYaw));
    sinYaw := Sin(DegToRad(aYaw));
    direction := newDir * cosYaw +
                 FUpVector.Cross(newDir) * sinYaw +
                 FUpVector * (FUpVector.Dot(newDir) * (1.0 - cosYaw));

    FTarget := FPosition + direction.Normalize * distance;
    InvalidateMatrices([cfViewDirty, cfFrustumDirty]);
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.Translate(const aDelta: TpvVector3D);
begin
  FCriticalSection.Enter;
  try
    FPosition := FPosition + aDelta;
    FTarget   := FTarget   + aDelta;
    InvalidateMatrices([cfViewDirty, cfFrustumDirty]);
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.SetPerspective(aFOVDegrees, aAspect, aNear, aFar: Double);
begin
  FCriticalSection.Enter;
  try
    FProjectionType := ptPerspective;
    FFieldOfView := EnsureRange(aFOVDegrees, 1.0, 179.0);
    FAspectRatio := Max(0.1, aAspect);
    FNearPlane := Max(0.0001, aNear);
    FFarPlane := Max(FNearPlane + 0.1, aFar);
    InvalidateMatrices([cfProjectionDirty, cfFrustumDirty]);
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.SetOrthographic(aLeft, aRight, aTop, aBottom, aNear, aFar: Double);
begin
  FCriticalSection.Enter;
  try
    FProjectionType := ptOrthographic;
    FOrthLeft := aLeft;
    FOrthRight := aRight;
    FOrthTop := aTop;
    FOrthBottom := aBottom;
    FNearPlane := Max(0.0001, aNear);
    FFarPlane := Max(FNearPlane + 0.1, aFar);
    InvalidateMatrices([cfProjectionDirty, cfFrustumDirty]);
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.SetOrthographicScale(aViewWidthMm, aViewHeightMm, aMmPerUnit: Double);
var
  HalfW, HalfH : Double;
begin
  if (aViewWidthMm <= 0) or (aViewHeightMm <= 0) or (aMmPerUnit <= 0) then exit;
  HalfW := 0.5 * aViewWidthMm  / aMmPerUnit;
  HalfH := 0.5 * aViewHeightMm / aMmPerUnit;
  SetOrthographic(-HalfW, HalfW, HalfH, -HalfH, FNearPlane, FFarPlane);
end;

procedure TvgCamera.SetCaptureWindow(aFullAspect, aLeft, aTop, aRight, aBottom: Double);
begin
  if (aFullAspect <= 0) or (aRight <= aLeft) or (aBottom <= aTop) then exit;
  FCriticalSection.Enter;
  try
    FCaptureWindowOn := True;
    FCaptureAspect   := aFullAspect;
    FCaptureLeft     := aLeft;
    FCaptureTop      := aTop;
    FCaptureRight    := aRight;
    FCaptureBottom   := aBottom;
    InvalidateMatrices([cfProjectionDirty, cfFrustumDirty]);
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCamera.ClearCaptureWindow;
begin
  FCriticalSection.Enter;
  try
    if FCaptureWindowOn then
    begin
      FCaptureWindowOn := False;
      InvalidateMatrices([cfProjectionDirty, cfFrustumDirty]);
    end;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCamera.CaptureWindowScale: Double;
begin
  FCriticalSection.Enter;
  try
    if FCaptureWindowOn then
      Result := 1.0 / (FCaptureBottom - FCaptureTop)
    else
      Result := 1.0;
  finally
    FCriticalSection.Leave;
  end;
end;

{ ---------------------------------------------------------------------------
  Zoom to fit
  --------------------------------------------------------------------------- }

function TvgCamera.FitToBounds(const aMin, aMax, aDirection, aUp: TpvVector3D;
                               aAspect, aMargin: Double): Boolean;
const
  // Below this the basis vectors are not usable: an up vector parallel to the
  // view direction, or a box with no size at all.
  FIT_EPSILON = 1.0e-9;

  // How much of the way to the nearest data the near plane is placed.  The
  // near plane only has to clear the front of the box, so anything below 1
  // works; 0.05 leaves about 20x of room to dolly in afterwards before
  // geometry starts clipping, while keeping far/near near 10^2 for a survey-
  // sized dataset.  Leaving it at CAMERA_DEFAULT_NEAR (0.01) instead would
  // give such a scene a depth ratio around 10^8 and z-fighting throughout.
  NEAR_FRACTION = 0.05;
var
  ProjType     : TCameraProjectionType;
  FOV          : Double;
  C, F, R, U   : TpvVector3D;
  Corner, D    : TpvVector3D;
  halfW,
  halfH,
  halfD        : Double;
  Scale, MinExt: Double;
  T, Dist,
  Pad,
  NearP, FarP  : Double;
  Eye          : TpvVector3D;
  I            : Integer;
begin
  Result := False;

  // An empty box is the caller's "there is no data" answer - see
  // TvgScene.GetDataBounds - and must not move the camera.
  if (aMax.x < aMin.x) or (aMax.y < aMin.y) or (aMax.z < aMin.z) then
    Exit;

  // A viewport of zero or negative width/height is a window that has not been
  // sized yet; square is the same safe default GetViewportAspect uses.
  if aAspect <= 0 then
    aAspect := 1.0;

  // The whole promise of this call is that every point is on screen, so a
  // margin that would crop the data is refused rather than honoured.
  aMargin := Max(1.0, aMargin);

  // Orthonormal camera basis.  U is re-derived from R and F rather than used
  // as given, so a caller may pass a rough up vector - anything not parallel
  // to the direction - and still get a level horizon.
  F := aDirection;
  if F.Length < FIT_EPSILON then Exit;
  F := F.Normalize;

  R := F.Cross(aUp);
  if R.Length < FIT_EPSILON then Exit;   // up parallel to the view direction
  R := R.Normalize;

  U := R.Cross(F).Normalize;

  C := (aMin + aMax) * 0.5;

  // Half-size of the box measured along each camera axis.  Taken over all
  // eight corners rather than from the extents, so the same code would still
  // be right if the box ever stopped being axis aligned.
  halfW := 0;
  halfH := 0;
  halfD := 0;
  for I := 0 to 7 do
  begin
    if (I and 1) = 0 then Corner.x := aMin.x else Corner.x := aMax.x;
    if (I and 2) = 0 then Corner.y := aMin.y else Corner.y := aMax.y;
    if (I and 4) = 0 then Corner.z := aMin.z else Corner.z := aMax.z;

    D     := Corner - C;
    halfW := Max(halfW, Abs(D.Dot(R)));
    halfH := Max(halfH, Abs(D.Dot(U)));
    halfD := Max(halfD, Abs(D.Dot(F)));
  end;

  Scale := Max(Max(halfW, halfH), halfD);
  if Scale < FIT_EPSILON then
  begin
    // Every corner is the same point.  There is nothing to frame, so frame a
    // unit box about it: the caller gets a camera centred on the point and a
    // sane near/far, rather than one pressed up against it.
    halfW := 0.5;
    halfH := 0.5;
    halfD := 0.5;
    Scale := 0.5;
  end;

  // A flat dataset - a height field seen from above has halfD of exactly zero
  // - would otherwise divide by zero below.  Relative to the box, so the floor
  // means the same thing at survey scale as it does near the origin.
  MinExt := Scale * 1.0e-6;
  halfW  := Max(halfW, MinExt);
  halfH  := Max(halfH, MinExt);
  halfD  := Max(halfD, MinExt);

  // Margin applies to what is being framed - the screen-plane extent.  Depth
  // is only cleared, never framed, so halfD is left alone.
  halfW := halfW * aMargin;
  halfH := halfH * aMargin;

  FCriticalSection.Enter;
  try
    ProjType := FProjectionType;
    FOV      := FFieldOfView;
  finally
    FCriticalSection.Leave;
  end;

  if ProjType = ptOrthographic then
  begin
    // BuildProjectionForAspect keeps the stored HEIGHT and derives the width
    // as halfH * aAspect, discarding OrthLeft/OrthRight entirely.  Fitting
    // therefore means solving for the height: widening left/right to the data
    // and stopping there frames correctly at one aspect ratio and clips the
    // data at every other one.
    halfH := Max(halfH, halfW / aAspect);
    halfW := halfH * aAspect;

    // Clearance in front of and behind the data.  Proportional to the scene,
    // so it is neither swallowed by survey coordinates nor enormous next to a
    // small model.
    Pad := Max(halfD, halfH) * 0.1 + CAMERA_MIN_NEAR;

    Eye   := C - F * (halfD + Pad);
    NearP := Pad * 0.5;                  // half way to the near face
    FarP  := halfD * 2 + Pad * 2;        // past the far face

    LookAt(Eye, C, U);
    SetOrthographic(-halfW, halfW, halfH, -halfH, NearP, FarP);
  end
  else
  begin
    // FieldOfView is the full VERTICAL angle: RecalculateProjectionMatrix puts
    // f = cot(FOV/2) unscaled in the Y column and divides X by the aspect.
    // So the vertical half-extent visible at distance d is d * tan(FOV/2),
    // and the horizontal one that times the aspect.
    T := Tan(DegToRad(EnsureRange(FOV, 1.0, 179.0)) * 0.5);
    if T < FIT_EPSILON then T := FIT_EPSILON;

    // Whichever of the two constraints needs the greater distance wins; the
    // half-depth then pushes the eye back past the near face of the box, so a
    // fit computed at the centre does not clip the front half of the data.
    Dist := Max(halfH / T, halfW / (T * aAspect)) + halfD;

    Eye   := C - F * Dist;

    // Dist - halfD is the gap to the nearest data, and is strictly positive.
    NearP := Max(CAMERA_MIN_NEAR, (Dist - halfD) * NEAR_FRACTION);
    FarP  := (Dist + halfD) * 1.5;

    LookAt(Eye, C, U);

    // NOT SetPerspective: that writes FAspectRatio, and aAspect here is the
    // viewport's shape, not the camera's design aspect.  PrepareFrameGlobalData
    // relies on FAspectRatio staying the camera's own.  Near before far, so
    // SetNearPlane's "near must be below far" guard cannot push the far plane
    // somewhere we then have to undo.
    NearPlane := NearP;
    FarPlane  := FarP;
  end;

  Result := True;
end;

function TvgCamera.ZoomAll(const aMin, aMax: TpvVector3D;
                           aAspect: Double; aMargin: Double): Boolean;
var
  Dir, Up : TpvVector3D;
begin
  FCriticalSection.Enter;
  try
    Dir := FTarget - FPosition;
    Up  := FUpVector;
  finally
    FCriticalSection.Leave;
  end;

  // A camera sitting exactly on its own target has no direction to keep.
  // Fall back to the default view rather than refusing to zoom.
  if Dir.Length < 1.0e-9 then
    Dir := vgFromYUp(0, 0, -1);

  Result := FitToBounds(aMin, aMax, Dir, Up, aAspect, aMargin);
end;

function TvgCamera.ZoomAllLookDown(const aMin, aMax: TpvVector3D;
                                   aAspect: Double; aMargin: Double): Boolean;
begin
  // Looking along -vgWorldUp, so the up vector cannot be vgWorldUp: it is the
  // view direction, and FUpVector.Cross(zaxis) in RecalculateViewMatrix would
  // be zero.  vgWorldForward puts world forward at the top of the screen and
  // vgWorldRight to the right in either axis convention - north up, east
  // right, the usual plan view.
  Result := FitToBounds(aMin, aMax, -vgWorldUp, vgWorldForward, aAspect, aMargin);
end;

function TvgCamera.ZoomAllFromDirection(const aMin, aMax, aDirection, aUp: TpvVector3D;
                                        aAspect: Double; aMargin: Double): Boolean;
begin
  Result := FitToBounds(aMin, aMax, aDirection, aUp, aAspect, aMargin);
end;

function TvgCamera.GetFrustumPlanes: TvgFrustrumPlanes;
var
  VP       : TpvMatrix4x4D;
  Proj     : TpvMatrix4x4D;
  NearDist : Double;
begin
  FCriticalSection.Enter;
  try
    UpdateMatrices;

    VP       := FViewProjectionMatrix;
    Proj     := FProjectionMatrix;
    NearDist := FNearPlane;
  finally
    FCriticalSection.Leave;
  end;

  // Not cached, so cfFrustumDirty is deliberately left alone: nothing in this
  // unit ever tests it, and clearing it here would be an unsynchronised write
  // to FUpdateFlags from whichever thread happened to ask for the planes.
  Result := vgExtractFrustumPlanes(VP,
              vgProjectionIsZeroToOneDepth(Proj, NearDist));
end;

function TvgCamera.GetFrustumPlanesForAspect(aAspect: Double): TvgFrustrumPlanes;
begin
  Result := GetFrustumPlanesForAspect(aAspect, TpvVector3D.Create(0, 0, 0));
end;

function TvgCamera.GetFrustumPlanesForAspect(aAspect: Double; const aOrigin: TpvVector3D): TvgFrustrumPlanes;
var
  LocalProj : TpvMatrix4x4D;
  VP        : TpvMatrix4x4D;
  NearDist  : Double;
begin
  FCriticalSection.Enter;
  try
    if cfViewDirty in FUpdateFlags then
      RecalculateViewMatrix;

    // Same projection, and the same VP composition, that
    // GetViewProjectionMatrixForAspect hands the renderer - so the volume
    // culled against is exactly the volume drawn.
    LocalProj := BuildProjectionForAspect(aAspect);
    VP        := BuildViewForOrigin(aOrigin) * LocalProj;
    NearDist  := FNearPlane;
  finally
    FCriticalSection.Leave;
  end;

  // Deliberately outside the lock: operates only on the locals above, so
  // several renderer threads can extract their own planes concurrently.
  Result := vgExtractFrustumPlanes(VP,
              vgProjectionIsZeroToOneDepth(LocalProj, NearDist));
end;

function TvgCamera.ScreenToWorldRay(aScreenX, aScreenY: Double; aViewportWidth, aViewportHeight: Double): TpvVector3D;
var
  Origin : TpvVector3D;
begin
  Result := ScreenToWorldRay(aScreenX, aScreenY, aViewportWidth, aViewportHeight, Origin);
end;

function TvgCamera.ScreenToWorldRay(aScreenX, aScreenY: Double; aViewportWidth, aViewportHeight: Double;
                                    out aOrigin: TpvVector3D): TpvVector3D;

  // Clip-space point back to eye space, perspective divide included.
  function Unproject(const aInvProj: TpvMatrix4x4D; aX, aY, aZ: Double): TpvVector3D;
  var
    P : TpvVector4D;
  begin
    P      := aInvProj * TpvVector4D.Create(aX, aY, aZ, 1.0);
    Result := TpvVector3D.Create(P.x / P.w, P.y / P.w, P.z / P.w);
  end;

var
  Proj, InvView     : TpvMatrix4x4D;
  NearDist          : Double;
  NearZ, NX, NY     : Double;
  EyeNear, EyeFar   : TpvVector3D;
begin
  FCriticalSection.Enter;
  try
    if cfViewDirty in FUpdateFlags then
      RecalculateViewMatrix;

    if (aViewportWidth <= 0) or (aViewportHeight <= 0) then
    begin
      // No viewport, no pixel: the best available ray is the view direction.
      aOrigin := FPosition;
      Result  := (FTarget - FPosition).Normalize;
      Exit;
    end;

    Proj     := BuildProjectionForAspect(aViewportWidth / aViewportHeight);
    InvView  := FInverseViewMatrix;
    NearDist := FNearPlane;
  finally
    FCriticalSection.Leave;
  end;

  // This used to apply inverse(view) * inverse(projection) to one far-plane
  // point and normalise its xyz, with no perspective divide and without
  // subtracting the eye.  That is the direction from the WORLD ORIGIN to the
  // far point, which only resembles the view ray while the camera sits near
  // the origin - off by 6 degrees at (1000, 0, 1000) and pointing nearly
  // straight up at (0, 100000, 0).
  //
  // Instead: unproject a near-plane and a far-plane point into EYE space,
  // where the numbers are small, and only then take them to world space
  // with the rigid inverse view.

  // Vulkan's viewport maps y = 0 to NDC -1 (the top), and BuildProjection-
  // ForAspect already negates Y to match, so no flip here.
  NX := 2.0 * aScreenX / aViewportWidth  - 1.0;
  NY := 2.0 * aScreenY / aViewportHeight - 1.0;

  if vgProjectionIsZeroToOneDepth(Proj, NearDist) then
    NearZ := 0.0
  else
    NearZ := -1.0;

  EyeNear := Unproject(Proj.Inverse, NX, NY, NearZ);
  EyeFar  := Unproject(Proj.Inverse, NX, NY, 1.0);

  aOrigin := InvView.MulHomogen(EyeNear);
  Result  := InvView.MulBasis(EyeFar - EyeNear).Normalize;
end;

function TvgCamera.WorldToScreenPoint(const aWorldPoint: TpvVector3D; aViewportWidth, aViewportHeight: Double): TpvVector3D;
var
  View, Proj : TpvMatrix4x4D;
  Eye, Clip  : TpvVector4D;
begin
  // A degenerate viewport or a point in the eye plane lands on NDC (0,0,0).
  Result := TpvVector3D.Create(aViewportWidth * 0.5, aViewportHeight * 0.5, 0);
  if (aViewportWidth <= 0) or (aViewportHeight <= 0) then
    Exit;

  FCriticalSection.Enter;
  try
    if cfViewDirty in FUpdateFlags then
      RecalculateViewMatrix;
    View := FViewMatrix;
    Proj := BuildProjectionForAspect(aViewportWidth / aViewportHeight);
  finally
    FCriticalSection.Leave;
  end;

  // The same projection and pixel mapping as ScreenToWorldRay, so the two are
  // exact inverses and both agree with what the renderer draws.  View first:
  // it cancels the point's large world position against the camera's while
  // the values are still exact, and the projection then sees small numbers.
  Eye  := View * TpvVector4D.Create(aWorldPoint.X, aWorldPoint.Y, aWorldPoint.Z, 1.0);
  Clip := Proj * Eye;

  if Clip.W = 0 then
    Exit;

  Result.X := (Clip.X / Clip.W + 1.0) * 0.5 * aViewportWidth;
  Result.Y := (Clip.Y / Clip.W + 1.0) * 0.5 * aViewportHeight;
  Result.Z :=  Clip.Z / Clip.W;
end;

{ ============================================================================ }
{ TvgCameraItem Implementation                                               }
{ ============================================================================ }

constructor TvgCameraItem.Create(Collection: TCollection);
begin
  // Ready before the collection hears of it (Add fires OnChange).
  fCamera       := TvgCamera.Create;
  fSaveWithForm := True;
  fUpRead       := TpvVector3D.Create(0, 0, 0);
  if Collection is TvgCameraManager then
    fName := TvgCameraManager(Collection).UniqueName('Camera')
  else
    fName := 'Camera';
  fCamera.Name := fName;

  inherited Create(Collection);

  if Assigned(Manager) and not Assigned(Manager.FActiveCamera) then
    Manager.FActiveCamera := fCamera;
end;

destructor TvgCameraItem.Destroy;
begin
  if Assigned(Manager) and (Manager.FActiveCamera = fCamera) then
    Manager.PickActiveExcept(Self);
  FreeAndNil(fCamera);
  inherited Destroy;
end;

function TvgCameraItem.GetManager: TvgCameraManager;
begin
  if Collection is TvgCameraManager then
    Result := TvgCameraManager(Collection)
  else
    Result := nil;
end;

function TvgCameraItem.GetDisplayName: string;
begin
  Result := fName;
  if Result = '' then
    Result := inherited GetDisplayName;
end;

procedure TvgCameraItem.TakeCamera(aCamera: TvgCamera);
var
  Old : TvgCamera;
begin
  if not Assigned(aCamera) or (aCamera = fCamera) then Exit;
  Old     := fCamera;
  fCamera := aCamera;
  fCamera.Name := fName;
  if Assigned(Manager) and (Manager.FActiveCamera = Old) then
    Manager.FActiveCamera := fCamera;
  Old.Free;
end;

procedure TvgCameraItem.CopyCamera(aSource: TvgCamera);
begin
  if not Assigned(aSource) or (aSource = fCamera) then Exit;
  fCamera.LookAt(aSource.Position, aSource.Target, aSource.UpVector);
  // The orthographic box, then the perspective lens, then the type: each
  // Set* switches the type, so it goes last.
  fCamera.SetOrthographic(aSource.OrthLeft, aSource.OrthRight, aSource.OrthTop,
                          aSource.OrthBottom, aSource.NearPlane, aSource.FarPlane);
  fCamera.SetPerspective(aSource.FieldOfView, aSource.AspectRatio,
                         aSource.NearPlane, aSource.FarPlane);
  fCamera.ProjectionType := aSource.ProjectionType;
  fCamera.Stereo := aSource.Stereo;
end;

procedure TvgCameraItem.Assign(Source: TPersistent);
begin
  if Source is TvgCameraItem then
  begin
    fName         := TvgCameraItem(Source).fName;
    fCamera.Name  := fName;
    fSaveWithForm := TvgCameraItem(Source).fSaveWithForm;
    CopyCamera(TvgCameraItem(Source).fCamera);
    Changed(False);
  end
  else
    inherited Assign(Source);
end;

procedure TvgCameraItem.SetName(const Value: string);
var
  Other : TvgCameraItem;
begin
  if Value = fName then Exit;
  if Trim(Value) = '' then
    raise EArgumentException.Create('A camera needs a name');
  if Assigned(Manager) then
  begin
    Other := Manager.FindItem(Value);
    if Assigned(Other) and (Other <> Self) then
      raise EArgumentException.CreateFmt('There is already a camera named "%s"', [Value]);
  end;
  fName := Value;
  fCamera.Name := Value;
  Changed(False);
end;

function TvgCameraItem.GetIsDefault: Boolean;
begin
  Result := Assigned(Manager) and (Manager.GetActiveCamera = fCamera);
end;

procedure TvgCameraItem.SetIsDefault(const Value: Boolean);
begin
  // There is always one default: setting False changes nothing, set another
  // camera True instead.
  if not Value or not Assigned(Manager) then Exit;
  if Manager.GetActiveCamera = fCamera then Exit;
  Manager.FCriticalSection.Enter;
  try
    Manager.FActiveCamera := fCamera;
  finally
    Manager.FCriticalSection.Leave;
  end;
  Changed(True);   // every item's IsDefault may have changed
end;

function TvgCameraItem.GetPos(Index: Integer): Double;
var
  V : TpvVector3D;
begin
  V := fCamera.Position;
  case Index of
    0: Result := V.x;
    1: Result := V.y;
  else Result := V.z;
  end;
end;

procedure TvgCameraItem.SetPos(Index: Integer; const Value: Double);
var
  V : TpvVector3D;
begin
  V := fCamera.Position;
  case Index of
    0: V.x := Value;
    1: V.y := Value;
  else V.z := Value;
  end;
  fCamera.Position := V;
  Changed(False);
end;

function TvgCameraItem.GetTargetPos(Index: Integer): Double;
var
  V : TpvVector3D;
begin
  V := fCamera.Target;
  case Index of
    0: Result := V.x;
    1: Result := V.y;
  else Result := V.z;
  end;
end;

procedure TvgCameraItem.SetTargetPos(Index: Integer; const Value: Double);
var
  V : TpvVector3D;
begin
  V := fCamera.Target;
  case Index of
    0: V.x := Value;
    1: V.y := Value;
  else V.z := Value;
  end;
  fCamera.Target := V;
  Changed(False);
end;

function TvgCameraItem.GetUp(Index: Integer): Double;
var
  V : TpvVector3D;
begin
  V := fCamera.UpVector;
  case Index of
    0: Result := V.x;
    1: Result := V.y;
  else Result := V.z;
  end;
end;

procedure TvgCameraItem.SetUp(Index: Integer; const Value: Double);
var
  V : TpvVector3D;
begin
  // SetUpVector normalises, so while a DFM is read (the collection is
  // updating) the parts are gathered from zero: starting from the camera's
  // up, (0,0,-1) read over (0,1,0) would pass through (0,1,-1).
  if Assigned(Manager) and Manager.IsUpdating then
    V := fUpRead
  else
    V := fCamera.UpVector;
  case Index of
    0: V.x := Value;
    1: V.y := Value;
  else V.z := Value;
  end;
  fUpRead := V;
  // A zero vector has no direction: wait for the next part.
  if IsZero(V.x) and IsZero(V.y) and IsZero(V.z) then Exit;
  fCamera.UpVector := V;
  Changed(False);
end;

function TvgCameraItem.GetProjectionType: TCameraProjectionType;
begin
  Result := fCamera.ProjectionType;
end;

procedure TvgCameraItem.SetProjectionType(const Value: TCameraProjectionType);
var
  H : Double;
begin
  if Value = fCamera.ProjectionType then Exit;
  if (Value = ptOrthographic) and (fCamera.ProjectionType = ptPerspective) then
  begin
    // What the perspective view showed at the target.  A DFM sets
    // OrthoHeight after this, so a saved height wins.
    H := 2.0 * fCamera.Distance * Tan(DegToRad(fCamera.FieldOfView) * 0.5);
    if H > 0 then
      SetOrthoHeight(H);
  end;
  fCamera.ProjectionType := Value;
  Changed(False);
end;

function TvgCameraItem.GetFieldOfView: Double;
begin
  Result := fCamera.FieldOfView;
end;

procedure TvgCameraItem.SetFieldOfView(const Value: Double);
begin
  fCamera.FieldOfView := Value;
  Changed(False);
end;

function TvgCameraItem.GetNearPlane: Double;
begin
  Result := fCamera.NearPlane;
end;

procedure TvgCameraItem.SetNearPlane(const Value: Double);
begin
  fCamera.NearPlane := Value;
  Changed(False);
end;

function TvgCameraItem.GetFarPlane: Double;
begin
  Result := fCamera.FarPlane;
end;

procedure TvgCameraItem.SetFarPlane(const Value: Double);
begin
  fCamera.FarPlane := Value;
  Changed(False);
end;

function TvgCameraItem.GetOrthoHeight: Double;
begin
  Result := fCamera.OrthTop - fCamera.OrthBottom;
end;

procedure TvgCameraItem.SetOrthoHeight(const Value: Double);
var
  Kind         : TCameraProjectionType;
  HalfH, HalfW : Double;
begin
  if Value <= 0 then Exit;
  HalfH := Value * 0.5;
  HalfW := HalfH * fCamera.AspectRatio;
  // SetOrthographic switches to orthographic; keep the type the user chose.
  Kind := fCamera.ProjectionType;
  fCamera.SetOrthographic(-HalfW, HalfW, HalfH, -HalfH, fCamera.NearPlane, fCamera.FarPlane);
  fCamera.ProjectionType := Kind;
  Changed(False);
end;

function TvgCameraItem.GetStereo: TvgStereoSettings;
begin
  Result := fCamera.Stereo;
end;

procedure TvgCameraItem.SetStereo(const Value: TvgStereoSettings);
begin
  fCamera.Stereo := Value;
  Changed(False);
end;

function TvgCameraItem.FovStored: Boolean;
begin
  Result := not SameValue(fCamera.FieldOfView, CAMERA_DEFAULT_FOV);
end;

function TvgCameraItem.NearStored: Boolean;
begin
  Result := not SameValue(fCamera.NearPlane, CAMERA_DEFAULT_NEAR);
end;

function TvgCameraItem.FarStored: Boolean;
begin
  Result := not SameValue(fCamera.FarPlane, CAMERA_DEFAULT_FAR);
end;

function TvgCameraItem.OrthoStored: Boolean;
begin
  Result := fCamera.ProjectionType = ptOrthographic;
end;

{ ============================================================================ }
{ TvgCameraManager Implementation                                            }
{ ============================================================================ }

constructor TvgCameraManager.Create(aOwner: TPersistent);
begin
  // Before inherited: the items use it as soon as they exist.
  FCriticalSection := TCriticalSection.Create;
  FActiveCamera    := nil;
  inherited Create(aOwner, TvgCameraItem);
end;

destructor TvgCameraManager.Destroy;
begin
  FOnChange := nil;
  inherited Destroy;           // frees the items, which use the lock
  FCriticalSection.Free;
end;

procedure TvgCameraManager.Assign(Source: TPersistent);
begin
  inherited Assign(Source);
  if Source is TvgCameraManager then
    SetActiveCamera(TvgCameraManager(Source).ActiveName);
end;

function TvgCameraManager.IsUpdating: Boolean;
begin
  Result := UpdateCount > 0;
end;

procedure TvgCameraManager.Update(Item: TCollectionItem);
begin
  inherited Update(Item);
  if Assigned(FOnChange) then
    FOnChange(Self);
end;

function TvgCameraManager.GetItem(Index: Integer): TvgCameraItem;
begin
  Result := TvgCameraItem(inherited GetItem(Index));
end;

function TvgCameraManager.Add: TvgCameraItem;
begin
  FCriticalSection.Enter;
  try
    Result := TvgCameraItem(inherited Add);
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCameraManager.FindItem(const aName: string): TvgCameraItem;
var
  I : Integer;
begin
  FCriticalSection.Enter;
  try
    for I := 0 to Count - 1 do
      if SameText(Items[I].fName, aName) then
        Exit(Items[I]);
    Result := nil;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCameraManager.ItemOf(aCamera: TvgCamera): TvgCameraItem;
var
  I : Integer;
begin
  Result := nil;
  if not Assigned(aCamera) then Exit;
  FCriticalSection.Enter;
  try
    for I := 0 to Count - 1 do
      if Items[I].fCamera = aCamera then
        Exit(Items[I]);
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCameraManager.UniqueName(const aBase: string): string;
var
  N : Integer;
begin
  Result := aBase;
  if not Assigned(FindItem(Result)) and (aBase <> 'Camera') then Exit;
  N := 1;
  repeat
    Result := aBase + IntToStr(N);
    Inc(N);
  until not Assigned(FindItem(Result));
end;

procedure TvgCameraManager.PickActiveExcept(aExcept: TvgCameraItem);
var
  I : Integer;
begin
  FCriticalSection.Enter;
  try
    FActiveCamera := nil;
    for I := 0 to Count - 1 do
      if (Items[I] <> aExcept) and Assigned(Items[I].fCamera) then
      begin
        FActiveCamera := Items[I].fCamera;
        Break;
      end;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCameraManager.AddBaseCamera(aName: String);
var
  Item : TvgCameraItem;
begin
  FCriticalSection.Enter;
  try
    if Count > 0 then
    begin
      if not Assigned(FActiveCamera) then
        PickActiveExcept(nil);
      Exit;
    end;
    Item := Add;
    Item.fName := aName;
    Item.fCamera.Name := aName;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCameraManager.AddCamera(const aName: string; aCamera: TvgCamera);
var
  Holder, Named : TvgCameraItem;
begin
  if not Assigned(aCamera) then Exit;

  FCriticalSection.Enter;
  try
    Holder := ItemOf(aCamera);
    Named  := FindItem(aName);

    if Assigned(Holder) then
    begin
      // Already ours: a rename.  Owning it twice would free it twice.
      if Assigned(Named) and (Named <> Holder) then
        Named.Free;
      Holder.fName := aName;
      aCamera.Name := aName;
      Holder.Changed(False);
    end
    else if Assigned(Named) then
    begin
      Named.TakeCamera(aCamera);
      Named.fSaveWithForm := False;
      Named.Changed(False);
    end
    else
    begin
      Named := Add;
      Named.fName := aName;
      Named.fSaveWithForm := False;
      Named.TakeCamera(aCamera);
    end;

    if not Assigned(FActiveCamera) then
      FActiveCamera := aCamera;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCameraManager.GetCamera(const aName: string): TvgCamera;
var
  Item : TvgCameraItem;
begin
  Item := FindItem(aName);
  if Assigned(Item) then
    Result := Item.fCamera
  else
    Result := nil;
end;

procedure TvgCameraManager.RemoveCamera(const aName: string);
var
  Item : TvgCameraItem;
begin
  FCriticalSection.Enter;
  try
    Item := FindItem(aName);
    if Assigned(Item) then
      Item.Free;               // the next camera becomes active if it was
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCameraManager.GetCameraCount: Integer;
begin
  FCriticalSection.Enter;
  try
    Result := Count;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCameraManager.GetCameraNames: TArray<string>;
var
  L : TList<string>;
  I : Integer;
begin
  L := TList<string>.Create;
  try
    FCriticalSection.Enter;
    try
      for I := 0 to Count - 1 do
        L.Add(Items[I].fName);
    finally
      FCriticalSection.Leave;
    end;
    L.Sort;
    Result := L.ToArray;
  finally
    L.Free;
  end;
end;

procedure TvgCameraManager.SetActiveCamera(const aName: string);
var
  Item : TvgCameraItem;
begin
  FCriticalSection.Enter;
  try
    Item := FindItem(aName);
    if Assigned(Item) then
      FActiveCamera := Item.fCamera;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCameraManager.GetActiveName: string;
var
  Item : TvgCameraItem;
begin
  Item := ItemOf(GetActiveCamera);
  if Assigned(Item) then
    Result := Item.fName
  else
    Result := '';
end;

procedure TvgCameraManager.SetActiveName(const Value: string);
begin
  SetActiveCamera(Value);
end;

procedure TvgCameraManager.SetAspectRatio(aWidth, aHeight :Integer);
  Var I: Integer;
      R: Double;
begin
  If  (aWidth=0) or (aHeight=0) then exit;

  FCriticalSection.Enter;
  try
     R := aWidth/aHeight;  //check
     For I := 0 to Count - 1 do
        Items[I].fCamera.AspectRatio := R;
  finally
    FCriticalSection.Leave;
  end;
end;

function TvgCameraManager.GetActiveCamera: TvgCamera;
begin
  FCriticalSection.Enter;
  try
    Result := FActiveCamera;
  finally
    FCriticalSection.Leave;
  end;
end;

procedure TvgCameraManager.ClearAll;
begin
  FCriticalSection.Enter;
  try
    Clear;
    FActiveCamera := nil;
  finally
    FCriticalSection.Leave;
  end;
end;

end.
