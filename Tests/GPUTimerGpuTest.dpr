program GPUTimerGpuTest;
{$APPTYPE CONSOLE}

// Optional GPU test of the frame timer, outside the CPU-only RunTests.bat.
// No window or swapchain is needed.  Run it with
//   powershell -ExecutionPolicy Bypass -File Tests\RunStorageGpuTest.ps1 -Test GPUTimerGpuTest
//
// A command buffer with a timer attached records two named sections around
// buffer fills, is submitted and waited for, and is recorded again: the
// second recording reads the first one's timestamps back into the stats.
uses
  System.SysUtils,
  Vulkan,
  PasVulkan.Framework,
  Vulkan_Components,
  Vulkan_Components_Lookups,
  Vulkan_GPUTimer;

type
  TValidation = class
    Errors: Integer;
    function MessageCallback(const Severity: TVkDebugUtilsMessageSeverityFlagsEXT;
      const Types: TVkDebugUtilsMessageTypeFlagsEXT;
      const Data: PVkDebugUtilsMessengerCallbackDataEXT;
      const UserData: Pointer): TVkBool32;
  end;

var
  Failures: Integer;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Inc(Failures); Writeln('  FAIL ', Name); end;
end;

function TValidation.MessageCallback(const Severity: TVkDebugUtilsMessageSeverityFlagsEXT;
  const Types: TVkDebugUtilsMessageTypeFlagsEXT;
  const Data: PVkDebugUtilsMessengerCallbackDataEXT;
  const UserData: Pointer): TVkBool32;
begin
  if (Severity and TVkDebugUtilsMessageSeverityFlagsEXT(VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT)) <> 0 then
  begin
    Inc(Errors);
    Writeln('VALIDATION ERROR: ', string(AnsiString(Data.pMessage)));
  end;
  Result := VK_FALSE;
end;

function Find(const T: TvgGPUTimings; const aName: string; out aTiming: TvgGPUTiming): Boolean;
var
  I : Integer;
begin
  for I := 0 to High(T) do
    if T[I].Name = aName then
    begin
      aTiming := T[I];
      Exit(True);
    end;
  Result := False;
end;

procedure RecordFrame(Cmd: TvgCommandBuffer; Buffer: TpvVulkanBuffer; Device: TvgLogicalDevice);
begin
  Cmd.PrepareForRecording;
  Cmd.BeginRecording;
  Cmd.GPUSection('Fill A');
  Cmd.CmdFillBuffer(Buffer.Handle, 0, VK_WHOLE_SIZE, $11111111);
  Cmd.GPUSection('Fill B');
  Cmd.CmdFillBuffer(Buffer.Handle, 0, VK_WHOLE_SIZE, $22222222);
  Cmd.EndRecording;
  Cmd.ExecuteCommand(Device.VulkanDevice.GraphicsQueue,
    TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT), nil, nil, True, True);
end;

procedure Run;
var
  Instance: TvgInstance;
  Physical: TvgPhysicalDevice;
  Device: TvgLogicalDevice;
  Pool: TvgCommandBufferPool;
  Cmd: TvgCommandBuffer;
  Buffer: TpvVulkanBuffer;
  Stats: TvgGPUTimingStats;
  Timer: TvgGPUFrameTimer;
  Validation: TValidation;
  T: TvgGPUTimings;
  A, B, Total: TvgGPUTiming;
  Family: TVkUInt32;
