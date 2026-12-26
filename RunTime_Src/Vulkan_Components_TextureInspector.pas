unit Vulkan_Components_TextureInspector;

interface

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows, Winapi.ActiveX, Winapi.Wincodec,
  {$ENDIF}
  System.Classes, System.SysUtils, System.Math,
  PasVulkan.Types, PasVulkan.Image.BMP, PasVulkan.Image.JPEG, PasVulkan.Image.PNG;

type
  TTextureFormatKind = (tfUnknown, tfBMP, tfPNG, tfJPEG, tfGIF, tfICO,
                        tfWebP, tfDDS, tfKTX1, tfKTX2, tfPVRv3, tfTGA,
                        tfQOI, tfRadianceHDR, tfEXR);

  TTextureInfo = record
    FormatKind   : TTextureFormatKind;
    Width        : Integer;        // -1 if unknown
    Height       : Integer;       // -1 if unknown
    MipMapCount  : Integer;  // -1 if unknown
    HasMipMaps   : Boolean;   // MipMapCount > 1
    IsSRGB       : Boolean;       // true if file explicitly marks sRGB
    AllocationGroupID: string; // best-effort metadata lookup (empty if none)
    // PasVulkan's own decoder cannot read it (a progressive, arithmetic-coded
    // or lossless JPEG: only baseline is supported), so it is decoded with
    // the system's codecs (vgSystemTextureDecoder: WIC on Windows) instead.
    NeedsSystemDecoder: Boolean;
  end;

function InspectTexture(AStream: TStream; out Info: TTextureInfo): Boolean;

// True when PasVulkan's own JPEG decoder gets a non-square image's size
// right. Its Delphi decoder swaps width and height (reading the frame
// header's line count as the width), which scrambles every JPEG that is
// not square; Patches/0009-pasvulkan-jpeg-width-height.patch fixes it.
// Checked once, by decoding a 16 x 8 JPEG. While it is False InspectTexture
// flags non-square JPEGs NeedsSystemDecoder, so they go to the system
// decoder instead of being drawn scrambled.
function vgPasVulkanJPEGSizeOK: Boolean;

var
  // Largest width or height a texture is uploaded at. A bigger image is
  // shrunk (keeping its shape) before it reaches the GPU. 0 means no limit
  // other than the device's own maxImageDimension2D. 32-bit builds default
  // to 4096: an 8192 x 8192 texture needs about 450 MB to decode, which a
  // 32-bit process usually cannot find in one piece.
  vgMaxTextureSize: Integer = {$IF SizeOf(Pointer) = 4}4096{$ELSE}0{$IFEND};

// Shrinks aWidth x aHeight, keeping the aspect ratio, so neither side is
// over aMaxSize. Returns False, leaving both unchanged, when it already fits
// or aMaxSize <= 0.
function vgFitTextureSize(var aWidth, aHeight: Integer; aMaxSize: Integer): Boolean;

type
  // Decodes an image to 32-bit RGBA, rows top down, shrunk (keeping its
  // shape) so neither side is over aMaxSize. Returns False when it already
  // fits - unless aEvenIfFits, when it is decoded at its own size - or the
  // decoder cannot read it. The stream may be left anywhere.
  TvgTextureDecoder = function(aStream: TStream; aMaxSize: Integer;
    out aWidth, aHeight: Integer; out aPixels: TBytes;
    aEvenIfFits: Boolean): Boolean;

var
  // The platform's image decoder, tried first by vgDecodeTextureScaled.
  // Windows: vgDecodeTextureWIC (any format WIC has a codec for: BMP, PNG,
  // JPEG of every kind, GIF, ICO, TIFF, WebP; scales while it decodes).
  // Elsewhere nil, until a unit sets it: an FMX app gets FireMonkey's
  // codecs (Android, macOS, iOS, Linux) by using Vulkan_TextureDecoderFMX,
  // which Vulkan_WindowFMX does. Set it to your own decoder (stb_image,
  // libjpeg-turbo ...) on a platform with neither, or to nil to use only
  // the Pascal decoder below.
  vgSystemTextureDecoder: TvgTextureDecoder = nil;

// Decodes a BMP, PNG, JPEG, GIF, ICO, TIFF or WebP image and returns it as
// 32-bit RGBA, rows top down, shrunk so neither side is over aMaxSize.
// Tries vgSystemTextureDecoder first, then vgDecodeTexturePascal. Returns
// False when the image already fits or neither can read it; the caller
// then loads the stream as usual. With aEvenIfFits an image that fits is
// decoded too, at its own size: for one PasVulkan cannot read
// (TTextureInfo.NeedsSystemDecoder).
function vgDecodeTextureScaled(aStream: TStream; aMaxSize: Integer;
  out aWidth, aHeight: Integer; out aPixels: TBytes;
  aEvenIfFits: Boolean = False): Boolean;

// The same with PasVulkan's own decoders, on any platform: BMP, PNG and
// baseline JPEG only (no GIF, ICO, TIFF, WebP or progressive JPEG). The
// whole image is decoded at full size and then averaged down, so it needs
// the memory of both - the system decoder is lighter where there is one.
function vgDecodeTexturePascal(aStream: TStream; aMaxSize: Integer;
  out aWidth, aHeight: Integer; out aPixels: TBytes;
  aEvenIfFits: Boolean = False): Boolean;

// Shrinks an RGBA image (rows top down) to aDstWidth x aDstHeight, each
// destination pixel the average of the source pixels it covers. Both
// destination sides must be no bigger than the source's.
function vgShrinkTextureRGBA(aSrc: PByte; aSrcWidth, aSrcHeight: Integer;
  aDstWidth, aDstHeight: Integer): TBytes;

{$IFDEF MSWINDOWS}
// vgDecodeTextureScaled with the Windows Imaging Component only. WIC
// scales while it decodes, so the full size image is never held in memory.
function vgDecodeTextureWIC(aStream: TStream; aMaxSize: Integer;
  out aWidth, aHeight: Integer; out aPixels: TBytes;
  aEvenIfFits: Boolean = False): Boolean;
{$ENDIF}

