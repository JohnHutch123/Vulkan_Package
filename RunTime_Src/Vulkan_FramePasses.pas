unit Vulkan_FramePasses;

(******************************************************************************
 *  A frame as an ordered list of passes, with the image barriers between     *
 *  them worked out from what each pass says it does to each image.           *
 *                                                                            *
 *  The idea is PasVulkan's TpvFrameGraph, cut down: no reordering, no        *
 *  subpass merging, no memory aliasing.  Passes run in the order they were   *
 *  added, so the frame stays predictable.                                    *
 *                                                                            *
 *    TvgFrameImage     an image the frame touches, and where it stands now:  *
 *                      its layout and the work a barrier must wait for.      *
 *    TvgFramePass      a name, the images it uses and how, and the code      *
 *                      that records it.                                      *
 *    TvgFramePassList  runs the passes: before each one, a single batched    *
 *                      barrier brings every image it uses to the layout,     *
 *                      stages and access that use needs.                     *
 *                                                                            *
 *  Code inside a pass (or code that records outside a list, such as a        *
 *  renderer ending its own frames) can also ask for an image to be made      *
 *  ready on the spot with TvgFramePassList.Transition, which goes through    *
 *  the same state, so the two never disagree.                                *
 *                                                                            *
 *  No Vulkan device and no Vulkan_Components here: barriers are handed to    *
 *  a callback, so the planning can be tested on the CPU.                     *
 ******************************************************************************)

interface

{$INCLUDE VulkanPackage.inc}

uses
  System.SysUtils,
  System.Generics.Collections,
  Vulkan;

