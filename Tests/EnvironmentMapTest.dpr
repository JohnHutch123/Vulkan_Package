program EnvironmentMapTest;

{$APPTYPE CONSOLE}

{ Image-based lighting, with no Vulkan device:

    - Vulkan_EnvironmentMap: half floats; a uniform panorama gives the same
      light on every face and level and a diffuse light of 1; sky over a
      black floor gives 1 up, 0 down and 0.5 sideways, on the right faces
      for Y-up and Z-up; a bright spot lands on the cube face it faces and
      moves with the turn; a cube built turned equals an unturned one read
      through vgEnvironmentWorldToMap (what the shader does); the studio
      is brighter above than below and its rough levels are smoother;
      a Radiance .hdr is read, run-length coded and flat;
    - the renderer: the environment cube and its parameters are global
      bindings 5 and 6 (also after a DFM round trip), the parameters say
      "no cube" until it is built, then hold the studio's coefficients and
      top mip level; EnvironmentIntensity and EnvironmentRotation reach
      them at once; a file that cannot be read falls back to the studio;
      the three properties stream (defaults not stored). }

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  Vulkan,
  Vulkan_EnvironmentMap,
  Vulkan_Components_Lookups,
  Vulkan_Components,
  Vulkan_Components_Descriptors,
  Vulkan_Components_Scene_Renderer;

type
  TEngineAccess = class(TvgRenderEngine);

var
  Failures : Integer = 0;

procedure Check(const Name: string; OK: Boolean; const Detail: string = '');
begin
  if OK then
    Writeln('  ok   ', Name)
  else
  begin
    Inc(Failures);
    if Detail <> '' then
      Writeln('  FAIL ', Name, '  (', Detail, ')')
    else
      Writeln('  FAIL ', Name);
  end;
end;

function Near(A, B, Tol: Double): Boolean;
begin
  Result := Abs(A - B) <= Tol;
end;

function Pano(W, H: Integer; aValue: Single): TvgEnvPanorama;
var I: Integer;
begin
  Result := Default(TvgEnvPanorama);
  Result.Width := W;
  Result.Height := H;
  SetLength(Result.Pixels, W * H * 3);
  for I := 0 to High(Result.Pixels) do
    Result.Pixels[I] := aValue;
end;

procedure SetPixel(var P: TvgEnvPanorama; X, Y: Integer; aValue: Single);
var I: Integer;
begin
  I := (Y * P.Width + X) * 3;
  P.Pixels[I] := aValue; P.Pixels[I + 1] := aValue; P.Pixels[I + 2] := aValue;
end;

function MulRows(const M: TvgEnvMatrix3; const V: TvgEnvVec3): TvgEnvVec3;
begin
  Result := vgEnvVec3(M[0].X * V.X + M[0].Y * V.Y + M[0].Z * V.Z,
                      M[1].X * V.X + M[1].Y * V.Y + M[1].Z * V.Z,
                      M[2].X * V.X + M[2].Y * V.Y + M[2].Z * V.Z);
end;

procedure TestHalf;
begin
  Writeln('--- half floats ---');
  Check('1 round trips', vgHalfToSingle(vgSingleToHalf(1.0)) = 1.0);
  Check('pi to 3 decimals', Near(vgHalfToSingle(vgSingleToHalf(3.14159)), 3.14159, 0.002));
  Check('a denormal', Near(vgHalfToSingle(vgSingleToHalf(0.0001)), 0.0001, 1e-6));
  Check('too big: the largest half', vgHalfToSingle(vgSingleToHalf(1e6)) = 65504);
  Check('zero', vgHalfToSingle(vgSingleToHalf(0)) = 0);
  Writeln;
end;

procedure TestBuild;
var
  P    : TvgEnvPanorama;
  E, E2: TvgEnvironmentData;
  V, W : TvgEnvVec3;
  F, X, Y, Hit: Integer;
  M    : TvgEnvMatrix3;
  AllOk: Boolean;
