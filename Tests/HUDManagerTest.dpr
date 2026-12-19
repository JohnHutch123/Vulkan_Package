program HUDManagerTest;

{$APPTYPE CONSOLE}

{ TvgHUDManager - the linker's HUD settings as a subcomponent (Linker.HUD) -
  and what the HUD panel shows, with no Vulkan device.

    - the linker owns a HUD subcomponent with the defaults the linker's own
      HUD properties had; Linker.HUDEnabled / HUDText / HUDPanelOpaque /
      HUDMouseMoveThreshold still work, through it;
    - the manager reports changes (switching on/off apart from the rest),
      not when a value is set to what it already is, and clamps Precision
      and MouseMoveThreshold;
    - a DFM stores the settings under HUD, and a DFM that has the old
      linker properties (HUDEnabled = True...) still loads them;
    - the rasterizer closes the panel up around hidden lines, leaves no
      panel at all when nothing is shown, keeps room for the axis gizmo
      while it is shown, and backs only the panel it draws;
    - the tool manager's HUD readouts: tool mode, view mode (navigation and
      projection), and the world point under the cursor on the drag plane. }

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  PasVulkan.Math.Double,
  Vulkan_WorldAxes,
  Vulkan_HUD,
  Vulkan_Components_Lookups,
  Vulkan_Components_Camera,
  Vulkan_Components,
  Vulkan_Components_Scene_Renderer;

type
  TChangeCounter = class
    Enabled, Content : Integer;
    procedure Changed(Sender: TObject; aChange: TvgHUDChange);
  end;

procedure TChangeCounter.Changed(Sender: TObject; aChange: TvgHUDChange);
begin
  if aChange = hcEnabled then
    Inc(Enabled)
  else
    Inc(Content);
end;

var
  Failures : Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then
    Writeln('  ok   ', Name)
  else
  begin
    Inc(Failures);
    Writeln('  FAIL ', Name);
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

procedure FromText(C: TComponent; const S: string);
var
  Bin : TMemoryStream;
  Txt : TStringStream;
begin
  Bin := TMemoryStream.Create;
  Txt := TStringStream.Create(S);
  try
    ObjectTextToBinary(Txt, Bin);
    Bin.Position := 0;
    Bin.ReadComponent(C);
  finally
    Txt.Free;
    Bin.Free;
  end;
end;

function Has(const S, Sub: string): Boolean;
begin
  Result := Pos(Sub, S) > 0;
end;

// ---------------------------------------------------------------------------
procedure TestLinkerOwnsHUD;
var
  Linker : TvgLinker;
begin
  Writeln('--- Linker.HUD ---');
  Linker := TvgLinker.Create(nil);
  try
    Check('linker makes its HUD', Assigned(Linker.HUD));
    Check('HUD is a subcomponent', csSubComponent in Linker.HUD.ComponentStyle);
    Check('HUD is owned by the linker', Linker.HUD.Owner = Linker);
    Check('defaults: off, opaque, threshold 2, precision 2',
          not Linker.HUD.Enabled and Linker.HUD.PanelOpaque and
          (Linker.HUD.MouseMoveThreshold = 2) and (Linker.HUD.Precision = 2));
    Check('defaults: every item shown', Linker.HUD.Items = vgHUDAllItems);

    Linker.HUDEnabled := True;
    Check('Linker.HUDEnabled sets HUD.Enabled', Linker.HUD.Enabled);
    Linker.HUD.Text := 'hello';
    Check('Linker.HUDText reads HUD.Text', Linker.HUDText = 'hello');
    Linker.HUDPanelOpaque := False;
    Check('Linker.HUDPanelOpaque sets HUD.PanelOpaque', not Linker.HUD.PanelOpaque);
    Linker.HUDMouseMoveThreshold := 7;
    Check('Linker.HUDMouseMoveThreshold sets HUD.MouseMoveThreshold', Linker.HUD.MouseMoveThreshold = 7);
  finally
    Linker.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestChanges;
var
  HUD     : TvgHUDManager;
  Counter : TChangeCounter;
  Other   : TvgHUDManager;
