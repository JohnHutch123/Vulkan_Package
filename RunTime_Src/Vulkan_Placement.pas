(******************************************************************************
 *                                 DVVulkan                                   *
 ******************************************************************************
 *                                zlib license                                *
 *============================================================================*
 *                                                                            *
 * Copyright (C) 2021 Datavis (www.datavis.com.au) johnh@datavis.com.au       *
 *                                                                            *
 * This software is provided 'as-is', without any express or implied          *
 * warranty. In no event will the authors be held liable for any damages      *
 * arising from the use of this software.                                     *
 *                                                                            *
 * Permission is granted to anyone to use this software for any purpose,      *
 * including commercial applications, and to alter it and redistribute it     *
 * freely, subject to the following restrictions:                             *
 *                                                                            *
 * 1. The origin of this software must not be misrepresented; you must not    *
 *    claim that you wrote the original software. If you use this software    *
 *    in a product, an acknowledgement in the product documentation would be  *
 *    appreciated but is not required.                                        *
 * 2. Altered source versions must be plainly marked as such, and must not be *
 *    misrepresented as being the original software.                          *
 * 3. This notice may not be removed or altered from any source distribution. *
 *                                                                            *
 ******************************************************************************)

unit Vulkan_Placement;

{------------------------------------------------------------------------------
  Placing loaded geometry: the maths and the rest geometry that the scene's
  object sets (TvgObjectSet) and anything else that moves objects by
  rewriting their vertices share.

  Matrices are TpvMatrix4x4D in PasVulkan's row-vector convention, as
  MulHomogen applies them: p' = p x M, translation in RawComponents[3, 0..2],
  and A x B applies A first.

  TvgObjectRest keeps one object's geometry as it was before it was placed
  ("rest"), so placing it again starts from the original and never drifts:
  rest x World, made relative to the scene's WorldOrigin, is what is written
  into the object's vertices.  Positions are kept as float32 offsets from
  the rest geometry's own centre (double), which holds them as precisely as
  the float32 vertex data they came from, at 12 bytes a vertex.  An object
  drawn through instance matrices is placed through those instead: a few
  matrices rather than every vertex, and the shared vertices stay as they
  are.

  No VCL, no scene: works on a TvgVulkanDataStore and an object index.
------------------------------------------------------------------------------}

interface

uses
  System.SysUtils,
  System.Math,
  Vulkan,
  PasVulkan.Math,
  PasVulkan.Math.Double,
  Vulkan_Components_DataStore,
  Vulkan_WorldAxes;

type
  // A 3x3 in column-vector form, [row, column]: v' = M v.
  TvgMat3 = array[0..2, 0..2] of Double;

  // Which point of a model a placement puts at its position.
  TvgPivotMode = (
    pmOrigin,       // the model's own (0,0,0), as its file has it
    pmBaseCentre,   // the middle of the bottom of its bounds, along vgWorldUp
    pmCentre        // the middle of its bounds
  );

function vgMat3Identity: TvgMat3;
// A turn of aRadians about aAxis (any length but zero).
function vgMat3Rotation(const aAxis: TpvVector3D; aRadians: Double): TvgMat3;
function vgMat3Mul(const A, B: TvgMat3): TvgMat3;
function vgMat3Apply(const M: TvgMat3; const V: TpvVector3D): TpvVector3D;
// The shortest turn taking unit aFrom onto unit aTo.
function vgMat3FromTo(const aFrom, aTo: TpvVector3D): TvgMat3;
// x' = aLinear x + aTranslation, as a row-vector TpvMatrix4x4D.
function vgMatrixFromMat3(const aLinear: TvgMat3; const aTranslation: TpvVector3D): TpvMatrix4x4D;

function vgIdentityD: TpvMatrix4x4D;
// Every component the same, bit for bit.
function vgMatrixSame(const A, B: TpvMatrix4x4D): Boolean;
function vgMatrixIsIdentity(const A: TpvMatrix4x4D): Boolean;

