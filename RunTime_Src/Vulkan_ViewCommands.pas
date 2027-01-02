unit Vulkan_ViewCommands;

{ TvgViewCommands: AutoCAD style commands and variables for a tool
  manager's view, registered in a message centre (Vulkan_Messages) so a
  command line (TvgCommandLineVCL / TvgCommandLineFMX) can type them.

  Commands
    ZOOM (Z)         [All/Extents] frames everything; a number zooms by that
                     factor (2 twice as close, 0.5 half), also 2X
    PLAN             looks straight down at everything
    VIEW (-VIEW, V)  [Top/Bottom/Front/Back/Left/Right/SWiso/SEiso/NEiso/
                     NWiso]: a named view of everything, in the world's axes
                     (Vulkan_WorldAxes: Top looks down the up axis, Front
                     looks north)
    PLAY             plays the scene's animations, or the one named
    STOP             stops them
    ANIMATIONS       lists the scene's animations
    STATUS           lists the camera and environment settings

  Variables (typed alone they ask for a new value; SETVAR lists them)
    PERSPECTIVE      1 perspective, 0 orthographic
    FOV              the perspective's vertical angle, degrees
    NEARPLANE (NEAR) the camera's near clipping distance
    FARPLANE (FAR)   the camera's far clipping distance
    ENVINTENSITY     the renderer's EnvironmentIntensity
    ENVROTATION      the renderer's EnvironmentRotation, degrees
    ENVFILE          the renderer's EnvironmentFile (STUDIO or . for the
                     built-in studio)
    SHADOWS          the renderer's Shadows, 1 or 0

  Quick keys, added to the centre's KeyBindings unless the key is taken
  (and removed again with the commands if still the same):
    F7  PLAN      F8  PERSPECTIVE T      F9  ZOOM E

  ENVFILE and SHADOWS deactivate the renderer to rebuild it; an active one
  is activated again.  Everything works on ToolManager's scene, its active
  camera and its renderer, looked up when a command runs. }

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  PasVulkan.Math.Double,
  Vulkan_Messages,
  Vulkan_WorldAxes,
  Vulkan_Components,
  Vulkan_Components_Camera,
  Vulkan_Components_Scene_Renderer,
  Vulkan_ScenePlayer;

type
  TvgViewCommands = class(TComponent)
  private
    fToolManager   : TvgToolManager;
    fMessageCenter : TvgMessageCenter;
    fRegistered    : TvgMessageCenter;
    fActive        : Boolean;
    procedure SetToolManager(const Value: TvgToolManager);
    function  FindToolManager: TvgToolManager;
    procedure SetMessageCenter(const Value: TvgMessageCenter);
    procedure SetActive(const Value: Boolean);
    function  Center: TvgMessageCenter;
    procedure Update;
    function  Camera: TvgCamera;
    function  Renderer: TvgRenderEngine;
    function  NeedCamera(aCenter: TvgMessageCenter): TvgCamera;
    function  NeedRenderer(aCenter: TvgMessageCenter): TvgRenderEngine;
    procedure Changed;
    procedure Rebuild(aRenderer: TvgRenderEngine; aWasActive: Boolean);
    procedure RegisterAll(aCenter: TvgMessageCenter);
    procedure UnregisterAll(aCenter: TvgMessageCenter);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure AfterConstruction; override;

    { The commands' and variables' names, as registered. }
    class function Names: TArray<string>;

    { The named view's look direction and screen up in the world's axes
      (Vulkan_WorldAxes); False for a name that isn't one.  aName is any
      unambiguous start of TOP, BOTTOM, FRONT, BACK, LEFT, RIGHT, SWISO,
      SEISO, NEISO, NWISO. }
    class function ViewDirection(const aName: string; out aDirection, aUp: TpvVector3D): Boolean;

    { ZOOM by a factor: 2 twice as close (half the distance, or half the
      orthographic extent).  False without a camera. }
    function ZoomBy(aFactor: Double): Boolean;
  published
    property ToolManager : TvgToolManager read fToolManager write SetToolManager;
    { Empty: the shared vgMessageCenter. }
    property MessageCenter : TvgMessageCenter read fMessageCenter write SetMessageCenter;
    { Registered in the centre while True (and not designing). }
    property Active : Boolean read fActive write SetActive default True;
  end;