type
  EvgFramePassError = class(Exception);

  { What a pass does with an image.  Each use fixes the layout, the stages
    and the access; see vgImageUseInfo. }
  TvgImageUse = (
    iuNone,              //not used yet / state set from outside
    iuColorAttachment,   //drawn into as a colour attachment
    iuDepthAttachment,   //depth (and stencil) attachment
    iuTransferSrc,       //read by a copy, blit or resolve
    iuTransferDst,       //written by a copy, blit, resolve or clear
    iuShaderRead,        //sampled in a fragment shader
    iuComputeWrite,      //storage image written (and read) by compute
    iuPresent            //handed to the presentation engine
  );

  TvgImageUseInfo = record
    Layout      : TVkImageLayout;
    Stages      : TVkPipelineStageFlags;
    Access      : TVkAccessFlags;      //dstAccessMask of the barrier into the use
    WriteAccess : TVkAccessFlags;      //what the use may write; 0 for a read
  end;

  { Where an image stands: its layout, the use it was last made ready for,
    the stages a barrier out of it must wait for, and the writes it must make
    available.  Fresh means the image was made ready for Use and nothing has
    used it since - a second request for the same use needs no barrier. }
  TvgImageState = record
    Layout      : TVkImageLayout;
    Use         : TvgImageUse;
    Stages      : TVkPipelineStageFlags;
    WriteAccess : TVkAccessFlags;
    Fresh       : Boolean;
  end;

  TvgFramePassList = class;
  TvgFramePass     = class;

  TvgFrameImage = class
  private
    fName       : string;
    fImage      : TVkImage;
    fAspect     : TVkImageAspectFlags;
    fLayers     : TVkUInt32;
    fHasContent : Boolean;
    fState      : TvgImageState;
  public
    constructor Create(const aName: string);

    { Points the record at an image and says where it stands, as code
      outside the list left it.  aStages are the stages a first barrier must
      wait for (for an image just acquired from a swapchain, the stage the
      submit waits on the acquire semaphore at), aWriteAccess the writes it
      must make available.  aHasContent: what is in the image matters (a
      pass may read it without an earlier pass writing it). }
    procedure Reset(aImage: TVkImage; aLayers: TVkUInt32; aLayout: TVkImageLayout;
                    aStages: TVkPipelineStageFlags; aWriteAccess: TVkAccessFlags;
                    aHasContent: Boolean);

    { Records a layout change done by something else - a classic render
      pass's finalLayout, or hand-written barriers inside a pass - so the
      next barrier starts from the truth.  The image counts as written by
      aUse. }
    procedure Assume(aLayout: TVkImageLayout; aUse: TvgImageUse;
                     aStages: TVkPipelineStageFlags; aWriteAccess: TVkAccessFlags);

    { The image has been used as it was last made ready for: a further
      request for the same use is ordered after that work. }
    procedure MarkUsed;

    property Name       : string              read fName;
    property Image      : TVkImage            read fImage;
    property Aspect     : TVkImageAspectFlags read fAspect write fAspect;
    property Layers     : TVkUInt32           read fLayers write fLayers;
    property HasContent : Boolean             read fHasContent write fHasContent;
    property State      : TvgImageState       read fState;
    property Layout     : TVkImageLayout      read fState.Layout;
  end;

  TvgFramePassUse = record
    Image   : TvgFrameImage;
    Use     : TvgImageUse;
    Discard : Boolean;           //old contents not needed: from UNDEFINED
    SrcQueueFamily,
    DstQueueFamily : TVkUInt32;  //an ownership transfer, else IGNORED
  end;

  TvgFramePassExecute = reference to procedure(aPass: TvgFramePass);

  TvgFramePass = class
  private
    fName    : string;
    fEnabled : Boolean;
    fUses    : TList<TvgFramePassUse>;
    fExecute : TvgFramePassExecute;
  public
    constructor Create(const aName: string; const aExecute: TvgFramePassExecute);
    destructor Destroy; override;

    { Declares a use.  aDiscard: the pass does not need what is in the image
      (it clears or overwrites all of it).  Returns Self, so uses chain. }
    function UseImage(aImage: TvgFrameImage; aUse: TvgImageUse; aDiscard: Boolean = False): TvgFramePass;
    { A use that also hands the image from one queue family to another. }
    function UseImageTransfer(aImage: TvgFrameImage; aUse: TvgImageUse;
                              aSrcQueueFamily, aDstQueueFamily: TVkUInt32): TvgFramePass;

    property Name    : string read fName;
    property Enabled : Boolean read fEnabled write fEnabled;
    property UseList : TList<TvgFramePassUse> read fUses;
    property Execute : TvgFramePassExecute read fExecute write fExecute;
  end;

  { Records one vkCmdPipelineBarrier.  aBarriers points at aCount image
    barriers. }
  TvgBarrierEmit = reference to procedure(aSrcStages, aDstStages: TVkPipelineStageFlags;
                                          aCount: Integer; aBarriers: PVkImageMemoryBarrier);
  TvgPassBegin   = reference to procedure(aPass: TvgFramePass);

  TvgFramePassList = class
  private
    fImages   : TObjectList<TvgFrameImage>;
    fPasses   : TObjectList<TvgFramePass>;
    fEmit     : TvgBarrierEmit;
    fOnPass   : TvgPassBegin;
    fBarriers : TArray<TVkImageMemoryBarrier>;
    fCount    : Integer;
    fSrc,
    fDst      : TVkPipelineStageFlags;
    fEmitted  : Integer;
    procedure AddBarrier(aImage: TvgFrameImage; aUse: TvgImageUse; aDiscard: Boolean;
                         aSrcQF, aDstQF: TVkUInt32);
    procedure Flush;
  public
    constructor Create;
    destructor Destroy; override;

    function  AddImage(const aName: string; aAspect: TVkImageAspectFlags): TvgFrameImage;
    function  FindImage(const aName: string): TvgFrameImage;
    function  AddPass(const aName: string; const aExecute: TvgFramePassExecute): TvgFramePass;
    function  FindPass(const aName: string): TvgFramePass;

    { Removes the passes and keeps the images and their state: a frame
      rebuilds its passes each time and its images live on. }
    procedure ClearPasses;

    { Checks the enabled passes in order: every use that keeps the image's
      contents must follow a pass that writes the image, unless the image
      HasContent.  Raises EvgFramePassError naming the pass and image. }
    procedure Validate;

    { Validates, then runs the enabled passes in order.  Before each: aOnPass
      (may be nil - a place to start a GPU timing section), then one batched
      barrier for its uses, then its Execute.  Afterwards every image the
      pass used as declared counts as used. }
    procedure Execute(const aEmit: TvgBarrierEmit; const aOnPass: TvgPassBegin = nil);

    { Makes aImage ready for aUse now, through aEmit (or the emitter of the
      Execute running, when aEmit is nil).  No barrier when it already is. }
    procedure Transition(aImage: TvgFrameImage; aUse: TvgImageUse; aDiscard: Boolean = False;
                         const aEmit: TvgBarrierEmit = nil;
                         aSrcQueueFamily: TVkUInt32 = VK_QUEUE_FAMILY_IGNORED;
                         aDstQueueFamily: TVkUInt32 = VK_QUEUE_FAMILY_IGNORED);

    property Images        : TObjectList<TvgFrameImage> read fImages;
    property Passes        : TObjectList<TvgFramePass>  read fPasses;
    { vkCmdPipelineBarrier calls emitted since Create (for tests). }
    property BarriersEmitted : Integer read fEmitted;
  end;

