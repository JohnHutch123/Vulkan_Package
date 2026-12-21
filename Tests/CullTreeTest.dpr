program CullTreeTest;

{$APPTYPE CONSOLE}

{ Checks the dynamic AABB tree used for culling (Vulkan_CullTree) against
  testing every box, and the data store's use of it:

    - TvgCullTree.QueryFrustum and QueryRay give exactly what brute force
      gives, for thousands of random boxes, after moves, removes and a
      truncate as well as when first built;
    - vgRayHitsAABB on the edge cases of the slab test;
    - TvgVulkanDataStore.QueryFrustumObjects / QueryRayObjects with the tree
      (store above CullTreeThreshold) agree with the store's own per-object
      decision (ShouldCullObject) and with the tree switched off, after the
      edits that move objects: vertex writes, instance matrices, deletes,
      cull modes and explicit bounds.

  Nothing here needs a Vulkan device. }

uses
  System.SysUtils,
  System.Math,
  System.Generics.Collections,
  PasVulkan.Math,
  Vulkan_Components_Camera,
  Vulkan_Components_Descriptors,
  Vulkan_Components_DataStore,
  Vulkan_CullTree;

var
  Failures : Integer = 0;

procedure Check(const Name: string; Got, Expect: Boolean);
begin
  if Got = Expect then
    Writeln(Format('  ok   %-52s %s', [Name, BoolToStr(Got, True)]))
  else
  begin
    Writeln(Format('  FAIL %-52s got %s expected %s',
      [Name, BoolToStr(Got, True), BoolToStr(Expect, True)]));
    Inc(Failures);
  end;
end;

function V(X, Y, Z: Single): TpvVector3;
begin
  Result := TpvVector3.Create(X, Y, Z);
end;

function RandIn(aLo, aHi: Double): Single;
begin
  Result := aLo + Random * (aHi - aLo);
end;

function RandomBox(aSpread, aMaxSize: Double): TvgAABB;
var
  C, H : TpvVector3;
begin
  C := V(RandIn(-aSpread, aSpread), RandIn(-aSpread, aSpread), RandIn(-aSpread, aSpread));
  H := V(RandIn(0.01, aMaxSize), RandIn(0.01, aMaxSize), RandIn(0.01, aMaxSize));
  Result.Reset;
  Result.SetBounds(C - H, C + H);
end;

{ A camera somewhere in the cloud looking at a random point. }
function RandomFrustum(aSpread: Double): TvgFrustrumPlanes;
var
  Cam : TvgCamera;
  Eye, Target : TpvVector3;
begin
  Cam := TvgCamera.Create;
  try
    Eye    := V(RandIn(-aSpread, aSpread), RandIn(-aSpread, aSpread), RandIn(-aSpread, aSpread));
    Target := V(RandIn(-aSpread, aSpread), RandIn(-aSpread, aSpread), RandIn(-aSpread, aSpread));
    if (Eye - Target).Length < 1 then
      Target := Eye + V(0, 0, -10);
    Cam.InitializeFromParameters(Eye, Target, V(0, 1, 0.01),
                                 RandIn(20, 90), 0.1, RandIn(20, 4 * aSpread), 1.0);
    Result := Cam.GetFrustumPlanesForAspect(RandIn(0.5, 2.0));
  finally
    Cam.Free;
  end;
end;

function SameList(const A, B: TArray<Integer>): Boolean;
var
  I : Integer;
begin
  Result := Length(A) = Length(B);
  if Result then
    for I := 0 to High(A) do
      if A[I] <> B[I] then Exit(False);
end;

// ---------------------------------------------------------------------------
// The tree on its own, against a brute-force reference kept beside it.

const
  NBOX = 10000;

var
  RefBox    : array of TvgAABB;
  RefAlways : array of Boolean;
  RefLive   : array of Boolean;

function BruteFrustum(const F: TvgFrustrumPlanes): TArray<Integer>;
var
  I, N : Integer;
begin
  SetLength(Result, Length(RefBox));
  N := 0;
  for I := 0 to High(RefBox) do
    if RefLive[I] and (RefAlways[I] or vgFrustumTestAABB(F, RefBox[I])) then
    begin
      Result[N] := I;
      Inc(N);
    end;
  SetLength(Result, N);