{ The matrix placing a model: scaled by aScale (per axis), turned
  aRotationDegrees.x about the world X axis, then .y about Y, then .z about
  Z, with aPivot (model coordinates) landing on aPosition (world). }
function vgPlacementMatrixD(const aPivot, aPosition, aRotationDegrees,
  aScale: TpvVector3D): TpvMatrix4x4D;

{ aMode's point of the box aMin..aMax (model coordinates). }
function vgPivotPoint(aMode: TvgPivotMode; const aMin, aMax: TpvVector3D): TpvVector3D;

{ A box's eight corners through aMatrix, grown into aMin/aMax (aValid False:
  they start from the first corner). }
procedure vgGrowBoxThrough(const aBoxMin, aBoxMax: TpvVector3D; const aMatrix: TpvMatrix4x4D;
  var aMin, aMax: TpvVector3D; var aValid: Boolean);

type
  { Where a store keeps what placing rewrites: byte offsets in a vertex, -1
    for what the store does not have.  Read from the store's public
    attribute descriptions, which list the vertex attributes in
    TvgVertexDataType order. }
  TvgVertexLayout = record
    Stride    : Integer;
    Position  : Integer;
    Normal    : Integer;
    Tangent   : Integer;
    BiTangent : Integer;
    Color     : Integer;     // vec4
    TexCoord  : Integer;     // vec2
    // Per-instance data: its stride and the instance matrix's offset (-1
    // for none).  The matrix is 16 Singles laid out as TpvMatrix4x4, which
    // the shader applies as inInstanceMatrix * vec4(position, 1) - the
    // same as MulHomogen here.
    InstanceStride : Integer;
    InstanceMatrix : Integer;
    class function OfStore(aStore: TvgVulkanDataStore): TvgVertexLayout; static;
  end;

  { One object's rest geometry - see the unit note.  Main thread. }
  TvgObjectRest = class
  private
    fCentre    : TpvVector3D;          // positions are offsets from it
    fPos       : TArray<TpvVector3>;
    fNrm       : TArray<TpvVector3>;
    fTan       : TArray<TpvVector3>;
    fBit       : TArray<TpvVector3>;
    fInstanced : Boolean;
    fInst      : TArray<TpvMatrix4x4D>;
    fVertMin,                          // instanced: the shared vertices' box,
    fVertMax   : TpvVector3D;          //   as stored (local to the instance)
    fHasVertBox: Boolean;
    // Taken through a placement (an object edited after it was placed):
    // the data it was taken from, and where, so baking there again gives
    // those very bytes back rather than a float32 round trip of them.  An
    // undo history compares an object's data with what it recorded.
    fHasSource   : Boolean;
    fSource      : TBytes;             // its vertices, or instances
    fSourceAt    : TpvMatrix4x4D;
    fSourceOrigin: TpvVector3D;
    function  GetCount: Integer;
  public
    { Takes the object's current data as rest geometry: its vertices (or
      instance matrices) are where aPlaced put them, so rest is them
      through the inverse of aPlaced.  aOrigin is the scene's WorldOrigin.
      With aPlaced not the identity, baking with aPlaced again (same
      origin) gives back exactly the data taken. }
    procedure Capture(aStore: TvgVulkanDataStore; aObjIndex: Integer;
                      const aOrigin: TpvVector3D; const aPlaced: TpvMatrix4x4D);

    { True if the rest geometry still fits the object: the same number of
      vertices, or of instances. }
    function  Fits(aStore: TvgVulkanDataStore; aObjIndex: Integer): Boolean;

    { The object's data with rest x aWorld written over its positions,
      normals, tangents and bitangents - or its instance matrices.  False,
      aData undefined, when the rest geometry does not fit. }
    function  Bake(aStore: TvgVulkanDataStore; aObjIndex: Integer;
                   const aOrigin: TpvVector3D; const aWorld: TpvMatrix4x4D;
                   out aData: TvgObjectData): Boolean;

    { True if baking with aWorld would leave the object's data exactly as it
      is, byte for byte: nothing has edited it since it was placed there. }
    function  Matches(aStore: TvgVulkanDataStore; aObjIndex: Integer;
                      const aOrigin: TpvVector3D; const aWorld: TpvMatrix4x4D): Boolean;

    { Grows aMin/aMax (model coordinates, double) by the rest geometry.
      Nothing for none. }
    procedure GrowBounds(var aMin, aMax: TpvVector3D; var aValid: Boolean);

    property Instanced : Boolean read fInstanced;
    // Vertices kept, or instances for an instanced object.
    property Count     : Integer read GetCount;
  end;

