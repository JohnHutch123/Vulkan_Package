program SceneCameraTest;

{$APPTYPE CONSOLE}

{ A scene always has a camera, and a load frames what it loaded.

  A TvgScene dropped on a form used to have no camera at all: only the data
  module added one.  With none, PrepareFrameGlobalData leaves the view-
  projection at the identity and a loaded model is clipped away - the blank
  window seen at design time.  And nothing framed a design-time load.

    - EnsureCamera adds 'Default' when the scene has none, once, and keeps a
      camera the application added;
    - ZoomAllOnLoad is on by default;
    - a load with no window up waits: nothing moves until a window can give
      an aspect ratio, then the camera frames the data (every corner on
      screen, between near and far);
    - a load with a window up frames at once;
    - ZoomAllOnLoad False leaves the camera alone;
    - TvgScene.ZoomAll refuses with no window or no data.

  No Vulkan device: the "window" is a renderer the test scene reports as
  viewing (TvgScene.ViewingRenderer is virtual for this), whose aspect falls
  back to square without a swap chain. }

uses
  System.SysUtils, System.Math,
  PasVulkan.Math, PasVulkan.Math.Double, Vulkan_WorldAxes,
  Vulkan_Components, Vulkan_Components_Camera,
  Vulkan_Components_DataStore, Vulkan_Components_Scene_Renderer;

type
  TWindowScene = class(TvgScene)
  protected
    function ViewingRenderer: TvgBaseRenderEngine; override;
  public
    Window : TvgBaseRenderEngine;
    // What enabling the scene does once the window is up.
    function WindowUp: Boolean;
  end;

var
  Failures : Integer = 0;

function TWindowScene.ViewingRenderer: TvgBaseRenderEngine;
begin
  Result := Window;
end;

function TWindowScene.WindowUp: Boolean;
begin
  Result := RunPendingZoom;
end;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Inc(Failures); Writeln('  FAIL ', Name); end;
end;

function V(X, Y, Z: Double): TpvVector3D;
begin
  Result := TpvVector3D.Create(X, Y, Z);
end;

function Same(const A, B: TpvVector3D): Boolean;
begin
  Result := (Abs(A.x - B.x) < 1E-9) and (Abs(A.y - B.y) < 1E-9) and (Abs(A.z - B.z) < 1E-9);
end;

// Loads one object spanning aMin..aMax, replacing the scene's data.
procedure LoadBox(aScene: TvgScene; const aMin, aMax: TpvVector3D);
var
  Store : TvgObjectStore;
  Obj   : TvgObject;
begin
  if not aScene.Load_Begin then
    raise Exception.Create('scene would not enter loading state');
  Store := TvgObjectStore.Create(nil);
  Store.SetupVertexAttributes([vdtPosition]);
  aScene.AddDataStore(Store);
  Obj := Store.AddObject(False);
  Obj.AllocateVertices(2);
  Obj.CurrentVertex := 0;
  Obj.SetVertexPosition(aMin.x, aMin.y, aMin.z);
  Obj.CurrentVertex := 1;
  Obj.SetVertexPosition(aMax.x, aMax.y, aMax.z);
  aScene.Load_End;
end;

// Every corner of aMin..aMax on screen and between near and far, through
// the matrix the renderer draws with at a square viewport.
function Framed(aScene: TvgScene; const aMin, aMax: TpvVector3D): Boolean;
var
  Cam : TvgCamera;
  VP  : TpvMatrix4x4D;
  C   : TpvVector4D;
  P   : TpvVector3D;
  I   : Integer;