end;

function BruteRay(const O, D: TpvVector3): TArray<Integer>;
var
  I, N : Integer;
begin
  SetLength(Result, Length(RefBox));
  N := 0;
  for I := 0 to High(RefBox) do
    if RefLive[I] and
       (RefAlways[I] or not RefBox[I].Valid or
        vgRayHitsAABB(O, D, RefBox[I].Min, RefBox[I].Max)) then
    begin
      Result[N] := I;
      Inc(N);
    end;
  SetLength(Result, N);
end;

procedure Put(T: TvgCullTree; I: Integer; const B: TvgAABB; Always: Boolean);
begin
  RefBox[I]    := B;
  RefAlways[I] := Always or not B.Valid;
  RefLive[I]   := True;
  T.SetObject(I, B, Always);
end;

function CompareAll(T: TvgCullTree; aRounds: Integer): Boolean;
var
  R : Integer;
  F : TvgFrustrumPlanes;
  O, D : TpvVector3;
begin
  Result := True;
  for R := 1 to aRounds do
  begin
    F := RandomFrustum(100);
    if not SameList(T.QueryFrustum(F), BruteFrustum(F)) then
      Result := False;

    O := V(RandIn(-120, 120), RandIn(-120, 120), RandIn(-120, 120));
    D := V(RandIn(-1, 1), RandIn(-1, 1), RandIn(-1, 1));
    if R mod 5 = 0 then D.y := 0;      //axis-parallel slabs too
    if not SameList(T.QueryRay(O, D), BruteRay(O, D)) then
      Result := False;
  end;
end;

procedure TestTreeAgainstBruteForce;
var
  T : TvgCullTree;
  I, Live, Culled : Integer;
  Empty : TvgAABB;
  F : TvgFrustrumPlanes;
begin
  Writeln('--- TvgCullTree vs testing every box ---');
  RandSeed := 12345;
  SetLength(RefBox, NBOX);
  SetLength(RefAlways, NBOX);
  SetLength(RefLive, NBOX);
  Empty.Reset;

  T := TvgCullTree.Create;
  try
    for I := 0 to NBOX - 1 do
      if I mod 97 = 0 then
        Put(T, I, Empty, False)              //no box yet: always returned
      else
        Put(T, I, RandomBox(100, 3), I mod 211 = 0);

    Check('every object is in the tree or on the always list',
      T.ProxyCount + T.AlwaysCount = NBOX, True);
    Check('built: frustum and ray results match', CompareAll(T, 40), True);

    //some frustum must actually cull, or the comparison proves little
    F := RandomFrustum(100);
    Culled := NBOX - Length(T.QueryFrustum(F));
    Check('a random view culls something', Culled > 0, True);

    //move a fifth of the objects
    for I := 0 to NBOX - 1 do
      if I mod 5 = 1 then
        Put(T, I, RandomBox(100, 6), False);
    Check('after moves: results match', CompareAll(T, 40), True);

    //setting an unchanged box is a no-op
    Live := T.ProxyCount;
    Put(T, 2, RefBox[2], RefAlways[2]);
    Check('setting the same box again changes nothing', T.ProxyCount = Live, True);

    //remove some, give others an empty box, make some always visible
    for I := 0 to NBOX - 1 do
      case I mod 13 of
        3: begin T.RemoveObject(I); RefLive[I] := False; end;
        4: Put(T, I, Empty, False);
        5: Put(T, I, RefBox[I], True);
      end;
    Check('after removes and mode changes: results match', CompareAll(T, 40), True);

    //truncate the tail
    T.Truncate(NBOX div 2);
    for I := NBOX div 2 to NBOX - 1 do
      RefLive[I] := False;
    Check('after truncate: results match', CompareAll(T, 40), True);
    Check('truncate leaves no object past the end',
      T.Count = NBOX div 2, True);

    //and grow again
    for I := NBOX div 2 to NBOX - 1 do
      Put(T, I, RandomBox(100, 3), False);
    Check('after regrowing: results match', CompareAll(T, 40), True);

    T.Clear;
    for I := 0 to High(RefLive) do RefLive[I] := False;
    Check('cleared: no proxies', T.ProxyCount + T.AlwaysCount = 0, True);
    Check('cleared: frustum returns nothing',
      Length(T.QueryFrustum(RandomFrustum(100))) = 0, True);
  finally
    T.Free;
  end;
  Writeln;
