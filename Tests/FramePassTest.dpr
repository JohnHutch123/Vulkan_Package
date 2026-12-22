program FramePassTest;

{$APPTYPE CONSOLE}

{ The frame as passes (Vulkan_FramePasses), with no Vulkan device: the
  barriers are handed to a callback, so what the pass list would record can
  be checked barrier by barrier.

    - the use table (layouts, stages, access);
    - when a barrier is needed and when it is not: a layout change, a write
      to order after, a read after a read, the same use asked for twice;
    - discard (from UNDEFINED), queue-family transfers, Assume, MarkUsed;
    - one batched barrier per pass, disabled passes skipped, passes run in
      order with their timing callback first;
    - the check that every read has an earlier writer, naming pass and image;
    - today's frame on the main paths, recorded the way TvgFrame and the
      render engine record it: offscreen + dynamic rendering + HUD, screen +
      dynamic rendering + HUD, screen + classic render pass + HUD, and a
      frame that reuses the last offscreen render;
    - the Shadow pass: the shadow map drawn as a depth attachment, then
      read by the scene, and left resting where a frame without a shadow
      pass reads it with no barrier at all. }

uses
  System.SysUtils,
  System.Generics.Collections,
  Vulkan,
  Vulkan_FramePasses;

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

// ---------------------------------------------------------------------------
// A recorder standing in for a command buffer.

type
  TCall = record
    Src, Dst : TVkPipelineStageFlags;
    Barriers : TArray<TVkImageMemoryBarrier>;
    Tag      : string;               //the pass running, or what the test said
  end;

var
  Calls   : TList<TCall>;
  CurTag  : string;
  Order   : string;

function Recorder: TvgBarrierEmit;
begin
  Result := procedure(aSrc, aDst: TVkPipelineStageFlags; aCount: Integer; aBarriers: PVkImageMemoryBarrier)
            var
              C : TCall;
              I : Integer;
              P : PVkImageMemoryBarrier;
            begin
              C.Src := aSrc;
              C.Dst := aDst;
              C.Tag := CurTag;
              SetLength(C.Barriers, aCount);
              P := aBarriers;
              for I := 0 to aCount - 1 do
              begin
                C.Barriers[I] := P^;
                Inc(P);
              end;
              Calls.Add(C);
            end;
end;

function OnPass: TvgPassBegin;
begin
  Result := procedure(aPass: TvgFramePass)
            begin
              CurTag := aPass.Name;
              Order  := Order + aPass.Name + ';';
            end;
end;

procedure ResetLog;
begin
  Calls.Clear;
  CurTag := '';
  Order  := '';
end;

const
  IMG_SWAP  = TVkImage(1001);
  IMG_FRAME = TVkImage(2002);
  IMG_DEPTH = TVkImage(3003);
  IMG_SHADOW = TVkImage(4004);

  ST_COLOR    = TVkPipelineStageFlags(VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT);
  ST_TRANSFER = TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT);
  ST_FRAGMENT = TVkPipelineStageFlags(VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT);
  ST_BOTTOM   = TVkPipelineStageFlags(VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT);

  AC_COLOR_W  = TVkAccessFlags(VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT);
  AC_COLOR_RW = TVkAccessFlags(VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT) or TVkAccessFlags(VK_ACCESS_COLOR_ATTACHMENT_READ_BIT);
  AC_XFER_W   = TVkAccessFlags(VK_ACCESS_TRANSFER_WRITE_BIT);
  AC_XFER_R   = TVkAccessFlags(VK_ACCESS_TRANSFER_READ_BIT);

{ Barrier N of call C is: image, old -> new layout, src -> dst access. }
function IsB(const B: TVkImageMemoryBarrier; aImage: TVkImage; aOld, aNew: TVkImageLayout;
            aSrcAccess, aDstAccess: TVkAccessFlags): Boolean;
begin
  Result := (B.image = aImage) and (B.oldLayout = aOld) and (B.newLayout = aNew) and
            (B.srcAccessMask = aSrcAccess) and (B.dstAccessMask = aDstAccess);
end;

