program GPUTimingTest;

{$APPTYPE CONSOLE}

{ GPU timing without a Vulkan device.

    - TvgGPUTimingStats: sections in first-seen order then 'Total'; a name
      repeated in one frame adds up; a section missing from a frame counts as
      0 in the average; only the last vgGPUTimingAverageOf frames count;
      LastMs from the newest frame; Clear; the one-line Summary, sections
      largest first;
    - TvgLinker: GPUTiming off by default, nothing timed yet, the property
      written to the DFM only when on;
    - the HUD: hiGPUTiming is a default item, its line is drawn only with text
      and the item shown, and every item with it still fits the panel.

  Writing and reading real timestamps needs a GPU: GPUTimerGpuTest. }

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  Vulkan,
  Vulkan_Components_Lookups,
  Vulkan_Components,
  Vulkan_WorldAxes,
  Vulkan_HUD,
  Vulkan_GPUTimer;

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

function Near(A, B: Double): Boolean;
begin
  Result := Abs(A - B) < 1e-9;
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

procedure TestStats;
var
  S  : TvgGPUTimingStats;
  T  : TvgGPUTimings;
  X  : TvgGPUTiming;
  I  : Integer;
begin
  Writeln('--- TvgGPUTimingStats ---');
  S := TvgGPUTimingStats.Create;
  try
    Check('nothing before the first frame', (Length(S.Timings) = 0) and (S.Summary = '') and (S.FrameCount = 0));

    S.AddFrame(['Uploads', 'Scene', 'Uploads'], [1.0, 4.0, 0.5], 6.0);
    T := S.Timings;
    Check('sections in first-seen order, then Total',
          (Length(T) = 3) and (T[0].Name = 'Uploads') and (T[1].Name = 'Scene') and (T[2].Name = vgGPUTimingTotal));
    Check('a repeated name adds up', Near(T[0].AverageMs, 1.5) and Near(T[0].LastMs, 1.5));
    Check('Total is the whole frame', Near(T[2].AverageMs, 6.0));

    S.AddFrame(['Scene', 'HUD'], [2.0, 1.0], 3.0);
    T := S.Timings;
    Check('a new section is added at the end', (Length(T) = 4) and (T[2].Name = 'HUD'));
    Check('average over both frames', Find(T, 'Scene', X) and Near(X.AverageMs, 3.0) and Near(X.LastMs, 2.0));
    Check('a missing section counts as 0', Find(T, 'Uploads', X) and Near(X.AverageMs, 0.75) and Near(X.LastMs, 0));
    Check('Total averaged too', Find(T, vgGPUTimingTotal, X) and Near(X.AverageMs, 4.5) and Near(X.LastMs, 3.0));
    Check('two frames counted', S.FrameCount = 2);

    Check('Summary: total first, then largest section first',
          S.Summary = 'GPU 4.50 ms  Scene 3.00  Uploads 0.75  HUD 0.50');

    for I := 1 to vgGPUTimingAverageOf do
      S.AddFrame(['Scene'], [10.0], 10.0);
    T := S.Timings;
    Check('only the last frames count', Find(T, 'Scene', X) and Near(X.AverageMs, 10.0));
    Check('an old section fades to 0', Find(T, 'Uploads', X) and Near(X.AverageMs, 0));
    Check('frame count stops at the window', S.FrameCount = vgGPUTimingAverageOf);

    S.Clear;
    Check('Clear forgets everything', (Length(S.Timings) = 0) and (S.FrameCount = 0));
  finally
    S.Free;
  end;
end;

procedure TestLinker;
var
  L : TvgLinker;
  S : string;
begin
  Writeln('--- TvgLinker ---');
  L := TvgLinker.Create(nil);
  try
    L.Name := 'Linker';
    Check('GPUTiming off by default', not L.GPUTiming);
    Check('no timings yet', (Length(L.GPUTimings) = 0) and (L.GPUTimingSummary = ''));
    Check('stats object exists', Assigned(L.GPUTimingStats));
    S := AsText(L);
    Check('off: not written to the DFM', Pos('GPUTiming', S) = 0);

    L.GPUTimingStats.AddFrame(['Scene'], [1.0], 1.0);
    L.GPUTiming := True;
    Check('switching on starts afresh', Length(L.GPUTimings) = 0);
    S := AsText(L);
    Check('on: written to the DFM', Pos('GPUTiming = True', S) > 0);
  finally
    L.Free;
  end;
end;

function PanelHeight(aItems: TvgHUDItems; const aGPUText: string): Integer;
var
  Info : TvgHUDInfo;
  Px   : TBytes;
begin
  vgClearHUDInfo(Info);
  Info.Items         := aItems;
  Info.HasCamera     := True;
  Info.CameraUp      := vgWorldUp;
  Info.CameraRight   := vgWorldRight;
  Info.ExtraText     := 'text';
  Info.GPUTimingText := aGPUText;
  Info.PanelOpaque   := True;
  vgRasterizeHUD(Info, Px, Result);
end;

procedure TestHUD;
const
  GPUText = 'GPU 3.21 ms  Scene 2.90  Uploads 0.10';
var
  Without, WithText, Hidden, All : Integer;
begin
  Writeln('--- HUD ---');
  Check('hiGPUTiming is a default item', hiGPUTiming in vgHUDDefaultItems);

  Without  := PanelHeight([hiSceneState, hiText, hiGPUTiming], '');
  WithText := PanelHeight([hiSceneState, hiText, hiGPUTiming], GPUText);
  Hidden   := PanelHeight([hiSceneState, hiText], GPUText);
  Check('the line takes 12 pixels when there is text', WithText = Without + 12);
  Check('no text: no line', Without = Hidden);

  All := PanelHeight(vgHUDAllItems, GPUText);
  Check('every item, GPU line included, fits the panel', (All > 0) and (All <= HUD_PANEL_HEIGHT));
end;

begin
  try
    TestStats;
    TestLinker;
    TestHUD;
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
