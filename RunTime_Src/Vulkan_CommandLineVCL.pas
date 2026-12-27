unit Vulkan_CommandLineVCL;

{ TvgCommandLineVCL: an AutoCAD style command line for a VCL form - the
  message log above, coloured by kind, and an input line below it showing
  the open prompt ('Command:' when none).

    Enter      runs the line (an empty one repeats the last command, or
               takes a prompt's default)
    Esc        cancels the open prompt
    Up / Down  steps through the lines typed before
    Space      runs the line too, with SpaceRuns, as in AutoCAD (off by
               default, so a prompt can take words)

  It shows MessageCenter, or the shared vgMessageCenter when that is empty
  (see Vulkan_Messages). }

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  Winapi.Windows,
  Winapi.Messages,
  Vcl.Controls,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Graphics,
  Vulkan_Messages;

type
  TvgCommandLineVCL = class(TCustomPanel)
  private
    fLog            : TListBox;
    fInputPanel     : TPanel;
    fPrompt         : TLabel;
    fEdit           : TEdit;
    fMessageCenter  : TvgMessageCenter;
    fListening      : TvgMessageCenter;
    fShowKinds      : TvgMessageKinds;
    fColors         : array[TvgMessageKind] of TColor;
    fSpaceRuns      : Boolean;
    fShowTime       : Boolean;
    fHistoryIndex   : Integer;
    procedure SetMessageCenter(const Value: TvgMessageCenter);
    procedure SetShowKinds(const Value: TvgMessageKinds);
    function  GetColor(const Index: Integer): TColor;
    procedure SetColor(const Index: Integer; const Value: TColor);
    procedure SetShowTime(const Value: Boolean);
    function  Center: TvgMessageCenter;
    procedure Listen;
    procedure CenterChanged(aCenter: TvgMessageCenter; aChange: TvgMessageChange;
      const aMessage: TvgMessage);
    procedure AddLine(const aMessage: TvgMessage);
    procedure ShowPrompt;
    procedure DrawLine(Control: TWinControl; Index: Integer; Rect: TRect; State: TOwnerDrawState);
    procedure EditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure EditKeyPress(Sender: TObject; var Key: Char);
    function  StoreColors: Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
    procedure CreateWnd; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    // Shows the centre's log again from the start.
    procedure Reload;
    // Runs aLine as if typed.
    procedure Execute(const aLine: string);
    property Log  : TListBox read fLog;
    property Edit : TEdit read fEdit;
  published
    { Empty: the shared vgMessageCenter. }
    property MessageCenter : TvgMessageCenter read fMessageCenter write SetMessageCenter;
    { The kinds of message listed; default all. }
    property ShowKinds : TvgMessageKinds read fShowKinds write SetShowKinds
      default [mkInfo, mkWarning, mkUnsupported, mkError, mkInput];
    property SpaceRuns : Boolean read fSpaceRuns write fSpaceRuns default False;
    property ShowTime  : Boolean read fShowTime write SetShowTime default False;
    property ColorInfo        : TColor index Ord(mkInfo)        read GetColor write SetColor stored StoreColors;
    property ColorWarning     : TColor index Ord(mkWarning)     read GetColor write SetColor stored StoreColors;
    property ColorUnsupported : TColor index Ord(mkUnsupported) read GetColor write SetColor stored StoreColors;
    property ColorError       : TColor index Ord(mkError)       read GetColor write SetColor stored StoreColors;
    property ColorInput       : TColor index Ord(mkInput)       read GetColor write SetColor stored StoreColors;

    property Align;
    property Anchors;
    property Color;
    property Constraints;
    property Font;
    property ParentFont;
    property TabOrder;
    property TabStop;
    property Visible;
    property Height;
    property Width;
  end;

implementation

const
  DefaultColors : array[TvgMessageKind] of TColor =
    (clWindowText, $00007FFF {orange}, $00C08000 {teal}, clRed, clGrayText);

constructor TvgCommandLineVCL.Create(AOwner: TComponent);
var
  K : TvgMessageKind;
begin
  inherited Create(AOwner);
  BevelOuter := bvNone;
  ShowCaption := False;
  Width  := 400;
  Height := 120;
  fShowKinds := [mkInfo, mkWarning, mkUnsupported, mkError, mkInput];
  for K := Low(K) to High(K) do
    fColors[K] := DefaultColors[K];
  fHistoryIndex := -1;

  fInputPanel := TPanel.Create(Self);
  fInputPanel.Parent := Self;
  fInputPanel.Align := alBottom;
  fInputPanel.BevelOuter := bvNone;
  fInputPanel.ShowCaption := False;
  fInputPanel.Height := 24;

  fPrompt := TLabel.Create(Self);
  fPrompt.Parent := fInputPanel;
  fPrompt.Align := alLeft;
  fPrompt.Layout := tlCenter;
  fPrompt.AlignWithMargins := True;
  fPrompt.Caption := 'Command:';

  fEdit := TEdit.Create(Self);
  fEdit.Parent := fInputPanel;
  fEdit.Align := alClient;
  fEdit.OnKeyDown := EditKeyDown;
  fEdit.OnKeyPress := EditKeyPress;

  fLog := TListBox.Create(Self);
  fLog.Parent := Self;
  fLog.Align := alClient;
  fLog.Style := lbOwnerDrawFixed;
  fLog.OnDrawItem := DrawLine;
  fLog.TabStop := False;
end;

destructor TvgCommandLineVCL.Destroy;
begin
  if Assigned(fListening) then
    fListening.RemoveListener(CenterChanged);
  fListening := nil;
  inherited;
end;

procedure TvgCommandLineVCL.CreateWnd;
begin
  inherited;
  if not (csLoading in ComponentState) then
    Listen;
end;

procedure TvgCommandLineVCL.Loaded;
begin
  inherited;
  Listen;
end;

function TvgCommandLineVCL.Center: TvgMessageCenter;
begin
  if Assigned(fMessageCenter) then
    Result := fMessageCenter
  else
    Result := vgMessageCenter;
end;

procedure TvgCommandLineVCL.Listen;
begin
  if fListening = Center then
    Exit;
  if Assigned(fListening) then
    fListening.RemoveListener(CenterChanged);
  fListening := Center;
  fListening.AddListener(CenterChanged);
  Reload;
end;

procedure TvgCommandLineVCL.Reload;
var
  I : Integer;
  C : TvgMessageCenter;
begin
  C := Center;
  fLog.Items.BeginUpdate;
  try
    fLog.Items.Clear;
    for I := 0 to C.Count - 1 do
      AddLine(C[I]);
  finally
    fLog.Items.EndUpdate;
  end;
  if fLog.Items.Count > 0 then
    fLog.TopIndex := fLog.Items.Count - 1;
  ShowPrompt;
end;

procedure TvgCommandLineVCL.AddLine(const aMessage: TvgMessage);
var
  S : string;
begin
  if not (aMessage.Kind in fShowKinds) then
    Exit;
  S := aMessage.ToString;
  if fShowTime then
    S := FormatDateTime('hh:nn:ss ', aMessage.Time) + S;
  fLog.Items.AddObject(S, TObject(Ord(aMessage.Kind)));
  while fLog.Items.Count > Center.MaxMessages do
    fLog.Items.Delete(0);
end;

procedure TvgCommandLineVCL.ShowPrompt;
begin
  fPrompt.Caption := Center.PromptText;
end;

procedure TvgCommandLineVCL.CenterChanged(aCenter: TvgMessageCenter; aChange: TvgMessageChange;
  const aMessage: TvgMessage);
begin
  case aChange of
    mcAdded:
      begin
        AddLine(aMessage);
        if fLog.Items.Count > 0 then
          fLog.TopIndex := fLog.Items.Count - 1;
      end;
    mcCleared:
      fLog.Items.Clear;
    mcPrompt:
      ShowPrompt;
  end;
end;

procedure TvgCommandLineVCL.DrawLine(Control: TWinControl; Index: Integer; Rect: TRect;
  State: TOwnerDrawState);
var
  K : TvgMessageKind;
begin
  K := TvgMessageKind(NativeInt(fLog.Items.Objects[Index]));
  fLog.Canvas.Brush.Color := fLog.Color;
  fLog.Canvas.FillRect(Rect);
  fLog.Canvas.Font.Color := fColors[K];
  fLog.Canvas.TextOut(Rect.Left + 2, Rect.Top, fLog.Items[Index]);
end;

procedure TvgCommandLineVCL.Execute(const aLine: string);
begin
  Center.Execute(aLine);
  fHistoryIndex := -1;
end;

procedure TvgCommandLineVCL.EditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  H : Integer;
begin
  H := Center.History.Count;
  case Key of
    VK_RETURN:
      begin
        Key := 0;
        Execute(fEdit.Text);
        fEdit.Text := '';
      end;
    VK_ESCAPE:
      begin
        Key := 0;
        fEdit.Text := '';
        Center.CancelPrompt;
      end;
    VK_UP:
      if H > 0 then
      begin
        Key := 0;
        if fHistoryIndex < 0 then
          fHistoryIndex := H - 1
        else if fHistoryIndex > 0 then
          Dec(fHistoryIndex);
        fEdit.Text := Center.History[fHistoryIndex];
        fEdit.SelStart := Length(fEdit.Text);
      end;
    VK_DOWN:
      if fHistoryIndex >= 0 then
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
        fEdit.SelStart := Length(fEdit.Text);
      end;
  end;
end;

procedure TvgCommandLineVCL.EditKeyPress(Sender: TObject; var Key: Char);
begin
  // No beep for the keys KeyDown handled.
  if (Key = #13) or (Key = #27) then
    Key := #0
  else if (Key = ' ') and fSpaceRuns then
  begin
    Key := #0;
    Execute(fEdit.Text);
    fEdit.Text := '';
  end;
end;

procedure TvgCommandLineVCL.SetMessageCenter(const Value: TvgMessageCenter);
begin
  if fMessageCenter = Value then
    Exit;
  if Assigned(fMessageCenter) then
    fMessageCenter.RemoveFreeNotification(Self);
  fMessageCenter := Value;
  if Assigned(fMessageCenter) then
    fMessageCenter.FreeNotification(Self);
  if not (csLoading in ComponentState) and HandleAllocated then
    Listen;
end;

procedure TvgCommandLineVCL.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if Operation <> opRemove then
    Exit;
  if AComponent = fListening then
  begin
    // Going: it removes no listeners of its own, so forget it here.
    fListening := nil;
  end;
  if AComponent = fMessageCenter then
  begin
    fMessageCenter := nil;
    if not (csDestroying in ComponentState) and HandleAllocated then
      Listen;
  end;
end;

procedure TvgCommandLineVCL.SetShowKinds(const Value: TvgMessageKinds);
begin
  if fShowKinds = Value then
    Exit;
  fShowKinds := Value;
  if HandleAllocated then
    Reload;
end;

procedure TvgCommandLineVCL.SetShowTime(const Value: Boolean);
begin
  if fShowTime = Value then
    Exit;
  fShowTime := Value;
  if HandleAllocated then
    Reload;
end;

function TvgCommandLineVCL.GetColor(const Index: Integer): TColor;
begin
  Result := fColors[TvgMessageKind(Index)];
end;

procedure TvgCommandLineVCL.SetColor(const Index: Integer; const Value: TColor);
begin
  fColors[TvgMessageKind(Index)] := Value;
  fLog.Invalidate;
end;

function TvgCommandLineVCL.StoreColors: Boolean;
var
  K : TvgMessageKind;
begin
  Result := False;
  for K := Low(K) to High(K) do
    if fColors[K] <> DefaultColors[K] then
      Exit(True);
end;

end.