function Describe(const B: TVkImageMemoryBarrier): string;
begin
  Result := Format('image %d %d->%d access %x->%x',
    [Int64(B.image), Ord(B.oldLayout), Ord(B.newLayout), B.srcAccessMask, B.dstAccessMask]);
end;

{ A list with the two images every frame touches, set as TvgFrame sets them
  after the acquire. }
function MakeFrameList(out Swap, Frame: TvgFrameImage; aOffscreen: Boolean): TvgFramePassList;
begin
  Result := TvgFramePassList.Create;
  Swap  := Result.AddImage('Swapchain', TVkImageAspectFlags(VK_IMAGE_ASPECT_COLOR_BIT));
  Frame := Result.AddImage('Offscreen', TVkImageAspectFlags(VK_IMAGE_ASPECT_COLOR_BIT));
  Swap.Reset(IMG_SWAP, 1, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, ST_COLOR, AC_COLOR_W, False);
  if aOffscreen then
    Frame.Reset(IMG_FRAME, 1, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, ST_COLOR, AC_COLOR_W, True)
  else
    Frame.Reset(VK_NULL_HANDLE, 1, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, ST_COLOR, AC_COLOR_W, True);
end;

// ---------------------------------------------------------------------------
procedure TestUseTable;
var
  I : TvgImageUseInfo;
begin
  Writeln('--- use table ---');
  I := vgImageUseInfo(iuColorAttachment);
  Check('colour attachment', (I.Layout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL) and
        (I.Stages = ST_COLOR) and (I.Access = AC_COLOR_RW) and (I.WriteAccess = AC_COLOR_W));
  I := vgImageUseInfo(iuTransferSrc);
  Check('transfer source reads', (I.Layout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL) and
        (I.Stages = ST_TRANSFER) and (I.WriteAccess = 0));
  I := vgImageUseInfo(iuShaderRead);
  Check('shader read', (I.Layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL) and (I.Stages = ST_FRAGMENT));
  I := vgImageUseInfo(iuPresent);
  Check('present: bottom of pipe, no access', (I.Layout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR) and
        (I.Stages = ST_BOTTOM) and (I.Access = 0));
  I := vgImageUseInfo(iuDepthAttachment);
  Check('depth attachment', I.Layout = VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL);
  Check('writers', vgImageUseWrites(iuColorAttachment) and vgImageUseWrites(iuTransferDst) and
        vgImageUseWrites(iuDepthAttachment) and vgImageUseWrites(iuComputeWrite) and
        not vgImageUseWrites(iuTransferSrc) and not vgImageUseWrites(iuShaderRead) and
        not vgImageUseWrites(iuPresent));
  Writeln;
end;

// ---------------------------------------------------------------------------
procedure TestPlanner;
var
  L : TvgFramePassList;
  Img, Dep : TvgFrameImage;
  B : TVkImageMemoryBarrier;
