program ViewCommandsTest;

{$APPTYPE CONSOLE}

{ Vulkan_Messages variables and keyword prompts, and Vulkan_ViewCommands:
  TvgViewCommands registering AutoCAD style commands in a message centre and
  driving a tool manager's camera through them.  No Vulkan device: the
  scene's bounds are CPU data and the camera is pure maths. }

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  PasVulkan.Math,
  PasVulkan.Math.Double,
  Vulkan_Messages,
  Vulkan_WorldAxes,
  Vulkan_Components_Camera,
  Vulkan_Components,
  Vulkan_Components_DataStore,
  Vulkan_Components_Scene_Renderer,
  Vulkan_ViewCommands;

var
  Failures: Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Writeln('  FAIL ', Name); Inc(Failures); end;
end;

function Near(A, B: Double; Tol: Double = 1e-6): Boolean;
begin
  Result := Abs(A - B) <= Tol;
end;

function LastText(C: TvgMessageCenter): string;
begin
  if C.Count = 0 then Result := '' else Result := C[C.Count - 1].Text;
end;

function LastKind(C: TvgMessageCenter): TvgMessageKind;
begin
  if C.Count = 0 then Result := mkInfo else Result := C[C.Count - 1].Kind;
end;

function HasText(C: TvgMessageCenter; const S: string): Boolean;
var
  I : Integer;
begin
  for I := 0 to C.Count - 1 do
    if Pos(S, C[I].Text) > 0 then Exit(True);
  Result := False;
end;

procedure TestVariables;
var
  C      : TvgMessageCenter;
  Num    : Double;
  Sw     : Boolean;
  Choice : Integer;
  Text   : string;
  S      : TArray<TvgCommand>;
begin
  Writeln('--- variables, keyword prompts, suggestions ---');
  Num := 1.5; Sw := False; Choice := 0; Text := 'abc';
  C := TvgMessageCenter.Create(nil);
  try
    C.RegisterNumberVariable('SIZE', ['SZ'], 'A size',
      function: Double begin Result := Num; end,
      procedure(aValue: Double) begin Num := aValue; end, 0, 10);
    C.RegisterSwitchVariable('GRID', [], 'Grid on or off',
      function: Boolean begin Result := Sw; end,
      procedure(aValue: Boolean) begin Sw := aValue; end);
    C.RegisterChoiceVariable('MODE', [], 'A mode', ['Unlit', 'Headlight', 'Scene'],
      function: Integer begin Result := Choice; end,
      procedure(aIndex: Integer) begin Choice := aIndex; end);
    C.RegisterVariable('NAME', [], 'A name',
      function: string begin Result := Text; end,
      procedure(aCenter: TvgMessageCenter; const aValue: string) begin Text := aValue; end);

    Check('a variable is ckVariable', C.FindCommand('size').Kind = ckVariable);
    Check('its value as text', C.FindCommand('SZ').Value = '1.5');

    C.Execute('size 2.25');
    Check('name and value sets it', Near(Num, 2.25) and (LastText(C) = 'SIZE = 2.25'));
    C.Execute('size');
    Check('the name alone asks, showing the value', C.Prompting and (C.PromptText = 'Enter new value for SIZE <2.25>:'));
    C.Execute('');
    Check('an empty answer keeps it', not C.Prompting and Near(Num, 2.25));
    C.Execute('sz 11');
    Check('out of range refused', (LastKind(C) = mkError) and Near(Num, 2.25));
    C.Execute('size abc');
    Check('not a number refused', (LastKind(C) = mkError) and Near(Num, 2.25));

    C.Execute('grid on');
    Check('switch ON', Sw and (LastText(C) = 'GRID = 1'));
    C.Execute('grid t');
    Check('switch T toggles', not Sw);
    C.Execute('grid maybe');
    Check('switch refuses a word', (LastKind(C) = mkError) and not Sw);

    C.Execute('mode head');
    Check('choice by a start of its keyword', (Choice = 1) and (LastText(C) = 'MODE = Headlight'));
    C.Execute('mode 2');
    Check('choice by number', Choice = 2);
    C.Execute('mode');
    Check('choice asks with its keywords', C.Prompting and
      (C.PromptText = 'Enter new value for MODE [Unlit/Headlight/Scene] <Scene>:') and
      (Length(C.PromptChoices) = 3) and (C.PromptChoices[0] = 'Unlit'));
    C.Execute('u');
    Check('answered by a start of a keyword', (Choice = 0) and not C.Prompting and (Length(C.PromptChoices) = 0));

    C.Execute('name "two words"');
    Check('text variable keeps its words', Text = 'two words');

    C.Execute('setvar size 3');
    Check('SETVAR sets by name', Near(Num, 3));
    C.Execute('setvar ?');
    Check('SETVAR ? lists the variables', HasText(C, 'GRID = 0') and HasText(C, 'MODE = Unlit'));
    C.Execute('setvar nosuch 1');
    Check('SETVAR refuses an unknown one', LastKind(C) = mkError);
    C.Execute('help');
    Check('HELP shows a variable''s value', HasText(C, 'SIZE (SZ) = 3 - A size'));

    Check('MatchOption exact', TvgMessageCenter.MatchOption('seiso', ['SWiso', 'SEiso']) = 1);
    Check('MatchOption start', TvgMessageCenter.MatchOption('sw', ['SWiso', 'SEiso']) = 0);
    Check('MatchOption ambiguous', TvgMessageCenter.MatchOption('s', ['SWiso', 'SEiso']) = -2);
    Check('MatchOption none', TvgMessageCenter.MatchOption('x', ['SWiso', 'SEiso']) = -1);

    S := C.Suggest('s');
    Check('Suggest: names starting first, sorted', (Length(S) >= 2) and (S[0].Name = 'SETVAR') and (S[1].Name = 'SIZE'));
    S := C.Suggest('sz');
    Check('Suggest: by alias', (Length(S) >= 1) and (S[0].Name = 'SIZE'));
    S := C.Suggest('zzz');
    Check('Suggest: nothing for text found nowhere', Length(S) = 0);
    S := C.Suggest('grid on');
    Check('Suggest: found in the help too', (Length(S) = 1) and (S[0].Name = 'GRID'));
    S := C.Suggest('');
    Check('Suggest: all for empty text', Length(S) = Length(C.CommandNames));

    C.PromptOptions('Pick', ['Alpha', 'Beta'], '', procedure(aCenter: TvgMessageCenter; aIndex: Integer)
      begin
        Choice := 10 + aIndex;
      end,
      procedure(aCenter: TvgMessageCenter; const aInput: string)
      begin
        Text := 'other ' + aInput;
      end);
    Check('options prompt without a default', C.PromptText = 'Pick [Alpha/Beta]:');
    C.Execute('4.5');
    Check('other input goes to aOther', (Text = 'other 4.5') and not C.Prompting);
  finally
    C.Free;
  end;
  Writeln;
end;

procedure TestLineHelp;
var
  C   : TvgMessageCenter;
  S   : TArray<TvgSuggestion>;
  Ran : Integer;
begin
  Writeln('--- suggestions, completion, quick keys ---');
  Ran := 0;
  C := TvgMessageCenter.Create(nil);
  try
    C.RegisterCommand('ZOOM', ['Z'], 'Zooms', procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>)
      begin
        Inc(Ran);
        if Length(aArgs) > 0 then
          Ran := Ran + 10 * (TvgMessageCenter.MatchOption(aArgs[0], ['All', 'Extents']) + 1)
        else
          aCenter.PromptOptions('Zoom', ['All', 'Extents'], 'Extents', procedure(aCenter: TvgMessageCenter; aIndex: Integer)
            begin
              Ran := Ran + 10 * (aIndex + 1);
            end);
      end);
    C.RegisterCommand('ZONE', [], 'A zone', procedure(aCenter: TvgMessageCenter; const aArgs: TArray<string>) begin end);
    C.RegisterNumberVariable('ZSIZE', [], 'A size',
      function: Double begin Result := 2; end, procedure(aValue: Double) begin end);

    S := C.Suggestions('zo');
    Check('suggestions for a start: ZONE, ZOOM', (Length(S) = 2) and (S[0].Text = 'ZONE') and (S[1].Text = 'ZOOM'));
    Check('caption has the aliases, detail the help', (S[1].Caption = 'ZOOM (Z)') and (S[1].Detail = 'Zooms') and not S[1].Keyword);
    S := C.Suggestions('zs');
    Check('a variable''s detail has its value', (Length(S) = 1) and (S[0].Detail = '= 2   A size'));
    Check('none once a word is typed', Length(C.Suggestions('zoom e')) = 0);
    Check('none for empty input', Length(C.Suggestions('')) = 0);

    Check('Complete: the common start', C.Complete('z') = 'Z');
    Check('Complete: ZO to the common start', C.Complete('zo') = 'ZO');
    Check('Complete: one left, with a space', C.Complete('zoo') = 'ZOOM ');
    Check('Complete: nothing matches, unchanged', C.Complete('qq') = 'qq');

    C.Execute('zoom');
    S := C.Suggestions('');
    Check('a keyword prompt lists its keywords', (Length(S) = 2) and S[0].Keyword and (S[1].Text = 'Extents'));
    S := C.Suggestions('e');
    Check('filtered by what is typed', (Length(S) = 1) and (S[0].Text = 'Extents'));
    C.Execute('e');

    Check('KeyName F8', TvgMessageCenter.KeyName($77, False, False, False) = 'F8');
    Check('KeyName Ctrl+Shift+E', TvgMessageCenter.KeyName(Ord('E'), True, True, False) = 'Ctrl+Shift+E');
    Check('KeyName of Shift alone is empty', TvgMessageCenter.KeyName($10, False, True, False) = '');
    Check('NormalizeKey', (TvgMessageCenter.NormalizeKey('ctrl+e') = 'Ctrl+E') and
      (TvgMessageCenter.NormalizeKey('SHIFT+f12') = 'Shift+F12') and (TvgMessageCenter.NormalizeKey('Bogus+X') = ''));
    Check('IsQuickKey: F-keys and Ctrl, not letters', TvgMessageCenter.IsQuickKey($70, False, False) and
      TvgMessageCenter.IsQuickKey(Ord('E'), True, False) and not TvgMessageCenter.IsQuickKey(Ord('E'), False, False));

    Check('F1 runs HELP by default', C.KeyBinding('f1') = 'HELP');
    C.BindKey('ctrl+z', 'zoom a');
    Check('bound, spelled as KeyName', (C.KeyBinding('Ctrl+Z') = 'zoom a') and (C.KeyBindings.IndexOfName('Ctrl+Z') >= 0));
    Ran := 0;
    C.Execute('zoom');
    Check('RunKey closes a prompt, then runs', C.RunKey('Ctrl+Z') and (Ran = 1 + 1 + 10) and not C.Prompting);
    Check('RunKey of an unbound key does nothing', not C.RunKey('Ctrl+Q'));
    C.Execute('bindkey F9 zoom e');
    Check('BINDKEY', C.KeyBinding('F9') = 'zoom e');
    C.Execute('keys');
    Check('KEYS lists them', HasText(C, 'F9  zoom e'));
    C.Execute('unbindkey f9');
    Check('UNBINDKEY', C.KeyBinding('F9') = '');
  finally
    C.Free;
  end;
  Writeln;
