program MessageCenterTest;

{ Vulkan_Messages: the message centre and its command line, with no window.
  Messages kept and capped, listeners told, a thread's message delivered on
  the main thread; commands with aliases and quoted words, an unknown one,
  HELP and CLEAR, repeating the last command, prompts one after another,
  numbers and points asked again until valid, cancelling, and a command
  that raises.  A loader's warnings and what it does not support reach the
  centre, each feature once a load.  TvgCommandLineVCL is compiled here
  (it needs a window to run). }

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  Vulkan_Messages,
  Vulkan_Components_Scene_Renderer,
  Vulkan_CommandLineVCL;

var
  Failures: Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Writeln('  FAIL ', Name); Inc(Failures); end;
end;

type
  TWatcher = class
    Added, Cleared, Prompts : Integer;
    Last : TvgMessage;
    procedure Changed(aCenter: TvgMessageCenter; aChange: TvgMessageChange;
      const aMessage: TvgMessage);
  end;

procedure TWatcher.Changed(aCenter: TvgMessageCenter; aChange: TvgMessageChange;
  const aMessage: TvgMessage);
begin
  case aChange of
    mcAdded:   begin Inc(Added); Last := aMessage; end;
    mcCleared: Inc(Cleared);
    mcPrompt:  Inc(Prompts);
  end;
end;

function LastText(C: TvgMessageCenter): string;
begin
  if C.Count = 0 then Exit('');
  Result := C[C.Count - 1].Text;
end;

function HasText(C: TvgMessageCenter; const S: string): Boolean;
var I: Integer;
begin
  for I := 0 to C.Count - 1 do
    if Pos(S, C[I].ToString) > 0 then Exit(True);
  Result := False;
end;

procedure TestMessages;
var
  C : TvgMessageCenter;
  W : TWatcher;
  T : TThread;
begin
  Writeln('Messages');
  C := TvgMessageCenter.Create(nil);
  W := TWatcher.Create;
  try
    C.AddListener(W.Changed);
    C.Info('Test', 'hello');
    C.Warning('glTF', 'odd');
    C.Unsupported('glTF', 'skins');
    C.Error('', 'bad');
    Check('four kept', C.Count = 4);
    Check('listener told of each', W.Added = 4);
    Check('kinds kept', (C[0].Kind = mkInfo) and (C[1].Kind = mkWarning) and
      (C[2].Kind = mkUnsupported) and (C[3].Kind = mkError));
    Check('ToString with source and kind', C[2].ToString = '[glTF] Not supported: skins');
    Check('ToString of info has no kind', C[0].ToString = '[Test] hello');
    Check('ToString without source', C[3].ToString = 'Error: bad');

    C.MaxMessages := 3;
    Check('MaxMessages drops the oldest', (C.Count = 3) and (C[0].Text = 'odd'));
    C.Info('', 'four');
    Check('still three, newest last', (C.Count = 3) and (LastText(C) = 'four'));

    C.Clear;
    Check('Clear empties', (C.Count = 0) and (W.Cleared = 1));

    // From another thread: kept for the main thread.
    T := TThread.CreateAnonymousThread(
      procedure
      begin
        C.Warning('Worker', 'from a thread');
      end);
    T.FreeOnTerminate := False;
    T.Start;
    // Not WaitFor: on the main thread it runs queued calls itself.
    while not T.Finished do
      Sleep(1);
    Check('a thread''s message waits for the main thread', C.Count = 0);
    CheckSynchronize;
    Check('delivered by CheckSynchronize', (C.Count = 1) and (LastText(C) = 'from a thread'));
    T.Free;
    Check('listener told on the main thread', W.Last.Source = 'Worker');

    C.RemoveListener(W.Changed);
    C.Info('', 'unheard');
    Check('removed listener not told', W.Last.Text <> 'unheard');
  finally
    C.Free;
    W.Free;
  end;
end;

procedure TestCommands;
var
  C    : TvgMessageCenter;
  Got  : TArray<string>;
  Runs : Integer;
  A    : TArray<string>;
begin
  Writeln('Commands');
  C := TvgMessageCenter.Create(nil);
  try
    Runs := 0;
    C.RegisterCommand('Zoom', ['Z'], 'Zooms',
      procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
      begin
        Inc(Runs);
        Got := aArgs;
      end);
    Check('names upper case', C.FindCommand('zoom').Name = 'ZOOM');
    Check('alias found', C.FindCommand('z') = C.FindCommand('ZOOM'));

    C.Execute('zoom extents "two words"');
    Check('command run', Runs = 1);
    Check('arguments split, quotes kept together', (Length(Got) = 2) and (Got[0] = 'extents') and
      (Got[1] = 'two words'));
    Check('input echoed after the prompt', HasText(C, 'Command: zoom extents'));
    Check('history kept', (C.History.Count = 1) and (C.History[0] = 'zoom extents "two words"'));

    C.Execute('');
    Check('empty line repeats the last command', Runs = 2);
    C.RepeatOnEmpty := False;
    C.Execute('');
    Check('not with RepeatOnEmpty off', Runs = 2);

    C.Execute('Z');
    Check('alias runs it', (Runs = 3) and (Length(Got) = 0));

    C.Execute('nosuch');
    Check('unknown command is an error', (C[C.Count - 1].Kind = mkError) and HasText(C, 'Unknown command "nosuch"'));

    C.Execute('help');
    Check('HELP lists the commands', HasText(C, 'ZOOM (Z) - Zooms') and HasText(C, 'CLEAR (CLS)'));
    C.Execute('cls');
    Check('CLS clears', C.Count = 0);

    C.RegisterCommand('Boom', [], '',
      procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
      begin
        raise Exception.Create('it broke');
      end);
    C.Execute('boom');
    Check('a command that raises posts the error', (C[C.Count - 1].Kind = mkError) and (LastText(C) = 'it broke'));

    C.UnregisterCommand('zoom');
    Check('unregistered', C.FindCommand('zoom') = nil);

    A := TvgMessageCenter.SplitArgs('  a  "b c"d  ');
    Check('SplitArgs', (Length(A) = 2) and (A[0] = 'a') and (A[1] = 'b cd'));
  finally
    C.Free;
  end;