implementation

{ 3x3 }

function vgMat3Identity: TvgMat3;
var R, C: Integer;
begin
  for R := 0 to 2 do for C := 0 to 2 do Result[R, C] := Ord(R = C);
end;

function vgMat3Rotation(const aAxis: TpvVector3D; aRadians: Double): TvgMat3;
var A: TpvVector3D; C, S, T: Double;
begin
  A := aAxis.Normalize;
  C := Cos(aRadians); S := Sin(aRadians); T := 1 - C;
  Result[0, 0] := C + A.x * A.x * T;       Result[0, 1] := A.x * A.y * T - A.z * S; Result[0, 2] := A.x * A.z * T + A.y * S;
  Result[1, 0] := A.y * A.x * T + A.z * S; Result[1, 1] := C + A.y * A.y * T;       Result[1, 2] := A.y * A.z * T - A.x * S;
  Result[2, 0] := A.z * A.x * T - A.y * S; Result[2, 1] := A.z * A.y * T + A.x * S; Result[2, 2] := C + A.z * A.z * T;
end;

function vgMat3Mul(const A, B: TvgMat3): TvgMat3;
var R, C: Integer;
begin
  for R := 0 to 2 do
    for C := 0 to 2 do
      Result[R, C] := A[R, 0] * B[0, C] + A[R, 1] * B[1, C] + A[R, 2] * B[2, C];
end;

function vgMat3Apply(const M: TvgMat3; const V: TpvVector3D): TpvVector3D;
begin
  Result.x := M[0, 0] * V.x + M[0, 1] * V.y + M[0, 2] * V.z;
  Result.y := M[1, 0] * V.x + M[1, 1] * V.y + M[1, 2] * V.z;
  Result.z := M[2, 0] * V.x + M[2, 1] * V.y + M[2, 2] * V.z;
end;

function vgMat3FromTo(const aFrom, aTo: TpvVector3D): TvgMat3;
var Axis: TpvVector3D; Sin_, Cos_: Double;
begin
  Axis := aFrom.Cross(aTo);
  Sin_ := Axis.Length; Cos_ := aFrom.Dot(aTo);
  if Sin_ < 1E-9 then
  begin
    if Cos_ > 0 then Exit(vgMat3Identity);
    // Opposite: half a turn about anything perpendicular.
    Exit(vgMat3Rotation(aFrom.Perpendicular, Pi));
  end;
  Result := vgMat3Rotation(Axis, ArcTan2(Sin_, Cos_));
end;

function vgMatrixFromMat3(const aLinear: TvgMat3; const aTranslation: TpvVector3D): TpvMatrix4x4D;
var R, C: Integer;
begin
  for R := 0 to 3 do
    for C := 0 to 3 do
      Result.RawComponents[R, C] := 0;
  // Row vectors: the transpose of the column form.
  for C := 0 to 2 do
    for R := 0 to 2 do
      Result.RawComponents[C, R] := aLinear[R, C];
  Result.RawComponents[3, 0] := aTranslation.x;
  Result.RawComponents[3, 1] := aTranslation.y;
  Result.RawComponents[3, 2] := aTranslation.z;
  Result.RawComponents[3, 3] := 1;
end;

{ 4x4 }

function vgIdentityD: TpvMatrix4x4D;
begin
  Result := vgMatrixFromMat3(vgMat3Identity, TpvVector3D.Create(0, 0, 0));
end;