end;

procedure TestViewCommands;
var
  C      : TvgMessageCenter;
  V      : TvgViewCommands;
  Scene  : TvgScene;
  Tools  : TvgToolManager;
  Store  : TvgObjectStore;
  Obj    : TvgObject;
  Cam    : TvgCamera;
  D0, D1 : Double;
  F, U   : TpvVector3D;
  N      : string;
begin
  Writeln('--- TvgViewCommands ---');
  C := TvgMessageCenter.Create(nil);
  Tools := TvgToolManager.Create(nil);
  Scene := TvgScene.Create(nil);
  V := TvgViewCommands.Create(nil);
  try
    V.MessageCenter := C;
    for N in TvgViewCommands.Names do
      Check('registered: ' + N, Assigned(C.FindCommand(N)));

    C.Execute('zoom');
    C.Execute('e');
    Check('no tool manager: an error, not a crash', LastKind(C) = mkError);

    Tools.Scene := Scene;
    V.ToolManager := Tools;
    Cam := TvgCamera.Create;
    Cam.InitializeAsDefault;
    Scene.Cameras.AddCamera('main', Cam);
    Scene.Cameras.SetActiveCamera('main');

    if not Scene.Load_Begin then
      raise Exception.Create('scene would not enter loading state');
    Store := TvgObjectStore.Create(nil);
    Store.SetupVertexAttributes([vdtPosition]);
    Scene.AddDataStore(Store);
    Obj := Store.AddObject(False);
    Obj.AllocateVertices(2);
    Obj.CurrentVertex := 0;
    Obj.SetVertexPosition(-3, -2, -1);
    Obj.CurrentVertex := 1;
    Obj.SetVertexPosition( 3,  2,  1);
    Scene.Load_End;

    C.Execute('z');
    Check('ZOOM asks [All/Extents]', C.Prompting and (Length(C.PromptChoices) = 2));
    C.Execute('');
    D0 := Cam.Distance;
    Check('the default frames everything', not C.Prompting and (D0 > 0) and (LastKind(C) <> mkError));

    C.Execute('zoom 2');
    D1 := Cam.Distance;
    Check('ZOOM 2 halves the distance', Near(D1, D0 / 2, 1e-6 * D0));
    C.Execute('zoom 0.5x');
    Check('ZOOM 0.5X doubles it again', Near(Cam.Distance, D0, 1e-6 * D0));
    C.Execute('zoom sideways');
    Check('ZOOM refuses a word', LastKind(C) = mkError);

    C.Execute('view top');
    F := Cam.ForwardVector;
    Check('VIEW TOP looks down the up axis', Near(F.Dot(vgWorldUp), -1, 1e-6));
    C.Execute('-view front');
    Check('-VIEW FRONT looks north', Near(Cam.ForwardVector.Dot(vgWorldForward), 1, 1e-6));
    C.Execute('v');
    Check('VIEW asks with the ten views', Length(C.PromptChoices) = 10);
    C.Execute('ne');
    Check('NEiso from the north-east, above', (Cam.ForwardVector.Dot(vgWorldUp) < 0) and
      (Cam.ForwardVector.Dot(vgWorldRight) < 0) and (Cam.ForwardVector.Dot(vgWorldForward) < 0));
    Check('ViewDirection refuses a non-view', not TvgViewCommands.ViewDirection('sideways', F, U));

    C.Execute('plan');
    Check('PLAN looks down', Near(Cam.ForwardVector.Dot(vgWorldUp), -1, 1e-6));

    C.Execute('nearplane 1');
    Check('NEARPLANE sets the camera''s', Near(Cam.NearPlane, 1) and (LastText(C) = 'NEARPLANE = 1'));
    C.Execute('near');
    Check('NEAR alias asks with the value', C.PromptText = 'Enter new value for NEARPLANE <1>:');
    C.Execute('0.25');
    Check('answered', Near(Cam.NearPlane, 0.25));
    C.Execute('fov 60');
    Check('FOV', Near(Cam.FieldOfView, 60));
    C.Execute('fov 200');
    Check('FOV out of range refused', (LastKind(C) = mkError) and Near(Cam.FieldOfView, 60));

    C.Execute('perspective 0');
    Check('PERSPECTIVE 0: orthographic', Cam.ProjectionType = ptOrthographic);
    C.Execute('perspective 1');
    Check('PERSPECTIVE 1: perspective', Cam.ProjectionType = ptPerspective);

    C.Execute('status');
    Check('STATUS lists the camera', HasText(C, 'NEARPLANE ') and HasText(C, 'Perspective, FOV 60'));

    C.Execute('envintensity 2');
    Check('ENVINTENSITY without a renderer: an error', LastKind(C) = mkError);
    C.Execute('animations');
    Check('ANIMATIONS: none', LastText(C) = 'The scene has no animations.');

    Check('quick keys added: F8 PERSPECTIVE T', C.KeyBinding('F8') = 'PERSPECTIVE T');
    C.RunKey('F8');
    Check('F8 toggles to orthographic', Cam.ProjectionType = ptOrthographic);
    C.RunKey('F8');

    V.Active := False;
    Check('inactive: unregistered', not Assigned(C.FindCommand('ZOOM')));
    Check('and its quick keys gone', C.KeyBinding('F8') = '');
    V.Active := True;
    Check('active again: registered', Assigned(C.FindCommand('ZOOM')));
  finally
    V.Free;
    Check('freed: unregistered', not Assigned(C.FindCommand('ZOOM')));
    Tools.Free;
    Scene.Free;
    C.Free;
  end;
  Writeln;
