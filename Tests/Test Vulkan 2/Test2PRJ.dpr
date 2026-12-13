program Test2PRJ;

uses
  Vcl.Forms,
  Test2MF in 'Test2MF.pas' {Form1};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TForm1, Form1);
  Application.Run;
end.