begin
  Result := False;
  Cam := aScene.Cameras.GetActiveCamera;
  if not Assigned(Cam) then Exit;
  VP := Cam.GetViewProjectionMatrixForAspect(1.0, aScene.WorldOrigin);
  for I := 0 to 7 do
  begin
    if (I and 1) = 0 then P.x := aMin.x else P.x := aMax.x;
    if (I and 2) = 0 then P.y := aMin.y else P.y := aMax.y;
    if (I and 4) = 0 then P.z := aMin.z else P.z := aMax.z;
    P := P - aScene.WorldOrigin;
    C := VP * TpvVector4D.Create(P.x, P.y, P.z, 1.0);
    if C.w <= 0 then Exit;
    if Max(Abs(C.x / C.w), Abs(C.y / C.w)) > 1.0 + 1E-9 then Exit;
    if (C.z / C.w < -1E-9) or (C.z / C.w > 1.0 + 1E-9) then Exit;
  end;
  Result := True;
end;

procedure TestEnsureCamera;
var
  Scene : TvgScene;
  Cam   : TvgCamera;
  Mine  : TvgCamera;
begin
  Writeln('EnsureCamera');
  Scene := TvgScene.Create(nil);
  try
    Check('ZoomAllOnLoad is on by default', Scene.ZoomAllOnLoad);
    Check('a new scene has no camera', Scene.Cameras.GetCameraCount = 0);
    Cam := Scene.EnsureCamera;
    Check('EnsureCamera adds one', Assigned(Cam) and (Scene.Cameras.GetCameraCount = 1));
    Check('named Default', Scene.Cameras.GetCamera('Default') = Cam);
    Check('and it is active', Scene.Cameras.GetActiveCamera = Cam);
    Check('a second call adds nothing', (Scene.EnsureCamera = Cam) and (Scene.Cameras.GetCameraCount = 1));
  finally
    Scene.Free;
  end;

  Scene := TvgScene.Create(nil);
  try
    Mine := TvgCamera.Create;
    Scene.Cameras.AddCamera('Main', Mine);
    Check('a camera the application added is kept',
          (Scene.EnsureCamera = Mine) and (Scene.Cameras.GetCameraCount = 1));
  finally
    Scene.Free;
  end;
end;

procedure TestZoomOnLoad;
var
  Scene  : TWindowScene;
  Window : TvgRenderEngine;
  Cam    : TvgCamera;
  Before : TpvVector3D;
begin
  Writeln('ZoomAllOnLoad');
  Window := TvgRenderEngine.Create(nil);
  Scene  := TWindowScene.Create(nil);
  try
    Check('no window: ZoomAll refuses', not Scene.ZoomAll);

    // Loaded with Vulkan off, as from the loader's menu before activating.
    LoadBox(Scene, V(1000, 2000, -300), V(1100, 2040, -200));
    Check('no window: nothing framed yet, no camera made',
          Scene.Cameras.GetCameraCount = 0);

    Scene.Window := Window;
    Check('window up: the waiting load is framed', Scene.WindowUp);
    Check('a camera was made for it', Scene.Cameras.GetCameraCount = 1);
    Check('every corner on screen', Framed(Scene, V(1000, 2000, -300), V(1100, 2040, -200)));
    Check('framed once only', not Scene.WindowUp);

    // Loaded with the window up: framed at once.
    LoadBox(Scene, V(-5, -5, -5), V(5, 5, 5));
    Check('window up: a load frames at once', Framed(Scene, V(-5, -5, -5), V(5, 5, 5)));

    // Off: the camera stays where it is.
    Scene.ZoomAllOnLoad := False;
    Cam    := Scene.Cameras.GetActiveCamera;
    Before := Cam.Position;
    LoadBox(Scene, V(500, 500, 500), V(900, 900, 900));
    Check('ZoomAllOnLoad False: camera not moved', Same(Cam.Position, Before));
    Check('ZoomAll by hand still frames it', Scene.ZoomAll and
          Framed(Scene, V(500, 500, 500), V(900, 900, 900)));

    Scene.ClearScene;
    Check('no data: ZoomAll refuses', not Scene.ZoomAll);
  finally
    Scene.Free;
    Window.Free;
  end;
end;

begin
  try
    TestEnsureCamera;
    TestZoomOnLoad;

    if Failures = 0 then
      Writeln('ALL CHECKS PASSED')
    else
    begin
      Writeln(Format('%d CHECK(S) FAILED', [Failures]));
      ExitCode := 1;
    end;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
