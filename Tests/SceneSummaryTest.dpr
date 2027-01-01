program SceneSummaryTest;

{$APPTYPE CONSOLE}

{ The scene summary (Vulkan_SceneSummary) and its VCL dialog, with no Vulkan
  device: an OBJ with a PNG texture loaded by its loader, a store of lines
  added live, two cameras and a light.  Checks what each detail level
  lists, the texture's image and size, object pages, the loader branch,
  providers and sections being added and taken away, the RTTI property
  dump, and the dialog building its tree and letting go when the scene is
  freed. }

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Vcl.Graphics,
  Vcl.Imaging.pngimage,
  Vulkan,
  PasVulkan.Math,
  PasVulkan.Math.Double,
  Vulkan_Components_Lookups,
  Vulkan_Components_Camera,
  Vulkan_Components_Light,
  Vulkan_Components,
  Vulkan_Components_Descriptors,
  Vulkan_Components_DataStore,
  Vulkan_Components_Scene_Renderer,
  Vulkan_Loader_OBJ,
  Vulkan_SceneLoaders,
  Vulkan_SceneSummary,
  Vulkan_SceneSummaryVCL;

var
  Failures : Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then
    Writeln('  ok   ', Name)
  else
  begin
    Writeln('  FAIL ', Name);
    Inc(Failures);
  end;
end;

procedure CheckStr(const Name, Got, Expect: string);
begin
  if Got = Expect then
    Writeln(Format('  ok   %-50s %s', [Name, Got]))
  else
  begin
    Writeln(Format('  FAIL %-50s got "%s" expected "%s"', [Name, Got, Expect]));
    Inc(Failures);
  end;
end;

type
  TRttiProbe = class
  private
    fCount : Integer;
    fName  : string;
    fPos   : TpvVector3D;
    function GetBad: Integer;
  public
    property Count : Integer read fCount write fCount;
    property Name  : string read fName write fName;
    property Pos   : TpvVector3D read fPos write fPos;
    property Bad   : Integer read GetBad;
  end;

function TRttiProbe.GetBad: Integer;
begin
  raise EInvalidOperation.Create('no');
end;

procedure StoreProvider(aSubject: TObject; aNode: TvgSummaryNode; aDetail: TvgSummaryDetail);
begin
  aNode.AddProp('Test provider', aSubject.ClassName);
end;

procedure TestSection(aScene: TvgScene; aRoot: TvgSummaryNode; aDetail: TvgSummaryDetail);
begin
  aRoot.AddChild(skInfo, 'Test Section').AddProp('Scene', aScene.Name);
end;

var
  Folder, OBJPath : string;
  Scene  : TvgScene;
  Loader : TvgSceneLoader_OBJ;
  Lines  : TvgObjectStore;

procedure BuildScene;
var
  BMP   : TBitmap;
  PNG   : TPngImage;
  I     : Integer;
  Light : TvgLight;