function vgImageUseInfo(aUse: TvgImageUse): TvgImageUseInfo;
function vgImageUseWrites(aUse: TvgImageUse): Boolean;

{ The barrier, if any, that takes an image from aState to aUse, and the
  state after it.  False (and aState unchanged) when none is needed. }
function vgPlanImageBarrier(var aState: TvgImageState; aImage: TVkImage;
                            aAspect: TVkImageAspectFlags; aLayers: TVkUInt32;
                            aUse: TvgImageUse; aDiscard: Boolean;
                            aSrcQueueFamily, aDstQueueFamily: TVkUInt32;
                            out aBarrier: TVkImageMemoryBarrier;
                            out aSrcStages, aDstStages: TVkPipelineStageFlags): Boolean;

const
  vgImageUseNames : array[TvgImageUse] of string =
    ('none', 'colour attachment', 'depth attachment', 'transfer source',
     'transfer destination', 'shader read', 'compute write', 'present');

implementation

function vgImageUseInfo(aUse: TvgImageUse): TvgImageUseInfo;
begin
  case aUse of
    iuColorAttachment:
      begin
        Result.Layout      := VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        Result.Stages      := TVkPipelineStageFlags(VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT);
        Result.Access      := TVkAccessFlags(VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT) or
                              TVkAccessFlags(VK_ACCESS_COLOR_ATTACHMENT_READ_BIT);
        Result.WriteAccess := TVkAccessFlags(VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT);
      end;
    iuDepthAttachment:
      begin
        Result.Layout      := VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL;
        Result.Stages      := TVkPipelineStageFlags(VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT) or
                              TVkPipelineStageFlags(VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT);
        Result.Access      := TVkAccessFlags(VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_READ_BIT) or
                              TVkAccessFlags(VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT);
        Result.WriteAccess := TVkAccessFlags(VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT);
      end;
    iuTransferSrc:
      begin
        Result.Layout      := VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
        Result.Stages      := TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT);
        Result.Access      := TVkAccessFlags(VK_ACCESS_TRANSFER_READ_BIT);
        Result.WriteAccess := 0;
      end;
    iuTransferDst:
      begin
        Result.Layout      := VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
        Result.Stages      := TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT);
        Result.Access      := TVkAccessFlags(VK_ACCESS_TRANSFER_WRITE_BIT);
        Result.WriteAccess := TVkAccessFlags(VK_ACCESS_TRANSFER_WRITE_BIT);
      end;
    iuShaderRead:
      begin
        Result.Layout      := VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
        Result.Stages      := TVkPipelineStageFlags(VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT);
        Result.Access      := TVkAccessFlags(VK_ACCESS_SHADER_READ_BIT);
        Result.WriteAccess := 0;
      end;
    iuComputeWrite:
      begin
        Result.Layout      := VK_IMAGE_LAYOUT_GENERAL;
        Result.Stages      := TVkPipelineStageFlags(VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT);
        Result.Access      := TVkAccessFlags(VK_ACCESS_SHADER_READ_BIT) or
                              TVkAccessFlags(VK_ACCESS_SHADER_WRITE_BIT);
        Result.WriteAccess := TVkAccessFlags(VK_ACCESS_SHADER_WRITE_BIT);
      end;
    iuPresent:
      begin
        //Presentation is ordered by the render-finished semaphore, so the
        //barrier only has to finish the work and change the layout.
        Result.Layout      := VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
        Result.Stages      := TVkPipelineStageFlags(VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT);
        Result.Access      := 0;
        Result.WriteAccess := 0;
      end;
  else
    begin
      Result.Layout      := VK_IMAGE_LAYOUT_UNDEFINED;
      Result.Stages      := TVkPipelineStageFlags(VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT);
      Result.Access      := 0;
      Result.WriteAccess := 0;
    end;
  end;