begin
  Writeln('--- when a barrier is needed ---');
  L := TvgFramePassList.Create;
  try
    Img := L.AddImage('Img', TVkImageAspectFlags(VK_IMAGE_ASPECT_COLOR_BIT));
    Img.Reset(IMG_FRAME, 2, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, ST_COLOR, AC_COLOR_W, True);

    ResetLog;
    L.Transition(Img, iuTransferSrc, False, Recorder());
    Check('layout change: one barrier', Calls.Count = 1);
    B := Calls[0].Barriers[0];
    Check('  from the colour writes to the transfer read',
      IsB(B, IMG_FRAME, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
         AC_COLOR_W, AC_XFER_R) and (Calls[0].Src = ST_COLOR) and (Calls[0].Dst = ST_TRANSFER),
      Describe(B));
    Check('  every layer', (B.subresourceRange.layerCount = 2) and (B.subresourceRange.levelCount = 1));
    Check('  no ownership transfer',
      (B.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED) and (B.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED));

    ResetLog;
    L.Transition(Img, iuTransferSrc, False, Recorder());
    Check('read after the same read: none', Calls.Count = 0);
    Img.MarkUsed;
    L.Transition(Img, iuTransferSrc, False, Recorder());
    Check('read after a read that ran: none', Calls.Count = 0);

    L.Transition(Img, iuColorAttachment, False, Recorder());
    Check('write after read: one barrier', Calls.Count = 1);
    B := Calls[0].Barriers[0];
    Check('  waits for the read, makes nothing available',
      (Calls[0].Src = ST_TRANSFER) and (B.srcAccessMask = 0) and
      (B.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL), Describe(B));

    ResetLog;
    L.Transition(Img, iuColorAttachment, False, Recorder());
    Check('same use, nothing done since: none', Calls.Count = 0);
    Img.MarkUsed;
    L.Transition(Img, iuColorAttachment, False, Recorder());
    Check('same write use after it ran: write-after-write barrier', Calls.Count = 1);
    B := Calls[0].Barriers[0];
    Check('  same layout, colour writes made available',
      IsB(B, IMG_FRAME, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
         AC_COLOR_W, AC_COLOR_RW), Describe(B));

    ResetLog;
    L.Transition(Img, iuTransferDst, True, Recorder());
    Check('discard: from UNDEFINED',
      (Calls.Count = 1) and (Calls[0].Barriers[0].oldLayout = VK_IMAGE_LAYOUT_UNDEFINED) and
      (Calls[0].Barriers[0].newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL));

    ResetLog;
    L.Transition(Img, iuPresent, False, Recorder(), 0, 2);
    B := Calls[0].Barriers[0];
    Check('queue-family release', (Calls.Count = 1) and (B.srcQueueFamilyIndex = 0) and
          (B.dstQueueFamilyIndex = 2) and (B.newLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR) and
          (Calls[0].Dst = ST_BOTTOM));

    ResetLog;
    Img.Assume(VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, iuColorAttachment, ST_COLOR, AC_COLOR_W);
    L.Transition(Img, iuTransferDst, False, Recorder());
    B := Calls[0].Barriers[0];
    Check('Assume: the next barrier starts from what it said',
      IsB(B, IMG_FRAME, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
         AC_COLOR_W, AC_XFER_W) and (Calls[0].Src = ST_COLOR), Describe(B));

    Dep := L.AddImage('Depth', TVkImageAspectFlags(VK_IMAGE_ASPECT_DEPTH_BIT) or
                               TVkImageAspectFlags(VK_IMAGE_ASPECT_STENCIL_BIT));
    Dep.Reset(IMG_DEPTH, 1, VK_IMAGE_LAYOUT_UNDEFINED, 0, 0, False);
    ResetLog;
    L.Transition(Dep, iuDepthAttachment, True, Recorder());
    B := Calls[0].Barriers[0];
    Check('depth: its aspects, from top of pipe when nothing came before',
      (B.subresourceRange.aspectMask = Dep.Aspect) and
      (B.newLayout = VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL) and
      (Calls[0].Src = TVkPipelineStageFlags(VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT)));

    ResetLog;
    Img.Reset(VK_NULL_HANDLE, 1, VK_IMAGE_LAYOUT_UNDEFINED, 0, 0, False);
    L.Transition(Img, iuColorAttachment, True, Recorder());
    Check('no image: nothing recorded', Calls.Count = 0);
  finally
    L.Free;
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------
procedure TestListMechanics;
var
  L : TvgFramePassList;
  A, B2 : TvgFrameImage;
  P : TvgFramePass;
  Raised : Boolean;
  Msg : string;
