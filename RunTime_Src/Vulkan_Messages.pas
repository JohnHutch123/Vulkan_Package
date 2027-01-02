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

  Variables (RegisterVariable and the typed RegisterNumberVariable,
  RegisterSwitchVariable, RegisterChoiceVariable) are AutoCAD's system
  variables: typing the name alone asks 'Enter new value for NAME <now>:',
  the name and a value sets it, SETVAR does the same by name.

  PromptOptions asks with keywords, 'Zoom [All/Extents] <Extents>:': a
  keyword is matched by any unambiguous start of it (e, ext, EXTENTS), and
  PromptChoices says which a user interface can offer to click.  Suggest
  lists the commands a half-typed name could be, for a suggestion list.

  Suggestions says what a command line offers under its input as it is
  typed: the commands it could be, or the open prompt's keywords.  Quick
  keys (KeyBindings, BindKey, RunKey) run a line from a key: 'F8' or
  'Ctrl+E' = 'PERSPECTIVE T'.

  Built-in commands: HELP (or ?) lists the commands, CLEAR (or CLS) empties
  the log, SETVAR (SET) sets or lists the variables, KEYS lists the quick
  keys, BINDKEY and UNBINDKEY change them.  F1 runs HELP. }

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.StrUtils,
  System.SyncObjs,
  System.Generics.Defaults,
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
  // The keyword chosen at PromptOptions, by its index in the list.
  TvgOptionProc  = reference to procedure(aCenter: TvgMessageCenter; aIndex: Integer);
  // A variable's value as text, and setting it from text (raise to refuse).
  TvgGetValueFunc = reference to function: string;
  TvgSetValueProc = reference to procedure(aCenter: TvgMessageCenter; const aValue: string);
  TvgGetNumberFunc = reference to function: Double;
  TvgSetNumberProc = reference to procedure(aValue: Double);
  TvgGetSwitchFunc = reference to function: Boolean;
  TvgSetSwitchProc = reference to procedure(aValue: Boolean);
  TvgGetChoiceFunc = reference to function: Integer;
  TvgSetChoiceProc = reference to procedure(aIndex: Integer);

  // One line of a command line's suggestion list.
  TvgSuggestion = record
    Text    : string;   // what choosing it types: a command's name, a keyword
    Caption : string;   // 'ZOOM (Z)', or the keyword
    Detail  : string;   // the help ('= value' first for a variable)
    Keyword : Boolean;  // an open prompt's keyword: choosing it answers the prompt
  end;

  TvgCommandKind = (
    ckCommand,   // does something
    ckVariable   // a setting: typed alone it asks for a new value
  );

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
    Kind    : TvgCommandKind;
    // A variable's value now, as text (nil for a command).
    GetValue : TvgGetValueFunc;
    // The value, or '' for a command or one that cannot be read.
    function Value: string;
  end;

  TvgMessageCenter = class(TComponent)
  private
    fLock          : TCriticalSection;
    fConstructed   : Boolean;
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
    fPromptChoices : TArray<string>;
    fOnMessage     : TvgMessageEvent;
    fKeyBindings   : TStrings;
    procedure SetKeyBindings(const Value: TStrings);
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
    { Once whole it tells the owner's other components again (opInsert):
      the notice TComponent.Create sent came before its lists were made, so
      a command line dropped first links to it here (see Constructed). }
    procedure AfterConstruction; override;
    { True once constructed; a component ignores the earlier notice. }
    property Constructed : Boolean read fConstructed;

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
    { The commands and variables a half-typed name could be, for a list of
      suggestions: those whose name or an alias starts with aText first
      (by name), then those with aText elsewhere in the name or help.  Empty
      aText: all of them. }
    function  Suggest(const aText: string): TArray<TvgCommand>;

    { A variable (ckVariable): aName and a value sets it through aSet, the
      name alone asks 'Enter new value for NAME <value now>:' (an empty
      answer keeps it).  aSet raises to refuse a value; the error is shown
      and nothing changes.  Set, it says 'NAME = value'. }
    procedure RegisterVariable(const aName: string; const aAliases: array of string;
      const aHelp: string; aGet: TvgGetValueFunc; aSet: TvgSetValueProc);
    { A number (invariant '.'), kept within aMin..aMax. }
    procedure RegisterNumberVariable(const aName: string; const aAliases: array of string;
      const aHelp: string; aGet: TvgGetNumberFunc; aSet: TvgSetNumberProc;
      aMin: Double = -MaxDouble; aMax: Double = MaxDouble);
    { On or off, shown as 1 or 0: takes 1, 0, ON, OFF, YES, NO, TRUE, FALSE,
      or T for the other of what it is now. }
    procedure RegisterSwitchVariable(const aName: string; const aAliases: array of string;
      const aHelp: string; aGet: TvgGetSwitchFunc; aSet: TvgSetSwitchProc);
    { One of aChoices, by keyword (any unambiguous start of it) or number
      (0 first); asked for with PromptOptions. }
    procedure RegisterChoiceVariable(const aName: string; const aAliases: array of string;
      const aHelp: string; const aChoices: array of string;
      aGet: TvgGetChoiceFunc; aSet: TvgSetChoiceProc);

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
    { Keywords: 'aText [One/Two] <aDefault>:' (no <> when aDefault is
      empty).  An empty answer takes aDefault; otherwise the keyword the
      answer is an unambiguous start of (case aside).  Anything else goes to
      aOther when given (a number, a name), else asks again. }
    procedure PromptOptions(const aText: string; const aOptions: array of string;
      const aDefault: string; aProc: TvgOptionProc; aOther: TvgPromptProc = nil;
      aOnCancel: TvgCancelProc = nil);
    { AutoCAD's Esc: closes the prompt ('*Cancel*'). }
    procedure CancelPrompt;

    // The index in aOptions that aInput picks: exact, else the only one it
    // starts; -1 for none, -2 when more than one start with it.
    class function MatchOption(const aInput: string; const aOptions: array of string): Integer;

    { What a command line lists under aInput, the text in its input line:
      with a PromptOptions prompt open, the keywords aInput is a start of
      (all of them for empty aInput); with no prompt open and aInput one
      word, the commands it could be (Suggest); otherwise none. }
    function  Suggestions(const aInput: string): TArray<TvgSuggestion>;
    { The longest text every command starting with aInput starts with
      (Tab), upper case; aInput itself when none does.  Followed by a space
      when only one command is left. }
    function  Complete(const aInput: string): string;

    { Quick keys.  aKey as KeyName writes it ('F8', 'Ctrl+E',
      'Ctrl+Shift+Z'; case aside); aLine is what runs, as if typed.  An
      empty aLine removes the binding. }
    procedure BindKey(const aKey, aLine: string);
    function  KeyBinding(const aKey: string): string;
    { Runs aKey's line, closing any open prompt first; False, and nothing
      done, when aKey has none. }
    function  RunKey(const aKey: string): Boolean;
    { A key's name for KeyBindings: aKey a virtual key code (VK_ / vk,
      the same numbers in VCL and FMX) with its modifiers, as 'Ctrl+Shift+F5'.
      '' for a modifier alone or a key with no name. }
    class function KeyName(aKey: Word; aCtrl, aShift, aAlt: Boolean): string;
    // aKey written as KeyName writes it ('ctrl+e' gives 'Ctrl+E').
    class function NormalizeKey(const aKey: string): string;
    { True for a key a command line's input should run as a quick key
      rather than type: a function key, or any key with Ctrl or Alt. }
    class function IsQuickKey(aKey: Word; aCtrl, aAlt: Boolean): Boolean;

    // Splits a line into words; "quoted words" stay one.
    class function SplitArgs(const aLine: string): TArray<string>;

    property Count : Integer read GetCount;
    property Messages[aIndex: Integer]: TvgMessage read GetMessage; default;
    // Lines typed, oldest first (for Up/Down in a command line).
    property History : TList<string> read fHistory;
    // What the input line shows now: the open prompt, else CommandPrompt.
    property PromptText : string read GetPrompt;
    property Prompting  : Boolean read GetPrompting;
    // The open PromptOptions' keywords, for buttons or a list; else empty.
    property PromptChoices : TArray<string> read fPromptChoices;
  published
    { The oldest messages go once there are more.  Default 1000. }
    property MaxMessages : Integer read fMaxMessages write SetMaxMessages default 1000;
    property MaxHistory  : Integer read fMaxHistory write fMaxHistory default 100;
    // Default 'Command:'.
    property CommandPrompt : string read fCommandPrompt write fCommandPrompt;
    property RepeatOnEmpty : Boolean read fRepeatOnEmpty write fRepeatOnEmpty default True;
    property OnMessage : TvgMessageEvent read fOnMessage write fOnMessage;
    { Quick keys, one 'Key=line' each ('F8=PERSPECTIVE T').  Default
      F1=HELP. }
    property KeyBindings : TStrings read fKeyBindings write SetKeyBindings;
  end;

