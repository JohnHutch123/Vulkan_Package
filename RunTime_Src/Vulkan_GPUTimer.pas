unit Vulkan_GPUTimer;

(******************************************************************************
 *  GPU timing of a frame with Vulkan timestamp queries.                      *
 *                                                                            *
 *  TvgGPUFrameTimer - one per frame in flight.  Writes a timestamp each time *
 *                     the recording moves on to a new named section          *
 *                     ('Uploads', 'Scene', 'HUD' ...), and reads the last    *
 *                     recording's timestamps back the next time the frame    *
 *                     records, when its fence has already been waited on -   *
 *                     so the GPU is never waited for.                        *
 *  TvgGPUTimingStats - the milliseconds per section, averaged over the last  *
 *                     frames.  Thread-safe: the render thread adds, the      *
 *                     main thread (HUD, application) reads.                  *
 *                                                                            *
 *  The idea is PasVulkan's TpvTimerQuery; the code is not, because that one  *
 *  needs the hostQueryReset feature and waits on its results.  Timestamps    *
 *  are only written outside render passes: inside a multiview pass (stereo)  *
 *  each one would take a query per view.                                     *
 ******************************************************************************)

interface

{$INCLUDE VulkanPackage.inc}

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  Vulkan,
  PasVulkan.Types,
  PasVulkan.Framework;

const
  vgGPUTimerMaxStamps   = 32;   //section changes per frame; more are merged into the open section
  vgGPUTimingAverageOf  = 30;   //frames averaged by TvgGPUTimingStats
  vgGPUTimingOther      = 'Other';
  vgGPUTimingTotal      = 'Total';

