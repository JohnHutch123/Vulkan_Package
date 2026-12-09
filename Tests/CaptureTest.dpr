program CaptureTest;

{$APPTYPE CONSOLE}

{ High-resolution capture, without a device:

  - vgApplyProjectionWindow: the whole window changes nothing; a tile's
    projection puts every point where the whole picture would, moved and
    stretched to the tile, perspective and orthographic, depth untouched.
  - TvgCamera.SetCaptureWindow: the viewport aspect is ignored for the whole
    picture's, the view-projection, frustum planes and level-of-detail scale
    follow the tile, Revision moves, ClearCaptureWindow restores.
  - TvgCamera.SetOrthographicScale: paper millimetres to model units.
  - Vulkan_CaptureMath: units, scales, scale text, dpi, tile layout and
    windows, and the PNG writer (structure, CRC, rows round trip).
  - vgPixelsToRGBA: the swapchain formats a capture reads back.

  Drawing and reading back the tiles needs a device. }

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.ZLib,
  PasVulkan.Math,
  PasVulkan.Math.Double,
  Vulkan_PixelInfo,
  Vulkan_Components_Camera,
  Vulkan_CaptureMath,
  Vulkan_Capture;

var
  Failures : Integer = 0;

procedure Check(const Name: string; Got, Expect: Boolean);
begin
  if Got = Expect then
    Writeln(Format('  ok   %-56s %s', [Name, BoolToStr(Got, True)]))
  else
  begin
    Writeln(Format('  FAIL %-56s got %s expected %s',
      [Name, BoolToStr(Got, True), BoolToStr(Expect, True)]));
    Inc(Failures);
  end;
end;

procedure CheckNum(const Name: string; Got, Expect, Tol: Double);
begin
  if Abs(Got - Expect) <= Tol then
    Writeln(Format('  ok   %-56s %.6f', [Name, Got]))
  else
  begin
    Writeln(Format('  FAIL %-56s got %.9f expected %.9f', [Name, Got, Expect]));
    Inc(Failures);
  end;
end;

procedure CheckInt(const Name: string; Got, Expect: Int64);
begin
  if Got = Expect then
    Writeln(Format('  ok   %-56s %d', [Name, Got]))
  else
  begin
    Writeln(Format('  FAIL %-56s got %d expected %d', [Name, Got, Expect]));
    Inc(Failures);
  end;
end;

procedure CheckStr(const Name, Got, Expect: string);
begin
  if Got = Expect then
    Writeln(Format('  ok   %-56s %s', [Name, Got]))
  else
  begin
    Writeln(Format('  FAIL %-56s got "%s" expected "%s"', [Name, Got, Expect]));
    Inc(Failures);
  end;
end;

function V(X, Y, Z: Double): TpvVector3D;
begin
  Result := TpvVector3D.Create(X, Y, Z);
end;

function ToNDC(const aVP: TpvMatrix4x4D; const aP: TpvVector3D): TpvVector3D;
var
  C : TpvVector4D;
begin
  C      := aVP * TpvVector4D.Create(aP.x, aP.y, aP.z, 1.0);
  Result := V(C.x / C.w, C.y / C.w, C.z / C.w);
end;

{ Largest difference, over a spread of points in front of the camera,
  between where aTile puts a point and where aFull puts it moved into the
  window aL..aR x aT..aB. }
function WindowError(const aFull, aTile: TpvMatrix4x4D;
                     aL, aT, aR, aB: Double; const aCentre: TpvVector3D): Double;
var
  I, J, K   : Integer;
  P, F, T   : TpvVector3D;
  U, W      : Double;
begin
  Result := 0;
  for I := -2 to 2 do
    for J := -2 to 2 do
      for K := 0 to 2 do
      begin
        P := V(aCentre.x + I * 0.7, aCentre.y + J * 0.45, aCentre.z - K * 1.3);
        F := ToNDC(aFull, P);
        T := ToNDC(aTile, P);
        U := ((F.x + 1) / 2 - aL) / (aR - aL);
        W := ((F.y + 1) / 2 - aT) / (aB - aT);
        Result := Max(Result, Abs(T.x - (2 * U - 1)));
        Result := Max(Result, Abs(T.y - (2 * W - 1)));
        Result := Max(Result, Abs(T.z - F.z));
      end;
end;

function MatrixDiff(const A, B: TpvMatrix4x4D): Double;
var
  C, R : Integer;
begin
  Result := 0;
  for C := 0 to 3 do
    for R := 0 to 3 do
      Result := Max(Result, Abs(A.RawComponents[C, R] - B.RawComponents[C, R]));
