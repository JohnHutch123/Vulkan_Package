program DataStoreEditTest;

{$APPTYPE CONSOLE}

{ Exercises editing a TvgVulkanDataStore after it has been built: growing an
  object that is not the last one, deleting objects, removing vertices,
  resizing, and compacting.  Nothing here touches Vulkan: every edit happens
  in the store's CPU arrays, so it can be driven without a device.

  The recurring check is that an edit to one object never changes another
  object's data - the store packs every object into shared arrays, so that is
  exactly what goes wrong when a range is grown, shrunk or moved carelessly. }

uses
  System.SysUtils,
  System.Math,
  Vulkan,
  PasVulkan.Math,
  Vulkan_Components_Lookups,
  Vulkan_Components_Camera,
  Vulkan_Components_Descriptors,
  Vulkan_Components_DataStore;

var
  Failures : Integer = 0;

procedure Check(const Name: string; Got, Expect: Boolean);
begin
  if Got = Expect then
    Writeln(Format('  ok   %-44s %s', [Name, BoolToStr(Got, True)]))
  else
  begin
    Writeln(Format('  FAIL %-44s got %s expected %s',
      [Name, BoolToStr(Got, True), BoolToStr(Expect, True)]));
    Inc(Failures);
  end;
end;

procedure CheckInt(const Name: string; Got, Expect: Int64);
begin
  if Got = Expect then
    Writeln(Format('  ok   %-44s %d', [Name, Got]))
  else
  begin
    Writeln(Format('  FAIL %-44s got %d expected %d', [Name, Got, Expect]));
    Inc(Failures);
  end;
end;

procedure CheckVec(const Name: string; const Got, Expect: TpvVector3);
begin
  if (Got.x = Expect.x) and (Got.y = Expect.y) and (Got.z = Expect.z) then
    Writeln(Format('  ok   %-44s (%.1f %.1f %.1f)', [Name, Got.x, Got.y, Got.z]))
  else
  begin
    Writeln(Format('  FAIL %-44s got (%.1f %.1f %.1f) expected (%.1f %.1f %.1f)',
      [Name, Got.x, Got.y, Got.z, Expect.x, Expect.y, Expect.z]));
    Inc(Failures);
  end;
end;

function V(X, Y, Z: Single): TpvVector3;
begin
  Result := TpvVector3.Create(X, Y, Z);
end;

{ A store with position + object ID, indexed, automatic compaction off so
  the waste each edit leaves can be seen.  Tests that want compaction call
  Compact or turn it back on. }
function NewStore(aTopology: TvgPrimitiveTopology): TvgVulkanDataStore;
begin
  Result := TvgVulkanDataStore.Create(nil);
  Result.SetupVertexAttributes([vdtPosition, vdtColor]);
  Result.SetupInstanceAttributes([idtObjID]);
  Result.Topology         := aTopology;
  Result.AutoCompactRatio := 0;
end;

{ Adds an object whose vertex I sits at (Base + I, Base, Base), so every
  vertex of every object is distinguishable. }
function AddObj(DS: TvgVulkanDataStore; aVerts: Integer; aBase: Single;
                aWithInstance: Boolean = False): Integer;
var
  I, L : Integer;
begin
  Result := DS.AddDataObject(aWithInstance);
  for I := 0 to aVerts - 1 do
  begin
    L := DS.AddObjectVertex(Result);
    DS.SetObjectVertexPosition(Result, L, aBase + I, aBase, aBase);
  end;
end;

{ Every vertex of an object built by AddObj is still where AddObj put it. }
procedure CheckObjIntact(DS: TvgVulkanDataStore; const Name: string;
                         aObj, aVerts: Integer; aBase: Single);
var
  I  : Integer;
  OK : Boolean;
  P  : TpvVector3;
begin
  OK := DS.GetObjectVertexCount(aObj) = aVerts;
  if OK then
    for I := 0 to aVerts - 1 do
    begin
      P := DS.GetObjectVertexPosition(aObj, I);
      if (P.x <> aBase + I) or (P.y <> aBase) or (P.z <> aBase) then
        OK := False;
    end;
  Check(Name, OK, True);
end;

// ---------------------------------------------------------------------------
procedure TestGrowBuriedObject;
var
  DS   : TvgVulkanDataStore;
  A, B : Integer;
  L    : Integer;
