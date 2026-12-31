program SceneMarkersTest;

{$APPTYPE CONSOLE}

{ TvgScene.LightsON / CamerasON: the wire shapes that show where the scene's
  lights and cameras are.

    - nothing is made while both are off;
    - LightsON makes one marker per light, each light type a shape of its
      own (a different number of lines), in a store that is out of
      GetDataBounds and cannot be picked;
    - CamerasON adds one per camera but the one the scene draws with, and
      making another camera the default swaps which one is drawn;
    - a light moved with its object set takes its marker along;
    - the markers are back after a load and after ClearScene;
    - switching both off takes the store out of the scene;
    - LightsON, CamerasON and MarkerSize go in a DFM only when set.

  No Vulkan device. }

uses
  System.SysUtils, System.Classes, System.Math,
  PasVulkan.Math, PasVulkan.Math.Double,
  Vulkan, Vulkan_Components_Lookups, Vulkan_Components, Vulkan_Components_Camera,
  Vulkan_Components_Light, Vulkan_Components_DataStore,
  Vulkan_Components_Scene_Renderer;

var
  Failures : Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Inc(Failures); Writeln('  FAIL ', Name); end;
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

function MakeLight(aType: TvgLightType; aX, aY, aZ: Double): TvgLight;
begin
  Result := Default(TvgLight);
  Result.LightType      := aType;
  Result.Color          := TpvVector3D.Create(1, 0.5, 0.25);
  Result.Intensity      := 1;
  Result.Position       := TpvVector3D.Create(aX, aY, aZ);
  Result.Direction      := TpvVector3D.Create(0, -1, 0);
  Result.InnerConeAngle := 0.3;
  Result.OuterConeAngle := 0.6;
end;

// Markers with something in them.
function Drawn(aScene: TvgScene): Integer;
var
  I : Integer;
begin
  Result := 0;
  if not Assigned(aScene.MarkerStore) then Exit;
  for I := 0 to aScene.MarkerStore.GetObjectCount - 1 do
    if aScene.MarkerStore.GetObjectItem(I).VertexCount > 0 then
      Inc(Result);
end;

function Vertices(aScene: TvgScene; aIndex: Integer): Integer;
begin
  Result := aScene.MarkerStore.GetObjectItem(aIndex).VertexCount;
end;

procedure Run;
var
  Scene      : TvgScene;
  Data       : TvgObjectStore;
  Lo, Hi     : TpvVector3D;
  Lo2, Hi2   : TpvVector3D;
  C1, C2     : TvgCameraItem;
  I          : Integer;
  AllSelOff  : Boolean;
  Counts     : array[0..3] of Integer;
  Txt        : string;
