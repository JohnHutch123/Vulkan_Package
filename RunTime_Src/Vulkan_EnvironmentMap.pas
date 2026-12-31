unit Vulkan_EnvironmentMap;

{ Image-based lighting: the light around a scene, made ready for a
  physically based shader (Environment.glsl).  Public Vulkan Package, zlib
  licence.

  An environment starts as a panorama: an equirectangular image of the
  light arriving from every direction, in linear HDR values (1 = the
  brightness the scene lights give a white surface).  It is read from a
  Radiance .hdr file (vgReadRadianceHDR), the usual HDRI format, or made
  here as a photographic studio (vgStudioPanorama).

  vgBuildEnvironment turns it into what the shader samples:

    a cube map with one mip level per roughness: level 0 the environment
    itself, each smaller one blurred by the GGX lobe of a rougher surface
    (importance sampled, reading a blurred copy of the panorama to keep it
    free of sparkles), so a shader looks up roughness * (MipCount - 1);

    nine spherical-harmonic coefficients for the diffuse light (the
    environment's irradiance over pi, so a white matte surface under an
    environment of 1 everywhere reads 1), as the shader evaluates them:
      k0 + k1 y + k2 z + k3 x + k4 xy + k5 yz + k6 (3z^2 - 1) + k7 xz
         + k8 (x^2 - y^2)
    with x, y, z the world normal.

  Both are in world axes: the panorama's up is the world's up (Y, or Z for
  aZUp), turned about it by aRotation degrees.  The cube's faces are
  Vulkan's (+X -X +Y -Y +Z -Z), stored face after face, each with its mip
  levels largest first, as RGBA 16-bit floats - ready for a cube image.

  No Vulkan here: it also builds with Free Pascal
    fpc -Mdelphi Vulkan_EnvironmentMap.pas }

interface

uses
{$IFDEF FPC}
  SysUtils, Classes, Math;
{$ELSE}
  System.SysUtils, System.Classes, System.Math;
{$ENDIF}

type
  EvgEnvironmentError = class(Exception);

  TvgEnvVec3 = record
    X, Y, Z: Double;
  end;

  { An equirectangular panorama, RGB singles row by row from the top: the
    zenith along the top edge, the nadir along the bottom, the middle
    column looking along -Z (with +Y up). }
  TvgEnvPanorama = record
    Width, Height: Integer;
    Pixels: TArray<Single>;    // Width * Height * 3
    function IsEmpty: Boolean;
    // The average light over the sphere (each texel weighted by its solid angle).
    function Average: TvgEnvVec3;
  end;

  TvgEnvironmentData = record
    FaceSize : Integer;             // level 0's width and height
    MipCount : Integer;             // roughness 0 .. 1 over these levels
    Cube     : TBytes;              // RGBA16F, face after face, levels largest first
    SH       : array[0..8] of TvgEnvVec3;   // the diffuse polynomial's k0..k8
    function IsEmpty: Boolean;
    // The diffuse light for world normal aN (unit length), as the shader works it out.
    function Diffuse(const aN: TvgEnvVec3): TvgEnvVec3;
    // One texel of the cube, decoded (for tests and tools).
    function Texel(aFace, aLevel, aX, aY: Integer): TvgEnvVec3;
  end;

function vgEnvVec3(aX, aY, aZ: Double): TvgEnvVec3;

{ Reads a Radiance RGBE (.hdr) image: flat or run-length encoded scanlines,
  in the usual -Y +X orientation.  Raises EvgEnvironmentError on anything
  else. }
function vgReadRadianceHDR(aStream: TStream): TvgEnvPanorama; overload;
function vgReadRadianceHDR(const aFileName: string): TvgEnvPanorama; overload;

{ A panorama aWidth by aWidth/2 from RGB bytes (an LDR picture, sRGB
  coded), times aIntensity. }
function vgPanoramaFromRGB8(aWidth, aHeight: Integer; const aRGB: TBytes;
  aIntensity: Single = 1): TvgEnvPanorama;

{ A photographic studio, aWidth by aWidth/2: a softly lit backdrop over a
  darker floor, with a large key softbox up front left, a fill to the
  right, a rim strip behind and a long one overhead. }
function vgStudioPanorama(aWidth: Integer = 512): TvgEnvPanorama;

{ Halves aPano (box filter) until it is no wider than aMaxWidth. }
function vgShrinkPanorama(const aPano: TvgEnvPanorama; aMaxWidth: Integer): TvgEnvPanorama;

{ The cube map and diffuse coefficients for aPano; see the unit comment.
  aFaceSize a power of two; aMipCount at most log2(aFaceSize) + 1;
  aSamples per texel for the blurred levels; aIntensity scales it all. }
function vgBuildEnvironment(const aPano: TvgEnvPanorama; aFaceSize: Integer = 128;
  aMipCount: Integer = 6; aZUp: Boolean = False; aRotation: Double = 0;
  aIntensity: Double = 1; aSamples: Integer = 96): TvgEnvironmentData;

{ The panorama itself as a cube, for showing it behind a scene (the sky's
  skmEnvironment, Vulkan_SkyBox): level 0 aFaceSize across, each texel the
  panorama averaged over what it covers, and every smaller level down to
  1 x 1 the same at its own size, for a view that takes in more of the
  sky than the screen has pixels for.  No diffuse coefficients.  In the
  axes vgBuildEnvironment uses with aZUp False and aRotation 0, so the
  shader turns world directions into it the same way
  (vgEnvironmentWorldToMap).  aFaceSize is rounded up to a power of two;
  the light is as it is in the panorama (no intensity). }
