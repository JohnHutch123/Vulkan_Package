program StereoTest;

{$APPTYPE CONSOLE}

{ Stereo without a GPU (TvgLinker.Stereo, plan steps S1-S8):

  - a scene publishes one view-projection per eye, and a cull volume holding
    both, to a target drawing stereo - and exactly the mono ones otherwise
  - SwapEyes, TvgCamera.Stereo.Enabled False, an orthographic camera, and a
    StereoViewSource in place of the camera
  - the renderer's view-projection buffer always holds two matrices
  - the linker's views: count, mask, sizes, where each goes in the window
  - headset viewers: the lens maths both ways, presets, what each eye sees
  - window position to view position and back, for every display, and the
    tool manager picking and casting rays in the half the mouse is in
  - every prebuilt shader has its stereo variant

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
  Vulkan_Components_DataStore,
  Vulkan_StereoViewer,
  Vulkan_MeshBuilder,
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
    Lens        : Boolean;
    T1, T2      : TvgEyeTangents;
    function  DrawsStereo : Boolean;
    function  GetLensTangents(out aFirst, aSecond : TvgEyeTangents) : Boolean;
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

function TStereoTarget.GetLensTangents(out aFirst, aSecond: TvgEyeTangents): Boolean;
begin
  aFirst  := T1;
  aSecond := T2;
  Result  := Lens;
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

function NDC(const aVP: TpvMatrix4x4D; const aP: TpvVector3D): TpvVector3D;
var
  C : TpvVector4D;
begin
  C      := aVP * TpvVector4D.Create(aP.x, aP.y, aP.z, 1);
  Result := V(C.x / C.w, C.y / C.w, C.z / C.w);
end;

// A point aDepth ahead of the eye, at the tangents aX (right) and aY (up).
function Seen(Cam: TvgCamera; aEye: TvgEye; aDepth, aX, aY: Double; const O: TpvVector3D): TpvVector3D;
begin
  Result := Cam.EyePosition(aEye) - O + (Cam.ForwardVector + Cam.RightVector * aX + Cam.ViewUpVector * aY) * aDepth;
end;

function LensEdges(const aVP: TpvMatrix4x4D; Cam: TvgCamera; aEye: TvgEye; const T: TvgEyeTangents;
                   const O: TpvVector3D): Boolean;
var
  A, B : TpvVector3D;
begin
  A := NDC(aVP, Seen(Cam, aEye, 7, -T.Left, T.Top, O));        // top left
  B := NDC(aVP, Seen(Cam, aEye, 7, T.Right, -T.Bottom, O));    // bottom right
  Result := (Abs(A.x + 1) < 1E-9) and (Abs(A.y + 1) < 1E-9) and
            (Abs(B.x - 1) < 1E-9) and (Abs(B.y - 1) < 1E-9);
end;

function LensInside(const F: TvgFrustrumPlanes; Cam: TvgCamera; const T1, T2: TvgEyeTangents;
                    const O: TpvVector3D): Boolean;
var
  I, J : Integer;
  P    : TpvVector3D;
  D    : Double;
  E    : TvgEye;
  T    : TvgEyeTangents;
begin
  Result := True;
  RandSeed := 7;
  for I := 1 to 2000 do
  begin
    D := Cam.NearPlane * 2 + Random * 200;
    if Odd(I) then begin E := eyLeft; T := T1; end else begin E := eyRight; T := T2; end;
    P := Seen(Cam, E, D, -T.Left + Random * T.Width, -T.Bottom + Random * T.Height, O);
    for J := 0 to 5 do
      if F.Planes[J].x * P.x + F.Planes[J].y * P.y + F.Planes[J].z * P.z + F.Planes[J].w < -1E-6 then
        Exit(False);
  end;
end;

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

    // Lenses: their tangents, not the camera's field of view.
    T.Lens := True;
    T.T1.Left := 1.2; T.T1.Right := 0.8; T.T1.Top := 1.0; T.T1.Bottom := 0.9;
    T.T2.Left := 0.8; T.T2.Right := 1.2; T.T2.Top := 1.0; T.T2.Bottom := 0.9;
    Scene.PrepareFrameGlobalData(TI, 0);
    Check('lenses: the edges of what they show are the edges of the image',
      LensEdges(T.First,  Cam, eyLeft,  T.T1, O) and LensEdges(T.Second, Cam, eyRight, T.T2, O));
    Check('...the level-of-detail scale is theirs', SameValue(T.Lod.PixelScale, 2 / 1.9, 1E-12));
    Check('...and the cull volume holds both', LensInside(T.Planes, Cam, T.T1, T.T2, O));
    Cam.Stereo.SwapEyes := True;
    Scene.PrepareFrameGlobalData(TI, 0);
    Check('...SwapEyes swaps the eyes, not the lenses',
      LensEdges(T.First,  Cam, eyRight, T.T1, O) and LensEdges(T.Second, Cam, eyLeft, T.T2, O));
    Cam.Stereo.SwapEyes := False;
    Cam.Stereo.Enabled := False;
    T.StereoCalls := 0;
    Scene.PrepareFrameGlobalData(TI, 0);
    Check('...a flat camera is still drawn for them', T.StereoCalls = 1);
    Cam.Stereo.Enabled := True;
    T.Lens := False;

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

procedure TestViewer;
var
  P      : TvgViewerProfile;
  Q      : TvgViewerProfile;
  M0, M1 : TvgLensMap;
  I      : Integer;
  X, Y, U, VV, X2, Y2 : Double;
  Ok     : Boolean;
begin
  Writeln('--- headset viewers ---');
  P := TvgViewerProfile.Create;
  Q := TvgViewerProfile.Create;
  try
    Check('Cardboard v2 by default', (P.Preset = vpCardboardV2) and SameValue(P.DistortionK1, 0.34) and
          SameValue(P.InterLensDistance, 0.064));
    Q.Preset := vpCardboardV1;
    Check('a preset sets its numbers', SameValue(Q.FovOuter, 40) and SameValue(Q.ScreenToLensDistance, 0.042));
    Q.DistortionK1 := 0.4;
    Check('changing one makes it custom', Q.Preset = vpCustom);
    Q.Preset := vpCardboardV1;
    Q.RenderScale := 1.2;
    Q.ScreenWidth := 0.13;
    Check('...not what belongs to the screen', Q.Preset = vpCardboardV1);
    Q.Assign(P);
    Check('Assign copies', (Q.Preset = vpCardboardV2) and SameValue(Q.RenderScale, P.RenderScale));

    Check('distortion: 1 + k1 r^2 + k2 r^4', SameValue(P.Distort(0.8), 0.8 * (1 + 0.34 * 0.64 + 0.55 * 0.4096), 1E-12));
    Ok := True;
    for I := 0 to 100 do
      if Abs(P.Undistort(P.Distort(I * 0.02)) - I * 0.02) > 1E-9 then Ok := False;
    Check('...and back', Ok);

    Check('an empty window has no lenses', not P.LensMap(0, 0, 0, M0));
    Check('the halves mirror each other', P.LensMap(0, 1600, 800, M0) and P.LensMap(1, 1600, 800, M1) and
          SameValue(M0.Tangents.Left, M1.Tangents.Right, 1E-12) and SameValue(M0.Tangents.Right, M1.Tangents.Left, 1E-12) and
          SameValue(M0.Tangents.Top, M1.Tangents.Top) and SameValue(M0.Tangents.Bottom, M1.Tangents.Bottom));
    Check('no side sees past the lens', (M0.Tangents.Left <= Tan(DegToRad(60)) + 1E-12) and
          (M0.Tangents.Right <= Tan(DegToRad(60)) + 1E-12) and (M0.Tangents.Top <= Tan(DegToRad(60)) + 1E-12));
    // 64 mm between lenses on 122 mm: the left one is 29 mm in, half way up.
    P.WindowToImage(0, 1600, 800, 1600 * 0.029 / 0.122, 400, U, VV);
    Check('a lens''s centre looks straight ahead', SameValue(U, M0.Tangents.Left / M0.Tangents.Width, 1E-9) and
          SameValue(VV, 0.5, 1E-9) and SameValue(M0.Tangents.Top, M0.Tangents.Bottom, 1E-12));
    P.LensMap(0, 800, 800, M1);
    Check('...in a square window too', SameValue(M1.Tangents.Top, M1.Tangents.Bottom, 1E-12));
    P.ScreenHeight := 0.061;       // now it is in the tray: 35 mm up
    P.LensMap(0, 1600, 800, M0);
    P.WindowToImage(0, 1600, 800, 1600 * 0.029 / 0.122, 800 - 0.035 / 0.061 * 800, U, VV);
    Check('a known height puts it in the tray', SameValue(U, M0.Tangents.Left / M0.Tangents.Width, 1E-9) and
          SameValue(VV, M0.Tangents.Top / M0.Tangents.Height, 1E-9) and (P.Preset = vpCardboardV2));

    Ok := True;
    RandSeed := 3;
    for I := 1 to 500 do
    begin
      X := Random * 800 + (I and 1) * 800;
      Y := Random * 800;
      P.WindowToImage(I and 1, 1600, 800, X, Y, U, VV);
      P.ImageToWindow(I and 1, 1600, 800, U, VV, X2, Y2);
      if (Abs(X - X2) > 1E-5) or (Abs(Y - Y2) > 1E-5) then Ok := False;
    end;
    Check('window to image and back', Ok);
    Check('outside the picture says so', not P.WindowToImage(0, 1600, 800, 2, 2, U, VV) and (U < 0));
  finally
    Q.Free;
    P.Free;
  end;
  Writeln;
end;

procedure TestInput;
var
  Lk    : TvgLinker;
  LA    : TLinkerAccess;
  W, H  : Integer;
  X, Y  : Double;
  X2,Y2 : Double;

  function Trip(aView: Integer; aX, aY: Double): Boolean;
  begin
    Lk.WindowToView(aView, aX, aY, X, Y);
    Lk.ViewToWindow(aView, X, Y, X2, Y2);
    Result := (Abs(X2 - aX) < 1E-4) and (Abs(Y2 - aY) < 1E-4);
  end;

  function At(aView: Integer; aX, aY, aVX, aVY: Double): Boolean;
  begin
    Lk.WindowToView(aView, aX, aY, X, Y);
    Result := (Abs(X - aVX) < 1E-9) and (Abs(Y - aVY) < 1E-9) and Trip(aView, aX, aY);
  end;

  function Port(aW, aH: Integer): Boolean;
  begin
    Lk.GetViewportSize(W, H);
    Result := (W = aW) and (H = aH);
  end;

begin
  Writeln('--- window to view ---');
  Lk := TvgLinker.Create(nil);
  LA := TLinkerAccess(Lk);
  try
    TSwapChainAccess(Lk.SwapChain).fImageWidth  := 800;
    TSwapChainAccess(Lk.SwapChain).fImageHeight := 400;
    Check('mono: as it is', Port(800, 400) and (Lk.ViewAt(700, 10) = 0) and At(0, 700, 10, 700, 10));
    Check('...one image to pick in', (Lk.PickWidth = 800) and (Lk.PickHeight = 400));

    LA.fStereoActive := True;
    Check('side by side: each half is a window', Port(400, 400) and (Lk.ViewAt(399, 5) = 0) and (Lk.ViewAt(400, 5) = 1) and
          At(0, 100, 50, 100, 50) and At(1, 500, 50, 100, 50));
    Check('...the two images one under the other', (Lk.PickWidth = 400) and (Lk.PickHeight = 800));
    LA.fActiveStereoLayout := slSideBySideHalf;
    Check('half: unsqueezed to the whole window', Port(800, 400) and At(0, 100, 50, 200, 50) and At(1, 500, 50, 200, 50));
    LA.fActiveStereoLayout := slTopBottom;
    Check('top-bottom: the same, down', Port(800, 400) and (Lk.ViewAt(5, 199) = 0) and (Lk.ViewAt(5, 200) = 1) and
          At(0, 300, 50, 300, 100) and At(1, 300, 250, 300, 100));
    LA.fActiveStereoLayout := slAnaglyph;
    Check('anaglyph: one window, drawn twice', Port(800, 400) and (Lk.ViewAt(790, 390) = 0) and At(0, 700, 10, 700, 10) and
          (Lk.ViewWidth = 800) and (Lk.RenderWidth = 800) and (Lk.PickHeight = 800) and Lk.ComposesStereo);
    LA.fActiveStereoLayout := slSideBySideFull;
    LA.fHeadsetActive := True;
    LA.fActiveProfile.Assign(Lk.ViewerProfile);
    Check('headset: bent, and back', Trip(0, 100, 250) and Trip(1, 650, 120) and Lk.ComposesStereo);
    Check('...the eye images are RenderScale bigger', (Lk.RenderWidth = 560) and (Lk.RenderHeight = 560));
    LA.fHeadsetActive := False;
    LA.fStereoActive  := False;
  finally
    Lk.Free;
  end;
  Writeln;
end;

type
  TManager = class(TvgToolManager)
    function Hits(X, Y: Integer; const aN, aP: TpvVector3D; out aHit: TpvVector3D): Boolean;
    function View: Integer;
  end;

function TManager.Hits(X, Y: Integer; const aN, aP: TpvVector3D; out aHit: TpvVector3D): Boolean;
begin
  Result := PointOnPlane(X, Y, aN, aP, aHit);
end;

function TManager.View: Integer;
begin
  Result := InputView;
end;

procedure TestToolManager;
var
  Lk     : TvgLinker;
  Eng    : TvgRenderEngine_Single;
  Scene  : TvgScene;
  Tools  : TManager;
  Cam    : TvgCamera;
  Store  : TvgObjectStore;
  M      : TvgMeshData;
  Hit    : TvgPickHit;
  O, P, Q: TpvVector3D;
  X, Y   : Double;
  I      : Integer;
  Eye    : TvgEye;
  VP     : TpvMatrix4x4D;
  N      : TpvVector3D;
  Ok     : Boolean;
  SX, SY : Double;
begin
  Writeln('--- the tool manager in each half ---');
  O     := V(512345.25, 6987654.75, 230);
  Lk    := TvgLinker.Create(nil);
  Eng   := TvgRenderEngine_Single.Create(nil);
  Scene := TvgScene.Create(nil);
  Tools := TManager.Create(nil);
  try
    TSwapChainAccess(Lk.SwapChain).fImageWidth  := 800;
    TSwapChainAccess(Lk.SwapChain).fImageHeight := 400;
    Eng.Linker     := Lk;
    Scene.WorldOrigin := O;
    Eng.Scene      := Scene;
    Tools.Linker   := Lk;
    Tools.Scene    := Scene;
    Tools.Renderer := Eng;
    Cam := TvgCamera.Create;
    Cam.InitializeFromParameters(O, O + V(0, 10, 0), V(0, 0, 1), 60, 0.1, 500);
    Cam.Stereo.EyeSeparation := 1;       // a lot, so the eyes see different things
    Cam.Stereo.Convergence   := 10;
    Scene.Cameras.AddCamera('main', Cam);
    Scene.Cameras.SetActiveCamera('main');
    // A small square, nearer than the convergence: far apart in the two halves.
    if not Scene.Load_Begin then raise Exception.Create('no load');
    Store := TvgObjectStore.Create(nil);
    vgSetupShadedStore(Store, TRIANGLE_LIST);
    Scene.AddDataStore(Store);
    M.Clear;
    M.Topology  := TRIANGLE_LIST;
    M.Positions := [TpvVector3.Create(-0.1, 4, -0.1), TpvVector3.Create(0.1, 4, -0.1),
                    TpvVector3.Create(0.1, 4, 0.1), TpvVector3.Create(-0.1, 4, 0.1)];
    M.Indices   := [0, 1, 2, 0, 2, 3];
    vgWriteMesh(Store, 0, M, TpvVector4.Create(1, 0, 0, 1));
    Scene.Load_End;
    TLinkerAccess(Lk).fStereoActive := True;

    P := V(0, 4, 0);
    for Eye := eyLeft to eyRight do
    begin
      I  := Ord(Eye);
      VP := Cam.GetEyeViewProjectionMatrixForAspect(Eye, 1, O);
      N  := NDC(VP, P);
      X  := (N.x + 1) * 200 + I * 400;            // where it is in the window
      Y  := (N.y + 1) * 200;
      Tools.HandleMouseMove([], Round(X), Round(Y));
      Check(Format('half %d: the mouse is in it', [I]), Tools.View = I);
      Check('...WorldToScreen gives its pixel there', Tools.WorldToScreen(O + P, SX, SY) and
            (Abs(SX - (X - I * 400)) < 1E-6) and (Abs(SY - Y) < 1E-6));
      Check('...the object is picked there', Tools.PickAt(Round(X - I * 400), Round(Y), Hit) and Assigned(Hit.Obj));
      Check('...and not where the other eye sees it', not Tools.PickAt(Round(400 - (X - I * 400)), Round(Y), Hit) or (Hit.Pixels > 1));
      Ok := Tools.Hits(Round(X - I * 400), Round(Y), V(0, 1, 0), O + V(0, 4, 0), Q);
      Check('...its ray hits the point', Ok and ((Q - (O + P)).Length < 0.03));
    end;

    // A drag keeps its view.
    Tools.HandleMouseDown(vgmbLeft, [], 100, 200);
    Tools.HandleMouseMove([], 600, 200);
    Check('a drag across the split stays in the view it began in', Tools.View = 0);
    Tools.HandleMouseUp(vgmbLeft, [], 600, 200);
    Tools.HandleMouseMove([], 600, 200);
    Check('...and the next move is in the view under it', Tools.View = 1);
    TLinkerAccess(Lk).fStereoActive := False;
    Tools.HandleMouseMove([], 600, 200);
    Check('mono: one view', Tools.View = 0);
  finally
    Tools.Free;
    Eng.Scene := nil;
    Scene.Free;
    Eng.Free;
    Lk.Free;
  end;
  Writeln;
end;

procedure TestShaders;
const
  Frags : array[0..3] of string = ('OBJ', 'OBJTexture', 'TestTextureRect', 'TestTriangleWithData');
  Names : array[0..9] of string = ('OBJ', 'OBJDouble', 'OBJInst', 'OBJInstDouble',
    'SkyBox', 'SkyBoxDouble', 'TestTextureRect', 'TestTextureRectDouble',
    'TestTriangleWithData', 'TestTriangleWithDataDouble');
var
  S : string;
begin
  Writeln('--- stereo shader variants ---');
  for S in Names do
    Check(S + 'Stereo_vert.spv', vgFindShaderFile(S + 'Stereo_vert.spv') <> '');
  for S in Frags do
  begin
    Check(S + 'PickStereo_frag.spv',      vgFindShaderFile(S + 'PickStereo_frag.spv') <> '');
    Check(S + 'PickImageStereo_frag.spv', vgFindShaderFile(S + 'PickImageStereo_frag.spv') <> '');
  end;
  for S in TArray<string>.Create('StereoComposite_vert', 'StereoDistort_frag', 'StereoAnaglyph_frag') do
    Check(S + '.spv', vgFindShaderFile(S + '.spv') <> '');
  Writeln;
end;

begin
  try
    TestScene;
    TestBuffer;
    TestLinker;
    TestViewer;
    TestInput;
    TestToolManager;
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
