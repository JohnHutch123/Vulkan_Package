program FrameProviderLifetimeTest;
{$APPTYPE CONSOLE}
uses
  System.SysUtils, System.Classes, System.SyncObjs, Winapi.Windows,
  Vulkan_Components;
type
  TProvider = class(TvgFramePassProvider)
    FailRecording: Boolean;
    procedure AddPasses(aFrame: TvgFrame; aCommandBuffer: TvgCommandBuffer;
      aSceneReused: Boolean); override;
  end;
procedure TProvider.AddPasses(aFrame: TvgFrame; aCommandBuffer: TvgCommandBuffer;
  aSceneReused: Boolean);
begin
  if FailRecording then raise Exception.Create('injected provider failure');
end;
procedure Check(Value: Boolean; const Name: string);
begin
  if not Value then raise Exception.Create(Name);
  Writeln('PASS: ', Name);
end;
var
  Linker: TvgLinker;
  Frame: TvgFrame;
  Provider: TProvider;
  First, Second: TArray<TvgFramePassProvider>;
  Worker: TThread;
  Started, Done: TEvent;
  Deadline: UInt64;
begin
  try
    Linker := TvgLinker.Create(nil);
    Provider := TProvider.Create;
    Started := TEvent.Create(nil, True, False, '');
    Done := TEvent.Create(nil, True, False, '');
    Worker := nil;
    First := nil;
    Second := nil;
    try
      Linker.AddFramePassProvider(Provider);
      First := Linker.AcquireFramePassProviders;
      Second := Linker.AcquireFramePassProviders;
      Check((Length(First) = 1) and (Length(Second) = 1), 'two frames retain the provider');
      Worker := TThread.CreateAnonymousThread(
        procedure
        begin
          Started.SetEvent;
          Linker.RemoveFramePassProvider(Provider);
          Done.SetEvent;
        end);
      Worker.FreeOnTerminate := False;
      Worker.Start;
      Check(Started.WaitFor(5000) = wrSignaled, 'removal thread started');
      Deadline := GetTickCount64 + 5000;
      while (Length(Linker.FramePassProviders) <> 0) and (GetTickCount64 < Deadline) do
        Sleep(1);
      Check(Length(Linker.FramePassProviders) = 0, 'unregistered before waiting for frames');
      Check(Length(Linker.AcquireFramePassProviders) = 0, 'new frames cannot retain removed provider');
      Check(Done.WaitFor(25) = wrTimeout, 'removal waits for outstanding recording/submission');
      First[0].ReleaseFromFrame;
      First := nil;
      Check(Done.WaitFor(25) = wrTimeout, 'one completed frame does not release another frame');
      Second[0].ReleaseFromFrame;
      Second := nil;
      Check(Done.WaitFor(5000) = wrSignaled, 'removal completes after all frames finish');
      Worker.WaitFor;
      Check(not Assigned(Worker.FatalException), 'removal completed without an exception');
      Linker.RemoveFramePassProvider(Provider);
      Check(Length(Linker.FramePassProviders) = 0, 'repeated removal is harmless');
      Worker.Free;
      Worker := nil;
      Started.ResetEvent;
      Done.ResetEvent;
      Linker.AddFramePassProvider(Provider);
      First := Linker.AcquireFramePassProviders;
      Worker := TThread.CreateAnonymousThread(
        procedure
        begin
          TThread.Queue(nil,
            procedure
            begin
              First[0].ReleaseFromFrame;
              First := nil;
              Done.SetEvent;
            end);
          Started.SetEvent;
        end);
      Worker.FreeOnTerminate := False;
      Worker.Start;
      Check(Started.WaitFor(5000) = wrSignaled, 'main-thread completion queued');
      Linker.RemoveFramePassProvider(Provider);
      Check(Done.WaitFor(0) = wrSignaled, 'main-thread removal drains queued frame completion');
      Worker.WaitFor;
      Frame := TvgFrame.Create(nil);
      try
        Frame.Linker := Linker;
        Provider.FailRecording := True;
        Linker.AddFramePassProvider(Provider);
        try
          Frame.AddPresentPasses(nil, False);
          Check(False, 'provider exception must propagate');
        except
          on E: Exception do Check(E.Message = 'injected provider failure', 'provider exception propagates');
        end;
        Linker.RemoveFramePassProvider(Provider);
        Check(Length(Linker.FramePassProviders) = 0, 'failed callback releases its frame leases');
      finally
        Frame.Free;
      end;
    finally
      if Length(First) > 0 then First[0].ReleaseFromFrame;
      if Length(Second) > 0 then Second[0].ReleaseFromFrame;
      if Assigned(Worker) then begin Worker.WaitFor; Worker.Free; end;
      Linker.RemoveFramePassProvider(Provider);
      Provider.Free;
      Done.Free;
      Started.Free;
      Linker.Free;
    end;
    Writeln('ALL PROVIDER LIFETIME TESTS PASSED');
  except
    on E: Exception do begin Writeln(E.ClassName, ': ', E.Message); ExitCode := 1; end;
  end;
end.