begin
  Writeln('--- growing an object that is not the last one ---');
  DS := NewStore(POINT_LIST);
  try
    A := AddObj(DS, 3, 0);
    B := AddObj(DS, 2, 100);

    CheckInt('A starts at 0', DS.GetObjectVertexStart(A), 0);
    CheckInt('B starts at 3', DS.GetObjectVertexStart(B), 3);

    // The bug this fixes: A grew in place, over B's first vertex.
    L := DS.AddObjectVertex(A);
    DS.SetObjectVertexPosition(A, L, 3, 0, 0);

    CheckInt('new vertex is A''s local 3', L, 3);
    CheckObjIntact(DS, 'B untouched by A growing', B, 2, 100);
    CheckObjIntact(DS, 'A kept its vertices and grew', A, 4, 0);
    CheckInt('A moved past B', DS.GetObjectVertexStart(A), 5);
    CheckInt('B did not move', DS.GetObjectVertexStart(B), 3);
    CheckInt('A''s old range is waste', DS.VertexWaste, 3);
    CheckInt('array holds waste + live', DS.TotalVertexCount, 3 + 2 + 4);

    // Now A is at the end, so it grows in place: no more waste.
    DS.AddObjectVertex(A);
    CheckInt('tail object grows in place', DS.GetObjectVertexStart(A), 5);
    CheckInt('no new waste from tail growth', DS.VertexWaste, 3);

    // A's bounds survived the move: they are about positions, not places.
    Check('A bounds still valid', DS.GetObjectLocalBounds(A).Valid, True);
    CheckVec('A bounds min', DS.GetObjectLocalBounds(A).Min, V(0, 0, 0));
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestGrowBuriedIndicesAndInstances;
var
  DS       : TvgVulkanDataStore;
  A, B     : Integer;
  ID1, ID2 : Cardinal;
begin
  Writeln('--- growing buried index and instance ranges ---');
  DS := NewStore(LINE_LIST);
  try
    A := AddObj(DS, 3, 0, True);
    DS.AddObjectIndex(A, 0);
    DS.AddObjectIndex(A, 1);
    DS.AddObjectInstance(A);
    DS.SetObjectInstanceObjID(A, 0, 11, 12);

    B := AddObj(DS, 2, 100, True);
    DS.AddObjectIndex(B, 0);
    DS.AddObjectIndex(B, 1);
    DS.AddObjectInstance(B);
    DS.SetObjectInstanceObjID(B, 0, 21, 22);

    // Grow A's index and instance ranges, which B now follows.
    DS.AddObjectIndex(A, 1);
    DS.AddObjectIndex(A, 2);
    DS.AddObjectInstance(A);
    DS.SetObjectInstanceObjID(A, 1, 13, 14);

    CheckInt('B index 0 intact', DS.GetObjectIndex(B, 0), 0);
    CheckInt('B index 1 intact', DS.GetObjectIndex(B, 1), 1);
    DS.GetObjectInstanceObjID(B, 0, ID1, ID2);
    Check('B object ID intact', (ID1 = 21) and (ID2 = 22), True);

    CheckInt('A has 4 indices', DS.GetObjectIndexCount(A), 4);
    CheckInt('A index 0', DS.GetObjectIndex(A, 0), 0);
    CheckInt('A index 1', DS.GetObjectIndex(A, 1), 1);
    CheckInt('A index 2', DS.GetObjectIndex(A, 2), 1);
    CheckInt('A index 3', DS.GetObjectIndex(A, 3), 2);
    DS.GetObjectInstanceObjID(A, 0, ID1, ID2);
    Check('A first object ID moved with it', (ID1 = 11) and (ID2 = 12), True);
    DS.GetObjectInstanceObjID(A, 1, ID1, ID2);
    Check('A second object ID', (ID1 = 13) and (ID2 = 14), True);

    CheckInt('index waste', DS.IndexWaste, 2);
    CheckInt('instance waste', DS.InstanceWaste, 1);
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestResetBuriedObject;
var
  DS   : TvgVulkanDataStore;
  A, B : Integer;
begin
  Writeln('--- ResetObject on an object that is not the last one ---');
  DS := NewStore(POINT_LIST);
  try
    A := AddObj(DS, 3, 0);
    B := AddObj(DS, 2, 100);

    // This used to raise.
    try
      DS.ResetObject(A);
      Check('reset a buried object does not raise', False, False);
    except
      on EVulkanDataStoreException do Check('reset a buried object does not raise', True, False);
    end;
    CheckInt('A is empty', DS.GetObjectVertexCount(A), 0);
    Check('A has no bounds', DS.GetObjectLocalBounds(A).Valid, False);
    CheckObjIntact(DS, 'B untouched by the reset', B, 2, 100);
    CheckInt('A''s old vertices are waste', DS.VertexWaste, 3);

    // Refill it, as a store showing live results does.
    DS.AddObjectVertex(A);
    DS.SetObjectVertexPosition(A, 0, 7, 7, 7);
    CheckVec('A refilled', DS.GetObjectVertexPosition(A, 0), V(7, 7, 7));
    CheckObjIntact(DS, 'B untouched by the refill', B, 2, 100);

    // The tail object still gives its space straight back.
    DS.ResetObject(A);
    CheckInt('tail reset leaves no new waste', DS.VertexWaste, 3);
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestDelete;
var
  DS      : TvgVulkanDataStore;
  A, B, C : Integer;