{ The shared centre, made when first asked for.  vgSetMessageCenter puts one
  of your own in its place (nil goes back to the shared one). }
function  vgMessageCenter: TvgMessageCenter;
procedure vgSetMessageCenter(aCenter: TvgMessageCenter);

{ Design-time linking, for components that use a centre.  vgDesignAutoLink:
  aComponent was just dropped on a form or module in the IDE (not loading,
  not pasted).  vgFindMessageCenter: the first whole centre aOwner owns, or
  nil.  vgDesignLinkable: aComponent is a whole centre with the same owner
  as aUser, which was dropped at design time - link it if aUser has none. }
function  vgDesignAutoLink(aComponent: TComponent): Boolean;
function  vgFindMessageCenter(aOwner: TComponent): TvgMessageCenter;
function  vgDesignLinkable(aUser, aComponent: TComponent): Boolean;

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

type
  TvgMessageComponentAccess = class(TComponent);

function vgDesignAutoLink(aComponent: TComponent): Boolean;
begin
  Result := Assigned(aComponent) and Assigned(aComponent.Owner) and
    (csDesigning in aComponent.ComponentState) and
    not (csLoading in aComponent.ComponentState) and
    not (csLoading in aComponent.Owner.ComponentState);
end;

function vgFindMessageCenter(aOwner: TComponent): TvgMessageCenter;
var
  I : Integer;
  C : TComponent;