begin
  BMP := TBitmap.Create;
  PNG := TPngImage.Create;
  try
    BMP.PixelFormat := pf24bit;
    BMP.SetSize(4, 2);
    BMP.Canvas.Pixels[0, 0] := clRed;
    BMP.Canvas.Pixels[3, 1] := clBlue;
    PNG.Assign(BMP);
    PNG.SaveToFile(TPath.Combine(Folder, 'checker.png'));
  finally
    PNG.Free;
    BMP.Free;
  end;

  TFile.WriteAllText(TPath.Combine(Folder, 'model.mtl'), 'newmtl Test'#10'map_Kd checker.png'#10);
  TFile.WriteAllText(OBJPath,
    'mtllib model.mtl'#10 +
    'v 0 0 0'#10'v 1 0 0'#10'v 1 1 0'#10 +
    'vt 0 0'#10'vt 1 0'#10'vt 1 1'#10 +
    'usemtl Test'#10'f 1/1 2/2 3/3'#10);

  Scene.Name    := 'SummaryScene';
  Loader.Scene    := Scene;
  Loader.FileName := OBJPath;
  Loader.LoadScene;

  Lines := Scene.GetEditStore(elkLines);
  for I := 0 to 6 do
    Lines.AddLine(TpvVector3D.Create(I, 0, 0), TpvVector3D.Create(I + 1, 0, 0));

  Scene.Cameras.AddCamera('Main', TvgCamera.Create);
  Scene.Cameras.AddCamera('Top', TvgCamera.Create);
  Scene.Cameras.SetActiveCamera('Top');

  Light := Default(TvgLight);
  Light.Name      := 'Lamp';
  Light.LightType := ltPoint;
  Light.Intensity := 2;
  Scene.Lights.Add(Light);
end;

procedure TestOverview;
var
  R : TvgSummaryNode;
begin
  Writeln('--- overview ---');
  R := vgBuildSceneSummary(Scene, sdOverview);
  try
    CheckStr('root data stores', R.ValueOf('Data stores'), '2');
    CheckStr('root object sets', R.ValueOf('Object sets'), '1');
    Check('overview: no object set nodes', Assigned(R.FindChild('Object Sets')) and
          (R.FindChild('Object Sets').ChildCount = 0));
    CheckStr('root objects', R.ValueOf('Objects'), '8');
    CheckStr('root textures', R.ValueOf('Textures'), '1');
    CheckStr('root cameras', R.ValueOf('Cameras'), '2');
    CheckStr('root lights', R.ValueOf('Lights'), '1');
    Check('stores group', Assigned(R.FindChild('Data Stores')));
    Check('overview: no store nodes', R.FindChild('Data Stores').ChildCount = 0);
    Check('overview: no camera nodes', R.FindChild('Cameras').ChildCount = 0);
    CheckStr('active camera', R.FindChild('Cameras').ValueOf('Active camera'), 'Top');
    Check('world axes', Assigned(R.FindChild('World Axes')) and
                        R.FindChild('World Axes').HasProp('Convention'));
    Check('rendering', Assigned(R.FindChild('Rendering')));
    Check('no loader branch without a loader', not Assigned(R.FindChild('Loaded By')));
    Check('as text', Pos('World Axes', R.AsText) > 0);
  finally
    R.Free;
  end;
end;

procedure TestStandard;
var
  R, G, S, T, C : TvgSummaryNode;
  I             : Integer;
  FoundActive   : Boolean;
begin
  Writeln('--- standard ---');
  R := vgBuildSceneSummary(Scene, sdStandard, Loader);
  try
    G := R.FindChild('Data Stores');
    Check('two store nodes', G.ChildCount = 2);

    S := nil;
    for I := 0 to G.ChildCount - 1 do
      if G.Children[I].Subject = Lines then
        S := G.Children[I];
    Check('line store listed', Assigned(S));
    if Assigned(S) then
    begin
      CheckStr('line store topology', S.ValueOf('Topology'), 'LINE_LIST');
      CheckStr('line store objects', S.ValueOf('Objects'), '7');
      CheckStr('line store vertices', S.ValueOf('Vertices'), '14');
      Check('line store bounds', S.HasProp('Bounds min (local)'));
      Check('standard: no object nodes', not Assigned(S.FindChild('Objects')));
    end;

    // The loader's object set: the OBJ store, not the edit store.
    G := R.FindChild('Object Sets');
    Check('one object set node', Assigned(G) and (G.ChildCount = 1));
    if Assigned(G) and (G.ChildCount = 1) then
    begin
      S := G.Children[0];
      Check('object set kind', S.Kind = skObjectSet);
      Check('object set subject', S.Subject = Loader.ObjectSet);
      CheckStr('object set stores', S.ValueOf('Stores'), '1');
      CheckStr('object set objects', S.ValueOf('Objects'), '1');
      CheckStr('object set pivot', S.ValueOf('Pivot'), 'pmOrigin');
      CheckStr('object set picked whole', S.ValueOf('Pick whole'), 'Yes');
      Check('object set transform shown', S.HasProp('Position') and S.HasProp('Scale'));
      Check('object set placed bounds', S.HasProp('Placed min (world)'));
      Check('object set store listed', (S.ChildCount = 1) and
            (S.Children[0].Subject = Loader.ObjectSet.Stores[0]) and
            (S.Children[0].Subject <> Lines));
    end;

    G := R.FindChild('Textures');
    Check('one texture', Assigned(G) and (G.ChildCount = 1));
    if Assigned(G) and (G.ChildCount = 1) then
    begin
      T := G.Children[0];
      Check('texture kind', T.Kind = skTexture);
      CheckStr('texture format', T.ValueOf('Format'), 'PNG');
      CheckStr('texture size', T.ValueOf('Size'), '4 x 2');
      Check('texture file', SameText(ExtractFileName(T.ValueOf('File')), 'checker.png'));
      Check('texture image bytes', Assigned(T.Image) and (T.Image.Size > 0));
    end;

    G := R.FindChild('Cameras');
    Check('two camera nodes', G.ChildCount = 2);
    FoundActive := False;
    for I := 0 to G.ChildCount - 1 do
    begin
      C := G.Children[I];
      if C.ValueOf('Active') = 'Yes' then
        FoundActive := Pos('Top', C.Caption) = 1;
      Check('camera position ' + IntToStr(I), C.HasProp('Position'));
    end;
    Check('active camera marked', FoundActive);

    G := R.FindChild('Lights');
    Check('light node', Assigned(G) and (G.ChildCount = 1));
    if Assigned(G) and (G.ChildCount = 1) then
    begin
      CheckStr('light name', G.Children[0].Caption, 'Lamp');
      CheckStr('light type', G.Children[0].ValueOf('Type'), 'ltPoint');
    end;

    G := R.FindChild('Loaded By');
    Check('loader branch', Assigned(G) and (G.Subject = Loader));
    if Assigned(G) then
      Check('loader file name', Pos('model.obj', G.ValueOf('FileName')) > 0);
  finally
    R.Free;
  end;
end;

procedure TestFullAndPages;
var
  R, G, S, O, More : TvgSummaryNode;
  I                : Integer;
  OldPage          : Integer;
begin
  Writeln('--- full, object pages ---');
  OldPage := vgSummaryPageSize;
  vgSummaryPageSize := 3;
  R := vgBuildSceneSummary(Scene, sdFull);
  try
    G := R.FindChild('Data Stores');
    S := nil;
    for I := 0 to G.ChildCount - 1 do
      if G.Children[I].Subject = Lines then
        S := G.Children[I];
    Check('line store', Assigned(S));
    if not Assigned(S) then exit;

    Check('full: store resource use', S.HasProp('Resource use'));
    O := S.FindChild('Objects');
    Check('objects group', Assigned(O));
    if not Assigned(O) then exit;
    Check('objects deferred', O.HasDeferredChildren and (O.ChildCount = 0));

    O.ExpandDeferred;
    Check('first page: 3 objects and more', O.ChildCount = 4);
    Check('not deferred any more', not O.HasDeferredChildren);
    CheckStr('object vertices', O.Children[0].ValueOf('Vertices'), '2');
    Check('object visible', O.Children[0].ValueOf('Visible') = 'Yes');

    More := O.Children[O.ChildCount - 1];
    Check('more node', (More.Kind = skMore) and More.HasDeferredChildren);
    More.ExpandDeferred;        //frees More
    Check('second page', O.ChildCount = 7);
    More := O.Children[O.ChildCount - 1];
    Check('more again', More.Kind = skMore);
    More.ExpandDeferred;
    Check('last page: all 7, no more', (O.ChildCount = 7) and (O.Children[6].Kind = skObject));
    CheckStr('last object index', O.Children[6].ValueOf('Index'), '6');
  finally
    R.Free;
    vgSummaryPageSize := OldPage;
  end;
end;

procedure TestProviders;
var
  R : TvgSummaryNode;
begin
  Writeln('--- providers and sections ---');
  vgRegisterSummaryProvider(TvgObjectStore, StoreProvider);
  vgRegisterSummarySection(TestSection);
  R := vgBuildSceneSummary(Scene, sdStandard);
  try
    Check('provider on a store', R.FindChild('Data Stores').Children[0].HasProp('Test provider'));
    Check('provider not on the root', not R.HasProp('Test provider'));
    Check('section added', Assigned(R.FindChild('Test Section')));
    CheckStr('section saw the scene', R.FindChild('Test Section').ValueOf('Scene'), 'SummaryScene');
  finally
    R.Free;
  end;

  vgUnregisterSummaryProvider(StoreProvider);
  vgUnregisterSummarySection(TestSection);
  R := vgBuildSceneSummary(Scene, sdStandard);
  try
    Check('provider gone', not R.FindChild('Data Stores').Children[0].HasProp('Test provider'));
    Check('section gone', not Assigned(R.FindChild('Test Section')));
  finally
    R.Free;
  end;
end;

procedure TestRtti;
var
  P : TRttiProbe;
  N : TvgSummaryNode;
begin
  Writeln('--- RTTI ---');
  P := TRttiProbe.Create;
  N := TvgSummaryNode.Create(nil, skInfo, 'probe');
  try
    P.Count := 42;
    P.Name  := 'abc';
    P.Pos   := TpvVector3D.Create(1, 2, 3);
    vgSummaryAddRtti(N, P);
    CheckStr('integer', N.ValueOf('Count'), '42');
    CheckStr('string', N.ValueOf('Name'), 'abc');
    CheckStr('vector', N.ValueOf('Pos'), '(1, 2, 3)');
    CheckStr('raising getter', N.ValueOf('Bad'), '(EInvalidOperation)');
  finally
    N.Free;
    P.Free;
  end;

  N := vgBuildSceneSummary(nil);
  try
    CheckStr('no scene', N.Caption, '(no scene)');
  finally
    N.Free;
  end;
end;

procedure TestDialog;
var
  F : TvgSceneSummaryForm;
begin
  Writeln('--- dialog ---');
  F := TvgSceneSummaryForm.CreateFor(nil, Scene, Loader, sdFull);
  try
    Check('tree filled', F.Tree.Items.Count > 1);
    Check('root shown', Assigned(F.Root) and (F.Tree.Items[0].Data = Pointer(F.Root)));
    Check('properties listed', F.PropertyList.Items.Count > 0);
    F.Detail := sdOverview;
    Check('rebuilt at overview', Assigned(F.Root) and (F.Root.Detail = sdOverview));

    //the form lets go of a scene that is freed under it
    Loader.Scene := nil;
    FreeAndNil(Scene);
    Check('scene freed: summary dropped', not Assigned(F.Root) and (F.Tree.Items.Count = 0));
    Check('scene freed: no scene', F.Scene = nil);
  finally
    F.Free;
  end;
end;

var
  ID : TGUID;
begin
  CreateGUID(ID);
  Folder := TPath.Combine(TPath.GetTempPath, 'SceneSummaryTest-' + GUIDToString(ID));
  ForceDirectories(Folder);
  OBJPath := TPath.Combine(Folder, 'model.obj');

  Scene  := TvgScene.Create(nil);
  Loader := TvgSceneLoader_OBJ.Create(nil);
  try
    try
      BuildScene;
      TestOverview;
      TestStandard;
      TestFullAndPages;
      TestProviders;
      TestRtti;
      TestDialog;
    except
      on E: Exception do
      begin
        Inc(Failures);
        Writeln(E.ClassName, ': ', E.Message);
      end;
    end;
  finally
    Loader.Free;
    Scene.Free;
    TDirectory.Delete(Folder, True);
  end;

  Writeln('Failures: ', Failures);
  if Failures <> 0 then Halt(1);
end.