function vgBuildBackgroundCube(const aPano: TvgEnvPanorama; aFaceSize: Integer): TvgEnvironmentData;

type
  TvgEnvForBody     = procedure(aIndex: Integer; aData: Pointer);
  TvgEnvParallelFor = procedure(aCount: Integer; aBody: TvgEnvForBody; aData: Pointer);

var
  { Runs aBody(I, aData) for I = 0 .. aCount - 1, in any order and on
    several threads if it can - vgBuildBackgroundCube's rows.  nil (as
    here): one after another.  Vulkan_SkyBox sets it to TParallel.For. }
  vgEnvParallelFor : TvgEnvParallelFor = nil;

{ The face size that shows a panorama aPanoWidth wide at about its own
  detail - a quarter of its width, rounded up to a power of two - no
  larger than aMaxFaceSize and no smaller than 16. }
function vgBackgroundFaceSize(aPanoWidth, aMaxFaceSize: Integer): Integer;

type
  TvgEnvMatrix3 = array[0..2] of TvgEnvVec3;   // rows

{ The turn from world directions into a map built with aZUp False and
  aRotation 0 - the same as building with aZUp and aRotation - so a shader
  can turn the environment, or follow the axis convention, without a
  rebuild: map = M * world, row by row. }
function vgEnvironmentWorldToMap(aZUp: Boolean; aRotation: Double): TvgEnvMatrix3;

{ The world direction through texel centre (aU, aV) in 0..1 of cube face
  aFace (0 +X, 1 -X, 2 +Y, 3 -Y, 4 +Z, 5 -Z), as Vulkan samples it. }
function vgCubeFaceDirection(aFace: Integer; aU, aV: Double): TvgEnvVec3;

// IEEE half floats.
function vgSingleToHalf(aValue: Single): Word;
function vgHalfToSingle(aValue: Word): Single;

implementation

const
  cPi = 3.14159265358979323846;

function vgEnvVec3(aX, aY, aZ: Double): TvgEnvVec3;
begin
  Result.X := aX; Result.Y := aY; Result.Z := aZ;
end;

function Normalize(const V: TvgEnvVec3): TvgEnvVec3;
var L: Double;
begin
  L := Sqrt(V.X * V.X + V.Y * V.Y + V.Z * V.Z);
  if L > 0 then Result := vgEnvVec3(V.X / L, V.Y / L, V.Z / L)
  else Result := vgEnvVec3(0, 1, 0);
end;

function Cross(const A, B: TvgEnvVec3): TvgEnvVec3;
begin
  Result := vgEnvVec3(A.Y * B.Z - A.Z * B.Y, A.Z * B.X - A.X * B.Z, A.X * B.Y - A.Y * B.X);
end;

function Dot(const A, B: TvgEnvVec3): Double;
begin
  Result := A.X * B.X + A.Y * B.Y + A.Z * B.Z;
end;

{ half floats }

function vgSingleToHalf(aValue: Single): Word;
var
  Bits: Cardinal;
  Sign, Mant: Cardinal;
  Exp: Integer;
begin
  Move(aValue, Bits, 4);
  Sign := (Bits shr 16) and $8000;
  Exp  := Integer((Bits shr 23) and $FF) - 127 + 15;
  Mant := Bits and $7FFFFF;
  if ((Bits shr 23) and $FF) = $FF then                   // Inf / NaN
  begin
    if Mant <> 0 then Exit(Sign or $7E00);
    Exit(Sign or $7C00);
  end;
  if Exp >= 31 then Exit(Sign or $7BFF);                  // too big: the largest half
  if Exp <= 0 then
  begin
    if Exp < -10 then Exit(Sign);                         // too small: zero
    Mant := (Mant or $800000) shr Cardinal(1 - Exp);
    if (Mant and $1000) <> 0 then Inc(Mant, $2000);       // round
    Exit(Sign or (Mant shr 13));
  end;
  if (Mant and $1000) <> 0 then
  begin
    Inc(Mant, $2000);
    if (Mant and $800000) <> 0 then begin Mant := 0; Inc(Exp); end;
    if Exp >= 31 then Exit(Sign or $7BFF);
  end;
  Result := Sign or (Cardinal(Exp) shl 10) or (Mant shr 13);
end;

function vgHalfToSingle(aValue: Word): Single;
var
  Sign, Exp, Mant, Bits: Cardinal;
begin
  Sign := (Cardinal(aValue) and $8000) shl 16;
  Exp  := (aValue shr 10) and $1F;
  Mant := aValue and $3FF;
  if Exp = 0 then
  begin
    if Mant = 0 then Bits := Sign
    else
    begin
      Result := Mant / 1024.0 / 16384.0;
      if Sign <> 0 then Result := -Result;
      Exit;
    end;
  end
  else if Exp = 31 then Bits := Sign or $7F800000 or (Mant shl 13)
  else Bits := Sign or ((Exp + 112) shl 23) or (Mant shl 13);
  Move(Bits, Result, 4);
end;

{ TvgEnvPanorama }

function TvgEnvPanorama.IsEmpty: Boolean;
begin
  Result := (Width <= 0) or (Height <= 0) or (Length(Pixels) < Width * Height * 3);
end;

