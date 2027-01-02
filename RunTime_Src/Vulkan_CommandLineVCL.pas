unit Vulkan_CommandLineVCL;

{ TvgCommandLineVCL: an AutoCAD style command line for a VCL form - the
  message log above, coloured by kind, and an input line below it showing
  the open prompt ('Command:' when none).

    Enter      runs the line (an empty one repeats the last command, or
               takes a prompt's default)
    Esc        closes the suggestions, or cancels the open prompt
    Up / Down  steps through the suggestions when they show, else through
               the lines typed before
    Tab        takes the highlighted suggestion (a command's name, or a
               prompt's keyword), or completes the name typed so far
    Space      runs the line too, with SpaceRuns, as in AutoCAD (off by
               default, so a prompt can take words)
    F1, F8...  quick keys: the message centre's KeyBindings (a function
               key, or a key with Ctrl or Alt, that has a binding)

  As a command's name is typed, a list over the log shows the commands it
  could be, each with its help (a variable with its value); a prompt with
  keywords ('[All/Extents]') lists them.  Click one to take it.  For quick
  keys while the 3D window has the focus, set the form's KeyPreview and
  call HandleKey from its OnKeyDown.

  It shows MessageCenter, or the shared vgMessageCenter when that is empty
  (see Vulkan_Messages). }

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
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
    fSuggest        : TListBox;
    fSuggestions    : TArray<TvgSuggestion>;
    fNavigated      : Boolean;
    fSettingText    : Boolean;
    fShowSuggestions : Boolean;
    fMaxSuggestions : Integer;
    fCaptionWidth   : Integer;
    procedure SetMessageCenter(const Value: TvgMessageCenter);
    procedure SetShowKinds(const Value: TvgMessageKinds);
    function  GetColor(Index: Integer): TColor;
    procedure SetColor(Index: Integer; Value: TColor);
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
    procedure EditChange(Sender: TObject);
    function  StoreColors(Index: Integer): Boolean;
    procedure SetText(const aText: string);
    procedure UpdateSuggestions;
    procedure HideSuggestions;
    procedure PlaceSuggestions;
    procedure Accept(aIndex: Integer; aRun: Boolean);
    procedure DrawSuggestion(Control: TWinControl; Index: Integer; Rect: TRect; State: TOwnerDrawState);
    procedure SuggestMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
    procedure CreateWnd; override;
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure AfterConstruction; override;
    // Shows the centre's log again from the start.
    procedure Reload;
    // Runs aLine as if typed.
    procedure Execute(const aLine: string);
    { A quick key from elsewhere - the form's OnKeyDown with KeyPreview set:
      runs its binding and clears Key, True, when it is one with a binding. }
    function  HandleKey(var Key: Word; Shift: TShiftState): Boolean;
    // Whether the suggestion list shows now.
    function  SuggestionsShowing: Boolean;
    property Log  : TListBox read fLog;
    property Edit : TEdit read fEdit;
    // The suggestion list (over the log, above the input line).
    property SuggestionList : TListBox read fSuggest;
    property Suggestions : TArray<TvgSuggestion> read fSuggestions;
  published
    { Empty: the shared vgMessageCenter. }
    property MessageCenter : TvgMessageCenter read fMessageCenter write SetMessageCenter;
    { The kinds of message listed; default all. }
    property ShowKinds : TvgMessageKinds read fShowKinds write SetShowKinds
      default [mkInfo, mkWarning, mkUnsupported, mkError, mkInput];
    property SpaceRuns : Boolean read fSpaceRuns write fSpaceRuns default False;
    property ShowTime  : Boolean read fShowTime write SetShowTime default False;
    // The list of commands and keywords as you type.  Default True.
    property ShowSuggestions : Boolean read fShowSuggestions write fShowSuggestions default True;
    // Rows the list shows before it scrolls.  Default 8.
    property MaxSuggestions : Integer read fMaxSuggestions write fMaxSuggestions default 8;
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

type
  // Tab comes to OnKeyDown instead of moving the focus.
  TvgCommandEdit = class(TEdit)
  protected
    procedure WMGetDlgCode(var Message: TWMGetDlgCode); message WM_GETDLGCODE;
  end;

procedure TvgCommandEdit.WMGetDlgCode(var Message: TWMGetDlgCode);
begin
  inherited;
  Message.Result := Message.Result or DLGC_WANTTAB;
end;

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
  fShowSuggestions := True;
  fMaxSuggestions := 8;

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

  fEdit := TvgCommandEdit.Create(Self);
  fEdit.Parent := fInputPanel;
  fEdit.Align := alClient;
  fEdit.OnKeyDown := EditKeyDown;
  fEdit.OnKeyPress := EditKeyPress;
  fEdit.OnChange := EditChange;

  fLog := TListBox.Create(Self);
  fLog.Parent := Self;
  fLog.Align := alClient;
  fLog.Style := lbOwnerDrawFixed;
  fLog.OnDrawItem := DrawLine;
  fLog.TabStop := False;

  // Over the log, just above the input line; shown while there is
  // something to suggest.
  fSuggest := TListBox.Create(Self);
  fSuggest.Parent := Self;
  fSuggest.Visible := False;
  fSuggest.TabStop := False;
  fSuggest.Style := lbOwnerDrawFixed;
  fSuggest.OnDrawItem := DrawSuggestion;
  fSuggest.OnMouseUp := SuggestMouseUp;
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

procedure TvgCommandLineVCL.SetText(const aText: string);
begin
  fSettingText := True;
  try
    fEdit.Text := aText;
    fEdit.SelStart := Length(aText);
  finally
    fSettingText := False;
  end;
end;

function TvgCommandLineVCL.SuggestionsShowing: Boolean;
begin
  Result := fSuggest.Visible;
end;

procedure TvgCommandLineVCL.HideSuggestions;
begin
  fSuggestions := nil;
  fNavigated := False;
  fSuggest.Visible := False;
end;

procedure TvgCommandLineVCL.UpdateSuggestions;
var
  I, W : Integer;
begin
  if not fShowSuggestions or (csDesigning in ComponentState) or not HandleAllocated then
  begin
    HideSuggestions;
    Exit;
  end;
  fSuggestions := Center.Suggestions(fEdit.Text);
  fNavigated := False;
  if Length(fSuggestions) = 0 then
  begin
    HideSuggestions;
    Exit;
  end;
  fSuggest.Items.BeginUpdate;
  try
    fSuggest.Items.Clear;
    fSuggest.Canvas.Font := fSuggest.Font;
    fCaptionWidth := 0;
    for I := 0 to High(fSuggestions) do
    begin
      fSuggest.Items.Add(fSuggestions[I].Caption);
      W := fSuggest.Canvas.TextWidth(fSuggestions[I].Caption);
      if W > fCaptionWidth then fCaptionWidth := W;
    end;
  finally
    fSuggest.Items.EndUpdate;
  end;
  fSuggest.ItemIndex := 0;
  PlaceSuggestions;
  fSuggest.Visible := True;
  fSuggest.BringToFront;
end;

procedure TvgCommandLineVCL.PlaceSuggestions;
var
  Rows, H, Avail : Integer;
begin
  Rows := Length(fSuggestions);
  if Rows > fMaxSuggestions then Rows := fMaxSuggestions;
  if Rows < 1 then Rows := 1;
  H := Rows * fSuggest.ItemHeight + 4;
  Avail := fInputPanel.Top;
  if H > Avail then H := Avail;
  fSuggest.SetBounds(0, fInputPanel.Top - H, ClientWidth, H);
end;

procedure TvgCommandLineVCL.Resize;
begin
  inherited;
  if Assigned(fSuggest) and fSuggest.Visible then
    PlaceSuggestions;
end;

procedure TvgCommandLineVCL.DrawSuggestion(Control: TWinControl; Index: Integer; Rect: TRect;
  State: TOwnerDrawState);
var
  C : TCanvas;
begin
  C := fSuggest.Canvas;
  if odSelected in State then
  begin
    C.Brush.Color := clHighlight;
    C.Font.Color := clHighlightText;
  end
  else
  begin
    C.Brush.Color := fSuggest.Color;
    C.Font.Color := clWindowText;
  end;
  C.FillRect(Rect);
  if (Index < 0) or (Index > High(fSuggestions)) then Exit;
  C.TextOut(Rect.Left + 4, Rect.Top, fSuggestions[Index].Caption);
  if fSuggestions[Index].Detail <> '' then
  begin
    if not (odSelected in State) then
      C.Font.Color := clGrayText;
    C.TextOut(Rect.Left + fCaptionWidth + 20, Rect.Top, fSuggestions[Index].Detail);
  end;
end;

procedure TvgCommandLineVCL.SuggestMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  I : Integer;
begin
  if Button <> mbLeft then Exit;
  I := fSuggest.ItemAtPos(Point(X, Y), True);
  if I >= 0 then
    Accept(I, False);
  if fEdit.CanFocus then
    fEdit.SetFocus;
end;

// A keyword answers the prompt at once; a command's name is typed (and run
// with aRun).
procedure TvgCommandLineVCL.Accept(aIndex: Integer; aRun: Boolean);
var
  S : TvgSuggestion;
begin
  if (aIndex < 0) or (aIndex > High(fSuggestions)) then Exit;
  S := fSuggestions[aIndex];
  if S.Keyword or aRun then
  begin
    SetText('');
    HideSuggestions;
    Execute(S.Text);
  end
  else
  begin
    SetText(S.Text + ' ');
    HideSuggestions;
  end;
end;

procedure TvgCommandLineVCL.EditChange(Sender: TObject);
begin
  if not fSettingText then
    UpdateSuggestions;
end;

function TvgCommandLineVCL.HandleKey(var Key: Word; Shift: TShiftState): Boolean;
begin
  Result := TvgMessageCenter.IsQuickKey(Key, ssCtrl in Shift, ssAlt in Shift) and
    Center.RunKey(TvgMessageCenter.KeyName(Key, ssCtrl in Shift, ssShift in Shift, ssAlt in Shift));
  if Result then
  begin
    Key := 0;
    fHistoryIndex := -1;
  end;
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
      begin
        ShowPrompt;
        UpdateSuggestions;
      end;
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
  H, I : Integer;
begin
  if HandleKey(Key, Shift) then
  begin
    SetText('');
    Exit;
  end;
  if fSuggest.Visible then
    case Key of
      VK_DOWN, VK_UP:
        begin
          I := fSuggest.ItemIndex;
          if Key = VK_DOWN then Inc(I) else Dec(I);
          if I >= fSuggest.Items.Count then I := 0;
          if I < 0 then I := fSuggest.Items.Count - 1;
          fSuggest.ItemIndex := I;
          fNavigated := True;
          Key := 0;
          Exit;
        end;
      VK_TAB:
        begin
          Key := 0;
          if fSuggest.ItemIndex >= 0 then I := fSuggest.ItemIndex else I := 0;
          Accept(I, False);
          Exit;
        end;
      VK_RETURN:
        if fNavigated and (fSuggest.ItemIndex >= 0) then
        begin
          Key := 0;
          Accept(fSuggest.ItemIndex, True);
          Exit;
        end;
      VK_ESCAPE:
        if not Center.Prompting then
        begin
          Key := 0;
          HideSuggestions;
          Exit;
        end;
    end;
  H := Center.History.Count;
  case Key of
    VK_TAB:
      begin
        Key := 0;
        SetText(Center.Complete(fEdit.Text));
        UpdateSuggestions;
      end;
    VK_RETURN:
      begin
        Key := 0;
        HideSuggestions;
        Execute(fEdit.Text);
        SetText('');
      end;
    VK_ESCAPE:
      begin
        Key := 0;
        SetText('');
        HideSuggestions;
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
        SetText(Center.History[fHistoryIndex]);
      end;
    VK_DOWN:
      if fHistoryIndex >= 0 then
      begin
        Key := 0;
        Inc(fHistoryIndex);
        if fHistoryIndex >= H then
        begin
          fHistoryIndex := -1;
          SetText('');
        end
        else
          SetText(Center.History[fHistoryIndex]);
      end;
  end;
end;

procedure TvgCommandLineVCL.EditKeyPress(Sender: TObject; var Key: Char);
begin
  // No beep for the keys KeyDown handled.
  if (Key = #13) or (Key = #27) or (Key = #9) then
    Key := #0
  else if (Key = ' ') and fSpaceRuns then
  begin
    Key := #0;
    HideSuggestions;
    Execute(fEdit.Text);
    SetText('');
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

procedure TvgCommandLineVCL.AfterConstruction;
begin
  inherited;
  // Dropped in the IDE after the centre: link to it.
  if (fMessageCenter = nil) and vgDesignAutoLink(Self) then
    MessageCenter := vgFindMessageCenter(Owner);
end;

procedure TvgCommandLineVCL.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if Operation = opInsert then
  begin
    // Dropped in the IDE before the centre: it links when the centre is whole.
    if (fMessageCenter = nil) and vgDesignLinkable(Self, AComponent) then
      MessageCenter := TvgMessageCenter(AComponent);
    Exit;
  end;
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

function TvgCommandLineVCL.GetColor(Index: Integer): TColor;
begin
  Result := fColors[TvgMessageKind(Index)];
end;

procedure TvgCommandLineVCL.SetColor(Index: Integer; Value: TColor);
begin
  fColors[TvgMessageKind(Index)] := Value;
  fLog.Invalidate;
end;

function TvgCommandLineVCL.StoreColors(Index: Integer): Boolean;
begin
  Result := fColors[TvgMessageKind(Index)] <> DefaultColors[TvgMessageKind(Index)];
end;

end.
