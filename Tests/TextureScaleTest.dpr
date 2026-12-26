program TextureScaleTest;

{ vgFitTextureSize and vgDecodeTextureScaled (Vulkan_Components_TextureInspector):
  textures larger than the size limit are decoded straight to a smaller
  RGBA image with WIC. No device needed.  A progressive JPEG, which
  PasVulkan's decoder cannot read, is recognised by InspectTexture and
  decoded by WIC at its own size. }

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.Math,
  Vcl.Graphics, Vcl.Imaging.jpeg,
  Vulkan_Components_TextureInspector;

var
  Failures: Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Writeln('  FAIL ', Name); Inc(Failures); end;
end;

{ A 24-bit BMP, left half red, right half blue. }
function MakeBMP(aWidth, aHeight: Integer): TMemoryStream;
var
  RowSize, ImageSize, X, Y: Integer;
  Row: TBytes;
  Ms: TMemoryStream;
  procedure W16(V: Word);     begin Ms.WriteBuffer(V, 2); end;
  procedure W32(V: Cardinal); begin Ms.WriteBuffer(V, 4); end;
begin
  Ms := TMemoryStream.Create;
  Result := Ms;
  RowSize   := ((aWidth * 3 + 3) div 4) * 4;
  ImageSize := RowSize * aHeight;
  W16($4D42); W32(54 + ImageSize); W32(0); W32(54);       // file header
  W32(40); W32(Cardinal(aWidth)); W32(Cardinal(aHeight)); // info header
  W16(1); W16(24); W32(0); W32(Cardinal(ImageSize));
  W32(2835); W32(2835); W32(0); W32(0);
  SetLength(Row, RowSize);
  for X := 0 to aWidth - 1 do
    if X < aWidth div 2 then
    begin Row[X*3] := 0;   Row[X*3+1] := 0; Row[X*3+2] := 255; end  // BGR red
    else
    begin Row[X*3] := 255; Row[X*3+1] := 0; Row[X*3+2] := 0;   end; // BGR blue
  for Y := 0 to aHeight - 1 do Result.WriteBuffer(Row[0], RowSize);
  Result.Position := 0;
end;

function PixelIs(const P: TBytes; aWidth, X, Y: Integer; R, G, B: Byte): Boolean;
var I: Integer;
begin
  I := (Y * aWidth + X) * 4;
  Result := (P[I] = R) and (P[I+1] = G) and (P[I+2] = B) and (P[I+3] = 255);
end;

procedure TestFit;
var W, H: Integer;
begin
  Writeln('vgFitTextureSize');
  W := 8192; H := 8192;
  Check('8192 square to 4096', vgFitTextureSize(W, H, 4096) and (W = 4096) and (H = 4096));
  W := 8192; H := 2048;
  Check('wide keeps aspect', vgFitTextureSize(W, H, 4096) and (W = 4096) and (H = 1024));
  W := 1000; H := 3000;
  Check('tall keeps aspect', vgFitTextureSize(W, H, 1500) and (W = 500) and (H = 1500));
  W := 4096; H := 100;
  Check('already fits is unchanged', not vgFitTextureSize(W, H, 4096) and (W = 4096) and (H = 100));
  W := 9000; H := 9000;
  Check('limit 0 means no limit', not vgFitTextureSize(W, H, 0) and (W = 9000));
end;

procedure TestDecode;
var
  S: TMemoryStream;
  W, H: Integer;
  P: TBytes;
begin
  Writeln('vgDecodeTextureScaled');
  S := MakeBMP(3000, 1000);
  try
    Check('3000x1000 BMP shrinks to fit 1000',
          vgDecodeTextureScaled(S, 1000, W, H, P) and (W = 1000) and (H = 333));
    Check('buffer is RGBA', Length(P) = W * H * 4);
    Check('left is red (RGBA order)',  (Length(P) > 0) and PixelIs(P, W, 100, H div 2, 255, 0, 0));
    Check('right is blue (RGBA order)', (Length(P) > 0) and PixelIs(P, W, 900, H div 2, 0, 0, 255));
    Check('fits already: not decoded',
          not vgDecodeTextureScaled(S, 4096, W, H, P) and (P = nil));
  finally
    S.Free;
  end;

  S := TMemoryStream.Create;
  try
    S.WriteBuffer(PAnsiChar('not an image at all')^, 19);
    Check('not an image: False', not vgDecodeTextureScaled(S, 16, W, H, P));
  finally
    S.Free;
  end;