begin
  Writeln('--- the list ---');
  L := TvgFramePassList.Create;
  try
    A  := L.AddImage('A', TVkImageAspectFlags(VK_IMAGE_ASPECT_COLOR_BIT));
    B2 := L.AddImage('B', TVkImageAspectFlags(VK_IMAGE_ASPECT_COLOR_BIT));
    A.Reset(TVkImage(11), 1, VK_IMAGE_LAYOUT_UNDEFINED, 0, 0, False);
    B2.Reset(TVkImage(12), 1, VK_IMAGE_LAYOUT_UNDEFINED, 0, 0, False);

    L.AddPass('Draw', procedure(aPass: TvgFramePass) begin Order := Order + 'draw-run;'; end)
      .UseImage(A, iuColorAttachment, True)
      .UseImage(B2, iuColorAttachment, True);
    L.AddPass('Skipped', procedure(aPass: TvgFramePass) begin Order := Order + 'skipped-run;'; end)
      .UseImage(A, iuShaderRead).Enabled := False;
    L.AddPass('Copy', procedure(aPass: TvgFramePass) begin Order := Order + 'copy-run;'; end)
      .UseImage(A, iuTransferSrc)
      .UseImage(B2, iuTransferDst);

    ResetLog;
    L.Execute(Recorder(), OnPass());
    Check('passes in order, each after its timing callback, disabled one skipped',
      Order = 'Draw;draw-run;Copy;copy-run;', Order);
    Check('one batched barrier per pass', (Calls.Count = 2) and
          (Length(Calls[0].Barriers) = 2) and (Length(Calls[1].Barriers) = 2));
    Check('  recorded in the pass''s own section', (Calls[0].Tag = 'Draw') and (Calls[1].Tag = 'Copy'));
    Check('  stages of a batch are the union',
      (Calls[1].Src = ST_COLOR) and (Calls[1].Dst = ST_TRANSFER));
    Check('a pass''s writes count as done: the copy waits for them',
      (Calls[1].Barriers[0].srcAccessMask = AC_COLOR_W) and (Calls[1].Barriers[1].srcAccessMask = AC_COLOR_W));
    Check('FindPass / FindImage', (L.FindPass('copy') <> nil) and (L.FindImage('b') = B2) and
          (L.FindPass('none') = nil));

    //A pass that reads what nothing wrote
    L.ClearPasses;
    Check('ClearPasses keeps the images', (L.Passes.Count = 0) and (L.Images.Count = 2));
    L.AddPass('Show', nil).UseImage(A, iuShaderRead);
    Raised := False;
    try
      L.Validate;
    except
      on E: EvgFramePassError do
      begin
        Raised := True;
        Msg := E.Message;
      end;
    end;
    Check('reading an image nothing wrote is refused', Raised);
    Check('  the message names pass and image', (Pos('"Show"', Msg) > 0) and (Pos('"A"', Msg) > 0), Msg);

    A.HasContent := True;
    Raised := False;
    try L.Validate; except on EvgFramePassError do Raised := True; end;
    Check('unless it holds content already', not Raised);

    L.ClearPasses;
    A.HasContent := False;
    P := L.AddPass('Fill', nil);
    P.UseImage(A, iuTransferDst, True);
    L.AddPass('Show', nil).UseImage(A, iuShaderRead);
    Raised := False;
    try L.Validate; except on EvgFramePassError do Raised := True; end;
    Check('or an earlier pass writes it', not Raised);
    P.Enabled := False;
    Raised := False;
    try L.Validate; except on EvgFramePassError do Raised := True; end;
    Check('a disabled writer does not count', Raised);
  finally
    L.Free;
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------
// Today's frame, recorded as TvgFrame / TvgBaseRenderEngine record it.