type
  { One section's time.  AverageMs over the last vgGPUTimingAverageOf frames
    (a frame without the section counts as 0), LastMs from the newest frame. }
  TvgGPUTiming = record
    Name      : string;
    AverageMs : Double;
    LastMs    : Double;
  end;
  TvgGPUTimings = TArray<TvgGPUTiming>;

  { Section times of recent frames.  AddFrame is called by the frame timers,
    Timings by whoever shows them. }
  TvgGPUTimingStats = class
  private
    fLock    : TCriticalSection;
    fNames   : TList<string>;                 //every section seen, in first-seen order
    fFrames  : array of TArray<Double>;       //ring: ms per entry of fNames
    fTotals  : array of Double;               //ring: whole frame ms
    fNext    : Integer;
    fCount   : Integer;
    function  NameIndex(const aName: string): Integer;
  public
    constructor Create;
    destructor Destroy; override;

    { One frame: a name and milliseconds per section (a name may repeat; its
      times are added), and the whole frame from first to last stamp. }
    procedure AddFrame(const aNames: array of string; const aMs: array of Double; aTotalMs: Double);
    procedure Clear;

    { Every section in first-seen order, then 'Total'.  Empty before the
      first frame. }
    function Timings: TvgGPUTimings;
    { 'GPU 3.21 ms  Scene 2.90  Uploads 0.10 ...': the average total, then
      each section's average, largest first.  '' before the first frame. }
    function Summary: string;
    { Frames averaged so far, up to vgGPUTimingAverageOf. }
    function FrameCount: Integer;
  end;

  { The timestamps of one frame's command buffer.  FrameBegin right after
    the command buffer starts recording, Section at each change of what is
    being recorded, FrameEnd just before recording ends - all outside render
    passes. }
  TvgGPUFrameTimer = class
  private
    fDevice        : TpvVulkanDevice;
    fStats         : TvgGPUTimingStats;
    fPool          : TVkQueryPool;
    fTickMs        : Double;          //timestampPeriod in ms
    fMask          : TVkUInt64;       //timestampValidBits of the queue family
    fRecording     : Boolean;
    fStampCount    : Integer;         //written in the current or last recording
    fNames         : array[0..vgGPUTimerMaxStamps-1] of string;  //section ended by stamp I+1
    fCurrent       : string;
    fPending       : Boolean;         //the last recording's stamps are still to be read
    procedure Stamp(aCommandBuffer: TpvVulkanCommandBuffer);
    procedure Collect;
  public
    { aQueueFamilyIndex: the family the command buffer is submitted to.  The
      timer does nothing (Supported False) where that family has no
      timestamps. }
    constructor Create(aDevice: TpvVulkanDevice; aQueueFamilyIndex: TVkUInt32; aStats: TvgGPUTimingStats);
    destructor Destroy; override;

    { aLastSubmitted: the command buffer's previous recording was submitted
      (and has finished), so its timestamps can be read back first. }
    procedure FrameBegin(aCommandBuffer: TpvVulkanCommandBuffer; aLastSubmitted: Boolean = True);
    { Starts section aName, ending the open one.  Nothing happens outside a
      FrameBegin/FrameEnd pair, or when aName is already the open section. }
    procedure Section(aCommandBuffer: TpvVulkanCommandBuffer; const aName: string);
    procedure FrameEnd(aCommandBuffer: TpvVulkanCommandBuffer);

    function Supported: Boolean;
    property CurrentSection : string read fCurrent;
    property Recording      : Boolean read fRecording;
  end;

  { True when a queue family of aDevice can write timestamps. }
  function vgTimestampsSupported(aDevice: TpvVulkanDevice; aQueueFamilyIndex: TVkUInt32): Boolean;

implementation

function vgTimestampsSupported(aDevice: TpvVulkanDevice; aQueueFamilyIndex: TVkUInt32): Boolean;
begin
  Result := assigned(aDevice) and assigned(aDevice.PhysicalDevice) and
            (aQueueFamilyIndex < TVkUInt32(Length(aDevice.PhysicalDevice.QueueFamilyProperties))) and
            (aDevice.PhysicalDevice.QueueFamilyProperties[aQueueFamilyIndex].timestampValidBits > 0) and
            (aDevice.PhysicalDevice.Properties.limits.timestampPeriod > 0);
end;

{ TvgGPUTimingStats }

constructor TvgGPUTimingStats.Create;
begin
  inherited Create;
  fLock  := TCriticalSection.Create;
  fNames := TList<string>.Create;
  SetLength(fFrames, vgGPUTimingAverageOf);
  SetLength(fTotals, vgGPUTimingAverageOf);
end;

destructor TvgGPUTimingStats.Destroy;
begin
  FreeAndNil(fNames);
  FreeAndNil(fLock);
  inherited;
end;

function TvgGPUTimingStats.NameIndex(const aName: string): Integer;
begin
  Result := fNames.IndexOf(aName);
  if Result < 0 then
    Result := fNames.Add(aName);
end;

procedure TvgGPUTimingStats.AddFrame(const aNames: array of string; const aMs: array of Double; aTotalMs: Double);
var
  I, N : Integer;
  Row  : TArray<Double>;
begin
  fLock.Enter;
  try
    for I := 0 to High(aNames) do
      NameIndex(aNames[I]);

    SetLength(Row, fNames.Count);
    for I := 0 to High(Row) do Row[I] := 0;
    for I := 0 to High(aNames) do
      if I <= High(aMs) then
      begin
        N := fNames.IndexOf(aNames[I]);
        Row[N] := Row[N] + aMs[I];
      end;

    fFrames[fNext] := Row;
    fTotals[fNext] := aTotalMs;
    fNext := (fNext + 1) mod vgGPUTimingAverageOf;
    if fCount < vgGPUTimingAverageOf then Inc(fCount);
  finally
    fLock.Leave;
  end;
end;

procedure TvgGPUTimingStats.Clear;
var
  I : Integer;
begin
  fLock.Enter;
  try
    fNames.Clear;
    for I := 0 to High(fFrames) do fFrames[I] := nil;
    for I := 0 to High(fTotals) do fTotals[I] := 0;
    fNext  := 0;
    fCount := 0;
  finally
    fLock.Leave;
  end;
end;

function TvgGPUTimingStats.FrameCount: Integer;
begin
  fLock.Enter;
  try
    Result := fCount;
  finally
    fLock.Leave;
  end;
end;

function TvgGPUTimingStats.Timings: TvgGPUTimings;
var
  I, F, Slot, Newest : Integer;
  Sum, Total         : Double;
begin
  Result := nil;
  fLock.Enter;
  try
    if fCount = 0 then exit;
    Newest := (fNext + vgGPUTimingAverageOf - 1) mod vgGPUTimingAverageOf;

    SetLength(Result, fNames.Count + 1);
    for I := 0 to fNames.Count - 1 do
    begin
      Sum := 0;
      for F := 0 to fCount - 1 do
      begin
        Slot := (Newest - F + vgGPUTimingAverageOf) mod vgGPUTimingAverageOf;
        if I < Length(fFrames[Slot]) then
          Sum := Sum + fFrames[Slot][I];
      end;
      Result[I].Name      := fNames[I];
      Result[I].AverageMs := Sum / fCount;
      if I < Length(fFrames[Newest]) then
        Result[I].LastMs := fFrames[Newest][I]
      else
        Result[I].LastMs := 0;
    end;

    Total := 0;
    for F := 0 to fCount - 1 do
      Total := Total + fTotals[(Newest - F + vgGPUTimingAverageOf) mod vgGPUTimingAverageOf];
    I := fNames.Count;
    Result[I].Name      := vgGPUTimingTotal;
    Result[I].AverageMs := Total / fCount;
    Result[I].LastMs    := fTotals[Newest];
  finally
    fLock.Leave;
  end;
end;

function TvgGPUTimingStats.Summary: string;
var
  T        : TvgGPUTimings;
  I, J, N  : Integer;
  Tmp      : TvgGPUTiming;
  FS       : TFormatSettings;
begin
  Result := '';
  T := Timings;
  N := Length(T);
  if N = 0 then exit;

  FS := TFormatSettings.Invariant;
  Result := Format('GPU %.2f ms', [T[N-1].AverageMs], FS);

  //sections, largest first (a small insertion sort: a handful of entries)
  for I := 1 to N - 2 do
  begin
    Tmp := T[I];
    J   := I - 1;
    while (J >= 0) and (T[J].AverageMs < Tmp.AverageMs) do
    begin
      T[J+1] := T[J];
      Dec(J);
    end;
    T[J+1] := Tmp;
  end;

  for I := 0 to N - 2 do
    Result := Result + Format('  %s %.2f', [T[I].Name, T[I].AverageMs], FS);
end;

{ TvgGPUFrameTimer }

constructor TvgGPUFrameTimer.Create(aDevice: TpvVulkanDevice; aQueueFamilyIndex: TVkUInt32; aStats: TvgGPUTimingStats);
var
  Info : TVkQueryPoolCreateInfo;
  Bits : TVkUInt32;
begin
  inherited Create;
  fDevice := aDevice;
  fStats  := aStats;
  fPool   := VK_NULL_HANDLE;

  if not vgTimestampsSupported(aDevice, aQueueFamilyIndex) then exit;

  Bits := aDevice.PhysicalDevice.QueueFamilyProperties[aQueueFamilyIndex].timestampValidBits;
  if Bits >= 64 then
    fMask := TVkUInt64($FFFFFFFFFFFFFFFF)
  else
    fMask := (TVkUInt64(1) shl Bits) - 1;
  fTickMs := aDevice.PhysicalDevice.Properties.limits.timestampPeriod * 1e-6;

  FillChar(Info, SizeOf(Info), 0);
  Info.sType      := VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO;
  Info.queryType  := VK_QUERY_TYPE_TIMESTAMP;
  Info.queryCount := vgGPUTimerMaxStamps;
  if fDevice.Commands.CreateQueryPool(fDevice.Handle, @Info, fDevice.AllocationCallbacks, @fPool) <> VK_SUCCESS then
    fPool := VK_NULL_HANDLE;
end;

destructor TvgGPUFrameTimer.Destroy;
begin
  if fPool <> VK_NULL_HANDLE then
    fDevice.Commands.DestroyQueryPool(fDevice.Handle, fPool, fDevice.AllocationCallbacks);
  inherited;
end;

function TvgGPUFrameTimer.Supported: Boolean;
begin
  Result := fPool <> VK_NULL_HANDLE;
end;

procedure TvgGPUFrameTimer.Stamp(aCommandBuffer: TpvVulkanCommandBuffer);
begin
  //BOTTOM_OF_PIPE: the time everything recorded before it has finished, so
  //consecutive stamps split the frame into sections that add up.
  aCommandBuffer.CmdWriteTimestamp(VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, fPool, fStampCount);
  Inc(fStampCount);
end;

procedure TvgGPUFrameTimer.Collect;
var
  Raw   : array[0..vgGPUTimerMaxStamps-1] of TVkUInt64;
  Names : array of string;
  Ms    : array of Double;
  I     : Integer;
begin
  fPending := False;
  if (fStampCount < 2) or not assigned(fStats) then exit;

  //No WAIT bit: the frame's fence was waited on before it records again, so
  //the results are there; if a driver says otherwise this frame is skipped.
  if fDevice.Commands.GetQueryPoolResults(fDevice.Handle, fPool, 0, fStampCount,
                                          SizeOf(Raw), @Raw[0], SizeOf(TVkUInt64),
                                          TVkQueryResultFlags(VK_QUERY_RESULT_64_BIT)) <> VK_SUCCESS then
    exit;

  SetLength(Names, fStampCount - 1);
  SetLength(Ms, fStampCount - 1);
  for I := 0 to fStampCount - 2 do
  begin
    Names[I] := fNames[I];
    Ms[I]    := (((Raw[I+1] and fMask) - (Raw[I] and fMask)) and fMask) * fTickMs;
  end;

  fStats.AddFrame(Names, Ms, (((Raw[fStampCount-1] and fMask) - (Raw[0] and fMask)) and fMask) * fTickMs);
end;

procedure TvgGPUFrameTimer.FrameBegin(aCommandBuffer: TpvVulkanCommandBuffer; aLastSubmitted: Boolean);
begin
  if not Supported or not assigned(aCommandBuffer) then exit;

  if fPending and aLastSubmitted then
    Collect;
  fPending := False;

  aCommandBuffer.CmdResetQueryPool(fPool, 0, vgGPUTimerMaxStamps);
  fStampCount := 0;
  fCurrent    := vgGPUTimingOther;
  fRecording  := True;
  Stamp(aCommandBuffer);
end;

procedure TvgGPUFrameTimer.Section(aCommandBuffer: TpvVulkanCommandBuffer; const aName: string);
begin
  if not fRecording or not assigned(aCommandBuffer) then exit;
  if aName = fCurrent then exit;

  //Out of stamps: the rest of the frame counts towards the open section.
  if fStampCount >= vgGPUTimerMaxStamps - 1 then exit;

  fNames[fStampCount - 1] := fCurrent;
  Stamp(aCommandBuffer);
  fCurrent := aName;
end;

procedure TvgGPUFrameTimer.FrameEnd(aCommandBuffer: TpvVulkanCommandBuffer);
begin
  if not fRecording then exit;
  fRecording := False;
  if not assigned(aCommandBuffer) then exit;

  fNames[fStampCount - 1] := fCurrent;
  Stamp(aCommandBuffer);
  fPending := True;
end;

end.
