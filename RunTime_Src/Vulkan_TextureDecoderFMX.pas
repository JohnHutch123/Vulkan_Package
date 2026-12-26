unit Vulkan_TextureDecoderFMX;

{ Texture decoding with FireMonkey's bitmap codecs.

  Textures that are too big for the device (vgMaxTextureSize), and JPEGs
  that PasVulkan's own decoder cannot read (progressive ones), are decoded
  by vgSystemTextureDecoder (Vulkan_Components_TextureInspector). Windows
  sets it to WIC. On the other platforms using this unit sets it to
  FireMonkey's TBitmapCodecManager, which uses each platform's own decoders:
  Android BitmapFactory, macOS and iOS ImageIO, and FMXLinux's codecs on
  Linux. They read every kind of JPEG, and PNG, BMP and GIF.

  Vulkan_WindowFMX uses this unit, so an FMX app that shows a Vulkan window
  has it already. Any other FMX app adds it to a uses clause. On Windows it
  leaves WIC in place; set vgSystemTextureDecoder := vgDecodeTextureFMX to
  use FireMonkey's codecs there too.

  With no system decoder at all (a console or service app outside Windows)
  vgDecodeTextureScaled still shrinks BMP, PNG and baseline JPEG textures
  with PasVulkan's decoders (vgDecodeTexturePascal). }

interface

uses
  System.Classes, System.SysUtils, System.UITypes,
  FMX.Graphics, FMX.Surfaces,
  Vulkan_Components_TextureInspector;

// A TvgTextureDecoder (see Vulkan_Components_TextureInspector) using
// TBitmapCodecManager. The codec shrinks the image while it decodes where
// the platform can (its size limit); what is still too big is averaged
// down here.
function vgDecodeTextureFMX(aStream: TStream; aMaxSize: Integer;
  out aWidth, aHeight: Integer; out aPixels: TBytes;
  aEvenIfFits: Boolean = False): Boolean;

implementation

function vgDecodeTextureFMX(aStream: TStream; aMaxSize: Integer;
  out aWidth, aHeight: Integer; out aPixels: TBytes;
  aEvenIfFits: Boolean): Boolean;
var
  Surface: TBitmapSurface;
  Full: TBytes;
  W, H, X, Y: Integer;
  C: TAlphaColorRec;
  P: PByte;
begin
  Result  := False;
  aWidth  := 0;
  aHeight := 0;
  aPixels := nil;
  if (aMaxSize <= 0) or not Assigned(aStream) or (aStream.Size = 0) then Exit;

  Surface := TBitmapSurface.Create;
  try
    try
      aStream.Position := 0;
      if not TBitmapCodecManager.LoadFromStream(aStream, Surface,
                                                Cardinal(aMaxSize)) then Exit;
    except
      Exit;
    end;
    W := Surface.Width;
    H := Surface.Height;
    if (W <= 0) or (H <= 0) then Exit;

    // TAlphaColor in whatever pixel format the platform keeps, to RGBA.
    SetLength(Full, NativeInt(W) * H * 4);
    P := @Full[0];
    for Y := 0 to H - 1 do
      for X := 0 to W - 1 do
      begin
        C.Color := Surface.Pixels[X, Y];
        P[0] := C.R;
        P[1] := C.G;
        P[2] := C.B;
        P[3] := C.A;
        Inc(P, 4);
      end;

    aWidth  := W;
    aHeight := H;
    if vgFitTextureSize(aWidth, aHeight, aMaxSize) then
      aPixels := vgShrinkTextureRGBA(@Full[0], W, H, aWidth, aHeight)
    else
      aPixels := Full;
    // An image that fits is returned too, even without aEvenIfFits: the
    // codec may already have shrunk it, and decoded pixels are as good as
    // the caller's own load.
    Result := Length(aPixels) > 0;
  finally
    Surface.Free;
    aStream.Position := 0;
    if not Result then
    begin
      aWidth  := 0;
      aHeight := 0;
      aPixels := nil;
    end;
  end;
end;

initialization
  if not Assigned(vgSystemTextureDecoder) then
    vgSystemTextureDecoder := vgDecodeTextureFMX;

end.
