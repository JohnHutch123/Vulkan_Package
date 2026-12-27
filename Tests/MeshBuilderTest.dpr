program MeshBuilderTest;

{ Vulkan_MeshBuilder: topology expansion, writing a TvgMeshData into a
  store and reading it back, and walking a scene.  No device needed. }

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.Math,
  PasVulkan.Math, PasVulkan.Math.Double,
  Vulkan_Components, Vulkan_Components_Lookups, Vulkan_Components_DataStore,
  Vulkan_Components_Scene_Renderer, Vulkan_MeshBuilder, Vulkan_MeshUtils;

var
  Failures: Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Writeln('  FAIL ', Name); Inc(Failures); end;
end;

function Near(A, B: Double; Tol: Double = 1e-5): Boolean;
begin
  Result := Abs(A - B) <= Tol;
end;

function SameIndices(const A: TArray<Cardinal>; const B: array of Cardinal): Boolean;
var I: Integer;
begin
  Result := Length(A) = Length(B);
  if Result then
    for I := 0 to High(A) do
      if A[I] <> B[I] then Exit(False);
end;

function Idx(const A: array of Cardinal): TArray<Cardinal>;
var I: Integer;
begin
  SetLength(Result, Length(A));
  for I := 0 to High(A) do Result[I] := A[I];
end;

// A unit square in the XY plane, two triangles.
function Quad: TvgMeshData;
begin
  Result.Clear;
  Result.Topology := TRIANGLE_LIST;
  Result.Positions := [TpvVector3.Create(0, 0, 0), TpvVector3.Create(1, 0, 0),
                       TpvVector3.Create(1, 1, 0), TpvVector3.Create(0, 1, 0)];
  Result.Indices := Idx([0, 1, 2, 0, 2, 3]);
end;

// Two triangles folded 90 degrees along (0,0,0)-(1,0,0), sharing vertices 0
// and 1: z=0 (face +z) and y=0 (face -y).
function Fold: TvgMeshData;
begin
  Result.Clear;
  Result.Topology := TRIANGLE_LIST;
  Result.Positions := [TpvVector3.Create(0, 0, 0), TpvVector3.Create(1, 0, 0),
                       TpvVector3.Create(0, 1, 0), TpvVector3.Create(0, 0, -1)];
  Result.TexCoords := [TpvVector2.Create(0, 0), TpvVector2.Create(1, 0),
                       TpvVector2.Create(0, 1), TpvVector2.Create(0, -1)];
  Result.Indices := Idx([0, 1, 2, 1, 0, 3]);
end;

procedure TestCreaseNormals;
var
  M : TvgMeshData;
  N : TArray<TpvVector3>;
  I : Integer;
  OK : Boolean;
begin
  Writeln('Crease normals');
  M := Fold;
  N := vgCreaseNormals(M.Positions, M.Indices, 40);
  Check('a normal per corner', Length(N) = 6);
  Check('40: triangle 0 faces +z', Near(N[0].z, 1) and Near(N[1].z, 1) and Near(N[2].z, 1));
  Check('40: triangle 1 faces -y', Near(N[3].y, -1) and Near(N[4].y, -1) and Near(N[5].y, -1));
  N := vgCreaseNormals(M.Positions, M.Indices, 100);
  Check('100: the shared corner is smoothed', Near(N[0].y, -Sqrt(0.5)) and Near(N[0].z, Sqrt(0.5)));
  Check('100: an unshared corner keeps its face', Near(N[2].z, 1));

  // A copy of vertex 0 (a UV seam) is the same vertex.
  M.Positions := M.Positions + [TpvVector3.Create(0, 0, 0)];
  M.TexCoords := M.TexCoords + [TpvVector2.Create(5, 5)];
  M.Indices := Idx([0, 1, 2, 1, 4, 3]);
  N := vgCreaseNormals(M.Positions, M.Indices, 100);
  Check('a UV seam does not crease', Near(N[4].y, -Sqrt(0.5)) and Near(N[4].z, Sqrt(0.5)));

  M := Fold;
  Check('vgCreaseMeshNormals on a triangle list', vgCreaseMeshNormals(M, 40));
  Check('shared vertices split: six', M.VertexCount = 6);
  Check('a normal each', Length(M.Normals) = 6);
  Check('texture coordinates follow', Length(M.TexCoords) = 6);
  OK := True;
  for I := 0 to 5 do
    if M.Indices[I] <> Cardinal(I) then OK := False;
  Check('indices renumbered in order', OK);
  Check('vertex 3 is old vertex 1 for triangle 1', Near(M.Positions[3].x, 1) and Near(M.TexCoords[3].x, 1));
  Check('its normal faces -y', Near(M.Normals[3].y, -1));
  M := Fold;
  Check('a smooth enough fold keeps four vertices', vgCreaseMeshNormals(M, 100) and (M.VertexCount = 4));
  M := Fold;
  M.Topology := LINE_LIST;
  Check('lines are left alone', not vgCreaseMeshNormals(M, 40) and (M.VertexCount = 4));