begin
  Writeln('--- building ---');
  P := Pano(64, 32, 1);
  E := vgBuildEnvironment(P, 16, 5, False, 0, 1, 32);
  Check('face size and levels', (E.FaceSize = 16) and (E.MipCount = 5));
  Check('cube bytes: 6 faces of 16+8+4+2+1 squared, 8 bytes a texel',
        Length(E.Cube) = 6 * (256 + 64 + 16 + 4 + 1) * 8);
  AllOk := True;
  for F := 0 to 5 do
    if not (Near(E.Texel(F, 0, 3, 5).X, 1, 0.01) and Near(E.Texel(F, 4, 0, 0).Y, 1, 0.01)) then
      AllOk := False;
  Check('uniform: 1 on every face, sharp and blurred', AllOk);
  V := E.Diffuse(vgEnvVec3(0, 1, 0));
  W := E.Diffuse(vgEnvVec3(1, 0, 0));
  Check('uniform: diffuse 1 every way', Near(V.X, 1, 0.03) and Near(W.Z, 1, 0.03),
        Format('%.3f %.3f', [V.X, W.Z]));

  // Sky (1) over a black floor.
  for Y := 0 to 31 do
    for X := 0 to 63 do
      if Y < 16 then SetPixel(P, X, Y, 1) else SetPixel(P, X, Y, 0);
  E := vgBuildEnvironment(P, 16, 5, False, 0, 1, 32);
  Check('Y up: diffuse 1 facing up', Near(E.Diffuse(vgEnvVec3(0, 1, 0)).X, 1, 0.08));
  Check('Y up: diffuse 0 facing down', Near(E.Diffuse(vgEnvVec3(0, -1, 0)).X, 0, 0.08));
  Check('Y up: diffuse 0.5 sideways', Near(E.Diffuse(vgEnvVec3(1, 0, 0)).X, 0.5, 0.05));
  Check('Y up: +Y face is the sky', Near(E.Texel(2, 0, 8, 8).X, 1, 0.01));
  Check('Y up: -Y face is the floor', Near(E.Texel(3, 0, 8, 8).X, 0, 0.01));
  E := vgBuildEnvironment(P, 16, 5, True, 0, 1, 32);
  Check('Z up: diffuse 1 facing +Z', Near(E.Diffuse(vgEnvVec3(0, 0, 1)).X, 1, 0.08));
  Check('Z up: +Z face is the sky', Near(E.Texel(4, 0, 8, 8).X, 1, 0.01));
  Check('Z up: -Z face is the floor', Near(E.Texel(5, 0, 8, 8).X, 0, 0.01));

  // A bright spot straight ahead (the panorama's middle: -Z with Y up).
  P := Pano(64, 32, 0);
  for Y := 14 to 17 do
    for X := 30 to 33 do
      SetPixel(P, X, Y, 10);
  E := vgBuildEnvironment(P, 16, 5, False, 0, 1, 64);
  Check('spot ahead: on the -Z face', E.Texel(5, 0, 8, 8).X > 1);
  Check('...not behind', E.Texel(4, 0, 8, 8).X < 0.01);
  E := vgBuildEnvironment(P, 16, 5, False, 90, 1, 64);
  Hit := -1;
  for F := 0 to 5 do
    if E.Texel(F, 0, 8, 8).X > 1 then Hit := F;
  Check('turned 90 degrees: moved to an X face', Hit in [0, 1], IntToStr(Hit));

  // Turned and Z-up = plain, read through the world-to-map rows.
  P := Pano(64, 32, 0);
  for Y := 0 to 15 do
    for X := 0 to 20 do
      SetPixel(P, X, Y, 2);
  E  := vgBuildEnvironment(P, 16, 5, True, 35, 1, 32);
  E2 := vgBuildEnvironment(P, 16, 5, False, 0, 1, 32);
  M  := vgEnvironmentWorldToMap(True, 35);
  AllOk := True;
  for F := 0 to 5 do
  begin
    V := vgCubeFaceDirection(F, 0.3, 0.6);
    if not Near(E.Diffuse(V).X, E2.Diffuse(MulRows(M, V)).X, 0.01) then AllOk := False;
  end;
  Check('world-to-map rows match a turned build', AllOk);
  M := vgEnvironmentWorldToMap(False, 0);
  Check('Y up, no turn: the rows are the identity',
        (M[0].X = 1) and (M[1].Y = 1) and (M[2].Z = 1) and (M[0].Y = 0) and (M[2].X = 0));

  // The studio.
  P := vgStudioPanorama(256);
  Check('studio: 2:1', (P.Width = 256) and (P.Height = 128));
  E := vgBuildEnvironment(P, 32, 6, False, 0, 1, 32);
  Check('studio: brighter from above than below',
        E.Diffuse(vgEnvVec3(0, 1, 0)).X > 3 * E.Diffuse(vgEnvVec3(0, -1, 0)).X);
  Check('studio: softboxes brighter than white', E.Texel(5, 0, 29, 6).X > 1,
        Format('%.3f', [E.Texel(5, 0, 29, 6).X]));
  Writeln;