begin
  Instance := TvgInstance.Create(nil);
  Physical := TvgPhysicalDevice.Create(nil);
  Device := TvgLogicalDevice.Create(nil);
  Pool := TvgCommandBufferPool.Create(nil);
  Validation := TValidation.Create;
  Stats := TvgGPUTimingStats.Create;
  Timer := nil; Buffer := nil;
  try
    Instance.Validation := True;
    Instance.OnInstanceDebugUtilsMessengerCallback := Validation.MessageCallback;
    Physical.Instance := Instance;
    Device.Instance := Instance;
    Device.PhysicalDevice := Physical;
    Instance.Active := True;
    if not Assigned(Device.VulkanDevice) then
      raise Exception.Create('Could not create a Vulkan device');

    Pool.Device := Device;
    Pool.QueueFamilyType := VGT_GRAPHIC;
    Pool.QueueCreateFlags := [CP_RESET_COMMAND_BUFFER];
    Pool.SetUpBufferArrays(1);
    Pool.Active := True;
    Cmd := Pool.AcquireFrameCommand(0); Cmd.Active := True;

    Buffer := TpvVulkanBuffer.Create(Device.VulkanDevice, 64 * 1024 * 1024,
      TVkBufferUsageFlags(VK_BUFFER_USAGE_TRANSFER_DST_BIT),
      VK_SHARING_MODE_EXCLUSIVE, [],
      TVkMemoryPropertyFlags(VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT),
      0, 0, 0, 0, 0, 0, 0, [TpvVulkanBufferFlag.OwnSingleMemoryChunk]);

    Family := Device.VulkanDevice.GraphicsQueue.QueueFamilyIndex;
    Timer := TvgGPUFrameTimer.Create(Device.VulkanDevice, Family, Stats);
    Writeln('  timestamps on the graphics queue: ', vgTimestampsSupported(Device.VulkanDevice, Family));
    Check('timer supported where the queue has timestamps',
          Timer.Supported = vgTimestampsSupported(Device.VulkanDevice, Family));
    if not Timer.Supported then
    begin
      Writeln('  (no timestamps on this GPU: nothing more to check)');
      Exit;
    end;

    Cmd.GPUTimer := Timer;

    Writeln('--- first recording ---');
    RecordFrame(Cmd, Buffer, Device);
    Check('nothing read back after one frame', Stats.FrameCount = 0);
    Check('no section open after EndRecording', Cmd.GPUSectionName = '');

    Writeln('--- second recording reads the first back ---');
    RecordFrame(Cmd, Buffer, Device);
    Check('one frame read back', Stats.FrameCount = 1);
    T := Stats.Timings;
    Check('Fill A timed', Find(T, 'Fill A', A));
    Check('Fill B timed', Find(T, 'Fill B', B));
    Check('Total present', Find(T, vgGPUTimingTotal, Total));
    Writeln(Format('  Fill A %.3f ms, Fill B %.3f ms, Total %.3f ms', [A.LastMs, B.LastMs, Total.LastMs]));
    Check('sections take time', (A.LastMs > 0) and (B.LastMs > 0));
    Check('sections under a second', (A.LastMs < 1000) and (B.LastMs < 1000));
    Check('sections fit in the total', A.LastMs + B.LastMs <= Total.LastMs + 1e-6);
    Writeln('  ', Stats.Summary);

    Writeln('--- an unsubmitted recording is not read back ---');
    Cmd.PrepareForRecording;
    Cmd.BeginRecording;
    Cmd.GPUSection('Never');
    Cmd.CmdFillBuffer(Buffer.Handle, 0, VK_WHOLE_SIZE, 0);
    Cmd.EndRecording;
    Cmd.Reset;
    RecordFrame(Cmd, Buffer, Device);
    T := Stats.Timings;
    Check('a never-submitted section is not counted', not Find(T, 'Never', A));

    Device.VulkanDevice.WaitIdle;
    Cmd.GPUTimer := nil;
  finally
    if Assigned(Device.VulkanDevice) then Device.VulkanDevice.WaitIdle;
    Timer.Free;
    Buffer.Free;
    Pool.Free;
    Device.Free; Physical.Free; Instance.Free;
    Stats.Free;
    Check('no Vulkan validation errors', Validation.Errors = 0);
    Validation.Free;
  end;
end;

begin
  try Run;
  except on E: Exception do begin Inc(Failures); Writeln('FAIL ', E.ClassName, ': ', E.Message); end; end;
  if Failures = 0 then Writeln('ALL GPU CHECKS PASSED')
  else Writeln(Failures, ' GPU CHECKS FAILED');
  ExitCode := Ord(Failures <> 0);
end.