end;

// ---------------------------------------------------------------------------
procedure TestProjectionWindow;
var
  Cam        : TvgCamera;
  Full, Tile : TpvMatrix4x4D;
begin
  Writeln('--- vgApplyProjectionWindow ---');
  Cam := TvgCamera.Create;
  try
    Cam.InitializeFromParameters(V(1, 2, 10), V(1, 2, 0), V(0, 1, 0), 50, 0.1, 100, 1.6);
    Full := Cam.GetViewProjectionMatrixForAspect(1.6);

    CheckNum('whole window changes nothing',
             MatrixDiff(vgApplyProjectionWindow(Full, 0, 0, 1, 1), Full), 0, 1e-12);
    CheckNum('degenerate window changes nothing',
             MatrixDiff(vgApplyProjectionWindow(Full, 0.5, 0, 0.5, 1), Full), 0, 1e-12);

    Tile := vgApplyProjectionWindow(Full, 0.5, 0, 1, 0.5);
    CheckNum('perspective: top-right quarter', WindowError(Full, Tile, 0.5, 0, 1, 0.5, V(1, 2, 0)), 0, 1e-9);
    Tile := vgApplyProjectionWindow(Full, 0.25, 0.6, 0.5, 1.2);
    CheckNum('perspective: overhanging tile', WindowError(Full, Tile, 0.25, 0.6, 0.5, 1.2, V(1, 2, 0)), 0, 1e-9);

    Cam.SetOrthographic(-4, 4, 2.5, -2.5, 0.1, 100);
    Full := Cam.GetViewProjectionMatrixForAspect(1.6);
    Tile := vgApplyProjectionWindow(Full, 0, 0.5, 1 / 3, 1);
    CheckNum('orthographic: bottom-left tile', WindowError(Full, Tile, 0, 0.5, 1 / 3, 1, V(1, 2, 0)), 0, 1e-9);
  finally
    Cam.Free;
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------
procedure TestCameraCaptureWindow;
var
  Cam          : TvgCamera;
  Full, Tile   : TpvMatrix4x4D;
  Rev          : UInt64;
  Planes       : TvgFrustrumPlanes;
  P            : TpvVector3D;

  function Inside(const aP: TpvVector3D): Boolean;
  var
    I : Integer;
  begin
    Result := True;
    for I := 0 to 5 do
      if Planes.Planes[I].x * aP.x + Planes.Planes[I].y * aP.y +
         Planes.Planes[I].z * aP.z + Planes.Planes[I].w < 0 then
        Exit(False);
  end;

begin
  Writeln('--- TvgCamera.SetCaptureWindow ---');
  Cam := TvgCamera.Create;
  try
    Cam.InitializeFromParameters(V(0, 0, 10), V(0, 0, 0), V(0, 1, 0), 60, 0.1, 100, 1.0);
    Full := Cam.GetViewProjectionMatrixForAspect(2.0);
    Check('CaptureWindowOn starts False', Cam.CaptureWindowOn, False);
    CheckNum('CaptureWindowScale is 1 without a window', Cam.CaptureWindowScale, 1, 0);

    Rev := Cam.Revision;
    Cam.SetCaptureWindow(2.0, 0.5, 0.5, 1.0, 1.0);
    Check('SetCaptureWindow bumps Revision', Cam.Revision > Rev, True);
    Check('CaptureWindowOn', Cam.CaptureWindowOn, True);
    CheckNum('CaptureWindowScale is whole height / tile height', Cam.CaptureWindowScale, 2, 1e-12);

    // The viewport's own aspect (here 0.75, a tall window) is ignored.
    Tile := Cam.GetViewProjectionMatrixForAspect(0.75);
    CheckNum('tile view-projection is the whole picture''s, windowed',
             WindowError(Full, Tile, 0.5, 0.5, 1, 1, V(0, 0, 0)), 0, 1e-9);

    // The cull volume follows the tile: the bottom-right quarter of the
    // picture (screen y down) is right of and below the target.
    Planes := Cam.GetFrustumPlanesForAspect(0.75, V(0, 0, 0));
    P := V(2, -1.5, 0);
    Check('tile planes keep a point in the tile', Inside(P), True);
    P := V(-2, 1.5, 0);
    Check('tile planes cull a point in another tile', Inside(P), False);

    Rev := Cam.Revision;
    Cam.ClearCaptureWindow;
    Check('ClearCaptureWindow bumps Revision', Cam.Revision > Rev, True);
    Check('CaptureWindowOn after clear', Cam.CaptureWindowOn, False);
    CheckNum('cleared camera draws as before',
             MatrixDiff(Cam.GetViewProjectionMatrixForAspect(2.0), Full), 0, 1e-12);
    Rev := Cam.Revision;
    Cam.ClearCaptureWindow;
    Check('clearing twice changes nothing', Cam.Revision = Rev, True);

    Cam.SetCaptureWindow(0, 0, 0, 1, 1);
    Check('zero aspect is refused', Cam.CaptureWindowOn, False);
    Cam.SetCaptureWindow(1, 0.5, 0, 0.5, 1);
    Check('empty window is refused', Cam.CaptureWindowOn, False);
  finally
    Cam.Free;
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------
procedure TestOrthographicScale;
var
  Cam : TvgCamera;
  VP  : TpvMatrix4x4D;
  N   : TpvVector3D;
