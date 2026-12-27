unit Vulkan_CommandLineFMX;

{ TvgCommandLineFMX: TvgCommandLineVCL's FireMonkey twin - the message log
  above (plain text, each line with its kind: "[glTF] Not supported: ..."),
  and below it the prompt and an input line.

    Enter      runs the line (an empty one repeats the last command, or
               takes a prompt's default)
    Esc        cancels the open prompt
    Up / Down  steps through the lines typed before
    Space      runs the line too, with SpaceRuns

  It shows MessageCenter, or the shared vgMessageCenter when that is empty
  (see Vulkan_Messages).  Create it at run time (there is no FMX design
  package): Cmd := TvgCommandLineFMX.Create(Self); Cmd.Parent := Self;
  Cmd.Align := TAlignLayout.Bottom; }

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  FMX.Types,
  FMX.Controls,
  FMX.Layouts,
  FMX.StdCtrls,
  FMX.Edit,
  FMX.Memo,
  Vulkan_Messages;

type
  TvgCommandLineFMX = class(TLayout)
  private
    fLog           : TMemo;
    fInputBar      : TLayout;
    fPrompt        : TLabel;
    fEdit          : TEdit;
    fMessageCenter : TvgMessageCenter;
    fListening     : TvgMessageCenter;
    fShowKinds     : TvgMessageKinds;
    fSpaceRuns     : Boolean;
    fShowTime      : Boolean;
    fHistoryIndex  : Integer;
    procedure SetMessageCenter(const Value: TvgMessageCenter);
    procedure SetShowKinds(const Value: TvgMessageKinds);
    procedure SetShowTime(const Value: Boolean);
    function  Center: TvgMessageCenter;
    procedure Listen;
    procedure CenterChanged(aCenter: TvgMessageCenter; aChange: TvgMessageChange;
      const aMessage: TvgMessage);
    procedure AddLine(const aMessage: TvgMessage);
    procedure ShowPrompt;
    procedure EditKeyDown(Sender: TObject; var Key: Word; var KeyChar: Char; Shift: TShiftState);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Reload;
    procedure Execute(const aLine: string);
    property Log  : TMemo read fLog;
    property Edit : TEdit read fEdit;
  published
    property MessageCenter : TvgMessageCenter read fMessageCenter write SetMessageCenter;
    property ShowKinds : TvgMessageKinds read fShowKinds write SetShowKinds
      default [mkInfo, mkWarning, mkUnsupported, mkError, mkInput];
    property SpaceRuns : Boolean read fSpaceRuns write fSpaceRuns default False;
    property ShowTime  : Boolean read fShowTime write SetShowTime default False;
  end;

implementation

constructor TvgCommandLineFMX.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Height := 120;
  fShowKinds := [mkInfo, mkWarning, mkUnsupported, mkError, mkInput];
  fHistoryIndex := -1;

  fInputBar := TLayout.Create(Self);
  fInputBar.Parent := Self;
  fInputBar.Stored := False;
  fInputBar.Align := TAlignLayout.Bottom;
  fInputBar.Height := 24;

  fPrompt := TLabel.Create(Self);
  fPrompt.Parent := fInputBar;
  fPrompt.Stored := False;
  fPrompt.Align := TAlignLayout.Left;
  fPrompt.AutoSize := True;
  fPrompt.WordWrap := False;
  fPrompt.Margins.Left := 4;
  fPrompt.Margins.Right := 4;
  fPrompt.Text := 'Command:';

  fEdit := TEdit.Create(Self);
  fEdit.Parent := fInputBar;
  fEdit.Stored := False;
  fEdit.Align := TAlignLayout.Client;
  fEdit.OnKeyDown := EditKeyDown;

  fLog := TMemo.Create(Self);
  fLog.Parent := Self;
  fLog.Stored := False;
  fLog.Align := TAlignLayout.Client;
  fLog.ReadOnly := True;
  fLog.CanFocus := False;

  if not (csLoading in ComponentState) then
    Listen;
end;

destructor TvgCommandLineFMX.Destroy;
begin
  if Assigned(fListening) then
    fListening.RemoveListener(CenterChanged);
  fListening := nil;
  inherited;
end;

procedure TvgCommandLineFMX.Loaded;
begin
  inherited;
  Listen;
end;

function TvgCommandLineFMX.Center: TvgMessageCenter;
begin
  if Assigned(fMessageCenter) then
    Result := fMessageCenter
  else
    Result := vgMessageCenter;
end;

procedure TvgCommandLineFMX.Listen;
begin
  if fListening = Center then
    Exit;
  if Assigned(fListening) then
    fListening.RemoveListener(CenterChanged);
  fListening := Center;
  fListening.AddListener(CenterChanged);
  Reload;
end;

procedure TvgCommandLineFMX.Reload;
var
  I : Integer;
  C : TvgMessageCenter;
begin
  C := Center;
  fLog.Lines.BeginUpdate;
  try
    fLog.Lines.Clear;
    for I := 0 to C.Count - 1 do
      AddLine(C[I]);
  finally
    fLog.Lines.EndUpdate;
  end;
  fLog.GoToTextEnd;
  ShowPrompt;
end;

procedure TvgCommandLineFMX.AddLine(const aMessage: TvgMessage);
var
  S : string;
begin
  if not (aMessage.Kind in fShowKinds) then
    Exit;
  S := aMessage.ToString;
  if fShowTime then
    S := FormatDateTime('hh:nn:ss ', aMessage.Time) + S;
  fLog.Lines.Add(S);
  while fLog.Lines.Count > Center.MaxMessages do
    fLog.Lines.Delete(0);
end;

procedure TvgCommandLineFMX.ShowPrompt;
begin
  fPrompt.Text := Center.PromptText;
end;

procedure TvgCommandLineFMX.CenterChanged(aCenter: TvgMessageCenter; aChange: TvgMessageChange;
  const aMessage: TvgMessage);
begin
  case aChange of
    mcAdded:
      begin
        AddLine(aMessage);
        fLog.GoToTextEnd;
      end;
    mcCleared:
      fLog.Lines.Clear;
    mcPrompt:
      ShowPrompt;
  end;
end;

procedure TvgCommandLineFMX.Execute(const aLine: string);
begin
  Center.Execute(aLine);
  fHistoryIndex := -1;
end;

procedure TvgCommandLineFMX.EditKeyDown(Sender: TObject; var Key: Word; var KeyChar: Char;
  Shift: TShiftState);
var
  H : Integer;
begin
  H := Center.History.Count;
  if (Key = vkReturn) or ((KeyChar = ' ') and fSpaceRuns) then
  begin
    Key := 0;
    KeyChar := #0;
    Execute(fEdit.Text);
    fEdit.Text := '';
  end
  else if Key = vkEscape then
  begin
    Key := 0;
    fEdit.Text := '';
    Center.CancelPrompt;
  end
  else if (Key = vkUp) and (H > 0) then
  begin
    Key := 0;
    if fHistoryIndex < 0 then
      fHistoryIndex := H - 1
    else if fHistoryIndex > 0 then
      Dec(fHistoryIndex);
    fEdit.Text := Center.History[fHistoryIndex];
    fEdit.GoToTextEnd;
  end
  else if (Key = vkDown) and (fHistoryIndex >= 0) then
  begin
    Key := 0;
    Inc(fHistoryIndex);
    if fHistoryIndex >= H then
    begin
      fHistoryIndex := -1;
      fEdit.Text := '';
    end
    else
      fEdit.Text := Center.History[fHistoryIndex];
    fEdit.GoToTextEnd;
  end;
end;

procedure TvgCommandLineFMX.SetMessageCenter(const Value: TvgMessageCenter);
begin
  if fMessageCenter = Value then
    Exit;
  if Assigned(fMessageCenter) then
    fMessageCenter.RemoveFreeNotification(Self);
  fMessageCenter := Value;
  if Assigned(fMessageCenter) then
    fMessageCenter.FreeNotification(Self);
  if not (csLoading in ComponentState) then
    Listen;
end;

procedure TvgCommandLineFMX.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if Operation <> opRemove then
    Exit;
  if AComponent = fListening then
    fListening := nil;
  if AComponent = fMessageCenter then
  begin
    fMessageCenter := nil;
    if not (csDestroying in ComponentState) then
      Listen;
  end;
end;

procedure TvgCommandLineFMX.SetShowKinds(const Value: TvgMessageKinds);
begin
  if fShowKinds = Value then
    Exit;
  fShowKinds := Value;
  Reload;
end;

procedure TvgCommandLineFMX.SetShowTime(const Value: Boolean);
begin
  if fShowTime = Value then
    Exit;
  fShowTime := Value;
  Reload;
end;

end.
