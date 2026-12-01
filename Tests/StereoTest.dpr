program StereoTest;

{$APPTYPE CONSOLE}

{ Stereo without a GPU (TvgLinker.Stereo, plan steps S1-S4):

  - a scene publishes one view-projection per eye, and a cull volume holding
    both, to a target drawing stereo - and exactly the mono ones otherwise
  - SwapEyes, TvgCamera.Stereo.Enabled False, an orthographic camera, and a
    StereoViewSource in place of the camera
  - the renderer's view-projection buffer always holds two matrices
  - the linker's views: count, mask, sizes, where each goes in the window
  - every prebuilt vertex shader has its stereo variant

  What is drawn needs a device: see RunTime_Src/STEREO_FIRSTPERSON_PLAN.md. }

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  Vulkan,
  PasVulkan.Types,
  PasVulkan.Math,
  PasVulkan.Math.Double,
  Vulkan_Components_Lookups,
  Vulkan_Components,
  Vulkan_Components_Camera,
  Vulkan_Components_Light,
  Vulkan_Components_Descriptors,
  Vulkan_Components_Scene_Renderer,
  Vulkan_Renderer_Single;

var
  Failures : Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then
    Writeln('  ok   ', Name)
  else
  begin
    Writeln('  FAIL ', Name);
    Inc(Failures);
  end;
end;

function V(X, Y, Z: Double): TpvVector3D;
begin
  Result := TpvVector3D.Create(X, Y, Z);
end;

function Same(const A, B: TpvMatrix4x4D; Tol: Double = 0): Boolean;
var
  I, J : Integer;
begin
  Result := True;
  for I := 0 to 3 do
    for J := 0 to 3 do
      if Abs(A.RawComponents[I, J] - B.RawComponents[I, J]) > Tol then
        Exit(False);
end;

function SamePlanes(const A, B: TvgFrustrumPlanes): Boolean;
var
  I : Integer;
begin
  Result := True;
  for I := 0 to 5 do
    if (A.Planes[I] - B.Planes[I]).Length > 0 then
      Exit(False);
end;

type
  // Knows nothing of stereo, as targets written before it.
  TMonoTarget = class(TInterfacedObject, IvgGlobalDataTarget)
    Mono      : TpvMatrix4x4D;
    MonoCalls : Integer;
    Planes    : TvgFrustrumPlanes;
    Lod       : TvgLodView;
    function  GetViewportAspect : Single;
    procedure SetViewProjectMatrix(aFrameIndex : TvkUint32; const aMat : TpvMatrix4x4D);
    procedure SetLightData(aFrameIndex : TvkUint32; const aLights : TArray<TvgLightGPUData>);
    procedure SetFrustumPlanes(const aPlanes : TvgFrustrumPlanes);
    procedure ClearFrustumPlanes;
    procedure SetLodView(const aView : TvgLodView);
  end;

  TStereoTarget = class(TMonoTarget, IvgStereoDataTarget)
    Stereo      : Boolean;
    First       : TpvMatrix4x4D;
    Second      : TpvMatrix4x4D;
    StereoCalls : Integer;
    function  DrawsStereo : Boolean;
    procedure SetStereoViewProjectMatrices(aFrameIndex : TvkUint32; const aFirst, aSecond : TpvMatrix4x4D);
  end;

  // A headset: views nothing like the camera's.
  TSource = class(TInterfacedObject, IvgStereoViewSource)
    Active : Boolean;
    L, R   : TvgEyeView;
    Planes : TvgFrustrumPlanes;
    function  StereoActive: Boolean;
    procedure GetEyeViews(aAspect: Double; const aOrigin: TpvVector3D; out aLeft, aRight: TvgEyeView);
    function  GetStereoCullVolume(aAspect: Double; const aOrigin: TpvVector3D): TvgFrustrumPlanes;
  end;

  TLinkerAccess    = class(TvgLinker);
  TSwapChainAccess = class(TvgSwapChain);

const
  ASPECT : Single = 0.9;

function TMonoTarget.GetViewportAspect: Single;
begin
  Result := ASPECT;