begin
  Writeln('--- DeleteDataObject ---');
  DS := NewStore(POINT_LIST);
  try
    A := AddObj(DS, 3, 0);
    B := AddObj(DS, 2, 100);
    C := AddObj(DS, 4, 200);

    DS.DeleteDataObject(B);

    Check('B reports deleted', DS.IsObjectDeleted(B), True);
    Check('A does not', DS.IsObjectDeleted(A), False);
    CheckInt('record count keeps the tombstone', DS.ObjectCount, 3);
    CheckInt('live object count', DS.GetLiveObjectCount, 2);
    CheckInt('B has no vertices', DS.GetObjectVertexCount(B), 0);
    CheckInt('B has no vertex range', DS.GetObjectVertexStart(B), -1);
    Check('B has no bounds', DS.GetObjectWorldBounds(B).Valid, False);

    // Indices are stable: A and C are still A and C.
    CheckObjIntact(DS, 'A intact', A, 3, 0);
    CheckObjIntact(DS, 'C intact', C, 4, 200);
    CheckInt('B''s vertices are waste', DS.VertexWaste, 2);

    // A deleted object takes no more edits, and is not deleted twice.
    try
      DS.SetObjectVertexPosition(B, 0, 1, 1, 1);
      Check('write to deleted raises', False, True);
    except
      on EVulkanDataStoreException do Check('write to deleted raises', True, True);
    end;
    try
      DS.AddObjectVertex(B);
      Check('add vertex to deleted raises', False, True);
    except
      on EVulkanDataStoreException do Check('add vertex to deleted raises', True, True);
    end;
    try
      DS.ResetObject(B);
      Check('reset deleted raises', False, True);
    except
      on EVulkanDataStoreException do Check('reset deleted raises', True, True);
    end;
    try
      DS.DeleteDataObject(B);
      Check('delete twice raises', False, True);
    except
      on EVulkanDataStoreException do Check('delete twice raises', True, True);
    end;
    try
      DS.DeleteDataObject(99);
      Check('bad index raises', False, True);
    except
      on EVulkanDataStoreException do Check('bad index raises', True, True);
    end;

    // Deleting the tail object hands its space back instead.
    DS.DeleteDataObject(C);
    CheckInt('tail delete leaves no new waste', DS.VertexWaste, 2);
    CheckInt('array shrank to A + B''s hole', DS.TotalVertexCount, 5);

    // A new object gets a new index; the tombstones are never reused.
    CheckInt('next object index', AddObj(DS, 1, 300), 3);
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestWritesStayInRange;
var
  DS   : TvgVulkanDataStore;
  A, B : Integer;
begin
  Writeln('--- writes cannot reach a neighbouring object ---');
  DS := NewStore(POINT_LIST);
  try
    A := AddObj(DS, 2, 0);
    B := AddObj(DS, 2, 100);

    // Local 2 of A is B's local 0 in the shared array.  These used to write
    // straight into B.
    try
      DS.SetObjectVertexColor(A, 2, 1, 0, 0, 1);
      Check('colour past the end raises', False, True);
    except
      on EVulkanDataStoreException do Check('colour past the end raises', True, True);
    end;
    try
      DS.SetObjectVertexNormal(A, -1, 0, 0, 1);
      Check('negative local index raises', False, True);
    except
      on EVulkanDataStoreException do Check('negative local index raises', True, True);
    end;
    try
      DS.SetObjectInstanceColor(A, 0, 1, 0, 0, 1);
      Check('instance write with no instances raises', False, True);
    except
      on EVulkanDataStoreException do Check('instance write with no instances raises', True, True);
    end;
    CheckObjIntact(DS, 'B intact', B, 2, 100);
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestRemoveVertexIndexed;
var
  DS   : TvgVulkanDataStore;
  A, B : Integer;
