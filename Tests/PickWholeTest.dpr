program PickWholeTest;

{$APPTYPE CONSOLE}

{ A model loaded from one file is picked as one, without a Vulkan device.

    - a click on any part of a model selects every object of its object set
      (TvgObjectSet.PickWhole, the loader's PickWhole, default True) and
      counts the set as selected whole;
    - Alt picks the part itself; a loader with PickWhole False picks parts;
    - entering a set (a double-click) lets its parts be picked; a pick
      outside it leaves it; Escape (LeaveLevel) goes back to the whole set;
    - toggling and box selection work on whole sets, and a part taken out
      of the selection leaves its set no longer selected whole;
    - a set removed from the scene, and the scene cleared, drop what the
      tool manager held;
    - the coloured preview segments an overlay draws with. }

uses
  System.SysUtils, System.Classes, System.IOUtils,
  PasVulkan.Math, PasVulkan.Math.Double,
  Vulkan_Components, Vulkan_Components_Lookups,
  Vulkan_Components_DataStore, Vulkan_Components_Scene_Renderer,
  Vulkan_Loader_OBJ, Vulkan_SceneLoaders;

type
  TEventCounter = class
  public
    Selections : Integer;
    Entered    : Integer;
    procedure SelectionChanged(Sender: TObject);
    procedure EnteredChanged(Sender: TObject);
  end;

var
  Failures : Integer = 0;
  Folder   : string;
  WatchFile, TableFile : string;

procedure TEventCounter.SelectionChanged(Sender: TObject);
begin
  Inc(Selections);
end;

procedure TEventCounter.EnteredChanged(Sender: TObject);
begin
  Inc(Entered);
end;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Inc(Failures); Writeln('  FAIL ', Name); end;
end;

function WriteFile(const aName, aText: string): string;
begin
  Result := TPath.Combine(Folder, aName);
  TFile.WriteAllText(Result, aText, TEncoding.ASCII);
end;

// aCount triangles, each its own OBJ object ('o'), so each its own store.
function PartsOBJ(aCount: Integer): string;
var
  I, B : Integer;
begin
  Result := '';
  for I := 0 to aCount - 1 do
  begin
    B := 3 * I;
    Result := Result + Format('o part%d'#10'v %d 0 0'#10'v %d 1 0'#10'v %d 0 1'#10'f %d %d %d'#10,
                              [I, I, I, I, B + 1, B + 2, B + 3]);
  end;
end;

// The object of a set's store aIndex.
function Part(aSet: TvgObjectSet; aIndex: Integer): TvgObject;
begin
  Result := aSet.Stores[aIndex].GetObjectItem(0);
end;

procedure TestPicking;
var
  Scene        : TvgScene;
  Watch, Table : TvgSceneLoader_OBJ;
  TM           : TvgToolManager;
  WSet, TSet   : TvgObjectSet;
  Ev           : TEventCounter;
  S            : TvgObjectSet;
  U            : TArray<TvgObject>;
begin
  Writeln('picking whole models');
  Scene := TvgScene.Create(nil);
  Watch := TvgSceneLoader_OBJ.Create(nil);
  Table := TvgSceneLoader_OBJ.Create(nil);
  TM    := TvgToolManager.Create(nil);
  Ev    := TEventCounter.Create;
  try
    TM.Scene := Scene;
    TM.OnSelectionChanged := Ev.SelectionChanged;
    TM.OnEnteredChanged   := Ev.EnteredChanged;
    Watch.Name := 'Watch';
    Table.Name := 'Table';
    Watch.FileName := WatchFile;
    Table.FileName := TableFile;
    Watch.Scene := Scene;
    Table.Scene := Scene;
    Watch.LoadScene;
    Table.LoadScene;
    WSet := Watch.ObjectSet;
    TSet := Table.ObjectSet;
    Check('loaded: a set of 3 parts and one of 2', Assigned(WSet) and Assigned(TSet) and
          (WSet.ObjectCount = 3) and (TSet.ObjectCount = 2));

    Check('PickWhole defaults to True on the loader and its set', Watch.PickWhole and WSet.PickWhole);
    Check('ObjectSetOf finds the set', TM.ObjectSetOf(Part(WSet, 1)) = WSet);
    Check('PicksWhole', TM.PicksWhole(WSet) and not TM.PicksWhole(nil));

    U := TM.PickUnit(Part(WSet, 1), [], S);
    Check('PickUnit: the whole set', (S = WSet) and (Length(U) = 3));
    U := TM.PickUnit(Part(WSet, 1), [ssAlt], S);
    Check('PickUnit with Alt: the part', (S = nil) and (Length(U) = 1) and (U[0] = Part(WSet, 1)));

    // A click on one part selects the watch.
    Check('click selects', TM.SelectPicked(Part(WSet, 1), []));
    Check('  every part selected', (TM.SelectionCount = 3) and TM.IsSelected(Part(WSet, 0)) and
          TM.IsSelected(Part(WSet, 2)));
    Check('  the set selected whole', TM.IsSetSelected(WSet) and (TM.SelectedSet = WSet) and
          (TM.SelectedSetCount = 1));
    Check('  SelectedObject is the part clicked', TM.SelectedObject = Part(WSet, 1));

    // A click on the table replaces it.
    TM.SelectPicked(Part(TSet, 0), []);
    Check('click on another model replaces', (TM.SelectionCount = 2) and TM.IsSetSelected(TSet) and
          not TM.IsSetSelected(WSet));

    // Shift adds, Ctrl toggles.
    TM.SelectPicked(Part(WSet, 0), [ssShift], True);
    Check('add: both models', (TM.SelectionCount = 5) and (TM.SelectedSetCount = 2));
    TM.SelectPicked(Part(TSet, 1), [ssCtrl], False, True);
    Check('toggle: the table out', (TM.SelectionCount = 3) and not TM.IsSetSelected(TSet) and
          TM.IsSetSelected(WSet));

    // A part taken out leaves the set no longer whole.
    TM.DeselectObject(Part(WSet, 2));
    Check('a part deselected: set not whole', (TM.SelectionCount = 2) and not TM.IsSetSelected(WSet));

    // Alt: the part alone.
    TM.SelectPicked(Part(WSet, 2), [ssAlt]);
    Check('Alt+click: the part alone', (TM.SelectionCount = 1) and TM.IsSelected(Part(WSet, 2)) and
          (TM.SelectedSetCount = 0));

    // Entering the watch: its parts are picked one by one.
    Ev.Entered := 0;
    TM.SelectPicked(Part(WSet, 0), []);
    Check('enter', TM.EnterSet(WSet) and (TM.EnteredSet = WSet) and (Ev.Entered = 1));
    Check('  entering keeps the objects selected, not the set', (TM.SelectionCount = 3) and
          not TM.IsSetSelected(WSet));
    Check('  PicksWhole False inside', not TM.PicksWhole(WSet));
    TM.SelectPicked(Part(WSet, 1), []);
    Check('  a click inside: the part', (TM.SelectionCount = 1) and TM.IsSelected(Part(WSet, 1)));

    // Escape: back to the whole watch.
    Check('LeaveLevel', TM.LeaveLevel and (TM.EnteredSet = nil));
    Check('  the set selected whole again', TM.IsSetSelected(WSet) and (TM.SelectionCount = 3));
    Check('  nothing more to leave', not TM.LeaveLevel);

    // A click outside the entered set leaves it.
    TM.EnterSet(WSet);
    TM.SelectPicked(Part(TSet, 0), []);
    Check('a click on another model leaves the entered one', (TM.EnteredSet = nil) and TM.IsSetSelected(TSet));
    TM.EnterSet(WSet);
    TM.SelectPicked(nil, []);
    Check('a click on empty space clears and leaves', (TM.EnteredSet = nil) and (TM.SelectionCount = 0));

    // Box selection: each model once, whole.
    TM.SelectPickedObjects([Part(WSet, 0), Part(WSet, 2), Part(TSet, 1)], []);
    Check('box: both models whole', (TM.SelectionCount = 5) and TM.IsSetSelected(WSet) and
          TM.IsSetSelected(TSet));
    TM.SelectPickedObjects([Part(WSet, 0)], [ssAlt]);
    Check('box with Alt: the parts', (TM.SelectionCount = 1) and (TM.SelectedSetCount = 0));

    // SelectSet / DeselectSet from code.
    Check('SelectSet', TM.SelectSet(TSet) and (TM.SelectionCount = 2));
    TM.DeselectSet(TSet);
    Check('DeselectSet', (TM.SelectionCount = 0) and (TM.SelectedSetCount = 0));

    // PickWhole False: parts.
    Table.PickWhole := False;
    Check('the set follows its loader', not TSet.PickWhole);
    TM.SelectPicked(Part(TSet, 1), []);
    Check('PickWhole False: the part', (TM.SelectionCount = 1) and (TM.SelectedSetCount = 0));
    Check('  cannot be entered', not TM.EnterSet(TSet) and (TM.EnteredSet = nil));
    Table.PickWhole := True;

    // A part deleted from a set selected whole: still whole.
    TM.SelectSet(WSet);
    WSet.Stores[2].RemoveObject(Part(WSet, 2));
    Check('a part deleted: the rest still selected, set still whole',
          (TM.SelectionCount = 2) and TM.IsSetSelected(WSet));

    // The set going from the scene.
    TM.EnterSet(WSet);
    TM.SelectSet(TSet, True);
    Scene.RemoveObjectSet(TSet);
    Check('a set removed: not selected', not TM.IsSetSelected(TSet));

    // The scene cleared.
    Scene.ClearScene;
    Check('scene cleared: nothing selected or entered', (TM.SelectionCount = 0) and
          (TM.SelectedSetCount = 0) and (TM.EnteredSet = nil));
  finally
    TM.Scene := nil;
    TM.Free;
    Watch.Free;
    Table.Free;
    Scene.Free;
    Ev.Free;
  end;
end;

procedure TestNoLoader;
var
  Scene : TvgScene;
  Watch : TvgSceneLoader_OBJ;
  WSet  : TvgObjectSet;
begin
  Writeln('a set that outlives its loader');
  Scene := TvgScene.Create(nil);
  Watch := TvgSceneLoader_OBJ.Create(nil);
  try
    Watch.FileName := WatchFile;
    Watch.Scene := Scene;
    Watch.PickWhole := False;
    Watch.LoadScene;
    WSet := Watch.ObjectSet;
    FreeAndNil(Watch);
    Check('keeps the loader''s PickWhole', Assigned(WSet) and not WSet.PickWhole);
    WSet.PickWhole := True;
    Check('and has its own', WSet.PickWhole);
  finally
    Watch.Free;
    Scene.Free;
  end;
end;

procedure TestLoadSceneFile;
var
  Scene : TvgScene;
  TM    : TvgToolManager;
  S, A  : TvgObjectSet;
  Added : TArray<TvgObjectStore>;
begin
  Writeln('vgLoadSceneFile and vgAppendSceneFile');
  Scene := TvgScene.Create(nil);
  TM    := TvgToolManager.Create(nil);
  try
    TM.Scene := Scene;
    vgLoadSceneFile(Scene, WatchFile);
    S := Scene.FindObjectSet('watch.obj');
    Check('a file loaded with no loader is a set of its own', Assigned(S) and (S.Loader = nil) and
          (S.ObjectCount = 3) and S.PickWhole);
    Check('...every store of the file in it', Length(Scene.StoresInNoSet) = 0);
    TM.SelectPicked(Part(S, 1), []);
    Check('...picked whole', (TM.SelectionCount = 3) and TM.IsSetSelected(S));

    Added := vgAppendSceneFile(Scene, TableFile);
    A := Scene.FindObjectSet('table.obj');
    Check('an appended file is a set of its own', Assigned(A) and (A.StoreCount = Length(Added)) and
          (A.ObjectCount = 2) and A.PickWhole);
    Check('...the loaded one untouched', S.ObjectCount = 3);
    TM.SelectPicked(Part(A, 0), []);
    Check('...picked whole', (TM.SelectionCount = 2) and TM.IsSetSelected(A));

    vgLoadSceneFile(Scene, WatchFile);
    Check('loading again: one set for the file, the old ones gone',
          (Scene.ObjectSetCount = 1) and Assigned(Scene.FindObjectSet('watch.obj')));

    // PickWhole False in the options: the set picks by parts.
    vgSceneLoadOptions :=
      function(aLoader: TvgSceneLoaderStorer; const aFileName: string): Boolean
      begin
        aLoader.PickWhole := False;
        Result := True;
      end;
    try
      vgLoadSceneFile(Scene, WatchFile);
    finally
      vgSceneLoadOptions := nil;
    end;
    S := Scene.FindObjectSet('watch.obj');
    Check('the load''s PickWhole False reaches the set', Assigned(S) and not S.PickWhole);
  finally
    TM.Scene := nil;
    TM.Free;
    Scene.Free;
  end;
end;

procedure TestColouredSegments;
var
  Store : TvgObjectStore;
  Obj   : TvgObject;
  Raised: Boolean;
  P     : TpvVector3D;
begin
  Writeln('coloured segments');
  Store := TvgObjectStore.Create(nil);
  try
    Store.SetupVertexAttributes([vdtPosition, vdtColor]);
    Store.SetIndexType(itUInt32);
    Store.Topology := LINE_LIST;
    Obj := Store.AddObject(False);
    P := TpvVector3D.Create(0, 0, 0);
    Store.RefillColoredSegments(Obj, [P, P + TpvVector3D.Create(1, 0, 0), P, P + TpvVector3D.Create(0, 1, 0)],
      [TpvVector4.Create(1, 0, 0, 1), TpvVector4.Create(1, 0, 0, 1),
       TpvVector4.Create(0, 0, 1, 1), TpvVector4.Create(0, 0, 1, 1)]);
    Check('four points, two segments', Obj.VertexCount = 4);
    Raised := False;
    try
      Store.RefillColoredSegments(Obj, [P, P], [TpvVector4.Create(1, 1, 1, 1)]);
    except
      on EvgSceneEditException do Raised := True;
    end;
    Check('a colour for each point', Raised);
  finally
    Store.Free;
  end;
end;

begin
  try
    Folder := TPath.Combine(TPath.GetTempPath, 'vgPickWholeTest');
    ForceDirectories(Folder);
    WatchFile := WriteFile('watch.obj', PartsOBJ(3));
    TableFile := WriteFile('table.obj', PartsOBJ(2));

    TestPicking;
    TestNoLoader;
    TestLoadSceneFile;
    TestColouredSegments;
  except
    on E: Exception do
    begin
      Inc(Failures);
      Writeln('  FAIL exception ', E.ClassName, ': ', E.Message);
    end;
  end;

  Writeln;
  if Failures = 0 then
    Writeln('ALL OK')
  else
    Writeln(Failures, ' FAILED');
  ExitCode := Ord(Failures > 0);
end.