end;

procedure TestTextureTransform;
var
  T  : TvgTextureTransform;
  UV : TpvVector2;
  Mx : TpvMatrix3x3;
begin
  Writeln('Texture transform');
  T := TvgTextureTransform.Identity;
  Check('identity', T.IsIdentity and (T.TexCoord = -1));
  UV := T.Apply(TpvVector2.Create(0.25, 0.75));
  Check('identity leaves UVs', Near(UV.x, 0.25) and Near(UV.y, 0.75));
  // KHR_texture_transform's sample: offset (0.5, 0), rotation 90 degrees, scale (2, 2).
  T.Offset := TpvVector2.Create(0.5, 0);
  T.Scale := TpvVector2.Create(2, 2);
  T.Rotation := Pi / 2;
  Check('not identity', not T.IsIdentity);
  UV := T.Apply(TpvVector2.Create(1, 0));
  // scale -> (2,0); rotate (c s; -s c) with s=1 -> (0,-2); + offset -> (0.5,-2)
  Check('scale, rotate, offset', Near(UV.x, 0.5) and Near(UV.y, -2));
  Mx := T.Matrix;
  Check('matrix agrees (u)', Near(Mx.RawComponents[0][0] * 1 + Mx.RawComponents[1][0] * 0 + Mx.RawComponents[2][0], 0.5));
  Check('matrix agrees (v)', Near(Mx.RawComponents[0][1] * 1 + Mx.RawComponents[1][1] * 0 + Mx.RawComponents[2][1], -2));
end;

procedure TestTopology;
begin
  Writeln('Topology');
  Check('list stays', SameIndices(vgTriangleIndices(TRIANGLE_LIST, Idx([0, 1, 2, 3, 4, 5])),
    [0, 1, 2, 3, 4, 5]));
  Check('list drops a partial triangle', SameIndices(vgTriangleIndices(TRIANGLE_LIST, Idx([0, 1, 2, 3])),
    [0, 1, 2]));
  Check('strip keeps winding', SameIndices(vgTriangleIndices(TRIANGLE_STRIP, Idx([0, 1, 2, 3])),
    [0, 1, 2, 2, 1, 3]));
  Check('fan', SameIndices(vgTriangleIndices(TRIANGLE_FAN, Idx([0, 1, 2, 3])),
    [0, 1, 2, 0, 2, 3]));
  Check('degenerate kept by default', Length(vgTriangleIndices(TRIANGLE_STRIP, Idx([0, 1, 1, 2]))) = 6);
  Check('degenerate dropped on request', SameIndices(
    vgTriangleIndices(TRIANGLE_STRIP, Idx([0, 1, 2, 2, 3, 4]), True), [0, 1, 2, 3, 2, 4]));
  Check('lines are not triangles', Length(vgTriangleIndices(LINE_LIST, Idx([0, 1]))) = 0);
  Check('line strip to segments', SameIndices(vgLineIndices(LINE_STRIP, Idx([0, 1, 2])), [0, 1, 1, 2]));
  Check('line list stays', SameIndices(vgLineIndices(LINE_LIST, Idx([0, 1, 2, 3])), [0, 1, 2, 3]));
end;

procedure TestWriteRead;
var
  Store: TvgObjectStore;
  M, R: TvgMeshData;
  Obj: TvgObject;
  Raised: Boolean;
