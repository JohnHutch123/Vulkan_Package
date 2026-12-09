unit Vulkan_CaptureMath;

{ Paper, scale and tiling arithmetic for printing a scene, and a small PNG
  writer.  Public Vulkan Package, zlib licence.

  Needs no Vulkan, so a page layout can use it without a device:

  - Model units and drawing scales: how many paper millimetres one model unit
    is at 1:N (vgMmPerModelUnit), and the largest standard scale that fits a
    model in a viewport (vgFitStandardScale).
  - Print resolution: paper millimetres to pixels at a dpi (vgPixelsForMm).
  - Tiling: a picture larger than the image a window draws into is drawn as
    tiles of that image's size (vgTileLayout, vgTileWindow).  Each tile's
    window goes to TvgCamera.SetCaptureWindow.
  - TvgPNGWriter: 8-bit RGBA PNG, written a band of rows at a time, so a
    sheet at print resolution never has to be held whole.

  The capture itself, which needs a linker, is in Vulkan_Capture. }

interface

{$INCLUDE VulkanPackage.inc}

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.ZLib;

type
  { The length one model unit stands for. }
  TvgModelUnits = (muMillimetre, muCentimetre, muMetre, muInch, muFoot);

  { How a picture of Width x Height pixels is cut into tiles of
    TileWidth x TileHeight: Columns x Rows of them, the last column and row
    overhanging the picture when it is not a whole number of tiles. }
  TvgTileLayout = record
    Width, Height         : Integer;
    TileWidth, TileHeight : Integer;
    Columns, Rows         : Integer;
    function TileCount: Integer;
    { Pixel rectangle of tile aColumn, aRow inside the picture, clipped to
      it: left, top, width, height. }
    procedure TileRect(aColumn, aRow: Integer; out aX, aY, aW, aH: Integer);
  end;

  { Writes an 8-bit RGBA PNG to a stream, rows top to bottom, in as many
    calls as the caller likes.  The compressed data is held until Finish
    writes it as one IDAT chunk, so memory is the compressed size, not the
    picture's. }
  TvgPNGWriter = class
  private
    fDest       : TStream;
    fWidth      : Integer;
    fHeight     : Integer;
    fRowsDone   : Integer;
    fIDAT       : TMemoryStream;
    fZip        : TZCompressionStream;
    procedure WriteChunk(const aType: AnsiString; aData: PByte; aSize: Integer);
  public
    { Starts the file: signature and header.  aDest is not owned. }
    constructor Create(aDest: TStream; aWidth, aHeight: Integer);
    destructor Destroy; override;
    { aRows rows of aWidth * 4 bytes each, RGBA, top row first. }
    procedure AddRows(const aRGBA: TBytes; aRows: Integer); overload;
    procedure AddRows(aRGBA: PByte; aRows: Integer); overload;
    { Writes the image data and the end chunk.  Raises if fewer rows than
      the height were added. }
    procedure Finish;
    property RowsDone: Integer read fRowsDone;
  end;

{ Millimetres in one aUnits. }
function vgModelUnitToMm(aUnits: TvgModelUnits): Double;

{ Paper millimetres for one model unit at a scale of 1 : aScaleDenominator.
  A model in metres at 1:50 is 1000 / 50 = 20 mm per unit.  A denominator
  below 1 enlarges: 0.5 is 2:1. }
function vgMmPerModelUnit(aUnits: TvgModelUnits; aScaleDenominator: Double): Double;

{ The smallest standard scale denominator (so the largest drawing) at which a
  model aModelWidth x aModelHeight, in aUnits, fits a viewport
  aViewWidthMm x aViewHeightMm.  Standard scales are 1, 2 and 5 times a power
  of ten, and 2.5 times one from 1:25 up (1:25, 1:250 ...), down to 100:1.
  Returns 1 for an empty model or viewport. }
function vgFitStandardScale(aModelWidth, aModelHeight: Double; aUnits: TvgModelUnits;
                            aViewWidthMm, aViewHeightMm: Double): Double;

{ "1:50", "2:1", "1:1". }
function vgScaleText(aScaleDenominator: Double): string;

{ aMm of paper at aDpi dots per inch, in whole pixels (at least 1). }
function vgPixelsForMm(aMm, aDpi: Double): Integer;

{ Cuts aWidth x aHeight into tiles of aTileWidth x aTileHeight. }
function vgTileLayout(aWidth, aHeight, aTileWidth, aTileHeight: Integer): TvgTileLayout;

{ The window that draws tile aColumn, aRow, as fractions of the whole
  picture for TvgCamera.SetCaptureWindow: 0,0 at the top left.  Covers the
  full tile, so for an overhanging tile Right or Bottom is past 1 and the
  picture's part is the tile's top left. }
procedure vgTileWindow(const aLayout: TvgTileLayout; aColumn, aRow: Integer;
                       out aLeft, aTop, aRight, aBottom: Double);

{ Writes aRGBA (aWidth * aHeight * 4 bytes, top row first) as a PNG. }
procedure vgSaveRGBAToPNG(const aFileName: string; aWidth, aHeight: Integer;
                          const aRGBA: TBytes);

implementation

var
  CRCTable      : array[0..255] of Cardinal;
  CRCTableReady : Boolean = False;

procedure MakeCRCTable;
var
  N, K : Integer;
  C    : Cardinal;
begin
  for N := 0 to 255 do
  begin
    C := Cardinal(N);
    for K := 0 to 7 do
      if (C and 1) <> 0 then
        C := $EDB88320 xor (C shr 1)
      else
        C := C shr 1;
    CRCTable[N] := C;
  end;
  CRCTableReady := True;
end;

function UpdateCRC(aCRC: Cardinal; aData: PByte; aSize: Integer): Cardinal;
var
  I : Integer;
begin
  if not CRCTableReady then MakeCRCTable;
  Result := aCRC;
  for I := 0 to aSize - 1 do
  begin
    Result := CRCTable[(Result xor aData^) and $FF] xor (Result shr 8);
    Inc(aData);
  end;
end;

procedure PutBE32(var aBuf: array of Byte; aAt: Integer; aValue: Cardinal);
begin
  aBuf[aAt]     := Byte(aValue shr 24);
  aBuf[aAt + 1] := Byte(aValue shr 16);
  aBuf[aAt + 2] := Byte(aValue shr 8);
  aBuf[aAt + 3] := Byte(aValue);
end;

{ TvgTileLayout }

function TvgTileLayout.TileCount: Integer;
begin
  Result := Columns * Rows;
end;

procedure TvgTileLayout.TileRect(aColumn, aRow: Integer; out aX, aY, aW, aH: Integer);
begin
  aX := aColumn * TileWidth;
  aY := aRow * TileHeight;
  aW := Min(TileWidth,  Width  - aX);
  aH := Min(TileHeight, Height - aY);
  if aW < 0 then aW := 0;
  if aH < 0 then aH := 0;
end;

{ Units and scales }

function vgModelUnitToMm(aUnits: TvgModelUnits): Double;
begin
  case aUnits of
    muMillimetre : Result := 1;
    muCentimetre : Result := 10;
    muMetre      : Result := 1000;
    muInch       : Result := 25.4;
    muFoot       : Result := 304.8;
  else
    Result := 1;
  end;
end;

function vgMmPerModelUnit(aUnits: TvgModelUnits; aScaleDenominator: Double): Double;
begin
  if aScaleDenominator <= 0 then aScaleDenominator := 1;
  Result := vgModelUnitToMm(aUnits) / aScaleDenominator;
end;

function vgFitStandardScale(aModelWidth, aModelHeight: Double; aUnits: TvgModelUnits;
                            aViewWidthMm, aViewHeightMm: Double): Double;
const
  Steps : array[0..3] of Double = (1, 2, 2.5, 5);
var
  Need, Decade, S : Double;
  I               : Integer;
begin
  Result := 1;
  if (aViewWidthMm <= 0) or (aViewHeightMm <= 0) then exit;
  aModelWidth  := Abs(aModelWidth);
  aModelHeight := Abs(aModelHeight);
  if (aModelWidth = 0) and (aModelHeight = 0) then exit;

  // The denominator that makes the binding side fit exactly.
  Need := Max(aModelWidth  * vgModelUnitToMm(aUnits) / aViewWidthMm,
              aModelHeight * vgModelUnitToMm(aUnits) / aViewHeightMm);

  Decade := 0.01;              // 100:1 is the largest enlargement offered
  while Decade < 1E12 do
  begin
    for I := Low(Steps) to High(Steps) do
    begin
      // 2.5 only from 1:25 up: 1:2.5 and 4:1 are not drawing scales.
      if (Steps[I] = 2.5) and (Decade < 10) then continue;
      S := Steps[I] * Decade;
      // A hair of tolerance so an exact fit is not pushed to the next scale
      // by rounding.
      if S >= Need * (1 - 1E-9) then
        exit(S);
    end;
    Decade := Decade * 10;
  end;
  Result := Need;
end;

function vgScaleText(aScaleDenominator: Double): string;
var
  FS : TFormatSettings;
begin
  FS := TFormatSettings.Create;
  FS.DecimalSeparator := '.';
  if aScaleDenominator <= 0 then
    Result := '1:1'
  else if aScaleDenominator >= 1 then
    Result := '1:' + FloatToStrF(aScaleDenominator, ffGeneral, 12, 0, FS)
  else
    Result := FloatToStrF(1 / aScaleDenominator, ffGeneral, 12, 0, FS) + ':1';
end;

function vgPixelsForMm(aMm, aDpi: Double): Integer;
begin
  Result := Round(aMm / 25.4 * aDpi);
  if Result < 1 then Result := 1;
end;

{ Tiling }

function vgTileLayout(aWidth, aHeight, aTileWidth, aTileHeight: Integer): TvgTileLayout;
begin
  Result.Width      := Max(0, aWidth);
  Result.Height     := Max(0, aHeight);
  Result.TileWidth  := Max(1, aTileWidth);
  Result.TileHeight := Max(1, aTileHeight);
  Result.Columns    := (Result.Width  + Result.TileWidth  - 1) div Result.TileWidth;
  Result.Rows       := (Result.Height + Result.TileHeight - 1) div Result.TileHeight;
end;

procedure vgTileWindow(const aLayout: TvgTileLayout; aColumn, aRow: Integer;
                       out aLeft, aTop, aRight, aBottom: Double);
begin
  if (aLayout.Width <= 0) or (aLayout.Height <= 0) then
  begin
    aLeft := 0; aTop := 0; aRight := 1; aBottom := 1;
    exit;
  end;
  aLeft   := (aColumn * aLayout.TileWidth) / aLayout.Width;
  aRight  := ((aColumn + 1) * aLayout.TileWidth) / aLayout.Width;
  aTop    := (aRow * aLayout.TileHeight) / aLayout.Height;
  aBottom := ((aRow + 1) * aLayout.TileHeight) / aLayout.Height;
end;

{ TvgPNGWriter }

constructor TvgPNGWriter.Create(aDest: TStream; aWidth, aHeight: Integer);
const
  Signature : array[0..7] of Byte = ($89, $50, $4E, $47, $0D, $0A, $1A, $0A);
var
  Header : array[0..12] of Byte;
begin
  inherited Create;
  if (aWidth <= 0) or (aHeight <= 0) then
    raise EArgumentException.Create('PNG size must be positive');
  fDest   := aDest;
  fWidth  := aWidth;
  fHeight := aHeight;

  fDest.WriteBuffer(Signature, SizeOf(Signature));
  PutBE32(Header, 0, Cardinal(aWidth));
  PutBE32(Header, 4, Cardinal(aHeight));
  Header[8]  := 8;   // bits per channel
  Header[9]  := 6;   // RGBA
  Header[10] := 0;   // deflate
  Header[11] := 0;   // adaptive filtering (each row says None)
  Header[12] := 0;   // not interlaced
  WriteChunk('IHDR', @Header[0], SizeOf(Header));

  fIDAT := TMemoryStream.Create;
  fZip  := TZCompressionStream.Create(fIDAT, zcDefault);
end;

destructor TvgPNGWriter.Destroy;
begin
  fZip.Free;
  fIDAT.Free;
  inherited;
end;

procedure TvgPNGWriter.WriteChunk(const aType: AnsiString; aData: PByte; aSize: Integer);
var
  Len  : array[0..3] of Byte;
  Tail : array[0..3] of Byte;
  CRC  : Cardinal;
begin
  PutBE32(Len, 0, Cardinal(aSize));
  fDest.WriteBuffer(Len, 4);
  fDest.WriteBuffer(aType[1], 4);
  CRC := UpdateCRC($FFFFFFFF, PByte(@aType[1]), 4);
  if aSize > 0 then
  begin
    fDest.WriteBuffer(aData^, aSize);
    CRC := UpdateCRC(CRC, aData, aSize);
  end;
  PutBE32(Tail, 0, CRC xor $FFFFFFFF);
  fDest.WriteBuffer(Tail, 4);
end;

procedure TvgPNGWriter.AddRows(const aRGBA: TBytes; aRows: Integer);
begin
  if aRows <= 0 then exit;
  if Length(aRGBA) < aRows * fWidth * 4 then
    raise EArgumentException.Create('PNG rows: buffer too small');
  AddRows(PByte(@aRGBA[0]), aRows);
end;

procedure TvgPNGWriter.AddRows(aRGBA: PByte; aRows: Integer);
var
  Filter : Byte;
  R      : Integer;
begin
  if not Assigned(fZip) then
    raise EInvalidOpError.Create('PNG already finished');
  if fRowsDone + aRows > fHeight then
    raise EArgumentException.Create('PNG rows: more rows than the height');
  Filter := 0;
  for R := 0 to aRows - 1 do
  begin
    fZip.WriteBuffer(Filter, 1);
    fZip.WriteBuffer(aRGBA^, fWidth * 4);
    Inc(aRGBA, fWidth * 4);
  end;
  Inc(fRowsDone, aRows);
end;

procedure TvgPNGWriter.Finish;
begin
  if not Assigned(fZip) then exit;
  if fRowsDone <> fHeight then
    raise EInvalidOpError.CreateFmt('PNG has %d of %d rows', [fRowsDone, fHeight]);
  FreeAndNil(fZip);          // flushes the deflate stream into fIDAT
  WriteChunk('IDAT', PByte(fIDAT.Memory), Integer(fIDAT.Size));
  WriteChunk('IEND', nil, 0);
end;

procedure vgSaveRGBAToPNG(const aFileName: string; aWidth, aHeight: Integer;
                          const aRGBA: TBytes);
var
  FS     : TFileStream;
  Writer : TvgPNGWriter;
begin
  FS := TFileStream.Create(aFileName, fmCreate);
  try
    Writer := TvgPNGWriter.Create(FS, aWidth, aHeight);
    try
      Writer.AddRows(aRGBA, aHeight);
      Writer.Finish;
    finally
      Writer.Free;
    end;
  finally
    FS.Free;
  end;
end;

end.