end;

procedure TestPrompts;
var
  C        : TvgMessageCenter;
  Radius   : Double;
  X, Y, Z  : Double;
  Name     : string;
  Cancelled: Boolean;
begin
  Writeln('Prompts');
  C := TvgMessageCenter.Create(nil);
  try
    Radius := -1; Name := ''; Cancelled := False;
    C.RegisterCommand('Circle', [], 'Draws a circle',
      procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
      begin
        aCenter.PromptPoint('Specify center point',
          procedure(aC: TvgMessageCenter; aX, aY, aZ: Double)
          begin
            X := aX; Y := aY; Z := aZ;
            aC.PromptNumber('Specify radius', 2.5,
              procedure(aC2: TvgMessageCenter; aValue: Double)
              begin
                Radius := aValue;
              end);
          end,
          procedure(aC: TvgMessageCenter)
          begin
            Cancelled := True;
          end);
      end);

    Check('prompt shows Command: at first', (C.PromptText = 'Command:') and not C.Prompting);
    C.Execute('circle');
    Check('command asks for a point', C.Prompting and (C.PromptText = 'Specify center point:'));
    C.Execute('1,2');
    Check('point read, z 0', (X = 1) and (Y = 2) and (Z = 0));
    Check('then asks for the radius with its default', C.PromptText = 'Specify radius <2.5>:');
    Check('input echoed after its prompt', HasText(C, 'Specify center point: 1,2'));
    C.Execute('abc');
    Check('not a number: error, asked again', HasText(C, 'Requires a number') and C.Prompting and (Radius = -1));
    C.Execute('');
    Check('empty line takes the default', (Radius = 2.5) and not C.Prompting);
    Check('back to Command:', C.PromptText = 'Command:');

    C.Execute('circle');
    C.Execute('1;2');
    Check('not a point: asked again', HasText(C, 'Requires a point') and C.Prompting);
    C.Execute('4,5,6');
    Check('x,y,z read', (X = 4) and (Y = 5) and (Z = 6));
    C.Execute('3.25');
    Check('typed number read', Radius = 3.25);

    C.Execute('circle');
    C.CancelPrompt;
    Check('cancel closes the prompt', not C.Prompting and HasText(C, '*Cancel*'));
    Check('cancel handler run', Cancelled);

    C.Prompt('Name?',
      procedure(aC: TvgMessageCenter; const aInput: string)
      begin
        Name := aInput;
      end);
    C.Execute('  two words ');
    Check('a prompt takes the whole line, trimmed', Name = 'two words');
  finally
    C.Free;
  end;
end;

type
  TTestLoader = class(TvgSceneLoaderStorer)
  protected
    procedure DoLoadScene; override;
  public
    procedure StoreScene; override;
  end;

procedure TTestLoader.DoLoadScene;
begin
  ClearWarnings;
  AddWarning('a missing file');
  ReportUnsupported('Skins', 'drawn in the rest pose');
  ReportUnsupported('skins', 'again');
  ReportUnsupported('Morph targets');
end;

procedure TTestLoader.StoreScene;
begin
end;

procedure TestLoaderReports;
var
  C : TvgMessageCenter;
  L : TTestLoader;
  I, Skins : Integer;
begin
  Writeln('Loader reports');
  C := TvgMessageCenter.Create(nil);
  L := TTestLoader.Create(nil);
  try
    L.MessageCenter := C;
    L.LoadScene;
    Check('warnings kept on the loader', Length(L.Warnings) = 3);
    Check('unsupported in Warnings too', L.Warnings[1] = 'Not supported: Skins - drawn in the rest pose');
    Check('three messages', C.Count = 3);
    Check('warning posted', (C[0].Kind = mkWarning) and (C[0].Text = 'a missing file'));
    Check('source is the format', C[0].Source = 'TestLoader');
    Check('unsupported posted', (C[1].Kind = mkUnsupported) and (C[1].Text = 'Skins - drawn in the rest pose'));
    Check('detail optional', C[2].Text = 'Morph targets');

    L.LoadScene;
    Skins := 0;
    for I := 0 to C.Count - 1 do
      if Pos('Skins', C[I].Text) > 0 then Inc(Skins);
    Check('each feature once a load, again next load', Skins = 2);

    // No centre of its own: the shared one.
    L.MessageCenter := nil;
    vgMessageCenter.Clear;
    L.LoadScene;
    Check('shared centre by default', vgMessageCenter.Count = 3);

    vgSetMessageCenter(C);
    Check('vgSetMessageCenter replaces it', vgMessageCenter = C);
    vgSetMessageCenter(nil);
    Check('nil goes back to the shared one', vgMessageCenter <> C);

    L.MessageCenter := C;
    C.Free;
    C := nil;
    Check('freed centre let go', L.MessageCenter = nil);
  finally
    L.Free;
    C.Free;
  end;
end;

begin
  try
    TestMessages;
    TestCommands;
    TestPrompts;
    TestLoaderReports;
    if Failures = 0 then
      Writeln('ALL CHECKS PASSED')
    else
    begin
      Writeln(Format('%d CHECK(S) FAILED', [Failures]));
      ExitCode := 1;
    end;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
