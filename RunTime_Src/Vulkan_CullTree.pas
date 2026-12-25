unit Vulkan_CullTree;

(******************************************************************************
 *  TvgCullTree: object boxes in PasVulkan's dynamic AABB tree, so frustum    *
 *  culling and ray queries visit only the branches that can be hit instead   *
 *  of every object.                                                          *
 *                                                                            *
 *  Objects are known by their index (the store's object index).  A box the   *
 *  tree cannot judge - not Valid, or an object that must never be culled -  *
 *  is kept on an "always" list and every query returns it.                   *
 *                                                                            *
 *  Results are exactly what testing every box would give: inner nodes only   *
 *  prune, and each leaf is tested with its own exact box (the tree's leaves  *
 *  are slightly enlarged).  Indices come back in ascending order, so a draw  *
 *  loop keeps its order and its buffer-binding shortcuts.                    *
 *                                                                            *
 *  Not thread-safe: the owner (TvgVulkanDataStore) holds its lock.           *
 ******************************************************************************)

interface

{$INCLUDE VulkanPackage.inc}

uses
  System.SysUtils,
  System.Math,
  System.Generics.Collections,
  System.Generics.Defaults,
  PasVulkan.Types,
  PasVulkan.Math,
  PasVulkan.BVH.DynamicAABBTree,
  Vulkan_Components_Camera;

type
  TvgCullTree = class
  private
    fTree     : TpvBVHDynamicAABBTree;
    fProxy    : TArray<TpvSizeInt>;     //per index: tree node, NULLNODE when none
    fBoxes    : TArray<TvgAABB>;        //per index: the exact box
    fAlways   : TArray<Boolean>;        //per index: on the always list
    fKnown    : TArray<Boolean>;        //per index: set and not removed
    fCount    : Integer;                //indices covered (high water mark + 1)
    fProxies  : Integer;
    fAlwaysN  : Integer;
    fStack    : TArray<TpvSizeInt>;
    procedure Grow(aIndex: Integer);
    procedure Detach(aIndex: Integer);
    function  NodeVisible(const aFrustum: TvgFrustrumPlanes; const aBox: TpvAABB): Boolean;
    procedure Finish(var aOut: TArray<Integer>; aN: Integer);
  public
    constructor Create;
    destructor Destroy; override;

    procedure Clear;

    { Sets (adds or replaces) object aIndex.  aAlwaysVisible, or a box that is
      not Valid, puts it on the always list instead of in the tree. }
    procedure SetObject(aIndex: Integer; const aBox: TvgAABB; aAlwaysVisible: Boolean = False);
    procedure RemoveObject(aIndex: Integer);

    { Removes every object with an index of aCount or more. }
    procedure Truncate(aCount: Integer);

    { Objects the frustum may see, ascending: exactly those for which
      vgFrustumTestAABB is True, plus the always list. }
    function QueryFrustum(const aFrustum: TvgFrustrumPlanes): TArray<Integer>;

    { Objects whose box the ray aOrigin + t*aDirection (t >= 0) passes
      through, ascending, plus the always list. }
    function QueryRay(const aOrigin, aDirection: TpvVector3): TArray<Integer>;

    { Objects in the tree, objects on the always list. }
    property ProxyCount  : Integer read fProxies;
    property AlwaysCount : Integer read fAlwaysN;
    { One more than the highest index ever set (removed ones included). }
    property Count       : Integer read fCount;
  end;

  { The slab test: does the ray aOrigin + t*aDirection, t >= 0, pass through
    the box?  A zero direction component needs the origin inside that slab. }
  function vgRayHitsAABB(const aOrigin, aDirection: TpvVector3; const aMin, aMax: TpvVector3): Boolean;

implementation

function vgRayHitsAABB(const aOrigin, aDirection: TpvVector3; const aMin, aMax: TpvVector3): Boolean;
var
  TMin, TMax, T1, T2, O, D, Lo, Hi, Tmp : Double;
  Axis : Integer;
begin
  TMin := 0;
  TMax := MaxDouble;
  for Axis := 0 to 2 do
  begin
    case Axis of
      0: begin O := aOrigin.x; D := aDirection.x; Lo := aMin.x; Hi := aMax.x; end;
      1: begin O := aOrigin.y; D := aDirection.y; Lo := aMin.y; Hi := aMax.y; end;
    else begin O := aOrigin.z; D := aDirection.z; Lo := aMin.z; Hi := aMax.z; end;
    end;

    if D = 0 then
    begin
      if (O < Lo) or (O > Hi) then Exit(False);
    end
    else
    begin
      T1 := (Lo - O) / D;
      T2 := (Hi - O) / D;
      if T1 > T2 then begin Tmp := T1; T1 := T2; T2 := Tmp; end;
      if T1 > TMin then TMin := T1;
      if T2 < TMax then TMax := T2;
      if TMin > TMax then Exit(False);
    end;
  end;
  Result := True;
end;

{ TvgCullTree }

constructor TvgCullTree.Create;
begin
  inherited Create;
  fTree := TpvBVHDynamicAABBTree.Create(False);
end;

destructor TvgCullTree.Destroy;
begin
  FreeAndNil(fTree);
  inherited;
end;

procedure TvgCullTree.Clear;
begin
  fTree.Clear;
  fProxy   := nil;
  fBoxes   := nil;
  fAlways  := nil;
  fKnown   := nil;
  fCount   := 0;
  fProxies := 0;
  fAlwaysN := 0;
end;

procedure TvgCullTree.Grow(aIndex: Integer);
var
  I, N : Integer;
begin
  if aIndex < fCount then exit;

  N := Length(fProxy);
  if aIndex >= N then
  begin
    N := N * 2;
    if N < 64 then N := 64;
    while N <= aIndex do N := N * 2;
    SetLength(fProxy,  N);
    SetLength(fBoxes,  N);
    SetLength(fAlways, N);
    SetLength(fKnown,  N);
  end;

  for I := fCount to aIndex do
  begin
    fProxy[I]  := TpvBVHDynamicAABBTree.NULLNODE;
    fAlways[I] := False;
    fKnown[I]  := False;
    fBoxes[I].Reset;
  end;
  fCount := aIndex + 1;
end;

procedure TvgCullTree.Detach(aIndex: Integer);
begin
  if fProxy[aIndex] <> TpvBVHDynamicAABBTree.NULLNODE then
  begin
    fTree.DestroyProxy(fProxy[aIndex]);
    fProxy[aIndex] := TpvBVHDynamicAABBTree.NULLNODE;
    Dec(fProxies);
  end;
  if fAlways[aIndex] then
  begin
    fAlways[aIndex] := False;
    Dec(fAlwaysN);
  end;
  fKnown[aIndex] := False;
end;

procedure TvgCullTree.SetObject(aIndex: Integer; const aBox: TvgAABB; aAlwaysVisible: Boolean);
var
  B : TpvAABB;
begin
  if aIndex < 0 then exit;
  Grow(aIndex);

  //unchanged: nothing to do, so a resync after an edit elsewhere costs a
  //compare per object and touches the tree only for the ones that moved
  if fKnown[aIndex] and
     (fAlways[aIndex] = (aAlwaysVisible or not aBox.Valid)) and
     (fBoxes[aIndex].Valid = aBox.Valid) and
     (not aBox.Valid or
      ((fBoxes[aIndex].Min.x = aBox.Min.x) and (fBoxes[aIndex].Min.y = aBox.Min.y) and
       (fBoxes[aIndex].Min.z = aBox.Min.z) and (fBoxes[aIndex].Max.x = aBox.Max.x) and
       (fBoxes[aIndex].Max.y = aBox.Max.y) and (fBoxes[aIndex].Max.z = aBox.Max.z))) then
    exit;

  Detach(aIndex);

  fKnown[aIndex] := True;
  fBoxes[aIndex] := aBox;

  if aAlwaysVisible or not aBox.Valid then
  begin
    fAlways[aIndex] := True;
    Inc(fAlwaysN);
    exit;
  end;

  B.Min := aBox.Min;
  B.Max := aBox.Max;
  fProxy[aIndex] := fTree.CreateProxy(B, aIndex);
  Inc(fProxies);
end;

procedure TvgCullTree.RemoveObject(aIndex: Integer);
begin
  if (aIndex < 0) or (aIndex >= fCount) then exit;
  Detach(aIndex);
end;

procedure TvgCullTree.Truncate(aCount: Integer);
var
  I : Integer;
begin
  if aCount < 0 then aCount := 0;
  for I := aCount to fCount - 1 do
    Detach(I);
  if aCount < fCount then
    fCount := aCount;
end;

function TvgCullTree.NodeVisible(const aFrustum: TvgFrustrumPlanes; const aBox: TpvAABB): Boolean;
var
  Box : TvgAABB;
begin
  Box.Min   := aBox.Min;
  Box.Max   := aBox.Max;
  Box.Valid := True;
  Result := vgFrustumTestAABB(aFrustum, Box);
end;

procedure TvgCullTree.Finish(var aOut: TArray<Integer>; aN: Integer);
var
  I : Integer;
begin
  //the always list, then ascending order for the caller's draw loop
  if fAlwaysN > 0 then
    for I := 0 to fCount - 1 do
      if fAlways[I] then
      begin
        if aN >= Length(aOut) then SetLength(aOut, aN * 2 + 16);
        aOut[aN] := I;
        Inc(aN);
      end;
  SetLength(aOut, aN);
  if aN > 1 then
    TArray.Sort<Integer>(aOut);
end;

function TvgCullTree.QueryFrustum(const aFrustum: TvgFrustrumPlanes): TArray<Integer>;
var
  N, Top, Node, Index : TpvSizeInt;
  P : TpvBVHDynamicAABBTree.PTreeNode;
  Nodes : TpvBVHDynamicAABBTree.TTreeNodes;
begin
  Nodes := fTree.Nodes;
  // Grow with visible matches instead of the total store size.
  SetLength(Result, 16);
  N := 0;

  if (fProxies > 0) and (fTree.Root <> TpvBVHDynamicAABBTree.NULLNODE) then
  begin
    if Length(fStack) < 64 then SetLength(fStack, 64);
    Top := 0;
    fStack[0] := fTree.Root;
    Inc(Top);
    while Top > 0 do
    begin
      Dec(Top);
      Node := fStack[Top];
      P := @Nodes[Node];
      if P^.Children[0] = TpvBVHDynamicAABBTree.NULLNODE then
      begin
        //a leaf: its own exact box decides
        Index := P^.UserData;
        if vgFrustumTestAABB(aFrustum, fBoxes[Index]) then
        begin
          if N >= Length(Result) then SetLength(Result, N * 2 + 16);
          Result[N] := Index;
          Inc(N);
        end;
      end
      else
      if NodeVisible(aFrustum, P^.AABB) then
      begin
        if Top + 2 > Length(fStack) then SetLength(fStack, Length(fStack) * 2);
        fStack[Top] := P^.Children[0]; Inc(Top);
        fStack[Top] := P^.Children[1]; Inc(Top);
      end;
    end;
  end;

  Finish(Result, N);
end;

function TvgCullTree.QueryRay(const aOrigin, aDirection: TpvVector3): TArray<Integer>;
var
  N, Top, Node, Index : TpvSizeInt;
  P : TpvBVHDynamicAABBTree.PTreeNode;
  Nodes : TpvBVHDynamicAABBTree.TTreeNodes;
begin
  Nodes := fTree.Nodes;
  SetLength(Result, 16);
  N := 0;

  if (fProxies > 0) and (fTree.Root <> TpvBVHDynamicAABBTree.NULLNODE) then
  begin
    if Length(fStack) < 64 then SetLength(fStack, 64);
    Top := 0;
    fStack[0] := fTree.Root;
    Inc(Top);
    while Top > 0 do
    begin
      Dec(Top);
      Node := fStack[Top];
      P := @Nodes[Node];
      if P^.Children[0] = TpvBVHDynamicAABBTree.NULLNODE then
      begin
        Index := P^.UserData;
        if vgRayHitsAABB(aOrigin, aDirection, fBoxes[Index].Min, fBoxes[Index].Max) then
        begin
          if N >= Length(Result) then SetLength(Result, N * 2 + 16);
          Result[N] := Index;
          Inc(N);
        end;
      end
      else
      if vgRayHitsAABB(aOrigin, aDirection, P^.AABB.Min, P^.AABB.Max) then
      begin
        if Top + 2 > Length(fStack) then SetLength(fStack, Length(fStack) * 2);
        fStack[Top] := P^.Children[0]; Inc(Top);
        fStack[Top] := P^.Children[1]; Inc(Top);
      end;
    end;
  end;

  Finish(Result, N);
end;

end.