function TvgEnvPanorama.Average: TvgEnvVec3;
var X, Y, I: Integer; W, Sum, Theta: Double;
begin
  Result := vgEnvVec3(0, 0, 0);
  if IsEmpty then Exit;
  Sum := 0;
  for Y := 0 to Height - 1 do
  begin
    Theta := (Y + 0.5) / Height * cPi;
    W := Sin(Theta);
    for X := 0 to Width - 1 do
    begin
      I := (Y * Width + X) * 3;
      Result.X := Result.X + Pixels[I] * W;
      Result.Y := Result.Y + Pixels[I + 1] * W;
      Result.Z := Result.Z + Pixels[I + 2] * W;
    end;
    Sum := Sum + W * Width;
  end;
  if Sum > 0 then Result := vgEnvVec3(Result.X / Sum, Result.Y / Sum, Result.Z / Sum);
end;

{ TvgEnvironmentData }

function TvgEnvironmentData.IsEmpty: Boolean;
begin
  Result := (FaceSize <= 0) or (MipCount <= 0) or (Length(Cube) = 0);
end;

function TvgEnvironmentData.Diffuse(const aN: TvgEnvVec3): TvgEnvVec3;
var B: array[0..8] of Double; I: Integer;
begin
  B[0] := 1;
  B[1] := aN.Y; B[2] := aN.Z; B[3] := aN.X;
  B[4] := aN.X * aN.Y; B[5] := aN.Y * aN.Z; B[6] := 3 * aN.Z * aN.Z - 1;
  B[7] := aN.X * aN.Z; B[8] := aN.X * aN.X - aN.Y * aN.Y;
  Result := vgEnvVec3(0, 0, 0);
  for I := 0 to 8 do
  begin
    Result.X := Result.X + SH[I].X * B[I];
    Result.Y := Result.Y + SH[I].Y * B[I];
    Result.Z := Result.Z + SH[I].Z * B[I];
  end;
  Result := vgEnvVec3(Max(Result.X, 0.0), Max(Result.Y, 0.0), Max(Result.Z, 0.0));
end;

function TvgEnvironmentData.Texel(aFace, aLevel, aX, aY: Integer): TvgEnvVec3;
var Offset, L, S, F: Integer; P: PWord;
begin
  Offset := 0;
  for F := 0 to 5 do
    for L := 0 to MipCount - 1 do
    begin
      S := Max(1, FaceSize shr L);
      if (F = aFace) and (L = aLevel) then
      begin
        P := @Cube[Offset + (aY * S + aX) * 8];
        Result.X := vgHalfToSingle(P^); Inc(P);
        Result.Y := vgHalfToSingle(P^); Inc(P);
        Result.Z := vgHalfToSingle(P^);
        Exit;
      end;
      Inc(Offset, S * S * 8);
    end;
  Result := vgEnvVec3(0, 0, 0);
end;

{ reading }

function vgReadRadianceHDR(aStream: TStream): TvgEnvPanorama;
var
  Line: AnsiString;
  C: AnsiChar;
  W, H, X, Y, I, K, Count: Integer;
  Parts: TArray<string>;
  Scan: array of Byte;     // one scanline, RGBE, W * 4
  B: array[0..3] of Byte;
  Run, Val: Byte;
  F: Double;

  function ReadByte: Byte;
  begin
    if aStream.Read(Result, 1) <> 1 then
      raise EvgEnvironmentError.Create('HDR: the file ends early.');
  end;

  function ReadLine: AnsiString;
  begin
    Result := '';
    while aStream.Read(C, 1) = 1 do
    begin
      if C = #10 then Exit;
      if C <> #13 then Result := Result + C;
      if Length(Result) > 4096 then Break;
    end;
  end;

begin
  Result := Default(TvgEnvPanorama);
  Line := ReadLine;
  if Copy(string(Line), 1, 2) <> '#?' then
    raise EvgEnvironmentError.Create('HDR: not a Radiance file (no "#?" signature).');
  // Header lines up to an empty one.
  repeat
    Line := ReadLine;
    if (Pos('FORMAT=', string(Line)) = 1) and (Pos('32-bit_rle_rgbe', string(Line)) = 0) then
      raise EvgEnvironmentError.Create('HDR: only 32-bit_rle_rgbe is read, not ' + string(Line) + '.');
  until (Line = '') or (aStream.Position >= aStream.Size);
  Line := ReadLine;
  Parts := string(Line).Split([' '], TStringSplitOptions.ExcludeEmpty);
  if (Length(Parts) <> 4) or (Parts[0] <> '-Y') or (Parts[2] <> '+X') or
     not TryStrToInt(Parts[1], H) or not TryStrToInt(Parts[3], W) or (W <= 0) or (H <= 0) then
    raise EvgEnvironmentError.Create('HDR: only the -Y H +X W orientation is read, not "' + string(Line) + '".');

  Result.Width := W; Result.Height := H;
  SetLength(Result.Pixels, W * H * 3);
  SetLength(Scan, W * 4);
  for Y := 0 to H - 1 do
  begin
    B[0] := ReadByte; B[1] := ReadByte; B[2] := ReadByte; B[3] := ReadByte;
    if (W >= 8) and (W < 32768) and (B[0] = 2) and (B[1] = 2) and ((B[2] and $80) = 0) then
    begin
      // New run-length encoding: each of R, G, B, E in turn for the line.
      if ((B[2] shl 8) or B[3]) <> W then
        raise EvgEnvironmentError.Create('HDR: a scanline''s length does not match the width.');
      for K := 0 to 3 do
      begin
        X := 0;
        while X < W do
        begin
          Run := ReadByte;
          if Run > 128 then
          begin
            Count := Run - 128;
            if X + Count > W then raise EvgEnvironmentError.Create('HDR: a run passes the end of a scanline.');
            Val := ReadByte;
            for I := 0 to Count - 1 do Scan[(X + I) * 4 + K] := Val;
          end
          else
          begin
            Count := Run;
            if (Count = 0) or (X + Count > W) then raise EvgEnvironmentError.Create('HDR: a bad run in a scanline.');
            for I := 0 to Count - 1 do Scan[(X + I) * 4 + K] := ReadByte;
          end;
          Inc(X, Count);
        end;
      end;
    end
    else
    begin
      // Flat pixels (old RLE not supported beyond its plain form).
      Scan[0] := B[0]; Scan[1] := B[1]; Scan[2] := B[2]; Scan[3] := B[3];
      for X := 1 to W - 1 do
        for K := 0 to 3 do Scan[X * 4 + K] := ReadByte;
    end;
    for X := 0 to W - 1 do
    begin
      I := (Y * W + X) * 3;
      if Scan[X * 4 + 3] = 0 then
      begin
        Result.Pixels[I] := 0; Result.Pixels[I + 1] := 0; Result.Pixels[I + 2] := 0;
      end
      else
      begin
        F := Ldexp(1.0, Integer(Scan[X * 4 + 3]) - (128 + 8));
        Result.Pixels[I]     := (Scan[X * 4]     + 0.5) * F;
        Result.Pixels[I + 1] := (Scan[X * 4 + 1] + 0.5) * F;
        Result.Pixels[I + 2] := (Scan[X * 4 + 2] + 0.5) * F;
      end;
    end;
  end;