begin
  Writeln('--- RemoveObjectVertex, indexed ---');

  // A polyline 0-1-2 as a LINE_LIST: segments (0,1) and (1,2).
  DS := NewStore(LINE_LIST);
  try
    A := AddObj(DS, 3, 0);
    DS.AddObjectIndex(A, 0);  DS.AddObjectIndex(A, 1);
    DS.AddObjectIndex(A, 1);  DS.AddObjectIndex(A, 2);
    B := AddObj(DS, 2, 100);
    DS.AddObjectIndex(B, 0);  DS.AddObjectIndex(B, 1);

    CheckInt('removes one vertex', DS.RemoveObjectVertex(A, 0), 1);
    CheckInt('segment (0,1) dropped', DS.GetObjectIndexCount(A), 2);
    CheckInt('(1,2) renumbered to 0', DS.GetObjectIndex(A, 0), 0);
    CheckInt('(1,2) renumbered to 1', DS.GetObjectIndex(A, 1), 1);
    CheckInt('A has 2 vertices', DS.GetObjectVertexCount(A), 2);
    CheckVec('A vertex 0 was vertex 1', DS.GetObjectVertexPosition(A, 0), V(1, 0, 0));
    CheckVec('A vertex 1 was vertex 2', DS.GetObjectVertexPosition(A, 1), V(2, 0, 0));
    CheckObjIntact(DS, 'B intact', B, 2, 100);
    CheckInt('B index 0 intact', DS.GetObjectIndex(B, 0), 0);
    CheckInt('B index 1 intact', DS.GetObjectIndex(B, 1), 1);

    // The bounds are rescanned, so they shrink with the geometry.
    CheckVec('A bounds shrank', DS.GetObjectLocalBounds(A).Min, V(1, 0, 0));
  finally
    DS.Free;
  end;

  // Removing the shared middle vertex drops both segments.
  DS := NewStore(LINE_LIST);
  try
    A := AddObj(DS, 3, 0);
    DS.AddObjectIndex(A, 0);  DS.AddObjectIndex(A, 1);
    DS.AddObjectIndex(A, 1);  DS.AddObjectIndex(A, 2);
    DS.RemoveObjectVertex(A, 1);
    CheckInt('middle vertex: both segments gone', DS.GetObjectIndexCount(A), 0);
    CheckInt('middle vertex: 2 vertices left', DS.GetObjectVertexCount(A), 2);
  finally
    DS.Free;
  end;

  // A quad as two triangles (0,1,2) (0,2,3): removing 3 drops one.
  DS := NewStore(TRIANGLE_LIST);
  try
    A := AddObj(DS, 4, 0);
    DS.AddObjectTriangle(A, 0, 1, 2);
    DS.AddObjectTriangle(A, 0, 2, 3);
    DS.RemoveObjectVertex(A, 3);
    CheckInt('triangle list: one triangle left', DS.GetObjectIndexCount(A), 3);
    CheckInt('triangle kept 0', DS.GetObjectIndex(A, 0), 0);
    CheckInt('triangle kept 1', DS.GetObjectIndex(A, 1), 1);
    CheckInt('triangle kept 2', DS.GetObjectIndex(A, 2), 2);
  finally
    DS.Free;
  end;

  // A strip 0-1-2: removing 1 just closes the strip up to 0-1.
  DS := NewStore(LINE_STRIP);
  try
    A := AddObj(DS, 3, 0);
    DS.AddObjectIndex(A, 0);  DS.AddObjectIndex(A, 1);  DS.AddObjectIndex(A, 2);
    DS.RemoveObjectVertex(A, 1);
    CheckInt('strip: 2 indices left', DS.GetObjectIndexCount(A), 2);
    CheckInt('strip index 0', DS.GetObjectIndex(A, 0), 0);
    CheckInt('strip index 1 (was 2)', DS.GetObjectIndex(A, 1), 1);
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestRemoveVertexNonIndexed;
var
  DS   : TvgVulkanDataStore;
  A, B : Integer;
begin
  Writeln('--- RemoveObjectVertex, non-indexed ---');

  // Two segments (0,1) (2,3) as plain vertex pairs: removing vertex 3 takes
  // its whole segment, or the pairing of every later segment would shift.
  DS := NewStore(LINE_LIST);
  try
    A := AddObj(DS, 4, 0);
    B := AddObj(DS, 2, 100);
    CheckInt('line list removes the pair', DS.RemoveObjectVertex(A, 3), 2);
    CheckObjIntact(DS, 'A keeps the other segment', A, 2, 0);
    CheckObjIntact(DS, 'B intact', B, 2, 100);
    CheckInt('buried shrink is waste', DS.VertexWaste, 2);

    CheckInt('first segment too', DS.RemoveObjectVertex(A, 0), 2);
    CheckInt('A empty', DS.GetObjectVertexCount(A), 0);
  finally
    DS.Free;
  end;

  DS := NewStore(POINT_LIST);
  try
    A := AddObj(DS, 3, 0);
    CheckInt('point list removes one', DS.RemoveObjectVertex(A, 1), 1);
    CheckVec('point 0 kept', DS.GetObjectVertexPosition(A, 0), V(0, 0, 0));
    CheckVec('point 2 moved down', DS.GetObjectVertexPosition(A, 1), V(2, 0, 0));
    try
      DS.RemoveObjectVertex(A, 2);
      Check('out of range raises', False, True);
    except
      on EVulkanDataStoreException do Check('out of range raises', True, True);
    end;
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestSetCounts;
var
  DS   : TvgVulkanDataStore;
  A, B : Integer;
begin
  Writeln('--- SetObjectVertexCount / SetObjectIndexCount ---');
  DS := NewStore(LINE_LIST);
  try
    A := AddObj(DS, 4, 0);
    B := AddObj(DS, 2, 100);

    DS.SetObjectVertexCount(A, 2);
    CheckObjIntact(DS, 'A truncated to 2', A, 2, 0);
    CheckObjIntact(DS, 'B intact after shrink', B, 2, 100);
    CheckVec('A bounds rescanned', DS.GetObjectLocalBounds(A).Max, V(1, 0, 0));

    DS.SetObjectVertexCount(A, 5);
    CheckInt('A grown to 5', DS.GetObjectVertexCount(A), 5);
    CheckVec('kept vertex survives the move', DS.GetObjectVertexPosition(A, 1), V(1, 0, 0));
    CheckVec('new vertex is zeroed', DS.GetObjectVertexPosition(A, 4), V(0, 0, 0));
    CheckObjIntact(DS, 'B intact after grow', B, 2, 100);

    // An object with no range yet gets one.
    DS.SetObjectIndexCount(B, 2);
    CheckInt('B now has 2 indices', DS.GetObjectIndexCount(B), 2);
    DS.SetObjectIndex(B, 1, 1);
    CheckInt('B index written', DS.GetObjectIndex(B, 1), 1);

    try
      DS.SetObjectVertexCount(A, -1);
      Check('negative count raises', False, True);
    except
      on EVulkanDataStoreException do Check('negative count raises', True, True);
    end;
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestCompact;
var
  DS            : TvgVulkanDataStore;
  A, B, C, D, E : Integer;
  ID1, ID2      : Cardinal;
  L             : Integer;