function vgMatrixSame(const A, B: TpvMatrix4x4D): Boolean;
var I, J: Integer;
begin
  for I := 0 to 3 do
    for J := 0 to 3 do
      if A.RawComponents[I, J] <> B.RawComponents[I, J] then
        Exit(False);
  Result := True;
end;

function vgMatrixIsIdentity(const A: TpvMatrix4x4D): Boolean;
begin
  Result := vgMatrixSame(A, vgIdentityD);
end;

function vgPlacementMatrixD(const aPivot, aPosition, aRotationDegrees,
  aScale: TpvVector3D): TpvMatrix4x4D;
var
  L, S : TvgMat3;
begin
  S := vgMat3Identity;
  S[0, 0] := aScale.x;
  S[1, 1] := aScale.y;
  S[2, 2] := aScale.z;
  // Column form, so the first applied is on the right: scale, X, Y, Z.
  L := vgMat3Mul(vgMat3Rotation(TpvVector3D.Create(1, 0, 0), DegToRad(aRotationDegrees.x)), S);
  L := vgMat3Mul(vgMat3Rotation(TpvVector3D.Create(0, 1, 0), DegToRad(aRotationDegrees.y)), L);
  L := vgMat3Mul(vgMat3Rotation(TpvVector3D.Create(0, 0, 1), DegToRad(aRotationDegrees.z)), L);
  // x' = L (x - pivot) + position
  Result := vgMatrixFromMat3(L, aPosition - vgMat3Apply(L, aPivot));
end;

function vgPivotPoint(aMode: TvgPivotMode; const aMin, aMax: TpvVector3D): TpvVector3D;
var
  C, Up : TpvVector3D;
begin
  case aMode of
    pmCentre     : Result := (aMin + aMax) * 0.5;
    pmBaseCentre :
      begin
        C  := (aMin + aMax) * 0.5;
        Up := vgWorldUp;
        // Down to the bottom along the up axis, the middle across it.
        Result := C + Up * (aMin.Dot(Up) - C.Dot(Up));
      end;
  else
    Result := TpvVector3D.Create(0, 0, 0);
  end;
end;

procedure vgGrowBoxThrough(const aBoxMin, aBoxMax: TpvVector3D; const aMatrix: TpvMatrix4x4D;
  var aMin, aMax: TpvVector3D; var aValid: Boolean);
var
  I : Integer;
  P : TpvVector3D;
begin
  for I := 0 to 7 do
  begin
    P.x := IfThen(I and 1 = 0, aBoxMin.x, aBoxMax.x);
    P.y := IfThen(I and 2 = 0, aBoxMin.y, aBoxMax.y);
    P.z := IfThen(I and 4 = 0, aBoxMin.z, aBoxMax.z);
    P := aMatrix.MulHomogen(P);
    if not aValid then
    begin
      aMin := P; aMax := P; aValid := True;
    end
    else
    begin
      aMin.x := Min(aMin.x, P.x); aMin.y := Min(aMin.y, P.y); aMin.z := Min(aMin.z, P.z);
      aMax.x := Max(aMax.x, P.x); aMax.y := Max(aMax.y, P.y); aMax.z := Max(aMax.z, P.z);
    end;
  end;
end;

{ TvgVertexLayout }

class function TvgVertexLayout.OfStore(aStore: TvgVulkanDataStore): TvgVertexLayout;
var
  Desc  : TArray<TVkVertexInputAttributeDescription>;
  I     : Integer;
  VType : TvgVertexDataType;
  IType : TInstanceDataType;
  Off   : Integer;
