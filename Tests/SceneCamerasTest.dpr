program SceneCamerasTest;

{$APPTYPE CONSOLE}

{ TvgScene.Cameras as the Object Inspector and a DFM see it.

  Cameras is a published collection of TvgCameraItem, each owning a
  TvgCamera with its settings published, and DefaultCamera / IsDefault pick
  the one the scene draws with.

    - AddBaseCamera makes 'Default', kept in the DFM and active;
    - the collection editor's Add names cameras Camera1, Camera2 ...;
    - IsDefault and DefaultCamera switch the active camera, and an unknown
      name is ignored;
    - a duplicate or empty name is refused;
    - the published settings reach the camera, and switching to
      orthographic keeps the picture's size at the target;
    - AddCamera from code: not saved, replaces a camera of the same name,
      and renames a camera the scene already holds instead of owning it
      twice;
    - removing the active camera makes another one active;
    - a DFM keeps the cameras with SaveWithForm only, with their settings
      and which one is the default.

  No Vulkan device. }

uses
  System.SysUtils, System.Classes, System.Math,
  PasVulkan.Math, PasVulkan.Math.Double,
  Vulkan_Components, Vulkan_Components_Camera,
  Vulkan_Components_Scene_Renderer;

var
  Failures : Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Inc(Failures); Writeln('  FAIL ', Name); end;
end;

function Near(A, B: Double): Boolean;
begin
  Result := Abs(A - B) < 1E-9;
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

function Raises(aItem: TvgCameraItem; const aName: string): Boolean;
begin
  Result := False;
  try
    aItem.Name := aName;
  except
    on EArgumentException do Result := True;
  end;
end;

procedure TestEditing;
var
  Scene    : TvgScene;
  Def, C1  : TvgCameraItem;
  C2       : TvgCameraItem;
  Mine     : TvgCamera;
  Expected : Double;
begin
  Writeln('Editing');
  Scene := TvgScene.Create(nil);
  try
    Scene.EnsureCamera;
    Def := Scene.Cameras.FindItem('Default');
    Check('EnsureCamera makes Default', Assigned(Def) and (Scene.Cameras.Count = 1));
    Check('Default is saved with the form', Def.SaveWithForm);
    Check('Default is the default', Def.IsDefault and (Scene.DefaultCamera = 'Default'));

    C1 := Scene.Cameras.Add;
    C2 := Scene.Cameras.Add;
    Check('Add names Camera1, Camera2', (C1.Name = 'Camera1') and (C2.Name = 'Camera2'));
    Check('adding keeps the default', Scene.Cameras.GetActiveCamera = Def.Camera);

    C1.IsDefault := True;
    Check('IsDefault switches the active camera',
          (Scene.Cameras.GetActiveCamera = C1.Camera) and not Def.IsDefault);
    Scene.DefaultCamera := 'camera2';
    Check('DefaultCamera switches it, any case', Scene.Cameras.GetActiveCamera = C2.Camera);
    Scene.DefaultCamera := 'Nobody';
    Check('an unknown name is ignored', Scene.DefaultCamera = 'Camera2');

    Check('a duplicate name is refused', Raises(C1, 'DEFAULT'));
    Check('an empty name is refused', Raises(C1, ' '));
    C1.Name := 'Top';
    Check('a rename is found by GetCamera', Scene.Cameras.GetCamera('Top') = C1.Camera);
    Check('and names the camera', C1.Camera.Name = 'Top');

    C1.PositionX := 10; C1.PositionY := 20; C1.PositionZ := 30;
    C1.TargetX := 10; C1.TargetY := 20; C1.TargetZ := 0;
    C1.FieldOfView := 60;
    C1.NearPlane := 0.5;
    C1.FarPlane := 500;
    Check('position reaches the camera', Near(C1.Camera.Position.z, 30) and Near(C1.Camera.Position.x, 10));
    Check('target reaches the camera', Near(C1.Camera.Target.y, 20));
    Check('lens reaches the camera', Near(C1.Camera.FieldOfView, 60) and
          Near(C1.Camera.NearPlane, 0.5) and Near(C1.Camera.FarPlane, 500));

    // Pi / 6 = half of 60 degrees.  Not DegToRad(60): a constant picks its
    // Single overload, off in the seventh digit.
    Expected := 2 * 30 * Tan(Pi / 6);
    C1.ProjectionType := ptOrthographic;
    Check('orthographic', C1.Camera.ProjectionType = ptOrthographic);
    if not Near(C1.OrthoHeight, Expected) then
      Writeln(Format('       OrthoHeight %.9f expected %.9f, distance %.9f, fov %.9f',
                     [C1.OrthoHeight, Expected, C1.Camera.Distance, C1.Camera.FieldOfView]));
    Check('sized to the perspective view at the target', Near(C1.OrthoHeight, Expected));
    C1.OrthoHeight := 8;
    Check('OrthoHeight sets the box', Near(C1.Camera.OrthTop - C1.Camera.OrthBottom, 8));
    C1.ProjectionType := ptPerspective;
    C1.OrthoHeight := 4;
    Check('OrthoHeight keeps a perspective camera perspective', C1.Camera.ProjectionType = ptPerspective);
    C1.ProjectionType := ptOrthographic;

    // From code, as a loader does.
    Mine := TvgCamera.Create;
    Scene.Cameras.AddCamera('Loaded', Mine);
    Check('AddCamera adds an item', Scene.Cameras.FindItem('Loaded') <> nil);
    Check('not saved with the form', not Scene.Cameras.FindItem('Loaded').SaveWithForm);
    Mine := TvgCamera.Create;
    Scene.Cameras.AddCamera('Loaded', Mine);
    Check('the same name replaces the camera',
          (Scene.Cameras.Count = 4) and (Scene.Cameras.GetCamera('Loaded') = Mine));
    Scene.Cameras.AddCamera('Viewpoint', Mine);
    Check('a camera it holds is renamed, not added again',
          (Scene.Cameras.Count = 4) and (Scene.Cameras.GetCamera('Viewpoint') = Mine) and
          (Scene.Cameras.GetCamera('Loaded') = nil));

    Scene.DefaultCamera := 'Camera2';
    Scene.Cameras.RemoveCamera('Camera2');
    Check('removing the active camera makes another active',
          (Scene.Cameras.GetActiveCamera <> nil) and (Scene.Cameras.Count = 3));
  finally
    Scene.Free;
  end;
