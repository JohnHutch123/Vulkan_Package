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
  - A tile is read back inside the frame that draws it: a TvgFrameReadback,
    registered with the linker for the capture, adds a 'Readback' pass after
    the scene that copies the frame image into a host-visible buffer, so no
    second submit and wait is needed.  If that pass did not run (the frame
    path skipped it), the tile is read with the pixel sampler instead
    (TvgPixelSampler.ReadRegion).  Either way it is converted to RGBA and
    put into the band.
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
  System.SyncObjs,
  Vulkan,
  PasVulkan.Framework,
  Vulkan_FramePasses,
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

  { One frame slot's copy of the frame image. }
  TvgReadbackSlot = record
    Buffer        : TpvVulkanBuffer;   // host visible, owned
    Size          : TVkDeviceSize;
    Sequence      : Cardinal;          // the arm it holds; 0 = nothing
    Width, Height : Integer;
    PixelInfo     : TVkFormatPixelInfo;
  end;

  { Copies the offscreen frame image (layer 0, top left aWidth x aHeight) to
    host memory inside the frame that draws it, as a declared frame pass:

      Readback := TvgFrameReadback.Create(Linker);   // registers itself
      Readback.Arm(W, H);
      ... draw a frame (DrawTile) ...
      if Readback.Ready(Frame) then Readback.ReadRows(Frame, 0, H, Pixels);
      Readback.Free;                                  // unregisters

    Free it only when no frame is being recorded or run (wait for the frame,
    then the device): a frame may be using its buffers.

    While armed, every frame whose scene is drawn adds a 'Readback' pass
    after the scene: the frame image as a transfer source (the pass list
    emits the barrier; the blit to the window that follows needs none), a
    copy into the slot's buffer, and a transfer-to-host barrier.  A frame
    that reuses the last scene clears its slot instead.  Ready says whether
    a frame's slot holds the picture drawn since the last Arm; read it only
    once that frame has finished on the GPU.  Not for stereo linkers. }
  TvgFrameReadback = class(TvgFramePassProvider)
  private
    fLinker   : TvgLinker;
    fLock     : TCriticalSection;
    fArmed    : Boolean;
    fSequence : Cardinal;
    fWidth    : Integer;
    fHeight   : Integer;
    fSlots    : TArray<TvgReadbackSlot>;
    fPasses   : Integer;
    function EnsureSlot(aFrame: TvgFrame; aBytes: TVkDeviceSize): Boolean;
    procedure RecordCopy(aFrame: TvgFrame; aCommandBuffer: TvgCommandBuffer;
                         const aSlot: TvgReadbackSlot);
  public
    constructor Create(aLinker: TvgLinker);
    destructor Destroy; override;
    procedure AddPasses(aFrame: TvgFrame; aCommandBuffer: TvgCommandBuffer;
                        aSceneReused: Boolean); override;
    { Copy the top left aWidth x aHeight of every frame drawn from now on
      (clipped to the frame image). }
    procedure Arm(aWidth, aHeight: Integer);
    procedure Disarm;
    { aFrame's slot holds a picture drawn since the last Arm. }
    function Ready(aFrame: TvgFrame): Boolean;
    { The slot's format; valid when Ready. }
    function PixelInfo(aFrame: TvgFrame): TVkFormatPixelInfo;
    { aRows rows from row aY, packed (width x BytesPerPixel a row), into
      aPixels, grown if needed.  aFrame must have finished on the GPU. }
    function ReadRows(aFrame: TvgFrame; aY, aRows: Integer; var aPixels: TBytes): Boolean;
    property Armed  : Boolean read fArmed;
    { Readback passes added so far. }
    property PassesAdded : Integer read fPasses;
  end;

const
  { The pass TvgFrameReadback adds. }
  vgReadbackPassName = 'Readback';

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

{ TvgFrameReadback }

constructor TvgFrameReadback.Create(aLinker: TvgLinker);
begin
  inherited Create;
  fLock   := TCriticalSection.Create;
  fLinker := aLinker;
  if Assigned(fLinker) then
    fLinker.AddFramePassProvider(Self);
end;

destructor TvgFrameReadback.Destroy;
var
  I : Integer;
begin
  if Assigned(fLinker) then
    fLinker.RemoveFramePassProvider(Self);
  for I := 0 to Length(fSlots) - 1 do
    FreeAndNil(fSlots[I].Buffer);
  fSlots := nil;
  fLock.Free;
  inherited;
end;

procedure TvgFrameReadback.Arm(aWidth, aHeight: Integer);
begin
  fLock.Enter;
  try
    Inc(fSequence);
    if fSequence = 0 then Inc(fSequence);   // 0 means empty
    fWidth  := aWidth;
    fHeight := aHeight;
    fArmed  := (aWidth > 0) and (aHeight > 0);
  finally
    fLock.Leave;
  end;
end;

procedure TvgFrameReadback.Disarm;
begin
  fLock.Enter;
  try
    fArmed := False;
  finally
    fLock.Leave;
  end;
end;

function TvgFrameReadback.EnsureSlot(aFrame: TvgFrame; aBytes: TVkDeviceSize): Boolean;
var
  I : Integer;
begin
  I := aFrame.FrameIndex;
  if I >= Length(fSlots) then
    SetLength(fSlots, I + 1);     // new slots start empty (zeroed)
  if Assigned(fSlots[I].Buffer) and (fSlots[I].Size >= aBytes) then
    exit(True);
  FreeAndNil(fSlots[I].Buffer);
  fSlots[I].Size     := 0;
  fSlots[I].Sequence := 0;
  fSlots[I].Buffer := TpvVulkanBuffer.Create(fLinker.ScreenDevice.VulkanDevice,
                        aBytes,
                        TVkBufferUsageFlags(VK_BUFFER_USAGE_TRANSFER_DST_BIT),
                        TVkSharingMode(VK_SHARING_MODE_EXCLUSIVE),
                        [],
                        TVkMemoryPropertyFlags(VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) or
                        TVkMemoryPropertyFlags(VK_MEMORY_PROPERTY_HOST_COHERENT_BIT),
                        0, 0, 0, 0, 0, 0, 0,
                        [TpvVulkanBufferFlag.PersistentMapped]);
  fSlots[I].Size := aBytes;
  Result := True;
end;

procedure TvgFrameReadback.AddPasses(aFrame: TvgFrame; aCommandBuffer: TvgCommandBuffer;
                                     aSceneReused: Boolean);
var
  Buf  : TvgResourceImageBuffer;
  Info : TVkFormatPixelInfo;
  W, H : Integer;
  I    : Integer;
  Slot : TvgReadbackSlot;
  P    : TvgFramePass;
begin
  if not Assigned(aFrame) or not Assigned(aFrame.FramePasses) then exit;
  fLock.Enter;
  try
    I := aFrame.FrameIndex;
    // The slot is about to hold this frame's picture, or nothing.
    if (I >= 0) and (I < Length(fSlots)) then
      fSlots[I].Sequence := 0;
    if not fArmed or aSceneReused or (I < 0) then exit;
    if not aFrame.UseImageBuffer then exit;
    Buf := aFrame.FrameImageBuffer;
    if not Assigned(Buf) or not Assigned(aFrame.FrameImage) or
       (aFrame.FrameImage.Image = VK_NULL_HANDLE) then exit;

    Info := GetVkFormatPixelInfo(GetVKFormat(Buf.Format));
    if Info.IsCompressed or (Info.BytesPerPixel <= 0) then exit;
    W := Min(fWidth,  Integer(Buf.ImageWidth));
    H := Min(fHeight, Integer(Buf.ImageHeight));
    if (W <= 0) or (H <= 0) then exit;

    if not EnsureSlot(aFrame, TVkDeviceSize(W) * TVkDeviceSize(H) *
                              TVkDeviceSize(Info.BytesPerPixel)) then exit;
    fSlots[I].Sequence  := fSequence;
    fSlots[I].Width     := W;
    fSlots[I].Height    := H;
    fSlots[I].PixelInfo := Info;
    Slot := fSlots[I];
    Inc(fPasses);
  finally
    fLock.Leave;
  end;

  P := aFrame.FramePasses.AddPass(vgReadbackPassName,
         procedure(aPass: TvgFramePass)
         begin
           RecordCopy(aFrame, aCommandBuffer, Slot);
         end);
  P.UseImage(aFrame.FrameImage, iuTransferSrc);
end;

procedure TvgFrameReadback.RecordCopy(aFrame: TvgFrame; aCommandBuffer: TvgCommandBuffer;
                                      const aSlot: TvgReadbackSlot);
var
  Region      : TVkBufferImageCopy;
  HostBarrier : TVkBufferMemoryBarrier;
begin
  FillChar(Region, SizeOf(Region), 0);
  Region.bufferOffset                    := 0;
  Region.bufferRowLength                 := 0;   // packed
  Region.bufferImageHeight               := 0;
  Region.imageSubresource.aspectMask     := TVkImageAspectFlags(VK_IMAGE_ASPECT_COLOR_BIT);
  Region.imageSubresource.mipLevel       := 0;
  Region.imageSubresource.baseArrayLayer := 0;
  Region.imageSubresource.layerCount     := 1;
  Region.imageExtent.width               := aSlot.Width;
  Region.imageExtent.height              := aSlot.Height;
  Region.imageExtent.depth               := 1;
  aCommandBuffer.CmdCopyImageToBuffer(aFrame.FrameImage.Image,
                                      VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                      aSlot.Buffer.Handle, 1, @Region);

  // The frame's fence does not make the copy visible to the host by itself.
  FillChar(HostBarrier, SizeOf(HostBarrier), 0);
  HostBarrier.sType               := VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER;
  HostBarrier.srcAccessMask       := TVkAccessFlags(VK_ACCESS_TRANSFER_WRITE_BIT);
  HostBarrier.dstAccessMask       := TVkAccessFlags(VK_ACCESS_HOST_READ_BIT);
  HostBarrier.srcQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
  HostBarrier.dstQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
  HostBarrier.buffer              := aSlot.Buffer.Handle;
  HostBarrier.offset              := 0;
  HostBarrier.size                := VK_WHOLE_SIZE;
  aCommandBuffer.CmdPipelineBarrier(TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT),
                                    TVkPipelineStageFlags(VK_PIPELINE_STAGE_HOST_BIT),
                                    0, 0, nil, 1, @HostBarrier, 0, nil);
end;

function TvgFrameReadback.Ready(aFrame: TvgFrame): Boolean;
var
  I : Integer;
begin
  Result := False;
  if not Assigned(aFrame) then exit;
  fLock.Enter;
  try
    I := aFrame.FrameIndex;
    Result := (I >= 0) and (I < Length(fSlots)) and Assigned(fSlots[I].Buffer) and
              (fSlots[I].Sequence <> 0) and (fSlots[I].Sequence = fSequence);
  finally
    fLock.Leave;
  end;
end;

function TvgFrameReadback.PixelInfo(aFrame: TvgFrame): TVkFormatPixelInfo;
begin
  Result := Default(TVkFormatPixelInfo);
  if not Ready(aFrame) then exit;
  fLock.Enter;
  try
    Result := fSlots[aFrame.FrameIndex].PixelInfo;
  finally
    fLock.Leave;
  end;
end;

function TvgFrameReadback.ReadRows(aFrame: TvgFrame; aY, aRows: Integer;
                                   var aPixels: TBytes): Boolean;
var
  Slot     : TvgReadbackSlot;
  RowBytes : TVkDeviceSize;
  Bytes    : TVkDeviceSize;
begin
  Result := False;
  if not Ready(aFrame) then exit;
  fLock.Enter;
  try
    Slot := fSlots[aFrame.FrameIndex];
  finally
    fLock.Leave;
  end;
  if (aY < 0) or (aRows <= 0) or (aY + aRows > Slot.Height) then exit;
  RowBytes := TVkDeviceSize(Slot.Width) * TVkDeviceSize(Slot.PixelInfo.BytesPerPixel);
  Bytes    := RowBytes * TVkDeviceSize(aRows);
  if TVkDeviceSize(Length(aPixels)) < Bytes then
    SetLength(aPixels, Integer(Bytes));
  Slot.Buffer.FetchData(aPixels[0], RowBytes * TVkDeviceSize(aY), Bytes);
  Result := True;
end;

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
  else if aLinker.Renderer.GetHUDCamera = nil then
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
  Readback   : TvgFrameReadback;
  Info       : TVkFormatPixelInfo;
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
  Readback := TvgFrameReadback.Create(aLinker);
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

        Readback.Arm(W, H);
        Frame := DrawTile(aLinker, aError);
        Readback.Disarm;
        if not Assigned(Frame) then exit;

        // Copied inside the frame by its Readback pass: convert and go on.
        if Readback.Ready(Frame) then
        begin
          Info      := Readback.PixelInfo(Frame);
          StripRows := Max(1, vgCaptureStripBytes div (W * Info.BytesPerPixel));
          SY := 0;
          while SY < H do
          begin
            SH := Min(StripRows, H - SY);
            if not Readback.ReadRows(Frame, SY, SH, Tile) then
            begin
              aError := 'The frame image could not be read back.';
              exit;
            end;
            for R := 0 to SH - 1 do
              if not vgPixelsToRGBA(Info.Kind, @Tile[R * W * Info.BytesPerPixel],
                                    @Band[((SY + R) * aWidth + X) * 4], W) then
              begin
                aError := 'The window''s image format cannot be captured.';
                exit;
              end;
            Inc(SY, SH);
          end;
          continue;
        end;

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
    // No frame may still be adding its pass or copying into the buffers.
    aLinker.RemoveFramePassProvider(Readback);
    WaitForFrame(aLinker);
    aLinker.ScreenDevice.WaitIdle;
    Readback.Free;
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
