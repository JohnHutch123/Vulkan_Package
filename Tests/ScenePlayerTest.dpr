program ScenePlayerTest;

{$APPTYPE CONSOLE}

{ The scene's animation player (TvgScene.Player), without a Vulkan device.

    - an animation advances, loops, stops at its end without Loop, plays
      backwards, and shows the time it was set to;
    - each animation is switched on and off by itself; the timer runs while
      any plays, and the real timer moves a playing one;
    - AutoPlay and a loader's aAutoStart decide what a load starts;
    - the scene owns the player, and stores its settings (not its
      animations) in the DFM;
    - a loader's animations go when it loads again or its set is removed,
      every one when the scene is replaced or cleared, and they stay when
      the loader alone is freed;
    - vgAppendSceneFile brings the appended file's animations along. }

uses
  Winapi.Windows,
  System.SysUtils, System.Classes, System.IOUtils, System.Math,
  Vulkan_Components, Vulkan_Components_DataStore, Vulkan_Components_Scene_Renderer,
  Vulkan_Loader_OBJ, Vulkan_SceneLoaders, Vulkan_ScenePlayer;

var
  Failures : Integer = 0;
  Folder   : string;
  CubeFile : string;

type
  // Records what it was asked to show.
  TFakeSource = class(TvgAnimationSource)
  public
    Length    : Double;
    Shown     : Integer;
    LastTime  : Double;
    LastScene : TComponent;
    constructor Create(aLength: Double);
    function  Duration: Double; override;
    procedure ShowPose(aScene: TComponent; aTime: Double); override;
  end;

  // Counts the player's steps (OnStep).
  TStepCounter = class
  public
    Steps : Integer;
    procedure Step(Sender: TObject);
  end;

  // An OBJ loader whose files have two animations: 'Spin' (2 s) and 'Wave'.
  TAnimatedLoader = class(TvgSceneLoader_OBJ)
  protected
    procedure DoLoadScene; override;
  end;

constructor TFakeSource.Create(aLength: Double);
begin
  inherited Create;
  Length := aLength;
end;

function TFakeSource.Duration: Double;
begin
  Result := Length;
end;

procedure TFakeSource.ShowPose(aScene: TComponent; aTime: Double);
begin
  Inc(Shown);
  LastTime  := aTime;
  LastScene := aScene;
end;

procedure TStepCounter.Step(Sender: TObject);
begin
  Inc(Steps);
end;

procedure TAnimatedLoader.DoLoadScene;
begin
  inherited;
  Scene.Player.Add(Self, 'Spin', TFakeSource.Create(2), True);
  Scene.Player.Add(Self, 'Wave', TFakeSource.Create(1), False);
end;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Inc(Failures); Writeln('  FAIL ', Name); end;
end;

function Near(A, B: Double; Tol: Double = 1E-6): Boolean;
begin Result := Abs(A - B) < Tol; end;

function CubeOBJ: string;
begin
  Result := 'v 0 0 0'#10'v 1 0 0'#10'v 1 1 0'#10'v 0 1 0'#10 +
            'v 0 0 1'#10'v 1 0 1'#10'v 1 1 1'#10'v 0 1 1'#10 +
            'f 1 2 3 4'#10'f 5 6 7 8'#10'f 1 2 6 5'#10'f 2 3 7 6'#10'f 3 4 8 7'#10'f 4 1 5 8'#10;
end;

function Src(A: TvgSceneAnimation): TFakeSource;
begin
  Result := A.Source as TFakeSource;
end;

procedure TestClock;
var
  Owner : TComponent;
  P     : TvgScenePlayer;
  A, B  : TvgSceneAnimation;
  S     : TFakeSource;
  Counter : TStepCounter;
begin
  Writeln('clock');
  Owner := TComponent.Create(nil);
  try
    P := TvgScenePlayer.Create(Owner);
    P.AutoPlay := False;
    S := TFakeSource.Create(2);
    A := P.Add(nil, 'Spin', S);
    Check('AutoPlay off: added stopped', not A.Playing and not P.IsPlaying);
    Check('the name shows in the collection editor', A.DisplayName = 'Spin');
    Check('Find ignores case', P.Find('spin') = A);
    Check('the duration is the source''s', Near(A.Duration, 2));

    A.Time := 0.5;
    Check('setting Time shows it', (S.Shown = 1) and Near(S.LastTime, 0.5) and (S.LastScene = Owner));

    A.Playing := True;
    Check('playing starts the player', P.IsPlaying);
    P.Advance(1);
    Check('advance moves a playing animation', Near(A.Time, 1.5) and Near(S.LastTime, 1.5));
    P.Advance(1);
    Check('Loop rounds to the start', Near(A.Time, 0.5));

    A.Speed := -1;
    P.Advance(1);
    Check('negative speed plays backwards', Near(A.Time, 1.5));
    A.Speed := 2;
    A.Loop := False;
    A.Time := 1;
    P.Advance(1);
    Check('without Loop it stops at the end', Near(A.Time, 2) and not A.Playing and not P.IsPlaying);

    B := P.Add(nil, 'Wave', TFakeSource.Create(1));
    A.Time := 0;
    A.Speed := 1;
    A.Loop := True;
    B.Play;
    S.Shown := 0;
    P.Advance(0.25);
    Check('a stopped animation is left alone', S.Shown = 0);
    Check('a playing one moves', Near(B.Time, 0.25));
    P.PlayAll;
    Check('PlayAll', A.Playing and B.Playing);
    P.StopAll;
    Check('StopAll', not P.IsPlaying);

    // The real timer: a 10 ms step, the main thread pumping.
    P.Interval := 10;
    B.Time := 0;
    B.Play;
    Sleep(120);
    CheckSynchronize(0);
    Check('the timer moves a playing animation', B.Time > 0);

    // The main thread busy for many intervals (a slow step, a long
    // load): only one step waits for it, not one per interval, so the
    // mouse and keyboard are not stuck behind a backlog.
    Counter := TStepCounter.Create;
    try
      P.OnStep := Counter.Step;
      P.Interval := 1;
      CheckSynchronize(0);
      Counter.Steps := 0;
      Sleep(150);
      CheckSynchronize(0);
      Check('busy for 150 intervals: one step waiting, not a backlog', Counter.Steps = 1);
      Sleep(20);
      CheckSynchronize(0);
      Check('and the next comes once it has run', Counter.Steps = 2);
      P.OnStep := nil;
    finally
      Counter.Free;
    end;
    B.Stop;

    P.Clear;
    Check('Clear removes them all', P.Count = 0);
  finally
    Owner.Free;
  end;
end;

procedure TestSceneLoads;
var
  Scene    : TvgScene;
  L1, L2   : TAnimatedLoader;
  Spin     : TvgSceneAnimation;
  Target   : TvgScene;
  Plain    : TvgSceneLoader_OBJ;
  Given    : TAnimatedLoader;
begin
  Writeln('scene loads');
  Scene := TvgScene.Create(nil);
  L1 := TAnimatedLoader.Create(nil);
  L2 := TAnimatedLoader.Create(nil);
  try
    Check('a scene owns its player', Assigned(Scene.Player) and (Scene.Player.Owner = Scene));
    Check('the player is a subcomponent named Player',
          (csSubComponent in Scene.Player.ComponentStyle) and (Scene.Player.Name = 'Player'));

    L1.Name := 'One';
    L2.Name := 'Two';
    L1.FileName := CubeFile;
    L2.FileName := CubeFile;
    L1.Scene := Scene;
    L2.Scene := Scene;

    L1.LoadScene;
    Check('a load adds its animations', Scene.Player.Count = 2);
    Spin := Scene.Player.Find('Spin');
    Check('the first one starts (AutoPlay)', Assigned(Spin) and Spin.Playing);
    Check('the other one waits', not Scene.Player.Find('Wave').Playing);
    Check('each knows its loader', Spin.Loader = L1);
    Spin.Stop;

    L2.LoadScene;
    Check('a second loader adds its own', Scene.Player.Count = 4);
    L1.LoadScene;
    Check('loading again replaces only that loader''s', Scene.Player.Count = 4);

    Scene.RemoveObjectSet(L2.ObjectSet);
    Check('removing a set removes its animations', Scene.Player.Count = 2);

    Scene.Player.StopAll;
    FreeAndNil(L1);
    Check('freeing the loader keeps them', Scene.Player.Count = 2);
    Check('they forget the loader', Scene.Player[0].Loader = nil);

    vgLoadSceneFile(Scene, CubeFile);
    Check('replacing the scene drops every animation', Scene.Player.Count = 0);

    Scene.Player.AutoPlay := False;
    L2.LoadScene;
    Check('AutoPlay off: none starts', (Scene.Player.Count = 2) and not Scene.Player.IsPlaying);
    Scene.Player.AutoPlay := True;

    // Appending L2's file to another scene brings its animations along.
    Target := TvgScene.Create(nil);
    Plain  := TvgSceneLoader_OBJ.Create(nil);
    Given  := TAnimatedLoader.Create(nil);
    try
      Plain.FileName := CubeFile;
      Plain.Scene := Target;
      Plain.LoadScene;
      vgAppendSceneFile(Target, CubeFile, Given);
      Check('an appended file''s animations join the scene', Target.Player.Count = 2);
      Check('and show it, not the staging scene',
            Assigned(Target.Player.Find('Spin')) and Target.Player.Find('Spin').Playing);
      Target.Player.StopAll;
      Target.Player.Find('Spin').Time := 1;
      Check('they pose the scene they are in', Src(Target.Player.Find('Spin')).LastScene = Target);
    finally
      Given.Free;
      Plain.Free;
      Target.Free;
    end;
  finally
    L2.Free;
    L1.Free;
    Scene.Free;
  end;
end;

procedure TestDfm;
var
  DM    : TDataModule;
  Scene : TvgScene;
  L     : TAnimatedLoader;
  Mem   : TMemoryStream;
  Txt   : TStringStream;
  Text  : string;
begin
  Writeln('dfm');
  DM := TDataModule.CreateNew(nil);
  Mem := TMemoryStream.Create;
  Txt := TStringStream.Create('');
  try
    DM.Name := 'Animated';
    Scene := TvgScene.Create(DM);
    Scene.Name := 'Scene1';
    Scene.Player.Interval := 20;
    Scene.Player.AutoPlay := False;
    L := TAnimatedLoader.Create(DM);
    L.Name := 'Loader1';
    L.FileName := CubeFile;
    L.Scene := Scene;
    L.LoadScene;
    Mem.WriteComponent(DM);
    Mem.Position := 0;
    ObjectBinaryToText(Mem, Txt);
    Text := Txt.DataString;
    Check('the player''s settings are saved', (Pos('Player.Interval = 20', Text) > 0) and
          (Pos('Player.AutoPlay = False', Text) > 0));
    Check('its animations are not', Pos('Spin', Text) = 0);
  finally
    Txt.Free;
    Mem.Free;
    DM.Free;
  end;
end;

begin
  try
    RegisterClasses([TvgScene, TvgSceneLoader_OBJ, TAnimatedLoader]);
    Folder := TPath.Combine(TPath.GetTempPath, 'vgScenePlayerTest');
    ForceDirectories(Folder);
    CubeFile := TPath.Combine(Folder, 'cube.obj');
    TFile.WriteAllText(CubeFile, CubeOBJ, TEncoding.ASCII);

    TestClock;
    TestSceneLoads;
    TestDfm;
  except
    on E: Exception do
    begin
      Inc(Failures);
      Writeln('  FAIL exception ', E.ClassName, ': ', E.Message);
    end;
  end;

  Writeln;
  if Failures = 0 then
    Writeln('ALL OK')
  else
    Writeln(Failures, ' FAILED');
  ExitCode := Ord(Failures > 0);
end.