end;

procedure TMonoTarget.SetViewProjectMatrix(aFrameIndex: TvkUint32; const aMat: TpvMatrix4x4D);
begin
  Mono := aMat;
  Inc(MonoCalls);
end;

procedure TMonoTarget.SetLightData(aFrameIndex: TvkUint32; const aLights: TArray<TvgLightGPUData>); begin end;
procedure TMonoTarget.SetFrustumPlanes(const aPlanes: TvgFrustrumPlanes); begin Planes := aPlanes; end;
procedure TMonoTarget.ClearFrustumPlanes; begin end;
procedure TMonoTarget.SetLodView(const aView: TvgLodView); begin Lod := aView; end;

function TStereoTarget.DrawsStereo: Boolean;
begin
  Result := Stereo;
end;

procedure TStereoTarget.SetStereoViewProjectMatrices(aFrameIndex: TvkUint32; const aFirst, aSecond: TpvMatrix4x4D);
begin
  First  := aFirst;
  Second := aSecond;
  Inc(StereoCalls);
end;

function TSource.StereoActive: Boolean;
begin
  Result := Active;
end;

procedure TSource.GetEyeViews(aAspect: Double; const aOrigin: TpvVector3D; out aLeft, aRight: TvgEyeView);
begin
  aLeft  := L;
  aRight := R;
end;

function TSource.GetStereoCullVolume(aAspect: Double; const aOrigin: TpvVector3D): TvgFrustrumPlanes;
begin
  Result := Planes;
end;

// ---------------------------------------------------------------------------

procedure TestScene;
var
  Scene  : TvgScene;
  Cam    : TvgCamera;
  Plain  : TMonoTarget;
  T      : TStereoTarget;
  PI, TI : IvgGlobalDataTarget;
  Src    : TSource;
  SI     : IvgStereoViewSource;
  O      : TpvVector3D;
  L, R   : TpvMatrix4x4D;
  M      : TpvMatrix4x4D;