begin
  Result.Stride    := 0;
  Result.Position  := -1;
  Result.Normal    := -1;
  Result.Tangent   := -1;
  Result.BiTangent := -1;
  Result.Color     := -1;
  Result.TexCoord  := -1;
  Result.InstanceStride := 0;
  Result.InstanceMatrix := -1;
  if not Assigned(aStore) then Exit;

  Result.Stride := Integer(aStore.GetStride(BINDING_VERTEX));
  Result.InstanceStride := Integer(aStore.GetStride(BINDING_INSTANCE));
  Desc := aStore.GetAttributeDescriptions;

  // The instance attributes follow, in TInstanceDataType order; the matrix
  // takes four locations, the first at its offset.
  I := 0;
  while (I < Length(Desc)) and (Desc[I].binding <> BINDING_INSTANCE) do
    Inc(I);
  for IType := Low(TInstanceDataType) to High(TInstanceDataType) do
  begin
    if not aStore.IsInstanceTypeSet(IType) then Continue;
    if I >= Length(Desc) then Break;
    if IType = idtMatrix then
    begin
      Result.InstanceMatrix := Integer(Desc[I].offset);
      Inc(I, 4);
    end
    else
      Inc(I);
  end;

  // The vertex attributes, one per type set, in type order.
  I := 0;
  for VType := Low(TvgVertexDataType) to High(TvgVertexDataType) do
  begin
    if not aStore.IsVertexTypeSet(VType) then Continue;
    while (I < Length(Desc)) and (Desc[I].binding <> BINDING_VERTEX) do
      Inc(I);
    if I >= Length(Desc) then Break;
    Off := Integer(Desc[I].offset);
    Inc(I);
    case VType of
      vdtPosition  : Result.Position  := Off;
      vdtNormal    : Result.Normal    := Off;
      vdtTangent   : Result.Tangent   := Off;
      vdtBiTangent : Result.BiTangent := Off;
      vdtColor     : Result.Color     := Off;
      vdtTexCoord  : Result.TexCoord  := Off;
    end;
  end;
end;

{ data helpers }

// An instance matrix as stored (16 Singles) and back.
function ReadM4(const aData: TBytes; aOffset: Integer): TpvMatrix4x4D;
var
  S    : array[0..15] of Single;
  I, J : Integer;
begin
  Move(aData[aOffset], S[0], SizeOf(S));
  for I := 0 to 3 do
    for J := 0 to 3 do
      Result.RawComponents[I, J] := S[I * 4 + J];
end;

procedure WriteM4(var aData: TBytes; aOffset: Integer; const aValue: TpvMatrix4x4D);
var
  S    : array[0..15] of Single;
  I, J : Integer;
begin
  for I := 0 to 3 do
    for J := 0 to 3 do
      S[I * 4 + J] := aValue.RawComponents[I, J];
  Move(S[0], aData[aOffset], SizeOf(S));
end;

// A vec3 of Singles at aOffset in the vertex data, and back.
function ReadV3(const aData: TBytes; aOffset: Integer): TpvVector3D;
var
  S : array[0..2] of Single;
begin
  Move(aData[aOffset], S[0], SizeOf(S));
  Result := TpvVector3D.Create(S[0], S[1], S[2]);
end;

procedure WriteV3(var aData: TBytes; aOffset: Integer; const aValue: TpvVector3D);
var
  S : array[0..2] of Single;
begin
  S[0] := aValue.x;
  S[1] := aValue.y;
  S[2] := aValue.z;
  Move(S[0], aData[aOffset], SizeOf(S));
end;

function ToS(const V: TpvVector3D): TpvVector3;
begin
  Result := TpvVector3.InlineableCreate(V.x, V.y, V.z);
end;

function ToD(const V: TpvVector3): TpvVector3D;
begin
  Result := TpvVector3D.Create(V.x, V.y, V.z);
end;

// A direction normalised, or left as it is when it has no length.
function Unit3(const V: TpvVector3D): TpvVector3D;
var
  L : Double;
begin
  L := V.Length;
  if L > 0 then
    Result := V / L
  else
    Result := V;
end;

// Whether the object can be placed through its instance matrices.
function UseInstances(aStore: TvgVulkanDataStore; aObjIndex: Integer;
                      const aLay: TvgVertexLayout): Boolean;
begin
  Result := (aLay.InstanceMatrix >= 0) and (aLay.InstanceStride > 0) and
            aStore.ObjectHasInstances(aObjIndex) and
            (aStore.GetObjectInstanceCount(aObjIndex) > 0);