const
  vgViewNames : array[0..9] of string =
    ('Top', 'Bottom', 'Front', 'Back', 'Left', 'Right', 'SWiso', 'SEiso', 'NEiso', 'NWiso');

implementation

const
  CommandNames : array[0..15] of string =
    ('ZOOM', 'PLAN', 'VIEW', 'PLAY', 'STOP', 'ANIMATIONS', 'STATUS',
     'PERSPECTIVE', 'FOV', 'NEARPLANE', 'FARPLANE',
     'ENVINTENSITY', 'ENVROTATION', 'ENVFILE', 'SHADOWS', 'REGEN');

  DefaultKeys : array[0..2, 0..1] of string = (
    ('F7', 'PLAN'), ('F8', 'PERSPECTIVE T'), ('F9', 'ZOOM E'));

  // Each view's look direction and screen up, with x east, y north, z up.
  ViewDirs : array[0..9, 0..5] of Double = (
    ( 0,  0, -1,   0,  1, 0),   // Top: down, north up the screen
    ( 0,  0,  1,   0, -1, 0),   // Bottom
    ( 0,  1,  0,   0,  0, 1),   // Front: looking north
    ( 0, -1,  0,   0,  0, 1),   // Back
    ( 1,  0,  0,   0,  0, 1),   // Left: looking east
    (-1,  0,  0,   0,  0, 1),   // Right
    ( 1,  1, -1,   0,  0, 1),   // SW iso: from south-west, above
    (-1,  1, -1,   0,  0, 1),   // SE iso
    (-1, -1, -1,   0,  0, 1),   // NE iso
    ( 1, -1, -1,   0,  0, 1));  // NW iso

function Num(aValue: Double): string;
begin
  Result := FloatToStrF(aValue, ffGeneral, 7, 0, TFormatSettings.Invariant);
end;

function Vec(const aValue: TpvVector3D): string;
begin
  Result := Num(aValue.x) + ',' + Num(aValue.y) + ',' + Num(aValue.z);
end;

{ TvgViewCommands }

constructor TvgViewCommands.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  fActive := True;
end;

destructor TvgViewCommands.Destroy;
begin
  if Assigned(fRegistered) then
    UnregisterAll(fRegistered);
  fRegistered := nil;
  inherited;
end;

class function TvgViewCommands.Names: TArray<string>;
var
  I : Integer;
begin
  SetLength(Result, Length(CommandNames));
  for I := 0 to High(CommandNames) do
    Result[I] := CommandNames[I];
end;

procedure TvgViewCommands.AfterConstruction;
begin
  inherited;
  // Dropped in the IDE after the centre: link to it.
  if (fMessageCenter = nil) and vgDesignAutoLink(Self) then
    MessageCenter := vgFindMessageCenter(Owner);
  if (fToolManager = nil) and vgDesignAutoLink(Self) then
    ToolManager := FindToolManager;
end;

procedure TvgViewCommands.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if Operation = opInsert then
  begin
    // Dropped in the IDE before the centre: it links when the centre is whole.
    if (fMessageCenter = nil) and vgDesignLinkable(Self, AComponent) then
      MessageCenter := TvgMessageCenter(AComponent);
    if (fToolManager = nil) and (AComponent is TvgToolManager) and
       TvgToolManager(AComponent).Constructed and
       (AComponent.Owner = Owner) and vgDesignAutoLink(Self) then
      ToolManager := TvgToolManager(AComponent);
    Exit;
  end;
  if Operation <> opRemove then
    Exit;
  if AComponent = fToolManager then
    fToolManager := nil;
  if AComponent = fMessageCenter then
  begin
    if fRegistered = fMessageCenter then
      fRegistered := nil;   // going: nothing to unregister from
    fMessageCenter := nil;
    Update;
  end;
end;

procedure TvgViewCommands.Loaded;
begin
  inherited;
  Update;
end;

function TvgViewCommands.FindToolManager: TvgToolManager;
var
  I : Integer;
  C : TComponent;
