program PipelineCacheTest;

{$APPTYPE CONSOLE}

{ The pipeline cache settings and the per-user data folder, without a Vulkan
  device.

    - vgUserDataFolder: TPath.GetCachePath plus the exe name by default,
      vgUserDataRoot replacing it, aCreate making the folder;
    - the device defaults: PipelineCacheON True, no cache handle and nothing
      loaded before the device is enabled;
    - PipelineCacheFileName: '' with no file set and no physical device, a
      relative PipelineCacheFile joined to the user folder, a rooted one kept;
    - vgPipelineCacheFor answering VK_NULL_HANDLE for nil and for a device
      that holds no cache;
    - DFM storage: nothing written for the defaults, both properties written
      when changed.

  Creating, loading and saving a real cache needs a GPU: PipelineCacheGpuTest
  covers those. }

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Vulkan,
  Vulkan_Components_Lookups,
  Vulkan_Components;

var
  Failures : Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then
    Writeln('  ok   ', Name)
  else
  begin
    Writeln('  FAIL ', Name);
    Inc(Failures);
  end;
end;

function AsText(C: TComponent): string;
var
  Bin : TMemoryStream;
  Txt : TStringStream;
begin
  Bin := TMemoryStream.Create;
  Txt := TStringStream.Create('');
  try
    Bin.WriteComponent(C);
    Bin.Position := 0;
    ObjectBinaryToText(Bin, Txt);
    Result := Txt.DataString;
  finally
    Txt.Free;
    Bin.Free;
  end;
end;

procedure TestUserDataFolder;
var
  Expected, Root : string;
begin
  Writeln('--- vgUserDataFolder ---');

  vgUserDataRoot := '';
  Expected := TPath.Combine(TPath.GetCachePath, ChangeFileExt(ExtractFileName(ParamStr(0)), ''));
  Check('default is the cache path plus the exe name',
        SameText(vgUserDataFolder(False), Expected));
  Check('default ends with PipelineCacheTest',
        SameText(ExtractFileName(ExcludeTrailingPathDelimiter(vgUserDataFolder(False))), 'PipelineCacheTest'));

  Root := TPath.Combine(TPath.GetTempPath, 'vgUserDataTest_' + TPath.GetGUIDFileName(False));
  vgUserDataRoot := Root;
  try
    Check('vgUserDataRoot replaces the default', SameText(vgUserDataFolder(False), Root));
    Check('aCreate False does not make the folder', not DirectoryExists(Root));
    Check('aCreate True makes the folder', SameText(vgUserDataFolder(True), Root) and DirectoryExists(Root));
  finally
    vgUserDataRoot := '';
    if DirectoryExists(Root) then
      TDirectory.Delete(Root, True);
  end;
end;

procedure TestDeviceDefaults;
var
  Dev  : TvgLogicalDevice;
  Root : string;
begin
  Writeln('--- device defaults and file name ---');

  Root := TPath.Combine(TPath.GetTempPath, 'vgUserDataTest_' + TPath.GetGUIDFileName(False));
  vgUserDataRoot := Root;
  Dev := TvgLogicalDevice.Create(nil);
  try
    Check('PipelineCacheON defaults to True', Dev.PipelineCacheON);
    Check('PipelineCacheFile defaults to empty', Dev.PipelineCacheFile = '');
    Check('no cache handle before the device is enabled', Dev.PipelineCacheHandle = VK_NULL_HANDLE);
    Check('nothing loaded before the device is enabled', not Dev.PipelineCacheLoaded);
    Check('vgPipelineCacheFor(nil) is VK_NULL_HANDLE', vgPipelineCacheFor(nil) = VK_NULL_HANDLE);

    Check('default name needs a physical device', Dev.PipelineCacheFileName = '');

    Dev.PipelineCacheFile := 'MyCache.bin';
    Check('relative file is joined to the user folder',
          SameText(Dev.PipelineCacheFileName, TPath.Combine(Root, 'MyCache.bin')));

    Dev.PipelineCacheFile := TPath.Combine(TPath.GetTempPath, 'Rooted.bin');
    Check('rooted file is kept as it is',
          SameText(Dev.PipelineCacheFileName, TPath.Combine(TPath.GetTempPath, 'Rooted.bin')));

    Check('asking for the name does not make the folder', not DirectoryExists(Root));
  finally
    Dev.Free;
    vgUserDataRoot := '';
    if DirectoryExists(Root) then
      TDirectory.Delete(Root, True);
  end;
end;

procedure TestDfm;
var
  Dev : TvgLogicalDevice;
  S   : string;
begin
  Writeln('--- DFM storage ---');

  Dev := TvgLogicalDevice.Create(nil);
  try
    Dev.Name := 'Dev';
    S := AsText(Dev);
    Check('defaults write no PipelineCacheON', Pos('PipelineCacheON', S) = 0);
    Check('defaults write no PipelineCacheFile', Pos('PipelineCacheFile', S) = 0);

    Dev.PipelineCacheON   := False;
    Dev.PipelineCacheFile := 'MyCache.bin';
    S := AsText(Dev);
    Check('PipelineCacheON = False is written', Pos('PipelineCacheON = False', S) > 0);
    Check('PipelineCacheFile is written', Pos('PipelineCacheFile = ''MyCache.bin''', S) > 0);
  finally
    Dev.Free;
  end;
end;

begin
  try
    TestUserDataFolder;
    TestDeviceDefaults;
    TestDfm;
  except
    on E: Exception do
    begin
      Inc(Failures);
      Writeln('FAIL ', E.ClassName, ': ', E.Message);
    end;
  end;

  Writeln;
  if Failures = 0 then
    Writeln('ALL CHECKS PASSED')
  else
    Writeln(Failures, ' CHECK(S) FAILED');
  ExitCode := Ord(Failures <> 0);
end.
