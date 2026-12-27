program Test2PRJ;

uses
  Vcl.Forms,
  Test2MF in 'Test2MF.pas' {Form1},
  Test2GM in 'Test2GM.pas' {vgVulkanDataModule1: TvgVulkanDataModule};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TForm1, Form1);
  Application.CreateForm(TvgVulkanDataModule1, vgVulkanDataModule1);
  Application.Run;
end.