begin
  Result := nil;
  if not Assigned(aOwner) then
    Exit;
  for I := 0 to aOwner.ComponentCount - 1 do
  begin
    C := aOwner.Components[I];
    if (C is TvgMessageCenter) and TvgMessageCenter(C).Constructed then
      Exit(TvgMessageCenter(C));
  end;
end;

function vgDesignLinkable(aUser, aComponent: TComponent): Boolean;
begin
  Result := (aComponent is TvgMessageCenter) and
    TvgMessageCenter(aComponent).Constructed and
    (aComponent.Owner = aUser.Owner) and vgDesignAutoLink(aUser);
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

{ TvgCommand }

function TvgCommand.Value: string;
begin
  Result := '';
  if Assigned(GetValue) then
  try
    Result := GetValue();
  except
    Result := '';
  end;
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
  fKeyBindings   := TStringList.Create;
  fKeyBindings.Values['F1'] := 'HELP';
  fRepeatOnEmpty := True;
  RegisterBuiltIns;
end;

procedure TvgMessageCenter.AfterConstruction;
var
  I : Integer;
begin
  inherited;
  fConstructed := True;
  if not (Assigned(Owner) and (csDesigning in ComponentState)) then
    Exit;
  I := Owner.ComponentCount - 1;
  while I >= 0 do
  begin
    if (I < Owner.ComponentCount) and (Owner.Components[I] <> Self) then
      TvgMessageComponentAccess(Owner.Components[I]).Notification(Self, opInsert);
    Dec(I);
  end;
end;