end;

function vgImageUseWrites(aUse: TvgImageUse): Boolean;
begin
  Result := vgImageUseInfo(aUse).WriteAccess <> 0;
end;

function vgPlanImageBarrier(var aState: TvgImageState; aImage: TVkImage;
                            aAspect: TVkImageAspectFlags; aLayers: TVkUInt32;
                            aUse: TvgImageUse; aDiscard: Boolean;
                            aSrcQueueFamily, aDstQueueFamily: TVkUInt32;
                            out aBarrier: TVkImageMemoryBarrier;
                            out aSrcStages, aDstStages: TVkPipelineStageFlags): Boolean;
var
  Info : TvgImageUseInfo;
  Transfer : Boolean;
begin
  Info     := vgImageUseInfo(aUse);
  Transfer := (aSrcQueueFamily <> aDstQueueFamily) and
              (aSrcQueueFamily <> VK_QUEUE_FAMILY_IGNORED) and
              (aDstQueueFamily <> VK_QUEUE_FAMILY_IGNORED);

  FillChar(aBarrier, SizeOf(aBarrier), 0);
  aSrcStages := 0;
  aDstStages := 0;

  //Already ready: the same layout and use, and either nothing has touched
  //it since the barrier that made it so, or the use only reads.  (Discard
  //asks for a fresh start, but there is nothing to throw away twice.)
  if (not Transfer) and (aState.Use = aUse) and (aUse <> iuNone) and
     (aState.Layout = Info.Layout) and
     (aState.Fresh or (Info.WriteAccess = 0)) then
    Exit(False);

  aBarrier.sType := VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
  aBarrier.pNext := nil;
  if aDiscard then
    aBarrier.oldLayout := VK_IMAGE_LAYOUT_UNDEFINED
  else
    aBarrier.oldLayout := aState.Layout;
  aBarrier.newLayout := Info.Layout;

  //Wait for whatever was last done to it.  A fresh image has seen only the
  //layout change, which the barrier that made it already made available.
  if aState.Fresh then
    aBarrier.srcAccessMask := 0
  else
    aBarrier.srcAccessMask := aState.WriteAccess;
  aBarrier.dstAccessMask := Info.Access;

  if Transfer then
  begin
    aBarrier.srcQueueFamilyIndex := aSrcQueueFamily;
    aBarrier.dstQueueFamilyIndex := aDstQueueFamily;
  end
  else
  begin
    aBarrier.srcQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
    aBarrier.dstQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
  end;

  aBarrier.image := aImage;
  aBarrier.subresourceRange.aspectMask     := aAspect;
  aBarrier.subresourceRange.baseMipLevel   := 0;
  aBarrier.subresourceRange.levelCount     := 1;
  aBarrier.subresourceRange.baseArrayLayer := 0;
  aBarrier.subresourceRange.layerCount     := aLayers;

  aSrcStages := aState.Stages;
  if aSrcStages = 0 then
    aSrcStages := TVkPipelineStageFlags(VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT);
  aDstStages := Info.Stages;

  aState.Layout      := Info.Layout;
  aState.Use         := aUse;
  aState.Stages      := Info.Stages;
  aState.WriteAccess := Info.WriteAccess;
  aState.Fresh       := True;
  Result := True;
end;

{ TvgFrameImage }

constructor TvgFrameImage.Create(const aName: string);
begin
  inherited Create;
  fName   := aName;
  fAspect := TVkImageAspectFlags(VK_IMAGE_ASPECT_COLOR_BIT);
  fLayers := 1;
  fState.Layout := VK_IMAGE_LAYOUT_UNDEFINED;
  fState.Use    := iuNone;
end;

procedure TvgFrameImage.Reset(aImage: TVkImage; aLayers: TVkUInt32; aLayout: TVkImageLayout;
  aStages: TVkPipelineStageFlags; aWriteAccess: TVkAccessFlags; aHasContent: Boolean);
begin
  fImage      := aImage;
  fLayers     := aLayers;
  if fLayers = 0 then fLayers := 1;
  fHasContent := aHasContent;
  fState.Layout      := aLayout;
  fState.Use         := iuNone;
  fState.Stages      := aStages;
  fState.WriteAccess := aWriteAccess;
  fState.Fresh       := False;