end;

function vgReadRadianceHDR(const aFileName: string): TvgEnvPanorama;
var S: TFileStream; M: TMemoryStream;
begin
  S := TFileStream.Create(aFileName, fmOpenRead or fmShareDenyWrite);
  M := TMemoryStream.Create;
  try
    M.CopyFrom(S, 0);
    M.Position := 0;
    Result := vgReadRadianceHDR(M);
  finally
    M.Free;
    S.Free;
  end;
end;

function SRGBToLinear(aValue: Double): Double;
begin
  if aValue <= 0.04045 then Result := aValue / 12.92
  else Result := Power((aValue + 0.055) / 1.055, 2.4);
end;

function vgPanoramaFromRGB8(aWidth, aHeight: Integer; const aRGB: TBytes;
  aIntensity: Single): TvgEnvPanorama;
var I: Integer; LUT: array[0..255] of Single;
begin
  Result := Default(TvgEnvPanorama);
  if (aWidth <= 0) or (aHeight <= 0) or (Length(aRGB) < aWidth * aHeight * 3) then Exit;
  for I := 0 to 255 do LUT[I] := SRGBToLinear(I / 255) * aIntensity;
  Result.Width := aWidth; Result.Height := aHeight;
  SetLength(Result.Pixels, aWidth * aHeight * 3);
  for I := 0 to aWidth * aHeight * 3 - 1 do
    Result.Pixels[I] := LUT[aRGB[I]];
end;

{ geometry }

// Panorama direction through (aU, aV) in 0..1.
function PanoDirection(aU, aV: Double): TvgEnvVec3;
var Phi, Theta: Double;
begin
  Phi := (aU - 0.5) * 2 * cPi;
  Theta := aV * cPi;
  Result := vgEnvVec3(Sin(Theta) * Sin(Phi), Cos(Theta), -Sin(Theta) * Cos(Phi));
end;

procedure PanoUV(const D: TvgEnvVec3; out aU, aV: Double);
begin
  aU := 0.5 + ArcTan2(D.X, -D.Z) / (2 * cPi);
  aV := ArcCos(EnsureRange(D.Y, -1.0, 1.0)) / cPi;
end;

function vgCubeFaceDirection(aFace: Integer; aU, aV: Double): TvgEnvVec3;
var S, T: Double;
begin
  S := 2 * aU - 1;
  T := 2 * aV - 1;
  case aFace of
    0: Result := vgEnvVec3( 1, -T, -S);
    1: Result := vgEnvVec3(-1, -T,  S);
    2: Result := vgEnvVec3( S,  1,  T);
    3: Result := vgEnvVec3( S, -1, -T);
    4: Result := vgEnvVec3( S, -T,  1);
  else
    Result := vgEnvVec3(-S, -T, -1);
  end;
  Result := Normalize(Result);
end;

type
  // World <-> panorama axes: up, then the turn about it.
  TAxes = record
    ZUp: Boolean;
    C, S: Double;
    function ToPano(const W: TvgEnvVec3): TvgEnvVec3;
    function ToWorld(const P: TvgEnvVec3): TvgEnvVec3;
  end;

function TAxes.ToPano(const W: TvgEnvVec3): TvgEnvVec3;
var P: TvgEnvVec3;
begin
  if ZUp then P := vgEnvVec3(W.X, W.Z, -W.Y) else P := W;
  Result := vgEnvVec3(C * P.X - S * P.Z, P.Y, S * P.X + C * P.Z);
end;

function TAxes.ToWorld(const P: TvgEnvVec3): TvgEnvVec3;
var Q: TvgEnvVec3;
begin
  Q := vgEnvVec3(C * P.X + S * P.Z, P.Y, -S * P.X + C * P.Z);
  if ZUp then Result := vgEnvVec3(Q.X, -Q.Z, Q.Y) else Result := Q;
end;

{ panorama levels }

function vgShrinkPanorama(const aPano: TvgEnvPanorama; aMaxWidth: Integer): TvgEnvPanorama;
var
  Src: TvgEnvPanorama;
  X, Y, W, H, K, I0, I1, I2, I3, O: Integer;
