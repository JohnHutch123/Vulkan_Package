unit Vulkan_Capture;

{ High-resolution capture of what a linker draws, for print or an image file.
  Public Vulkan Package, zlib licence.

  vgCaptureScene draws the linker's scene again, offscreen, at any size -
  far beyond the window and the device's largest image - and hands the
  picture back a band of rows at a time, as 8-bit RGBA:

  - The linker must draw offscreen (RenderTarget = RT_FRAME), in mono.  Its
    frame image (window size x FrameResolution) is the tile size.
  - The picture is cut into tiles of that size (vgTileLayout).  Each tile is
    drawn by narrowing the active camera to its part of the picture
    (TvgCamera.SetCaptureWindow): the camera keeps the WHOLE picture's shape,
    so tiles meet without seams, perspective or orthographic, and culling and
    level of detail follow each tile.
  - A tile is read back through the frame image's pixel sampler path
    (TvgPixelSampler.ReadRegion), converted to RGBA and put into the band.
    The band - full width, one tile high - goes to aBandProc, then is reused,
    so peak memory is one band however big the sheet: picture width x
    frame image height x 4 bytes (about 43 MB for an A1 sheet at 300 dpi
    from a 1080 pixel high window).  A big FrameResolution makes taller
    bands and fewer tiles.
  - The HUD and crosshair are drawn onto the window, not the frame image, so
    they are not in the picture.  The background is the window's clear
    colour; set it (white, usually, for paper) before capturing.

  Each tile is a normal frame, so the window shows the tiles going by; it is
  redrawn as it was at the end.  Call from the main thread.  With
  Linker.UseThread the capture waits for each frame, running queued
  synchronisation (CheckSynchronize) while it does.

  Paper, scale and tile arithmetic, and the PNG writer, are in
  Vulkan_CaptureMath, which needs no Vulkan. }

interface

{$INCLUDE VulkanPackage.inc}

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.Diagnostics,
  Vulkan_PixelInfo,
  Vulkan_Components_Lookups,
  Vulkan_Components_Camera,
  Vulkan_Components,
  Vulkan_CaptureMath;

type
  { One band of the picture: aHeight rows starting at row aTop, aWidth
    pixels each, RGBA, 4 bytes a pixel, top row first.  aRGBA may be longer
    than aWidth * aHeight * 4; it is reused for the next band, so copy what
    is kept. }
  TvgCaptureBandProc = reference to procedure(aTop, aWidth, aHeight: Integer;
                                              const aRGBA: TBytes);