begin
  Writeln('--- what the scene publishes ---');
  O     := V(512345.25, 6987654.75, 230);
  Scene := TvgScene.Create(nil);
  try
    Scene.WorldOrigin := O;
    Cam := TvgCamera.Create;
    Cam.InitializeFromParameters(O + V(3, -4, 1.7), O + V(13, 2, 0.5), V(0, 0, 1));
    Scene.Cameras.AddCamera('main', Cam);
    Scene.Cameras.SetActiveCamera('main');

    M := Cam.GetViewProjectionMatrixForAspect(ASPECT, O);
    L := Cam.GetEyeViewProjectionMatrixForAspect(eyLeft,  ASPECT, O);
    R := Cam.GetEyeViewProjectionMatrixForAspect(eyRight, ASPECT, O);

    Plain := TMonoTarget.Create;   PI := Plain;
    Scene.PrepareFrameGlobalData(PI, 0);
    Check('a target without the stereo interface: the mono matrix', (Plain.MonoCalls = 1) and Same(Plain.Mono, M));
    Check('...and the mono cull volume', SamePlanes(Plain.Planes, Cam.GetFrustumPlanesForAspect(ASPECT, O)));

    T := TStereoTarget.Create;     TI := T;
    Scene.PrepareFrameGlobalData(TI, 0);
    Check('a stereo-capable target drawing mono: the same',
          (T.MonoCalls = 1) and (T.StereoCalls = 0) and Same(T.Mono, M) and SamePlanes(T.Planes, Plain.Planes));

    T.Stereo := True;
    Scene.PrepareFrameGlobalData(TI, 0);
    Check('drawing stereo: the left eye first, the right second',
          (T.StereoCalls = 1) and (T.MonoCalls = 1) and Same(T.First, L) and Same(T.Second, R));
    Check('...which differ', not Same(T.First, T.Second, 1E-6));
    Check('...with the cull volume that holds both',
          SamePlanes(T.Planes, Cam.GetStereoFrustumPlanesForAspect(ASPECT, O)));
    Check('...and one level-of-detail eye, midway', (T.Lod.Eye - (Cam.Position - O)).Length = 0);

    Cam.Stereo.SwapEyes := True;
    Scene.PrepareFrameGlobalData(TI, 0);
    Check('SwapEyes: the right eye first', Same(T.First, R) and Same(T.Second, L));
    Cam.Stereo.SwapEyes := False;

    Cam.Stereo.Enabled := False;
    Scene.PrepareFrameGlobalData(TI, 0);
    Check('Stereo.Enabled False on the camera: one mono matrix', (T.MonoCalls = 2) and Same(T.Mono, M));
    Check('...and the mono cull volume', SamePlanes(T.Planes, Plain.Planes));
    Cam.Stereo.Enabled := True;

    Src := TSource.Create;         SI := Src;
    Src.L.View := TpvMatrix4x4D.CreateTranslation(V(1, 2, 3));
    Src.L.Proj := Cam.GetEyeProjectionMatrixForAspect(eyLeft, ASPECT);
    Src.R.View := TpvMatrix4x4D.CreateTranslation(V(4, 5, 6));
    Src.R.Proj := Cam.GetEyeProjectionMatrixForAspect(eyRight, ASPECT);
    Src.Planes := Cam.GetFrustumPlanesForAspect(2, O);
    Scene.StereoViewSource := SI;
    Scene.PrepareFrameGlobalData(TI, 0);
    Check('a StereoViewSource that is not active: the camera''s eyes', Same(T.First, L) and Same(T.Second, R));
    Src.Active := True;
    Scene.PrepareFrameGlobalData(TI, 0);
    Check('active: its views', Same(T.First, Src.L.View * Src.L.Proj) and Same(T.Second, Src.R.View * Src.R.Proj));
    Check('...and its cull volume', SamePlanes(T.Planes, Src.Planes));
    T.Stereo := False;
    Scene.PrepareFrameGlobalData(TI, 0);
    Check('a mono window ignores it', (T.MonoCalls = 3) and Same(T.Mono, M));
    T.Stereo := True;
    Scene.StereoViewSource := nil;

    Cam.SetOrthographic(-5, 5, 4, -4, 0.1, 500);
    Scene.PrepareFrameGlobalData(TI, 0);
    M := Cam.GetViewProjectionMatrixForAspect(ASPECT, O);
    Check('orthographic: both eyes the mono matrix', Same(T.First, M) and Same(T.Second, M));
  finally
    Scene.Free;
  end;
  Writeln;
end;

procedure TestBuffer;
var
  Eng  : TvgRenderEngine_Single;
  Tgt  : IvgGlobalDataTarget;
  St   : IvgStereoDataTarget;
  DA   : TvgDescriptorArray_UBO_4x4MatrixD;
  DS   : TvgDescriptorArray_UBO_4x4MatrixS;
  A, B : TpvMatrix4x4D;
  Dbl  : Boolean;

  function Stored(aIndex: Integer; const M: TpvMatrix4x4D): Boolean;
  var
    I, J : Integer;
  begin
    Result := True;
    for I := 0 to 3 do
      for J := 0 to 3 do
        if Dbl then
          Result := Result and (DA.Matrix[0, 0, aIndex].RawComponents[I, J] = M.RawComponents[I, J])
        else
          Result := Result and (Abs(DS.Matrix[0, 0, aIndex].RawComponents[I, J] - M.RawComponents[I, J]) < 1E-6);
  end;

begin
  Writeln('--- the renderer''s view-projection buffer ---');
  A := TpvMatrix4x4D.CreateTranslation(V(1.25, 2, 3));
  B := TpvMatrix4x4D.CreateTranslation(V(4, 5.5, 6));
  for Dbl := False to True do
  begin
    Eng := TvgRenderEngine_Single.Create(nil);
    try
      Eng.ShaderUseDouble := Dbl;
      Tgt := Eng as IvgGlobalDataTarget;
      St  := Eng as IvgStereoDataTarget;
      DA  := nil; DS := nil;
      if Dbl then
        DA := Eng.GlobalRes.GetDescriptorItem(GlobalViewProjectDescriptor).Descriptor as TvgDescriptorArray_UBO_4x4MatrixD
      else
        DS := Eng.GlobalRes.GetDescriptorItem(GlobalViewProjectDescriptor).Descriptor as TvgDescriptorArray_UBO_4x4MatrixS;

      Check('not stereo without a linker', not St.DrawsStereo);
      Tgt.SetViewProjectMatrix(0, A);
      Check('mono writes both matrices', Stored(0, A) and Stored(1, A));
      St.SetStereoViewProjectMatrices(0, A, B);
      Check('stereo writes one each', Stored(0, A) and Stored(1, B));
      Tgt := nil; St := nil;
    finally
      Eng.Free;
    end;
  end;
  Writeln;
