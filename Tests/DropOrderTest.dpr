program DropOrderTest;

{$APPTYPE CONSOLE}

{ Design-time auto-linking, whichever order the components are dropped in.

  Each component's Notification links it to the kinds of component it uses
  (a scene to a linker, a tool manager to a scene, ...).  A component dropped
  on a form used to be announced only to the components already there, so it
  linked only when the one already there was the one that does the linking:
  a scene dropped after its linker, or a tool manager after its scene, stayed
  unlinked.  TvgBaseComponent.AfterConstruction now also lets the new
  component meet the ones already on the form.

  This drops each pair both ways round on a designing owner (as the IDE's
  form is), with no Vulkan device, and checks the link is made.  Also:

    - nothing links at run time (the owner not designing);
    - nothing new links while the owner loads (its stored links count);
    - a second scene does not displace the first;
    - a scene loader links to a scene, and forgets it when it is freed. }

uses
  System.SysUtils,
  System.Classes,
  Vulkan_Components_Lookups,
  Vulkan_Components,
  Vulkan_Components_Scene_Renderer,
  Vulkan_Loader_OBJ;

type
  //SetDesigning is protected
  TCompAccess = class(TComponent);

var
  Failures : Integer = 0;

procedure Check(const Name: string; Got, Expect: Boolean);
begin
  if Got = Expect then
    Writeln(Format('  ok   %-62s %s', [Name, BoolToStr(Got, True)]))
  else
  begin
    Writeln(Format('  FAIL %-62s got %s expected %s',
      [Name, BoolToStr(Got, True), BoolToStr(Expect, True)]));
    Inc(Failures);
  end;
end;

// An owner like the form the IDE designs: what is made on it is designing.
function DesignForm: TComponent;
begin
  Result := TComponent.Create(nil);
  TCompAccess(Result).SetDesigning(True, True);
end;

// ---------------------------------------------------------------------------
procedure TestSceneAndLinker;
var
  F  : TComponent;
  Lk : TvgLinker;
  S  : TvgScene;
begin
  Writeln('Scene and linker');

  F := DesignForm;
  try
    S  := TvgScene.Create(F);
    Lk := TvgLinker.Create(F);
    Check('scene first: Scene.Linker', S.Linker = Lk, True);
  finally
    F.Free;
  end;

  F := DesignForm;
  try
    Lk := TvgLinker.Create(F);
    S  := TvgScene.Create(F);
    Check('linker first: Scene.Linker', S.Linker = Lk, True);
  finally
    F.Free;
  end;
end;

procedure TestToolManager;
var
  F  : TComponent;
  Lk : TvgLinker;
  S  : TvgScene;
  TM : TvgToolManager;
begin
  Writeln('Tool manager');

  F := DesignForm;
  try
    S  := TvgScene.Create(F);
    TM := TvgToolManager.Create(F);
    Check('scene first: ToolManager.Scene', TM.Scene = S, True);
  finally
    F.Free;
  end;

  F := DesignForm;
  try
    TM := TvgToolManager.Create(F);
    S  := TvgScene.Create(F);
    Check('tool manager first: ToolManager.Scene', TM.Scene = S, True);
  finally
    F.Free;
  end;

  F := DesignForm;
  try
    Lk := TvgLinker.Create(F);
    TM := TvgToolManager.Create(F);
    Check('linker first: ToolManager.Linker', TM.Linker = Lk, True);
    Check('linker first: Linker.ToolManager', Lk.ToolManager = TM, True);
  finally
    F.Free;
  end;

  F := DesignForm;
  try
    TM := TvgToolManager.Create(F);
    Lk := TvgLinker.Create(F);
    Check('tool manager first: ToolManager.Linker', TM.Linker = Lk, True);
    Check('tool manager first: Linker.ToolManager', Lk.ToolManager = TM, True);
  finally
    F.Free;
  end;
end;

procedure TestRenderer;
var
  F   : TComponent;
  Lk  : TvgLinker;
  S   : TvgScene;
  Eng : TvgRenderEngine;
begin
  Writeln('Renderer');

  F := DesignForm;
  try
    S   := TvgScene.Create(F);
    Eng := TvgRenderEngine.Create(F);
    Check('scene first: Renderer.Scene', Eng.Scene = S, True);
  finally
    F.Free;
  end;

  F := DesignForm;
  try
    Eng := TvgRenderEngine.Create(F);
    S   := TvgScene.Create(F);
    Check('renderer first: Renderer.Scene', Eng.Scene = S, True);
  finally
    F.Free;
  end;

  F := DesignForm;
  try
    Eng := TvgRenderEngine.Create(F);
    Lk  := TvgLinker.Create(F);
    Check('renderer first: Linker.Renderer', Lk.Renderer = Eng, True);
    Check('renderer first: Renderer.Linker', Eng.Linker = Lk, True);
  finally
    F.Free;
  end;

  F := DesignForm;
  try
    Lk  := TvgLinker.Create(F);
    Eng := TvgRenderEngine.Create(F);
    Check('linker first: Linker.Renderer', Lk.Renderer = Eng, True);
    Check('linker first: Renderer.Linker', Eng.Linker = Lk, True);
  finally
    F.Free;
  end;
end;

procedure TestDevices;
var
  F    : TComponent;
  Inst : TvgInstance;
  PD   : TvgPhysicalDevice;
  SD   : TvgScreenRenderDevice;
  Lk   : TvgLinker;