begin
  Writeln('--- TvgCamera.SetOrthographicScale ---');
  Cam := TvgCamera.Create;
  try
    Cam.InitializeFromParameters(V(0, 0, 50), V(0, 0, 0), V(0, 1, 0), 45, 1, 200, 1.0);
    // 200 x 100 mm on paper, metres at 1:50 = 20 mm a unit: 10 x 5 units.
    Cam.SetOrthographicScale(200, 100, vgMmPerModelUnit(muMetre, 50));
    Check('projection is orthographic', Cam.ProjectionType = ptOrthographic, True);
    CheckNum('height in model units', Cam.OrthTop - Cam.OrthBottom, 5, 1e-12);
    CheckNum('width in model units', Cam.OrthRight - Cam.OrthLeft, 10, 1e-12);
    CheckNum('near plane kept', Cam.NearPlane, 1, 1e-12);
    CheckNum('far plane kept', Cam.FarPlane, 200, 1e-12);

    VP := Cam.GetViewProjectionMatrixForAspect(2.0);
    N := ToNDC(VP, V(5, 2.5, 0));
    CheckNum('5 units right is the right edge', N.x, 1, 1e-12);
    CheckNum('2.5 units up is the top edge (Vulkan y down)', N.y, -1, 1e-12);

    Cam.SetOrthographicScale(200, 100, 0);
    CheckNum('zero scale is refused', Cam.OrthTop - Cam.OrthBottom, 5, 1e-12);
  finally
    Cam.Free;
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------
procedure TestUnitsAndScales;
begin
  Writeln('--- units, scales and dpi ---');
  CheckNum('mm', vgModelUnitToMm(muMillimetre), 1, 0);
  CheckNum('cm', vgModelUnitToMm(muCentimetre), 10, 0);
  CheckNum('m', vgModelUnitToMm(muMetre), 1000, 0);
  CheckNum('inch', vgModelUnitToMm(muInch), 25.4, 1e-12);
  CheckNum('foot', vgModelUnitToMm(muFoot), 304.8, 1e-12);
  CheckNum('metres at 1:50', vgMmPerModelUnit(muMetre, 50), 20, 1e-12);
  CheckNum('mm at 2:1', vgMmPerModelUnit(muMillimetre, 0.5), 2, 1e-12);

  // 20 x 10 m into 400 x 200 mm needs exactly 1:50
  CheckNum('exact fit stays at 1:50', vgFitStandardScale(20, 10, muMetre, 400, 200), 50, 1e-9);
  CheckNum('a little more goes to 1:100', vgFitStandardScale(20.4, 10, muMetre, 400, 200), 100, 1e-9);
  CheckNum('needs 1:22 gives 1:25', vgFitStandardScale(22, 1, muMetre, 1000, 1000), 25, 1e-9);
  CheckNum('needs 1:2.2 gives 1:5 (no 1:2.5)', vgFitStandardScale(2200, 1, muMillimetre, 1000, 1000), 5, 1e-9);
  CheckNum('needs 1:300 gives 1:500', vgFitStandardScale(300, 1, muMetre, 1000, 1000), 500, 1e-9);
  CheckNum('height binds', vgFitStandardScale(1, 30, muMetre, 1000, 100), 500, 1e-9);
  CheckNum('small part enlarges to 2:1', vgFitStandardScale(30, 10, muMillimetre, 80, 80), 0.5, 1e-12);
  CheckNum('empty model is 1:1', vgFitStandardScale(0, 0, muMetre, 100, 100), 1, 0);
  CheckNum('empty viewport is 1:1', vgFitStandardScale(10, 10, muMetre, 0, 100), 1, 0);

  CheckStr('scale text 1:50', vgScaleText(50), '1:50');
  CheckStr('scale text 1:1', vgScaleText(1), '1:1');
  CheckStr('scale text 2:1', vgScaleText(0.5), '2:1');
  CheckStr('scale text 1:1250', vgScaleText(1250), '1:1250');

  CheckInt('one inch at 300 dpi', vgPixelsForMm(25.4, 300), 300);
  CheckInt('A4 width at 300 dpi', vgPixelsForMm(210, 300), 2480);
  CheckInt('A1 width at 300 dpi', vgPixelsForMm(841, 300), 9933);
  CheckInt('never below one pixel', vgPixelsForMm(0, 300), 1);
  Writeln;