destructor TvgMessageCenter.Destroy;
begin
  TThread.RemoveQueuedEvents(DeliverPending);
  if gCurrent = Self then
    gCurrent := nil;
  fHistory.Free;
  fKeyBindings.Free;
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
        if C.Kind = ckVariable then
          S := S + ' = ' + C.Value;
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
  RegisterCommand('KEYS', [], 'Lists the quick keys',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    var
      I : Integer;
    begin
      if aCenter.fKeyBindings.Count = 0 then
        aCenter.Info('', 'No quick keys.');
      for I := 0 to aCenter.fKeyBindings.Count - 1 do
        aCenter.Info('', aCenter.fKeyBindings.Names[I] + '  ' + aCenter.fKeyBindings.ValueFromIndex[I]);
    end);
  RegisterCommand('BINDKEY', [], 'Makes a quick key: BINDKEY F8 PERSPECTIVE T',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    begin
      if (Length(aArgs) < 2) or (NormalizeKey(aArgs[0]) = '') then
        raise EConvertError.Create('Requires a key and a command: BINDKEY Ctrl+E ZOOM E');
      aCenter.BindKey(aArgs[0], string.Join(' ', Copy(aArgs, 1, Length(aArgs) - 1)));
      aCenter.Info('', NormalizeKey(aArgs[0]) + '  ' + aCenter.KeyBinding(aArgs[0]));
    end);
  RegisterCommand('UNBINDKEY', [], 'Removes a quick key',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    begin
      if Length(aArgs) < 1 then
        raise EConvertError.Create('Requires a key: UNBINDKEY F8');
      aCenter.BindKey(aArgs[0], '');
    end);
  RegisterCommand('SETVAR', ['SET'], 'Sets a variable, or lists them all with ?',
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    var
      Run : TvgPromptProc;
    begin
      Run :=
        procedure(aCenter: TvgMessageCenter; const aInput: string)
        var
          Words : TArray<string>;
          C     : TvgCommand;
          Found : Boolean;
        begin
          Words := SplitArgs(aInput);
          if Length(Words) = 0 then
            Exit;
          if Words[0] = '?' then
          begin
            Found := False;
            for C in aCenter.fCommands do
              if C.Kind = ckVariable then
              begin
                aCenter.Info('', C.Name + ' = ' + C.Value);
                Found := True;
              end;
            if not Found then
              aCenter.Info('', 'No variables.');
            Exit;
          end;
          C := aCenter.FindCommand(Words[0]);
          if not Assigned(C) or (C.Kind <> ckVariable) then
          begin
            aCenter.Error('', Format('Unknown variable "%s".  Type SETVAR ? for a list.', [Words[0]]));
            Exit;
          end;
          C.Proc(aCenter, Copy(Words, 1, Length(Words) - 1));
        end;
      if Length(aArgs) > 0 then
        Run(aCenter, string.Join(' ', aArgs))
      else
        aCenter.Prompt('Enter variable name or [?]:', Run);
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

function TvgMessageCenter.Suggest(const aText: string): TArray<TvgCommand>;
var
  C      : TvgCommand;
  A, T   : string;
  Starts : Boolean;
  First, Rest : TList<TvgCommand>;
begin
  T := UpperCase(Trim(aText));
  First := TList<TvgCommand>.Create;
  Rest  := TList<TvgCommand>.Create;
  try
    for C in fCommands do
    begin
      Starts := C.Name.StartsWith(T);
      for A in C.Aliases do
        Starts := Starts or A.StartsWith(T);
      if Starts then
        First.Add(C)
      else if (T <> '') and ((Pos(T, C.Name) > 0) or (Pos(T, UpperCase(C.Help)) > 0)) then
        Rest.Add(C);
    end;
    First.Sort(TComparer<TvgCommand>.Construct(
      function(const L, R: TvgCommand): Integer
      begin
        Result := CompareStr(L.Name, R.Name);
      end));
    Result := First.ToArray + Rest.ToArray;
  finally
    Rest.Free;
    First.Free;
  end;
end;

procedure TvgMessageCenter.RegisterVariable(const aName: string; const aAliases: array of string;
  const aHelp: string; aGet: TvgGetValueFunc; aSet: TvgSetValueProc);
var
  Name : string;
  Get  : TvgGetValueFunc;
  Put  : TvgSetValueProc;
  C    : TvgCommand;
begin
  Name := UpperCase(aName);
  Get  := aGet;
  Put  := aSet;
  RegisterCommand(aName, aAliases, aHelp,
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    var
      Apply : TvgPromptProc;
    begin
      Apply :=
        procedure(aCenter: TvgMessageCenter; const aInput: string)
        begin
          if Trim(aInput) = '' then
            Exit;   // kept
          Put(aCenter, Trim(aInput));
          aCenter.Info('', Name + ' = ' + Get());
        end;
      if Length(aArgs) > 0 then
        Apply(aCenter, string.Join(' ', aArgs))
      else
        aCenter.Prompt(Format('Enter new value for %s <%s>:', [Name, Get()]), Apply);
    end);
  C := FindCommand(aName);
  C.Kind     := ckVariable;
  C.GetValue := aGet;
end;

procedure TvgMessageCenter.RegisterNumberVariable(const aName: string; const aAliases: array of string;
  const aHelp: string; aGet: TvgGetNumberFunc; aSet: TvgSetNumberProc; aMin, aMax: Double);
var
  Get    : TvgGetNumberFunc;
  Put    : TvgSetNumberProc;
  Lo, Hi : Double;
begin
  Get := aGet; Put := aSet; Lo := aMin; Hi := aMax;
  RegisterVariable(aName, aAliases, aHelp,
    function: string
    begin
      Result := FloatToStr(Get(), TFormatSettings.Invariant);
    end,
    procedure(aCenter: TvgMessageCenter; const aValue: string)
    var
      V : Double;
    begin
      if not TryStrToFloat(aValue, V, TFormatSettings.Invariant) then
        raise EConvertError.Create('Requires a number.');
      if (V < Lo) or (V > Hi) then
        raise EConvertError.CreateFmt('Requires a value from %s to %s.',
          [FloatToStr(Lo, TFormatSettings.Invariant), FloatToStr(Hi, TFormatSettings.Invariant)]);
      Put(V);
    end);
end;

procedure TvgMessageCenter.RegisterSwitchVariable(const aName: string; const aAliases: array of string;
  const aHelp: string; aGet: TvgGetSwitchFunc; aSet: TvgSetSwitchProc);
var
  Get : TvgGetSwitchFunc;
  Put : TvgSetSwitchProc;
begin
  Get := aGet; Put := aSet;
  RegisterVariable(aName, aAliases, aHelp,
    function: string
    begin
      if Get() then Result := '1' else Result := '0';
    end,
    procedure(aCenter: TvgMessageCenter; const aValue: string)
    var
      V : string;
    begin
      V := UpperCase(aValue);
      if (V = '1') or (V = 'ON') or (V = 'YES') or (V = 'TRUE') then
        Put(True)
      else if (V = '0') or (V = 'OFF') or (V = 'NO') or (V = 'FALSE') then
        Put(False)
      else if V = 'T' then
        Put(not Get())
      else
        raise EConvertError.Create('Requires 1 or 0 (ON or OFF, T to toggle).');
    end);
end;

procedure TvgMessageCenter.RegisterChoiceVariable(const aName: string; const aAliases: array of string;
  const aHelp: string; const aChoices: array of string; aGet: TvgGetChoiceFunc; aSet: TvgSetChoiceProc);
var
  Name    : string;
  Choices : TArray<string>;
  Get     : TvgGetChoiceFunc;
  Put     : TvgSetChoiceProc;
  GetText : TvgGetValueFunc;
  PutText : TvgSetValueProc;
  C       : TvgCommand;
  I       : Integer;
begin
  Name := UpperCase(aName);
  SetLength(Choices, Length(aChoices));
  for I := 0 to High(aChoices) do
    Choices[I] := aChoices[I];
  Get := aGet; Put := aSet;
  GetText :=
    function: string
    var
      K : Integer;
    begin
      K := Get();
      if (K >= 0) and (K <= High(Choices)) then Result := Choices[K] else Result := IntToStr(K);
    end;
  PutText :=
    procedure(aCenter: TvgMessageCenter; const aValue: string)
    var
      K, N : Integer;
    begin
      K := MatchOption(aValue, Choices);
      if (K < 0) and TryStrToInt(aValue, N) and (N >= 0) and (N <= High(Choices)) then
        K := N;
      if K < 0 then
        raise EConvertError.CreateFmt('Requires one of %s.', [string.Join(', ', Choices)]);
      Put(K);
    end;
  RegisterCommand(aName, aAliases, aHelp,
    procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
    begin
      if Length(aArgs) > 0 then
      begin
        PutText(aCenter, string.Join(' ', aArgs));
        aCenter.Info('', Name + ' = ' + GetText());
      end
      else
        aCenter.PromptOptions('Enter new value for ' + Name, Choices, GetText(),
          procedure(aCenter: TvgMessageCenter; aIndex: Integer)
          begin
            Put(aIndex);
            aCenter.Info('', Name + ' = ' + GetText());
          end);
    end);
  C := FindCommand(aName);
  C.Kind     := ckVariable;
  C.GetValue := GetText;
end;

class function TvgMessageCenter.MatchOption(const aInput: string; const aOptions: array of string): Integer;
var
  I : Integer;
  T : string;
begin
  Result := -1;
  T := Trim(aInput);
  if T = '' then
    Exit;
  for I := 0 to High(aOptions) do
    if SameText(aOptions[I], T) then
      Exit(I);
  for I := 0 to High(aOptions) do
    if StartsText(T, aOptions[I]) then
    begin
      if Result >= 0 then
        Exit(-2);
      Result := I;
    end;
end;

function TvgMessageCenter.Suggestions(const aInput: string): TArray<TvgSuggestion>;
var
  T : string;
  O : string;
  C : TvgCommand;
  S : TvgSuggestion;
begin
  Result := nil;
  T := Trim(aInput);
  if Assigned(fPromptProc) then
  begin
    for O in fPromptChoices do
      if (T = '') or StartsText(T, O) then
      begin
        S := Default(TvgSuggestion);
        S.Text := O; S.Caption := O; S.Keyword := True;
        Result := Result + [S];
      end;
    Exit;
  end;
  if (T = '') or (Pos(' ', T) > 0) then
    Exit;
  for C in Suggest(T) do
  begin
    S := Default(TvgSuggestion);
    S.Text := C.Name;
    S.Caption := C.Name;
    if Length(C.Aliases) > 0 then
      S.Caption := S.Caption + ' (' + string.Join(', ', C.Aliases) + ')';
    S.Detail := C.Help;
    if C.Kind = ckVariable then
      S.Detail := '= ' + C.Value + '   ' + C.Help;
    Result := Result + [S];
  end;
end;

function TvgMessageCenter.Complete(const aInput: string): string;
var
  T, P, N : string;
  C       : TvgCommand;
  Count   : Integer;
  I       : Integer;
begin
  T := UpperCase(Trim(aInput));
  Result := aInput;
  if (T = '') or (Pos(' ', T) > 0) or Assigned(fPromptProc) then
    Exit;
  P := '';
  Count := 0;
  for C in fCommands do
    if C.Name.StartsWith(T) then
    begin
      N := C.Name;
      if Count = 0 then
        P := N
      else
      begin
        I := 0;
        while (I < Length(P)) and (I < Length(N)) and (P[I + 1] = N[I + 1]) do
          Inc(I);
        P := Copy(P, 1, I);
      end;
      Inc(Count);
    end;
  if Count = 0 then
    Exit;
  Result := P;
  if Count = 1 then
    Result := Result + ' ';
end;

procedure TvgMessageCenter.SetKeyBindings(const Value: TStrings);
begin
  fKeyBindings.Assign(Value);
end;

procedure TvgMessageCenter.BindKey(const aKey, aLine: string);
var
  K : string;
  I : Integer;
begin
  K := NormalizeKey(aKey);
  if K = '' then
    Exit;
  // Values[] matches names without regard to case; keep one spelling.
  I := fKeyBindings.IndexOfName(K);
  if I >= 0 then
    fKeyBindings.Delete(I);
  if Trim(aLine) <> '' then
    fKeyBindings.Add(K + '=' + Trim(aLine));
end;

function TvgMessageCenter.KeyBinding(const aKey: string): string;
var
  I : Integer;
begin
  Result := '';
  for I := 0 to fKeyBindings.Count - 1 do
    if SameText(NormalizeKey(fKeyBindings.Names[I]), NormalizeKey(aKey)) then
      Exit(fKeyBindings.ValueFromIndex[I]);
end;

function TvgMessageCenter.RunKey(const aKey: string): Boolean;
var
  L : string;
begin
  L := KeyBinding(aKey);
  Result := (NormalizeKey(aKey) <> '') and (L <> '');
  if not Result then
    Exit;
  if Assigned(fPromptProc) then
    CancelPrompt;
  Execute(L);
end;

class function TvgMessageCenter.KeyName(aKey: Word; aCtrl, aShift, aAlt: Boolean): string;
var
  K : string;
begin
  case aKey of
    $70..$87 : K := 'F' + IntToStr(aKey - $70 + 1);      // F1..F24
    $30..$39, $41..$5A : K := Char(aKey);                // 0..9, A..Z
    $60..$69 : K := 'Num' + IntToStr(aKey - $60);
    $20 : K := 'Space';
    $21 : K := 'PgUp';
    $22 : K := 'PgDn';
    $23 : K := 'End';
    $24 : K := 'Home';
    $25 : K := 'Left';
    $26 : K := 'Up';
    $27 : K := 'Right';
    $28 : K := 'Down';
    $2D : K := 'Ins';
    $2E : K := 'Del';
    $6A : K := 'Num*';
    $6B : K := 'Num+';
    $6D : K := 'Num-';
    $6F : K := 'Num/';
    $BB : K := '=';
    $BD : K := '-';
  else
    K := '';
  end;
  Result := '';
  if K = '' then
    Exit;
  if aCtrl then Result := Result + 'Ctrl+';
  if aShift then Result := Result + 'Shift+';
  if aAlt then Result := Result + 'Alt+';
  Result := Result + K;
end;

class function TvgMessageCenter.NormalizeKey(const aKey: string): string;
var
  Parts   : TArray<string>;
  P, K    : string;
  Ctrl, Shift, Alt : Boolean;
  I       : Integer;
begin
  Result := '';
  // 'Ctrl++' would split badly; '+' is not a key name here.
  Parts := Trim(aKey).Split(['+']);
  if Length(Parts) = 0 then
    Exit;
  Ctrl := False; Shift := False; Alt := False;
  for I := 0 to High(Parts) - 1 do
  begin
    P := UpperCase(Trim(Parts[I]));
    if (P = 'CTRL') or (P = 'CONTROL') then Ctrl := True
    else if P = 'SHIFT' then Shift := True
    else if P = 'ALT' then Alt := True
    else Exit;
  end;
  K := Trim(Parts[High(Parts)]);
  if K = '' then
    Exit;
  if Length(K) = 1 then
    K := UpperCase(K)
  else if (UpperCase(K[1]) = 'F') and (StrToIntDef(Copy(K, 2, MaxInt), 0) > 0) then
    K := 'F' + Copy(K, 2, MaxInt)
  else
  begin
    K := UpperCase(K);
    if K = 'SPACE' then K := 'Space'
    else if K = 'PGUP' then K := 'PgUp'
    else if K = 'PGDN' then K := 'PgDn'
    else if K = 'END' then K := 'End'
    else if K = 'HOME' then K := 'Home'
    else if K = 'LEFT' then K := 'Left'
    else if K = 'UP' then K := 'Up'
    else if K = 'RIGHT' then K := 'Right'
    else if K = 'DOWN' then K := 'Down'
    else if (K = 'INS') or (K = 'INSERT') then K := 'Ins'
    else if (K = 'DEL') or (K = 'DELETE') then K := 'Del'
    else if K.StartsWith('NUM') then K := 'Num' + Copy(K, 4, MaxInt)
    else Exit;
  end;
  if Ctrl then Result := Result + 'Ctrl+';
  if Shift then Result := Result + 'Shift+';
  if Alt then Result := Result + 'Alt+';
  Result := Result + K;
end;

class function TvgMessageCenter.IsQuickKey(aKey: Word; aCtrl, aAlt: Boolean): Boolean;
begin
  Result := (aKey >= $70) and (aKey <= $87);   // F1..F24
  if (aCtrl or aAlt) and not (aKey in [$10, $11, $12]) then
    Result := True;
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
  fPromptChoices := nil;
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

procedure TvgMessageCenter.PromptOptions(const aText: string; const aOptions: array of string;
  const aDefault: string; aProc: TvgOptionProc; aOther: TvgPromptProc; aOnCancel: TvgCancelProc);
var
  Text, Def, Shown : string;
  Options  : TArray<string>;
  Proc     : TvgOptionProc;
  Other    : TvgPromptProc;
  OnCancel : TvgCancelProc;
  I        : Integer;
begin
  Text := aText; Def := aDefault; Proc := aProc; Other := aOther; OnCancel := aOnCancel;
  SetLength(Options, Length(aOptions));
  for I := 0 to High(aOptions) do
    Options[I] := aOptions[I];
  Shown := aText + ' [' + string.Join('/', Options) + ']';
  if Def <> '' then
    Shown := Shown + ' <' + Def + '>';
  Prompt(Shown + ':',
    procedure(aCenter: TvgMessageCenter; const aInput: string)
    var
      K : Integer;
      A : string;
    begin
      A := Trim(aInput);
      if A = '' then
        A := Def;
      K := MatchOption(A, Options);
      if K >= 0 then
        Proc(aCenter, K)
      else if (A <> '') and Assigned(Other) and (K = -1) then
        Other(aCenter, A)
      else
      begin
        if K = -2 then
          aCenter.Error('', Format('"%s" could be more than one option.', [A]))
        else
          aCenter.Error('', 'Requires one of the options in [ ].');
        aCenter.PromptOptions(Text, Options, Def, Proc, Other, OnCancel);
      end;
    end, aOnCancel);
  // After Prompt, which clears them.
  fPromptChoices := Options;
  if Length(Options) > 0 then
    Notify(mcPrompt, Default(TvgMessage));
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
  fPromptChoices := nil;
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
      fPromptChoices := nil;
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
      fPromptChoices := nil;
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
