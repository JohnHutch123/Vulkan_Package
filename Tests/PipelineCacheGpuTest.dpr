program PipelineCacheGpuTest;
{$APPTYPE CONSOLE}

// Optional GPU test of the device's pipeline cache, outside the CPU-only
// RunTests.bat.  No window or swapchain is needed.  Run it with
//   powershell -ExecutionPolicy Bypass -File Tests\RunStorageGpuTest.ps1 -Test PipelineCacheGpuTest
// It writes only to a temporary folder (vgUserDataRoot), never to the real
// per-user folder.
uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Vulkan,
  PasVulkan.Framework,
  Vulkan_Components,
  Vulkan_Components_Lookups;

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

procedure WriteJunk(const FileName: string);
var
  B: TBytes;
  I: Integer;
begin
  SetLength(B, 256);
  for I := 0 to High(B) do B[I] := Byte(I * 7 + 3);
  TFile.WriteAllBytes(FileName, B);
end;

procedure Run;
var
  Instance: TvgInstance;
  Physical: TvgPhysicalDevice;
  Device: TvgLogicalDevice;
  Validation: TValidation;
  Root, FileName: string;
begin
  Root := TPath.Combine(TPath.GetTempPath, 'vgPipelineCacheGpuTest_' + TPath.GetGUIDFileName(False));
  vgUserDataRoot := Root;

  Instance := TvgInstance.Create(nil);
  Physical := TvgPhysicalDevice.Create(nil);
  Device := TvgLogicalDevice.Create(nil);
  Validation := TValidation.Create;
  try
    Instance.Validation := True;
    Instance.OnInstanceDebugUtilsMessengerCallback := Validation.MessageCallback;
    Physical.Instance := Instance;
    Device.Instance := Instance;
    Device.PhysicalDevice := Physical;
    Instance.Active := True;
    if not Assigned(Device.VulkanDevice) then
      raise Exception.Create('Could not create a Vulkan device');

    Writeln('--- first run: no saved cache ---');
    FileName := Device.PipelineCacheFileName;
    Writeln('  cache file: ', FileName);
    Check('file name is in vgUserDataRoot', SameText(ExtractFileDir(FileName), Root));
    Check('file name is PipelineCache_<vendor>_<device>.bin',
          ExtractFileName(FileName).StartsWith('PipelineCache_') and SameText(ExtractFileExt(FileName), '.bin'));
    Check('enabled device has a cache handle', Device.PipelineCacheHandle <> VK_NULL_HANDLE);
    Check('vgPipelineCacheFor finds it from the TpvVulkanDevice',
          vgPipelineCacheFor(Device.VulkanDevice) = Device.PipelineCacheHandle);
    Check('nothing loaded on the first run', not Device.PipelineCacheLoaded);

    Writeln('--- disable saves ---');
    Device.Active := False;
    Check('handle gone once disabled', Device.PipelineCacheHandle = VK_NULL_HANDLE);
    Check('cache file written', FileExists(FileName));
    Check('cache file holds more than the UUID', FileExists(FileName) and (TFile.GetSize(FileName) > VK_UUID_SIZE));
    Check('no temporary file left', not FileExists(FileName + '.tmp'));

    Writeln('--- second run loads it ---');
    Device.Active := True;
    Check('device enabled again', Assigned(Device.VulkanDevice));
    Check('saved cache loaded', Device.PipelineCacheLoaded);
    Check('loaded cache has a handle', Device.PipelineCacheHandle <> VK_NULL_HANDLE);
    Device.Active := False;

    Writeln('--- damaged file is ignored ---');
    WriteJunk(FileName);
    Device.Active := True;
    Check('device enabled with a damaged file', Assigned(Device.VulkanDevice));
    Check('damaged file not loaded', not Device.PipelineCacheLoaded);
    Check('empty cache used instead', Device.PipelineCacheHandle <> VK_NULL_HANDLE);
    Device.Active := False;
    Check('damaged file replaced by a good one on disable',
          FileExists(FileName) and (TFile.GetSize(FileName) > VK_UUID_SIZE));

    Writeln('--- PipelineCacheON False ---');
    Device.PipelineCacheON := False;
    Device.Active := True;
    Check('no cache handle with the cache off', Device.PipelineCacheHandle = VK_NULL_HANDLE);
    Check('vgPipelineCacheFor answers VK_NULL_HANDLE', vgPipelineCacheFor(Device.VulkanDevice) = VK_NULL_HANDLE);
    Check('nothing loaded with the cache off', not Device.PipelineCacheLoaded);
  finally
    if Assigned(Device.VulkanDevice) then Device.VulkanDevice.WaitIdle;
    Device.Free; Physical.Free; Instance.Free;
    Check('no Vulkan validation errors', Validation.Errors = 0);
    Validation.Free;
    vgUserDataRoot := '';
    if DirectoryExists(Root) then TDirectory.Delete(Root, True);
  end;
end;

begin
  try Run;
  except on E: Exception do begin Inc(Failures); Writeln('FAIL ', E.ClassName, ': ', E.Message); end; end;
  if Failures = 0 then Writeln('ALL GPU CHECKS PASSED')
  else Writeln(Failures, ' GPU CHECKS FAILED');
  ExitCode := Ord(Failures <> 0);
end.