end;

// The sky's background cube: the panorama at every level, in the same
// axes and with the same level 0 as the lighting cube.
procedure TestBackground;
var
  P       : TvgEnvPanorama;
  B, E    : TvgEnvironmentData;
  F, X, Y : Integer;
  A, C    : TvgEnvVec3;
  Diff    : Double;
begin
  Writeln('--- background cube ---');
  Check('face: a quarter of the width', vgBackgroundFaceSize(4096, 1024) = 1024);
  Check('face: rounded up to a power of two', vgBackgroundFaceSize(1000, 1024) = 256);
  Check('face: no more than asked', vgBackgroundFaceSize(8192, 1024) = 1024);
  Check('face: at least 16', vgBackgroundFaceSize(8, 1024) = 16);

  P := vgStudioPanorama(256);
  B := vgBuildBackgroundCube(P, 32);
  E := vgBuildEnvironment(P, 32, 6, False, 0, 1, 16);
  Check('every level down to 1 x 1', (B.FaceSize = 32) and (B.MipCount = 6));
  Check('the size of the cube data', Length(B.Cube) = 6 * 8 * (32*32 + 16*16 + 8*8 + 4*4 + 2*2 + 1));
  Diff := 0;
  for F := 0 to 5 do
    for Y := 0 to 31 do
      for X := 0 to 31 do
      begin
        A := B.Texel(F, 0, X, Y);
        C := E.Texel(F, 0, X, Y);
        Diff := Max(Diff, Abs(A.X - C.X) + Abs(A.Y - C.Y) + Abs(A.Z - C.Z));
      end;
  Check('level 0 is the lighting cube''s level 0', Diff < 1e-3, Format('%.5f', [Diff]));
  A := B.Texel(2, 5, 0, 0);
  C := B.Texel(3, 5, 0, 0);
  Check('the smallest level: the studio brighter above', A.Y > C.Y);
  Check('nothing from an empty panorama', vgBuildBackgroundCube(Default(TvgEnvPanorama), 32).IsEmpty);
  Writeln;
end;

procedure TestHDR;
var
  M    : TMemoryStream;
  Hdr  : AnsiString;
  B    : TBytes;
  X    : Integer;
  P    : TvgEnvPanorama;
  Name : string;
  Raised : Boolean;