end;

function Translation(const V: TpvVector3D): TpvMatrix4x4D;
begin
  Result := TpvMatrix4x4D.CreateTranslation(V);
end;

{ TvgObjectRest }

function TvgObjectRest.GetCount: Integer;
begin
  if fInstanced then
    Result := Length(fInst)
  else
    Result := Length(fPos);
end;

procedure TvgObjectRest.Capture(aStore: TvgVulkanDataStore; aObjIndex: Integer;
  const aOrigin: TpvVector3D; const aPlaced: TpvMatrix4x4D);
var
  Lay       : TvgVertexLayout;
  D         : TvgObjectData;
  N, I, B   : Integer;
  Inv, Tr   : TpvMatrix4x4D;
  P, Lo, Hi : TpvVector3D;
  World     : TArray<TpvVector3D>;
begin
  fPos := nil; fNrm := nil; fTan := nil; fBit := nil; fInst := nil;
  fInstanced  := False;
  fHasVertBox := False;
  fHasSource  := False;
  fSource     := nil;
  fCentre     := TpvVector3D.Create(0, 0, 0);
  if not Assigned(aStore) or (aObjIndex < 0) then Exit;

  Lay := TvgVertexLayout.OfStore(aStore);
  D   := aStore.GetObjectData(aObjIndex);

  if not vgMatrixIsIdentity(aPlaced) then
  begin
    fHasSource    := True;
    fSourceAt     := aPlaced;
    fSourceOrigin := aOrigin;
    if UseInstances(aStore, aObjIndex, Lay) then
      fSource := Copy(D.Instances)
    else
      fSource := Copy(D.Vertices);
  end;

  // Instanced: the instance matrices are the rest geometry.  Each places
  // the shared vertices into scene-local coordinates; in the world that is
  // the matrix then the WorldOrigin, and rest x aPlaced = that.
  if UseInstances(aStore, aObjIndex, Lay) then
  begin
    fInstanced := True;
    N   := Length(D.Instances) div Lay.InstanceStride;
    Inv := Translation(aOrigin) * aPlaced.Inverse;
    SetLength(fInst, N);
    for I := 0 to N - 1 do
      fInst[I] := ReadM4(D.Instances, I * Lay.InstanceStride + Lay.InstanceMatrix) * Inv;

    // The shared vertices' own box, for GrowBounds.
    if (Lay.Position >= 0) and (Lay.Stride > 0) then
    begin
      N := Length(D.Vertices) div Lay.Stride;
      for I := 0 to N - 1 do
      begin
        P := ReadV3(D.Vertices, I * Lay.Stride + Lay.Position);
        if not fHasVertBox then
        begin
          fVertMin := P; fVertMax := P; fHasVertBox := True;
        end
        else
        begin
          fVertMin.x := Min(fVertMin.x, P.x); fVertMin.y := Min(fVertMin.y, P.y); fVertMin.z := Min(fVertMin.z, P.z);
          fVertMax.x := Max(fVertMax.x, P.x); fVertMax.y := Max(fVertMax.y, P.y); fVertMax.z := Max(fVertMax.z, P.z);
        end;
      end;
    end;
    Exit;
  end;

  if (Lay.Position < 0) or (Lay.Stride <= 0) then Exit;
  N := Length(D.Vertices) div Lay.Stride;
  if N = 0 then Exit;

  Inv := aPlaced.Inverse;      // world -> model, for positions and tangents
  Tr  := aPlaced.Transpose;    // normals: n x Inv^T back is n x W3^T

  // Model positions in double first, to find the centre they are kept from.
  SetLength(World, N);
  for I := 0 to N - 1 do
  begin
    World[I] := Inv.MulHomogen(ReadV3(D.Vertices, I * Lay.Stride + Lay.Position) + aOrigin);
    if I = 0 then
    begin
      Lo := World[0]; Hi := World[0];
    end
    else
    begin
      Lo.x := Min(Lo.x, World[I].x); Lo.y := Min(Lo.y, World[I].y); Lo.z := Min(Lo.z, World[I].z);
      Hi.x := Max(Hi.x, World[I].x); Hi.y := Max(Hi.y, World[I].y); Hi.z := Max(Hi.z, World[I].z);
    end;
  end;
  fCentre := (Lo + Hi) * 0.5;

  SetLength(fPos, N);
  if Lay.Normal    >= 0 then SetLength(fNrm, N);
  if Lay.Tangent   >= 0 then SetLength(fTan, N);
  if Lay.BiTangent >= 0 then SetLength(fBit, N);

  for I := 0 to N - 1 do
  begin
    B := I * Lay.Stride;
    fPos[I] := ToS(World[I] - fCentre);
    if Lay.Normal >= 0 then
      fNrm[I] := ToS(Unit3(Tr.MulBasis(ReadV3(D.Vertices, B + Lay.Normal))));
    if Lay.Tangent >= 0 then
      fTan[I] := ToS(Unit3(Inv.MulBasis(ReadV3(D.Vertices, B + Lay.Tangent))));
    if Lay.BiTangent >= 0 then
      fBit[I] := ToS(Unit3(Inv.MulBasis(ReadV3(D.Vertices, B + Lay.BiTangent))));
  end;