begin
  Result := aPano;
  while (Result.Width > aMaxWidth) and (Result.Width >= 2) and (Result.Height >= 2) do
  begin
    Src := Result;
    W := Src.Width div 2; H := Src.Height div 2;
    Result.Width := W; Result.Height := H;
    Result.Pixels := nil;
    SetLength(Result.Pixels, W * H * 3);
    for Y := 0 to H - 1 do
      for X := 0 to W - 1 do
      begin
        I0 := ((Y * 2) * Src.Width + X * 2) * 3;
        I1 := I0 + 3;
        I2 := I0 + Src.Width * 3;
        I3 := I2 + 3;
        O := (Y * W + X) * 3;
        for K := 0 to 2 do
          Result.Pixels[O + K] := 0.25 * (Src.Pixels[I0 + K] + Src.Pixels[I1 + K] +
                                          Src.Pixels[I2 + K] + Src.Pixels[I3 + K]);
      end;
  end;
end;

type
  TPyramid = record
    Levels: array of TvgEnvPanorama;
    TexelSolidAngle: Double;     // level 0's, on average
    function Bilinear(aLevel: Integer; aU, aV: Double): TvgEnvVec3;
    function Sample(const D: TvgEnvVec3; aLod: Double): TvgEnvVec3;
  end;

function TPyramid.Bilinear(aLevel: Integer; aU, aV: Double): TvgEnvVec3;
var
  P: ^TvgEnvPanorama;
  FX, FY, TX, TY: Double;
  X0, Y0, X1, Y1, I00, I10, I01, I11: Integer;
  W00, W10, W01, W11: Double;
begin
  P := @Levels[aLevel];
  FX := aU * P^.Width - 0.5;
  FY := aV * P^.Height - 0.5;
  X0 := Floor(FX); Y0 := Floor(FY);
  TX := FX - X0; TY := FY - Y0;
  X1 := X0 + 1; Y1 := Y0 + 1;
  // Wrap around in longitude, clamp at the poles.
  X0 := ((X0 mod P^.Width) + P^.Width) mod P^.Width;
  X1 := ((X1 mod P^.Width) + P^.Width) mod P^.Width;
  Y0 := EnsureRange(Y0, 0, P^.Height - 1);
  Y1 := EnsureRange(Y1, 0, P^.Height - 1);
  I00 := (Y0 * P^.Width + X0) * 3; I10 := (Y0 * P^.Width + X1) * 3;
  I01 := (Y1 * P^.Width + X0) * 3; I11 := (Y1 * P^.Width + X1) * 3;
  W00 := (1 - TX) * (1 - TY); W10 := TX * (1 - TY); W01 := (1 - TX) * TY; W11 := TX * TY;
  Result.X := P^.Pixels[I00] * W00 + P^.Pixels[I10] * W10 + P^.Pixels[I01] * W01 + P^.Pixels[I11] * W11;
  Result.Y := P^.Pixels[I00 + 1] * W00 + P^.Pixels[I10 + 1] * W10 + P^.Pixels[I01 + 1] * W01 + P^.Pixels[I11 + 1] * W11;
  Result.Z := P^.Pixels[I00 + 2] * W00 + P^.Pixels[I10 + 2] * W10 + P^.Pixels[I01 + 2] * W01 + P^.Pixels[I11 + 2] * W11;
end;

function TPyramid.Sample(const D: TvgEnvVec3; aLod: Double): TvgEnvVec3;
var U, V, T: Double; L0: Integer; A, B: TvgEnvVec3;
begin
  PanoUV(D, U, V);
  aLod := EnsureRange(aLod, 0.0, 1.0 * High(Levels));
  L0 := Floor(aLod);
  T := aLod - L0;
  A := Bilinear(L0, U, V);
  if (T <= 0) or (L0 >= High(Levels)) then Exit(A);
  B := Bilinear(L0 + 1, U, V);
  Result := vgEnvVec3(A.X + (B.X - A.X) * T, A.Y + (B.Y - A.Y) * T, A.Z + (B.Z - A.Z) * T);
end;

function BuildPyramid(const aPano: TvgEnvPanorama): TPyramid;
var N: Integer;
begin
  Result := Default(TPyramid);
  N := 0;
  SetLength(Result.Levels, 1);
  Result.Levels[0] := aPano;
  while (Result.Levels[N].Width >= 4) and (Result.Levels[N].Height >= 2) do
  begin
    SetLength(Result.Levels, N + 2);
    Result.Levels[N + 1] := vgShrinkPanorama(Result.Levels[N], Result.Levels[N].Width div 2);
    Inc(N);
  end;
  Result.TexelSolidAngle := 4 * cPi / (aPano.Width * aPano.Height);
end;

{ the studio }

function SmoothStep(E0, E1, X: Double): Double;
var T: Double;
begin
  T := EnsureRange((X - E0) / (E1 - E0), 0.0, 1.0);
  Result := T * T * (3 - 2 * T);
end;

// A soft-edged rectangle seen from the centre: centre direction (aYaw,
// aPitch) in degrees, half sizes in degrees, brightness.
function Softbox(const D: TvgEnvVec3; aYaw, aPitch, aHalfW, aHalfH: Double): Double;
var
  Yaw, Pitch, Dy, Dp: Double;
begin
  Yaw := RadToDeg(ArcTan2(D.X, -D.Z));
  Pitch := RadToDeg(ArcSin(EnsureRange(D.Y, -1.0, 1.0)));
  Dy := Abs(Yaw - aYaw);
  if Dy > 180 then Dy := 360 - Dy;
  Dp := Abs(Pitch - aPitch);
  Result := (1 - SmoothStep(aHalfW * 0.8, aHalfW * 1.2, Dy)) *
            (1 - SmoothStep(aHalfH * 0.8, aHalfH * 1.2, Dp));