begin
  Writeln('--- Radiance .hdr ---');
  M := TMemoryStream.Create;
  try
    Hdr := '#?RADIANCE'#10'FORMAT=32-bit_rle_rgbe'#10#10'-Y 2 +X 8'#10;
    M.Write(Hdr[1], Length(Hdr));
    // Line 0 run-length coded: R a run of 128, G a run of 64, B 1..8, E 129.
    B := TBytes.Create(2, 2, 0, 8,  128 + 8, 128,  128 + 8, 64,
                       8, 1, 2, 3, 4, 5, 6, 7, 8,  128 + 8, 129);
    M.Write(B[0], Length(B));
    // Line 1 flat.
    B := TBytes.Create(128, 128, 128, 128);
    for X := 0 to 7 do
      M.Write(B[0], 4);
    Name := IncludeTrailingPathDelimiter(GetEnvironmentVariable('TEMP')) + 'vg_env_test.hdr';
    M.SaveToFile(Name);
    M.Position := 0;
    P := vgReadRadianceHDR(M);
  finally
    M.Free;
  end;
  Check('size', (P.Width = 8) and (P.Height = 2));
  Check('run-length: red', Near(P.Pixels[0], 128.5 / 128, 1e-4), Format('%.4f', [P.Pixels[0]]));
  Check('run-length: green', Near(P.Pixels[1], 64.5 / 128, 1e-4));
  Check('run-length: blue literals', Near(P.Pixels[7 * 3 + 2], 8.5 / 128, 1e-4));
  Check('flat line', Near(P.Pixels[8 * 3], 128.5 / 256, 1e-4));

  P := vgLoadEnvironmentPanorama(Name);
  Check('vgLoadEnvironmentPanorama reads it from a file', P.Width = 8);
  DeleteFile(Name);

  Raised := False;
  try
    vgLoadEnvironmentPanorama(Name);
  except
    on EvgEnvironmentError do Raised := True;
  end;
  Check('a missing file raises EvgEnvironmentError', Raised);
  Writeln;
end;

function Param(Eng: TvgRenderEngine; aIndex, aComponent: Integer): Single;
var DA: TvgDescriptorArray_UBO_4x4MatrixS;
begin
  DA := Eng.GlobalRes.GetDescriptorItem(GlobalEnvDescriptor).Descriptor as TvgDescriptorArray_UBO_4x4MatrixS;
  Result := DA.Matrix[0, 0, aIndex div 4].RawComponents[aIndex mod 4, aComponent];
end;

function Binding(Eng: TvgRenderEngine; const aName: string): Integer;
var DI: TvgDescriptorItem;
begin
  DI := Eng.GlobalRes.GetDescriptorItem(aName);
  if Assigned(DI) and Assigned(DI.Descriptor) then
    Result := DI.Descriptor.Binding
  else
    Result := -1;
end;

procedure TestRenderer;
var
  Eng, Eng2 : TvgRenderEngine;
  Bin       : TMemoryStream;
  DA        : TvgDescriptorArray_Environment;
  Studio    : TvgEnvironmentData;
  Text      : TStringStream;
  T0        : Cardinal;
