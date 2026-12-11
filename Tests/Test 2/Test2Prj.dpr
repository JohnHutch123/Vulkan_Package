program Test2Prj;

uses
  Vcl.Forms,
  test2MF in 'test2MF.pas' {Form1};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TForm1, Form1);
  Application.Run;
end.