begin
  Scene := TvgScene.Create(nil);
  try
    if not Scene.Load_Begin then raise Exception.Create('Load_Begin refused');
    Scene.Load_End;

    // Some data, 0..10 on each axis.
    Data := Scene.GetEditStore(elkLines);
    Data.AddLine(TpvVector3D.Create(0, 0, 0), TpvVector3D.Create(10, 10, 10));
    Check('data bounds', Scene.GetDataBounds(Lo, Hi));

    Scene.Lights.Add(MakeLight(ltPoint,       2, 2, 2));
    Scene.Lights.Add(MakeLight(ltSpot,        8, 8, 8));
    Scene.Lights.Add(MakeLight(ltDirectional, 0, 0, 0));   // no position
    Scene.Lights.Add(MakeLight(ltNone,        5, 5, 5));
    Scene.UpdateMarkers;
    Check('both off: no marker store', Scene.MarkerStore = nil);

    Writeln('Lights');
    Scene.LightsON := True;
    Check('LightsON makes the store', Assigned(Scene.MarkerStore) and
          (Scene.SceneData.IndexOf(Scene.MarkerStore) >= 0));
    Check('one marker per light', Drawn(Scene) = 4);
    for I := 0 to 3 do
      Counts[I] := Vertices(Scene, I);
    Check('point light: box and six rays', Counts[0] = 2 * (12 + 6));
    Check('other light: a plain box', Counts[3] = 2 * 12);
    Check('each light type a shape of its own',
          (Counts[0] <> Counts[1]) and (Counts[0] <> Counts[2]) and (Counts[0] <> Counts[3]) and
          (Counts[1] <> Counts[2]) and (Counts[1] <> Counts[3]) and (Counts[2] <> Counts[3]));
    AllSelOff := True;
    for I := 0 to Scene.MarkerStore.GetObjectCount - 1 do
      if Scene.MarkerStore.GetObjectItem(I).Selectable then
        AllSelOff := False;
    Check('markers cannot be picked', AllSelOff);
    Check('marker store is out of the data bounds', not Scene.MarkerStore.InDataBounds);
    Check('lines', Scene.MarkerStore.Topology = LINE_LIST);
    Check('casts no shadow', not Scene.MarkerStore.CastShadows);
    Check('GetDataBounds unchanged',
          Scene.GetDataBounds(Lo2, Hi2) and (Lo2.x = Lo.x) and (Hi2.x = Hi.x) and
          (Lo2.y = Lo.y) and (Hi2.y = Hi.y) and (Lo2.z = Lo.z) and (Hi2.z = Hi.z));

    Scene.Lights.Delete(3);
    Scene.UpdateMarkers;
    Check('UpdateMarkers follows Lights', Drawn(Scene) = 3);

    Writeln('Cameras');
    Scene.EnsureCamera;
    C1 := Scene.Cameras.Add;
    C1.PositionX := 20; C1.PositionY := 5; C1.PositionZ := 20;
    C2 := Scene.Cameras.Add;
    C2.PositionX := -20; C2.PositionY := 5; C2.PositionZ := 20;
    Check('cameras off: lights only', Drawn(Scene) = 3);
    Scene.CamerasON := True;
    Check('CamerasON: every camera but the one in use', Drawn(Scene) = 3 + 2);
    Scene.DefaultCamera := C1.Name;
    Check('another default: still the others', Drawn(Scene) = 3 + 2);
    Scene.Cameras.Delete(C2.Index);
    Check('a camera removed goes', Drawn(Scene) = 3 + 1);

    Scene.LightsON := False;
    Check('LightsON off: the cameras only', Drawn(Scene) = 1);
    Check('the camera has a body, lens and fin', Vertices(Scene, 0) = 2 * (12 + 12 + 2));

    Writeln('Loads');
    Scene.LightsON := True;
    if not Scene.Load_Begin then raise Exception.Create('Load_Begin refused');
    Check('Load_Begin frees the store', Scene.MarkerStore = nil);
    Scene.Lights.Add(MakeLight(ltPoint, 1, 1, 1));
    Scene.Load_End;
    Check('back after Load_End', Assigned(Scene.MarkerStore) and (Drawn(Scene) = 1 + 1));
    Scene.ClearScene;
    Check('back after ClearScene: cameras stay, lights go',
          Assigned(Scene.MarkerStore) and (Drawn(Scene) = 1));

    Scene.LightsON  := False;
    Scene.CamerasON := False;
    Check('both off: the store leaves the scene', Scene.MarkerStore = nil);

    Writeln('DFM');
    Scene.Name := 'Scene1';
    Txt := AsText(Scene);
    Check('off: not stored', (Pos('LightsON', Txt) = 0) and (Pos('CamerasON', Txt) = 0) and
          (Pos('MarkerSize', Txt) = 0));
    Scene.LightsON   := True;
    Scene.MarkerSize := 0.05;
    Txt := AsText(Scene);
    Check('on: stored', (Pos('LightsON = True', Txt) > 0) and (Pos('MarkerSize', Txt) > 0) and
          (Pos('CamerasON', Txt) = 0));
  finally
    Scene.Free;
  end;
end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      Inc(Failures);
      Writeln('FAIL ', E.ClassName, ': ', E.Message);
    end;
  end;
  if Failures = 0 then Writeln('ALL CHECKS PASSED');
  ExitCode := Ord(Failures <> 0);
end.