{ The blit pass's body (TvgFrame.RecordPresentBlit). }
procedure BodyBlit(L: TvgFramePassList; Swap, Frame: TvgFrameImage; aFinish: Boolean);
begin
  L.Transition(Swap, iuTransferDst, True);
  L.Transition(Frame, iuTransferSrc);
  Swap.MarkUsed;                               //the blit
  L.Transition(Frame, iuColorAttachment);
  if aFinish then
    L.Transition(Swap, iuPresent);
end;

{ The HUD's (TvgFrame.RecordHUDOverlay, not in a headset). }
procedure BodyHUD(L: TvgFramePassList; Swap: TvgFrameImage);
begin
  L.Transition(Swap, iuTransferDst);
  Swap.MarkUsed;                               //the blits
  L.Transition(Swap, iuPresent);
end;

{ TvgFrame.RecordSwapImagePresentable. }
procedure BodyPresent(L: TvgFramePassList; Swap: TvgFrameImage);
begin
  if Swap.Layout <> VK_IMAGE_LAYOUT_PRESENT_SRC_KHR then
    L.Transition(Swap, iuPresent);
end;

procedure AddPresentPasses(L: TvgFramePassList; Swap, Frame: TvgFrameImage;
  aOffscreen, aHUD: Boolean);
var
  P : TvgFramePass;
begin
  P := L.AddPass('Present blit',
         procedure(aPass: TvgFramePass)
         begin
           if aOffscreen then BodyBlit(L, Swap, Frame, not aHUD);
         end);
  if aOffscreen then
  begin
    P.UseImage(Swap, iuTransferDst, True);
    P.UseImage(Frame, iuTransferSrc);
  end;
  if aHUD then
    L.AddPass('HUD', procedure(aPass: TvgFramePass) begin BodyHUD(L, Swap); end)
      .UseImage(Swap, iuTransferDst);
  L.AddPass('Present', procedure(aPass: TvgFramePass) begin BodyPresent(L, Swap); end);
end;

function CallsIn(const aTag: string): Integer;
var
  C : TCall;
begin
  Result := 0;
  for C in Calls do
    if C.Tag = aTag then Inc(Result);
end;

function FirstIn(const aTag: string; out C: TCall): Boolean;
var
  X : TCall;
begin
  for X in Calls do
    if X.Tag = aTag then
    begin
      C := X;
      Exit(True);
    end;
  Result := False;
end;

procedure TestOffscreenDynamicHUD;
var
  L : TvgFramePassList;
  Swap, Frame : TvgFrameImage;
  C : TCall;
begin
  Writeln('--- offscreen, dynamic rendering, HUD ---');
  L := MakeFrameList(Swap, Frame, True);
  try
    ResetLog;
    L.AddPass('Uploads', nil);
    L.AddPass('Scene',
      procedure(aPass: TvgFramePass)
      begin
        L.Transition(Frame, iuColorAttachment, True);   //CmdDynamicRenderingBeginBarriers
        Frame.MarkUsed;                                  //CmdEndDynamicRendering
      end).UseImage(Frame, iuColorAttachment, True);
    AddPresentPasses(L, Swap, Frame, True, True);
    L.Execute(Recorder(), OnPass());

    Check('passes', Order = 'Uploads;Scene;Present blit;HUD;Present;', Order);
    Check('uploads: no image barrier', CallsIn('Uploads') = 0);

    Check('scene: one barrier, the begin barrier inside adds none', CallsIn('Scene') = 1);
    FirstIn('Scene', C);
    Check('  offscreen image cleared from UNDEFINED after last frame''s colour work',
      IsB(C.Barriers[0], IMG_FRAME, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
         AC_COLOR_W, AC_COLOR_RW) and (C.Src = ST_COLOR) and (C.Dst = ST_COLOR), Describe(C.Barriers[0]));

    FirstIn('Present blit', C);
    Check('blit: one batch of two before it',
      (Length(C.Barriers) = 2) and (C.Src = ST_COLOR) and (C.Dst = ST_TRANSFER));
    Check('  swapchain image from UNDEFINED, after the acquire wait stage',
      IsB(C.Barriers[0], IMG_SWAP, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
         AC_COLOR_W, AC_XFER_W), Describe(C.Barriers[0]));
    Check('  offscreen image after the scene''s colour writes',
      IsB(C.Barriers[1], IMG_FRAME, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
         AC_COLOR_W, AC_XFER_R), Describe(C.Barriers[1]));
    Check('  then only the offscreen image back to rest', CallsIn('Present blit') = 2);
    Check('  back to COLOR_ATTACHMENT after the read',
      IsB(Calls[2].Barriers[0], IMG_FRAME, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
         VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, 0, AC_COLOR_RW) and (Calls[2].Src = ST_TRANSFER),
      Describe(Calls[2].Barriers[0]));

    FirstIn('HUD', C);
    Check('HUD: write-after-write on the blitted image, no pipeline drain',
      IsB(C.Barriers[0], IMG_SWAP, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
         AC_XFER_W, AC_XFER_W) and (C.Src = ST_TRANSFER) and (C.Dst = ST_TRANSFER), Describe(C.Barriers[0]));
    Check('  and the HUD hands it over to present', CallsIn('HUD') = 2);
    Check('present: nothing left to do', CallsIn('Present') = 0);
    Check('swapchain image presentable', Swap.Layout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR);
    Check('offscreen image at rest', Frame.Layout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL);
  finally
    L.Free;
  end;
  Writeln;
end;

procedure TestScreenDynamicHUD;
var
  L : TvgFramePassList;
  Swap, Frame : TvgFrameImage;
  C : TCall;
begin
  Writeln('--- screen, dynamic rendering, HUD ---');
  L := MakeFrameList(Swap, Frame, False);
  try
    ResetLog;
    L.AddPass('Uploads', nil);
    L.AddPass('Scene',
      procedure(aPass: TvgFramePass)
      begin
        L.Transition(Swap, iuColorAttachment, True);    //begin barriers: already done
        Swap.MarkUsed;                                  //drawn
        L.Transition(Swap, iuTransferDst);              //end barriers, HUD follows
      end).UseImage(Swap, iuColorAttachment, True);
    AddPresentPasses(L, Swap, Frame, False, True);
    L.Execute(Recorder(), OnPass());

    FirstIn('Scene', C);
    Check('scene: swapchain image from UNDEFINED at the acquire wait stage',
      IsB(C.Barriers[0], IMG_SWAP, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
         AC_COLOR_W, AC_COLOR_RW) and (C.Src = ST_COLOR), Describe(C.Barriers[0]));
    Check('  then straight to TRANSFER_DST for the HUD', (CallsIn('Scene') = 2) and
      IsB(Calls[1].Barriers[0], IMG_SWAP, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
         VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, AC_COLOR_W, AC_XFER_W));
    Check('blit: nothing on a screen target', CallsIn('Present blit') = 0);
    Check('HUD: no barrier before it - the image was just handed over',
      (CallsIn('HUD') = 1) and FirstIn('HUD', C) and
      (C.Barriers[0].newLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR) and (C.Src = ST_TRANSFER) and
      (C.Barriers[0].srcAccessMask = AC_XFER_W));
    Check('swapchain image presentable', Swap.Layout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR);
  finally
    L.Free;
  end;
  Writeln;
end;

procedure TestScreenClassicHUD;
var
  L : TvgFramePassList;
  Swap, Frame : TvgFrameImage;
  C : TCall;
begin
  Writeln('--- screen, classic render pass, HUD ---');
  L := MakeFrameList(Swap, Frame, False);
  try
    ResetLog;
    Swap.HasContent := True;      //the render pass writes it, with its own layouts
    L.AddPass('Scene',
      procedure(aPass: TvgFramePass)
      begin
        Swap.Assume(VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, iuColorAttachment, ST_COLOR, AC_COLOR_W);
      end);
    AddPresentPasses(L, Swap, Frame, False, True);
    L.Execute(Recorder(), OnPass());

    Check('scene: no barrier from the list', CallsIn('Scene') = 0);
    FirstIn('HUD', C);
    Check('HUD: PRESENT_SRC -> TRANSFER_DST after the colour writes',
      IsB(C.Barriers[0], IMG_SWAP, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
         AC_COLOR_W, AC_XFER_W) and (C.Src = ST_COLOR) and (C.Dst = ST_TRANSFER), Describe(C.Barriers[0]));
    Check('swapchain image presentable', Swap.Layout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR);
  finally
    L.Free;
  end;

  //No HUD: the render pass's finalLayout is already PRESENT_SRC.
  L := MakeFrameList(Swap, Frame, False);
  try
    ResetLog;
    Swap.HasContent := True;
    L.AddPass('Scene', nil);
    AddPresentPasses(L, Swap, Frame, False, False);
    L.Execute(Recorder(), OnPass());
    Check('no HUD: not a single barrier from the list', Calls.Count = 0);
  finally
    L.Free;
  end;
  Writeln;
end;

procedure TestShadowPass;
const
  ST_TESTS  = TVkPipelineStageFlags(VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT) or
              TVkPipelineStageFlags(VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT);
  AC_DEPTH_RW = TVkAccessFlags(VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_READ_BIT) or
                TVkAccessFlags(VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT);
  AC_DEPTH_W  = TVkAccessFlags(VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT);
  AC_SHADER_R = TVkAccessFlags(VK_ACCESS_SHADER_READ_BIT);
var
  L : TvgFramePassList;
  Swap, Frame, Shadow : TvgFrameImage;
  C : TCall;
  I : Integer;
  Found : Boolean;
begin
  Writeln('--- shadow pass, then the scene reads the map ---');
  L := MakeFrameList(Swap, Frame, False);
  try
    // As TvgRenderEngine.AddPreScenePasses finds a new map: made cleared,
    // resting in SHADER_READ_ONLY.
    Shadow := L.AddImage('ShadowMap', TVkImageAspectFlags(VK_IMAGE_ASPECT_DEPTH_BIT));
    Shadow.Reset(IMG_SHADOW, 1, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, ST_FRAGMENT, 0, True);
    Check('found again by name', L.FindImage('ShadowMap') = Shadow);

    ResetLog;
    L.AddPass('Uploads', nil);
    L.AddPass('Shadow', nil).UseImage(Shadow, iuDepthAttachment, True);
    L.AddPass('Scene', nil).UseImage(Swap, iuColorAttachment, True).UseImage(Shadow, iuShaderRead);
    L.Execute(Recorder(), OnPass());

    Check('passes', Order = 'Uploads;Shadow;Scene;', Order);
    Check('shadow: one barrier', CallsIn('Shadow') = 1);
    FirstIn('Shadow', C);
    Check('  map cleared from UNDEFINED into a depth attachment, after last frame''s reads',
      (Length(C.Barriers) = 1) and
      IsB(C.Barriers[0], IMG_SHADOW, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL,
         0, AC_DEPTH_RW) and (C.Src = ST_FRAGMENT) and (C.Dst = ST_TESTS), Describe(C.Barriers[0]));
    Check('  depth aspect', C.Barriers[0].subresourceRange.aspectMask = TVkImageAspectFlags(VK_IMAGE_ASPECT_DEPTH_BIT));

    FirstIn('Scene', C);
    Found := False;
    for I := 0 to High(C.Barriers) do
      if C.Barriers[I].image = IMG_SHADOW then
      begin
        Found := IsB(C.Barriers[I], IMG_SHADOW, VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL,
                     VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, AC_DEPTH_W, AC_SHADER_R);
        if not Found then Writeln('       ', Describe(C.Barriers[I]));
      end;
    Check('scene: the map from depth writes to shader reads, in the same batch as the target', Found and (Length(C.Barriers) = 2));
    Check('  waits for the depth tests, before the fragment shader',
      ((C.Src and ST_TESTS) <> 0) and ((C.Dst and ST_FRAGMENT) <> 0));
    Check('map resting in SHADER_READ_ONLY', Shadow.Layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);

    // Next frame: no light casts, so no Shadow pass; the scene still reads.
    L.ClearPasses;
    Swap.Reset(IMG_SWAP, 1, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, ST_COLOR, AC_COLOR_W, False);
    ResetLog;
    L.AddPass('Scene', nil).UseImage(Swap, iuColorAttachment, True).UseImage(Shadow, iuShaderRead);
    L.Execute(Recorder(), OnPass());
    FirstIn('Scene', C);
    Check('no shadow pass: only the target needs a barrier',
      (CallsIn('Scene') = 1) and (Length(C.Barriers) = 1) and (C.Barriers[0].image = IMG_SWAP));
  finally
    L.Free;
  end;
  Writeln;
end;

procedure TestReusedOffscreen;
var
  L : TvgFramePassList;
  Swap, Frame : TvgFrameImage;
  C : TCall;
begin
  Writeln('--- reusing the last offscreen render, no HUD ---');
  L := MakeFrameList(Swap, Frame, True);
  try
    ResetLog;
    Swap.HasContent := True;      //as RecordPresentAndHUD says
    AddPresentPasses(L, Swap, Frame, True, False);
    L.Execute(Recorder(), OnPass());
    Check('passes', Order = 'Present blit;Present;', Order);
    FirstIn('Present blit', C);
    Check('the old render is read as it rests',
      IsB(C.Barriers[1], IMG_FRAME, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
         AC_COLOR_W, AC_XFER_R));
    Check('blit hands the swapchain image to present itself',
      (CallsIn('Present blit') = 3) and
      IsB(Calls[2].Barriers[0], IMG_SWAP, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
         AC_XFER_W, 0) and (Calls[2].Dst = ST_BOTTOM));
    Check('present: nothing left to do', CallsIn('Present') = 0);
  finally
    L.Free;
  end;
  Writeln;
end;

procedure TestOffscreenReadback;
var
  L : TvgFramePassList;
  Swap, Frame : TvgFrameImage;
  C : TCall;
begin
  Writeln('--- offscreen with a readback pass (TvgFrameReadback), no HUD ---');
  L := MakeFrameList(Swap, Frame, True);
  try
    ResetLog;
    L.AddPass('Uploads', nil);
    L.AddPass('Scene',
      procedure(aPass: TvgFramePass)
      begin
        L.Transition(Frame, iuColorAttachment, True);
        Frame.MarkUsed;
      end).UseImage(Frame, iuColorAttachment, True);
    //A provider's pass, added first by TvgFrame.AddPresentPasses.  Its body
    //copies to a buffer and only adds a buffer barrier.
    L.AddPass('Readback', nil).UseImage(Frame, iuTransferSrc);
    AddPresentPasses(L, Swap, Frame, True, False);
    L.Validate;
    L.Execute(Recorder(), OnPass());

    Check('passes', Order = 'Uploads;Scene;Readback;Present blit;Present;', Order);
    Check('readback: one barrier', CallsIn('Readback') = 1);
    FirstIn('Readback', C);
    Check('  offscreen image to TRANSFER_SRC after the scene''s colour writes',
      (Length(C.Barriers) = 1) and
      IsB(C.Barriers[0], IMG_FRAME, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
         AC_COLOR_W, AC_XFER_R) and (C.Src = ST_COLOR) and (C.Dst = ST_TRANSFER), Describe(C.Barriers[0]));

    FirstIn('Present blit', C);
    Check('blit: only the swapchain image needs a barrier - the copy and blit share the read',
      (Length(C.Barriers) = 1) and
      IsB(C.Barriers[0], IMG_SWAP, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
         AC_COLOR_W, AC_XFER_W), Describe(C.Barriers[0]));
    Check('  then the offscreen image back to rest and the swapchain image to present',
      CallsIn('Present blit') = 3);
    Check('offscreen image at rest', Frame.Layout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL);
    Check('swapchain image presentable', Swap.Layout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR);

    //A readback with nothing drawn before it is caught.
    L.ClearPasses;
    Frame.Reset(IMG_FRAME, 1, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, ST_COLOR, AC_COLOR_W, False);
    L.AddPass('Readback', nil).UseImage(Frame, iuTransferSrc);
    try
      L.Validate;
      Check('readback of an image nothing drew is rejected', False);
    except
      on E: EvgFramePassError do
        Check('readback of an image nothing drew is rejected', Pos('Readback', E.Message) > 0, E.Message);
    end;
  finally
    L.Free;
  end;
  Writeln;
end;

begin
  Calls := TList<TCall>.Create;
  try
    try
      TestUseTable;
      TestPlanner;
      TestListMechanics;
      TestOffscreenDynamicHUD;
      TestScreenDynamicHUD;
      TestScreenClassicHUD;
      TestReusedOffscreen;
      TestShadowPass;
      TestOffscreenReadback;
    except
      on E: Exception do
      begin
        Writeln('EXCEPTION ', E.ClassName, ': ', E.Message);
        Inc(Failures);
      end;
    end;
  finally
    Calls.Free;
  end;

  if Failures = 0 then
    Writeln('ALL FRAME PASS TESTS PASSED')
  else
    Writeln(Failures, ' FRAME PASS TEST(S) FAILED');
  ExitCode := Ord(Failures > 0);
end.