end;

procedure TestDfm;
var
  Scene, Back : TvgScene;
  Top         : TvgCameraItem;
  S           : string;
begin
  Writeln('DFM');
  Scene := TvgScene.Create(nil);
  Back  := TvgScene.Create(nil);
  try
    Check('a scene with no camera writes none', Pos('CameraList', AsText(Scene)) = 0);

    Scene.EnsureCamera;
    Scene.Cameras.FindItem('Default').PositionX := 7;
    Top := Scene.Cameras.Add;
    Top.Name := 'Top';
    Top.PositionY := 100;
    Top.Camera.UpVector := TpvVector3D.Create(0, 0, -1);
    Top.ProjectionType := ptOrthographic;
    Top.OrthoHeight := 50;
    Top.FarPlane := 1000;
    Top.Stereo.Enabled := False;
    Top.IsDefault := True;
    Scene.Cameras.AddCamera('FromFile', TvgCamera.Create);

    S := AsText(Scene);
    Check('written as CameraList', Pos('CameraList', S) > 0);
    Check('a saved camera is written', Pos('''Top''', S) > 0);
    Check('a loaded camera is not', Pos('FromFile', S) = 0);
    Check('Cameras itself is not written', Pos('Cameras =', S) = 0);

    FromText(Back, S);
    Check('read back: two cameras', Back.Cameras.Count = 2);
    Check('read back: the default', Back.DefaultCamera = 'Top');
    Top := Back.Cameras.FindItem('Top');
    Check('read back: position', Assigned(Top) and Near(Top.PositionY, 100));
    Check('read back: up', Assigned(Top) and Near(Top.UpZ, -1) and Near(Top.UpY, 0));
    Check('read back: orthographic', Assigned(Top) and (Top.ProjectionType = ptOrthographic) and
          Near(Top.OrthoHeight, 50));
    Check('read back: far plane', Assigned(Top) and Near(Top.FarPlane, 1000));
    Check('read back: stereo', Assigned(Top) and not Top.Stereo.Enabled);
    Check('read back: Default edited',
          Near(Back.Cameras.FindItem('Default').PositionX, 7));
  finally
    Back.Free;
    Scene.Free;
  end;
end;

begin
  try
    TestEditing;
    TestDfm;
  except
    on E: Exception do
    begin
      Inc(Failures);
      Writeln('  FAIL exception ', E.ClassName, ': ', E.Message);
    end;
  end;
  Writeln;
  if Failures = 0 then Writeln('PASS') else Writeln(Failures, ' FAILED');
  ExitCode := Ord(Failures > 0);
end.