implementation

const
  // DDS magic
  DDS_MAGIC: array[0..3] of Byte = (Ord('D'), Ord('D'), Ord('S'), $20);
  // KTX1 ident
  KTX1_IDENT: array[0..11] of Byte = ($AB, Ord('K'), Ord('T'), Ord('X'), $20, Ord('1'), Ord('1'), $BB, $0D, $0A, $1A, $0A);
  // KTX2 ident: AB KTX 20 BB 0D 0A 1A 0A (we accept '2'/'0')
  KTX2_IDENT: array[0..11] of Byte = ($AB, Ord('K'), Ord('T'), Ord('X'), $20, Ord('2'), Ord('0'), $BB, $0D, $0A, $1A, $0A);
  // PVRv3 magic
  PVRv3_MAGIC = $03525650; // 'P''V''R' 0x03
  // QOI magic 'qoif'
  QOI_MAGIC: array[0..3] of Byte = (Ord('q'), Ord('o'), Ord('i'), Ord('f'));
  // PNG signature
  PNG_SIG: array[0..7] of Byte = ($89, Ord('P'), Ord('N'), Ord('G'), $0D, $0A, $1A, $0A);
  // Radiance header start '#?'
  RADIANCE_SIG: array[0..1] of Byte = (Ord('#'), Ord('?'));

type
  // DDS header pieces (packed)
  TDDS_PIXELFORMAT = packed record
    dwSize: Cardinal;
    dwFlags: Cardinal;
    dwFourCC: Cardinal;
    dwRGBBitCount: Cardinal;
    dwRBitMask: Cardinal;
    dwGBitMask: Cardinal;
    dwBBitMask: Cardinal;
    dwABitMask: Cardinal;
  end;

  TDDS_HEADER = packed record
    dwSize: Cardinal;
    dwFlags: Cardinal;
    dwHeight: Cardinal;
    dwWidth: Cardinal;
    dwPitchOrLinearSize: Cardinal;
    dwDepth: Cardinal;
    dwMipMapCount: Cardinal;
    dwReserved1: array[0..10] of Cardinal;
    ddspf: TDDS_PIXELFORMAT;
    dwCaps: Cardinal;
    dwCaps2: Cardinal;
    dwCaps3: Cardinal;
    dwCaps4: Cardinal;
    dwReserved2: Cardinal;
  end;

  TDDS_HEADER_DX10 = packed record
    dxgiFormat: Cardinal;
    resourceDimension: Cardinal;
    miscFlag: Cardinal;
    arraySize: Cardinal;
    miscFlags2: Cardinal;
  end;

  // KTX1 header
  TKTX1Header = packed record
    identifier: array[0..11] of Byte;
    endianness: Cardinal;
    glType: Cardinal;
    glTypeSize: Cardinal;
    glFormat: Cardinal;
    glInternalFormat: Cardinal;
    glBaseInternalFormat: Cardinal;
    pixelWidth: Cardinal;
    pixelHeight: Cardinal;
    pixelDepth: Cardinal;
    numberOfArrayElements: Cardinal;
    numberOfFaces: Cardinal;
    numberOfMipmapLevels: Cardinal;
    bytesOfKeyValueData: Cardinal;
  end;

  // KTX2 header (basic fields; simplified)
  TKTX2Header = packed record
    identifier: array[0..11] of Byte;
    vkFormat: Cardinal;
    typeSize: Cardinal;
    pixelWidth: Cardinal;
    pixelHeight: Cardinal;
    pixelDepth: Cardinal;
    layerCount: Cardinal;
    faceCount: Cardinal;
    levelCount: Cardinal;
    supercompressionScheme: Cardinal;
    // Note: KTX2 file has additional fields (dfdByteOffset, kvdByteOffset, etc.)
    // For full metadata extraction you'd parse those offsets. This unit reads levelCount
    // from the header and scans later bytes for an allocationGroupID text if present
    // in the following region (best-effort).
  end;

  TPVRv3Header = packed record
    version: Cardinal;       // magic 0x03525650
    flags: Cardinal;
    pixelFormatLo: Cardinal;
    pixelFormatHi: Cardinal;
    colourSpace: Cardinal;   // 0 = linear, 1 = sRGB
    channelType: Cardinal;
    height: Cardinal;
    width: Cardinal;
    depth: Cardinal;
    numSurfaces: Cardinal;
    numFaces: Cardinal;
    mipMapCount: Cardinal;
    metaDataSize: Cardinal;
  end;

  // QOI header is 14 bytes: magic(4), width(4 BE), height(4 BE), channels(1), colorspace(1)
  TQOIHeader = packed record
    magic: array[0..3] of Byte; // 'qoif'
    widthBE: array[0..3] of Byte;
    heightBE: array[0..3] of Byte;
    channels: Byte;
    colorspace: Byte; // 0 = sRGB with linear alpha, 1 = all channels linear
  end;

{ Helpers }

function PeekBytes(AStream: TStream; Buffer: Pointer; Count: NativeInt): NativeInt;
var
  PosSaved: Int64;
begin
  Result := 0;
  if AStream = nil then Exit;
  PosSaved := AStream.Position;
  try
    Result := AStream.Read(Buffer^, Count);
  finally
    AStream.Position := PosSaved;
  end;
end;

procedure ReadExactly(AStream: TStream; var Buffer; Count: NativeInt);
begin
  if AStream = nil then
    raise Exception.Create('Stream is nil');
  if AStream.Read(Buffer, Count) <> Count then
    raise Exception.Create('Unexpected EOF while reading header');
end;

function BEToUInt32(const B: array of Byte): Cardinal;
begin
  Result := (Cardinal(B[0]) shl 24) or (Cardinal(B[1]) shl 16) or (Cardinal(B[2]) shl 8) or Cardinal(B[3]);
end;

function MakeFourCC(a, b, c, d: AnsiChar): Cardinal;
begin
  Result := Cardinal(Byte(a)) or (Cardinal(Byte(b)) shl 8) or (Cardinal(Byte(c)) shl 16) or (Cardinal(Byte(d)) shl 24);
