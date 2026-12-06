unit VulkanTestMF;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vulkan,
  Vulkan_Components, Vulkan_WindowVCL,
  Vulkan_Components_Scene_Renderer, Vulkan_Renderer_Single,
  Vcl.StdCtrls, Vcl.ComCtrls,
  Vcl.Buttons, VulkanTestDM;

type
  TForm8 = class(TForm)
    Button1: TButton;
    Button2: TButton;
    Button3: TButton;
    Button4: TButton;
    Button5: TButton;
    BitBtn1: TBitBtn;
    StatusBar1: TStatusBar;
    BitBtn2: TBitBtn;
    Edit1: TEdit;
    BitBtn3: TBitBtn;
    procedure Button1Click(Sender: TObject);
    procedure Button2Click(Sender: TObject);
    procedure Button4Click(Sender: TObject);
    procedure Button3Click(Sender: TObject);
    procedure Button5Click(Sender: TObject);
    procedure BitBtn1Click(Sender: TObject);
    procedure BitBtn2Click(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure BitBtn3Click(Sender: TObject);
  private
    { Private declarations }
    fInstance       : TvgInstance;
    fPhysicalDevice : TvgPhysicalDevice;
    fScreenDevice   : TvgScreenRenderDevice;
    fLinker         : TvgLinker;
    fVCLWin         : TvgWindowVCL;
    fRenderer       : TvgRenderEngine;
    fScene          : TvgScene;
  public
    { Public declarations }
  end;

var
  Form8: TForm8;

implementation

{$R *.dfm}

procedure TForm8.BitBtn1Click(Sender: TObject);
//  Var W:TWriter;
   //   R:TReader;
begin
  //
end;

procedure TForm8.BitBtn2Click(Sender: TObject);
begin
  If not assigned(fInstance) or Not fInstance.Active   then exit;

  If assigned(fVCLWin) then
  Begin
    fVCLWin.SetBounds(fVCLWin.Left,fVCLWin.Top, fVCLWin.Width+10, fVCLWin.Height+10);

  End;

end;

procedure TForm8.BitBtn3Click(Sender: TObject);
begin
  If assigned(fInstance) and fInstance.active then
     fInstance.Active:=False;
end;

procedure TForm8.Button1Click(Sender: TObject);
begin
    If assigned(fInstance) then exit;

    fInstance := TvgInstance.Create(self);
    fInstance.BuildALLExtensions;
    fInstance.BuildALLLayers;

    fPhysicalDevice := TvgPhysicalDevice.Create(self);
    fPhysicalDevice.Instance := fInstance;

    fScreenDevice := TvgScreenRenderDevice.Create(self);
    fScreenDevice.PhysicalDevice := fPhysicalDevice;

    fLinker := TvgLinker.Create(self);
    fLinker.ScreenDevice := fScreenDevice;

    fVCLWin        := TvgWindowVCL.Create(self) ;
    fVCLWin.Parent := Self;
    fVCLWin.Top    := 40;
    fVCLWin.Left   := 500;
    fVCLWin.Width  := 260;
    fVCLWin.Height := 200;

    fLinker.WindowIntf := fVCLWin;
    fVCLWin.VulkanLink := fLinker;

    fRenderer        := TvgRenderEngine_Single.Create(self);
    fRenderer.Linker := fLinker;
    fRenderer.RenderPass.BuildStructure;

    fScene        := TvgScene.Create(self);
    fScene.Linker := fLinker;
    fRenderer.Scene := fScene;
    fScene.ConnectRenderEngine(fRenderer);
end;

procedure TForm8.Button2Click(Sender: TObject);
begin
  If assigned(fScene) then
  Begin
    fScene.ClearScene;
    FreeAndNil(fScene);
  End;

  If assigned(fInstance) and fInstance.Active then
     fInstance.Active:=False;

  if assigned(fRenderer) then
    FreeAndNil(fRenderer);
  If assigned(fLinker) then
    FreeAndNil(fLinker);
  if assigned(fVCLWin) then
    FreeAndNil(fVCLWin);
  If assigned(fScreenDevice) then
    FreeAndNil(fScreenDevice);
  If assigned(fPhysicalDevice) then
    FreeAndNil(fPhysicalDevice);
  If assigned(fInstance) then
    FreeAndNil(fInstance);
end;

procedure TForm8.Button3Click(Sender: TObject);
begin
  If not assigned( fInstance) then exit;
  fInstance.BuildALLLayers;
end;

procedure TForm8.Button4Click(Sender: TObject);
begin
  If assigned(fInstance) then
    fInstance.Active := True;
end;

procedure TForm8.Button5Click(Sender: TObject);
begin
  If not assigned( fInstance) then exit;
  fInstance.BuildALLExtensions;
end;

procedure TForm8.FormShow(Sender: TObject);
begin
  //
end;

end.