end;

function TvgObjectRest.Fits(aStore: TvgVulkanDataStore; aObjIndex: Integer): Boolean;
begin
  Result := False;
  if not Assigned(aStore) or (aObjIndex < 0) then Exit;
  if fInstanced then
    Result := aStore.ObjectHasInstances(aObjIndex) and
              (Length(fInst) = aStore.GetObjectInstanceCount(aObjIndex))
  else
    Result := Length(fPos) = aStore.GetObjectVertexCount(aObjIndex);
end;

function TvgObjectRest.Bake(aStore: TvgVulkanDataStore; aObjIndex: Integer;
  const aOrigin: TpvVector3D; const aWorld: TpvMatrix4x4D;
  out aData: TvgObjectData): Boolean;

  function AtSource: Boolean;
  begin
    Result := fHasSource and vgMatrixSame(aWorld, fSourceAt) and
              (aOrigin.x = fSourceOrigin.x) and (aOrigin.y = fSourceOrigin.y) and
              (aOrigin.z = fSourceOrigin.z);
  end;

var
  Lay     : TvgVertexLayout;
  N, I, B : Integer;
  ToLocal : TpvMatrix4x4D;
  NM      : TpvMatrix4x4D;
  Shift   : TpvVector3D;
begin
  Result := False;
  if not Fits(aStore, aObjIndex) then Exit;
  Lay   := TvgVertexLayout.OfStore(aStore);
  aData := aStore.GetObjectData(aObjIndex);

  if fInstanced then
  begin
    if Lay.InstanceStride <= 0 then Exit;
    N := Length(aData.Instances) div Lay.InstanceStride;
    if N <> Length(fInst) then Exit;
    // rest x World, then less the WorldOrigin: the matrices place into
    // scene-local coordinates.
    ToLocal := aWorld * Translation(TpvVector3D.Create(-aOrigin.x, -aOrigin.y, -aOrigin.z));
    for I := 0 to N - 1 do
      WriteM4(aData.Instances, I * Lay.InstanceStride + Lay.InstanceMatrix, fInst[I] * ToLocal);
    // Back where it was taken: the matrices it was taken from.
    if AtSource and (Length(fSource) = Length(aData.Instances)) then
      for I := 0 to N - 1 do
        Move(fSource[I * Lay.InstanceStride + Lay.InstanceMatrix],
             aData.Instances[I * Lay.InstanceStride + Lay.InstanceMatrix], 16 * SizeOf(Single));
    Exit(True);
  end;

  if (Lay.Position < 0) or (Lay.Stride <= 0) then Exit;
  N := Length(aData.Vertices) div Lay.Stride;
  if N <> Length(fPos) then Exit;

  NM := aWorld.Inverse.Transpose;     // for normals
  // The centre goes through the matrix in double; each offset adds only
  // its own turn and scale, so nothing large meets float32.
  Shift := aWorld.MulHomogen(fCentre) - aOrigin;
  for I := 0 to N - 1 do
  begin
    B := I * Lay.Stride;
    WriteV3(aData.Vertices, B + Lay.Position, Shift + aWorld.MulBasis(ToD(fPos[I])));
    if (Lay.Normal >= 0) and (I < Length(fNrm)) then
      WriteV3(aData.Vertices, B + Lay.Normal, Unit3(NM.MulBasis(ToD(fNrm[I]))));
    if (Lay.Tangent >= 0) and (I < Length(fTan)) then
      WriteV3(aData.Vertices, B + Lay.Tangent, Unit3(aWorld.MulBasis(ToD(fTan[I]))));
    if (Lay.BiTangent >= 0) and (I < Length(fBit)) then
      WriteV3(aData.Vertices, B + Lay.BiTangent, Unit3(aWorld.MulBasis(ToD(fBit[I]))));
  end;

  // Back where it was taken: what it was taken from, for what baking writes.
  if AtSource and (Length(fSource) = Length(aData.Vertices)) then
    for I := 0 to N - 1 do
    begin
      B := I * Lay.Stride;
      Move(fSource[B + Lay.Position], aData.Vertices[B + Lay.Position], 3 * SizeOf(Single));
      if (Lay.Normal >= 0) and (I < Length(fNrm)) then
        Move(fSource[B + Lay.Normal], aData.Vertices[B + Lay.Normal], 3 * SizeOf(Single));
      if (Lay.Tangent >= 0) and (I < Length(fTan)) then
        Move(fSource[B + Lay.Tangent], aData.Vertices[B + Lay.Tangent], 3 * SizeOf(Single));
      if (Lay.BiTangent >= 0) and (I < Length(fBit)) then
        Move(fSource[B + Lay.BiTangent], aData.Vertices[B + Lay.BiTangent], 3 * SizeOf(Single));
    end;
  Result := True;