begin
  Writeln('Instance, devices and linker');

  F := DesignForm;
  try
    Lk   := TvgLinker.Create(F);
    SD   := TvgScreenRenderDevice.Create(F);
    PD   := TvgPhysicalDevice.Create(F);
    Inst := TvgInstance.Create(F);
    Check('reverse order: PhysicalDevice.Instance', PD.Instance = Inst, True);
    Check('reverse order: ScreenDevice.PhysicalDevice', SD.PhysicalDevice = PD, True);
    Check('reverse order: Linker.ScreenDevice', Lk.ScreenDevice = SD, True);
  finally
    F.Free;
  end;

  F := DesignForm;
  try
    Inst := TvgInstance.Create(F);
    PD   := TvgPhysicalDevice.Create(F);
    SD   := TvgScreenRenderDevice.Create(F);
    Lk   := TvgLinker.Create(F);
    Check('usual order: PhysicalDevice.Instance', PD.Instance = Inst, True);
    Check('usual order: ScreenDevice.PhysicalDevice', SD.PhysicalDevice = PD, True);
    Check('usual order: Linker.ScreenDevice', Lk.ScreenDevice = SD, True);
  finally
    F.Free;
  end;
end;

procedure TestLoader;
var
  F  : TComponent;
  S  : TvgScene;
  L  : TvgSceneLoader_OBJ;
begin
  Writeln('Scene loader');

  F := DesignForm;
  try
    S := TvgScene.Create(F);
    L := TvgSceneLoader_OBJ.Create(F);
    Check('scene first: Loader.Scene', L.Scene = S, True);
    S.Free;
    Check('scene freed: Loader.Scene is nil', L.Scene = nil, True);
  finally
    F.Free;
  end;

  F := DesignForm;
  try
    L := TvgSceneLoader_OBJ.Create(F);
    S := TvgScene.Create(F);
    Check('loader first: Loader.Scene', L.Scene = S, True);
  finally
    F.Free;
  end;
end;

procedure TestNoDisplace;
var
  F      : TComponent;
  S1, S2 : TvgScene;
  TM     : TvgToolManager;
  L      : TvgSceneLoader_OBJ;
begin
  Writeln('A second scene');

  F := DesignForm;
  try
    S1 := TvgScene.Create(F);
    TM := TvgToolManager.Create(F);
    L  := TvgSceneLoader_OBJ.Create(F);
    S2 := TvgScene.Create(F);
    Check('tool manager keeps the first scene', TM.Scene = S1, True);
    Check('loader keeps the first scene', L.Scene = S1, True);
    Check('second scene exists', Assigned(S2), True);
  finally
    F.Free;
  end;
end;

procedure TestNotWhenRunningOrLoading;
var
  F   : TComponent;
  Src : TDataModule;
  Bin : TMemoryStream;
  Lk  : TvgLinker;
  L   : TvgSceneLoader_OBJ;
  S  : TvgScene;
  TM : TvgToolManager;
begin
  Writeln('Run time and loading');

  //run time: links come from the DFM or from code, never by themselves
  F := TComponent.Create(nil);
  try
    Lk := TvgLinker.Create(F);
    S  := TvgScene.Create(F);
    TM := TvgToolManager.Create(F);
    Check('run time: Scene.Linker stays nil', S.Linker = nil, True);
    Check('run time: Linker.ToolManager stays nil', Lk.ToolManager = nil, True);
  finally
    F.Free;
  end;

  //a form loading: a link the user cleared stays cleared.  A real load,
  //into a designing module, of a scene and then a loader with no Scene
  //stored (only the loader's own Notification would link them).
  Src := TDataModule.CreateNew(nil);
  Bin := TMemoryStream.Create;
  try
    S  := TvgScene.Create(Src);
    S.Name := 'Scene1';
    L  := TvgSceneLoader_OBJ.Create(Src);
    L.Name := 'Loader1';
    Bin.WriteComponent(Src);
    Src.Free;
    Src := nil;

    F := TDataModule.CreateNew(nil);
    try
      TCompAccess(F).SetDesigning(True, True);
      Bin.Position := 0;
      Bin.ReadComponent(F);
      L := F.FindComponent('Loader1') as TvgSceneLoader_OBJ;
      Check('loading: loader read', Assigned(L), True);
      Check('loading: Loader.Scene stays nil', Assigned(L) and (L.Scene = nil), True);
    finally
      F.Free;
    end;
  finally
    Bin.Free;
    Src.Free;
  end;
end;

// The first line of each component's right-click menu.
procedure TestDesignTitles;
var
  S : TvgScene;
  L : TvgSceneLoader_OBJ;
  T : TvgToolManager;
begin
  Writeln('Design titles');
  S := TvgScene.Create(nil);
  L := TvgSceneLoader_OBJ.Create(nil);
  T := TvgToolManager.Create(nil);
  try
    Check('scene', vgDesignTitle(S) = 'Vulkan Graphics Scene (c) Datavis', True);
    Check('OBJ loader', vgDesignTitle(L) = 'Vulkan Graphics Scene Loader OBJ (c) Datavis', True);
    Check('tool manager', vgDesignTitle(T) = 'Vulkan Graphics Tool Manager (c) Datavis', True);
    Check('nil', vgDesignTitle(nil) = 'Vulkan Graphics (c) Datavis', True);
  finally
    T.Free;
    L.Free;
    S.Free;
  end;
end;

begin
  RegisterClasses([TvgScene, TvgSceneLoader_OBJ]);
  try
    TestSceneAndLinker;
    TestToolManager;
    TestRenderer;
    TestDevices;
    TestLoader;
    TestNoDisplace;
    TestNotWhenRunningOrLoading;
    TestDesignTitles;
  except
    on E: Exception do
    begin
      Writeln('  FAIL unexpected ', E.ClassName, ': ', E.Message);
      Inc(Failures);
    end;
  end;

  Writeln;
  if Failures = 0 then
    Writeln('ALL PASSED')
  else
    Writeln(Format('%d FAILED', [Failures]));
  ExitCode := Ord(Failures > 0);
end.
