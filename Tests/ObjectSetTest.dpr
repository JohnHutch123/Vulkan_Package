program ObjectSetTest;

{$APPTYPE CONSOLE}

{ A scene composed of object sets, without a Vulkan device.

    - two loaders on one scene each keep their own data: loading one again
      replaces only its own set;
    - a set's transform places it (scale, pivot, position), and changing it
      again starts from the original geometry, so nothing drifts;
    - an object edited after it was placed keeps the edit when the set is
      placed again;
    - a change made in steps reaches the extensions and the tool managers
      once, with where it started (what an undo history records);
    - Unload, and a load with no loader, which replaces the whole scene;
    - a data module with two AutoLoad loaders saved to a DFM and read back
      comes back as the same composed scene;
    - a load shows the wait cursor and fires OnLoadBegin / OnLoadEnd once,
      even when it fails. }

uses
  Winapi.Windows,
  System.SysUtils, System.Classes, System.IOUtils, System.Math,
  PasVulkan.Math, PasVulkan.Math.Double,
  Vulkan_Components, Vulkan_Components_Lookups, Vulkan_Components_Camera,
  Vulkan_Components_DataStore, Vulkan_Components_Scene_Renderer,
  Vulkan_Loader_OBJ, Vulkan_SceneLoaders, Vulkan_Placement, Vulkan_WorldAxes, Vulkan_LOD;

type
  // Counts the transform changes an undo history would record.
  TRecorder = class(TvgSceneExtension)
  public
    Count : Integer;
    Last  : TvgSetPlacement;
    procedure ObjectSetTransformChanged(aSet: TvgObjectSet; const aOld: TvgSetPlacement); override;
  end;

  // What a tool manager with an undo history is told: the same changes,
  // and a set going.
  TToolRecorder = class(TvgToolManager)
  public
    Count : Integer;
    Last  : TvgSetPlacement;
    Gone  : TvgObjectSet;
    procedure ObjectSetTransformChanged(aSet: TvgObjectSet; const aOld: TvgSetPlacement); override;
    procedure ObjectSetGone(aSet: TvgObjectSet); override;
  end;

  // Watches a loader's OnLoadBegin / OnLoadEnd.
  TLoadWatcher = class
  public
    Begins, Ends   : Integer;
    EndsAtBegin    : Integer;
    CursorAtBegin  : HCURSOR;
    procedure LoadBegin(Sender: TObject);
    procedure LoadEnd(Sender: TObject);
  end;

  // Places a set's objects itself, as a hierarchy does: moves the level-of-
  // detail groups anchored to them to where the set puts them.
  TClaimer = class(TvgSceneExtension)
  public
    function PlaceSetObject(aSet: TvgObjectSet; aObject: TvgObject;
                            const aWorld: TpvMatrix4x4D): Boolean; override;
  end;

var
  Failures : Integer = 0;
  Folder   : string;
  RoomFile : string;
  BearFile : string;

procedure TRecorder.ObjectSetTransformChanged(aSet: TvgObjectSet; const aOld: TvgSetPlacement);
begin
  Inc(Count);
  Last := aOld;
end;

procedure TToolRecorder.ObjectSetTransformChanged(aSet: TvgObjectSet; const aOld: TvgSetPlacement);
begin
  Inc(Count);
  Last := aOld;
end;

function TClaimer.PlaceSetObject(aSet: TvgObjectSet; aObject: TvgObject;
  const aWorld: TpvMatrix4x4D): Boolean;
begin
  vgLodAnchorMoved(aObject, aWorld);
  Result := True;
end;

procedure TToolRecorder.ObjectSetGone(aSet: TvgObjectSet);
begin
  Gone := aSet;
end;

procedure TLoadWatcher.LoadBegin(Sender: TObject);
begin
  Inc(Begins);
  EndsAtBegin   := Ends;
  CursorAtBegin := GetCursor;
end;

