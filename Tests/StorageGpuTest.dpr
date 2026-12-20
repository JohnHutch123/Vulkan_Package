program StorageGpuTest;
{$APPTYPE CONSOLE}

// Optional GPU smoke test, intentionally outside the CPU-only RunTests.bat.
// No window or swapchain is needed. Build Win64 to use 64-bit SDK validation.
uses
  System.SysUtils,
  Vulkan,
  PasVulkan.Framework,
  Vulkan_Components,
  Vulkan_Components_Lookups,
  Vulkan_Components_DataStore;

type
  TStore = class(TvgVulkanDataStore)
  public
    procedure SetDevice(Device: TpvVulkanDevice);
    function Slot(Frame: TvgFrame): Integer;
  end;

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

procedure TStore.SetDevice(Device: TpvVulkanDevice);
begin
  FVulkanDevice := Device;
  FExtraBufferUsage := TVkBufferUsageFlags(VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
end;

function TStore.Slot(Frame: TvgFrame): Integer;
begin Result := FrameSlot(Frame); end;

function Readback(Device: TpvVulkanDevice; Size: TVkDeviceSize): TpvVulkanBuffer;
begin
  Result := TpvVulkanBuffer.Create(Device, Size,
    TVkBufferUsageFlags(VK_BUFFER_USAGE_TRANSFER_DST_BIT),
    VK_SHARING_MODE_EXCLUSIVE, [],
    TVkMemoryPropertyFlags(VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) or
    TVkMemoryPropertyFlags(VK_MEMORY_PROPERTY_HOST_COHERENT_BIT),
    0, 0, 0, 0, 0, 0, 0, [TpvVulkanBufferFlag.OwnSingleMemoryChunk]);
end;

procedure RecordReadback(Cmd: TvgCommandBuffer; Source, Dest: TpvVulkanBuffer);
var Barrier: TVkBufferMemoryBarrier; Copy: TVkBufferCopy;
begin
  Barrier := Default(TVkBufferMemoryBarrier);
  Barrier.sType := VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER;
  Barrier.srcQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
  Barrier.dstQueueFamilyIndex := VK_QUEUE_FAMILY_IGNORED;
  Barrier.buffer := Source.Handle;
  Barrier.size := Source.Size;
  Barrier.srcAccessMask := TVkAccessFlags(VK_ACCESS_MEMORY_WRITE_BIT);
  Barrier.dstAccessMask := TVkAccessFlags(VK_ACCESS_TRANSFER_READ_BIT);
  Cmd.CmdPipelineBarrier(TVkPipelineStageFlags(VK_PIPELINE_STAGE_ALL_COMMANDS_BIT),
    TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT), 0, 0, nil, 1, @Barrier, 0, nil);
  Copy := Default(TVkBufferCopy);
  Copy.size := Source.Size;
  Cmd.CmdCopyBuffer(Source.Handle, Dest.Handle, 1, @Copy);
  Barrier.buffer := Dest.Handle;
  Barrier.srcAccessMask := TVkAccessFlags(VK_ACCESS_TRANSFER_WRITE_BIT);
  Barrier.dstAccessMask := TVkAccessFlags(VK_ACCESS_HOST_READ_BIT);
  Cmd.CmdPipelineBarrier(TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT),
    TVkPipelineStageFlags(VK_PIPELINE_STAGE_HOST_BIT), 0, 0, nil, 1, @Barrier, 0, nil);
end;

function ReadX(Buffer: TpvVulkanBuffer; Offset: Integer = 0): Single;
var P: Pointer;
begin
  P := Buffer.Memory.MapMemory(0, Buffer.Size);
  try Result := PSingle(PByte(P) + Offset)^;
  finally Buffer.Memory.UnmapMemory; end;
end;

procedure Run;
var
  Instance: TvgInstance;
  Physical: TvgPhysicalDevice;
  Device: TvgLogicalDevice;
  Pool: TvgCommandBufferPool;
  DS, Other: TStore;
  A, B, C, D: TvgFrame;
  CA, CB: TvgCommandBuffer;
  RA, RB: TpvVulkanBuffer;
  Validation: TValidation;
  Obj, OtherObj, SA, SB: Integer;
  OriginalHandle: TVkBuffer;