end;

function vgStudioPanorama(aWidth: Integer): TvgEnvPanorama;
var
  X, Y, I, H: Integer;
  D: TvgEnvVec3;
  Up, Back, Box, R, G, B: Double;
begin
  Result := Default(TvgEnvPanorama);
  if aWidth < 16 then aWidth := 16;
  H := aWidth div 2;
  Result.Width := aWidth; Result.Height := H;
  SetLength(Result.Pixels, aWidth * H * 3);
  for Y := 0 to H - 1 do
    for X := 0 to aWidth - 1 do
    begin
      D := PanoDirection((X + 0.5) / aWidth, (Y + 0.5) / H);
      Up := D.Y;
      // The backdrop: lighter overhead, a soft sweep into a darker floor.
      Back := 0.30 + 0.25 * SmoothStep(-0.05, 0.9, Up);
      Back := Back * (0.25 + 0.75 * SmoothStep(-0.35, 0.05, Up));
      R := Back * 1.00; G := Back * 0.98; B := Back * 0.95;
      // Softboxes (neutral white): key, fill, rim, overhead strip.
      Box := 7.0 * Softbox(D, -40, 25, 28, 20) +
             2.5 * Softbox(D,  60, 15, 22, 18) +
             4.0 * Softbox(D, 170, 20,  8, 25) +
             3.0 * Softbox(D,   0, 75, 60,  6);
      I := (Y * aWidth + X) * 3;
      Result.Pixels[I]     := R + Box;
      Result.Pixels[I + 1] := G + Box;
      Result.Pixels[I + 2] := B + Box;
    end;
end;

function vgEnvironmentWorldToMap(aZUp: Boolean; aRotation: Double): TvgEnvMatrix3;
var Axes: TAxes; C0, C1, C2: TvgEnvVec3;
begin
  Axes.ZUp := aZUp;
  Axes.C := Cos(DegToRad(aRotation));
  Axes.S := Sin(DegToRad(aRotation));
  C0 := Axes.ToPano(vgEnvVec3(1, 0, 0));
  C1 := Axes.ToPano(vgEnvVec3(0, 1, 0));
  C2 := Axes.ToPano(vgEnvVec3(0, 0, 1));
  Result[0] := vgEnvVec3(C0.X, C1.X, C2.X);
  Result[1] := vgEnvVec3(C0.Y, C1.Y, C2.Y);
  Result[2] := vgEnvVec3(C0.Z, C1.Z, C2.Z);
end;

{ building }

function RadicalInverse(aBits: Cardinal): Double;
begin
  aBits := (aBits shl 16) or (aBits shr 16);
  aBits := ((aBits and $55555555) shl 1) or ((aBits and $AAAAAAAA) shr 1);
  aBits := ((aBits and $33333333) shl 2) or ((aBits and $CCCCCCCC) shr 2);
  aBits := ((aBits and $0F0F0F0F) shl 4) or ((aBits and $F0F0F0F0) shr 4);
  aBits := ((aBits and $00FF00FF) shl 8) or ((aBits and $FF00FF00) shr 8);
  Result := aBits * 2.3283064365386963e-10;
end;

procedure PutHalf4(var aCube: TBytes; aOffset: Integer; const C: TvgEnvVec3);
var P: PWord;
begin
  P := @aCube[aOffset];
  P^ := vgSingleToHalf(C.X); Inc(P);
  P^ := vgSingleToHalf(C.Y); Inc(P);
  P^ := vgSingleToHalf(C.Z); Inc(P);
  P^ := vgSingleToHalf(1.0);
end;

function vgBuildEnvironment(const aPano: TvgEnvPanorama; aFaceSize: Integer;
  aMipCount: Integer; aZUp: Boolean; aRotation: Double; aIntensity: Double;
  aSamples: Integer): TvgEnvironmentData;
var
  Pano: TvgEnvPanorama;
  Pyr: TPyramid;
  Axes: TAxes;
  Face, Level, S, X, Y, K, Offset, Total, MaxLevels: Integer;
  Rough, A, A2, Xi1, Xi2, Phi, CosT, SinT, NdotL, D, Pdf, SaSample, Lod,
  WSum, CubeTexelSA: Double;
  N, Tn, Bn, Hv, L, C, Acc, Up: TvgEnvVec3;
  // The sample directions for one level, in tangent space, and their lod.
  TanH: array of TvgEnvVec3;
  TanLod: array of Double;
  // SH
  SHLevel: Integer;
  P: TvgEnvPanorama;
  Bk: array[0..8] of Double;
  W0: Double;
  Dir, Lw: TvgEnvVec3;
  Ix: Integer;
const
  // Real SH basis constants and the cosine lobe's A_l / pi.
  cY: array[0..8] of Double = (0.282095, 0.488603, 0.488603, 0.488603,
                               1.092548, 1.092548, 0.315392, 1.092548, 0.546274);
  cA: array[0..8] of Double = (1.0, 2/3, 2/3, 2/3, 0.25, 0.25, 0.25, 0.25, 0.25);