begin
  Writeln('--- renderer ---');
  Eng  := TvgRenderEngine.Create(nil);
  Eng2 := TvgRenderEngine.Create(nil);
  Bin  := TMemoryStream.Create;
  try
    Check('cube at binding 5', Binding(Eng, GlobalEnvMapDescriptor) = GlobalBindingEnvMap,
          IntToStr(Binding(Eng, GlobalEnvMapDescriptor)));
    Check('parameters at binding 6', Binding(Eng, GlobalEnvDescriptor) = GlobalBindingEnvironment);
    Check('the cube is a cube-sampler descriptor',
          Eng.GlobalRes.GetDescriptorItem(GlobalEnvMapDescriptor).Descriptor is TvgDescriptorArray_Environment);
    DA := TvgDescriptorArray_Environment(Eng.GlobalRes.GetDescriptorItem(GlobalEnvMapDescriptor).Descriptor);
    Check('cube has its data slot', Assigned(DA.EnvironmentData[0]));
    Check('before enabling: no cube built (no 1 s wait in Create)', DA.EnvironmentData[0].Environment.IsEmpty);
    Check('before enabling: the parameters say none', Param(Eng, 9, 2) = 0);
    Check('intensity 1 by default', SameValue(Eng.EnvironmentIntensity, 1) and (Param(Eng, 9, 0) = 1));

    T0 := TThread.GetTickCount;
    TEngineAccess(Eng).UpdateEnvironment;
    Writeln('  (studio built in ', TThread.GetTickCount - T0, ' ms)');
    Studio := vgEnvironmentFor('');
    Check('enabled: the studio cube, 128 across, 6 levels',
          (DA.EnvironmentData[0].Environment.FaceSize = 128) and (DA.EnvironmentData[0].Environment.MipCount = 6));
    Check('enabled: the parameters say there is one', Param(Eng, 9, 2) = 1);
    Check('enabled: top mip level 5', Param(Eng, 9, 1) = 5);
    Check('enabled: the diffuse coefficients', SameValue(Param(Eng, 0, 0), Studio.SH[0].X, 1e-5) and
                                               SameValue(Param(Eng, 6, 1), Studio.SH[6].Y, 1e-5));
    T0 := TThread.GetTickCount;
    TEngineAccess(Eng2).UpdateEnvironment;
    Check('a second renderer reuses the built studio', TThread.GetTickCount - T0 < 200);

    Eng.EnvironmentIntensity := 0.5;
    Check('intensity reaches the parameters at once', Param(Eng, 9, 0) = 0.5);
    Eng.EnvironmentRotation := 90;
    Check('rotation reaches the turn at once', not SameValue(Param(Eng, 10, 0), 1, 1e-3) or
                                               not SameValue(Param(Eng, 12, 2), 1, 1e-3));

    // A file that cannot be read: reported, and the studio used.
    Eng2.EnvironmentFile := 'Z:\no\such\environment.hdr';
    TEngineAccess(Eng2).UpdateEnvironment;
    DA := TvgDescriptorArray_Environment(Eng2.GlobalRes.GetDescriptorItem(GlobalEnvMapDescriptor).Descriptor);
    Check('unreadable file: the studio instead', DA.EnvironmentData[0].Environment.FaceSize = 128);

    // Streaming.
    Eng2.EnvironmentFile := '';
    Bin.WriteComponent(Eng2);
    Text := TStringStream.Create;
    try
      Bin.Position := 0;
      ObjectBinaryToText(Bin, Text);
      Check('defaults are not stored', (Pos('EnvironmentIntensity', Text.DataString) = 0) and
                                       (Pos('EnvironmentRotation', Text.DataString) = 0) and
                                       (Pos('EnvironmentFile', Text.DataString) = 0));
    finally
      Text.Free;
    end;

    Eng.EnvironmentFile := 'studio.hdr';
    Bin.Clear;
    Bin.WriteComponent(Eng);
    Bin.Position := 0;
    Eng2.Free;
    Eng2 := TvgRenderEngine.Create(nil);
    Bin.ReadComponent(Eng2);
    Check('file, intensity and rotation stream',
          (Eng2.EnvironmentFile = 'studio.hdr') and SameValue(Eng2.EnvironmentIntensity, 0.5) and
          SameValue(Eng2.EnvironmentRotation, 90));
    TEngineAccess(Eng2).VaildateGlobalResources;
    Check('read back and validated: cube at 5, parameters at 6',
          (Binding(Eng2, GlobalEnvMapDescriptor) = GlobalBindingEnvMap) and
          (Binding(Eng2, GlobalEnvDescriptor) = GlobalBindingEnvironment));
    Check('read back and validated: both have data',
          Assigned(Eng2.GlobalRes.GetDescriptorItem(GlobalEnvMapDescriptor).Descriptor.DescriptorData[0]) and
          Assigned(Eng2.GlobalRes.GetDescriptorItem(GlobalEnvDescriptor).Descriptor.DescriptorData[0]));
    Check('the shadow map stays at 4', Binding(Eng2, GlobalShadowMapDescriptor) = GlobalBindingShadowMap);
  finally
    Bin.Free;
    Eng2.Free;
    Eng.Free;
  end;
  Writeln;
end;

begin
  try
    TestHalf;
    TestBuild;
    TestBackground;
    TestHDR;
    TestRenderer;
  except
    on E: Exception do
    begin
      Inc(Failures);
      Writeln('  FAIL exception ', E.ClassName, ': ', E.Message);
    end;
  end;
  if Failures = 0 then
    Writeln('All environment map tests passed.')
  else
    Writeln(Failures, ' environment map test(s) FAILED.');
  ExitCode := Ord(Failures > 0);
end.