end;

// ---------------------------------------------------------------------------
procedure TestTiles;
var
  L          : TvgTileLayout;
  X, Y, W, H : Integer;
  A, T, R, B : Double;
  Col, Row   : Integer;
  Area       : Int64;
  Edge       : Double;
begin
  Writeln('--- tile layout ---');
  L := vgTileLayout(2500, 1000, 1024, 768);
  CheckInt('columns', L.Columns, 3);
  CheckInt('rows', L.Rows, 2);
  CheckInt('tile count', L.TileCount, 6);

  L.TileRect(2, 1, X, Y, W, H);
  CheckInt('last tile x', X, 2048);
  CheckInt('last tile y', Y, 768);
  CheckInt('last tile width clipped', W, 452);
  CheckInt('last tile height clipped', H, 232);

  vgTileWindow(L, 2, 1, A, T, R, B);
  CheckNum('last window left', A, 2048 / 2500, 1e-12);
  CheckNum('last window top', T, 768 / 1000, 1e-12);
  CheckNum('last window right overhangs', R, 3072 / 2500, 1e-12);
  CheckNum('last window bottom overhangs', B, 1536 / 1000, 1e-12);

  // The tiles cover the picture exactly once.
  Area := 0;
  for Row := 0 to L.Rows - 1 do
    for Col := 0 to L.Columns - 1 do
    begin
      L.TileRect(Col, Row, X, Y, W, H);
      Inc(Area, Int64(W) * H);
    end;
  CheckInt('tiles cover the picture', Area, 2500 * 1000);

  // Neighbouring windows share their edge, so tiles meet without a seam.
  vgTileWindow(L, 0, 0, A, T, R, B);
  Edge := R;
  vgTileWindow(L, 1, 0, A, T, R, B);
  CheckNum('neighbouring windows share an edge', A, Edge, 0);
  Writeln;
end;

// ---------------------------------------------------------------------------
function BE32(const aB: TBytes; aAt: Integer): Cardinal;
begin
  Result := (Cardinal(aB[aAt]) shl 24) or (Cardinal(aB[aAt + 1]) shl 16) or
            (Cardinal(aB[aAt + 2]) shl 8) or Cardinal(aB[aAt + 3]);
end;

procedure TestPNG;
const
  W = 3;
  H = 2;
var
  MS       : TMemoryStream;
  Writer   : TvgPNGWriter;
  Pixels   : TBytes;
  Data     : TBytes;
  IDATLen  : Integer;
  Packed_  : TBytes;
  Raw      : TBytes;
  InS, Out_: TMemoryStream;
  I, R     : Integer;
  Same     : Boolean;
