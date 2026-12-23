program ShadowMathTest;

{$APPTYPE CONSOLE}

{ The shadow's CPU side, with no Vulkan device (Vulkan_Components_Light):

    - vgDirectionalLight makes a shadow-casting directional light, its
      direction normalised;
    - vgShadowLightMatrix fits the light's orthographic box around the
      data: every corner of the bounds lands inside clip space (x and y in
      -1..1, depth in 0..1), whatever the light's direction - straight
      down, along an axis, slanted - and far from the origin;
    - what is nearer the light gets the smaller depth, as the Shadow pass's
      LESS_OR_EQUAL test and the compare sampler expect;
    - the matrix is orthographic (w stays 1), and a zero direction gives
      the identity rather than NaNs;
    - vgShadowFactorGLSL, the lookup generated shaders embed, reads the
      UBO expression and map name it is given, with no placeholder left. }

uses
  System.SysUtils,
  System.Math,
  PasVulkan.Math.Double,
  Vulkan_Components_Light;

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

function V3(X, Y, Z: Double): TpvVector3D;
begin
  Result := TpvVector3D.Create(X, Y, Z);
end;

procedure TestShadowFactorGLSL;
var
  S : string;
begin
  Writeln('--- vgShadowFactorGLSL ---');
  S := vgShadowFactorGLSL('Shadow.value', 'ShadowMap');
  Check('defines vgShadowFactor(worldPos, N)', Pos('float vgShadowFactor(vec3 worldPos, vec3 N)', S) > 0);
  Check('reads the parameters from the UBO it is given', Pos('Shadow.value[1][0]', S) > 0);
  Check('...and the light matrix', Pos('Shadow.value[0]', S) > 0);
  Check('samples the map it is given', Pos('texture(ShadowMap,', S) > 0);
  Check('no placeholder left', (Pos('VG_SHADOW_DATA', S) = 0) and (Pos('VG_SHADOW_MAP', S) = 0));
end;

procedure TestDirectionalLight;
var
  L : TvgLight;
begin
  Writeln('--- vgDirectionalLight ---');
  L := vgDirectionalLight(V3(0, 0, -5), 2);
  Check('directional', L.LightType = ltDirectional);
  Check('casts shadows by default', L.CastShadows);
  Check('direction normalised', SameValue(L.Direction.z, -1, 1e-12) and SameValue(L.Direction.Length, 1, 1e-12));
  Check('intensity kept', SameValue(L.Intensity, 2, 0));
  Check('white', SameValue(L.Color.x, 1, 0) and SameValue(L.Color.y, 1, 0) and SameValue(L.Color.z, 1, 0));
  L := vgDirectionalLight(V3(1, 0, 0), 1, False);
  Check('casting can be turned off', not L.CastShadows);
  L := vgDirectionalLight(V3(0, 0, 0));
  Check('a zero direction becomes straight down', SameValue(L.Direction.z, -1, 0));
  Check('the record default casts none', not Default(TvgLight).CastShadows);
  Writeln;
end;

procedure CheckFits(const aName: string; const aDir, aMin, aMax: TpvVector3D);
var
  M      : TpvMatrix4x4D;
  P      : TpvVector4D;
  I      : Integer;
  Corner : TpvVector3D;
  Inside : Boolean;
  W1     : Boolean;
  Detail : string;
  Center, Dir : TpvVector3D;
  Near, Far   : TpvVector4D;
begin
  M := vgShadowLightMatrix(aDir, aMin, aMax);
  Inside := True;
  W1     := True;
  Detail := '';
  for I := 0 to 7 do
  begin
    if (I and 1) = 0 then Corner.x := aMin.x else Corner.x := aMax.x;
    if (I and 2) = 0 then Corner.y := aMin.y else Corner.y := aMax.y;
    if (I and 4) = 0 then Corner.z := aMin.z else Corner.z := aMax.z;
    P := vgTransformPoint(M, Corner);
    if not SameValue(P.w, 1, 1e-9) then W1 := False;
    if (Abs(P.x) > 1) or (Abs(P.y) > 1) or (P.z < 0) or (P.z > 1) then
    begin
      Inside := False;
      Detail := Format('corner %d -> %.4f %.4f %.4f', [I, P.x, P.y, P.z]);
    end;
  end;
  Check(aName + ': every corner of the bounds inside clip space', Inside, Detail);
  Check(aName + ': orthographic (w = 1)', W1);

  Center := (aMin + aMax) * 0.5;
  Dir    := aDir.Normalize;
  Near   := vgTransformPoint(M, Center - Dir);
  Far    := vgTransformPoint(M, Center + Dir);
  Check(aName + ': nearer the light, smaller depth', Near.z < Far.z,
        Format('%.6f vs %.6f', [Near.z, Far.z]));
end;

procedure TestLightMatrix;
var
  M : TpvMatrix4x4D;
  I, J : Integer;
  Identity : Boolean;
begin
  Writeln('--- vgShadowLightMatrix ---');
  CheckFits('straight down',  V3(0, 0, -1),     V3(-5, 2, 0),  V3(7, 9, 3));
  CheckFits('slanted',        V3(0.3, -0.5, -1), V3(-5, 2, 100), V3(7, 9, 130));
  CheckFits('along X',        V3(1, 0, 0),      V3(-1, -1, -1), V3(1, 1, 1));
  CheckFits('straight up',    V3(0, 0, 1),      V3(0, 0, 0),   V3(10, 20, 5));
  CheckFits('far from the origin', V3(-0.2, 0.7, -0.4), V3(9000, -12000, 50), V3(9100, -11800, 80));
  CheckFits('a flat plate',   V3(0.1, 0.1, -1), V3(0, 0, 0),   V3(10, 10, 0));

  M := vgShadowLightMatrix(V3(0, 0, 0), V3(0, 0, 0), V3(1, 1, 1));
  Identity := True;
  for I := 0 to 3 do
    for J := 0 to 3 do
      if not SameValue(M.RawComponents[I, J], IfThen(I = J, 1, 0), 0) then
        Identity := False;
  Check('a zero direction gives the identity', Identity);

  M := vgShadowLightMatrix(V3(0, 0, -1), V3(1, 1, 1), V3(1, 1, 1));
  Identity := True;
  for I := 0 to 3 do
    for J := 0 to 3 do
      if IsNan(M.RawComponents[I, J]) or IsInfinite(M.RawComponents[I, J]) then
        Identity := False;
  Check('a single point: finite numbers', Identity);
  Writeln;
end;

begin
  try
    TestDirectionalLight;
    TestLightMatrix;
    TestShadowFactorGLSL;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      Inc(Failures);
    end;
  end;

  if Failures = 0 then
    Writeln('ALL CHECKS PASSED')
  else
    Writeln(Format('%d CHECK(S) FAILED', [Failures]));

  ExitCode := Ord(Failures <> 0);
end.
