unit Test2MF;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls, PasVulkan.Math.double, Vulkan_SceneSummaryVCL,
  Vulkan_Components, Vulkan_Components_Scene_Renderer, Vulkan_Renderer_Single,
  Vulkan_Loader_OBJ, Vulkan_WindowVCL,Vulkan_Components_Light;

type
  TForm1 = class(TForm)
    Panel1: TPanel;
    Button1: TButton;
    Button2: TButton;
    vgWindowVCL1: TvgWindowVCL;
    vgInstance1: TvgInstance;
    vgPhysicalDevice1: TvgPhysicalDevice;
    vgScreenRenderDevice1: TvgScreenRenderDevice;
    vgLinker1: TvgLinker;
    vgScene1: TvgScene;
    vgToolManager1: TvgToolManager;
    vgRenderEngine_Single1: TvgRenderEngine_Single;
    vgSceneLoader_OBJ1: TvgSceneLoader_OBJ;
    procedure Button1Click(Sender: TObject);
    procedure Button2Click(Sender: TObject);
  private
    { Private declarations }
  public
    { Public declarations }
  end;

var
  Form1: TForm1;

implementation

{$R *.dfm}

procedure TForm1.Button1Click(Sender: TObject);
begin
   screen.Cursor := crHourglass;

  vgScene1.Lights.Add(vgDirectionalLight(TpvVector3D.Create(0.3, -0.5, -1)));
  vgRenderEngine_Single1.Shadows := True;


  If vgSceneLoader_OBJ1.FileName<>'' then
     vgSceneLoader_OBJ1.LoadScene;

  If not vgInstance1.Active then
    vgInstance1.Active:=True;

  vgRenderEngine_Single1.TriggerWindowRepaint;


  screen.Cursor := crDefault;


end;

procedure TForm1.Button2Click(Sender: TObject);
begin
  vgShowSceneSummary( vgScene1, vgSceneLoader_OBJ1, true);
end;

end.