begin
  Writeln('--- Compact ---');
  DS := NewStore(LINE_LIST);
  try
    A := AddObj(DS, 3, 0, True);
    DS.AddObjectIndex(A, 0);  DS.AddObjectIndex(A, 2);
    DS.AddObjectInstance(A);
    DS.SetObjectInstanceObjID(A, 0, 1, 2);

    B := AddObj(DS, 2, 100);
    C := AddObj(DS, 4, 200, True);
    DS.AddObjectIndex(C, 3);  DS.AddObjectIndex(C, 1);
    DS.AddObjectInstance(C);
    DS.SetObjectInstanceObjID(C, 0, 5, 6);
    D := AddObj(DS, 1, 300);

    // Make every kind of waste: a delete, a relocation, a buried shrink.
    DS.DeleteDataObject(B);
    L := DS.AddObjectVertex(A);
    DS.SetObjectVertexPosition(A, L, 3, 0, 0);
    DS.AddObjectIndex(A, 3);
    DS.AddObjectInstance(A);
    DS.SetObjectInstanceObjID(A, 1, 3, 4);
    DS.SetObjectVertexCount(C, 3);

    Check('there is waste to reclaim', DS.VertexWaste > 0, True);

    DS.Compact;

    CheckInt('no vertex waste', DS.VertexWaste, 0);
    CheckInt('no index waste', DS.IndexWaste, 0);
    CheckInt('no instance waste', DS.InstanceWaste, 0);
    CheckInt('vertices packed', DS.TotalVertexCount, 4 + 3 + 1);
    CheckInt('indices packed', DS.TotalIndexCount, 3 + 2);
    CheckInt('instances packed', DS.TotalInstanceCount, 2 + 1);

    // Same objects, same indices, same contents.
    CheckObjIntact(DS, 'A intact', A, 4, 0);
    CheckObjIntact(DS, 'C intact', C, 3, 200);
    CheckObjIntact(DS, 'D intact', D, 1, 300);
    Check('B still deleted', DS.IsObjectDeleted(B), True);
    CheckInt('A index 2', DS.GetObjectIndex(A, 2), 3);
    CheckInt('C index 0', DS.GetObjectIndex(C, 0), 3);
    DS.GetObjectInstanceObjID(A, 1, ID1, ID2);
    Check('A object ID 2', (ID1 = 3) and (ID2 = 4), True);
    DS.GetObjectInstanceObjID(C, 0, ID1, ID2);
    Check('C object ID', (ID1 = 5) and (ID2 = 6), True);

    // Ranges are contiguous in object order.
    CheckInt('A packed first', DS.GetObjectVertexStart(A), 0);
    CheckInt('C follows A', DS.GetObjectVertexStart(C), 4);
    CheckInt('D follows C', DS.GetObjectVertexStart(D), 7);

    // And the store keeps working afterwards.
    E := AddObj(DS, 2, 400);
    CheckObjIntact(DS, 'object added after compact', E, 2, 400);
    DS.AddObjectVertex(C);
    CheckObjIntact(DS, 'D intact when C grows again', D, 1, 300);
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestAutoCompact;
var
  DS   : TvgVulkanDataStore;
  A, B : Integer;
begin
  Writeln('--- automatic compaction ---');
  DS := NewStore(POINT_LIST);
  try
    DS.AutoCompactRatio    := 0.25;
    DS.AutoCompactMinWaste := 1;

    A := AddObj(DS, 3, 0);
    B := AddObj(DS, 3, 100);
    DS.DeleteDataObject(A);             // 3 of 6 wasted: over 25%

    CheckInt('compacted on delete', DS.VertexWaste, 0);
    CheckInt('only B remains', DS.TotalVertexCount, 3);
    CheckObjIntact(DS, 'B intact', B, 3, 100);
    CheckInt('B moved down', DS.GetObjectVertexStart(B), 0);

    // Growing a buried object leaves waste too, and compacts the same way.
    A := AddObj(DS, 3, 0);
    AddObj(DS, 1, 500);
    DS.AddObjectVertex(A);              // A relocates: 3 of 8 wasted
    CheckInt('compacted on relocation', DS.VertexWaste, 0);
    CheckObjIntact(DS, 'B intact after relocation', B, 3, 100);
    CheckInt('A grew', DS.GetObjectVertexCount(A), 4);

    // Below the minimum, nothing happens.
    DS.AutoCompactMinWaste := 1024;
    A := AddObj(DS, 3, 0);
    DS.DeleteDataObject(B);
    CheckInt('small waste left alone', DS.VertexWaste, 3);
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestClearAllThenReuse;
var
  DS : TvgVulkanDataStore;
  A  : Integer;
