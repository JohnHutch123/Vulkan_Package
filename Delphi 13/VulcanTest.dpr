program VulcanTest;

{$INCLUDE VulkanPackage.inc}

uses
  {$IFDEF FASTMM5}
  FastMM5,
  {$ENDIF }
  Vcl.Forms,
  VulkanTestMF in 'VulkanTestMF.pas' {Form8},
  Vulkan_Components in '..\RunTime_Src\Vulkan_Components.pas',
  Vulkan_WindowVCL in '..\RunTime_Src\Vulkan_WindowVCL.pas',
  Vulkan_Renderer_Single in '..\Samples\Renderers\Vulkan_Renderer_Single.pas',
  VulkanTestDM in 'VulkanTestDM.pas' {DataModule2: TDataModule},
  VulkanGraphicsEdit in 'VulkanGraphicsEdit.pas' {VGEditor};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TForm8, Form8);
//  Application.CreateForm(TDataModule2, DataModule2);
//  Application.CreateForm(TVGEditor, VGEditor);
  Application.Run;
end.