begin
  Instance := TvgInstance.Create(nil);
  Physical := TvgPhysicalDevice.Create(nil);
  Device := TvgLogicalDevice.Create(nil);
  Pool := TvgCommandBufferPool.Create(nil);
  DS := TStore.Create(nil); Other := TStore.Create(nil);
  A := TvgFrame.Create(nil); B := TvgFrame.Create(nil);
  C := TvgFrame.Create(nil); D := TvgFrame.Create(nil);
  Validation := TValidation.Create;
  RA := nil; RB := nil;
  try
    Instance.Validation := True;
    Instance.SyncValidation := True;
    Instance.OnInstanceDebugUtilsMessengerCallback := Validation.MessageCallback;
    Physical.Instance := Instance;
    Device.Instance := Instance;
    Device.PhysicalDevice := Physical;
    Instance.Active := True;
    if not Assigned(Device.VulkanDevice) then
      raise Exception.Create('Could not create a Vulkan device');
    Writeln('Khronos synchronization validation active: ', Instance.ValidationLayerActive);
    Pool.Device := Device;
    Pool.QueueFamilyType := VGT_GRAPHIC;
    Pool.QueueCreateFlags := [CP_RESET_COMMAND_BUFFER];
    Pool.SetUpBufferArrays(2);
    Pool.Active := True;
    CA := Pool.AcquireFrameCommand(0); CA.Active := True;
    CB := Pool.AcquireFrameCommand(1); CB.Active := True;
    DS.SetDevice(Device.VulkanDevice); Other.SetDevice(Device.VulkanDevice);
    DS.SetupVertexAttributes([vdtPosition]);
    Other.SetupVertexAttributes([vdtPosition]);
    Obj := DS.AddDataObject(False); OtherObj := Other.AddDataObject(False);
    DS.SetObjectVertexCount(Obj, 4);
    Other.SetObjectVertexCount(OtherObj, 4);
    DS.SetObjectVertexPosition(Obj, 0, 10, 0, 0);
    Other.SetObjectVertexPosition(OtherObj, 0, 30, 0, 0);
    A.FrameIndex := 0; B.FrameIndex := 0;

    CA.BeginRecording;
    DS.UploadFrameData(CA, Pool, A);
    Other.UploadFrameData(CA, Pool, A); // Two stores, one submission/receipt.
    SA := DS.Slot(A);
    RA := Readback(Device.VulkanDevice, DS.GetVulkanVertexBuffer(SA).Size);
    RecordReadback(CA, DS.GetVulkanVertexBuffer(SA), RA);
    CA.EndRecording;
    DS.SetObjectVertexPosition(Obj, 0, 20, 0, 0);
    CB.BeginRecording;
    DS.UploadFrameData(CB, Pool, B);
    SB := DS.Slot(B);
    RB := Readback(Device.VulkanDevice, DS.GetVulkanVertexBuffer(SB).Size);
    RecordReadback(CB, DS.GetVulkanVertexBuffer(SB), RB);
    CB.EndRecording;
    Check('windows with the same frame number own distinct VkBuffers',
      DS.GetVulkanVertexBuffer(SA).Handle <> DS.GetVulkanVertexBuffer(SB).Handle);
    // Submit in the reverse of recording order: neither window depends on
    // the other's slot, staging memory or dirty flag.
    CB.ExecuteCommand(Device.VulkanDevice.GraphicsQueue,
      TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT), nil, nil, True, False);
    CA.ExecuteCommand(Device.VulkanDevice.GraphicsQueue,
      TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT), nil, nil, True, False);
    CA.WaitOnFence; CB.WaitOnFence;
    Check('first recorded window reads its original value', ReadX(RA) = 10);
    Check('other window reads the newer value', ReadX(RB) = 20);
    Check('two stores commit through the same primary submission', not Other.GetDataDirty(Other.Slot(A)));
    Check('later edit keeps first window dirty', DS.GetDataDirty(SA));
    Check('second window is clean after submission', not DS.GetDataDirty(SB));

    CA.PrepareForRecording; CA.BeginRecording;
    DS.SetObjectVertexPosition(Obj, 0, 77, 0, 0);
    DS.UploadFrameData(CA, Pool, A);
    CA.EndRecording; // Deliberately discard without submitting.
    Check('abandoned primary keeps upload pending', DS.GetDataDirty(SA));
    CA.Reset; CA.BeginRecording;
    DS.UploadFrameData(CA, Pool, A);
    RecordReadback(CA, DS.GetVulkanVertexBuffer(SA), RA);
    CA.EndRecording;
    CA.ExecuteCommand(Device.VulkanDevice.GraphicsQueue,
      TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT), nil, nil, True, True);
    Check('discarded upload is retried and reaches device memory', ReadX(RA) = 77);
    Check('retry commits after its submission', not DS.GetDataDirty(SA));

    CA.PrepareForRecording; CA.BeginRecording;
    DS.SetObjectVertexPosition(Obj, 2, 123, 0, 0);
    DS.UploadFrameData(CA, Pool, A);
    RecordReadback(CA, DS.GetVulkanVertexBuffer(SA), RA);
    CA.EndRecording;
    CA.ExecuteCommand(Device.VulkanDevice.GraphicsQueue,
      TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT), nil, nil, True, True);
    Check('partial upload preserves untouched vertex bytes', ReadX(RA) = 77);
    Check('partial upload reaches the correct byte offset',
      ReadX(RA, 2 * DS.GetStride(BINDING_VERTEX)) = 123);

    OriginalHandle := DS.GetVulkanVertexBuffer(SA).Handle;
    CA.PrepareForRecording; CA.BeginRecording;
    C.FrameIndex := 1; D.FrameIndex := 0;
    DS.UploadFrameData(CA, Pool, C);
    DS.UploadFrameData(CA, Pool, D);
    Check('more window frames than NumFrames allocate an extra slot', DS.Slot(D) >= DS.NumFrames);
    Check('adding a window preserves an existing VkBuffer',
      DS.GetVulkanVertexBuffer(SA).Handle = OriginalHandle);
    RecordReadback(CA, DS.GetVulkanVertexBuffer(DS.Slot(D)), RB);
    CA.EndRecording;
    CA.ExecuteCommand(Device.VulkanDevice.GraphicsQueue,
      TVkPipelineStageFlags(VK_PIPELINE_STAGE_TRANSFER_BIT), nil, nil, True, True);
    Check('extra window slot receives a complete upload', ReadX(RB) = 77);
    Device.VulkanDevice.WaitIdle;
  finally
    if Assigned(Device.VulkanDevice) then Device.VulkanDevice.WaitIdle;
    RB.Free; RA.Free;
    DS.Free; Other.Free;
    D.Free; C.Free; B.Free; A.Free;
    Pool.Free;
    Device.Free; Physical.Free; Instance.Free;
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
