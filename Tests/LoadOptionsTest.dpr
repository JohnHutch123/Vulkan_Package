program LoadOptionsTest;

{ Load options before a scene file loads (Vulkan_SceneLoaders,
  Vulkan_LoadOptionsVCL): the options each loader offers (the OBJ loader's
  found from its published properties, the STL loader's chosen by it),
  their values as text and a bad one refused, the vgSceneLoadOptions hook
  seen by vgLoadSceneFile (its change used, Cancel leaving the scene as it
  was), the last choice remembered per loader type, and the VCL dialog's
  editors, Apply and Defaults without showing it. }

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.TypInfo,
  System.IOUtils,
  Vcl.Controls,
  Vcl.StdCtrls,
  Vulkan_Components_Scene_Renderer,
  Vulkan_SceneLoaders,
  Vulkan_Loader_OBJ,
  Vulkan_LoaderStorer_STL,
  Vulkan_STL,
  Vulkan_LoadOptionsVCL;

var
  Failures: Integer = 0;
  Calls: Integer = 0;
  SeenFile: string;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Writeln('  FAIL ', Name); Inc(Failures); end;
end;

function Names(const A: TArray<string>): string;
begin
  Result := string.Join(',', A);
end;

function PropNames(const A: TArray<PPropInfo>): string;
var P: PPropInfo;
begin
  Result := '';
  for P in A do
  begin
    if Result <> '' then Result := Result + ',';
    Result := Result + string(P^.Name);
  end;
end;

// Two triangles sharing an edge: 4 corners welded, 6 not.
function WriteQuad: string;
var M: TvgSTLMesh;
begin
  Result := TPath.Combine(TPath.GetTempPath, 'LoadOptionsTest.stl');
  M.Clear;
  M.Name := 'quad';
  M.Allocate(2);
  M.SetTriangle(0, vgSTLVector(0, 0, 0), vgSTLVector(1, 0, 0), vgSTLVector(1, 1, 0));
  M.SetTriangle(1, vgSTLVector(0, 0, 0), vgSTLVector(1, 1, 0), vgSTLVector(0, 1, 0));
  vgWriteSTL(M, Result);
end;

function VertexCount(S: TvgScene): Integer;
begin
  Result := -1;
  if S.SceneData.Count = 1 then
    Result := S.SceneData[0].GetObjectVertexCount(0);
end;

procedure TestOptions;
var
  L: TvgSceneLoaderStorer_STL;
  O: TvgSceneLoader_OBJ;
  Props: TArray<PPropInfo>;
  Raised: Boolean;
begin
  Writeln('Options');
  Check('OBJ: its own published property, not FileName or the base''s',
    Names(TvgSceneLoader_OBJ.LoadOptionNames) = 'SmoothWhenNoNormals');
  Check('STL: the ones it chooses', Names(TvgSceneLoaderStorer_STL.LoadOptionNames) = 'WeldVertices,WeldTolerance');
  Check('STL hint', TvgSceneLoaderStorer_STL.LoadOptionHint('WeldVertices') <> '');
  Check('no hint by default', TvgSceneLoaderStorer.LoadOptionHint('Anything') = '');
  Check('PickWhole hinted for every loader', (TvgSceneLoaderStorer.LoadOptionHint('PickWhole') <> '') and
    (TvgSceneLoaderStorer_STL.LoadOptionHint('PickWhole') <> '') and
    (TvgSceneLoader_OBJ.LoadOptionHint('PickWhole') <> ''));
  Check('PickWhole not among the format''s own', Pos('PickWhole', Names(TvgSceneLoader_OBJ.LoadOptionNames)) = 0);

  L := TvgSceneLoaderStorer_STL.Create(nil);
  O := TvgSceneLoader_OBJ.Create(nil);
  try
    Props := vgSceneLoaderOptions(L);
    Check('STL options found, PickWhole last', PropNames(Props) = 'WeldVertices,WeldTolerance,PickWhole');
    Check('OBJ options found, PickWhole last', PropNames(vgSceneLoaderOptions(O)) = 'SmoothWhenNoNormals,PickWhole');
    Check('PickWhole defaults to True', L.PickWhole and (vgLoadOptionText(L, Props[2]) = 'True'));
    Check('Boolean as text', vgLoadOptionText(L, Props[0]) = 'True');
    vgSetLoadOptionText(L, Props[0], 'False');
    Check('Boolean from text', not L.WeldVertices);
    vgSetLoadOptionText(L, Props[1], FloatToStr(0.25));
    Check('number from text', Abs(L.WeldTolerance - 0.25) < 1e-6);
    Check('number as text', vgLoadOptionText(L, Props[1]) = FloatToStr(0.25));
    Raised := False;
    try vgSetLoadOptionText(L, Props[1], 'lots'); except on E: EvgSceneLoaderError do Raised := Pos('WeldTolerance', E.Message) > 0; end;
    Check('bad number refused, naming the option', Raised);
    Check('bad number left the value', Abs(L.WeldTolerance - 0.25) < 1e-6);
    Raised := False;
    try vgSetLoadOptionText(L, Props[0], 'maybe'); except on E: EvgSceneLoaderError do Raised := True; end;
    Check('bad Boolean refused', Raised);

    // Remembered per loader type for the session.
    L.PickWhole := False;
    vgRememberLoadOptions(L);
    L.WeldVertices := True; L.WeldTolerance := 0; L.PickWhole := True;
    vgRecallLoadOptions(L);
    Check('recalled', not L.WeldVertices and (Abs(L.WeldTolerance - 0.25) < 1e-6));
    Check('PickWhole recalled', not L.PickWhole);
    O.SmoothWhenNoNormals := True;
    vgRecallLoadOptions(O);
    Check('another type kept nothing', O.SmoothWhenNoNormals);
    vgForgetLoadOptions;
    L.WeldVertices := True;
    vgRecallLoadOptions(L);
    Check('forgotten', L.WeldVertices);
  finally
    O.Free;
    L.Free;
  end;
  Writeln;
end;

procedure TestHook;
var
  Scene: TvgScene;
  FileName: string;
  Raised: Boolean;
begin
  Writeln('vgLoadSceneFile');
  FileName := WriteQuad;
  Scene := TvgScene.Create(nil);
  try
    vgSceneLoadOptions := nil;
    vgLoadSceneFile(Scene, FileName);
    Check('no hook: welded by default', VertexCount(Scene) = 4);

    vgSceneLoadOptions :=
      function(aLoader: TvgSceneLoaderStorer; const aFileName: string): Boolean
      begin
        Inc(Calls);
        SeenFile := aFileName;
        (aLoader as TvgSceneLoaderStorer_STL).WeldVertices := False;
        Result := True;
      end;
    vgLoadSceneFile(Scene, FileName);
    Check('asked once', Calls = 1);
    Check('with the file', SeenFile = FileName);
    Check('the choice is used: unwelded', VertexCount(Scene) = 6);

    vgSceneLoadOptions :=
      function(aLoader: TvgSceneLoaderStorer; const aFileName: string): Boolean
      begin
        Inc(Calls);
        (aLoader as TvgSceneLoaderStorer_STL).WeldVertices := True;
        Result := False;
      end;
    Raised := False;
    try vgLoadSceneFile(Scene, FileName); except on E: EvgSceneLoadCancelled do Raised := True; end;
    Check('Cancel raises EvgSceneLoadCancelled', Raised);
    Check('an EAbort', EvgSceneLoadCancelled.InheritsFrom(EAbort));
    Check('Cancel leaves the scene', VertexCount(Scene) = 6);

    vgUseLoadOptionsDialog(True);
    Check('VCL dialog hooked', Assigned(vgSceneLoadOptions));
    vgUseLoadOptionsDialog(False);
    Check('and unhooked', not Assigned(vgSceneLoadOptions));
  finally
    vgSceneLoadOptions := nil;
    Scene.Free;
    TFile.Delete(FileName);
  end;
  Writeln;
end;

procedure TestDialog;
var
  L: TvgSceneLoaderStorer_STL;
  F: TvgLoadOptionsForm;
  Weld, Tol: TControl;
  Raised: Boolean;
begin
  Writeln('Dialog');
  L := TvgSceneLoaderStorer_STL.Create(nil);
  try
    L.WeldTolerance := 0.5;
    F := TvgLoadOptionsForm.CreateFor(nil, L, 'C:\Models\part.stl');
    try
      Check('caption names the file', Pos('part.stl', F.Caption) > 0);
      Weld := F.Editor('WeldVertices');
      Tol  := F.Editor('WeldTolerance');
      Check('Boolean: a check box', Weld is TCheckBox);
      Check('number: an edit box', Tol is TEdit);
      Check('no editor for Ascii', F.Editor('Ascii') = nil);
      Check('PickWhole: a check box', F.Editor('PickWhole') is TCheckBox);
      Check('shows the loader''s values', TCheckBox(Weld).Checked and
        (TEdit(Tol).Text = FloatToStr(0.5)));

      TCheckBox(Weld).Checked := False;
      TEdit(Tol).Text := FloatToStr(2);
      Check('nothing changed before Apply', L.WeldVertices);
      F.Apply;
      Check('Apply writes them', not L.WeldVertices and (Abs(L.WeldTolerance - 2) < 1e-6));

      TCheckBox(Weld).Checked := True;
      TEdit(Tol).Text := 'wide';
      Raised := False;
      try F.Apply; except on E: EvgSceneLoaderError do Raised := True; end;
      Check('a bad value refused', Raised);
      Check('and nothing written', not L.WeldVertices and (Abs(L.WeldTolerance - 2) < 1e-6));

      F.ShowDefaults;
      Check('Defaults: the class''s own', TCheckBox(Weld).Checked and
        (TEdit(Tol).Text = FloatToStr(0)));
    finally
      F.Free;
    end;
  finally
    L.Free;
  end;
  Writeln;
end;

begin
  try
    TestOptions;
    TestHook;
    TestDialog;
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