end;

function TvgObjectRest.Matches(aStore: TvgVulkanDataStore; aObjIndex: Integer;
  const aOrigin: TpvVector3D; const aWorld: TpvMatrix4x4D): Boolean;
var
  Now, Baked : TvgObjectData;
begin
  Result := False;
  if not Bake(aStore, aObjIndex, aOrigin, aWorld, Baked) then Exit;
  Now := aStore.GetObjectData(aObjIndex);
  if fInstanced then
    Result := (Length(Baked.Instances) = Length(Now.Instances)) and
              ((Length(Now.Instances) = 0) or
               CompareMem(@Baked.Instances[0], @Now.Instances[0], Length(Now.Instances)))
  else
    Result := (Length(Baked.Vertices) = Length(Now.Vertices)) and
              ((Length(Now.Vertices) = 0) or
               CompareMem(@Baked.Vertices[0], @Now.Vertices[0], Length(Now.Vertices)));
end;

procedure TvgObjectRest.GrowBounds(var aMin, aMax: TpvVector3D; var aValid: Boolean);
var
  I : Integer;
  P : TpvVector3D;
begin
  if fInstanced then
  begin
    if not fHasVertBox then Exit;
    for I := 0 to High(fInst) do
      vgGrowBoxThrough(fVertMin, fVertMax, fInst[I], aMin, aMax, aValid);
    Exit;
  end;

  for I := 0 to High(fPos) do
  begin
    P := fCentre + ToD(fPos[I]);
    if not aValid then
    begin
      aMin := P; aMax := P; aValid := True;
    end
    else
    begin
      aMin.x := Min(aMin.x, P.x); aMin.y := Min(aMin.y, P.y); aMin.z := Min(aMin.z, P.z);
      aMax.x := Max(aMax.x, P.x); aMax.y := Max(aMax.y, P.y); aMax.z := Max(aMax.z, P.z);
    end;
  end;
end;

end.