const
  { How long one tile's frame may take before the capture gives up. }
  vgCaptureFrameTimeoutMs = 30000;
  { Most bytes read back from the GPU at a time. }
  vgCaptureStripBytes     = 16 * 1024 * 1024;

{ Draws the linker's scene at aWidth x aHeight pixels, band by band - see the
  unit comment.  False, with the reason in aError, if the linker cannot be
  captured or a tile could not be drawn; bands already delivered stay
  delivered. }
function vgCaptureScene(aLinker: TvgLinker; aWidth, aHeight: Integer;
                        const aBandProc: TvgCaptureBandProc;
                        out aError: string): Boolean;

{ The same into one RGBA buffer (aWidth * aHeight * 4 bytes).  Mind the size:
  an A1 sheet at 300 dpi is about 280 MB; prefer the banded call for print. }
function vgCaptureSceneToRGBA(aLinker: TvgLinker; aWidth, aHeight: Integer;
                              out aRGBA: TBytes; out aError: string): Boolean;

{ The same straight into a PNG file, band by band. }
function vgCaptureSceneToPNG(aLinker: TvgLinker; aWidth, aHeight: Integer;
                             const aFileName: string; out aError: string): Boolean;

{ True when aLinker can be captured now; otherwise False with the reason. }
function vgCanCaptureScene(aLinker: TvgLinker; out aError: string): Boolean;

{ aCount pixels of aKind at aSource to RGBA at aDest, opaque.  8-bit RGBA and
  BGRA and the 10-bit packed formats a swapchain may use.  False for any
  other format. }
function vgPixelsToRGBA(aKind: TvgPixelKind; aSource, aDest: PByte; aCount: Integer): Boolean;

implementation

function vgPixelsToRGBA(aKind: TvgPixelKind; aSource, aDest: PByte; aCount: Integer): Boolean;
var
  I : Integer;
  P : Cardinal;

  function Ten(aBits: Cardinal): Byte;
  begin
    Result := Byte(((aBits and $3FF) * 255 + 511) div 1023);
  end;

begin
  Result := True;
  case aKind of
    pkR8G8B8A8, pkR8G8B8A8_UINT:
      for I := 0 to aCount - 1 do
      begin
        aDest[0] := aSource[0];
        aDest[1] := aSource[1];
        aDest[2] := aSource[2];
        aDest[3] := 255;
        Inc(aSource, 4);
        Inc(aDest, 4);
      end;
    pkB8G8R8A8, pkB8G8R8A8_UINT:
      for I := 0 to aCount - 1 do
      begin
        aDest[0] := aSource[2];
        aDest[1] := aSource[1];
        aDest[2] := aSource[0];
        aDest[3] := 255;
        Inc(aSource, 4);
        Inc(aDest, 4);
      end;
    pkA2R10G10B10, pkA2R10G10B10_UINT:     // B in the low bits
      for I := 0 to aCount - 1 do
      begin
        P := PCardinal(aSource)^;
        aDest[0] := Ten(P shr 20);
        aDest[1] := Ten(P shr 10);
        aDest[2] := Ten(P);
        aDest[3] := 255;
        Inc(aSource, 4);
        Inc(aDest, 4);
      end;
    pkA2B10G10R10, pkA2B10G10R10_UINT:     // R in the low bits
      for I := 0 to aCount - 1 do
      begin
        P := PCardinal(aSource)^;
        aDest[0] := Ten(P);
        aDest[1] := Ten(P shr 10);
        aDest[2] := Ten(P shr 20);
        aDest[3] := 255;
        Inc(aSource, 4);
        Inc(aDest, 4);
      end;
  else
    Result := False;
  end;
end;

function vgCanCaptureScene(aLinker: TvgLinker; out aError: string): Boolean;
begin
  Result := False;
  if not Assigned(aLinker) then
    aError := 'No linker.'
  else if not aLinker.Active then
    aError := 'The linker is not active.'
  else if aLinker.RenderTarget <> RT_FRAME then
    aError := 'The linker must draw offscreen: set RenderTarget to RT_FRAME.'
  else if aLinker.StereoActive then
    aError := 'A stereo linker cannot be captured; turn Stereo off.'
  else if not Assigned(aLinker.Renderer) or not aLinker.Renderer.Active then
    aError := 'The linker has no active renderer.'
  else if not Assigned(aLinker.Renderer.GetHUDCamera()) then
    aError := 'The renderer has no active camera.'
  else if (aLinker.RenderWidth = 0) or (aLinker.RenderHeight = 0) then
    aError := 'The window has no size.'
  else
  begin
    aError := '';
    Result := True;
  end;
end;

{ Waits until the linker has finished the frame it is drawing. }
function WaitForFrame(aLinker: TvgLinker): Boolean;
var
  SW : TStopwatch;
begin
  SW := TStopwatch.StartNew;
  while aLinker.IsRendering do
  begin
    if SW.ElapsedMilliseconds > vgCaptureFrameTimeoutMs then
      exit(False);
    if TThread.CurrentThread.ThreadID = MainThreadID then
      CheckSynchronize(5)
    else
      Sleep(5);
  end;
  Result := True;
end;

{ Draws one frame with the camera as it is now and returns the frame that
  holds it, idle.  Nil if no frame got drawn: the swapchain was being
  rebuilt, the window could not take an image, or the frame timed out.  The
  first two are retried. }
function DrawTile(aLinker: TvgLinker; out aError: string): TvgFrame;
var
  Attempt : Integer;
  F       : TvgFrame;
begin
  Result := nil;
  for Attempt := 1 to 3 do
  begin
    if not WaitForFrame(aLinker) then
    begin
      aError := 'The renderer did not finish a frame.';
      exit;
    end;
    aLinker.FlagALLFrameRebuild;
    aLinker.TriggerWindowRepaint;
    if not WaitForFrame(aLinker) then
    begin
      aError := 'The renderer did not finish a frame.';
      exit;
    end;
    aLinker.ScreenDevice.WaitIdle;

    // The frame just drawn is the one just presented.  Its RenderNeeded
    // was set above and is cleared only when the scene is drawn into it.
    F := aLinker.Frame[aLinker.PresentFrameIndex];
    if Assigned(F) and F.UseImageBuffer and Assigned(F.FrameImageBuffer) and
       not F.RenderNeeded then
      exit(F);
  end;
  aError := 'The window did not draw the tile (is it minimised?).';
end;

function vgCaptureScene(aLinker: TvgLinker; aWidth, aHeight: Integer;
                        const aBandProc: TvgCaptureBandProc;
                        out aError: string): Boolean;
var
  Cam        : TvgCamera;
  Layout     : TvgTileLayout;
  Samplers   : array of TvgPixelSampler;
  Sampler    : TvgPixelSampler;
  Frame      : TvgFrame;
  Band, Tile : TBytes;
  Row, Col   : Integer;
  X, Y, W, H : Integer;
  R          : Integer;
  L, T, Rt, B: Double;
  BandRows   : Integer;
  StripRows  : Integer;
  SY, SH     : Integer;
  I          : Integer;
begin
  Result := False;
  aError := '';
  if (aWidth <= 0) or (aHeight <= 0) then
  begin
    aError := 'The picture has no size.';
    exit;
  end;
  if not vgCanCaptureScene(aLinker, aError) then exit;

  Cam    := aLinker.Renderer.GetHUDCamera;
  Layout := vgTileLayout(aWidth, aHeight, aLinker.RenderWidth, aLinker.RenderHeight);
  SetLength(Samplers, 0);
  SetLength(Band, aWidth * Min(Layout.TileHeight, aHeight) * 4);
  try
    for Row := 0 to Layout.Rows - 1 do
    begin
      BandRows := 0;
      for Col := 0 to Layout.Columns - 1 do
      begin
        Layout.TileRect(Col, Row, X, Y, W, H);
        BandRows := H;

        vgTileWindow(Layout, Col, Row, L, T, Rt, B);
        Cam.SetCaptureWindow(aWidth / aHeight, L, T, Rt, B);

        Frame := DrawTile(aLinker, aError);
        if not Assigned(Frame) then exit;

        // One sampler per frame slot, made when first needed: each reads its
        // own slot's frame image on the queue that drew it.
        if Frame.FrameIndex >= Length(Samplers) then
        begin
          I := Length(Samplers);
          SetLength(Samplers, Frame.FrameIndex + 1);
          while I < Length(Samplers) do
          begin
            Samplers[I] := nil;
            Inc(I);
          end;
        end;
        Sampler := Samplers[Frame.FrameIndex];
        if not Assigned(Sampler) then
        begin
          Sampler              := TvgPixelSampler.Create;
          Samplers[Frame.FrameIndex] := Sampler;
          Sampler.SourceBuffer := Frame.FrameImageBuffer;
          Sampler.FrameIndex   := Frame.FrameIndex;
          Sampler.Active       := True;
        end;

        // Read back in strips, so the staging buffer stays small however
        // big the frame image is, and into the band row by row: the tile's
        // rows are W pixels wide.
        StripRows := Max(1, vgCaptureStripBytes div (W * 4));
        SY := 0;
        while SY < H do
        begin
          SH := Min(StripRows, H - SY);
          if not Sampler.ReadRegion(0, SY, W, SH, Tile) then
          begin
            aError := 'The frame image could not be read back.';
            exit;
          end;
          for R := 0 to SH - 1 do
            if not vgPixelsToRGBA(Sampler.PixelInfo.Kind,
                                  @Tile[R * W * Sampler.PixelInfo.BytesPerPixel],
                                  @Band[((SY + R) * aWidth + X) * 4], W) then
            begin
              aError := 'The window''s image format cannot be captured.';
              exit;
            end;
          Inc(SY, SH);
        end;
      end;

      if Assigned(aBandProc) then
        aBandProc(Row * Layout.TileHeight, aWidth, BandRows, Band);
    end;
    Result := True;
  finally
    for I := 0 to Length(Samplers) - 1 do
      if Assigned(Samplers[I]) then
      begin
        Samplers[I].Active := False;
        Samplers[I].Free;
      end;
    Cam.ClearCaptureWindow;
    aLinker.FlagALLFrameRebuild;
    aLinker.TriggerWindowRepaint;
  end;
end;

function vgCaptureSceneToRGBA(aLinker: TvgLinker; aWidth, aHeight: Integer;
                              out aRGBA: TBytes; out aError: string): Boolean;
var
  Pixels : TBytes;
begin
  aRGBA := nil;
  if (aWidth <= 0) or (aHeight <= 0) then
  begin
    aError := 'The picture has no size.';
    exit(False);
  end;
  SetLength(Pixels, aWidth * aHeight * 4);
  Result := vgCaptureScene(aLinker, aWidth, aHeight,
    procedure(aTop, aBandWidth, aBandHeight: Integer; const aBand: TBytes)
    begin
      Move(aBand[0], Pixels[aTop * aBandWidth * 4], aBandWidth * aBandHeight * 4);
    end, aError);
  if Result then
    aRGBA := Pixels;
end;

function vgCaptureSceneToPNG(aLinker: TvgLinker; aWidth, aHeight: Integer;
                             const aFileName: string; out aError: string): Boolean;
var
  FS     : TFileStream;
  Writer : TvgPNGWriter;
begin
  Result := False;
  if not vgCanCaptureScene(aLinker, aError) then exit;
  if (aWidth <= 0) or (aHeight <= 0) then
  begin
    aError := 'The picture has no size.';
    exit;
  end;
  FS := TFileStream.Create(aFileName, fmCreate);
  try
    Writer := TvgPNGWriter.Create(FS, aWidth, aHeight);
    try
      Result := vgCaptureScene(aLinker, aWidth, aHeight,
        procedure(aTop, aBandWidth, aBandHeight: Integer; const aBand: TBytes)
        begin
          Writer.AddRows(aBand, aBandHeight);
        end, aError);
      if Result then
        Writer.Finish;
    finally
      Writer.Free;
    end;
  finally
    FS.Free;
  end;
end;

end.