begin
  Writeln('--- ClearAll then reuse ---');
  DS := NewStore(POINT_LIST);
  try
    AddObj(DS, 20, 0);
    DS.ClearAll(False);
    CheckInt('empty after ClearAll', DS.TotalVertexCount, 0);

    // ClearAll emptied the arrays but kept their old capacity, so this used
    // to write past the end of an empty array.
    A := AddObj(DS, 3, 50);
    CheckObjIntact(DS, 'refilled after ClearAll', A, 3, 50);
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
procedure TestGPUCapacityWithoutDevice;
var
  DS : TvgVulkanDataStore;
  A  : Integer;
begin
  Writeln('--- GPU capacity with no GPU buffers ---');
  // Growing the store checks its GPU buffers after every add.  With none
  // made yet there is nothing to outgrow: the first upload sizes them.  The
  // check must be a quiet no-op then - it is what every load goes through.
  DS := NewStore(POINT_LIST);
  try
    A := AddObj(DS, 40, 0);
    Check('no buffers: never too small', DS.GPUBuffersTooSmall, False);
    DS.EnsureGPUCapacity;
    Check('no buffers made by EnsureGPUCapacity', DS.BuffersCreated, False);
    CheckObjIntact(DS, 'data untouched', A, 40, 0);
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
{ SetObjectHidden: the draw skips the object (ShouldSkipObject, the loop's
  own decision) while its data stays, and the flag survives every edit that
  rewrites the object's record - growing past a neighbour (relocation),
  ResetObject, SetObjectData, RemoveObjectVertex, SetObjectVertexCount and
  Compact. }
procedure TestHidden;
var
  DS      : TvgVulkanDataStore;
  A, B, C : Integer;
  L       : Integer;
begin
  Writeln('--- SetObjectHidden ---');
  DS := NewStore(POINT_LIST);
  try
    A := AddObj(DS, 3, 0);
    B := AddObj(DS, 2, 100);

    Check('new object is shown', DS.IsObjectHidden(A), False);
    Check('shown object is drawn', DS.ShouldSkipObject(A), False);

    DS.SetObjectHidden(A, True);
    Check('A reports hidden', DS.IsObjectHidden(A), True);
    Check('hidden object is skipped', DS.ShouldSkipObject(A), True);
    CheckObjIntact(DS, 'hidden A keeps its data', A, 3, 0);
    Check('hidden A keeps its bounds', DS.GetObjectWorldBounds(A).Valid, True);
    Check('B still shown', DS.IsObjectHidden(B), False);
    Check('B still drawn', DS.ShouldSkipObject(B), False);

    // Setting it again changes nothing.
    DS.SetObjectHidden(A, True);
    Check('hide twice: still hidden', DS.IsObjectHidden(A), True);

    // Grow A past B: it is relocated to the end of the arrays.
    L := DS.AddObjectVertex(A);
    DS.SetObjectVertexPosition(A, L, 3, 0, 0);
    CheckObjIntact(DS, 'A grown while hidden', A, 4, 0);
    Check('hidden after relocation', DS.IsObjectHidden(A), True);
    CheckObjIntact(DS, 'B untouched', B, 2, 100);

    DS.RemoveObjectVertex(A, 3);
    Check('hidden after RemoveObjectVertex', DS.IsObjectHidden(A), True);

    DS.SetObjectVertexCount(A, 2);
    Check('hidden after SetObjectVertexCount', DS.IsObjectHidden(A), True);

    DS.SetObjectData(A, DS.GetObjectData(B));
    CheckObjIntact(DS, 'A takes B''s data', A, 2, 100);
    Check('hidden after SetObjectData', DS.IsObjectHidden(A), True);

    DS.ResetObject(A);
    Check('hidden after ResetObject', DS.IsObjectHidden(A), True);
    L := DS.AddObjectVertex(A);
    DS.SetObjectVertexPosition(A, L, 0, 0, 0);
    Check('hidden after refill', DS.IsObjectHidden(A), True);
    Check('refilled hidden object is skipped', DS.ShouldSkipObject(A), True);

    C := AddObj(DS, 2, 200);
    DS.DeleteDataObject(B);
    DS.Compact;
    Check('hidden after Compact', DS.IsObjectHidden(A), True);
    Check('C shown after Compact', DS.IsObjectHidden(C), False);
    CheckObjIntact(DS, 'C intact after Compact', C, 2, 200);

    DS.SetObjectHidden(A, False);
    Check('A shown again', DS.IsObjectHidden(A), False);
    Check('shown again: drawn', DS.ShouldSkipObject(A), False);

    // The other reasons the loop skips an object.
    Check('deleted object is skipped', DS.ShouldSkipObject(B), True);
    DS.ResetObject(C);
    Check('empty object is skipped', DS.ShouldSkipObject(C), True);

    try
      DS.SetObjectHidden(B, True);
      Check('hiding a deleted object raises', False, True);
    except
      on EVulkanDataStoreException do Check('hiding a deleted object raises', True, True);
    end;
    try
      DS.ShouldSkipObject(99);
      Check('bad index raises', False, True);
    except
      on EVulkanDataStoreException do Check('bad index raises', True, True);
    end;
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
{ SetObjectColorOverride: the packed RGBA8 VulkanDraw pushes, 8 bits a
  channel, alpha 0 for none; kept through every edit that rewrites the
  record, as Hidden is. }
