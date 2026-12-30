unit VulkanTestMF;

interface

{$INCLUDE VulkanPackage.inc}

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs,
  Vcl.StdCtrls, Vcl.ComCtrls,  Vcl.Buttons, Vcl.ExtCtrls,
  Generics.Collections,
  Generics.Defaults,
  System.IOUtils,
  System.Math,
  Vulkan,
  PasVulkan.Math,{PasVulkan.Application,}
  PasVulkan.Math.Double,
  Vulkan_Components_Lookups,
  Vulkan_Components,
  Vulkan_WindowVCL ,
  Vulkan_Render_Tests,
  Vulkan_Components_Descriptors,
  Vulkan_Renderer_Single,
  Vulkan_Components_Scene_Renderer,
  Vulkan_Components_DataStore,
  Vulkan_Components_Camera,
  Vulkan_SceneLoaders,
  Vulkan_Loader_OBJ,
  Vulkan_SkyBox,
  Vulkan_FirstPerson,
  Vulkan_StereoViewer,
  VulkanTestDM;

type
  TTestVulkan = class(TForm)
    StatusBar1: TStatusBar;
    OpenDialog1: TOpenDialog;
    SkyTimer: TTimer;
    Button1: TButton;
    Button2: TButton;
    Button3: TButton;
    Button4: TButton;
    Button5: TButton;
    BitBtn1: TBitBtn;
    BitBtn2: TBitBtn;
    WType: TRadioGroup;
    ValidationCB: TCheckBox;
    Button6: TButton;
    Button7: TButton;
    LoadFileBtn: TButton;
    Button8: TButton;
    DeviceSel: TRadioGroup;
    TestRB: TRadioGroup;
    DBCB: TCheckBox;
    MSAACB: TCheckBox;
    SelectionCB: TCheckBox;
    ThreadC: TEdit;
    SceneResetCB: TCheckBox;
    RenderTargetRB: TRadioGroup;
    RenderPathRB: TRadioGroup;
    RotateCB: TCheckBox;
    Button10: TButton;
    BitBtn3: TBitBtn;
    TestRead: TRadioGroup;
    SkyRB: TRadioGroup;
    SkyUpRB: TRadioGroup;
    NavRB: TRadioGroup;
    MessagesTxt: TMemo;
    Panel1: TPanel;
    FPBox: TGroupBox;
    SpeedLbl: TLabel;
    EyeLbl: TLabel;
    StepLbl: TLabel;
    SpeedEd: TEdit;
    EyeEd: TEdit;
    StepEd: TEdit;
    FloatCB: TCheckBox;
    StereoLbl: TLabel;
    StereoDepthLbl: TLabel;
    StereoCB: TComboBox;
    StereoDepthEd: TEdit;

    procedure Button1Click(Sender: TObject);
    procedure Button2Click(Sender: TObject);
    procedure Button4Click(Sender: TObject);
    procedure Button3Click(Sender: TObject);
    procedure Button5Click(Sender: TObject);
    procedure BitBtn1Click(Sender: TObject);
    procedure BitBtn2Click(Sender: TObject);
    procedure Button10Click(Sender: TObject);
    procedure Button6Click(Sender: TObject);
    procedure vgWindowLink1RenderPassBuild(Sender: TvgRenderPass);
    procedure Button7Click(Sender: TObject);
    procedure Button8Click(Sender: TObject);
    procedure LoadFileBtnClick(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormDestroy(Sender: TObject);
    procedure MSAACBClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure BitBtn3Click(Sender: TObject);
    procedure Panel1MouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure SkyRBClick(Sender: TObject);
    procedure SkyTimerTimer(Sender: TObject);
    procedure NavRBClick(Sender: TObject);
    procedure FPSettingsChange(Sender: TObject);
    procedure StereoChange(Sender: TObject);
  private
    { Private declarations }
    fInstance : TvgInstance;
    fPhysicalDevice   : TvgPhysicalDevice;
    fScreenDevice     : TvgScreenRenderDevice;
    fLinker  : TvgLinker;

    fVCLWin   : TvgWindowVCL ;
    fGP       : TvgGraphicPipeline;
    fRenderer   : TvgRenderEngine;
    fScene      : TvgScene;
    fToolManager : TvgToolManager;

    fMSAASample : TvgSampleCountFlagBits;

    fEditShadersReady : Boolean;

    // Fly mode: the eye's position and the speed, in the status bar.
    procedure FlyMoved(Sender: TObject);
    // Walk: a step was refused - shown after the position.
    procedure FlyBlocked(Sender: TObject);
    // The First person box from the controller, without firing its OnChange.
    procedure ShowFPSettings;

    // Pushes the Delaunay group's controls into fDelaunay: layer visibility
    // (a layer ticked for the first time is built), Z or W, and the interval.
    // Builds the shaders the scene's lines edit layer and preview draw with.

  public
    { Public declarations }

  //  Procedure HandleMsg(const aLabel:String; const ThreadCount : Integer; const aMsgCount:Integer) ;
  end;

var
  TestVulkan: TTestVulkan;

implementation

{$R *.dfm}

function IsRenderDocActive: Boolean;
type
  PRENDERDOC_API_1_6_0 = Pointer;

  TRenderDocGetAPI = function(version: Integer; out outAPIPointers: Pointer): Integer; cdecl;

const
  RENDERDOC_API_VERSION_1_6_0 = 10600; // Matches RenderDoc header

var
  LibHandle: HMODULE;
  GetAPI: TRenderDocGetAPI;
  ApiPtr: Pointer;

begin
  Result := False;

  // Try to get handle to already-injected renderdoc.dll
  LibHandle := GetModuleHandle('renderdoc.dll');
  if LibHandle = 0 then
    Exit; // Not injected

  @GetAPI := GetProcAddress(LibHandle, 'RENDERDOC_GetAPI');
  if not Assigned(GetAPI) then
    Exit;

  ApiPtr := nil;
  if GetAPI(RENDERDOC_API_VERSION_1_6_0, ApiPtr) = 1 then
    Result := ApiPtr <> nil;
end;



procedure TTestVulkan.BitBtn1Click(Sender: TObject);
begin
  // if assigned(fScene) then
  //    fScene.ClearScene;


   If assigned(fInstance) then
   Begin
     fInstance.BuildAllExtensionsAndLayers;

     fInstance.Active:=False;
   End;

  MessagesTxt.lines.add(DebugString);
  DebugString := '';


end;

procedure TTestVulkan.BitBtn2Click(Sender: TObject);
begin

  Assert(assigned(fVCLWin),'fVCLWin not defined');
  fVCLWin.SetBounds(fVCLWin.Left, fVCLWin.Top, fVCLWin.Width+10, fVCLWin.Height+5);
end;

procedure TTestVulkan.BitBtn3Click(Sender: TObject);
var
  DS: TvgObjectStore;
  Scene : TvgScene;

  Obj, Obj1, Obj2 : TvgObject;
 // ObjIndex: Integer;
//  VertexSetIndex, IndexSetIndex: Integer;
//  vBinding, iBinding, idxBinding: Cardinal;
//  vIndex, instIndex, triIndex: Integer;
//  gHeader: string;

 // V3 : TvgVector3S;
 // V4 : TvgVector4S;

//  ObjHigh,ObjLow : Longword;
//  ObjPtr         : Uint64;

begin

  Scene:= TvgScene.create(nil);
  Scene.Load_Begin;

  DS := TvgObjectStore.Create(nil);
  If not Scene.AddDataStore(DS) then
  Begin
    DS.free;
    Scene.free;
    exit;
  End;

Case TestRead.ItemIndex of
     0:;
     1:Begin
              // NOTE: InitializeVulkan requires your pasVulkan device/queue/command-pool objects.
              // DS.InitializeVulkan(MyDevice, MyTransferQueue, MyCommandPool);

                   DS.Topology     := TRIANGLE_LIST;
                //   DS.IncInstance  := True;
                //   DS.InitializeIndexBuffer(itUInt32);

                    DS.SetUpVertexAttributes( [vdtPosition, vdtColor]);
                //    DS.AddInstanceAttributes( [idtObjID]);

                  Obj := DS.AddObject(True);

                    // Define vertex attributes for the vertex binding: position (loc0) + color (loc1)
                   // DS.AddVertexAttributes(vBinding, [vdtPosition, vdtColor], [0, 1]);
                //    If Obj.AddInstance<>-1 then
                //       Obj.SetInstanceObjID(99,98)  ;

                    // Define instance attributes for the object's instance binding: objID + instance color
                    // objID uses uvec2 (two uints) at location 2, color at location 3

                    // Allocate vertex storage and instance storage for this object's bindings
                    Obj.AllocateVertices( 6);    // 6 vertices for 2 triangles

                    // Initialize index buffer type and allocate indices for the index binding
                //    Obj.AllocateIndices( 6); // two triangles

                    If Obj.IncCurrentVertex then
                    Begin
                      Obj.SetVertexPosition( 0.0,-0.5,0.1) ;
                      Obj.SetVertexColor( 1.0, 0.0, 0.0) ;
                    End;

                    If Obj.IncCurrentVertex then
                    Begin
                    Obj.SetVertexPosition( 0.5,0.5,0.1) ;
                    Obj.SetVertexColor( 0.0,1.0,0.0) ;
                    End;

                    If Obj.IncCurrentVertex then
                    Begin
                    Obj.SetVertexPosition(-0.5,0.5,0.1) ;
                    Obj.SetVertexColor( 0.0,0.0,1.0) ;
                    End;

                    If Obj.IncCurrentVertex then
                    Begin
                    Obj.SetVertexPosition( 0.0,-0.5,0.1) ;
                    Obj.SetVertexColor( 1.0, 0.0, 0.0) ;
                    End;

                    If Obj.IncCurrentVertex then
                    Begin
                    Obj.SetVertexPosition( 0.5,0.5,0.1) ;
                    Obj.SetVertexColor( 0.0,1.0,0.0) ;
                    End;

                    If Obj.IncCurrentVertex then
                    Begin
                    Obj.SetVertexPosition(-0.5,0.5,0.1) ;
                    Obj.SetVertexColor( 0.0,0.0,1.0) ;
                    End;

                    Obj.AddIndex(0, 1, 2)  ;
                    Obj.AddIndex(2, 3, 0)  ;

                     MessagesTxt.Clear;
           (*

                    MessagesTxt.Clear;
                    MessagesTxt.Lines.Add(Format('Object example prepared: object index = %d',[ ObjIndex]));
                    MessagesTxt.Lines.Add(Format('Vertex binding = %d  Instance binding = %d Index binding = %d', [ Obj.VertexBinding,
                                                                                                                    Obj.InstanceBinding,
                                                                                                                    Obj.IndexBinding]));
                    MessagesTxt.Lines.Add(Format('Vertex count for binding: %d',   [DS.GetCount(Obj.VertexBinding)]));
                    MessagesTxt.Lines.Add(Format('Instance count for binding: %d', [DS.GetCount(Obj.InstanceBinding)]));
                    MessagesTxt.Lines.Add(Format('Index count for binding: %d',    [DS.GetIndexCount(Obj.IndexBinding)]));

                    gHeader := #10+#13+'GLSL Header for Data Store'+#10+#13;
                    gHeader := gHeader + #10+#13+ DS.WriteGLSLHeader;

                    MessagesTxt.Lines.Add('***********');
                    MessagesTxt.Lines.Add(gHeader);
                    MessagesTxt.Lines.Add('***********');

                    MessagesTxt.Lines.Add('------');
                    MessagesTxt.Lines.Add('');
                    DumpBindingDebug(DS,  MessagesTxt.Lines);
             *)
     End;
     2:Begin  //multiple object and index use

               //      DS := TvgObjectStore.Create;
                     DS.Topology     := TRIANGLE_LIST;
                 //    DS.InstanceDataON  := true;
                      //
                     DS.BaseVertName := 'TestTextureRect';
                     DS.BaseFragName := 'TestTextureRect';
                     DS.PrebuiltShaderVariants := True;   // Double / Pick variants

                      DS.SetUpVertexAttributes( [vdtPosition, vdtColor]);
                      DS.SetUpInstanceAttributes( [idtObjID]);

                      Obj1 := DS.AddObject(True);
                      Obj2 := DS.AddObject(True);


                      // Allocate vertex storage and instance storage for this object's bindings
                      Obj1.AllocateVertices( 4);
                      Obj2.AllocateVertices( 4);    //set fCurrentvertex to -1

                   //obj1

                      Obj1.CurrentVertex := 0 ;
                      Obj1.SetVertexPosition(-0.75,-0.75,0.2);
                      Obj1.SetVertexColor(1.0,0.0,0.0);

                      Obj1.CurrentVertex := 1 ;
                        Obj1.SetVertexPosition(0.75,-0.75,0.22);
                        Obj1.SetVertexColor(0.0,1.0,0.0);


                      Obj1.CurrentVertex :=2 ;
                        Obj1.SetVertexPosition(0.75,0.75,0.25);
                        Obj1.SetVertexColor(0.0, 0.0, 1.0);


                      Obj1.CurrentVertex :=3 ;

                        Obj1.SetVertexPosition(-0.75,0.75,0.18);
                        Obj1.SetVertexColor(0.0,1.0,0.0);


                      Obj1.AddIndex(0, 1, 2);
                      Obj1.AddIndex(2, 3, 0);

                 //obj2
                      If Obj2.IncCurrentVertex then
                      Begin
                        Obj2.SetVertexPosition(0.0,-1.0,0.52);
                        Obj2.SetVertexColor(1.0,0.0,0.0);
                      End;

                      If Obj2.IncCurrentVertex then
                      Begin
                        Obj2.SetVertexPosition(1.0,0.0,0.55);
                        Obj2.SetVertexColor(0.0,1.0,0.0);
                      End;

                      If Obj2.IncCurrentVertex then
                      Begin
                        Obj2.SetVertexPosition(0.0,1.0,0.48);
                        Obj2.SetVertexColor(0.0,0.0,1.0);
                      End;

                      If Obj2.IncCurrentVertex then
                      Begin
                        Obj2.SetVertexPosition(-1.0,0.0,0.52);
                        Obj2.SetVertexColor(0.0,1.0,0.0);
                      End;

                      Obj2.AddIndex(0, 1, 2);
                      Obj2.AddIndex(2, 3, 0);

                     MessagesTxt.Clear;

             (*
                    MessagesTxt.Clear;
                    MessagesTxt.Lines.Add('*********Object 1 ***********');
                    MessagesTxt.Lines.Add(Format('Object example prepared: object index = %d',[ ObjIndex]));
                    MessagesTxt.Lines.Add(Format('Vertex binding = %d  Instance binding = %d Index binding = %d', [ Obj1.VertexBinding,
                                                                                                                    Obj1.InstanceBinding,
                                                                                                                    Obj1.IndexBinding]));
                    MessagesTxt.Lines.Add(Format('Vertex count for binding: %d',   [DS.GetCount(Obj1.VertexBinding)]));
                    MessagesTxt.Lines.Add(Format('Instance count for binding: %d', [DS.GetCount(Obj1.InstanceBinding)]));
                    MessagesTxt.Lines.Add(Format('Index count for binding: %d',    [DS.GetIndexCount(Obj1.IndexBinding)]));

                    MessagesTxt.Lines.Add('********Object 2 ************');

                    MessagesTxt.Lines.Add(Format('Object example prepared: object index = %d',[ ObjIndex]));
                    MessagesTxt.Lines.Add(Format('Vertex binding = %d  Instance binding = %d Index binding = %d', [ Obj2.VertexBinding,
                                                                                                                    Obj2.InstanceBinding,
                                                                                                                    Obj2.IndexBinding]));
                    MessagesTxt.Lines.Add(Format('Vertex count for binding: %d',   [DS.GetCount(Obj2.VertexBinding)]));
                    MessagesTxt.Lines.Add(Format('Instance count for binding: %d', [DS.GetCount(Obj2.InstanceBinding)]));
                    MessagesTxt.Lines.Add(Format('Index count for binding: %d',    [DS.GetIndexCount(Obj2.IndexBinding)]));

                    gHeader := #10+#13+'GLSL Header for Data Store'+#10+#13;
                    gHeader := gHeader + #10+#13+ DS.WriteGLSLHeader;

                    MessagesTxt.Lines.Add('***********');
                    MessagesTxt.Lines.Add(gHeader);
                    MessagesTxt.Lines.Add('***********');

                    MessagesTxt.Lines.Add('------');
                    MessagesTxt.Lines.Add('');

                    DumpBindingDebug(DS,  MessagesTxt.Lines);
              *)


     end;

  End;   //case

  Scene.Load_End;

  Scene.ClearScene;

  Scene.Free;

end;








procedure TTestVulkan.Button10Click(Sender: TObject);
begin
  If not assigned(fScene) then exit;

  fScene.ClearScene;


  MessagesTxt.Clear;

  MessagesTxt.Lines.add('Test Scene Unloaded');


 // Button6Click(nil);

end;

procedure TTestVulkan.Button1Click(Sender: TObject);
  Var
   //    I,L : Integer;

       TC:Integer;
    Procedure RunComponentTests(aComp:TvgBaseComponent);
    Begin
        aComp.Active := True;
        aComp.Active := False;
      (*

    //    aComp.Designing := True;
        aComp.Active    := True;
        aComp.Active    := False;
      *)
      Try
      //  aComp.Active    := True;
      //  aComp.Active    := False;
      Except
         On E:Exception do
           aComp.active := False;
      End;
    End;

begin
    WType.Enabled:=False;
    Assert(not assigned(fInstance), 'Instance already created');

    fInstance := TvgInstance.Create(self);
    fInstance.MemAllocation := VG_VULKAN_MANAGE;
    fInstance.Validation    := ValidationCB.Checked;
    fInstance.APIVersion    := VG_API_VERSION_1_3;
    fInstance.DescriptorIndexing  := True;

    //testing
  //  RunComponentTests(fInstance);

    fPhysicalDevice := TvgPhysicalDevice.Create(self);
    fPhysicalDevice.Instance := fInstance;

    fPhysicalDevice.DeviceSelect := vgdsIndex;
    fPhysicalDevice.DeviceIndex  := DeviceSel.ItemIndex;

 //   RunComponentTests(fInstance);


    fScreenDevice := TvgScreenRenderDevice.create(nil);
    fScreenDevice.PhysicalDevice := fPhysicalDevice;

    //Ask the device for the dynamic rendering feature either way: the
    //renderer's RenderingMode below picks the path.
    fScreenDevice.DynamicRenderingON := True;
 (*
    fInstance.BuildALLEXtensions;
    fInstance.BuildALLLayers;

    fScreenDevice.BuildALLExtensions;
    fScreenDevice.BuildALLLayers;

    fScreenDevice.BuildAllFeatures;
 *)
 //   RunComponentTests(fInstance);

    fLinker  := TvgLinker.Create(self);

    fLinker.MsgON            := True;

    fLinker.HUDEnabled := True;
    fLinker.HUDPanelOpaque := True;

    fLinker.ScreenDevice  := fScreenDevice;;   //add winlink here to trigger RenderToScreen

  //  fLinker.BuildFeaturesStructure;

  //  RunComponentTests(fInstance);

    Case WType.ItemIndex of
       0:Begin
          fVCLWin        := TvgWindowVCL.Create(self) ;

          fVCLWin.Parent := Self;
          fVCLWin.Align :=alClient;
          fVCLWin.Top    := 40;
          fVCLWin.Left   := 500;
          fVCLWin.Width  := 600;
          fVCLWin.Height := 600;
          fVCLWin.Color  := clBlack;

          fVCLwin.Cursor := crCross;

          fLinker.WindowIntf := fVCLWin;


       end;
       1:Begin
       //   fSDL2Win  := TvgSDL2Window.Create(self);

        //  fSurface.WindowIntf := fSDL2Win;
       End;
    End;


 //  RunComponentTests(fInstance);



    case RenderTargetRB.ItemIndex of
       0: fLinker.RenderTarget     := RT_SCREEN;
       1: Begin
           fLinker.RenderTarget    := RT_FRAME;
         //  fLinker.FrameResolution := 1;   //any thing larger than one slows frame prepare down significantly
       End;
    end;


    fRenderer   := TvgRenderEngine_Single.create(self);

    fRenderer.Linker                := fLinker;
    fRenderer.SelectMode            := smStorageBuffer;
    fRenderer.RenderPass.MSAASample := fMSAASample;
    fRenderer.RenderPass.BufDepthON := DBCB.checked;
    fRenderer.ShaderUseDouble       := True;

    //Dynamic or Standard - chosen here, before anything is enabled.
    case RenderPathRB.ItemIndex of
      1: fRenderer.RenderingMode := rmStandard;
    else
      fRenderer.RenderingMode := rmDynamic;
    end;

    fVCLWin.VulkanLink   := fLinker;

    fRenderer.RenderPass.BuildStructure;


    fScene        := TvgScene.Create(self);
    fScene.Linker := fLinker;
 //   fScene.ScreenDevice := fScreenDevice;
    fRenderer.Scene := fScene;
    fScene.ConnectRenderEngine(fRenderer) ;

     fToolManager := TvgToolManager.Create(self);
     fToolManager.Linker:=fLinker;
     fToolManager.Scene := fScene;
     fToolManager.Renderer := fRenderer;
     fToolManager.ActionMode := TAM_CAMERA_ORBIT;
     fToolManager.FirstPerson.OnMoved := FlyMoved;
     fToolManager.FirstPerson.OnBlocked := FlyBlocked;
     ShowFPSettings;

    SkyRBClick(nil);    // the sky already chosen, for the new scene
    NavRBClick(nil);    // the navigation already chosen
    StereoChange(nil);  // and stereo

    MessagesTxt.Lines.add('Build Instance complete');
end;

procedure TTestVulkan.Button2Click(Sender: TObject);
  //Var I:Integer;
begin
  if assigned(fScene) then
  Begin
     fScene.ClearScene;
     FreeAndNil(fScene);
  End;

  If assigned(fInstance) and fInstance.Active then
     fInstance.Active:=False;

  If assigned(fRenderer) then
    FreeAndNil(fRenderer);

  if assigned(fGP) then
    FreeandNil(fGP);

  If assigned(fLinker) then
    FreeAndNil(fLinker);

  if assigned(fVCLWin) then
    FreeandNil(fVCLWin);

  If assigned(fPhysicalDevice) then
    FreeAndNil(fPhysicalDevice);

  If assigned(fInstance) then
    FreeAndNil(fInstance);

   WType.Enabled :=True;

end;

procedure TTestVulkan.Button3Click(Sender: TObject);
begin
  If not assigned( fInstance) then exit;
  fInstance.BuildALLLayers;


end;

procedure TTestVulkan.Button4Click(Sender: TObject);
  Var TC : Integer;

begin

Try
 //self.fRenderer.renderpass.


 MessagesTxt.lines.add('Activate Instancec')   ;

  If assigned(fInstance) then
    fInstance.Active := True;

  //The path actually in use: Dynamic falls back to Standard when the device
  //cannot do it.
  If assigned(fRenderer) and fRenderer.Active then
  Begin
    If fRenderer.ActiveRenderingMode = rmDynamic then
      MessagesTxt.Lines.Add('Render path: Dynamic (vkCmdBeginRendering)')
    else
      MessagesTxt.Lines.Add('Render path: Standard (VkRenderPass)');
  End;

  If assigned(fInstance) and fInstance.Validation and not fInstance.ValidationLayerActive then
    MessagesTxt.Lines.Add('Validation requested but the layer is not available to this process');

  If assigned(fInstance) and assigned(fInstance.SetupWarnings) then
    MessagesTxt.Lines.AddStrings(fInstance.SetupWarnings);

 MessagesTxt.lines.add('Test for RenderDoc')   ;

 If IsRenderDocActive then
    MessagesTxt.lines.add('RenderDoc is ACTIVE')
 else
     MessagesTxt.lines.add('RenderDoc is INACTIVE');

Finally
 MessagesTxt.Lines.add('Enable Instance completed');
End;

end;

procedure TTestVulkan.Button5Click(Sender: TObject);
begin
  If not assigned( fInstance) then exit;
  fInstance.BuildALLExtensions;

  If not assigned(fPhysicalDevice) then exit;

  fPhysicalDevice.PhysicalDeviceName := 'Intel(R) UHD Graphics';
  fPhysicalDevice.DeviceSelect   := vgdsName;

  fLinker.ScreenDevice.BuildALLExtensions;

end;

procedure TTestVulkan.Button6Click(Sender: TObject);
  // Var I:Integer;
   //    N:TvgBaseObjectStore;
begin
  if NOT assigned(fLinker) then  exit;

  MessagesTxt.lines.Clear;
  if not assigned(fLinker) then exit;


  If assigned(fRenderer) then
  Begin
    If SceneResetCB.Checked then
      fRenderer.FlagRebuildALLFrames;
    fRenderer.TriggerWindowRepaint;
  End;

      MessagesTxt.Lines.add('Trigger Draw');

end;

procedure TTestVulkan.Button7Click(Sender: TObject);
   Var SLT : TvgSceneLoaderStorer_test;
       ObjStr:TvgObjectStore;
       I:Integer;
  //     B:Cardinal;

begin
  If not assigned(fScene) then exit;


   fScene.ClearScene;


  case TestRB.ItemIndex of
      0 : Begin
            if assigned(fScene) then
            Begin


                MessagesTxt.Lines.add('Test Scene Loaded');
            End;
          end ;
   else
           Begin
                SLT := TvgSceneLoaderStorer_test.Create(self);
                SLT.Scene := fScene;

                SLT.Mode := TestRB.ItemIndex;

                SLT.LoadScene;

                If fScene.SceneData.Count>0 then
                  For I:=0 to  fScene.SceneData.Count-1 do
                  Begin
                    ObjStr:= fScene.SceneData.Items[I] ;
                    If assigned(ObjStr) then
                    Begin

                     // DumpBindingDebug(ObjStr,  MessagesTxt.Lines);

                    End;
                  End;


                FreeAndNil(SLT);



                MessagesTxt.Lines.add(Format('Test Scene Loaded #%d',[TestRB.ItemIndex]));

             //   MessagesTxt.lines.add(fScene.GetSceneGLSLHeaders);

           End;
  end; //case

  MessagesTxt.Lines.add('Scene loaded');

end;

procedure TTestVulkan.LoadFileBtnClick(Sender: TObject);
  Var Scene  : TvgScene;
      Camera : TvgCamera;
      BMin,
      BMax   : TpvVector3D;
      Aspect : Double;
      Warnings : TArray<String>;
      W      : String;
begin
  //the scene built by Build Instance, else the data module's
  Scene := fScene;
  If not assigned(Scene) and assigned(vgVulkanDataModule1) then
    Scene := vgVulkanDataModule1.vgScene1;
  If not assigned(Scene) then exit;

  //every registered scene loader
  OpenDialog1.Title  := 'Load Scene File';
  OpenDialog1.Filter := SceneLoaderDialogFilter;
  If not OpenDialog1.Execute then exit;

  Try
    vgLoadSceneFile(Scene, OpenDialog1.FileName, Warnings);   //loader chosen by extension
    For W in Warnings do
      MessagesTxt.Lines.Add('Warning: ' + W);
  Except
    On E: Exception do
    Begin
      MessagesTxt.Lines.Add('Load failed: ' + E.Message);
      exit;
    End;
  End;

  //frame what was loaded
  If (Scene = fScene) then
  Begin
    Camera := Scene.Cameras.GetActiveCamera;

    If Not assigned(Camera) then
    Begin
      Camera:= TvgCamera.create;

      Scene.Cameras.AddCamera('Main',Camera) ;
    End;

    // A new camera has the package's up: the sky's, if that was chosen.
    If assigned(Camera) and assigned(vgSkyBox(Scene, False)) then
      vgSkyBox(Scene, False).AlignCamera(Camera);

    If assigned(Camera) and Scene.GetDataBounds(BMin, BMax) then
    Begin
      Aspect := 1;
      If assigned(fVCLWin) and (fVCLWin.ClientHeight > 0) then
        Aspect := fVCLWin.ClientWidth / fVCLWin.ClientHeight;
      Camera.ZoomAll(BMin, BMax, Aspect);
    End;
  End
  else
    vgVulkanDataModule1.vgToolManager1.ZoomAll;

  If assigned(fToolManager) then

  MessagesTxt.Lines.Add('Scene file loaded: ' + OpenDialog1.FileName);

  // Fit one eye's view, and stereo to the new view's distance.
  If assigned(fLinker) and fLinker.StereoActive and assigned(fToolManager) then
    fToolManager.ZoomAll;
  StereoChange(nil);
end;

procedure TTestVulkan.Button8Click(Sender: TObject);
begin
  If assigned(fVCLWin) then  fVCLWin.Active:=True
end;

procedure TTestVulkan.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Button2Click(nil);
end;

procedure TTestVulkan.FormCreate(Sender: TObject);
begin
  fMSAASample := COUNT_08_BIT;//COUNT_01_BIT;
end;

procedure TTestVulkan.FormDestroy(Sender: TObject);
begin
 // If assigned(vgWindowVCL1) then
  //   vgWindowVCL1.Active:=False;
end;

procedure TTestVulkan.FormShow(Sender: TObject);
begin
 // vgWindowVCL1.Active:=True;

 ExecutableFolderPath:=  ExtractFilePath(application.exename);

 //SupportFolderEDT.text := ExecutableFolderPath;

 (*
 If AutoStartCB.Checked then
 Begin
   Button1Click(self);
   If assigned(fInstance) then
     fInstance.Active:=True;
 End;
 *)
end;

procedure TTestVulkan.MSAACBClick(Sender: TObject);
begin

  If MSAACB.Checked then
     fMSAASample := COUNT_08_BIT
  else
     fMSAASample := COUNT_01_BIT;

end;

procedure TTestVulkan.Panel1MouseMove(Sender: TObject; Shift: TShiftState; X,  Y: Integer);
begin
  //
end;

procedure TTestVulkan.SkyRBClick(Sender: TObject);
  Var Sky : TvgSkyBox;
begin
  If not assigned(fScene) then exit;

  // The sky is the scene's: it survives Load Scene and Clear Scene, and is
  // behind whatever they leave.  It needs the depth buffer (Depth Buffer ON).
  Sky := vgSkyBox(fScene);
  Case SkyRB.ItemIndex of
    1 : Sky.Mode := skmAuto;
    2 : Sky.Mode := skmDay;
    3 : Sky.Mode := skmNight;
    4 : Sky.Mode := skmEnvironment;    // the renderer's EnvironmentFile
  End;
  // For a model whose up axis is not the package's: Z up turns the sky's
  // ground to the XY plane.  The camera is turned with it, or the turned sky
  // would be seen side-on.
  Case SkyUpRB.ItemIndex of
    1 : Sky.UpAxis := skuYUp;
    2 : Sky.UpAxis := skuZUp;
  else
    Sky.UpAxis := skuWorld;
  End;
  Sky.AlignCamera;
  Sky.Visible := SkyRB.ItemIndex > 0;

  If Sky.Visible then
    MessagesTxt.Lines.Add(Format('Sky: sun azimuth %.1f elevation %.1f, day factor %.2f',
                                 [Sky.SunAzimuth, Sky.SunElevation, Sky.DayFactor]));
end;

procedure TTestVulkan.NavRBClick(Sender: TObject);
begin
  If not assigned(fToolManager) then exit;

  If NavRB.ItemIndex in [1, 2] then
  Begin
    If NavRB.ItemIndex = 2 then
      fToolManager.NavigationMode := nmWalk
    else
      fToolManager.NavigationMode := nmFly;
    // Keys reach the tool manager only while the 3D view has focus.
    If assigned(fVCLWin) and fVCLWin.CanFocus then
      fVCLWin.SetFocus;
    If NavRB.ItemIndex = 2 then
    Begin
      MessagesTxt.Lines.Add(Format('Walk: eye %.2f over the surface, steps up to %.2f, slopes to %.0f deg.',
                                   [fToolManager.FirstPerson.EyeHeight,
                                    fToolManager.FirstPerson.StepHeight,
                                    fToolManager.FirstPerson.MaxSlope]));
      If not fToolManager.FirstPerson.Grounded then
        MessagesTxt.Lines.Add('     No surface under the eye: walking keeps the height.');
    End
    else
      MessagesTxt.Lines.Add('Fly: Q E down/up.');
    MessagesTxt.Lines.Add('     W A S D / arrows move, Shift run, Ctrl slow,');
    MessagesTxt.Lines.Add('     left drag looks, right drag moves, wheel sets speed.');
    MessagesTxt.Lines.Add('     Click the 3D view first if the keys do nothing.');
    MessagesTxt.Lines.Add('     Speed, eye and step height: the First person box.');
    FlyMoved(nil);
  End
  else
  Begin
    fToolManager.NavigationMode := nmOrbit;
    StatusBar1.Panels[0].Text := '';
  End;
end;

procedure TTestVulkan.StereoChange(Sender: TObject);
  Var Cam     : TvgCamera;
      Percent : Double;
begin
  If not assigned(fLinker) then exit;

  // What the view looks at goes at the depth of the screen, and the eyes are
  // a share of that distance apart, so it suits a model of any size.
  If assigned(fToolManager) then
  Begin
    Cam := fToolManager.ActiveCamera;
    If assigned(Cam) and (Cam.Distance > 0) and
       TryStrToFloat(StereoDepthEd.Text, Percent) and (Percent >= 0) then
    Begin
      Cam.Stereo.Convergence   := Cam.Distance;
      Cam.Stereo.EyeSeparation := Cam.Distance * Percent / 100;
    End;
  End;

  Case StereoCB.ItemIndex of
    1 : fLinker.StereoLayout := slSideBySideFull;
    2 : fLinker.StereoLayout := slSideBySideHalf;
    3 : fLinker.StereoLayout := slTopBottom;
    4 : fLinker.StereoLayout := slAnaglyph;
    5 : fLinker.ViewerProfile.Preset := vpCardboardV1;
    6 : fLinker.ViewerProfile.Preset := vpCardboardV2;
  end;
  If StereoCB.ItemIndex in [5, 6] then
    fLinker.StereoDisplay := sdHeadsetViewer
  else
    fLinker.StereoDisplay := sdPlain;
  fLinker.Stereo := StereoCB.ItemIndex > 0;

  If fLinker.Active then
  Begin
    fLinker.TriggerDraw;
    If fLinker.Stereo and not fLinker.StereoActive then
      MessagesTxt.Lines.Add('Stereo: this GPU does not have multiview.');
  End;
end;

procedure TTestVulkan.FlyMoved(Sender: TObject);
  Var Cam : TvgCamera;
      P   : TpvVector3D;
begin
  If not assigned(fToolManager) then exit;
  Cam := fToolManager.ActiveCamera;
  If not assigned(Cam) then exit;
  P := Cam.Position;
  StatusBar1.Panels[0].Text := Format('Eye %.3f, %.3f, %.3f   speed %.3g /s',
                                      [P.x, P.y, P.z, fToolManager.FirstPerson.EffectiveSpeed]);
  If fToolManager.NavigationMode = nmWalk then
    If fToolManager.FirstPerson.Grounded then
      StatusBar1.Panels[0].Text := StatusBar1.Panels[0].Text +
        Format('   on ground at %.3f', [fToolManager.FirstPerson.GroundHeight])
    else
      StatusBar1.Panels[0].Text := StatusBar1.Panels[0].Text + '   no ground (floating)';
end;

procedure TTestVulkan.FlyBlocked(Sender: TObject);
  Const BLOCKED = '   blocked: too steep, too high or the edge';
begin
  // OnMoved does not fire for a refused step, so the readout still shows
  // where the eye is; add why it did not move, once.
  If Pos(BLOCKED, StatusBar1.Panels[0].Text) = 0 then
    StatusBar1.Panels[0].Text := StatusBar1.Panels[0].Text + BLOCKED;
end;

procedure TTestVulkan.ShowFPSettings;
  Var FP : TvgFirstPersonController;
      Ev : TNotifyEvent;
begin
  If not assigned(fToolManager) then exit;
  FP := fToolManager.FirstPerson;
  Ev := SpeedEd.OnChange;
  SpeedEd.OnChange := nil;
  EyeEd.OnChange   := nil;
  StepEd.OnChange  := nil;
  FloatCB.OnClick  := nil;
  try
    SpeedEd.Text    := FloatToStr(FP.Speed);
    EyeEd.Text      := FloatToStr(FP.EyeHeight);
    StepEd.Text     := FloatToStr(FP.StepHeight);
    FloatCB.Checked := FP.EdgeBehaviour = ebFloat;
  finally
    SpeedEd.OnChange := Ev;
    EyeEd.OnChange   := Ev;
    StepEd.OnChange  := Ev;
    FloatCB.OnClick  := Ev;
  end;
end;

procedure TTestVulkan.FPSettingsChange(Sender: TObject);
  Var FP : TvgFirstPersonController;
      V  : Double;
begin
  If not assigned(fToolManager) then exit;
  FP := fToolManager.FirstPerson;
  // A half-typed number (empty, '-', '1.') is skipped until it parses.
  If (Sender = SpeedEd) and TryStrToFloat(SpeedEd.Text, V) and (V >= 0) then
  Begin
    FP.Speed      := V;
    FP.SpeedScale := 1;   // the typed speed is the speed, not wheel-scaled
  End
  else If (Sender = EyeEd) and TryStrToFloat(EyeEd.Text, V) and (V > 0) then
    FP.EyeHeight := V     // standing in walk mode, the eye moves now
  else If (Sender = StepEd) and TryStrToFloat(StepEd.Text, V) and (V >= 0) then
    FP.StepHeight := V
  else If Sender = FloatCB then
    If FloatCB.Checked then
      FP.EdgeBehaviour := ebFloat
    else
      FP.EdgeBehaviour := ebStop;
  If fToolManager.NavigationMode <> nmOrbit then
    FlyMoved(nil);
end;

procedure TTestVulkan.SkyTimerTimer(Sender: TObject);
  Var Sky : TvgSkyBox;
begin
  // Once a minute: the sun has moved a quarter of a degree.
  Sky := vgSkyBox(fScene, False);
  If assigned(Sky) and Sky.Visible then
    Sky.Refresh;
end;

procedure TTestVulkan.vgWindowLink1RenderPassBuild(Sender: TvgRenderPass);
begin
  Sender.ClearStructure;
end;

end.