end;

function IsPNG(const Buf: PByte; Len: Integer): Boolean;
begin
  Result := (Len >= 8) and CompareMem(Buf, @PNG_SIG[0], 8);
end;

function IsDDS(const Buf: PByte; Len: Integer): Boolean;
begin
  Result := (Len >= 4) and CompareMem(Buf, @DDS_MAGIC[0], 4);
end;

function IsKTX1(const Buf: PByte; Len: Integer): Boolean;
begin
  Result := (Len >= 12) and CompareMem(Buf, @KTX1_IDENT[0], 12);
end;

function IsKTX2(const Buf: PByte; Len: Integer): Boolean;
begin
  Result := (Len >= 12) and CompareMem(Buf, @KTX2_IDENT[0], 12);
end;

function IsPVRv3(const Buf: PByte; Len: Integer): Boolean;
begin
  if Len < 4 then Exit(False);
  Result := Cardinal(Pointer(Buf)^) = PVRv3_MAGIC;
end;

function IsQOI(const Buf: PByte; Len: Integer): Boolean;
begin
  Result := (Len >= 4) and CompareMem(Buf, @QOI_MAGIC[0], 4);
end;

function IsRadianceHDR(const Buf: PByte; Len: Integer): Boolean;
begin
  Result := (Len >= 2) and (Buf[0] = Ord('#')) and (Buf[1] = Ord('?'));
end;

{ sRGB DXGI list (partial): these DXGI enum values correspond to sRGB formats.
  This is not exhaustive but covers common sRGB DXGI_FORMAT entries used in DDS/DX10. }
function DXGIFormatIsSRGB(dxgi: Cardinal): Boolean;
const
  DXGI_FORMAT_R8G8B8A8_UNORM_SRGB = 28;
  DXGI_FORMAT_BC1_UNORM_SRGB = 71;
  DXGI_FORMAT_BC2_UNORM_SRGB = 74;
  DXGI_FORMAT_BC3_UNORM_SRGB = 77;
  DXGI_FORMAT_BC7_UNORM_SRGB = 98;
  DXGI_FORMAT_R8G8B8A8_UNORM_SRGB_BC = 28; // alias
begin
  Result := dxgi in [DXGI_FORMAT_R8G8B8A8_UNORM_SRGB,
                     DXGI_FORMAT_BC1_UNORM_SRGB,
                     DXGI_FORMAT_BC2_UNORM_SRGB,
                     DXGI_FORMAT_BC3_UNORM_SRGB,
                     DXGI_FORMAT_BC7_UNORM_SRGB];
end;

{ Parse key/value data as contiguous blob where each entry starts with u32 length (little-endian),
  then key\0value bytes padded to 4 bytes (KTX1 style). We'll scan the concatenated data for an ASCII
  'allocationGroupID=' substring and return the value if present. }
function ScanKTXKeyValueForAllocation(const Data: TBytes): string;
var
  idx, total: Integer;
  entrySize: Cardinal;
  s: string;
  entryBytes: TBytes;
  posEq: Integer;