end;

procedure TestRaySlab;
begin
  Writeln('--- vgRayHitsAABB ---');
  Check('straight through',
    vgRayHitsAABB(V(-5, 0, 0), V(1, 0, 0), V(-1, -1, -1), V(1, 1, 1)), True);
  Check('pointing away',
    vgRayHitsAABB(V(-5, 0, 0), V(-1, 0, 0), V(-1, -1, -1), V(1, 1, 1)), False);
  Check('starting inside',
    vgRayHitsAABB(V(0, 0, 0), V(0, 0, -1), V(-1, -1, -1), V(1, 1, 1)), True);
  Check('parallel, outside the slab',
    vgRayHitsAABB(V(-5, 2, 0), V(1, 0, 0), V(-1, -1, -1), V(1, 1, 1)), False);
  Check('parallel, inside the slab',
    vgRayHitsAABB(V(-5, 0.5, 0), V(1, 0, 0), V(-1, -1, -1), V(1, 1, 1)), True);
  Check('diagonal miss past a corner',
    vgRayHitsAABB(V(-5, 0, 0), V(1, 1.5, 0), V(-1, -1, -1), V(1, 1, 1)), False);
  Writeln;
end;

// ---------------------------------------------------------------------------
// The store: tree path against its own per-object decision.

function TranslationS(TX, TY, TZ: Single): TvgMatrix4x4S;
begin
  Result     := TvgMatrix4x4S.Identity;
  Result.M41 := TX;
  Result.M42 := TY;
  Result.M43 := TZ;
end;

const
  NOBJ = 600;

function StoreBrute(DS: TvgVulkanDataStore; const Deleted: array of Boolean;
  const F: TvgFrustrumPlanes): TArray<Integer>;
var
  I, N : Integer;
begin
  SetLength(Result, Length(Deleted));
  N := 0;
  for I := 0 to High(Deleted) do
    if not Deleted[I] and not DS.ShouldCullObject(I, F) then
    begin
      Result[N] := I;
      Inc(N);
    end;
  SetLength(Result, N);
end;

{ Store answers with the tree on and off, and the per-object answer, all agree. }
function StoreAgrees(DS: TvgVulkanDataStore; const Deleted: array of Boolean;
  aRounds: Integer): Boolean;
var
  R : Integer;
  F : TvgFrustrumPlanes;
  O, D : TpvVector3;
  WithTree, NoTree, Brute, RayTree, RayNoTree : TArray<Integer>;
begin
  Result := True;
  for R := 1 to aRounds do
  begin
    F := RandomFrustum(60);
    O := V(RandIn(-70, 70), RandIn(-70, 70), RandIn(-70, 70));
    D := V(RandIn(-1, 1), RandIn(-1, 1), RandIn(-1, 1));

    DS.CullTreeThreshold := 64;
    WithTree := DS.QueryFrustumObjects(F);
    RayTree  := DS.QueryRayObjects(O, D);

    DS.CullTreeThreshold := 0;
    NoTree    := DS.QueryFrustumObjects(F);
    RayNoTree := DS.QueryRayObjects(O, D);

    Brute := StoreBrute(DS, Deleted, F);

    DS.CullTreeThreshold := 64;

    if not SameList(WithTree, NoTree) or not SameList(WithTree, Brute) or
       not SameList(RayTree, RayNoTree) then
      Result := False;
  end;
end;

procedure TestStore;
var
  DS : TvgVulkanDataStore;
  I, Obj : Integer;
  C : TpvVector3;
  Deleted : array of Boolean;
  Inst : array of Integer;
  F : TvgFrustrumPlanes;