begin
  Result := Default(TvgEnvironmentData);
  if aPano.IsEmpty then Exit;
  if aFaceSize < 1 then aFaceSize := 1;
  // A power of two.
  S := 1;
  while S < aFaceSize do S := S * 2;
  aFaceSize := S;
  MaxLevels := 1;
  S := aFaceSize;
  while S > 1 do begin S := S div 2; Inc(MaxLevels); end;
  aMipCount := EnsureRange(aMipCount, 1, MaxLevels);
  if aSamples < 8 then aSamples := 8;

  // No more detail than the cube's level 0 can show (4 texels across a
  // quarter turn of the panorama).
  Pano := vgShrinkPanorama(aPano, Max(64, aFaceSize * 8));
  Pyr := BuildPyramid(Pano);
  Axes.ZUp := aZUp;
  Axes.C := Cos(DegToRad(aRotation));
  Axes.S := Sin(DegToRad(aRotation));

  Result.FaceSize := aFaceSize;
  Result.MipCount := aMipCount;
  Total := 0;
  for Level := 0 to aMipCount - 1 do
  begin
    S := Max(1, aFaceSize shr Level);
    Inc(Total, S * S * 8);
  end;
  SetLength(Result.Cube, Total * 6);

  Offset := 0;
  for Face := 0 to 5 do
    for Level := 0 to aMipCount - 1 do
    begin
      S := Max(1, aFaceSize shr Level);
      CubeTexelSA := 4 * cPi / (6.0 * S * S);
      if aMipCount > 1 then Rough := Level / (aMipCount - 1) else Rough := 0;
      A := Rough * Rough;
      A2 := A * A;
      // Level 0, or a very smooth one: the environment itself, read at the
      // detail of a texel.
      if A < 1e-4 then
        SetLength(TanH, 0)
      else
      begin
        SetLength(TanH, aSamples);
        SetLength(TanLod, aSamples);
        for K := 0 to aSamples - 1 do
        begin
          Xi1 := K / aSamples;
          Xi2 := RadicalInverse(K);
          Phi := 2 * cPi * Xi1;
          CosT := Sqrt((1 - Xi2) / (1 + (A2 - 1) * Xi2));
          SinT := Sqrt(Max(0.0, 1 - CosT * CosT));
          TanH[K] := vgEnvVec3(SinT * Cos(Phi), SinT * Sin(Phi), CosT);
          // pdf of L with V = N: D(h) / 4.
          D := A2 / (cPi * Sqr(CosT * CosT * (A2 - 1) + 1));
          Pdf := D / 4;
          SaSample := 1 / (aSamples * Max(Pdf, 1.0e-8));
          TanLod[K] := Max(0.0, 0.5 * Log2(SaSample / Pyr.TexelSolidAngle) + 1);
        end;
      end;
      for Y := 0 to S - 1 do
        for X := 0 to S - 1 do
        begin
          N := vgCubeFaceDirection(Face, (X + 0.5) / S, (Y + 0.5) / S);
          if Length(TanH) = 0 then
          begin
            Lod := Max(0.0, 0.5 * Log2(CubeTexelSA / Pyr.TexelSolidAngle));
            C := Pyr.Sample(Axes.ToPano(N), Lod);
          end
          else
          begin
            // A frame about N.
            if Abs(N.Z) < 0.999 then Up := vgEnvVec3(0, 0, 1) else Up := vgEnvVec3(1, 0, 0);
            Tn := Normalize(Cross(Up, N));
            Bn := Cross(N, Tn);
            Acc := vgEnvVec3(0, 0, 0);
            WSum := 0;
            for K := 0 to High(TanH) do
            begin
              Hv := vgEnvVec3(Tn.X * TanH[K].X + Bn.X * TanH[K].Y + N.X * TanH[K].Z,
                              Tn.Y * TanH[K].X + Bn.Y * TanH[K].Y + N.Y * TanH[K].Z,
                              Tn.Z * TanH[K].X + Bn.Z * TanH[K].Y + N.Z * TanH[K].Z);
              D := 2 * Dot(N, Hv);
              L := vgEnvVec3(D * Hv.X - N.X, D * Hv.Y - N.Y, D * Hv.Z - N.Z);
              NdotL := Dot(N, L);
              if NdotL <= 0 then Continue;
              C := Pyr.Sample(Axes.ToPano(L), TanLod[K]);
              Acc := vgEnvVec3(Acc.X + C.X * NdotL, Acc.Y + C.Y * NdotL, Acc.Z + C.Z * NdotL);
              WSum := WSum + NdotL;
            end;
            if WSum > 0 then C := vgEnvVec3(Acc.X / WSum, Acc.Y / WSum, Acc.Z / WSum)
            else C := Pyr.Sample(Axes.ToPano(N), High(Pyr.Levels));
          end;
          PutHalf4(Result.Cube, Offset + (Y * S + X) * 8,
                   vgEnvVec3(C.X * aIntensity, C.Y * aIntensity, C.Z * aIntensity));
        end;
      Inc(Offset, S * S * 8);
    end;

  // Diffuse: project a small copy of the panorama onto the SH basis (in
  // world axes), then fold in the cosine lobe and the basis constants.
  SHLevel := 0;
  while (SHLevel < High(Pyr.Levels)) and (Pyr.Levels[SHLevel].Width > 128) do Inc(SHLevel);
  P := Pyr.Levels[SHLevel];
  for K := 0 to 8 do Bk[K] := 0;
  for K := 0 to 8 do Result.SH[K] := vgEnvVec3(0, 0, 0);
  for Y := 0 to P.Height - 1 do
  begin
    W0 := (2 * cPi / P.Width) * (cPi / P.Height) * Sin((Y + 0.5) / P.Height * cPi);
    for X := 0 to P.Width - 1 do
    begin
      Dir := Axes.ToWorld(PanoDirection((X + 0.5) / P.Width, (Y + 0.5) / P.Height));
      Ix := (Y * P.Width + X) * 3;
      Lw := vgEnvVec3(P.Pixels[Ix] * W0, P.Pixels[Ix + 1] * W0, P.Pixels[Ix + 2] * W0);
      Bk[0] := cY[0];
      Bk[1] := cY[1] * Dir.Y; Bk[2] := cY[2] * Dir.Z; Bk[3] := cY[3] * Dir.X;
      Bk[4] := cY[4] * Dir.X * Dir.Y; Bk[5] := cY[5] * Dir.Y * Dir.Z;
      Bk[6] := cY[6] * (3 * Dir.Z * Dir.Z - 1);
      Bk[7] := cY[7] * Dir.X * Dir.Z; Bk[8] := cY[8] * (Dir.X * Dir.X - Dir.Y * Dir.Y);
      for K := 0 to 8 do
      begin
        Result.SH[K].X := Result.SH[K].X + Lw.X * Bk[K];
        Result.SH[K].Y := Result.SH[K].Y + Lw.Y * Bk[K];
        Result.SH[K].Z := Result.SH[K].Z + Lw.Z * Bk[K];
      end;
    end;
  end;
  for K := 0 to 8 do
  begin
    D := cA[K] * cY[K] * aIntensity;
    Result.SH[K] := vgEnvVec3(Result.SH[K].X * D, Result.SH[K].Y * D, Result.SH[K].Z * D);
  end;