end;

procedure TvgFrameImage.Assume(aLayout: TVkImageLayout; aUse: TvgImageUse;
  aStages: TVkPipelineStageFlags; aWriteAccess: TVkAccessFlags);
begin
  fState.Layout      := aLayout;
  fState.Use         := aUse;
  fState.Stages      := aStages;
  fState.WriteAccess := aWriteAccess;
  fState.Fresh       := False;
end;

procedure TvgFrameImage.MarkUsed;
begin
  fState.Fresh := False;
end;

{ TvgFramePass }

constructor TvgFramePass.Create(const aName: string; const aExecute: TvgFramePassExecute);
begin
  inherited Create;
  fName    := aName;
  fEnabled := True;
  fExecute := aExecute;
  fUses    := TList<TvgFramePassUse>.Create;
end;

destructor TvgFramePass.Destroy;
begin
  fUses.Free;
  inherited;
end;

function TvgFramePass.UseImage(aImage: TvgFrameImage; aUse: TvgImageUse; aDiscard: Boolean): TvgFramePass;
var
  U : TvgFramePassUse;
begin
  U.Image   := aImage;
  U.Use     := aUse;
  U.Discard := aDiscard;
  U.SrcQueueFamily := VK_QUEUE_FAMILY_IGNORED;
  U.DstQueueFamily := VK_QUEUE_FAMILY_IGNORED;
  if Assigned(aImage) then
    fUses.Add(U);
  Result := Self;
end;

function TvgFramePass.UseImageTransfer(aImage: TvgFrameImage; aUse: TvgImageUse;
  aSrcQueueFamily, aDstQueueFamily: TVkUInt32): TvgFramePass;
var
  U : TvgFramePassUse;
begin
  U.Image   := aImage;
  U.Use     := aUse;
  U.Discard := False;
  U.SrcQueueFamily := aSrcQueueFamily;
  U.DstQueueFamily := aDstQueueFamily;
  if Assigned(aImage) then
    fUses.Add(U);
  Result := Self;
end;

{ TvgFramePassList }

constructor TvgFramePassList.Create;
begin
  inherited Create;
  fImages := TObjectList<TvgFrameImage>.Create(True);
  fPasses := TObjectList<TvgFramePass>.Create(True);
end;

destructor TvgFramePassList.Destroy;
begin
  fPasses.Free;
  fImages.Free;
  inherited;
end;

function TvgFramePassList.AddImage(const aName: string; aAspect: TVkImageAspectFlags): TvgFrameImage;
begin
  Result := TvgFrameImage.Create(aName);
  Result.Aspect := aAspect;
  fImages.Add(Result);
end;

function TvgFramePassList.FindImage(const aName: string): TvgFrameImage;
var
  I : Integer;
begin
  for I := 0 to fImages.Count - 1 do
    if SameText(fImages[I].Name, aName) then
      Exit(fImages[I]);
  Result := nil;
end;

function TvgFramePassList.AddPass(const aName: string; const aExecute: TvgFramePassExecute): TvgFramePass;
begin
  Result := TvgFramePass.Create(aName, aExecute);
  fPasses.Add(Result);
end;

function TvgFramePassList.FindPass(const aName: string): TvgFramePass;
var
  I : Integer;
begin
  for I := 0 to fPasses.Count - 1 do
    if SameText(fPasses[I].Name, aName) then
      Exit(fPasses[I]);
  Result := nil;
end;

procedure TvgFramePassList.ClearPasses;
begin
  fPasses.Clear;
end;

procedure TvgFramePassList.Validate;
var
  Written : TList<TvgFrameImage>;
  P, U : Integer;
  Pass : TvgFramePass;
  Use  : TvgFramePassUse;
begin
  Written := TList<TvgFrameImage>.Create;
  try
    for P := 0 to fPasses.Count - 1 do
    begin
      Pass := fPasses[P];
      if not Pass.Enabled then Continue;

      for U := 0 to Pass.UseList.Count - 1 do
      begin
        Use := Pass.UseList[U];
        if Use.Discard or Use.Image.HasContent or Written.Contains(Use.Image) then
          Continue;
        raise EvgFramePassError.CreateFmt(
          'Frame pass "%s" uses image "%s" as %s, but no earlier pass writes it',
          [Pass.Name, Use.Image.Name, vgImageUseNames[Use.Use]]);
      end;

      for U := 0 to Pass.UseList.Count - 1 do
      begin
        Use := Pass.UseList[U];
        if vgImageUseWrites(Use.Use) and not Written.Contains(Use.Image) then
          Written.Add(Use.Image);
      end;
    end;
  finally
    Written.Free;
  end;