begin
  Writeln('--- TvgVulkanDataStore culling through the tree ---');
  RandSeed := 777;
  SetLength(Deleted, NOBJ);
  SetLength(Inst, 0);

  DS := TvgVulkanDataStore.Create(nil);
  try
    DS.SetupVertexAttributes([vdtPosition]);
    DS.SetupInstanceAttributes([idtMatrix]);
    Check('default threshold is 64', DS.CullTreeThreshold = 64, True);

    for I := 0 to NOBJ - 1 do
    begin
      Obj := DS.AddDataObject(I mod 10 = 0);
      DS.AllocateVertices(Obj, 2);
      C := V(RandIn(-50, 50), RandIn(-50, 50), RandIn(-50, 50));
      DS.SetObjectVertexPosition(Obj, 0, C.x - 1, C.y - 1, C.z - 1);
      DS.SetObjectVertexPosition(Obj, 1, C.x + 1, C.y + 1, C.z + 1);
      if I mod 10 = 0 then
      begin
        DS.AllocateInstances(Obj, 2);
        DS.SetObjectInstanceMatrix(Obj, 0, TranslationS(0, 0, 0));
        DS.SetObjectInstanceMatrix(Obj, 1, TranslationS(RandIn(-20, 20), 0, 0));
        SetLength(Inst, Length(Inst) + 1);
        Inst[High(Inst)] := Obj;
      end;
    end;

    Check('built: tree, no tree and per-object agree', StoreAgrees(DS, Deleted, 30), True);

    F := RandomFrustum(60);
    Check('a random view culls something',
      Length(DS.QueryFrustumObjects(F)) < NOBJ, True);

    //move instanced objects by their matrices
    for I := 0 to High(Inst) do
      DS.SetObjectInstanceMatrix(Inst[I], 1, TranslationS(0, RandIn(-40, 40), 0));
    Check('after instance moves: agree', StoreAgrees(DS, Deleted, 30), True);

    //move plain objects by rewriting their vertices and rebuilding bounds
    for I := 0 to NOBJ - 1 do
      if (I mod 7 = 3) and (I mod 10 <> 0) then
      begin
        C := V(RandIn(-50, 50), RandIn(-50, 50), RandIn(-50, 50));
        DS.SetObjectVertexPosition(I, 0, C.x - 2, C.y - 2, C.z - 2);
        DS.SetObjectVertexPosition(I, 1, C.x + 2, C.y + 2, C.z + 2);
        DS.RebuildObjectBounds(I);
      end;
    Check('after vertex moves: agree', StoreAgrees(DS, Deleted, 30), True);

    //delete some, opt some out, give some explicit bounds
    for I := 0 to NOBJ - 1 do
      case I mod 17 of
        5: begin DS.DeleteDataObject(I); Deleted[I] := True; end;
        6: DS.SetObjectCullMode(I, cmNever);
        7: DS.SetObjectBounds(I, V(200, 200, 200), V(201, 201, 201));
      end;
    Check('after deletes, cmNever and explicit bounds: agree',
      StoreAgrees(DS, Deleted, 30), True);

    //cmNever objects come back from every query
    F := RandomFrustum(60);
    Check('cmNever object is never culled',
      TArray.BinarySearch<Integer>(DS.QueryFrustumObjects(F), 6, Obj), True);

    //back to auto from manual rebuilds from the vertex data
    DS.SetObjectCullMode(7, cmAuto);
    Check('after leaving cmManual: agree', StoreAgrees(DS, Deleted, 10), True);

    //a small store does not use the tree, and still agrees
    DS.ClearAll(False);
    SetLength(Deleted, 10);
    for I := 0 to 9 do
    begin
      Deleted[I] := False;
      Obj := DS.AddDataObject(False);
      DS.AllocateVertices(Obj, 2);
      DS.SetObjectVertexPosition(Obj, 0, I * 10, 0, 0);
      DS.SetObjectVertexPosition(Obj, 1, I * 10 + 1, 1, 1);
    end;
    Check('after ClearAll, small store: agree', StoreAgrees(DS, Deleted, 10), True);
  finally
    DS.Free;
  end;
  Writeln;
end;

begin
  try
    TestRaySlab;
    TestTreeAgainstBruteForce;
    TestStore;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION ', E.ClassName, ': ', E.Message);
      Inc(Failures);
    end;
  end;

  if Failures = 0 then
    Writeln('ALL CULL TREE TESTS PASSED')
  else
    Writeln(Failures, ' CULL TREE TEST(S) FAILED');
  ExitCode := Ord(Failures > 0);
end.