begin
  Writeln('--- change reports ---');
  Counter := TChangeCounter.Create;
  HUD     := TvgHUDManager.Create(nil);
  Other   := TvgHUDManager.Create(nil);
  try
    HUD.OnChange := Counter.Changed;

    HUD.Enabled := True;
    Check('Enabled reports hcEnabled', (Counter.Enabled = 1) and (Counter.Content = 0));
    HUD.Enabled := True;
    Check('the same value reports nothing', Counter.Enabled = 1);

    HUD.ShowItem(hiCameraUp, False);
    Check('ShowItem hides one item', not HUD.ItemShown(hiCameraUp) and (Counter.Content = 1));
    HUD.ShowItem(hiCameraUp, False);
    Check('hiding it again reports nothing', Counter.Content = 1);
    HUD.Text := 'x';
    HUD.PanelOpaque := False;
    Check('Text and PanelOpaque report hcContent', Counter.Content = 3);

    HUD.Precision := 9;
    Check('Precision clamped to 6', HUD.Precision = 6);
    HUD.Precision := -1;
    Check('Precision clamped to 0', HUD.Precision = 0);
    HUD.MouseMoveThreshold := -5;
    Check('MouseMoveThreshold not negative', HUD.MouseMoveThreshold = 0);

    Other.Assign(HUD);
    Check('Assign copies every setting',
          Other.Enabled and (Other.Text = 'x') and not Other.PanelOpaque and
          (Other.Items = HUD.Items) and (Other.Precision = 0));
  finally
    Other.Free;
    HUD.Free;
    Counter.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestDfm;
var
  Linker, Back : TvgLinker;
  S            : string;