begin
  Result := nil;
  for I := 0 to Owner.ComponentCount - 1 do
  begin
    C := Owner.Components[I];
    if (C is TvgToolManager) and TvgToolManager(C).Constructed then
      Exit(TvgToolManager(C));
  end;
end;

procedure TvgViewCommands.SetToolManager(const Value: TvgToolManager);
begin
  if fToolManager = Value then Exit;
  if Assigned(fToolManager) then
    fToolManager.RemoveFreeNotification(Self);
  fToolManager := Value;
  if Assigned(fToolManager) then
    fToolManager.FreeNotification(Self);
  Update;
end;

procedure TvgViewCommands.SetMessageCenter(const Value: TvgMessageCenter);
begin
  if fMessageCenter = Value then Exit;
  if Assigned(fMessageCenter) then
    fMessageCenter.RemoveFreeNotification(Self);
  fMessageCenter := Value;
  if Assigned(fMessageCenter) then
    fMessageCenter.FreeNotification(Self);
  Update;
end;

procedure TvgViewCommands.SetActive(const Value: Boolean);
begin
  if fActive = Value then Exit;
  fActive := Value;
  Update;
end;

function TvgViewCommands.Center: TvgMessageCenter;
begin
  if Assigned(fMessageCenter) then
    Result := fMessageCenter
  else
    Result := vgMessageCenter;
end;

// Registered in the centre it should be, and nowhere else.
procedure TvgViewCommands.Update;
var
  Want : TvgMessageCenter;
begin
  if csLoading in ComponentState then Exit;
  if fActive and not (csDesigning in ComponentState) then
    Want := Center
  else
    Want := nil;
  if Want = fRegistered then Exit;
  if Assigned(fRegistered) then
    UnregisterAll(fRegistered);
  fRegistered := Want;
  if Assigned(fRegistered) then
    RegisterAll(fRegistered);
end;

function TvgViewCommands.Camera: TvgCamera;
begin
  if Assigned(fToolManager) then
    Result := fToolManager.ActiveCamera
  else
    Result := nil;
end;

function TvgViewCommands.Renderer: TvgRenderEngine;
begin
  Result := nil;
  if Assigned(fToolManager) and (fToolManager.Renderer is TvgRenderEngine) then
    Result := TvgRenderEngine(fToolManager.Renderer);
end;

function TvgViewCommands.NeedCamera(aCenter: TvgMessageCenter): TvgCamera;
begin
  Result := Camera;
  if not Assigned(Result) then
    raise Exception.Create('No camera: set TvgViewCommands.ToolManager, with a scene.');
end;

function TvgViewCommands.NeedRenderer(aCenter: TvgMessageCenter): TvgRenderEngine;
begin
  Result := Renderer;
  if not Assigned(Result) then
    raise Exception.Create('No renderer: the tool manager''s linker has none.');
end;

// The view moved: what the tool manager draws in screen terms follows.
procedure TvgViewCommands.Changed;
begin
  if Assigned(fToolManager) then
    fToolManager.ViewChanged;
end;

procedure TvgViewCommands.Rebuild(aRenderer: TvgRenderEngine; aWasActive: Boolean);
begin
  if aWasActive and not aRenderer.Active then
    aRenderer.Active := True;
end;

class function TvgViewCommands.ViewDirection(const aName: string; out aDirection, aUp: TpvVector3D): Boolean;
var
  K       : Integer;
  R, F, U : TpvVector3D;
begin
  K := TvgMessageCenter.MatchOption(aName, vgViewNames);
  Result := K >= 0;
  if not Result then Exit;
  R := vgWorldRight; F := vgWorldForward; U := vgWorldUp;
  aDirection := R * ViewDirs[K, 0] + F * ViewDirs[K, 1] + U * ViewDirs[K, 2];
  aUp        := R * ViewDirs[K, 3] + F * ViewDirs[K, 4] + U * ViewDirs[K, 5];
end;

function TvgViewCommands.ZoomBy(aFactor: Double): Boolean;
var
  Cam : TvgCamera;
  P, T : TpvVector3D;
