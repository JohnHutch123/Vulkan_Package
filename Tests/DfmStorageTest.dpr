program DfmStorageTest;

{$APPTYPE CONSOLE}

{ What a DFM keeps, without a Vulkan device.

  Enabling the components at design time fills in state that is worked out
  again on every enable.  Saved in the DFM, it was read back at run time and
  used as it stood - on another GPU, or after the settings changed.  This
  checks that such state is no longer saved, and that what an older DFM
  holds is ignored:

    - a render pass's built structure (attachments, subpasses, dependencies)
      is saved only when StoreStructure is True, and one read from an older
      DFM without it is dropped on load;
    - an extension's or layer's mode is saved only when the user set it, not
      when a component set it itself (screen, validation, descriptor
      indexing...);
    - a scene's SceneState is never saved, and a state in an older DFM is
      ignored, so a loaded scene starts SS_READY;
    - a renderer's global view-projection and lights descriptors, read back
      from a DFM with their type but no data, get their data again when
      validated (binding 0 was left unwritten: "Descriptor array has an
      unwritten slot at index 0 (binding 0)"); so do the shadow matrix and
      map, at bindings 3 and 4, the map one texel until Shadows is on;
    - a render device publishes its own Extensions and Layers, so the
      Object Inspector shows them and the DFM keeps the user's modes, and
      the items read back know the device that owns them. }

uses
  System.SysUtils,
  System.Classes,
  System.TypInfo,
  Vulkan,
  Vulkan_Components_Lookups,
  Vulkan_Components,
  Vulkan_Components_Descriptors,      // TvgDescriptorArray_ShadowMap
  Vulkan_Components_Scene_Renderer;   // TvgScene

type
  TExtensionAccess = class(TvgExtension);
  TLayerAccess     = class(TvgLayer);
  TEngineAccess    = class(TvgRenderEngine);

var
  Failures : Integer = 0;

procedure Check(const Name: string; Got, Expect: Boolean);
begin
  if Got = Expect then
    Writeln(Format('  ok   %-58s %s', [Name, BoolToStr(Got, True)]))
  else
  begin
    Writeln(Format('  FAIL %-58s got %s expected %s',
      [Name, BoolToStr(Got, True), BoolToStr(Expect, True)]));
    Inc(Failures);
  end;
end;

// The component as DFM text.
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

// Read DFM text into C.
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
procedure TestRenderPassStructure;
var
  Linker  : TvgLinker;
  RP, RP2 : TvgRenderPass;
  A       : TvgAttachment;
  S       : string;
begin
  Writeln('--- render pass structure ---');

  Linker := TvgLinker.Create(nil);
  RP     := TvgRenderPass.Create(nil);
  RP2    := TvgRenderPass.Create(nil);
  try
    RP.Linker := Linker;
    A := RP.Attachments.Add;
    A.AttachType := atDepthStencil;
    A.Name := 'Depth_Saved';
    RP.SubPasses.Add;
    RP.Linker := nil;          // an unnamed linker can't be written as a reference

    Check('StoreStructure defaults to False', RP.StoreStructure, False);
    S := AsText(RP);
    Check('built structure: no attachments saved', Has(S, 'Depth_Saved'), False);
    Check('built structure: no subpasses saved', Has(S, 'SubPasses'), False);

    RP.StoreStructure := True;
    S := AsText(RP);
    Check('StoreStructure: attachments saved', Has(S, 'Depth_Saved'), True);
    Check('StoreStructure: saved as True', Has(S, 'StoreStructure = True'), True);

    FromText(RP2, S);
    Check('StoreStructure: read back with its attachment', RP2.Attachments.Count = 1, True);
    Check('StoreStructure: read back with its subpass', RP2.SubPasses.Count = 1, True);

    // An older DFM: the structure without StoreStructure.
    S := StringReplace(S, 'StoreStructure = True', '', []);
    RP2.ClearStructure;
    RP2.StoreStructure := False;
    FromText(RP2, S);
    Check('older DFM: attachments dropped on load', RP2.Attachments.Count = 0, True);
    Check('older DFM: subpasses dropped on load', RP2.SubPasses.Count = 0, True);
  finally
    RP2.Free;
    RP.Free;
    Linker.Free;
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------
procedure TestExtensionModes;
var
  Inst, Inst2 : TvgInstance;
  ECode, EUser: TvgExtension;
  LCode, LUser: TvgLayer;
  S           : string;
begin
  Writeln('--- extension and layer modes ---');

  Inst  := TvgInstance.Create(nil);
  Inst2 := TvgInstance.Create(nil);
  try
    ECode := Inst.Extensions.Add;
    TExtensionAccess(ECode).fExtMode := VGE_MUST_HAVE;     // as SetUpExtensions does
    EUser := Inst.Extensions.Add;
    EUser.ExtMode := VGE_OPTIONAL;                         // as the Object Inspector does

    LCode := TvgLayer(Inst.Layers.Add);
    TLayerAccess(LCode).fLayerMode := VGL_MUST_HAVE;       // as SetUpValidationLayers does
    LUser := TvgLayer(Inst.Layers.Add);
    LUser.LayerMode := VGL_OPTIONAL;

    S := AsText(Inst);
    Check('extension mode set by code: not saved', Has(S, 'VGE_MUST_HAVE'), False);
    Check('extension mode set by the user: saved', Has(S, 'ExtMode = VGE_OPTIONAL'), True);
    Check('layer mode set by code: not saved', Has(S, 'VGL_MUST_HAVE'), False);
    Check('layer mode set by the user: saved', Has(S, 'LayerMode = VGL_OPTIONAL'), True);

    FromText(Inst2, S);
    Check('read back: two extensions', Inst2.Extensions.Count = 2, True);
    if Inst2.Extensions.Count = 2 then
    begin
      Check('read back: code mode is not required',
            Inst2.Extensions.Items[0].ExtMode = VGE_NOT_REQUIRED, True);
      Check('read back: user mode kept',
            Inst2.Extensions.Items[1].ExtMode = VGE_OPTIONAL, True);
    end;
    // a user mode read back is still the user's, so it is saved again
    Check('saved again: user mode still saved',
          Has(AsText(Inst2), 'ExtMode = VGE_OPTIONAL'), True);
  finally
    Inst2.Free;
    Inst.Free;
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------
procedure TestDeviceExtensions;
var
  Dev, Dev2 : TvgScreenRenderDevice;
  E         : TvgExtension;
  L         : TvgLayer;
  S         : string;
begin
  Writeln('--- render device extensions and layers ---');

  Check('screen device publishes Extensions', IsPublishedProp(TvgScreenRenderDevice, 'Extensions'), True);
  Check('screen device publishes Layers', IsPublishedProp(TvgScreenRenderDevice, 'Layers'), True);
  Check('logical device publishes Extensions', IsPublishedProp(TvgLogicalDevice, 'Extensions'), True);

  Dev  := TvgScreenRenderDevice.Create(nil);
  Dev2 := TvgScreenRenderDevice.Create(nil);
  try
    E := Dev.Extensions.Add;
    TExtensionAccess(E).fExtMode := VGE_MUST_HAVE;         // as SetUpScreenExtensions does
    E := Dev.Extensions.Add;
    E.ExtMode := VGE_OPTIONAL;                             // as the Object Inspector does
    L := TvgLayer(Dev.Layers.Add);
    L.LayerMode := VGL_OPTIONAL;

    S := AsText(Dev);
    Check('device: extension mode set by code not saved', Has(S, 'VGE_MUST_HAVE'), False);
    Check('device: extension mode set by the user saved', Has(S, 'ExtMode = VGE_OPTIONAL'), True);
    Check('device: layer mode set by the user saved', Has(S, 'LayerMode = VGL_OPTIONAL'), True);

    FromText(Dev2, S);
    Check('device read back: two extensions', Dev2.Extensions.Count = 2, True);
    Check('device read back: one layer', Dev2.Layers.Count = 1, True);
    if Dev2.Extensions.Count = 2 then
    begin
      Check('device read back: user mode kept',
            Dev2.Extensions.Items[1].ExtMode = VGE_OPTIONAL, True);
      Check('device read back: extension owned by the device',
            Dev2.Extensions.Items[1].vgOwner = Dev2, True);
    end;
    if Dev2.Layers.Count = 1 then
      Check('device read back: layer owned by the device',
            Dev2.Layers.Items[0].vgOwner = Dev2, True);
  finally
    Dev2.Free;
    Dev.Free;
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------
procedure TestSceneState;
var
  Scene : TvgScene;
  S     : string;
begin
  Writeln('--- scene state ---');

  Scene := TvgScene.Create(nil);
  try
    Scene.Name := 'Scene1';
    Scene.SceneState := SS_LOADING;
    S := AsText(Scene);
    Check('SceneState not saved', Has(S, 'SceneState'), False);

    // An older DFM saved while a load was under way.
    Scene.SceneState := SS_READY;
    FromText(Scene, 'object Scene1: TvgScene' + sLineBreak +
                    '  SceneState = SS_LOADING' + sLineBreak +
                    'end');
    Check('older DFM state ignored: SS_READY', Scene.SceneState = SS_READY, True);
  finally
    Scene.Free;
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------
function SlotZeroFilled(Eng: TvgRenderEngine; const aName: string): Boolean;
var
  DI : TvgDescriptorItem;
begin
  DI := Eng.GlobalRes.GetDescriptorItem(aName);
  Result := Assigned(DI) and Assigned(DI.Descriptor) and
            Assigned(DI.Descriptor.DescriptorData[0]);
end;

function HasItem(Eng: TvgRenderEngine; const aName: string): Boolean;
begin
  Result := Assigned(Eng.GlobalRes.GetDescriptorItem(aName));
end;

procedure TestGlobalDescriptors;
var
  Eng, Eng2 : TvgRenderEngine;
  Bin       : TMemoryStream;
begin
  Writeln('--- renderer global descriptors ---');

  Eng  := TvgRenderEngine.Create(nil);
  Eng2 := TvgRenderEngine.Create(nil);
  Bin  := TMemoryStream.Create;
  try
    TEngineAccess(Eng).ValidateViewProjectionDescriptor;
    TEngineAccess(Eng).ValidateLightsDescriptor;
    Check('set up: view-projection has data', SlotZeroFilled(Eng, GlobalViewProjectDescriptor), True);
    Check('set up: lights has data', SlotZeroFilled(Eng, GlobalLightsDescriptor), True);

    Bin.WriteComponent(Eng);
    Bin.Position := 0;
    Bin.ReadComponent(Eng2);

    Check('read back: view-projection item there', HasItem(Eng2, GlobalViewProjectDescriptor), True);
    Check('read back: lights item there', HasItem(Eng2, GlobalLightsDescriptor), True);
    Check('read back: view-projection has no data yet', SlotZeroFilled(Eng2, GlobalViewProjectDescriptor), False);

    TEngineAccess(Eng2).ValidateViewProjectionDescriptor;
    TEngineAccess(Eng2).ValidateLightsDescriptor;
    Check('validated: view-projection has data', SlotZeroFilled(Eng2, GlobalViewProjectDescriptor), True);
    Check('validated: lights has data', SlotZeroFilled(Eng2, GlobalLightsDescriptor), True);

    // What TvgRenderEngine.SetEnabled now runs.  Bindings are not streamed,
    // so a renderer read from a DFM only has the lights at binding 2 (where
    // the OBJ fragment shaders read them) once its globals are validated.
    TEngineAccess(Eng2).VaildateGlobalResources;
    Check('global validation: lights at binding 2',
      HasItem(Eng2, GlobalLightsDescriptor) and
      (Eng2.GlobalRes.GetDescriptorItem(GlobalLightsDescriptor).Descriptor.Binding = GlobalBindingLights), True);
    Check('global validation: lights visible to the fragment stage',
      (Eng2.GlobalRes.GetDescriptorItem(GlobalLightsDescriptor).Descriptor.StageFlags and
       TVkShaderStageFlags(VK_SHADER_STAGE_FRAGMENT_BIT)) <> 0, True);
    Check('global validation: view-projection at binding 0',
      Eng2.GlobalRes.GetDescriptorItem(GlobalViewProjectDescriptor).Descriptor.Binding = GlobalBindingViewProject, True);

    // The shadow's two, read by every OBJ fragment shader whether Shadows
    // is on or not.
    Check('global validation: shadow matrix has data', SlotZeroFilled(Eng2, GlobalShadowDescriptor), True);
    Check('global validation: shadow matrix at binding 3',
      HasItem(Eng2, GlobalShadowDescriptor) and
      (Eng2.GlobalRes.GetDescriptorItem(GlobalShadowDescriptor).Descriptor.Binding = GlobalBindingShadow), True);
    Check('global validation: shadow map has data', SlotZeroFilled(Eng2, GlobalShadowMapDescriptor), True);
    Check('global validation: shadow map at binding 4',
      HasItem(Eng2, GlobalShadowMapDescriptor) and
      (Eng2.GlobalRes.GetDescriptorItem(GlobalShadowMapDescriptor).Descriptor.Binding = GlobalBindingShadowMap), True);
    Check('global validation: shadow map is a compare-sampled depth map',
      Eng2.GlobalRes.GetDescriptorItem(GlobalShadowMapDescriptor).Descriptor is TvgDescriptorArray_ShadowMap, True);
    Check('shadows off: the map is one texel',
      TvgDescriptorArray_ShadowMap(Eng2.GlobalRes.GetDescriptorItem(GlobalShadowMapDescriptor).Descriptor)
        .ShadowMapData[0].MapSize = 1, True);
    Eng2.Shadows := True;
    Check('shadows on: the map is ShadowMapSize across',
      TvgDescriptorArray_ShadowMap(Eng2.GlobalRes.GetDescriptorItem(GlobalShadowMapDescriptor).Descriptor)
        .ShadowMapData[0].MapSize = Eng2.ShadowMapSize, True);
    Check('shadows on: still at bindings 3 and 4',
      (Eng2.GlobalRes.GetDescriptorItem(GlobalShadowDescriptor).Descriptor.Binding = GlobalBindingShadow) and
      (Eng2.GlobalRes.GetDescriptorItem(GlobalShadowMapDescriptor).Descriptor.Binding = GlobalBindingShadowMap), True);
  finally
    Bin.Free;
    Eng2.Free;
    Eng.Free;
  end;
  Writeln;
end;

begin
  try
    TestRenderPassStructure;
    TestExtensionModes;
    TestDeviceExtensions;
    TestSceneState;
    TestGlobalDescriptors;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      Inc(Failures);
    end;
  end;

  if Failures = 0 then
    Writeln('ALL CHECKS PASSED')
  else
    Writeln(Format('%d CHECK(S) FAILED', [Failures]));

  ExitCode := Ord(Failures <> 0);
end.