begin
  Result := '';
  total := Length(Data);
  idx := 0;
  while idx + 4 <= total do
  begin
    // read u32 little-endian length
    entrySize := Cardinal(Data[idx]) or (Cardinal(Data[idx+1]) shl 8) or (Cardinal(Data[idx+2]) shl 16) or (Cardinal(Data[idx+3]) shl 24);
    Inc(idx, 4);
    if entrySize = 0 then Continue;
    if idx + Integer(entrySize) > total then Break;
    SetLength(entryBytes, entrySize);
    Move(Data[idx], entryBytes[0], entrySize);
    // try to find "allocationGroupID=" in the ASCII block
    s := TEncoding.ASCII.GetString(entryBytes);
    posEq := Pos('allocationGroupID=', s);
    if posEq > 0 then
    begin
      // value may follow '=' to end of entry or until null
      var val := Copy(s, posEq + Length('allocationGroupID='), MaxInt);
      // trim at null if present
      var z := Pos(#0, val);
      if z > 0 then val := Copy(val, 1, z - 1);
      Result := val;
      Exit;
    end;
    // advance idx padded to 4
    Inc(idx, Integer((entrySize + 3) and not 3));
  end;
end;

{ Public inspector. It tries format detection then calls format-specific header readers.
  The routine is best-effort and intentionally conservative (returns unknown rather than guessing). }

const
  // A 16 x 8 baseline JPEG, left half black, right half white.
  JPEG_16x8: array[0..631] of Byte = (
    $FF, $D8, $FF, $E0, $00, $10, $4A, $46, $49, $46, $00, $01, $01, $00, $00, $01,
    $00, $01, $00, $00, $FF, $DB, $00, $43, $00, $10, $0B, $0C, $0E, $0C, $0A, $10,
    $0E, $0D, $0E, $12, $11, $10, $13, $18, $28, $1A, $18, $16, $16, $18, $31, $23,
    $25, $1D, $28, $3A, $33, $3D, $3C, $39, $33, $38, $37, $40, $48, $5C, $4E, $40,
    $44, $57, $45, $37, $38, $50, $6D, $51, $57, $5F, $62, $67, $68, $67, $3E, $4D,
    $71, $79, $70, $64, $78, $5C, $65, $67, $63, $FF, $DB, $00, $43, $01, $11, $12,
    $12, $18, $15, $18, $2F, $1A, $1A, $2F, $63, $42, $38, $42, $63, $63, $63, $63,
    $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63,
    $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63,
    $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $63, $FF, $C0,
    $00, $11, $08, $00, $08, $00, $10, $03, $01, $22, $00, $02, $11, $01, $03, $11,
    $01, $FF, $C4, $00, $1F, $00, $00, $01, $05, $01, $01, $01, $01, $01, $01, $00,
    $00, $00, $00, $00, $00, $00, $00, $01, $02, $03, $04, $05, $06, $07, $08, $09,
    $0A, $0B, $FF, $C4, $00, $B5, $10, $00, $02, $01, $03, $03, $02, $04, $03, $05,
    $05, $04, $04, $00, $00, $01, $7D, $01, $02, $03, $00, $04, $11, $05, $12, $21,
    $31, $41, $06, $13, $51, $61, $07, $22, $71, $14, $32, $81, $91, $A1, $08, $23,
    $42, $B1, $C1, $15, $52, $D1, $F0, $24, $33, $62, $72, $82, $09, $0A, $16, $17,
    $18, $19, $1A, $25, $26, $27, $28, $29, $2A, $34, $35, $36, $37, $38, $39, $3A,
    $43, $44, $45, $46, $47, $48, $49, $4A, $53, $54, $55, $56, $57, $58, $59, $5A,
    $63, $64, $65, $66, $67, $68, $69, $6A, $73, $74, $75, $76, $77, $78, $79, $7A,
    $83, $84, $85, $86, $87, $88, $89, $8A, $92, $93, $94, $95, $96, $97, $98, $99,
    $9A, $A2, $A3, $A4, $A5, $A6, $A7, $A8, $A9, $AA, $B2, $B3, $B4, $B5, $B6, $B7,
    $B8, $B9, $BA, $C2, $C3, $C4, $C5, $C6, $C7, $C8, $C9, $CA, $D2, $D3, $D4, $D5,
    $D6, $D7, $D8, $D9, $DA, $E1, $E2, $E3, $E4, $E5, $E6, $E7, $E8, $E9, $EA, $F1,
    $F2, $F3, $F4, $F5, $F6, $F7, $F8, $F9, $FA, $FF, $C4, $00, $1F, $01, $00, $03,
    $01, $01, $01, $01, $01, $01, $01, $01, $01, $00, $00, $00, $00, $00, $00, $01,
    $02, $03, $04, $05, $06, $07, $08, $09, $0A, $0B, $FF, $C4, $00, $B5, $11, $00,
    $02, $01, $02, $04, $04, $03, $04, $07, $05, $04, $04, $00, $01, $02, $77, $00,
    $01, $02, $03, $11, $04, $05, $21, $31, $06, $12, $41, $51, $07, $61, $71, $13,
    $22, $32, $81, $08, $14, $42, $91, $A1, $B1, $C1, $09, $23, $33, $52, $F0, $15,
    $62, $72, $D1, $0A, $16, $24, $34, $E1, $25, $F1, $17, $18, $19, $1A, $26, $27,
    $28, $29, $2A, $35, $36, $37, $38, $39, $3A, $43, $44, $45, $46, $47, $48, $49,
    $4A, $53, $54, $55, $56, $57, $58, $59, $5A, $63, $64, $65, $66, $67, $68, $69,
    $6A, $73, $74, $75, $76, $77, $78, $79, $7A, $82, $83, $84, $85, $86, $87, $88,
    $89, $8A, $92, $93, $94, $95, $96, $97, $98, $99, $9A, $A2, $A3, $A4, $A5, $A6,
    $A7, $A8, $A9, $AA, $B2, $B3, $B4, $B5, $B6, $B7, $B8, $B9, $BA, $C2, $C3, $C4,
    $C5, $C6, $C7, $C8, $C9, $CA, $D2, $D3, $D4, $D5, $D6, $D7, $D8, $D9, $DA, $E2,
    $E3, $E4, $E5, $E6, $E7, $E8, $E9, $EA, $F2, $F3, $F4, $F5, $F6, $F7, $F8, $F9,
    $FA, $FF, $DA, $00, $0C, $03, $01, $00, $02, $11, $03, $11, $00, $3F, $00, $F3,
    $FA, $FA, $02, $8A, $28, $03, $FF, $D9);

var
  JPEGSizeChecked: Boolean = False;
  JPEGSizeOK: Boolean = False;

function vgPasVulkanJPEGSizeOK: Boolean;
var
  Image: TpvPointer;
  W, H: TpvInt32;
begin
  if not JPEGSizeChecked then
  begin
    Image := nil;
    W := 0;
    H := 0;
    try
      JPEGSizeOK := LoadJPEGImage(@JPEG_16x8[0], Length(JPEG_16x8), Image, W, H, False) and
                    (W = 16) and (H = 8);
    except
      JPEGSizeOK := False;
    end;
    if Image <> nil then FreeMem(Image);
    JPEGSizeChecked := True;
  end;
  Result := JPEGSizeOK;
end;

function InspectTexture(AStream: TStream; out Info: TTextureInfo): Boolean;
var
  Buf: array[0..511] of Byte;
  n: Integer;
  p: PByte;
  // format-specific temporaries
  ddsHdr: TDDS_HEADER;
  ddsDx10: TDDS_HEADER_DX10;
  ktx1: TKTX1Header;
  ktx2: TKTX2Header;
  pvr: TPVRv3Header;
  qhdr: TQOIHeader;
  chunkType: array[0..3] of AnsiChar;
  chunkLenBE: Cardinal;
  kvBytes: TBytes;
  readLen: Integer;
  strFound: string;
  pngChunkData: TBytes;
  tmpPos: Int64;
  scanBufSz,
  readSz:Int64;
  // helper lambda
  procedure SetUnknown;
  begin
    Info.FormatKind := tfUnknown;
    Info.Width := -1;
    Info.Height := -1;
    Info.MipMapCount := -1;
    Info.HasMipMaps := False;
    Info.IsSRGB := False;
    Info.AllocationGroupID := '';
    Info.NeedsSystemDecoder := False;
  end;

  // A JPEG's size and coding from its frame header (SOFn), the stream left
  // where it was.  Coded other than baseline (SOF0) it needs WIC.
  procedure ScanJPEG;
  var
    Start, At, Size: Int64;
    M: array[0..1] of Byte;
    L: array[0..1] of Byte;
    F: array[0..4] of Byte;
    Len: Integer;
  begin
    Start := AStream.Position;
    try
      Size := AStream.Size;
      At  := Start + 2;                      // after SOI
      while At + 4 <= Size do
      begin
        AStream.Position := At;
        if AStream.Read(M, 2) <> 2 then Exit;
        if M[0] <> $FF then Exit;
        if M[1] = $FF then begin Inc(At); Continue; end;   // fill byte
        if M[1] in [$D0..$D7, $01] then begin Inc(At, 2); Continue; end;
        if M[1] in [$D9, $DA] then Exit;      // EOI / SOS: no frame header before it
        if AStream.Read(L, 2) <> 2 then Exit;
        Len := (L[0] shl 8) or L[1];
        if Len < 2 then Exit;
        if (M[1] in [$C0..$CF]) and not (M[1] in [$C4, $C8, $CC]) then
        begin
          if AStream.Read(F, 5) <> 5 then Exit;
          Info.Height := (F[1] shl 8) or F[2];
          Info.Width  := (F[3] shl 8) or F[4];
          Info.NeedsSystemDecoder := (M[1] <> $C0) or
            ((Info.Width <> Info.Height) and not vgPasVulkanJPEGSizeOK);
          Exit;
        end;
        At := At + 2 + Len;
      end;
    finally
      AStream.Position := Start;
    end;
  end;
begin
  Result := False;
  SetUnknown;
  if AStream = nil then Exit;

  // Peek head
  n := PeekBytes(AStream, @Buf[0], SizeOf(Buf));
  p := @Buf[0];

  // Default unknowns
  Info.Width := -1;
  Info.Height := -1;
  Info.MipMapCount := -1;
  Info.HasMipMaps := False;
  Info.IsSRGB := False;
  Info.AllocationGroupID := '';

  // DDS
  if IsDDS(p, n) then
  begin
    Info.FormatKind := tfDDS;
    try
      AStream.Position := 0;
      // skip magic
      AStream.Seek(4, soBeginning);
      ReadExactly(AStream, ddsHdr, SizeOf(ddsHdr));
      Info.Width := Integer(ddsHdr.dwWidth);
      Info.Height := Integer(ddsHdr.dwHeight);
      if ddsHdr.dwMipMapCount <> 0 then
        Info.MipMapCount := Integer(ddsHdr.dwMipMapCount)
      else
        Info.MipMapCount := -1;
      Info.HasMipMaps := (Info.MipMapCount > 1);
      // check DX10
      if ddsHdr.ddspf.dwFourCC = MakeFourCC('D','X','1','0') then
      begin
        ReadExactly(AStream, ddsDx10, SizeOf(ddsDx10));
        Info.IsSRGB := DXGIFormatIsSRGB(ddsDx10.dxgiFormat);
      end else
        Info.IsSRGB := False;
      // no standard allocationGroupID in DDS; leave empty
      Result := True;
      Exit;
    except
      Result := False;
      Exit;
    end;
  end;

  // KTX1
  if IsKTX1(p, n) then
  begin
    Info.FormatKind := tfKTX1;
    try
      AStream.Position := 0;
      ReadExactly(AStream, ktx1, SizeOf(ktx1));
      // header fields are little-endian per spec
      Info.Width := Integer(ktx1.pixelWidth);
      Info.Height := Integer(ktx1.pixelHeight);
      if ktx1.numberOfMipmapLevels <> 0 then
        Info.MipMapCount := Integer(ktx1.numberOfMipmapLevels)
      else
        Info.MipMapCount := -1; // 0 means "generate count from levels" (in spec).
      Info.HasMipMaps := (Info.MipMapCount > 1);
      // glInternalFormat common sRGB value check (GL_SRGB8_ALPHA8 = $8C43)
      Info.IsSRGB := (ktx1.glInternalFormat = $8C43);
      // Read key/value data if present
      if ktx1.bytesOfKeyValueData > 0 then
      begin
        SetLength(kvBytes, ktx1.bytesOfKeyValueData);
        AStream.Seek(SizeOf(ktx1), soBeginning);
        ReadExactly(AStream, kvBytes[0], Length(kvBytes));
        strFound := ScanKTXKeyValueForAllocation(kvBytes);
        if strFound <> '' then
          Info.AllocationGroupID := strFound;
      end;
      Result := True;
      Exit;
    except
      Result := False;
      Exit;
    end;
  end;

  // KTX2 (basic header read)
  if IsKTX2(p, n) then
  begin
    Info.FormatKind := tfKTX2;
    try
      AStream.Position := 0;
      ReadExactly(AStream, ktx2, SizeOf(ktx2));
      Info.Width := Integer(ktx2.pixelWidth);
      Info.Height := Integer(ktx2.pixelHeight);
      if ktx2.levelCount <> 0 then
        Info.MipMapCount := Integer(ktx2.levelCount)
      else
        Info.MipMapCount := -1;
      Info.HasMipMaps := (Info.MipMapCount > 1);
      // vkFormat values for sRGB exist: VK_FORMAT_R8G8B8A8_SRGB etc.
      // We do a conservative check for common vkFormat sRGB values (example values):
      const
        VK_FORMAT_R8G8B8A8_SRGB = 43; // example; you may want to expand this mapping
      begin
        Info.IsSRGB := (ktx2.vkFormat = VK_FORMAT_R8G8B8A8_SRGB);
      end;
      // Best-effort scan for ASCII "allocationGroupID=" in next 16KB of file (likely in key/value or supercompressionGlobalData)
      tmpPos := AStream.Position;
      try
        scanBufSz := System.Math.Min(AStream.Size - tmpPos, Int64(16384));
        if scanBufSz > 0 then
        begin
          SetLength(kvBytes, scanBufSz);
          AStream.ReadBuffer(kvBytes[0], scanBufSz);
          strFound := TEncoding.ASCII.GetString(kvBytes);
          var pidx := Pos('allocationGroupID=', strFound);
          if pidx > 0 then
          begin
            var rest := Copy(strFound, pidx + Length('allocationGroupID='), MaxInt);
            var z := Pos(#0, rest);
            if z > 0 then rest := Copy(rest, 1, z - 1);
            Info.AllocationGroupID := rest;
          end;
        end;
      finally
        AStream.Position := tmpPos;
      end;
      Result := True;
      Exit;
    except
      Result := False;
      Exit;
    end;
  end;

  // PVRv3
  if IsPVRv3(p, n) then
  begin
    Info.FormatKind := tfPVRv3;
    try
      AStream.Position := 0;
      ReadExactly(AStream, pvr, SizeOf(pvr));
      Info.Width := Integer(pvr.width);
      Info.Height := Integer(pvr.height);
      if pvr.mipMapCount <> 0 then
        Info.MipMapCount := Integer(pvr.mipMapCount)
      else
        Info.MipMapCount := -1;
      Info.HasMipMaps := (Info.MipMapCount > 1);
      Info.IsSRGB := (pvr.colourSpace = 1);
      // Read metadata block (metaDataSize bytes) and search ASCII allocationGroupID
      if pvr.metaDataSize > 0 then
      begin
        SetLength(kvBytes, pvr.metaDataSize);
        ReadExactly(AStream, kvBytes[0], Length(kvBytes));
        strFound := TEncoding.ASCII.GetString(kvBytes);
        var idx := Pos('allocationGroupID=', strFound);
        if idx > 0 then
        begin
          var rest := Copy(strFound, idx + Length('allocationGroupID='), MaxInt);
          var z := Pos(#0, rest);
          if z > 0 then rest := Copy(rest, 1, z - 1);
          Info.AllocationGroupID := rest;
        end;
      end;
      Result := True;
      Exit;
    except
      Result := False;
      Exit;
    end;
  end;

  // QOI
  if IsQOI(p, n) then
  begin
    Info.FormatKind := tfQOI;
    if n >= SizeOf(TQOIHeader) then
    begin
      Move(Buf[0], qhdr, SizeOf(qhdr));
      Info.Width := Integer(BEToUInt32(qhdr.widthBE));
      Info.Height := Integer(BEToUInt32(qhdr.heightBE));
      Info.MipMapCount := -1;
      Info.HasMipMaps := False;
      Info.IsSRGB := (qhdr.colorspace = 0); // 0 = sRGB with linear alpha, 1 = linear
      // QOI doesn't carry allocationGroupID
    end;
    Result := True;
    Exit;
  end;

  // PNG: check sRGB chunk and text chunks (tEXt/iTXt) for allocationGroupID
  if IsPNG(p, n) then
  begin
    Info.FormatKind := tfPNG;
    try
      AStream.Position := 8; // skip signature
      while AStream.Position + 8 <= AStream.Size do
      begin
        // read length (big-endian) and chunk type
        ReadExactly(AStream, chunkLenBE, 4);
        // ReadBuffer put the big-endian bytes into a little-endian integer.
        // Rebuilding them high-byte-first kept that reversed integer intact.
        chunkLenBE := ((chunkLenBE and $FF) shl 24) or
                      ((chunkLenBE and $FF00) shl 8) or
                      ((chunkLenBE shr 8) and $FF00) or (chunkLenBE shr 24);
        ReadExactly(AStream, chunkType, 4);
        // Include the CRC in the bounds check, before allocating chunk data.
        if (chunkLenBE > Cardinal(MaxInt)) or
           (Int64(chunkLenBE) + 4 > AStream.Size - AStream.Position) then
          Exit(False);
        readLen := Integer(chunkLenBE);
        if readLen < 0 then Break;
        if readLen > 0 then
        begin
          SetLength(pngChunkData, readLen);
          ReadExactly(AStream, pngChunkData[0], readLen);
        end else
          pngChunkData := nil;
        // read CRC (4)
        if AStream.Position + 4 <= AStream.Size then
        begin
          AStream.Seek(4, soCurrent);
        end;
        var ctype := string(chunkType);
        if ctype = 'IHDR' then
        begin
          // IHDR contains width/height (big-endian)
          if Length(pngChunkData) >= 8 then
          begin
            var wBE := TBytes.Create(pngChunkData[0], pngChunkData[1], pngChunkData[2], pngChunkData[3]);
            var hBE := TBytes.Create(pngChunkData[4], pngChunkData[5], pngChunkData[6], pngChunkData[7]);
            Info.Width := Integer(BEToUInt32(wBE));
            Info.Height := Integer(BEToUInt32(hBE));
          end;
        end
        else if (ctype = 'sRGB') or (ctype = 'iCCP') then
        begin
          Info.IsSRGB := True;
        end
        else if (ctype = 'tEXt') or (ctype = 'iTXt') then
        begin
          // parse as text and look for allocationGroupID
          var s := TEncoding.ASCII.GetString(pngChunkData);
          var idx := Pos('allocationGroupID=', s);
          if idx > 0 then
          begin
            var rest := Copy(s, idx + Length('allocationGroupID='), MaxInt);
            var z := Pos(#0, rest);
            if z > 0 then rest := Copy(rest, 1, z - 1);
            Info.AllocationGroupID := rest;
          end;
        end
        else if ctype = 'IEND' then
        begin
          Break;
        end;
      end;
      Result := True;
      Exit;
    except
      Result := False;
      Exit;
    end;
  end;

  // Radiance HDR (ASCII header lines)
  if IsRadianceHDR(p, n) then
  begin
    Info.FormatKind := tfRadianceHDR;
    try
      // read first 4KB header (HDR headers are textual until a blank line)
      readSz :=  System.Math.Min(AStream.Size - AStream.Position, Int64(4096));
      if readSz <= 0 then readSz := n;
      SetLength(kvBytes, readSz);
      AStream.Position := 0;
      AStream.ReadBuffer(kvBytes[0], readSz);
      strFound := TEncoding.ASCII.GetString(kvBytes);
      // check for 'FORMAT=' or '#?RADIANCE'
      Info.IsSRGB := False; // Radiance headers don't typically indicate sRGB; treat as linear by default
      var idx := Pos('allocationGroupID=', strFound);
      if idx > 0 then
      begin
        var rest := Copy(strFound, idx + Length('allocationGroupID='), MaxInt);
        var z := Pos(#10, rest); // line end
        if z > 0 then rest := Trim(Copy(rest, 1, z - 1));
        Info.AllocationGroupID := rest;
      end;
      Result := True;
      Exit;
    except
      Result := False;
      Exit;
    end;
  end;

  // Fallback: unknown format; attempt to recognize PNG/JPEG/BMP/JPG by magic (already partly covered)
  // try to detect JPG magic
  if (n >= 3) and (Buf[0] = $FF) and (Buf[1] = $D8) and (Buf[2] = $FF) then
  begin
    Info.FormatKind := tfJPEG;
    try
      ScanJPEG;
    except
      // size and coding stay unknown
    end;
    Result := True;
    Exit;
  end;

  if (n >= 2) and (Buf[0] = Ord('B')) and (Buf[1] = Ord('M')) then
  begin
    Info.FormatKind := tfBMP;
    Result := True;
    Exit;
  end;

  // Unknown / unsupported
  Info.FormatKind := tfUnknown;
  Result := True;
end;

function vgFitTextureSize(var aWidth, aHeight: Integer; aMaxSize: Integer): Boolean;
var
  Scale: Double;
begin
  Result := (aMaxSize > 0) and (aWidth > 0) and (aHeight > 0) and
            ((aWidth > aMaxSize) or (aHeight > aMaxSize));
  if not Result then Exit;
  Scale   := aMaxSize / Max(aWidth, aHeight);
  aWidth  := Max(1, Min(aMaxSize, Round(aWidth * Scale)));
  aHeight := Max(1, Min(aMaxSize, Round(aHeight * Scale)));
end;

function vgShrinkTextureRGBA(aSrc: PByte; aSrcWidth, aSrcHeight: Integer;
  aDstWidth, aDstHeight: Integer): TBytes;
var
  DX, DY, SX, SY, X0, X1, Y0, Y1, C, N: Integer;
  Sum: array[0..3] of Int64;
  Row, Px, Dst: PByte;
begin
  Result := nil;
  if (aSrc = nil) or (aSrcWidth <= 0) or (aSrcHeight <= 0) or
     (aDstWidth <= 0) or (aDstHeight <= 0) or
     (aDstWidth > aSrcWidth) or (aDstHeight > aSrcHeight) then Exit;
  SetLength(Result, NativeInt(aDstWidth) * aDstHeight * 4);
  Dst := @Result[0];
  for DY := 0 to aDstHeight - 1 do
  begin
    Y0 := Int64(DY) * aSrcHeight div aDstHeight;
    Y1 := Max(Y0 + 1, Int64(DY + 1) * aSrcHeight div aDstHeight);
    for DX := 0 to aDstWidth - 1 do
    begin
      X0 := Int64(DX) * aSrcWidth div aDstWidth;
      X1 := Max(X0 + 1, Int64(DX + 1) * aSrcWidth div aDstWidth);
      for C := 0 to 3 do Sum[C] := 0;
      for SY := Y0 to Y1 - 1 do
      begin
        Row := aSrc + (NativeInt(SY) * aSrcWidth + X0) * 4;
        Px  := Row;
        for SX := X0 to X1 - 1 do
        begin
          for C := 0 to 3 do Inc(Sum[C], Px[C]);
          Inc(Px, 4);
        end;
      end;
      N := (X1 - X0) * (Y1 - Y0);
      for C := 0 to 3 do Dst[C] := Byte((Sum[C] + N div 2) div N);
      Inc(Dst, 4);
    end;
  end;
end;

function vgDecodeTexturePascal(aStream: TStream; aMaxSize: Integer;
  out aWidth, aHeight: Integer; out aPixels: TBytes;
  aEvenIfFits: Boolean): Boolean;
type
  TKind = (kNone, kBMP, kPNG, kJPEG);
var
  Buf: TBytes;
  Data, Image: TpvPointer;
  Size: TpvUInt32;
  Kind: TKind;
  W, H: TpvInt32;
  PNGFormat: TpvPNGPixelFormat;
  I, Count: NativeInt;
  Src16: PWord;
  Dst: PByte;

  function Load(aHeaderOnly: Boolean): Boolean;
  begin
    Result := False;
    W := 0;
    H := 0;
    case Kind of
      kBMP:  Result := LoadBMPImage(Data, Size, Image, W, H, aHeaderOnly);
      kJPEG: Result := LoadJPEGImage(Data, Size, Image, W, H, aHeaderOnly);
      kPNG:
        begin
          PNGFormat := TpvPNGPixelFormat.Unknown;
          Result := LoadPNGImage(Data, Size, Image, W, H, aHeaderOnly, PNGFormat);
        end;
    end;
    Result := Result and (W > 0) and (H > 0);
  end;

begin
  Result  := False;
  aWidth  := 0;
  aHeight := 0;
  aPixels := nil;
  if (aMaxSize <= 0) or not Assigned(aStream) or (aStream.Size < 4) or
     (aStream.Size > High(TpvUInt32)) then Exit;

  if aStream is TCustomMemoryStream then
    Data := TCustomMemoryStream(aStream).Memory
  else
  begin
    SetLength(Buf, aStream.Size);
    aStream.Position := 0;
    aStream.ReadBuffer(Buf[0], Length(Buf));
    Data := @Buf[0];
  end;
  Size := TpvUInt32(aStream.Size);

  Kind := kNone;
  if (PByte(Data)[0] = $42) and (PByte(Data)[1] = $4D) then Kind := kBMP
  else if (PByte(Data)[0] = $FF) and (PByte(Data)[1] = $D8) then Kind := kJPEG
  else if (Size >= 8) and IsPNG(PByte(Data), 8) then Kind := kPNG;
  if Kind = kNone then Exit;

  Image := nil;
  try
    try
      // The header first: an image that already fits is left alone. (The
      // BMP loader gives no size from its header alone: decode it whole.)
      if Load(True) then
      begin
        aWidth  := W;
        aHeight := H;
        if not vgFitTextureSize(aWidth, aHeight, aMaxSize) and not aEvenIfFits then Exit;
      end;
      if Image <> nil then begin FreeMem(Image); Image := nil; end;

      if not Load(False) or (Image = nil) then Exit;
      // PasVulkan's Delphi decoder swaps a non-square JPEG's sides (see
      // vgPasVulkanJPEGSizeOK): its pixels are scrambled, so not ours.
      if (Kind = kJPEG) and (W <> H) and not vgPasVulkanJPEGSizeOK then Exit;
      if (Kind = kPNG) and (PNGFormat = TpvPNGPixelFormat.R16G16B16A16) then
      begin
        // 16 bits a channel: keep the top 8, in place.
        Count := NativeInt(W) * H * 4;
        Src16 := Image;
        Dst   := Image;
        for I := 0 to Count - 1 do
        begin
          Dst^ := Byte(Src16^ shr 8);
          Inc(Src16);
          Inc(Dst);
        end;
      end
      else if (Kind = kPNG) and (PNGFormat <> TpvPNGPixelFormat.R8G8B8A8) then
        Exit;

      aWidth  := W;
      aHeight := H;
      if vgFitTextureSize(aWidth, aHeight, aMaxSize) then
        aPixels := vgShrinkTextureRGBA(Image, W, H, aWidth, aHeight)
      else if not aEvenIfFits then
        Exit
      else
      begin
        SetLength(aPixels, NativeInt(W) * H * 4);
        Move(Image^, aPixels[0], Length(aPixels));
      end;
      Result := Length(aPixels) > 0;
    except
      // A JPEG PasVulkan cannot read (progressive) raises: not ours.
      Result := False;
    end;
  finally
    if Image <> nil then FreeMem(Image);
    if not Result then
    begin
      aWidth  := 0;
      aHeight := 0;
      aPixels := nil;
    end;
    aStream.Position := 0;
  end;
end;

function vgDecodeTextureScaled(aStream: TStream; aMaxSize: Integer;
  out aWidth, aHeight: Integer; out aPixels: TBytes;
  aEvenIfFits: Boolean): Boolean;
begin
  Result := False;
  if Assigned(vgSystemTextureDecoder) then
  begin
    try
      Result := vgSystemTextureDecoder(aStream, aMaxSize, aWidth, aHeight,
                                       aPixels, aEvenIfFits);
    except
      Result := False;
    end;
    if Result then Exit;
  end;
  Result := vgDecodeTexturePascal(aStream, aMaxSize, aWidth, aHeight,
                                  aPixels, aEvenIfFits);
end;

{$IFDEF MSWINDOWS}
function vgDecodeTextureWIC(aStream: TStream; aMaxSize: Integer;
  out aWidth, aHeight: Integer; out aPixels: TBytes;
  aEvenIfFits: Boolean): Boolean;
const
  // Spelled out so the unit does not depend on which GUIDs a given Delphi
  // version's Winapi.Wincodec declares.
  NoVendor: TGUID = '{00000000-0000-0000-0000-000000000000}';
  PixelFormat32bppRGBA: TGUID = '{F5C7AD2D-6A8D-43DD-A7A8-A29935261AE9}';
var
  InitResult: HRESULT;
  Factory: IWICImagingFactory;
  Adapter: IStream;
  Decoder: IWICBitmapDecoder;
  Frame: IWICBitmapFrameDecode;
  Scaler: IWICBitmapScaler;
  Converter: IWICFormatConverter;
  Source: IWICBitmapSource;
  SrcWidth, SrcHeight, Stride: UINT;
begin
  Result  := False;
  aWidth  := 0;
  aHeight := 0;
  aPixels := nil;
  if (aMaxSize <= 0) or not Assigned(aStream) or (aStream.Size = 0) then Exit;

  // WIC is COM. Any apartment will do, so a thread already in another
  // apartment (RPC_E_CHANGED_MODE) carries on without its own CoInitialize.
  InitResult := CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
  try
    aStream.Position := 0;
    if Failed(CoCreateInstance(CLSID_WICImagingFactory, nil, CLSCTX_INPROC_SERVER,
                               IID_IWICImagingFactory, Factory)) then Exit;

    Adapter := TStreamAdapter.Create(aStream, soReference);
    if Failed(Factory.CreateDecoderFromStream(Adapter, NoVendor,
                WICDecodeMetadataCacheOnDemand, Decoder)) then Exit;
    if Failed(Decoder.GetFrame(0, Frame)) then Exit;
    if Failed(Frame.GetSize(SrcWidth, SrcHeight)) then Exit;

    aWidth  := Integer(SrcWidth);
    aHeight := Integer(SrcHeight);
    if vgFitTextureSize(aWidth, aHeight, aMaxSize) then
    begin
      if Failed(Factory.CreateBitmapScaler(Scaler)) then Exit;
      if Failed(Scaler.Initialize(Frame, UINT(aWidth), UINT(aHeight),
                                  WICBitmapInterpolationModeFant)) then Exit;
      Source := Scaler;
    end
    else if aEvenIfFits then
      Source := Frame
    else
      Exit;
    if Failed(Factory.CreateFormatConverter(Converter)) then Exit;
    if Failed(Converter.Initialize(Source, PixelFormat32bppRGBA,
                WICBitmapDitherTypeNone, nil, 0, WICBitmapPaletteTypeCustom)) then Exit;

    Stride := UINT(aWidth) * 4;
    SetLength(aPixels, NativeInt(Stride) * aHeight);
    if Failed(Converter.CopyPixels(nil, Stride, UINT(Length(aPixels)), @aPixels[0])) then
    begin
      aPixels := nil;
      Exit;
    end;
    Result := True;
  finally
    if not Result then
    begin
      aWidth  := 0;
      aHeight := 0;
    end;
    // Release every WIC object before CoUninitialize.
    Converter := nil;
    Source    := nil;
    Scaler    := nil;
    Frame     := nil;
    Decoder   := nil;
    Adapter   := nil;
    Factory   := nil;
    if Succeeded(InitResult) then CoUninitialize;
  end;
end;
{$ENDIF}

{$IFDEF MSWINDOWS}
initialization
  vgSystemTextureDecoder := vgDecodeTextureWIC;
{$ENDIF}

end.