end;

function PowerOfTwoAtLeast(aValue: Integer): Integer;
begin
  Result := 1;
  while Result < aValue do Result := Result * 2;
end;

function vgBackgroundFaceSize(aPanoWidth, aMaxFaceSize: Integer): Integer;
begin
  Result := PowerOfTwoAtLeast(Max(1, (aPanoWidth + 3) div 4));
  aMaxFaceSize := Max(16, aMaxFaceSize);
  while Result > aMaxFaceSize do Result := Result div 2;
  if Result < 16 then Result := 16;
end;

type
  // One row of one level of one face of a background cube.
  TBackgroundRow = record
    Face, Size, Y, Offset: Integer;
    Lod: Double;
  end;
  TBackgroundJob = record
    Pyr: TPyramid;
    Rows: array of TBackgroundRow;
    Cube: PByte;
  end;
  PBackgroundJob = ^TBackgroundJob;

// Rows are made on several threads at once (vgEnvParallelFor): each writes
// its own texels and only reads the pyramid.
procedure BackgroundRow(aIndex: Integer; aData: Pointer);
var
  Job: PBackgroundJob;
  R: TBackgroundRow;
  X: Integer;
  C: TvgEnvVec3;
  P: PWord;
begin
  Job := aData;
  R := Job^.Rows[aIndex];
  P := PWord(Job^.Cube + R.Offset + R.Y * R.Size * 8);
  for X := 0 to R.Size - 1 do
  begin
    C := Job^.Pyr.Sample(vgCubeFaceDirection(R.Face, (X + 0.5) / R.Size, (R.Y + 0.5) / R.Size), R.Lod);
    P^ := vgSingleToHalf(C.X); Inc(P);
    P^ := vgSingleToHalf(C.Y); Inc(P);
    P^ := vgSingleToHalf(C.Z); Inc(P);
    P^ := vgSingleToHalf(1.0); Inc(P);
  end;
end;

function vgBuildBackgroundCube(const aPano: TvgEnvPanorama; aFaceSize: Integer): TvgEnvironmentData;
var
  Job: TBackgroundJob;
  Face, Level, S, Y, Offset, Total, MipCount, N, I: Integer;
  CubeTexelSA, Lod: Double;
begin
  Result := Default(TvgEnvironmentData);
  if aPano.IsEmpty then Exit;
  aFaceSize := PowerOfTwoAtLeast(Max(1, aFaceSize));
  MipCount := 1;
  S := aFaceSize;
  while S > 1 do begin S := S div 2; Inc(MipCount); end;

  // Twice the detail level 0 can show is plenty to average from.
  Job.Pyr := BuildPyramid(vgShrinkPanorama(aPano, Max(64, aFaceSize * 8)));

  Result.FaceSize := aFaceSize;
  Result.MipCount := MipCount;
  Total := 0;
  N := 0;
  for Level := 0 to MipCount - 1 do
  begin
    S := Max(1, aFaceSize shr Level);
    Inc(Total, S * S * 8);
    Inc(N, S);
  end;
  SetLength(Result.Cube, Total * 6);
  Job.Cube := @Result.Cube[0];

  // Every row of every level of every face, laid out face after face, each
  // with its levels largest first.  Each level is the panorama averaged
  // over a texel of its own size: read from the pyramid level whose
  // texels match.
  SetLength(Job.Rows, N * 6);
  I := 0;
  Offset := 0;
  for Face := 0 to 5 do
    for Level := 0 to MipCount - 1 do
    begin
      S := Max(1, aFaceSize shr Level);
      CubeTexelSA := 4 * cPi / (6.0 * S * S);
      Lod := Max(0.0, 0.5 * Log2(CubeTexelSA / Job.Pyr.TexelSolidAngle));
      for Y := 0 to S - 1 do
      begin
        Job.Rows[I].Face := Face;
        Job.Rows[I].Size := S;
        Job.Rows[I].Y := Y;
        Job.Rows[I].Offset := Offset;
        Job.Rows[I].Lod := Lod;
        Inc(I);
      end;
      Inc(Offset, S * S * 8);
    end;

  if Assigned(vgEnvParallelFor) then
    vgEnvParallelFor(Length(Job.Rows), BackgroundRow, @Job)
  else
    for I := 0 to High(Job.Rows) do
      BackgroundRow(I, @Job);
end;

end.