begin
  Writeln('Write and read');
  Store := TvgObjectStore.Create(nil);
  try
    Obj := vgSetupShadedStore(Store, TRIANGLE_LIST);
    Check('shaded store layout', Store.IsVertexTypeSet(vdtTangent) and (Store.GetIndexType = itUInt32));
    M := Quad;
    vgWriteMesh(Store, Obj.ObjIndex, M, TpvVector4.Create(0.5, 0.25, 1, 1));
    Check('reads back', vgReadMesh(Obj, R));
    Check('4 vertices', R.VertexCount = 4);
    Check('positions', Near(R.Positions[2].x, 1) and Near(R.Positions[2].y, 1));
    Check('indices', SameIndices(R.Indices, [0, 1, 2, 0, 2, 3]));
    Check('missing normals are made', (Length(R.Normals) = 4) and Near(R.Normals[0].z, 1));
    Check('missing colours are the default', (Length(R.Colors) = 4) and Near(R.Colors[3].y, 0.25));
    Check('missing UVs are zero', (Length(R.TexCoords) = 4) and Near(R.TexCoords[1].x, 0));

    M.Colors := [TpvVector4.Create(1, 0, 0, 1), TpvVector4.Create(0, 1, 0, 1),
                 TpvVector4.Create(0, 0, 1, 1), TpvVector4.Create(1, 1, 1, 0.5)];
    M.TexCoords := [TpvVector2.Create(0, 0), TpvVector2.Create(1, 0),
                    TpvVector2.Create(1, 1), TpvVector2.Create(0, 1)];
    vgWriteMesh(Store, Obj.ObjIndex, M, TpvVector4.Create(0, 0, 0, 1));
    vgReadMesh(Obj, R);
    Check('given colours kept', Near(R.Colors[1].y, 1) and Near(R.Colors[3].w, 0.5));
    Check('given UVs kept', Near(R.TexCoords[2].x, 1) and Near(R.TexCoords[2].y, 1));

    M.Indices := Idx([0, 1, 7]);
    Raised := False;
    try vgWriteMesh(Store, Obj.ObjIndex, M, TpvVector4.Create(0, 0, 0, 1));
    except on EvgMeshError do Raised := True; end;
    Check('index out of range raises', Raised);

    M := Quad;
    SetLength(M.Normals, 2);
    Raised := False;
    try vgWriteMesh(Store, Obj.ObjIndex, M, TpvVector4.Create(0, 0, 0, 1));
    except on EvgMeshError do Raised := True; end;
    Check('wrong normal count raises', Raised);
  finally
    Store.Free;
  end;
end;

procedure TestSceneWalk;
var
  Scene: TvgScene;
  Store, Lines: TvgObjectStore;
  Obj, Hidden: TvgObject;
  M: TvgMeshData;
  Count, Verts: Integer;
begin
  Writeln('Scene walk');
  Scene := TvgScene.Create(nil);
  try
    Store := TvgObjectStore.Create(nil);
    Obj := vgSetupShadedStore(Store, TRIANGLE_LIST);
    vgWriteMesh(Store, Obj.ObjIndex, Quad, TpvVector4.Create(1, 1, 1, 1));
    Hidden := Store.AddObject(True);
    vgWriteMesh(Store, Hidden.ObjIndex, Quad, TpvVector4.Create(1, 1, 1, 1));
    Hidden.VisibleON := False;

    Lines := TvgObjectStore.Create(nil);
    Obj := vgSetupShadedStore(Lines, LINE_LIST);
    M.Clear;
    M.Topology := LINE_LIST;
    M.Positions := [TpvVector3.Create(0, 0, 0), TpvVector3.Create(2, 0, 0)];
    vgWriteMesh(Lines, Obj.ObjIndex, M, TpvVector4.Create(1, 1, 1, 1));

    Check('scene accepts the stores', Scene.Load_Begin);
    try
      Scene.AddDataStore(Store);
      Scene.AddDataStore(Lines);
    finally
      Scene.Load_End;
    end;

    Count := 0; Verts := 0;
    vgForEachSceneMesh(Scene,
      procedure(const aItem: TvgSceneMesh)
      begin
        Inc(Count);
        Inc(Verts, Length(aItem.World));
      end);
    Check('hidden object skipped', Count = 2);
    Check('world positions for each vertex', Verts = 6);

    Count := 0;
    vgForEachSceneMesh(Scene,
      procedure(const aItem: TvgSceneMesh)
      begin
        Inc(Count);
      end, vgTriangleTopologies);
    Check('topology filter', Count = 1);

    Count := 0;
    vgForEachSceneMesh(Scene,
      procedure(const aItem: TvgSceneMesh)
      begin
        Inc(Count);
      end, vgAllTopologies, [smoIncludeHidden]);
    Check('hidden included on request', Count = 3);
  finally
    Scene.Free;
  end;
end;

begin
  try
    TestTopology;
    TestCreaseNormals;
    TestTextureTransform;
    TestWriteRead;
    TestSceneWalk;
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
