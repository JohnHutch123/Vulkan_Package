program DesignNavigationTest;

{$APPTYPE CONSOLE}

{ The tool manager in the form designer only moves the camera.

  TvgWindowVCL.DesignNavigation hands the designer's mouse to the linker's
  tool manager while Vulkan is active.  There, whatever the ActionMode:

    - a held-button drag orbits (OrbitButton), pans (PanButton) or dollies
      (DollyButton) the active camera;
    - a descendant's tools (ToolMouseDown / Move / Up / Wheel) are not
      offered the mouse, so nothing is picked, selected or edited;
    - the wheel still zooms.

  Out of the designer the tools are offered the mouse as before.  No Vulkan
  device: the tool manager drives the camera directly. }

uses
  System.SysUtils, System.Classes, System.Math,
  PasVulkan.Math, PasVulkan.Math.Double, Vulkan_WorldAxes,
  Vulkan_Components, Vulkan_Components_Lookups, Vulkan_Components_Camera,
  Vulkan_Components_DataStore, Vulkan_Components_Scene_Renderer;

type
  TCompAccess = class(TComponent);

  // Counts what a descendant's tools are offered.
  TCountingTools = class(TvgToolManager)
  public
    Offered : Integer;
    function ToolMouseDown(aButton: TvgMouseButton; Shift: TShiftState; X, Y: Integer): Boolean; override;
    function ToolMouseMove(Shift: TShiftState; X, Y: Integer): Boolean; override;
    function ToolMouseUp(aButton: TvgMouseButton; Shift: TShiftState; X, Y: Integer): Boolean; override;
    function ToolMouseWheel(Shift: TShiftState; WheelDelta: Integer): Boolean; override;
  end;

var
  Failures : Integer = 0;

function TCountingTools.ToolMouseDown(aButton: TvgMouseButton; Shift: TShiftState; X, Y: Integer): Boolean;
begin Inc(Offered); Result := False; end;

function TCountingTools.ToolMouseMove(Shift: TShiftState; X, Y: Integer): Boolean;
begin Inc(Offered); Result := False; end;

function TCountingTools.ToolMouseUp(aButton: TvgMouseButton; Shift: TShiftState; X, Y: Integer): Boolean;
begin Inc(Offered); Result := False; end;

function TCountingTools.ToolMouseWheel(Shift: TShiftState; WheelDelta: Integer): Boolean;
begin Inc(Offered); Result := False; end;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Inc(Failures); Writeln('  FAIL ', Name); end;
end;

function Same(const A, B: TpvVector3D): Boolean;
begin
  Result := (Abs(A.x - B.x) < 1E-9) and (Abs(A.y - B.y) < 1E-9) and (Abs(A.z - B.z) < 1E-9);
end;

procedure Drag(aTools: TvgToolManager; aButton: TvgMouseButton);
begin
  aTools.HandleMouseDown(aButton, [], 100, 100);
  aTools.HandleMouseMove([], 130, 110);
  aTools.HandleMouseMove([], 160, 120);
  aTools.HandleMouseUp(aButton, [], 160, 120);
end;

procedure TestDesigner;
var
  Scene  : TvgScene;
  Tools  : TCountingTools;
  Cam    : TvgCamera;
  Pos,
  Target : TpvVector3D;
  Dist   : Double;
begin
  Writeln('tool manager in the form designer');
  Scene := TvgScene.Create(nil);
  Tools := TCountingTools.Create(nil);
  try
    Cam := Scene.EnsureCamera;
    Tools.Scene := Scene;
    Tools.SetFallbackViewport(400, 300);
    Tools.ActionMode := TAM_OBJECT_SELECT;

    // Run time: the tools are offered the mouse.
    Drag(Tools, vgmbMiddle);
    Check('run time: tools are offered the mouse', Tools.Offered > 0);

    TCompAccess(Tools).SetDesigning(True);
    Tools.Offered := 0;

    Pos    := Cam.Position;
    Target := Cam.Target;
    Drag(Tools, Tools.OrbitButton);
    Check('designer: orbit button drag moves the eye', not Same(Cam.Position, Pos));
    Check('...about the same target', Same(Cam.Target, Target));

    Pos    := Cam.Position;
    Target := Cam.Target;
    Drag(Tools, Tools.PanButton);
    Check('designer: pan button drag moves the target', not Same(Cam.Target, Target));

    Dist := (Cam.Position - Cam.Target).Length;
    Drag(Tools, Tools.DollyButton);
    Check('designer: dolly button drag changes the distance',
          Abs((Cam.Position - Cam.Target).Length - Dist) > 1E-9);

    Dist := (Cam.Position - Cam.Target).Length;
    Tools.HandleMouseWheel([], 120);
    Check('designer: the wheel zooms', Abs((Cam.Position - Cam.Target).Length - Dist) > 1E-9);

    Check('designer: tools are never offered the mouse', Tools.Offered = 0);
    Check('designer: nothing selected', Tools.SelectionCount = 0);
    Check('designer: no button left held', Tools.MouseButtons = []);
  finally
    Tools.Free;
    Scene.Free;
  end;
end;

begin
  try
    TestDesigner;

    if Failures = 0 then
      Writeln('ALL CHECKS PASSED')
    else
    begin
      Writeln(Format('%d CHECK(S) FAILED', [Failures]));
      ExitCode := 1;
    end;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