end;

procedure TestLinker;
var
  Lk         : TvgLinker;
  X, Y, W, H : Integer;

  function Rect(aView, aX, aY, aW, aH: Integer): Boolean;
  begin
    Lk.GetViewRect(aView, X, Y, W, H);
    Result := (X = aX) and (Y = aY) and (W = aW) and (H = aH);
  end;

begin
  Writeln('--- the linker''s views ---');
  Lk := TvgLinker.Create(nil);
  try
    TSwapChainAccess(Lk.SwapChain).fImageWidth  := 801;
    TSwapChainAccess(Lk.SwapChain).fImageHeight := 401;
    Check('stereo is off by default, side by side full', not Lk.Stereo and (Lk.StereoLayout = slSideBySideFull));
    Lk.Stereo := True;
    Check('asking for it changes nothing until the linker is enabled',
          not Lk.StereoActive and (Lk.ViewCount = 1) and (Lk.ViewMask = 0) and (Lk.RenderTarget = RT_SCREEN));
    Check('mono: one view, the whole window', Rect(0, 0, 0, 801, 401) and (Lk.ViewWidth = 801) and (Lk.ViewHeight = 401));

    TLinkerAccess(Lk).fStereoActive := True;      // as LatchStereo, on a device with multiview
    Check('in force: two views, mask 3, drawn offscreen',
          (Lk.ViewCount = 2) and (Lk.ViewMask = 3) and (Lk.RenderTarget = RT_FRAME));
    Check('side by side: half the width each', (Lk.ViewWidth = 400) and (Lk.ViewHeight = 401));
    Check('...the two fill an odd-sized window', Rect(0, 0, 0, 400, 401) and Rect(1, 400, 0, 401, 401));
    Lk.FrameResolution := 2;
    Check('FrameResolution scales what is drawn', (Lk.RenderWidth = 800) and (Lk.RenderHeight = 802));
    Check('...not where it goes', (Lk.ViewWidth = 400) and Rect(1, 400, 0, 401, 401));

    TLinkerAccess(Lk).fActiveStereoLayout := slTopBottom;
    Check('top-bottom: half the height each', (Lk.ViewWidth = 801) and (Lk.ViewHeight = 200));
    Check('...the two fill the window', Rect(0, 0, 0, 801, 200) and Rect(1, 0, 200, 801, 201));

    TLinkerAccess(Lk).fStereoActive := False;
    Check('RenderTarget is what was set again', Lk.RenderTarget = RT_SCREEN);
  finally
    Lk.Free;
  end;
  Writeln;
end;

procedure TestShaders;
const
  Names : array[0..9] of string = ('OBJ', 'OBJDouble', 'OBJInst', 'OBJInstDouble',
    'SkyBox', 'SkyBoxDouble', 'TestTextureRect', 'TestTextureRectDouble',
    'TestTriangleWithData', 'TestTriangleWithDataDouble');
var
  S : string;
begin
  Writeln('--- stereo shader variants ---');
  for S in Names do
    Check(S + 'Stereo_vert.spv', vgFindShaderFile(S + 'Stereo_vert.spv') <> '');
  Writeln;
end;

begin
  try
    TestScene;
    TestBuffer;
    TestLinker;
    TestShaders;

    if Failures = 0 then
      Writeln('ALL CHECKS PASSED')
    else
    begin
      Writeln(Failures, ' CHECK(S) FAILED');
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