procedure TestColorOverride;

  function Near(const A, B: TpvVector4): Boolean;
  begin
    Result := (Abs(A.x - B.x) < 0.003) and (Abs(A.y - B.y) < 0.003) and
              (Abs(A.z - B.z) < 0.003) and (Abs(A.w - B.w) < 0.003);
  end;

var
  DS   : TvgVulkanDataStore;
  A, B : Integer;
  L    : Integer;
  C    : TpvVector4;
begin
  Writeln('--- SetObjectColorOverride ---');

  // The packing the shader reads with unpackUnorm4x8: red in the low byte.
  CheckInt('pack red',   TvgPushConstant_ObjectColor.Pack(TpvVector4.Create(1, 0, 0, 1)), $FF0000FF);
  CheckInt('pack blue',  TvgPushConstant_ObjectColor.Pack(TpvVector4.Create(0, 0, 1, 1)), $FFFF0000);
  CheckInt('pack half grey', TvgPushConstant_ObjectColor.Pack(TpvVector4.Create(0.5, 0.5, 0.5, 1)), $FF808080);
  CheckInt('alpha 0 packs to none', TvgPushConstant_ObjectColor.Pack(TpvVector4.Create(1, 1, 1, 0)), 0);
  CheckInt('alpha rounding to 0 is none', TvgPushConstant_ObjectColor.Pack(TpvVector4.Create(1, 1, 1, 0.001)), 0);
  CheckInt('channels clamped', TvgPushConstant_ObjectColor.Pack(TpvVector4.Create(2, -1, 0, 5)), $FF0000FF);
  Check('unpack round trip',
    Near(TvgPushConstant_ObjectColor.Unpack(TvgPushConstant_ObjectColor.Pack(
      TpvVector4.Create(0.2, 0.4, 0.6, 0.8))), TpvVector4.Create(0.2, 0.4, 0.6, 0.8)), True);

  DS := NewStore(POINT_LIST);
  try
    A := AddObj(DS, 3, 0);
    B := AddObj(DS, 2, 100);

    Check('new object has no override', DS.GetObjectColorOverride(A, C), False);
    CheckInt('...and pushes 0', DS.GetObjectColorOverridePacked(A), 0);

    DS.SetObjectColorOverride(A, TpvVector4.Create(1, 0, 0, 1));
    Check('override set', DS.GetObjectColorOverride(A, C), True);
    Check('...red', Near(C, TpvVector4.Create(1, 0, 0, 1)), True);
    CheckInt('pushes the packed value', DS.GetObjectColorOverridePacked(A), $FF0000FF);
    CheckObjIntact(DS, 'A''s data untouched', A, 3, 0);
    CheckInt('B has none', DS.GetObjectColorOverridePacked(B), 0);
    Check('an override does not skip the draw', DS.ShouldSkipObject(A), False);

    // Kept through the edits that rewrite the record.
    L := DS.AddObjectVertex(A);
    DS.SetObjectVertexPosition(A, L, 3, 0, 0);
    CheckInt('kept after relocation', DS.GetObjectColorOverridePacked(A), $FF0000FF);
    DS.RemoveObjectVertex(A, 3);
    DS.SetObjectData(A, DS.GetObjectData(B));
    CheckInt('kept after SetObjectData', DS.GetObjectColorOverridePacked(A), $FF0000FF);
    DS.ResetObject(A);
    CheckInt('kept after ResetObject', DS.GetObjectColorOverridePacked(A), $FF0000FF);
    AddObj(DS, 1, 300);
    DS.DeleteDataObject(B);
    DS.Compact;
    CheckInt('kept after Compact', DS.GetObjectColorOverridePacked(A), $FF0000FF);

    DS.SetObjectColorOverride(A, TpvVector4.Create(0, 1, 0, 0));
    Check('alpha 0 clears it', DS.GetObjectColorOverride(A, C), False);
    DS.SetObjectColorOverride(A, TpvVector4.Create(0, 1, 0, 1));
    DS.ClearObjectColorOverride(A);
    CheckInt('ClearObjectColorOverride', DS.GetObjectColorOverridePacked(A), 0);

    try
      DS.SetObjectColorOverride(B, TpvVector4.Create(1, 1, 1, 1));
      Check('override on a deleted object raises', False, True);
    except
      on EVulkanDataStoreException do Check('override on a deleted object raises', True, True);
    end;
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
{ A second UV set (vdtTexCoord1): its own vec2 after the other attributes,
  last in the vertex, written by both setters and read back. }
procedure TestSecondTexCoord;
var
  DS     : TvgVulkanDataStore;
  O, L   : Integer;
  UV1    : TArray<Single>;
  Attrs  : TArray<TVkVertexInputAttributeDescription>;
  I      : Integer;
  Found  : Boolean;