end;

{ A 64 x 32 JPEG, left half red, right half blue. }
function MakeJPEG(aProgressive: Boolean): TMemoryStream;
var
  Bmp: TBitmap;
  Jpg: TJPEGImage;
begin
  Result := TMemoryStream.Create;
  Bmp := TBitmap.Create;
  Jpg := TJPEGImage.Create;
  try
    Bmp.PixelFormat := pf24bit;
    Bmp.SetSize(64, 32);
    Bmp.Canvas.Brush.Color := clRed;
    Bmp.Canvas.FillRect(Rect(0, 0, 32, 32));
    Bmp.Canvas.Brush.Color := clBlue;
    Bmp.Canvas.FillRect(Rect(32, 0, 64, 32));
    Jpg.Assign(Bmp);
    Jpg.CompressionQuality := 95;
    Jpg.ProgressiveEncoding := aProgressive;
    Jpg.Compress;
    Jpg.SaveToStream(Result);
  finally
    Jpg.Free;
    Bmp.Free;
  end;
  Result.Position := 0;
end;

function Near(A, B: Byte): Boolean;
begin
  Result := Abs(Integer(A) - Integer(B)) <= 24;
end;

procedure TestProgressiveJPEG;
var
  S: TMemoryStream;
  Info: TTextureInfo;
  W, H, I: Integer;
  P: TBytes;
begin
  Writeln('progressive JPEG');
  S := MakeJPEG(False);
  try
    Check('baseline: inspected', InspectTexture(S, Info) and (Info.FormatKind = tfJPEG));
    Check('baseline: size from its header', (Info.Width = 64) and (Info.Height = 32));
    Check('baseline: PasVulkan reads it', not Info.NeedsSystemDecoder);
    Check('baseline: stream left at the start', S.Position = 0);
  finally
    S.Free;
  end;

  S := MakeJPEG(True);
  try
    Check('progressive: inspected', InspectTexture(S, Info) and (Info.FormatKind = tfJPEG));
    Check('progressive: size from its header', (Info.Width = 64) and (Info.Height = 32));
    Check('progressive: needs the system decoder', Info.NeedsSystemDecoder);
    Check('fits: not decoded without aEvenIfFits', not vgDecodeTextureScaled(S, 4096, W, H, P));
    Check('aEvenIfFits: decoded at its own size',
          vgDecodeTextureScaled(S, 4096, W, H, P, True) and (W = 64) and (H = 32) and
          (Length(P) = 64 * 32 * 4));
    if Length(P) = 64 * 32 * 4 then
    begin
      I := (16 * 64 + 8) * 4;
      Check('left is red', Near(P[I], 255) and Near(P[I+1], 0) and Near(P[I+2], 0));
      I := (16 * 64 + 56) * 4;
      Check('right is blue', Near(P[I], 0) and Near(P[I+1], 0) and Near(P[I+2], 255));
    end;
    Check('too big: shrunk as before',
          vgDecodeTextureScaled(S, 16, W, H, P, True) and (W = 16) and (H = 8));
  finally
    S.Free;
  end;
end;

begin
  Writeln('vgMaxTextureSize default: ', vgMaxTextureSize);
  {$IF SizeOf(Pointer) = 4}
  Check('32-bit default is 4096', vgMaxTextureSize = 4096);
  {$IFEND}
  TestFit;
  TestDecode;
  TestProgressiveJPEG;
  if Failures > 0 then
  begin
    Writeln(Failures, ' FAILED');
    Halt(1);
  end;
  Writeln('all passed');
end.