end;

procedure TvgFramePassList.AddBarrier(aImage: TvgFrameImage; aUse: TvgImageUse;
  aDiscard: Boolean; aSrcQF, aDstQF: TVkUInt32);
var
  S : TvgImageState;
  B : TVkImageMemoryBarrier;
  Src, Dst : TVkPipelineStageFlags;
begin
  if not Assigned(aImage) or (aImage.Image = VK_NULL_HANDLE) then Exit;

  S := aImage.fState;
  if not vgPlanImageBarrier(S, aImage.Image, aImage.Aspect, aImage.Layers,
                            aUse, aDiscard, aSrcQF, aDstQF, B, Src, Dst) then
    Exit;
  aImage.fState := S;

  if fCount >= Length(fBarriers) then
    SetLength(fBarriers, fCount + 8);
  fBarriers[fCount] := B;
  Inc(fCount);
  fSrc := fSrc or Src;
  fDst := fDst or Dst;
end;

procedure TvgFramePassList.Flush;
begin
  if fCount = 0 then Exit;
  if Assigned(fEmit) then
  begin
    fEmit(fSrc, fDst, fCount, @fBarriers[0]);
    Inc(fEmitted);
  end;
  fCount := 0;
  fSrc   := 0;
  fDst   := 0;
end;

procedure TvgFramePassList.Execute(const aEmit: TvgBarrierEmit; const aOnPass: TvgPassBegin);
var
  P, U : Integer;
  Pass : TvgFramePass;
  Use  : TvgFramePassUse;
  OldEmit : TvgBarrierEmit;
  Exec : TvgFramePassExecute;
begin
  Validate;

  OldEmit := fEmit;
  fEmit   := aEmit;
  try
    for P := 0 to fPasses.Count - 1 do
    begin
      Pass := fPasses[P];
      if not Pass.Enabled then Continue;

      if Assigned(aOnPass) then
        aOnPass(Pass);

      fCount := 0;
      fSrc   := 0;
      fDst   := 0;
      for U := 0 to Pass.UseList.Count - 1 do
      begin
        Use := Pass.UseList[U];
        AddBarrier(Use.Image, Use.Use, Use.Discard, Use.SrcQueueFamily, Use.DstQueueFamily);
      end;
      Flush;

      Exec := Pass.Execute;
      if Assigned(Exec) then
        Exec(Pass);

      //The pass did what it declared: a later request for the same use must
      //be ordered after it.  An image the pass moved on itself (through
      //Transition or Assume) already says so.
      for U := 0 to Pass.UseList.Count - 1 do
      begin
        Use := Pass.UseList[U];
        if Use.Image.fState.Use = Use.Use then
          Use.Image.MarkUsed;
      end;
    end;
  finally
    fEmit := OldEmit;
  end;
end;

procedure TvgFramePassList.Transition(aImage: TvgFrameImage; aUse: TvgImageUse;
  aDiscard: Boolean; const aEmit: TvgBarrierEmit; aSrcQueueFamily, aDstQueueFamily: TVkUInt32);
var
  OldEmit : TvgBarrierEmit;
  OldCount : Integer;
  OldSrc, OldDst : TVkPipelineStageFlags;
begin
  //Its own batch: this can run inside a pass, between Execute's batches.
  OldEmit  := fEmit;
  OldCount := fCount;
  OldSrc   := fSrc;
  OldDst   := fDst;
  try
    if Assigned(aEmit) then
      fEmit := aEmit;
    fCount := 0;
    fSrc   := 0;
    fDst   := 0;
    AddBarrier(aImage, aUse, aDiscard, aSrcQueueFamily, aDstQueueFamily);
    Flush;
  finally
    fEmit  := OldEmit;
    fCount := OldCount;
    fSrc   := OldSrc;
    fDst   := OldDst;
  end;
end;

end.