begin
  Writeln('--- second UV set ---');
  DS := TvgVulkanDataStore.Create(nil);
  try
    DS.SetupVertexAttributes([vdtPosition, vdtColor, vdtNormal, vdtTexCoord, vdtTexCoord1]);
    DS.SetupInstanceAttributes([idtObjID]);
    Check('store has vdtTexCoord1', DS.IsVertexTypeSet(vdtTexCoord1), True);
    // 12 + 16 + 12 + 8 + 8 bytes, before any alignment padding.
    Check('stride holds both UV sets', DS.GetStride(0) >= 56, True);

    Attrs := DS.GetAttributeDescriptions;
    Found := False;
    for I := 0 to High(Attrs) do
      if (Attrs[I].location = 4) and (Attrs[I].format = VK_FORMAT_R32G32_SFLOAT) and
         (Attrs[I].offset = 48) then Found := True;
    Check('TEXCOORD_1 at location 4, offset 48, vec2', Found, True);

    O := DS.AddDataObject(True);
    L := DS.AddObjectVertex(O);
    DS.SetObjectVertexTexCoord(O, L, 0.1, 0.2);
    DS.SetObjectVertexTexCoord1(O, L, 0.7, 0.8);
    DS.AddObjectVertex(O);
    DS.SetObjectVertexTexCoords1(O, 1, [0.3, 0.4]);
    UV1 := DS.GetObjectVertexAttribute(O, vdtTexCoord1);
    CheckInt('two UV1 pairs read back', Length(UV1), 4);
    if Length(UV1) = 4 then
    begin
      Check('UV1 vertex 0', SameValue(UV1[0], 0.7, 1e-6) and SameValue(UV1[1], 0.8, 1e-6), True);
      Check('UV1 vertex 1 (bulk)', SameValue(UV1[2], 0.3, 1e-6) and SameValue(UV1[3], 0.4, 1e-6), True);
    end;
    UV1 := DS.GetObjectVertexAttribute(O, vdtTexCoord);
    Check('first UV set untouched', (Length(UV1) = 4) and SameValue(UV1[0], 0.1, 1e-6), True);
  finally
    DS.Free;
  end;
  Writeln;
end;

procedure TestBulkSetters;
var
  DS    : TvgVulkanDataStore;
  A, B  : Integer;
  Stamp : Cardinal;
  Box   : TvgAABB;
begin
  Writeln('--- bulk vertex setters ---');
  DS := NewStore(POINT_LIST);
  try
    A := AddObj(DS, 2, 0);
    B := AddObj(DS, 3, 100);

    Stamp := DS.ChangeStamp;
    DS.SetObjectVertexPositions(B, 1, [7, 8, 9, 10, 11, 12]);
    Check('bulk write changes the stamp', DS.ChangeStamp <> Stamp, True);
    CheckVec('B vertex 0 untouched', DS.GetObjectVertexPosition(B, 0), V(100, 100, 100));
    CheckVec('B vertex 1 written', DS.GetObjectVertexPosition(B, 1), V(7, 8, 9));
    CheckVec('B vertex 2 written', DS.GetObjectVertexPosition(B, 2), V(10, 11, 12));
    CheckObjIntact(DS, 'A intact after bulk write', A, 2, 0);

    Box := DS.GetObjectLocalBounds(B);
    Check('bounds grew to the new points', (Box.Min.x = 7) and (Box.Max.z = 100), True);

    try
      DS.SetObjectVertexPositions(A, 1, [1, 2, 3, 4, 5, 6]);
      Check('bulk write past the end raises', False, True);
    except
      on EVulkanDataStoreException do Check('bulk write past the end raises', True, True);
    end;
    CheckVec('B vertex 0 still untouched', DS.GetObjectVertexPosition(B, 0), V(100, 100, 100));

    try
      DS.SetObjectVertexColors(B, 0, [1, 0, 0]);
      Check('partial vertex raises', False, True);
    except
      on EVulkanDataStoreException do Check('partial vertex raises', True, True);
    end;

    DS.SetObjectVertexColors(B, 0, [1, 0, 0, 1, 0, 1, 0, 1]);
    Check('colours write', True, True);

    Stamp := DS.ChangeStamp;
    DS.SetObjectVertexPositions(B, 0, []);
    Check('empty write does nothing', DS.ChangeStamp = Stamp, True);
  finally
    DS.Free;
  end;
end;

// ---------------------------------------------------------------------------
begin
  try
    TestGrowBuriedObject;
    TestGrowBuriedIndicesAndInstances;
    TestResetBuriedObject;
    TestDelete;
    TestWritesStayInRange;
    TestRemoveVertexIndexed;
    TestRemoveVertexNonIndexed;
    TestSetCounts;
    TestCompact;
    TestAutoCompact;
    TestClearAllThenReuse;
    TestGPUCapacityWithoutDevice;
    TestHidden;
    TestColorOverride;
    TestBulkSetters;
    TestSecondTexCoord;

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