begin
  Writeln('--- PNG writer ---');
  SetLength(Pixels, W * H * 4);
  for I := 0 to Length(Pixels) - 1 do
    Pixels[I] := Byte(I * 7 + 3);

  MS := TMemoryStream.Create;
  try
    Writer := TvgPNGWriter.Create(MS, W, H);
    try
      Writer.AddRows(Copy(Pixels, 0, W * 4), 1);        // in two calls
      Writer.AddRows(Copy(Pixels, W * 4, W * 4), 1);
      CheckInt('rows done', Writer.RowsDone, H);
      Writer.Finish;
    finally
      Writer.Free;
    end;

    SetLength(Data, MS.Size);
    Move(MS.Memory^, Data[0], MS.Size);
  finally
    MS.Free;
  end;

  Check('signature', (Data[0] = $89) and (Data[1] = Ord('P')) and (Data[2] = Ord('N')) and
                     (Data[3] = Ord('G')) and (Data[6] = $1A) and (Data[7] = $0A), True);
  CheckInt('IHDR length', BE32(Data, 8), 13);
  Check('IHDR type', (Chr(Data[12]) + Chr(Data[13]) + Chr(Data[14]) + Chr(Data[15])) = 'IHDR', True);
  CheckInt('width', BE32(Data, 16), W);
  CheckInt('height', BE32(Data, 20), H);
  CheckInt('8 bits, RGBA', Data[24] * 256 + Data[25], 8 * 256 + 6);
  // CRC of IHDR for 3 x 2 RGBA8 - any CRC slip shows here.
  CheckInt('IHDR CRC', BE32(Data, 29), $9D74661A);

  IDATLen := BE32(Data, 33);
  Check('IDAT type', (Chr(Data[37]) + Chr(Data[38]) + Chr(Data[39]) + Chr(Data[40])) = 'IDAT', True);
  // IEND: zero length, its type and its fixed CRC AE 42 60 82.
  I := Length(Data) - 12;
  CheckInt('IEND length', BE32(Data, I), 0);
  Check('IEND type', (Chr(Data[I + 4]) + Chr(Data[I + 5]) + Chr(Data[I + 6]) + Chr(Data[I + 7])) = 'IEND', True);
  CheckInt('IEND CRC', BE32(Data, I + 8), $AE426082);
  CheckInt('file is exactly the chunks', Length(Data), 8 + 25 + (12 + IDATLen) + 12);

  // The image data inflates to a filter byte and the RGBA of each row.
  Packed_ := Copy(Data, 41, IDATLen);
  InS  := TMemoryStream.Create;
  Out_ := TMemoryStream.Create;
  try
    InS.WriteBuffer(Packed_[0], Length(Packed_));
    InS.Position := 0;
    ZDecompressStream(InS, Out_);
    SetLength(Raw, Out_.Size);
    Move(Out_.Memory^, Raw[0], Out_.Size);
  finally
    InS.Free;
    Out_.Free;
  end;
  CheckInt('inflated size', Length(Raw), H * (1 + W * 4));
  Same := Length(Raw) = H * (1 + W * 4);
  if Same then
    for R := 0 to H - 1 do
    begin
      if Raw[R * (1 + W * 4)] <> 0 then Same := False;
      for I := 0 to W * 4 - 1 do
        if Raw[R * (1 + W * 4) + 1 + I] <> Pixels[R * W * 4 + I] then Same := False;
    end;
  Check('rows round trip', Same, True);
  Writeln;
end;

// ---------------------------------------------------------------------------
procedure TestPixelsToRGBA;
var
  Src, Dst : array[0..7] of Byte;
  P        : Cardinal;
begin
  Writeln('--- vgPixelsToRGBA ---');
  Src[0] := 10; Src[1] := 20; Src[2] := 30; Src[3] := 0;
  Src[4] := 40; Src[5] := 50; Src[6] := 60; Src[7] := 7;
  Check('BGRA converts', vgPixelsToRGBA(pkB8G8R8A8, @Src[0], @Dst[0], 2), True);
  Check('BGRA swaps red and blue', (Dst[0] = 30) and (Dst[1] = 20) and (Dst[2] = 10) and
                                   (Dst[4] = 60) and (Dst[6] = 40), True);
  Check('alpha is opaque', (Dst[3] = 255) and (Dst[7] = 255), True);

  Check('RGBA converts', vgPixelsToRGBA(pkR8G8B8A8, @Src[0], @Dst[0], 2), True);
  Check('RGBA keeps order', (Dst[0] = 10) and (Dst[2] = 30) and (Dst[4] = 40), True);

  // R = 1023, G = 0, B = 512, R in the low bits
  P := 1023 or (0 shl 10) or (512 shl 20) or (Cardinal(3) shl 30);
  Move(P, Src[0], 4);
  Check('A2B10G10R10 converts', vgPixelsToRGBA(pkA2B10G10R10, @Src[0], @Dst[0], 1), True);
  Check('A2B10G10R10 channels', (Dst[0] = 255) and (Dst[1] = 0) and (Dst[2] = 128) and (Dst[3] = 255), True);
  Check('A2R10G10B10 converts', vgPixelsToRGBA(pkA2R10G10B10, @Src[0], @Dst[0], 1), True);
  Check('A2R10G10B10 channels', (Dst[0] = 128) and (Dst[1] = 0) and (Dst[2] = 255), True);

  Check('a one-channel format is refused', vgPixelsToRGBA(pkR8, @Src[0], @Dst[0], 1), False);
  Writeln;
end;

begin
  try
    TestProjectionWindow;
    TestCameraCaptureWindow;
    TestOrthographicScale;
    TestUnitsAndScales;
    TestTiles;
    TestPNG;
    TestPixelsToRGBA;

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