procedure TLoadWatcher.LoadEnd(Sender: TObject);
begin
  Inc(Ends);
end;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Inc(Failures); Writeln('  FAIL ', Name); end;
end;

function Near(A, B: Double; Tol: Double = 1E-4): Boolean;
begin Result := Abs(A - B) < Tol; end;

function NearV(const A, B: TpvVector3D; Tol: Double = 1E-4): Boolean;
begin Result := Near(A.x, B.x, Tol) and Near(A.y, B.y, Tol) and Near(A.z, B.z, Tol); end;

function WriteFile(const aName, aText: string): string;
begin
  Result := TPath.Combine(Folder, aName);
  TFile.WriteAllText(Result, aText, TEncoding.ASCII);
end;

// A cube from aLo to aHi on every axis, as an OBJ.
function CubeOBJ(aLo, aHi: Integer): string;
  function V(X, Y, Z: Integer): string;
  begin Result := Format('v %d %d %d'#10, [X, Y, Z]); end;
begin
  Result := V(aLo, aLo, aLo) + V(aHi, aLo, aLo) + V(aHi, aHi, aLo) + V(aLo, aHi, aLo) +
            V(aLo, aLo, aHi) + V(aHi, aLo, aHi) + V(aHi, aHi, aHi) + V(aLo, aHi, aHi) +
            'f 1 2 3 4'#10'f 5 6 7 8'#10'f 1 2 6 5'#10'f 2 3 7 6'#10'f 3 4 8 7'#10'f 4 1 5 8'#10;
end;

// Where the bear (a 0..100 cube at 1/100, standing on its base centre at
// aPos) should be.
procedure Expected(const aPos: TpvVector3D; aSize: Double; out aMin, aMax: TpvVector3D);
  Var Up, Half : TpvVector3D;
begin
  Up   := vgWorldUp;
  Half := TpvVector3D.Create(aSize / 2, aSize / 2, aSize / 2);
  // Centred across, bottom on aPos along up.
  aMin := aPos - Half + Up * (aSize / 2);
  aMax := aMin + TpvVector3D.Create(aSize, aSize, aSize);
end;

function Corner: TpvVector3D;
  Var Up : TpvVector3D;
begin
  // (9, 9, 9) brought down to the floor along up.
  Up := vgWorldUp;
  Result := TpvVector3D.Create(9, 9, 9) - Up * 9;
end;

procedure TestComposition;
var
  Scene        : TvgScene;
  Room, Bear   : TvgSceneLoader_OBJ;
  RoomSet,
  BearSet      : TvgObjectSet;
  BearStore,
  RoomStore    : TvgObjectStore;
  Lo, Hi,
  ELo, EHi     : TpvVector3D;
  First, Again : TArray<TpvVector3D>;
  Rec          : TRecorder;
  TM           : TToolRecorder;
  Edited       : TvgObjectData;
  P            : TvgSetPlacement;
  I            : Integer;
  Same         : Boolean;
begin
  Writeln('composition');
  Scene := TvgScene.Create(nil);
  Room  := TvgSceneLoader_OBJ.Create(nil);
  Bear  := TvgSceneLoader_OBJ.Create(nil);
  TM    := TToolRecorder.Create(nil);
  try
    TM.Scene := Scene;
    Room.Name := 'Room';
    Bear.Name := 'Bear';
    Room.FileName := RoomFile;
    Bear.FileName := BearFile;
    Room.Scene := Scene;
    Bear.Scene := Scene;

    Room.LoadScene;
    Bear.LoadScene;
    Check('two loaders, two stores', Scene.SceneData.Count = 2);
    Check('two object sets', Scene.ObjectSetCount = 2);
    RoomSet := Room.ObjectSet;
    BearSet := Bear.ObjectSet;
    Check('each loader has its own set', Assigned(RoomSet) and Assigned(BearSet) and (RoomSet <> BearSet));
    Check('each set has one store', (RoomSet.StoreCount = 1) and (BearSet.StoreCount = 1));
    Check('sets are named after their loaders', (RoomSet.Name = 'Room') and (BearSet.Name = 'Bear'));
    Check('a store knows its set', BearSet.Stores[0].ObjectSet = BearSet);
    BearStore := BearSet.Stores[0];

    // Loading the room again leaves the bear alone.
    Room.LoadScene;
    Check('reloading one set keeps the other', (Scene.SceneData.Count = 2) and
          (Scene.SceneData.IndexOf(BearStore) >= 0) and (BearSet.StoreCount = 1) and
          (BearSet.Stores[0] = BearStore));
    Check('the reloaded set is still the same set', Room.ObjectSet = RoomSet);

    // Model bounds, as loaded.
    Check('model bounds of the bear', BearSet.GetModelBounds(Lo, Hi) and
          NearV(Lo, TpvVector3D.Create(0, 0, 0)) and NearV(Hi, TpvVector3D.Create(100, 100, 100)));

    // Place the bear: 1/100, standing in the corner.
    Rec := TRecorder.Create;
    Scene.AddExtension(Rec);
    Bear.Transform.BeginUpdate;
    Bear.Transform.UniformScale := 0.01;
    Bear.Transform.Pivot := pmBaseCentre;
    Bear.Transform.Position := Corner;
    Bear.Transform.EndUpdate;
    Expected(Corner, 1, ELo, EHi);
    Check('the bear is placed in the corner', BearSet.GetBounds(Lo, Hi) and NearV(Lo, ELo) and NearV(Hi, EHi));
    Check('one change recorded for one update', Rec.Count = 1);
    Check('it records where it started', Rec.Last.IsIdentity);
    Check('the room did not move', RoomSet.GetBounds(Lo, Hi) and
          NearV(Lo, TpvVector3D.Create(0, 0, 0)) and NearV(Hi, TpvVector3D.Create(10, 10, 10)));
    Check('the model bounds are unchanged by placing', BearSet.GetModelBounds(Lo, Hi) and
          NearV(Hi, TpvVector3D.Create(100, 100, 100)));
    First := BearSet.Stores[0].GetObjectItem(0).GetVertexWorldPositions;

    // Turned and back: no drift.
    for I := 1 to 20 do
      Bear.Transform.RotationZ := I * 17.3;
    Bear.Transform.RotationZ := 0;
    Again := BearSet.Stores[0].GetObjectItem(0).GetVertexWorldPositions;
    Same := Length(First) = Length(Again);
    for I := 0 to High(First) do
      if Same and not NearV(First[I], Again[I], 1E-6) then Same := False;
    Check('turned 20 times and back, the vertices are where they were', Same);

    // A change in steps (a drag) reaches the history once.
    Rec.Count := 0;
    TM.Count  := 0;
    P := Bear.Transform.Placement;
    BearSet.BeginTransformChange;
    for I := 1 to 5 do
      Bear.Transform.PositionX := Corner.x - I * 0.1;
    BearSet.EndTransformChange;
    Check('a drag is one change', Rec.Count = 1);
    Check('it starts where the drag started', Rec.Last.Same(P));
    Check('the tool manager is told once, with the start', (TM.Count = 1) and TM.Last.Same(P));
    // Undo: put the start back.
    Bear.Transform.Placement := Rec.Last;
    Check('undo puts the bear back', BearSet.GetBounds(Lo, Hi) and NearV(Lo, ELo) and NearV(Hi, EHi));

    // Edited after placing: the edit is kept when it is placed again.
    BearSet.Stores[0].GetObjectItem(0).Translate(TpvVector3D.Create(1, 0, 0));
    Edited := BearSet.Stores[0].GetObjectItem(0).GetData;
    Bear.Transform.UniformScale := 0.02;
    // Rest taken again through the 1/100 placement: the edit is +100 in the
    // model, so +2 at 1/50 from the same pivot.
    Check('an edit made after placing is kept', BearSet.GetBounds(Lo, Hi) and
          Near(Lo.x, Corner.x + 1) and Near(Hi.x - Lo.x, 2));
    Bear.Transform.UniformScale := 0.01;
    // Placed back where it was edited: the very bytes it had, so an undo
    // history comparing them finds the object as it left it.
    Check('placed back, an edited object has exactly its edited data',
          BearSet.Stores[0].GetObjectItem(0).GetData.SameAs(Edited));

    // Unload: only the bear goes.
    RoomStore := RoomSet.Stores[0];
    Bear.Unload;
    Check('unload takes only that set', (Scene.SceneData.Count = 1) and
          (Scene.SceneData[0] = RoomStore) and (BearSet.StoreCount = 0));
    Check('the set stays for the next load', Bear.ObjectSet = BearSet);
    Bear.LoadScene;
    Check('loaded again, placed again', (BearSet.StoreCount = 1) and BearSet.GetBounds(Lo, Hi) and
          NearV(Lo, ELo) and NearV(Hi, EHi));

    // A load with no loader replaces the whole scene.
    vgLoadSceneFile(Scene, RoomFile);
    Check('a load with no loader replaces everything', (Scene.SceneData.Count = 1) and
          (RoomSet.StoreCount = 0) and (BearSet.StoreCount = 0));
    Check('the sets are kept, empty, and the file has its own', (Scene.ObjectSetCount = 3) and
          Assigned(Scene.FindObjectSet('room.obj')) and (Scene.FindObjectSet('room.obj').StoreCount = 1) and
          Scene.FindObjectSet('room.obj').PickWhole and (Scene.FindObjectSet('room.obj').Loader = nil));
    vgLoadSceneFile(Scene, RoomFile);
    Check('loading again replaces the file''s set, not adds one', (Scene.ObjectSetCount = 3) and
          (Scene.FindObjectSet('room.obj').StoreCount = 1));

    // A loader moved to no scene takes its set with it.
    Bear.Scene := nil;
    Check('a loader leaving takes its set', Scene.ObjectSetCount = 2);
    Check('the tool manager is told the set has gone', TM.Gone = BearSet);
  finally
    TM.Free;
    Bear.Free;
    Room.Free;
    Scene.Free;
  end;
end;

// An extension places the set's objects and moves the level-of-detail groups
// anchored to them; the groups must not be moved again by the set.
procedure TestExtensionAnchor;
var
  Scene : TvgScene;
  Bear  : TvgSceneLoader_OBJ;
  Obj   : TvgObject;
  G     : TvgLodGroup;
begin
  Writeln('anchor placed by an extension');
  Scene := TvgScene.Create(nil);
  Bear  := TvgSceneLoader_OBJ.Create(nil);
  try
    Bear.FileName := BearFile;
    Bear.Scene    := Scene;
    Bear.LoadScene;
    Obj := Bear.ObjectSet.Stores[0].GetObjectItem(0);

    G := vgLodGroups(Scene).Add(lmDistance, 'bear');
    G.AddLevel; G.AddLevel;
    G.AddObject(0, Obj);
    G.SetThresholds([100]);
    G.SetCentre(TpvVector3D.Create(0, 0, 0));
    G.SetAnchor(Obj, vgIdentityD);
    Scene.AddExtension(TClaimer.Create);

    Bear.Transform.PositionX := 50;
    Check('the group moved once with its anchor', Near(G.WorldCentre.x, 50));
    Bear.Transform.PositionX := 20;
    Check('and back, once', Near(G.WorldCentre.x, 20));
  finally
    Bear.Free;
    Scene.Free;
  end;
end;

// ---------------------------------------------------------------------------
function AsText(C: TComponent): string;
var
  Bin : TMemoryStream;
  Txt : TStringStream;
begin
  Bin := TMemoryStream.Create;
  Txt := TStringStream.Create('');
  try
    Bin.WriteComponent(C);
    Bin.Position := 0;
    ObjectBinaryToText(Bin, Txt);
    Result := Txt.DataString;
  finally
    Txt.Free;
    Bin.Free;
  end;
end;

procedure FromText(C: TComponent; const S: string);
var
  Bin : TMemoryStream;
  Txt : TStringStream;
begin
  Bin := TMemoryStream.Create;
  Txt := TStringStream.Create(S);
  try
    ObjectTextToBinary(Txt, Bin);
    Bin.Position := 0;
    Bin.ReadComponent(C);
  finally
    Txt.Free;
    Bin.Free;
  end;
end;

function Has(const S, Sub: string): Boolean;
begin
  Result := Pos(Sub, S) > 0;
end;

procedure TestDfm;
var
  DM, DM2    : TDataModule;
  Scene      : TvgScene;
  Room, Bear : TvgSceneLoader_OBJ;
  Text       : string;
  S2         : TvgScene;
  B2         : TvgSceneLoader_OBJ;
  Lo, Hi,
  ELo, EHi   : TpvVector3D;
begin
  Writeln('dfm');
  DM := TDataModule.CreateNew(nil);
  DM2 := nil;
  try
    DM.Name := 'Composed';
    Scene := TvgScene.Create(DM);
    Scene.Name := 'Scene1';
    Room := TvgSceneLoader_OBJ.Create(DM);
    Room.Name := 'Room';
    Room.FileName := RoomFile;
    Room.AutoLoad := True;
    Room.Scene := Scene;
    Bear := TvgSceneLoader_OBJ.Create(DM);
    Bear.Name := 'Bear';
    Bear.FileName := BearFile;
    Bear.AutoLoad := True;
    Bear.Transform.UniformScale := 0.01;
    Bear.Transform.Pivot := pmBaseCentre;
    Bear.Transform.Position := Corner;
    Bear.Scene := Scene;

    Text := AsText(DM);
    Check('AutoLoad is saved', Has(Text, 'AutoLoad = True'));
    Check('the scale is saved', Has(Text, 'Transform.ScaleX = 0.01'));
    Check('the pivot is saved', Has(Text, 'Transform.Pivot = pmBaseCentre'));
    Check('a default transform value is not saved', not Has(Text, 'Transform.RotationX'));
    Check('the room saves no transform', Pos('Transform.', Copy(Text, Pos('object Room', Text),
          Pos('object Bear', Text) - Pos('object Room', Text))) = 0);

    DM2 := TDataModule.CreateNew(nil);
    FromText(DM2, Text);
    S2 := DM2.FindComponent('Scene1') as TvgScene;
    B2 := DM2.FindComponent('Bear') as TvgSceneLoader_OBJ;
    Check('the scene and loaders came back', Assigned(S2) and Assigned(B2) and (B2.Scene = S2));
    if not (Assigned(S2) and Assigned(B2)) then Exit;
    Check('both sets loaded themselves', (S2.ObjectSetCount = 2) and (S2.SceneData.Count = 2));
    Check('no load warnings', Length(B2.Warnings) = 0);
    Expected(Corner, 1, ELo, EHi);
    Check('the bear came back placed', Assigned(B2.ObjectSet) and B2.ObjectSet.GetBounds(Lo, Hi) and
          NearV(Lo, ELo) and NearV(Hi, EHi));
  finally
    DM2.Free;
    DM.Free;
  end;
end;

procedure TestPlacementMaths;
var
  M  : TpvMatrix4x4D;
  P  : TpvVector3D;
begin
  Writeln('placement maths');
  // Scale 2, turn 90 degrees about Z: (1,0,0) -> (0,2,0), then moved by (5,0,0).
  M := vgPlacementMatrixD(TpvVector3D.Create(0, 0, 0), TpvVector3D.Create(5, 0, 0),
                          TpvVector3D.Create(0, 0, 90), TpvVector3D.Create(2, 2, 2));
  P := M.MulHomogen(TpvVector3D.Create(1, 0, 0));
  Check('scale, turn about Z, then move', NearV(P, TpvVector3D.Create(5, 2, 0), 1E-9));
  // X then Y: (0,1,0) about X 90 -> (0,0,1), about Y 90 -> (1,0,0).
  M := vgPlacementMatrixD(TpvVector3D.Create(0, 0, 0), TpvVector3D.Create(0, 0, 0),
                          TpvVector3D.Create(90, 90, 0), TpvVector3D.Create(1, 1, 1));
  P := M.MulHomogen(TpvVector3D.Create(0, 1, 0));
  Check('X is turned before Y', NearV(P, TpvVector3D.Create(1, 0, 0), 1E-9));
  // The pivot lands on the position.
  M := vgPlacementMatrixD(TpvVector3D.Create(3, 4, 5), TpvVector3D.Create(-1, -2, -3),
                          TpvVector3D.Create(10, 20, 30), TpvVector3D.Create(0.5, 2, 3));
  Check('the pivot lands on the position', NearV(M.MulHomogen(TpvVector3D.Create(3, 4, 5)),
        TpvVector3D.Create(-1, -2, -3), 1E-9));
  Check('identity is identity', vgMatrixIsIdentity(vgIdentityD));
end;

procedure TestLoadEvents;
var
  Scene   : TvgScene;
  L       : TvgSceneLoader_OBJ;
  W       : TLoadWatcher;
  Before  : HCURSOR;
  Raised  : Boolean;
begin
  Writeln('load events and busy cursor');
  Scene := TvgScene.Create(nil);
  L     := TvgSceneLoader_OBJ.Create(nil);
  W     := TLoadWatcher.Create;
  try
    Check('BusyCursor is on by default', L.BusyCursor);
    L.Scene       := Scene;
    L.FileName    := RoomFile;
    L.OnLoadBegin := W.LoadBegin;
    L.OnLoadEnd   := W.LoadEnd;
    Before := GetCursor;

    L.LoadScene;
    Check('one OnLoadBegin and one OnLoadEnd per load', (W.Begins = 1) and (W.Ends = 1));
    Check('OnLoadBegin comes before OnLoadEnd', W.EndsAtBegin = 0);
    Check('the wait cursor shows during the load', W.CursorAtBegin = LoadCursor(0, IDC_WAIT));
    Check('the cursor goes back after the load', GetCursor = Before);

    // A load that fails still ends.
    L.FileName := TPath.Combine(Folder, 'missing.obj');
    Raised := False;
    try
      L.LoadScene;
    except
      Raised := True;
    end;
    Check('a failed load raises', Raised);
    Check('a failed load still fires OnLoadEnd', (W.Begins = 2) and (W.Ends = 2));
    Check('the cursor goes back after a failed load', GetCursor = Before);

    // BusyCursor off: events still fire, cursor untouched.
    L.BusyCursor := False;
    L.FileName   := RoomFile;
    L.LoadScene;
    Check('without BusyCursor the events still fire', (W.Begins = 3) and (W.Ends = 3));
    Check('without BusyCursor the cursor is left alone', W.CursorAtBegin = Before);
  finally
    L.Free;
    Scene.Free;
    W.Free;
  end;
end;

begin
  try
    RegisterClasses([TvgScene, TvgSceneLoader_OBJ]);
    Folder := TPath.Combine(TPath.GetTempPath, 'vgObjectSetTest');
    ForceDirectories(Folder);
    RoomFile := WriteFile('room.obj', CubeOBJ(0, 10));
    BearFile := WriteFile('bear.obj', CubeOBJ(0, 100));

    TestPlacementMaths;
    TestComposition;
    TestExtensionAnchor;
    TestDfm;
    TestLoadEvents;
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
