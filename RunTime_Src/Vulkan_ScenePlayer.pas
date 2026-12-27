(******************************************************************************
 *                                 DVVulkan                                   *
 ******************************************************************************
 *                                zlib license                                *
 *============================================================================*
 *                                                                            *
 * Copyright (C) 2021 Datavis (www.datavis.com.au) johnh@datavis.com.au       *
 *                                                                            *
 * This software is provided 'as-is', without any express or implied          *
 * warranty. In no event will the authors be held liable for any damages      *
 * arising from the use of this software.                                     *
 *                                                                            *
 * Permission is granted to anyone to use this software for any purpose,      *
 * including commercial applications, and to alter it and redistribute it     *
 * freely, subject to the following restrictions:                             *
 *                                                                            *
 * 1. The origin of this software must not be misrepresented; you must not    *
 *    claim that you wrote the original software. If you use this software    *
 *    in a product, an acknowledgement in the product documentation would be  *
 *    appreciated but is not required.                                        *
 * 2. Altered source versions must be plainly marked as such, and must not be *
 *    misrepresented as being the original software.                          *
 * 3. This notice may not be removed or altered from any source distribution. *
 *                                                                            *
 ******************************************************************************)

unit Vulkan_ScenePlayer;

{------------------------------------------------------------------------------
  The scene's animation player (TvgScene.Player).

  A loader that finds animations in its file adds one TvgSceneAnimation per
  animation clip to its scene's player, each with a TvgAnimationSource of
  its own kind that knows how to show the clip at a given time.  The player
  keeps the list, the clock and the on/off switch of every animation; it
  knows nothing about the file format.

  An animation goes when the loader that added it loads again, when the
  scene is cleared or replaced, and when the loader's object set is removed.
  It stays when only the loader is freed (vgLoadSceneFile's own loader).

  The timer is a thread that wakes every Interval ms and hands the step to
  the main thread, so the animations move the scene's objects on the main
  thread like any other edit.  It runs only while an animation is playing.
------------------------------------------------------------------------------}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.SyncObjs;

type
  { What a loader gives the player for one animation: its length and how to
    show it at a moment.  The player's animation owns it. }
  TvgAnimationSource = class
  public
    { Seconds; 0 or less for nothing to play. }
    function  Duration: Double; virtual; abstract;
    { Shows the animation aTime seconds in.  aScene is the player's scene
      (a TvgScene).  Main thread. }
    procedure ShowPose(aScene: TComponent; aTime: Double); virtual; abstract;
  end;

  TvgScenePlayer = class;

  { One animation of the player: a clip a loader found. }
  TvgSceneAnimation = class(TCollectionItem)
  private
    fName    : String;
    fPlaying : Boolean;
    fLoop    : Boolean;
    fSpeed   : Double;
    fTime    : Double;
    fSource  : TvgAnimationSource;
    fLoader  : TComponent;
    procedure SetPlaying(const Value: Boolean);
    procedure SetTime(const Value: Double);
    function  IsSpeedStored: Boolean;
  protected
    function  GetDisplayName: string; override;
  public
    constructor Create(Collection: TCollection); override;
    destructor Destroy; override;

    function  Player: TvgScenePlayer;
    { The clip's length in seconds; 0 with no source. }
    function  Duration: Double;
    procedure Play;
    procedure Stop;
    { Shows the animation at Time now. }
    procedure ShowPose;
    { Moves Time by aSeconds x Speed - round to the start with Loop, else
      stopping at the end - and shows it.  One timer step. }
    procedure Advance(aSeconds: Double);

    { Owned; nil for an animation added by hand (it then shows nothing). }
    property Source : TvgAnimationSource read fSource;
    { The loader that added it; nil once that loader has been freed. }
    property Loader : TComponent read fLoader;
  published
    { The clip's name in the file. }
    property Name    : String read fName write fName;
    { On or off.  The timer runs while any animation of the player plays. }
    property Playing : Boolean read fPlaying write SetPlaying default False;
    { From the start again at the end; False stops there. }
    property Loop    : Boolean read fLoop write fLoop default True;
    { 1 is real time, 2 twice as fast; negative plays backwards. }
    property Speed   : Double read fSpeed write fSpeed stored IsSpeedStored;
    { Seconds into the clip.  Setting it shows that moment, playing or not. }
    property Time    : Double read fTime write SetTime stored False;
  end;

  TvgSceneAnimations = class(TOwnedCollection)
  private
    function  GetItem(Index: Integer): TvgSceneAnimation;
  public
    property Items[Index: Integer]: TvgSceneAnimation read GetItem; default;
  end;

  TvgAnimationTimer = class(TThread)
  private
    fPlayer : TvgScenePlayer;
    fWake   : TEvent;
  protected
    procedure Execute; override;
  public
    constructor Create(aPlayer: TvgScenePlayer);
    destructor Destroy; override;
    procedure Wake;
  end;

  TvgPlayerUpdate = procedure of object;

  { Owned by its scene (TvgScene.Player). }
  TvgScenePlayer = class(TComponent)
  private
    fAnimations  : TvgSceneAnimations;
    fAutoPlay    : Boolean;
    fInterval    : Integer;
    fTimer       : TvgAnimationTimer;
    fLastTick    : UInt64;
    // 1 while a step is queued to the main thread and has not finished:
    // the timer queues no other, so a step slower than Interval (a big
    // model re-baked each step) cannot pile steps up in front of the
    // mouse and keyboard.
    fStepQueued  : Integer;
    fOnStep      : TNotifyEvent;
    fBeginUpdate : TvgPlayerUpdate;
    fEndUpdate   : TvgPlayerUpdate;
    procedure SetAnimations(const Value: TvgSceneAnimations);
    procedure SetInterval(const Value: Integer);
    procedure StartTimer;
    procedure StopTimer;
    procedure TimerStep;           // main thread
    procedure Watch(aLoader: TComponent);
    function  GetItem(Index: Integer): TvgSceneAnimation;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    // An animation started or stopped.
    procedure PlayingChanged;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    { The scene owning it calls this, so that one step of every playing
      animation reaches the screen as one edit (Scene.BeginUpdate/EndUpdate). }
    procedure SetUpdateHooks(aBegin, aEnd: TvgPlayerUpdate);

    { For a loader: adds an animation it found, taking aSource.  It plays
      straight away when AutoPlay and aAutoStart are both True. }
    function  Add(aLoader: TComponent; const aName: String; aSource: TvgAnimationSource;
                  aAutoStart: Boolean = True): TvgSceneAnimation;
    { Removes every animation aLoader added. }
    procedure RemoveFor(aLoader: TComponent);
    { Removes every animation. }
    procedure Clear;
    { Hands every animation to aTarget (vgAppendSceneFile moving a staging
      scene's data). }
    procedure MoveTo(aTarget: TvgScenePlayer);

    { The first animation named aName (case ignored); nil for none. }
    function  Find(const aName: String): TvgSceneAnimation;
    function  Count: Integer;
    { True while any animation plays. }
    function  IsPlaying: Boolean;
    procedure PlayAll;
    procedure StopAll;
    { Advances every playing animation by aSeconds, as one step of the timer
      does - for driving the player yourself. }
    procedure Advance(aSeconds: Double);

    { The scene (its owner). }
    function  Scene: TComponent;
    { Animations[Index]: Player[0] is the first. }
    property Items[Index: Integer]: TvgSceneAnimation read GetItem; default;
  published
    { The animations the loaders found, each switched on and off by its own
      Playing.  Made by the loads, so not stored in the DFM. }
    property Animations : TvgSceneAnimations read fAnimations write SetAnimations stored False;
    { An animation a load adds starts playing (the first clip of each file).
      Default True. }
    property AutoPlay   : Boolean read fAutoPlay write fAutoPlay default True;
    { Milliseconds between steps; 33 is about 30 a second. }
    property Interval   : Integer read fInterval write SetInterval default 33;
    { After each timer step, on the main thread. }
    property OnStep     : TNotifyEvent read fOnStep write fOnStep;
  end;

implementation

{ TvgSceneAnimation }

constructor TvgSceneAnimation.Create(Collection: TCollection);
begin
  inherited Create(Collection);
  fLoop  := True;
  fSpeed := 1;
end;

destructor TvgSceneAnimation.Destroy;
var
  P : TvgScenePlayer;
begin
  P := Player;
  fPlaying := False;
  FreeAndNil(fSource);
  inherited;
  if Assigned(P) and not (csDestroying in P.ComponentState) then
    P.PlayingChanged;
end;

function TvgSceneAnimation.Player: TvgScenePlayer;
begin
  Result := nil;
  if Assigned(Collection) and (Collection.Owner is TvgScenePlayer) then
    Result := TvgScenePlayer(Collection.Owner);
end;

function TvgSceneAnimation.GetDisplayName: string;
begin
  if fName <> '' then Result := fName else Result := inherited GetDisplayName;
end;

function TvgSceneAnimation.IsSpeedStored: Boolean;
begin
  Result := fSpeed <> 1;
end;

function TvgSceneAnimation.Duration: Double;
begin
  if Assigned(fSource) then Result := fSource.Duration else Result := 0;
end;

procedure TvgSceneAnimation.SetPlaying(const Value: Boolean);
var
  P : TvgScenePlayer;
begin
  if fPlaying = Value then Exit;
  fPlaying := Value;
  P := Player;
  if Assigned(P) then P.PlayingChanged;
end;

procedure TvgSceneAnimation.SetTime(const Value: Double);
begin
  fTime := Value;
  ShowPose;
end;

procedure TvgSceneAnimation.Play;
begin
  Playing := True;
end;

procedure TvgSceneAnimation.Stop;
begin
  Playing := False;
end;

procedure TvgSceneAnimation.ShowPose;
var
  P : TvgScenePlayer;
begin
  P := Player;
  if Assigned(fSource) and Assigned(P) then
    fSource.ShowPose(P.Scene, fTime);
end;

procedure TvgSceneAnimation.Advance(aSeconds: Double);
var
  D : Double;
begin
  D := Duration;
  fTime := fTime + aSeconds * fSpeed;
  if D > 0 then
  begin
    if fLoop then
      fTime := fTime - Floor(fTime / D) * D
    else if (fTime >= D) or (fTime <= 0) then
    begin
      if fTime >= D then fTime := D else fTime := 0;
      ShowPose;
      Playing := False;
      Exit;
    end;
  end
  else
    fTime := 0;
  ShowPose;
end;

{ TvgSceneAnimations }

function TvgSceneAnimations.GetItem(Index: Integer): TvgSceneAnimation;
begin
  Result := TvgSceneAnimation(inherited Items[Index]);
end;

{ TvgAnimationTimer }

constructor TvgAnimationTimer.Create(aPlayer: TvgScenePlayer);
begin
  fPlayer := aPlayer;
  fWake   := TEvent.Create(nil, False, False, '');
  inherited Create(False);
end;

destructor TvgAnimationTimer.Destroy;
begin
  inherited;          // waits for Execute
  fWake.Free;
end;

procedure TvgAnimationTimer.Wake;
begin
  fWake.SetEvent;
end;

procedure TvgAnimationTimer.Execute;
begin
  while not Terminated do
  begin
    fWake.WaitFor(Cardinal(fPlayer.fInterval));
    if Terminated then Break;
    // To the main thread, unless the last step is still waiting or
    // running there; StopTimer removes any still queued.
    if AtomicCmpExchange(fPlayer.fStepQueued, 1, 0) = 0 then
      TThread.Queue(Self, fPlayer.TimerStep);
  end;
end;

{ TvgScenePlayer }

constructor TvgScenePlayer.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  fAnimations := TvgSceneAnimations.Create(Self, TvgSceneAnimation);
  fAutoPlay   := True;
  fInterval   := 33;
end;

destructor TvgScenePlayer.Destroy;
begin
  StopTimer;
  FreeAndNil(fAnimations);
  inherited;
end;

procedure TvgScenePlayer.SetUpdateHooks(aBegin, aEnd: TvgPlayerUpdate);
begin
  fBeginUpdate := aBegin;
  fEndUpdate   := aEnd;
end;

function TvgScenePlayer.Scene: TComponent;
begin
  Result := Owner;
end;

procedure TvgScenePlayer.SetAnimations(const Value: TvgSceneAnimations);
begin
  fAnimations.Assign(Value);
end;

procedure TvgScenePlayer.SetInterval(const Value: Integer);
begin
  if Value < 1 then fInterval := 1 else fInterval := Value;
end;

procedure TvgScenePlayer.Watch(aLoader: TComponent);
begin
  if Assigned(aLoader) then aLoader.FreeNotification(Self);
end;

procedure TvgScenePlayer.Notification(AComponent: TComponent; Operation: TOperation);
var
  I : Integer;
begin
  inherited;
  if (Operation <> opRemove) or not Assigned(fAnimations) then Exit;
  for I := 0 to fAnimations.Count - 1 do
    if fAnimations[I].fLoader = AComponent then
      fAnimations[I].fLoader := nil;
end;

function TvgScenePlayer.Add(aLoader: TComponent; const aName: String; aSource: TvgAnimationSource;
                            aAutoStart: Boolean): TvgSceneAnimation;
begin
  Result := TvgSceneAnimation(fAnimations.Add);
  Result.fName   := aName;
  Result.fSource := aSource;
  Result.fLoader := aLoader;
  Watch(aLoader);
  if fAutoPlay and aAutoStart then
    Result.Playing := True;
end;

procedure TvgScenePlayer.RemoveFor(aLoader: TComponent);
var
  I : Integer;
begin
  if not Assigned(aLoader) then Exit;
  fAnimations.BeginUpdate;
  try
    for I := fAnimations.Count - 1 downto 0 do
      if fAnimations[I].fLoader = aLoader then
        fAnimations.Delete(I);
  finally
    fAnimations.EndUpdate;
  end;
  PlayingChanged;
end;

procedure TvgScenePlayer.Clear;
begin
  if fAnimations.Count = 0 then Exit;
  fAnimations.Clear;
  PlayingChanged;
end;

procedure TvgScenePlayer.MoveTo(aTarget: TvgScenePlayer);
var
  A : TvgSceneAnimation;
begin
  if not Assigned(aTarget) or (aTarget = Self) then Exit;
  while fAnimations.Count > 0 do
  begin
    A := fAnimations[0];
    A.Collection := aTarget.fAnimations;
    aTarget.Watch(A.fLoader);
  end;
  PlayingChanged;
  aTarget.PlayingChanged;
end;

function TvgScenePlayer.Find(const aName: String): TvgSceneAnimation;
var
  I : Integer;
begin
  for I := 0 to fAnimations.Count - 1 do
    if SameText(fAnimations[I].fName, aName) then Exit(fAnimations[I]);
  Result := nil;
end;

function TvgScenePlayer.GetItem(Index: Integer): TvgSceneAnimation;
begin
  Result := fAnimations[Index];
end;

function TvgScenePlayer.Count: Integer;
begin
  Result := fAnimations.Count;
end;

function TvgScenePlayer.IsPlaying: Boolean;
var
  I : Integer;
begin
  if Assigned(fAnimations) then
    for I := 0 to fAnimations.Count - 1 do
      if fAnimations[I].fPlaying then Exit(True);
  Result := False;
end;

procedure TvgScenePlayer.PlayAll;
var
  I : Integer;
begin
  for I := 0 to fAnimations.Count - 1 do
    fAnimations[I].Playing := True;
end;

procedure TvgScenePlayer.StopAll;
var
  I : Integer;
begin
  for I := 0 to fAnimations.Count - 1 do
    fAnimations[I].Playing := False;
end;

procedure TvgScenePlayer.PlayingChanged;
begin
  if csDestroying in ComponentState then Exit;
  if IsPlaying then StartTimer else StopTimer;
end;

procedure TvgScenePlayer.StartTimer;
begin
  if Assigned(fTimer) then Exit;
  fLastTick := TThread.GetTickCount64;
  fStepQueued := 0;
  fTimer := TvgAnimationTimer.Create(Self);
end;

procedure TvgScenePlayer.StopTimer;
begin
  if not Assigned(fTimer) then Exit;
  fTimer.Terminate;
  fTimer.Wake;
  fTimer.WaitFor;
  TThread.RemoveQueuedEvents(fTimer);
  FreeAndNil(fTimer);
  fStepQueued := 0;
end;

procedure TvgScenePlayer.Advance(aSeconds: Double);
var
  I : Integer;
begin
  if Assigned(fBeginUpdate) then fBeginUpdate;
  try
    // Advance can stop an animation (the end without Loop), never remove one.
    for I := 0 to fAnimations.Count - 1 do
      if fAnimations[I].fPlaying then
        fAnimations[I].Advance(aSeconds);
  finally
    if Assigned(fEndUpdate) then fEndUpdate;
  end;
end;

procedure TvgScenePlayer.TimerStep;
var
  Now : UInt64;
begin
  try
    if not IsPlaying then Exit;
    // The time since the last step, however long: a slow step skips
    // ahead rather than falling behind.
    Now := TThread.GetTickCount64;
    Advance((Now - fLastTick) / 1000);
    fLastTick := Now;
    if Assigned(fOnStep) then fOnStep(Self);
  finally
    AtomicExchange(fStepQueued, 0);
  end;
end;

end.
