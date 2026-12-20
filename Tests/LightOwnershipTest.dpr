program LightOwnershipTest;
{$APPTYPE CONSOLE}
uses System.SysUtils, PasVulkan.Math.Double,
  Vulkan_Components_Light, Vulkan_Components_Scene_Renderer, Vulkan_SceneLoaders;
type
  TLightLoader = class(TvgSceneLoaderStorer)
  public
    Color: TpvVector3D;
    procedure DoLoadScene; override;
    procedure StoreScene; override;
  end;
var Failures: Integer;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Inc(Failures); Writeln('  FAIL ', Name); end;
end;

procedure TLightLoader.DoLoadScene;
var L: TvgLight;
begin
  if not Scene.Load_Begin then Exit;
  try
  L := Default(TvgLight);
  L.LightType := ltPoint; L.Color := Color; L.Intensity := 1;
  L.Direction := TpvVector3D.Create(0, 0, -1);
  Scene.Lights.Add(L); // Deliberately the same name, position and direction.
  finally Scene.Load_End; end;
end;

procedure TLightLoader.StoreScene;
begin end;

procedure Run;
var Scene: TvgScene; A, B: TLightLoader; AID, BID: UInt64;
begin
  Scene := TvgScene.Create(nil);
  A := TLightLoader.Create(nil); B := TLightLoader.Create(nil);
  try
    A.Color := TpvVector3D.Create(1, 0, 0);
    B.Color := TpvVector3D.Create(0, 1, 0);
    A.Scene := Scene; B.Scene := Scene;
    A.LoadScene; B.LoadScene;
    Check('two identical transforms have two light records', Scene.Lights.Count = 2);
    AID := Scene.Lights[0].Identity; BID := Scene.Lights[1].Identity;
    Check('each imported instance has a distinct nonzero ID', (AID <> 0) and (BID <> 0) and (AID <> BID));
    B.Transform.PositionX := 10;
    Check('moving B preserves A color and position',
      (Scene.Lights[0].Color.x = 1) and (Scene.Lights[0].Position.x = 0));
    Check('only B moved', (Scene.Lights[1].Identity = BID) and (Scene.Lights[1].Position.x = 10));
    Scene.Lights.Exchange(0, 1);
    A.Transform.PositionX := 5;
    Check('ownership survives list reordering',
      (Scene.Lights[1].Identity = AID) and (Scene.Lights[1].Position.x = 5) and
      (Scene.Lights[0].Position.x = 10));
    B.Unload;
    Check('unload removes only the owning set light',
      (Scene.Lights.Count = 1) and (Scene.Lights[0].Identity = AID));
    B.LoadScene;
    Check('reload assigns a fresh identity',
      (Scene.Lights.Count = 2) and (Scene.Lights[1].Identity <> BID));
    A.LoadScene;
    Check('reloading another set preserves B light',
      (Scene.Lights.Count = 2) and (Scene.Lights[0].Color.y = 1) and
      (Scene.Lights[0].Position.x = 10));
  finally B.Free; A.Free; Scene.Free; end;
end;
begin
  try Run;
  except on E: Exception do begin Inc(Failures); Writeln('FAIL ', E.ClassName, ': ', E.Message); end; end;
  if Failures = 0 then Writeln('ALL CHECKS PASSED');
  ExitCode := Ord(Failures <> 0);
end.
