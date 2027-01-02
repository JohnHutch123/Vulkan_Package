unit Vulkan_CommandLineFMX;

{ TvgCommandLineFMX: TvgCommandLineVCL's FireMonkey twin - the message log
  above (plain text, each line with its kind: "[glTF] Not supported: ..."),
  and below it the prompt and an input line.

    Enter      runs the line (an empty one repeats the last command, or
               takes a prompt's default)
    Esc        closes the suggestions, or cancels the open prompt
    Up / Down  steps through the suggestions when they show, else through
               the lines typed before
    Tab        takes the highlighted suggestion, or completes the name
    Space      runs the line too, with SpaceRuns
    F1, F8...  quick keys (the message centre's KeyBindings)

  As a command's name is typed, a list over the log shows the commands it
  could be; a prompt with keywords lists them.  Click one to take it.
  HandleKey runs quick keys from the form's OnKeyDown.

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
  FMX.ListBox,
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
    fSuggest       : TListBox;
    fSuggestions   : TArray<TvgSuggestion>;
    fNavigated     : Boolean;
    fSettingText   : Boolean;
    fShowSuggestions : Boolean;
    fMaxSuggestions : Integer;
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
    procedure EditChangeTracking(Sender: TObject);
    procedure SetText(const aText: string);
    procedure UpdateSuggestions;
    procedure HideSuggestions;
    procedure PlaceSuggestions;
    procedure Accept(aIndex: Integer; aRun: Boolean);
    procedure SuggestItemClick(const Sender: TCustomListBox; const Item: TListBoxItem);
  protected
    procedure Resize; override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure AfterConstruction; override;
    procedure Reload;
    procedure Execute(const aLine: string);
    { A quick key from elsewhere (the form's OnKeyDown): runs its binding
      and clears Key, True, when it is one with a binding. }
    function  HandleKey(var Key: Word; Shift: TShiftState): Boolean;
    function  SuggestionsShowing: Boolean;
    property Log  : TMemo read fLog;
    property Edit : TEdit read fEdit;
    property SuggestionList : TListBox read fSuggest;
    property Suggestions : TArray<TvgSuggestion> read fSuggestions;
  published
    property MessageCenter : TvgMessageCenter read fMessageCenter write SetMessageCenter;
    property ShowKinds : TvgMessageKinds read fShowKinds write SetShowKinds
      default [mkInfo, mkWarning, mkUnsupported, mkError, mkInput];
    property SpaceRuns : Boolean read fSpaceRuns write fSpaceRuns default False;
    property ShowTime  : Boolean read fShowTime write SetShowTime default False;
    property ShowSuggestions : Boolean read fShowSuggestions write fShowSuggestions default True;
    property MaxSuggestions : Integer read fMaxSuggestions write fMaxSuggestions default 8;
  end;

implementation

constructor TvgCommandLineFMX.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Height := 120;
  fShowKinds := [mkInfo, mkWarning, mkUnsupported, mkError, mkInput];
  fHistoryIndex := -1;
  fShowSuggestions := True;
  fMaxSuggestions := 8;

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
  fEdit.OnChangeTracking := EditChangeTracking;

  fLog := TMemo.Create(Self);
  fLog.Parent := Self;
  fLog.Stored := False;
  fLog.Align := TAlignLayout.Client;
  fLog.ReadOnly := True;
  fLog.CanFocus := False;

  // Over the log, just above the input line.
  fSuggest := TListBox.Create(Self);
  fSuggest.Parent := Self;
  fSuggest.Stored := False;
  fSuggest.Visible := False;
  fSuggest.CanFocus := False;
  fSuggest.OnItemClick := SuggestItemClick;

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
      begin
        ShowPrompt;
        UpdateSuggestions;
      end;
  end;
end;

procedure TvgCommandLineFMX.SetText(const aText: string);
begin
  fSettingText := True;
  try
    fEdit.Text := aText;
    fEdit.GoToTextEnd;
  finally
    fSettingText := False;
  end;
end;

function TvgCommandLineFMX.SuggestionsShowing: Boolean;
begin
  Result := fSuggest.Visible;
end;

procedure TvgCommandLineFMX.HideSuggestions;
begin
  fSuggestions := nil;
  fNavigated := False;
  fSuggest.Visible := False;
end;

procedure TvgCommandLineFMX.UpdateSuggestions;
var
  I : Integer;
  S : string;
begin
  if not fShowSuggestions or (csDesigning in ComponentState) then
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
  fSuggest.BeginUpdate;
  try
    fSuggest.Clear;
    for I := 0 to High(fSuggestions) do
    begin
      S := fSuggestions[I].Caption;
      if fSuggestions[I].Detail <> '' then
        S := S + '    ' + fSuggestions[I].Detail;
      fSuggest.Items.Add(S);
    end;
  finally
    fSuggest.EndUpdate;
  end;
  fSuggest.ItemIndex := 0;
  PlaceSuggestions;
  fSuggest.Visible := True;
  fSuggest.BringToFront;
end;

procedure TvgCommandLineFMX.PlaceSuggestions;
var
  Rows   : Integer;
  H, Top : Single;
begin
  Rows := Length(fSuggestions);
  if Rows > fMaxSuggestions then Rows := fMaxSuggestions;
  if Rows < 1 then Rows := 1;
  H := Rows * fSuggest.ItemHeight + 4;
  if fSuggest.ItemHeight <= 0 then
    H := Rows * 20 + 4;
  Top := fInputBar.Position.Y;
  if H > Top then H := Top;
  fSuggest.SetBounds(0, Top - H, Width, H);
end;

procedure TvgCommandLineFMX.Resize;
begin
  inherited;
  if Assigned(fSuggest) and fSuggest.Visible then
    PlaceSuggestions;
end;

procedure TvgCommandLineFMX.SuggestItemClick(const Sender: TCustomListBox; const Item: TListBoxItem);
begin
  if Assigned(Item) then
    Accept(Item.Index, False);
  fEdit.SetFocus;
end;

procedure TvgCommandLineFMX.Accept(aIndex: Integer; aRun: Boolean);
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

procedure TvgCommandLineFMX.EditChangeTracking(Sender: TObject);
begin
  if not fSettingText then
    UpdateSuggestions;
end;

function TvgCommandLineFMX.HandleKey(var Key: Word; Shift: TShiftState): Boolean;
begin
  Result := TvgMessageCenter.IsQuickKey(Key, ssCtrl in Shift, ssAlt in Shift) and
    Center.RunKey(TvgMessageCenter.KeyName(Key, ssCtrl in Shift, ssShift in Shift, ssAlt in Shift));
  if Result then
  begin
    Key := 0;
    fHistoryIndex := -1;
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
  H, I : Integer;
begin
  if HandleKey(Key, Shift) then
  begin
    KeyChar := #0;
    SetText('');
    Exit;
  end;
  if fSuggest.Visible then
  begin
    if (Key = vkDown) or (Key = vkUp) then
    begin
      I := fSuggest.ItemIndex;
      if Key = vkDown then Inc(I) else Dec(I);
      if I >= fSuggest.Count then I := 0;
      if I < 0 then I := fSuggest.Count - 1;
      fSuggest.ItemIndex := I;
      fNavigated := True;
      Key := 0;
      Exit;
    end;
    if Key = vkTab then
    begin
      Key := 0;
      KeyChar := #0;
      if fSuggest.ItemIndex >= 0 then I := fSuggest.ItemIndex else I := 0;
      Accept(I, False);
      Exit;
    end;
    if (Key = vkReturn) and fNavigated and (fSuggest.ItemIndex >= 0) then
    begin
      Key := 0;
      KeyChar := #0;
      Accept(fSuggest.ItemIndex, True);
      Exit;
    end;
    if (Key = vkEscape) and not Center.Prompting then
    begin
      Key := 0;
      HideSuggestions;
      Exit;
    end;
  end;
  H := Center.History.Count;
  if Key = vkTab then
  begin
    Key := 0;
    KeyChar := #0;
    SetText(Center.Complete(fEdit.Text));
    UpdateSuggestions;
  end
  else if (Key = vkReturn) or ((KeyChar = ' ') and fSpaceRuns) then
  begin
    Key := 0;
    KeyChar := #0;
    HideSuggestions;
    Execute(fEdit.Text);
    SetText('');
  end
  else if Key = vkEscape then
  begin
    Key := 0;
    SetText('');
    HideSuggestions;
    Center.CancelPrompt;
  end
  else if (Key = vkUp) and (H > 0) then
  begin
    Key := 0;
    if fHistoryIndex < 0 then
      fHistoryIndex := H - 1
    else if fHistoryIndex > 0 then
      Dec(fHistoryIndex);
    SetText(Center.History[fHistoryIndex]);
  end
  else if (Key = vkDown) and (fHistoryIndex >= 0) then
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

procedure TvgCommandLineFMX.AfterConstruction;
begin
  inherited;
  // Dropped in the IDE after the centre: link to it.
  if (fMessageCenter = nil) and vgDesignAutoLink(Self) then
    MessageCenter := vgFindMessageCenter(Owner);
end;

procedure TvgCommandLineFMX.Notification(AComponent: TComponent; Operation: TOperation);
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