end;


type
  TDesignOwner = class(TComponent);

// A form being designed: components dropped on it link to each other,
// whichever comes first; at run time (or loading) they don't.
procedure TestDesignLinking;
var
  Form    : TComponent;
  Center  : TvgMessageCenter;
  Cmds    : TvgViewCommands;
begin
  Writeln('Design-time linking');
  Form := TComponent.Create(nil);
  try
    TDesignOwner(Form).SetDesigning(True);
    Center := TvgMessageCenter.Create(Form);
    Check('the centre is whole after construction', Center.Constructed);
    Cmds := TvgViewCommands.Create(Form);
    Check('dropped after the centre: linked', Cmds.MessageCenter = Center);
    Cmds.Free;
    Center.Free;

    Cmds := TvgViewCommands.Create(Form);
    Check('dropped alone: no centre', Cmds.MessageCenter = nil);
    Center := TvgMessageCenter.Create(Form);
    Check('the centre dropped after it: linked', Cmds.MessageCenter = Center);
    Center.Free;
    Check('the centre deleted: unlinked', Cmds.MessageCenter = nil);
    Cmds.Free;
  finally
    Form.Free;
  end;

  Form := TComponent.Create(nil);
  try
    Center := TvgMessageCenter.Create(Form);
    Cmds := TvgViewCommands.Create(Form);
    Check('at run time: not linked', Cmds.MessageCenter = nil);
    Cmds.Free;
    Cmds := TvgViewCommands.Create(Form);
    Center.Free;
    Center := TvgMessageCenter.Create(Form);
    Check('at run time, centre second: not linked', Cmds.MessageCenter = nil);
  finally
    Form.Free;
  end;
  Writeln;
end;

begin
  try
    TestVariables;
    TestLineHelp;
    TestDesignLinking;
    vgSetAxisConvention(acZUp);
    TestViewCommands;
    vgSetAxisConvention(acYUp);
    TestViewCommands;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      Inc(Failures);
    end;
  end;
  Writeln('Failures: ', Failures);
  if Failures <> 0 then Halt(1);
end.