begin
  Result := False;
  Cam := Camera;
  if not Assigned(Cam) or (aFactor <= 0) then Exit;
  if Cam.ProjectionType = ptOrthographic then
    Cam.SetOrthographic(Cam.OrthLeft / aFactor, Cam.OrthRight / aFactor,
      Cam.OrthTop / aFactor, Cam.OrthBottom / aFactor, Cam.NearPlane, Cam.FarPlane)
  else
  begin
    P := Cam.Position;
    T := Cam.Target;
    Cam.LookAt(T + (P - T) * (1 / aFactor), T, Cam.UpVector);
  end;
  Changed;
  Result := True;
end;

procedure TvgViewCommands.UnregisterAll(aCenter: TvgMessageCenter);
var
  S : string;
  I : Integer;
begin
  for S in CommandNames do
    aCenter.UnregisterCommand(S);
  for I := 0 to High(DefaultKeys) do
    if SameText(aCenter.KeyBinding(DefaultKeys[I, 0]), DefaultKeys[I, 1]) then
      aCenter.BindKey(DefaultKeys[I, 0], '');
end;

procedure TvgViewCommands.RegisterAll(aCenter: TvgMessageCenter);
var
  Me : TvgViewCommands;
  I  : Integer;
begin
  Me := Self;
  for I := 0 to High(DefaultKeys) do
    if aCenter.KeyBinding(DefaultKeys[I, 0]) = '' then
      aCenter.BindKey(DefaultKeys[I, 0], DefaultKeys[I, 1]);

  aCenter.RegisterCommand('ZOOM', ['Z'], 'Frames everything (All/Extents), or zooms by a factor',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    var
      Apply : TvgPromptProc;
    begin
      Apply :=
        procedure(aCenter: TvgMessageCenter; const aInput: string)
        var
          F : Double;
          S : string;
        begin
          S := UpperCase(Trim(aInput));
          if S.EndsWith('X') then
            S := Copy(S, 1, Length(S) - 1);
          if TvgMessageCenter.MatchOption(S, ['All', 'Extents']) >= 0 then
          begin
            Me.NeedCamera(aCenter);
            if not Me.fToolManager.ZoomAll then
              aCenter.Warning('', 'Nothing to zoom to.');
            Me.Changed;
          end
          else if TryStrToFloat(S, F, TFormatSettings.Invariant) and (F > 0) then
          begin
            Me.NeedCamera(aCenter);
            Me.ZoomBy(F);
          end
          else
            raise EConvertError.Create('Requires All, Extents or a zoom factor.');
        end;
      if Length(aArgs) > 0 then
        Apply(aCenter, aArgs[0])
      else
        aCenter.PromptOptions('Specify a scale factor (2, 0.5X) or', ['All', 'Extents'], 'Extents',
          procedure(aCenter: TvgMessageCenter; aIndex: Integer)
          begin
            Apply(aCenter, 'Extents');
          end, Apply);
    end);

  aCenter.RegisterCommand('PLAN', [], 'Looks straight down at everything',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    begin
      Me.NeedCamera(aCenter);
      if not Me.fToolManager.ZoomAllLookDown then
        aCenter.Warning('', 'Nothing to look at.');
      Me.Changed;
    end);

  aCenter.RegisterCommand('VIEW', ['-VIEW', 'V'], 'A named view of everything: Top, Front, SWiso...',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    var
      Apply : TvgOptionProc;
    begin
      Apply :=
        procedure(aCenter: TvgMessageCenter; aIndex: Integer)
        var
          Cam       : TvgCamera;
          D, U      : TpvVector3D;
          BMin, BMax : TpvVector3D;
        begin
          Cam := Me.NeedCamera(aCenter);
          ViewDirection(vgViewNames[aIndex], D, U);
          if not Assigned(Me.fToolManager.Scene) or not Me.fToolManager.Scene.GetDataBounds(BMin, BMax) then
          begin
            aCenter.Warning('', 'Nothing to look at.');
            Exit;
          end;
          Cam.ZoomAllFromDirection(BMin, BMax, D, U, Me.fToolManager.GetViewportAspectRatio);
          Me.Changed;
        end;
      if Length(aArgs) > 0 then
      begin
        if TvgMessageCenter.MatchOption(aArgs[0], vgViewNames) < 0 then
          raise EConvertError.CreateFmt('Requires one of %s.', [string.Join(', ', vgViewNames)]);
        Apply(aCenter, TvgMessageCenter.MatchOption(aArgs[0], vgViewNames));
      end
      else
        aCenter.PromptOptions('Enter a view', vgViewNames, 'SWiso', Apply);
    end);

  aCenter.RegisterCommand('PLAY', [], 'Plays the scene''s animations, or the one named',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    var
      A : TvgSceneAnimation;
      P : TvgScenePlayer;
    begin
      if not Assigned(Me.fToolManager) or not Assigned(Me.fToolManager.Scene) then
        raise Exception.Create('No scene.');
      P := Me.fToolManager.Scene.Player;
      if P.Count = 0 then
      begin
        aCenter.Info('', 'The scene has no animations.');
        Exit;
      end;
      if Length(aArgs) = 0 then
        P.PlayAll
      else
      begin
        A := P.Find(string.Join(' ', aArgs));
        if not Assigned(A) then
          raise Exception.CreateFmt('No animation "%s".  Type ANIMATIONS for a list.', [string.Join(' ', aArgs)]);
        A.Play;
      end;
    end);

  aCenter.RegisterCommand('STOP', [], 'Stops the scene''s animations',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    begin
      if Assigned(Me.fToolManager) and Assigned(Me.fToolManager.Scene) then
        Me.fToolManager.Scene.Player.StopAll;
    end);

  aCenter.RegisterCommand('ANIMATIONS', ['ANIM'], 'Lists the scene''s animations',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    var
      P : TvgScenePlayer;
      I : Integer;
      S : string;
    begin
      if not Assigned(Me.fToolManager) or not Assigned(Me.fToolManager.Scene) then
        raise Exception.Create('No scene.');
      P := Me.fToolManager.Scene.Player;
      if P.Count = 0 then
        aCenter.Info('', 'The scene has no animations.');
      for I := 0 to P.Count - 1 do
      begin
        S := Format('%s, %s s', [P[I].Name, Num(P[I].Duration)]);
        if P[I].Playing then
          S := S + ', playing';
        aCenter.Info('', S);
      end;
    end);

  aCenter.RegisterCommand('STATUS', [], 'Lists the camera and environment settings',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    var
      Cam : TvgCamera;
      R   : TvgRenderEngine;
    begin
      Cam := Me.Camera;
      if Assigned(Cam) then
      begin
        aCenter.Info('', 'Camera ' + Vec(Cam.Position) + ' looking at ' + Vec(Cam.Target) +
          ', distance ' + Num(Cam.Distance));
        if Cam.ProjectionType = ptOrthographic then
          aCenter.Info('', 'Orthographic')
        else
          aCenter.Info('', 'Perspective, FOV ' + Num(Cam.FieldOfView) + ' degrees');
        aCenter.Info('', 'NEARPLANE ' + Num(Cam.NearPlane) + ', FARPLANE ' + Num(Cam.FarPlane));
      end
      else
        aCenter.Info('', 'No camera.');
      R := Me.Renderer;
      if Assigned(R) then
      begin
        if R.EnvironmentFile = '' then
          aCenter.Info('', 'Environment: built-in studio')
        else
          aCenter.Info('', 'Environment: ' + R.EnvironmentFile);
        aCenter.Info('', 'ENVINTENSITY ' + Num(R.EnvironmentIntensity) +
          ', ENVROTATION ' + Num(R.EnvironmentRotation) + ', SHADOWS ' + IntToStr(Ord(R.Shadows)));
      end;
    end);

  aCenter.RegisterCommand('REGEN', ['RE'], 'Rebuilds the renderer''s frames',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    var
      R : TvgRenderEngine;
    begin
      R := Me.NeedRenderer(aCenter);
      R.FlagRebuildALLFrames;
      Me.Changed;
    end);

  aCenter.RegisterSwitchVariable('PERSPECTIVE', [], '1 perspective, 0 orthographic',
    function: Boolean
    begin
      Result := (Me.Camera <> nil) and (Me.Camera.ProjectionType <> ptOrthographic);
    end,
    procedure(aValue: Boolean)
    var
      Cam : TvgCamera;
    begin
      Cam := Me.NeedCamera(nil);
      if aValue then
        Cam.ProjectionType := ptPerspective
      else
        Cam.ProjectionType := ptOrthographic;
      // The fit sets the orthographic extent (or the distance) for the
      // projection now in use, keeping the direction.
      Me.fToolManager.ZoomAll;
      Me.Changed;
    end);

  aCenter.RegisterNumberVariable('FOV', [], 'The perspective''s vertical angle, degrees',
    function: Double
    begin
      if (Me.Camera <> nil) then Result := Me.Camera.FieldOfView else Result := 0;
    end,
    procedure(aValue: Double)
    begin
      Me.NeedCamera(nil).FieldOfView := aValue;
      Me.Changed;
    end, 1, 179);

  aCenter.RegisterNumberVariable('NEARPLANE', ['NEAR'], 'The camera''s near clipping distance',
    function: Double
    begin
      if (Me.Camera <> nil) then Result := Me.Camera.NearPlane else Result := 0;
    end,
    procedure(aValue: Double)
    begin
      Me.NeedCamera(nil).NearPlane := aValue;
      Me.Changed;
    end, CAMERA_MIN_NEAR);

  aCenter.RegisterNumberVariable('FARPLANE', ['FAR'], 'The camera''s far clipping distance',
    function: Double
    begin
      if (Me.Camera <> nil) then Result := Me.Camera.FarPlane else Result := 0;
    end,
    procedure(aValue: Double)
    begin
      Me.NeedCamera(nil).FarPlane := aValue;
      Me.Changed;
    end, CAMERA_MIN_NEAR);

  aCenter.RegisterNumberVariable('ENVINTENSITY', [], 'The environment''s brightness, 1 as it is',
    function: Double
    begin
      if (Me.Renderer <> nil) then Result := Me.Renderer.EnvironmentIntensity else Result := 0;
    end,
    procedure(aValue: Double)
    begin
      Me.NeedRenderer(nil).EnvironmentIntensity := aValue;
    end, 0);

  aCenter.RegisterNumberVariable('ENVROTATION', [], 'Degrees the environment is turned about up',
    function: Double
    begin
      if (Me.Renderer <> nil) then Result := Me.Renderer.EnvironmentRotation else Result := 0;
    end,
    procedure(aValue: Double)
    begin
      Me.NeedRenderer(nil).EnvironmentRotation := aValue;
    end);

  aCenter.RegisterVariable('ENVFILE', [], 'The environment HDRI (.hdr, or STUDIO for the built-in)',
    function: string
    begin
      if not (Me.Renderer <> nil) then
        Result := ''
      else if Me.Renderer.EnvironmentFile = '' then
        Result := 'STUDIO'
      else
        Result := Me.Renderer.EnvironmentFile;
    end,
    procedure(aCenter: TvgMessageCenter; const aValue: string)
    var
      R      : TvgRenderEngine;
      F      : string;
      Active : Boolean;
    begin
      R := Me.NeedRenderer(aCenter);
      F := aValue;
      if SameText(F, 'STUDIO') or (F = '.') then
        F := ''
      else if not FileExists(F) then
        raise EFOpenError.CreateFmt('No file "%s".', [F]);
      Active := R.Active;
      R.EnvironmentFile := F;
      Me.Rebuild(R, Active);
    end);

  aCenter.RegisterSwitchVariable('SHADOWS', [], 'Shadows from the first directional light, 1 or 0',
    function: Boolean
    begin
      Result := (Me.Renderer <> nil) and Me.Renderer.Shadows;
    end,
    procedure(aValue: Boolean)
    var
      R      : TvgRenderEngine;
      Active : Boolean;
    begin
      R := Me.NeedRenderer(nil);
      Active := R.Active;
      R.Shadows := aValue;
      Me.Rebuild(R, Active);
    end);
end;

end.