begin
  Writeln('--- DFM ---');
  Linker := TvgLinker.Create(nil);
  Back   := TvgLinker.Create(nil);
  try
    Linker.Name := 'Linker1';
    Linker.HUD.Enabled := True;
    Linker.HUD.Items   := [hiWorldCursor, hiToolMode, hiAxisGizmo];
    Linker.HUD.Text    := 'note';
    Linker.HUD.Precision := 3;
    S := AsText(Linker);
    Check('stored under HUD', Has(S, 'HUD.Enabled = True') and Has(S, 'HUD.Items = ['));
    Check('the old names are not written', not Has(S, 'HUDEnabled') and not Has(S, 'HUDText'));

    FromText(Back, S);
    Check('read back: Enabled, Items, Text, Precision',
          Back.HUD.Enabled and (Back.HUD.Items = [hiWorldCursor, hiToolMode, hiAxisGizmo]) and
          (Back.HUD.Text = 'note') and (Back.HUD.Precision = 3));
  finally
    Back.Free;
    Linker.Free;
  end;

  Back := TvgLinker.Create(nil);
  try
    FromText(Back,
      'object Linker1: TvgLinker'#13#10 +
      '  HUDEnabled = True'#13#10 +
      '  HUDText = ''legacy'''#13#10 +
      '  HUDPanelOpaque = False'#13#10 +
      '  HUDMouseMoveThreshold = 5'#13#10 +
      'end'#13#10);
    Check('an older DFM''s HUD properties load into HUD',
          Back.HUD.Enabled and (Back.HUD.Text = 'legacy') and
          not Back.HUD.PanelOpaque and (Back.HUD.MouseMoveThreshold = 5));
  finally
    Back.Free;
  end;
end;

// ---------------------------------------------------------------------------
function PanelHeight(aItems: TvgHUDItems; aOpaque: Boolean; out aPixels: TBytes): Integer;
var
  Info : TvgHUDInfo;
begin
  vgClearHUDInfo(Info);
  Info.Items       := aItems;
  Info.HasCamera   := True;
  Info.CameraUp    := vgWorldUp;
  Info.CameraRight := vgWorldRight;
  Info.ExtraText   := 'text';
  Info.PanelOpaque := aOpaque;
  vgRasterizeHUD(Info, aPixels, Result);
end;

function PanelEmpty(const aPixels: TBytes): Boolean;
var
  X, Y : Integer;
begin
  Result := True;
  for Y := 0 to HUD_PANEL_HEIGHT - 1 do
    for X := 0 to HUD_PANEL_WIDTH - 1 do
      if aPixels[(Y * HUD_ATLAS_WIDTH + X) * 4 + 3] <> 0 then
        Exit(False);
end;

function Alpha(const aPixels: TBytes; X, Y: Integer): Byte;
begin
  Result := aPixels[(Y * HUD_ATLAS_WIDTH + X) * 4 + 3];
end;

procedure TestRasterizer;
var
  Px       : TBytes;
  All, Less, GizmoOnly, None : Integer;
begin
  Writeln('--- rasterizer ---');
  All  := PanelHeight(vgHUDAllItems, True, Px);
  Check('every item fits the panel', (All > 0) and (All <= HUD_PANEL_HEIGHT));
  Check('opaque: the panel is backed', Alpha(Px, HUD_PANEL_WIDTH - 2, All - 1) = 255);
  Check('opaque: nothing below the panel', Alpha(Px, HUD_PANEL_WIDTH - 2, All + 1) = 0);

  Less := PanelHeight(vgHUDAllItems - [hiCameraUp, hiCameraRight], True, Px);
  Check('two lines hidden: 24 pixels shorter', Less = All - 24);

  GizmoOnly := PanelHeight([hiAxisGizmo], True, Px);
  Check('gizmo alone keeps its room', GizmoOnly = HUD_GIZMO_CY + HUD_GIZMO_LEN + HUD_CHAR_H + 4);

  None := PanelHeight([], True, Px);
  Check('nothing shown: no panel', None = 0);
  Check('nothing shown: panel area left empty', PanelEmpty(Px));

  PanelHeight(vgHUDAllItems, False, Px);
  Check('transparent: the corner is not backed', Alpha(Px, 2, 2) = 0);
end;

// ---------------------------------------------------------------------------
procedure TestToolManagerReadouts;
var
  Tools : TvgToolManager;
  Scene : TvgScene;
  Cam   : TvgCamera;
  P, Eye : TpvVector3D;
begin
  Writeln('--- tool manager readouts ---');
  Tools := TvgToolManager.Create(nil);
  Scene := TvgScene.Create(nil);
  try
    Tools.SetFallbackViewport(800, 600);
    Check('tool mode: Camera', Tools.HUDToolModeText = 'Camera');
    Tools.ToolMode := TMM_OBJECT_EDIT;
    Check('tool mode: Object edit', Tools.HUDToolModeText = 'Object edit');
    Check('view mode without a camera: Orbit', Tools.HUDViewModeText = 'Orbit');
    Check('no scene: no world cursor', not Tools.HUDCursorWorld(400, 300, P));

    Tools.Scene := Scene;
    Cam := TvgCamera.Create;
    Cam.InitializeAsDefault;
    // Up 10 and back 10 from the origin, looking at it: 45 degrees down.
    Eye := TpvVector3D.Create(10 * (vgWorldUp.x - vgWorldForward.x),
                              10 * (vgWorldUp.y - vgWorldForward.y),
                              10 * (vgWorldUp.z - vgWorldForward.z));
    Cam.LookAt(Eye, TpvVector3D.Create(0, 0, 0), vgWorldUp);
    Scene.Cameras.AddCamera('main', Cam);
    Scene.Cameras.SetActiveCamera('main');

    Check('view mode: Orbit, perspective', Tools.HUDViewModeText = 'Orbit, perspective');
    Tools.NavigationMode := nmFly;
    Check('view mode: Fly, perspective', Tools.HUDViewModeText = 'Fly, perspective');
    Tools.NavigationMode := nmOrbit;

    Check('centre of the view hits the ground at the target',
          Tools.HUDCursorWorld(400, 300, P) and (P.Length < 1e-4));
  finally
    Tools.Free;
    Scene.Free;
  end;
end;

begin
  try
    TestLinkerOwnsHUD;
    TestChanges;
    TestDfm;
    TestRasterizer;
    TestToolManagerReadouts;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION ', E.ClassName, ': ', E.Message);
      Inc(Failures);
    end;
  end;

  Writeln;
  if Failures = 0 then
    Writeln('All HUD manager tests passed.')
  else
    Writeln(Failures, ' HUD manager test(s) FAILED.');
  if Failures > 0 then
    ExitCode := 1;
end.
