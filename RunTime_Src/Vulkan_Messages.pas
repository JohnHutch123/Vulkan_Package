unit Vulkan_Messages;

{ A message centre and command line, AutoCAD style, with no user interface
  of its own:

    - Anything can post a message (information, a warning, something a
      loader does not support, an error).  The centre keeps the last
      MaxMessages and tells its listeners; a message posted from another
      thread reaches them on the main thread.
    - Typed input goes to Execute.  It names a command (registered with
      RegisterCommand, its words after it as arguments), or answers the
      prompt a command left open with Prompt / PromptNumber / PromptPoint.
      An empty line repeats the last command.
    - CancelPrompt is AutoCAD's Esc.

  vgMessageCenter is the one everything uses unless told otherwise: the
  scene loaders report there, and TvgCommandLineVCL / TvgCommandLineFMX
  show it.  A TvgMessageCenter of your own can be dropped on a form and
  given to them instead.

  Built-in commands: HELP (or ?) lists the commands, CLEAR (or CLS) empties
  the log. }

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections;

type
  TvgMessageKind = (
    mkInfo,         // something worth knowing
    mkWarning,      // a problem got past (a missing material library)
    mkUnsupported,  // a loader met something it cannot handle yet
    mkError,        // something failed
    mkInput         // what was typed, echoed with its prompt
  );
  TvgMessageKinds = set of TvgMessageKind;

  TvgMessage = record
    Kind   : TvgMessageKind;
    Source : string;      // who posted it ('glTF', 'OBJ'...); may be empty
    Text   : string;
    Time   : TDateTime;
    { One line: "[Source] Not supported: Text" (the kind as a word for
      warnings, unsupported and errors). }
    function ToString: string;
  end;

  TvgMessageCenter = class;

  // A command's words after its name; quoted words keep their spaces.
  TvgCommandProc = reference to procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>);
  TvgPromptProc  = reference to procedure(aCenter: TvgMessageCenter; const aInput: string);
  TvgNumberProc  = reference to procedure(aCenter: TvgMessageCenter; aValue: Double);
  TvgPointProc   = reference to procedure(aCenter: TvgMessageCenter; aX, aY, aZ: Double);
  TvgCancelProc  = reference to procedure(aCenter: TvgMessageCenter);

  TvgMessageChange = (
    mcAdded,    // aMessage was posted
    mcCleared,  // the log was emptied
    mcPrompt    // the prompt changed (see Prompt)
  );
  TvgMessageListener = procedure(aCenter: TvgMessageCenter; aChange: TvgMessageChange;
    const aMessage: TvgMessage) of object;
  TvgMessageEvent = procedure(Sender: TObject; const aMessage: TvgMessage) of object;

  TvgCommand = class
  public
    Name    : string;
    Aliases : TArray<string>;
    Help    : string;
    Proc    : TvgCommandProc;
  end;

  TvgMessageCenter = class(TComponent)
  private
    fLock          : TCriticalSection;
    fMessages      : TList<TvgMessage>;
    fPending       : TList<TvgMessage>;    // posted off the main thread
    fQueued        : Boolean;
    fMaxMessages   : Integer;
    fListeners     : TList<TvgMessageListener>;
    fCommands      : TObjectList<TvgCommand>;
    fHistory       : TList<string>;
    fMaxHistory    : Integer;
    fPromptText    : string;
    fPromptProc    : TvgPromptProc;
    fCancelProc    : TvgCancelProc;
    fCommandPrompt : string;
    fLastCommand   : string;
    fRepeatOnEmpty : Boolean;
    fOnMessage     : TvgMessageEvent;
    procedure DeliverPending;
    procedure Notify(aChange: TvgMessageChange; const aMessage: TvgMessage);
    procedure Store(const aMessage: TvgMessage);
    function  GetCount: Integer;
    function  GetMessage(aIndex: Integer): TvgMessage;
    function  GetPrompt: string;
    function  GetPrompting: Boolean;
    procedure SetMaxMessages(aValue: Integer);
    procedure RegisterBuiltIns;
    procedure RunCommand(const aLine: string);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    { Posts a message: kept, then given to the listeners and OnMessage - at
      once on the main thread, from another thread queued to the main
      thread (TThread.Queue, so a console program calls CheckSynchronize). }
    procedure Post(aKind: TvgMessageKind; const aSource, aText: string);
    procedure Info(const aSource, aText: string);
    procedure Warning(const aSource, aText: string);
    procedure Unsupported(const aSource, aText: string);
    procedure Error(const aSource, aText: string);
    procedure Clear;

    { A user interface's own notification; several can listen.  Remove it
      before the listener goes. }
    procedure AddListener(aListener: TvgMessageListener);
    procedure RemoveListener(aListener: TvgMessageListener);

    { aName and aAliases are matched without regard to case.  Registering a
      name again replaces the command. }
    procedure RegisterCommand(const aName: string; const aAliases: array of string;
      const aHelp: string; aProc: TvgCommandProc);
    procedure UnregisterCommand(const aName: string);
    function  FindCommand(const aName: string): TvgCommand;
    function  CommandNames: TArray<string>;

    { A line the user typed: echoed (mkInput, after the prompt), then it
      answers the open prompt, or runs the command it names.  An empty line
      answers a prompt with '' (its default), or repeats the last command
      (RepeatOnEmpty).  A command that raises posts the error and closes its
      prompt. }
    procedure Execute(const aLine: string);

    { The next line typed goes to aProc instead of starting a command - the
      way a command asks for what it needs, one question after another (call
      Prompt again inside aProc).  aOnCancel, if given, runs on CancelPrompt. }
    procedure Prompt(const aText: string; aProc: TvgPromptProc; aOnCancel: TvgCancelProc = nil);
    { A number (invariant: '.' decimal point); an empty line gives aDefault.
      Anything else asks again. }
    procedure PromptNumber(const aText: string; aDefault: Double; aProc: TvgNumberProc;
      aOnCancel: TvgCancelProc = nil);
    { x,y or x,y,z (z defaults to 0).  Anything else asks again. }
    procedure PromptPoint(const aText: string; aProc: TvgPointProc; aOnCancel: TvgCancelProc = nil);
    { AutoCAD's Esc: closes the prompt ('*Cancel*'). }
    procedure CancelPrompt;

    // Splits a line into words; "quoted words" stay one.
    class function SplitArgs(const aLine: string): TArray<string>;

    property Count : Integer read GetCount;
    property Messages[aIndex: Integer]: TvgMessage read GetMessage; default;
    // Lines typed, oldest first (for Up/Down in a command line).
    property History : TList<string> read fHistory;
    // What the input line shows now: the open prompt, else CommandPrompt.
    property PromptText : string read GetPrompt;
    property Prompting  : Boolean read GetPrompting;
  published
    { The oldest messages go once there are more.  Default 1000. }
    property MaxMessages : Integer read fMaxMessages write SetMaxMessages default 1000;
    property MaxHistory  : Integer read fMaxHistory write fMaxHistory default 100;
    // Default 'Command:'.
    property CommandPrompt : string read fCommandPrompt write fCommandPrompt;
    property RepeatOnEmpty : Boolean read fRepeatOnEmpty write fRepeatOnEmpty default True;
    property OnMessage : TvgMessageEvent read fOnMessage write fOnMessage;
  end;

{ The shared centre, made when first asked for.  vgSetMessageCenter puts one
  of your own in its place (nil goes back to the shared one). }
function  vgMessageCenter: TvgMessageCenter;
procedure vgSetMessageCenter(aCenter: TvgMessageCenter);

const
  vgMessageKindNames : array[TvgMessageKind] of string =
    ('Info', 'Warning', 'Not supported', 'Error', 'Input');

implementation

var
  gShared  : TvgMessageCenter = nil;
  gCurrent : TvgMessageCenter = nil;

function vgMessageCenter: TvgMessageCenter;
begin
  if Assigned(gCurrent) then
    Exit(gCurrent);
  if not Assigned(gShared) then
    gShared := TvgMessageCenter.Create(nil);
  Result := gShared;
end;

procedure vgSetMessageCenter(aCenter: TvgMessageCenter);
begin
  gCurrent := aCenter;
end;

{ TvgMessage }

function TvgMessage.ToString: string;
begin
  Result := Text;
  if Kind in [mkWarning, mkUnsupported, mkError] then
    Result := vgMessageKindNames[Kind] + ': ' + Result;
  if Source <> '' then
    Result := '[' + Source + '] ' + Result;
end;

{ TvgMessageCenter }

constructor TvgMessageCenter.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  fLock          := TCriticalSection.Create;
  fMessages      := TList<TvgMessage>.Create;
  fPending       := TList<TvgMessage>.Create;
  fListeners     := TList<TvgMessageListener>.Create;
  fCommands      := TObjectList<TvgCommand>.Create(True);
  fHistory       := TList<string>.Create;
  fMaxMessages   := 1000;
  fMaxHistory    := 100;
  fCommandPrompt := 'Command:';
  fRepeatOnEmpty := True;
  RegisterBuiltIns;
end;

destructor TvgMessageCenter.Destroy;
begin
  TThread.RemoveQueuedEvents(DeliverPending);
  if gCurrent = Self then
    gCurrent := nil;
  fHistory.Free;
  fCommands.Free;
  fListeners.Free;
  fPending.Free;
  fMessages.Free;
  fLock.Free;
  inherited;
end;

procedure TvgMessageCenter.RegisterBuiltIns;
begin
  RegisterCommand('HELP', ['?'], 'Lists the commands',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    var
      C : TvgCommand;
      S : string;
    begin
      for C in aCenter.fCommands do
      begin
        S := C.Name;
        if Length(C.Aliases) > 0 then
          S := S + ' (' + string.Join(', ', C.Aliases) + ')';
        if C.Help <> '' then
          S := S + ' - ' + C.Help;
        aCenter.Info('', S);
      end;
    end);
  RegisterCommand('CLEAR', ['CLS'], 'Empties the message log',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    begin
      aCenter.Clear;
    end);
end;

procedure TvgMessageCenter.Store(const aMessage: TvgMessage);
begin
  fLock.Enter;
  try
    fMessages.Add(aMessage);
    if fMessages.Count > fMaxMessages then
      fMessages.DeleteRange(0, fMessages.Count - fMaxMessages);
  finally
    fLock.Leave;
  end;
end;

procedure TvgMessageCenter.Notify(aChange: TvgMessageChange; const aMessage: TvgMessage);
var
  L : TvgMessageListener;
  I : Integer;
begin
  // A listener may remove itself while being told.
  for I := fListeners.Count - 1 downto 0 do
    if I < fListeners.Count then
    begin
      L := fListeners[I];
      L(Self, aChange, aMessage);
    end;
  if (aChange = mcAdded) and Assigned(fOnMessage) then
    fOnMessage(Self, aMessage);
end;

procedure TvgMessageCenter.Post(aKind: TvgMessageKind; const aSource, aText: string);
var
  M        : TvgMessage;
  NeedPost : Boolean;
begin
  M.Kind   := aKind;
  M.Source := aSource;
  M.Text   := aText;
  M.Time   := Now;
  if TThread.CurrentThread.ThreadID = MainThreadID then
  begin
    DeliverPending;      // keep the order: anything a thread posted first
    Store(M);
    Notify(mcAdded, M);
  end
  else
  begin
    fLock.Enter;
    try
      fPending.Add(M);
      NeedPost := not fQueued;
      fQueued  := True;
    finally
      fLock.Leave;
    end;
    if NeedPost then
      TThread.Queue(nil, DeliverPending);
  end;
end;

procedure TvgMessageCenter.DeliverPending;
var
  Batch : TArray<TvgMessage>;
  M     : TvgMessage;
begin
  fLock.Enter;
  try
    Batch := fPending.ToArray;
    fPending.Clear;
    fQueued := False;
  finally
    fLock.Leave;
  end;
  for M in Batch do
  begin
    Store(M);
    Notify(mcAdded, M);
  end;
end;

procedure TvgMessageCenter.Info(const aSource, aText: string);
begin
  Post(mkInfo, aSource, aText);
end;

procedure TvgMessageCenter.Warning(const aSource, aText: string);
begin
  Post(mkWarning, aSource, aText);
end;

procedure TvgMessageCenter.Unsupported(const aSource, aText: string);
begin
  Post(mkUnsupported, aSource, aText);
end;

procedure TvgMessageCenter.Error(const aSource, aText: string);
begin
  Post(mkError, aSource, aText);
end;

procedure TvgMessageCenter.Clear;
var
  M : TvgMessage;
begin
  fLock.Enter;
  try
    fMessages.Clear;
  finally
    fLock.Leave;
  end;
  M := Default(TvgMessage);
  Notify(mcCleared, M);
end;

function TvgMessageCenter.GetCount: Integer;
begin
  fLock.Enter;
  try
    Result := fMessages.Count;
  finally
    fLock.Leave;
  end;
end;

function TvgMessageCenter.GetMessage(aIndex: Integer): TvgMessage;
begin
  fLock.Enter;
  try
    Result := fMessages[aIndex];
  finally
    fLock.Leave;
  end;
end;

procedure TvgMessageCenter.SetMaxMessages(aValue: Integer);
begin
  if aValue < 1 then aValue := 1;
  fMaxMessages := aValue;
  fLock.Enter;
  try
    if fMessages.Count > fMaxMessages then
      fMessages.DeleteRange(0, fMessages.Count - fMaxMessages);
  finally
    fLock.Leave;
  end;
end;

procedure TvgMessageCenter.AddListener(aListener: TvgMessageListener);
begin
  if not fListeners.Contains(aListener) then
    fListeners.Add(aListener);
end;

procedure TvgMessageCenter.RemoveListener(aListener: TvgMessageListener);
begin
  fListeners.Remove(aListener);
end;

procedure TvgMessageCenter.RegisterCommand(const aName: string; const aAliases: array of string;
  const aHelp: string; aProc: TvgCommandProc);
var
  C : TvgCommand;
  I : Integer;
begin
  UnregisterCommand(aName);
  C := TvgCommand.Create;
  C.Name := UpperCase(aName);
  SetLength(C.Aliases, Length(aAliases));
  for I := 0 to High(aAliases) do
    C.Aliases[I] := UpperCase(aAliases[I]);
  C.Help := aHelp;
  C.Proc := aProc;
  fCommands.Add(C);
end;

procedure TvgMessageCenter.UnregisterCommand(const aName: string);
var
  I : Integer;
begin
  for I := fCommands.Count - 1 downto 0 do
    if SameText(fCommands[I].Name, aName) then
      fCommands.Delete(I);
end;

function TvgMessageCenter.FindCommand(const aName: string): TvgCommand;
var
  C : TvgCommand;
  A : string;
begin
  for C in fCommands do
    if SameText(C.Name, aName) then
      Exit(C);
  for C in fCommands do
    for A in C.Aliases do
      if SameText(A, aName) then
        Exit(C);
  Result := nil;
end;

function TvgMessageCenter.CommandNames: TArray<string>;
var
  I : Integer;
begin
  SetLength(Result, fCommands.Count);
  for I := 0 to fCommands.Count - 1 do
    Result[I] := fCommands[I].Name;
end;

class function TvgMessageCenter.SplitArgs(const aLine: string): TArray<string>;
var
  I      : Integer;
  Word   : string;
  InWord : Boolean;
  Quoted : Boolean;
begin
  Result := nil;
  Word   := '';
  InWord := False;
  Quoted := False;
  for I := 1 to Length(aLine) do
  begin
    if aLine[I] = '"' then
    begin
      Quoted := not Quoted;
      InWord := True;
    end
    else if (aLine[I] <= ' ') and not Quoted then
    begin
      if InWord then
        Result := Result + [Word];
      Word   := '';
      InWord := False;
    end
    else
    begin
      Word   := Word + aLine[I];
      InWord := True;
    end;
  end;
  if InWord then
    Result := Result + [Word];
end;

function TvgMessageCenter.GetPrompt: string;
begin
  if Assigned(fPromptProc) then
    Result := fPromptText
  else
    Result := fCommandPrompt;
end;

function TvgMessageCenter.GetPrompting: Boolean;
begin
  Result := Assigned(fPromptProc);
end;

procedure TvgMessageCenter.Prompt(const aText: string; aProc: TvgPromptProc; aOnCancel: TvgCancelProc);
var
  M : TvgMessage;
begin
  fPromptText := aText;
  fPromptProc := aProc;
  fCancelProc := aOnCancel;
  M := Default(TvgMessage);
  M.Text := aText;
  Notify(mcPrompt, M);
end;

procedure TvgMessageCenter.PromptNumber(const aText: string; aDefault: Double; aProc: TvgNumberProc;
  aOnCancel: TvgCancelProc);
var
  Shown, Text : string;
  Def         : Double;
  Proc        : TvgNumberProc;
  OnCancel    : TvgCancelProc;
begin
  // Copies for the answer to capture.
  Text := aText; Def := aDefault; Proc := aProc; OnCancel := aOnCancel;
  Shown := Format('%s <%s>:', [aText, FloatToStr(aDefault, TFormatSettings.Invariant)]);
  Prompt(Shown,
    procedure(aCenter: TvgMessageCenter; const aInput: string)
    var
      V : Double;
    begin
      if Trim(aInput) = '' then
        Proc(aCenter, Def)
      else if TryStrToFloat(Trim(aInput), V, TFormatSettings.Invariant) then
        Proc(aCenter, V)
      else
      begin
        aCenter.Error('', 'Requires a number.');
        aCenter.PromptNumber(Text, Def, Proc, OnCancel);
      end;
    end, aOnCancel);
end;

procedure TvgMessageCenter.PromptPoint(const aText: string; aProc: TvgPointProc; aOnCancel: TvgCancelProc);
var
  Text     : string;
  Proc     : TvgPointProc;
  OnCancel : TvgCancelProc;
begin
  Text := aText; Proc := aProc; OnCancel := aOnCancel;
  Prompt(aText + ':',
    procedure(aCenter: TvgMessageCenter; const aInput: string)
    var
      Parts : TArray<string>;
      V     : array[0..2] of Double;
      I     : Integer;
      OK    : Boolean;
    begin
      Parts := aInput.Split([',']);
      OK := Length(Parts) in [2, 3];
      V[2] := 0;
      if OK then
        for I := 0 to High(Parts) do
          OK := OK and TryStrToFloat(Trim(Parts[I]), V[I], TFormatSettings.Invariant);
      if OK then
        Proc(aCenter, V[0], V[1], V[2])
      else
      begin
        aCenter.Error('', 'Requires a point: x,y or x,y,z.');
        aCenter.PromptPoint(Text, Proc, OnCancel);
      end;
    end, aOnCancel);
end;

procedure TvgMessageCenter.CancelPrompt;
var
  C : TvgCancelProc;
  M : TvgMessage;
begin
  if not Assigned(fPromptProc) then
    Exit;
  C := fCancelProc;
  fPromptProc := nil;
  fCancelProc := nil;
  fPromptText := '';
  Post(mkInput, '', '*Cancel*');
  M := Default(TvgMessage);
  Notify(mcPrompt, M);
  if Assigned(C) then
    C(Self);
end;

procedure TvgMessageCenter.RunCommand(const aLine: string);
var
  Args : TArray<string>;
  C    : TvgCommand;
begin
  Args := SplitArgs(aLine);
  if Length(Args) = 0 then
    Exit;
  C := FindCommand(Args[0]);
  if not Assigned(C) then
  begin
    Error('', Format('Unknown command "%s".  Type HELP for a list.', [Args[0]]));
    Exit;
  end;
  fLastCommand := aLine;
  C.Proc(Self, Copy(Args, 1, Length(Args) - 1));
end;

procedure TvgMessageCenter.Execute(const aLine: string);
var
  Line : string;
  P    : TvgPromptProc;
  M    : TvgMessage;
begin
  Line := Trim(aLine);
  Post(mkInput, '', Trim(GetPrompt + ' ' + Line));
  if Line <> '' then
  begin
    fHistory.Add(Line);
    if fHistory.Count > fMaxHistory then
      fHistory.DeleteRange(0, fHistory.Count - fMaxHistory);
  end;
  try
    if Assigned(fPromptProc) then
    begin
      // Closed first: the answer may open the next question.
      P := fPromptProc;
      fPromptProc := nil;
      fCancelProc := nil;
      fPromptText := '';
      P(Self, Line);
      if not Assigned(fPromptProc) then
      begin
        M := Default(TvgMessage);
        Notify(mcPrompt, M);
      end;
    end
    else if Line <> '' then
      RunCommand(Line)
    else if fRepeatOnEmpty and (fLastCommand <> '') then
      RunCommand(fLastCommand);
  except
    on E: Exception do
    begin
      fPromptProc := nil;
      fCancelProc := nil;
      fPromptText := '';
      Error('', E.Message);
      M := Default(TvgMessage);
      Notify(mcPrompt, M);
    end;
  end;
end;

initialization

finalization
  FreeAndNil(gShared);

end.
