program StorageUploadTest;
{$APPTYPE CONSOLE}

// CPU regression tests for ownership, dirty ranges and submission receipts.
// These exercise the bookkeeping used by the real upload path without a GPU.
uses
  System.SysUtils,
  PasVulkan.Math,
  Vulkan_Components,
  Vulkan_Components_Lookups,
  Vulkan_Components_Descriptors,
  Vulkan_Components_DataStore;

type
  TStore = class(TvgVulkanDataStore)
  public
    function Slot(Frame: TvgFrame): Integer;
    procedure Clean(Index: Integer);
    procedure Recorded(Index: Integer; const Receipt: IvgSubmissionReceipt;
                       Truncated: Boolean = False);
    procedure CheckRange(Buffer: TvgStoreBuffer; Index, First, Count: Integer);
  end;

var
  Failures: Integer;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Inc(Failures); Writeln('  FAIL ', Name); end;
end;

function TStore.Slot(Frame: TvgFrame): Integer;
begin Result := FrameSlot(Frame); end;

procedure TStore.Clean(Index: Integer);
begin FrameUploaded(Index, False); end;

procedure TStore.Recorded(Index: Integer; const Receipt: IvgSubmissionReceipt;
  Truncated: Boolean);
begin UploadRecorded(Index, Truncated, Receipt); end;

procedure TStore.CheckRange(Buffer: TvgStoreBuffer; Index, First, Count: Integer);
var GotFirst, GotCount: Integer;
begin
  GetUploadRange(Buffer, Index, GotFirst, GotCount);
  Check(Format('slot %d buffer %d range [%d,%d)',
    [Index, Ord(Buffer), First, First + Count]),
    (GotCount = Count) and ((Count = 0) or (GotFirst = First)));
end;

procedure TestFrameOwnershipAndRanges;
var
  DS: TStore;
  A, B, C, Replacement: TvgFrame;
  Obj, SA, SB, SC, I: Integer;
  Receipt: IvgSubmissionReceipt;
  Matrix: TvgMatrix4x4S;
begin
  Writeln('frame ownership, upload ranges and submission receipts');
  DS := TStore.Create(nil);
  A := TvgFrame.Create(nil);
  B := TvgFrame.Create(nil);
  C := TvgFrame.Create(nil);
  Replacement := nil;
  try
    DS.SetupVertexAttributes([vdtPosition, vdtColor]);
    DS.SetupInstanceAttributes([idtMatrix, idtColor]);
    DS.SetIndexType(itUInt16);
    Obj := DS.AddDataObject(True);
    DS.SetObjectVertexCount(Obj, 10);
    DS.SetObjectInstanceCount(Obj, 4);
    DS.SetObjectIndexCount(Obj, 6);

    // Different windows can have the same local frame number. Ownership
    // follows the frame object, not its integer index or the caller's order.
    A.FrameIndex := 0;
    B.FrameIndex := 0;
    C.FrameIndex := 1;
    SA := DS.Slot(A); SB := DS.Slot(B); SC := DS.Slot(C);
    Check('same frame number in two windows has distinct slots', SA <> SB);
    Check('a third frame does not alias either window', (SC <> SA) and (SC <> SB));
    Check('slot remains stable as another window advances', DS.Slot(A) = SA);
    Check('new owner starts dirty', DS.GetDataDirty(SB));
    for I in [SA, SB, SC] do DS.Clean(I);

    FillChar(Matrix, SizeOf(Matrix), 0);
    for I := 0 to 3 do Matrix.RawComponents[I, I] := 1;
    DS.SetObjectInstanceMatrix(Obj, 2, Matrix);
    for I in [SA, SB, SC] do
    begin
      DS.CheckRange(sbVertex, I, 0, 0);
      DS.CheckRange(sbInstance, I, 2, 1);
      DS.CheckRange(sbIndex, I, 0, 0);
    end;
    DS.Clean(SA);
    Check('one uploaded window does not clean another', DS.GetDataDirty(SB));
    DS.CheckRange(sbInstance, SB, 2, 1);

    DS.SetObjectVertexColor(Obj, 4, 1, 0, 0, 1);
    DS.SetObjectIndex(Obj, 1, 3);
    DS.CheckRange(sbVertex, SA, 4, 1);
    DS.CheckRange(sbInstance, SA, 0, 0);
    DS.CheckRange(sbIndex, SA, 1, 1);
    DS.CheckRange(sbInstance, SB, 2, 1);
    DS.SetObjectInstanceColor(Obj, 0, 1, 1, 1, 1);
    DS.CheckRange(sbInstance, SB, 0, 3);

    Receipt := TvgSubmissionReceipt.Create;
    DS.Recorded(SA, Receipt);
    Check('recording alone does not commit upload', DS.GetDataDirty(SA));
    Receipt.MarkSubmitted;
    Check('successful submission commits recorded upload', not DS.GetDataDirty(SA));
    DS.SetObjectIndex(Obj, 5, 2);
    Check('edit after recording survives submission', DS.GetDataDirty(SA));
    DS.CheckRange(sbIndex, SA, 5, 1);

    Receipt := TvgSubmissionReceipt.Create;
    DS.Recorded(SA, Receipt);
    Receipt := nil; // An abandoned command never marks its receipt submitted.
    Check('discarded recording remains dirty for retry', DS.GetDataDirty(SA));
    Receipt := TvgSubmissionReceipt.Create;
    DS.Recorded(SA, Receipt, True);
    Receipt.MarkSubmitted;
    Check('truncated uploads stay dirty after submission', DS.GetDataDirty(SA));
    DS.CheckRange(sbVertex, SA, 0, 10);
    DS.CheckRange(sbInstance, SA, 0, 4);
    DS.CheckRange(sbIndex, SA, 0, 6);

    FreeAndNil(B);
    Replacement := TvgFrame.Create(nil);
    Check('destroyed frame slot can be reused', DS.Slot(Replacement) = SB);
    Check('reused slot requires a full upload', DS.GetDataDirty(SB));
    DS.CheckRange(sbVertex, SB, 0, 10);
    Check('reusing a slot leaves another owner stable', DS.Slot(C) = SC);

    DS.DeleteVulkanDataBuffers;
  finally
    // Both destruction orders are valid: a live frame must forget a store,
    // and a live store must forget a frame that has gone away.
    DS.Free;
    Replacement.Free;
    C.Free; B.Free; A.Free;
  end;
end;

procedure TestAtomicEditsAndIndexValidation;
var
  DS: TStore;
  Obj, Neighbor, I: Integer;
  Before, Data: TvgObjectData;
  Stamp: Cardinal;
  Raised: Boolean;
begin
  Writeln('atomic editing and 16-bit index validation');
  DS := TStore.Create(nil);
  try
    DS.SetupVertexAttributes([vdtPosition]);
    DS.SetupInstanceAttributes([idtMatrix]);
    DS.SetIndexType(itUInt16);
    Obj := DS.AddDataObject(False);
    DS.SetObjectVertexCount(Obj, 1);
    DS.SetObjectVertexPosition(Obj, 0, 10, 20, 30);
    DS.SetObjectIndexCount(Obj, 3);
    DS.SetObjectIndices(Obj, 0, [0, 1, 2]);
    Neighbor := DS.AddDataObject(False);
    DS.SetObjectVertexCount(Neighbor, 1);
    DS.SetObjectVertexPosition(Neighbor, 0, 40, 50, 60);
    Before := DS.GetObjectData(Obj);
    Data := DS.GetObjectData(Obj);
    PSingle(@Data.Vertices[0])^ := 999;
    SetLength(Data.Vertices, Length(Data.Vertices) * 5); // Would relocate Obj.
    SetLength(Data.Indices, 1); // Invalid last buffer must reject the whole edit.
    Stamp := DS.ChangeStamp;
    Raised := False;
    try DS.SetObjectData(Obj, Data);
    except on E: EVulkanDataStoreException do Raised := True; end;
    Check('malformed restore is rejected', Raised);
    Check('rejected restore preserves all object bytes', DS.GetObjectData(Obj).SameAs(Before));
    Check('rejected restore preserves counters', DS.TotalVertexCount = 2);
    Check('rejected restore preserves change stamp', DS.ChangeStamp = Stamp);
    Check('neighbor remains intact', DS.GetObjectVertexPosition(Neighbor, 0).x = 40);

    Data := DS.GetObjectData(Obj);
    SetLength(Data.Instances, DS.GetStride(BINDING_INSTANCE));
    Raised := False;
    try DS.SetObjectData(Obj, Data);
    except on E: EVulkanDataStoreException do Raised := True; end;
    Check('restore cannot attach instances to a non-instance object', Raised);
    Check('invalid instance restore leaves data intact', DS.GetObjectData(Obj).SameAs(Before));

    for I := 0 to DS.NumFrames - 1 do DS.Clean(I);
    Raised := False;
    try DS.SetObjectIndices(Obj, 0, [7, 65536, 8]);
    except on E: EVulkanDataStoreException do Raised := True; end;
    Check('overflow in bulk write is rejected', Raised);
    Check('bulk overflow leaves earlier indices unchanged', DS.GetObjectData(Obj).SameAs(Before));
    Check('bulk rejection leaves change stamp unchanged', DS.ChangeStamp = Stamp);
    Check('bulk rejection does not dirty a clean slot', not DS.GetDataDirty(0));

    Raised := False;
    try DS.AddObjectIndex(Obj, 65536);
    except on E: EVulkanDataStoreException do Raised := True; end;
    Check('appended 16-bit overflow is rejected before growth', Raised and (DS.GetObjectIndexCount(Obj) = 3));
    Raised := False;
    try DS.SetObjectIndex(Obj, 0, 65537);
    except on E: EVulkanDataStoreException do Raised := True; end;
    Check('single index overflow is rejected', Raised and (DS.GetObjectIndex(Obj, 0) = 0));
    Raised := False;
    try DS.AddObjectTriangle(Obj, 4, 65536, 5);
    except on E: EVulkanDataStoreException do Raised := True; end;
    Check('append triangle validates before adding any index', Raised and (DS.GetObjectIndexCount(Obj) = 3));
    Raised := False;
    try DS.SetObjectTriangle(Obj, 0, 4, 65536, 5);
    except on E: EVulkanDataStoreException do Raised := True; end;
    Check('replace triangle is atomic', Raised and DS.GetObjectData(Obj).SameAs(Before));
    Raised := False;
    try DS.SetObjectTriangle(Obj, 1, 4, 5, 6);
    except on E: EVulkanDataStoreException do Raised := True; end;
    Check('triangle range is validated before any write', Raised and DS.GetObjectData(Obj).SameAs(Before));

    DS.SetObjectIndex(Obj, 0, 65535);
    Check('largest 16-bit index is preserved', DS.GetObjectIndex(Obj, 0) = 65535);
    DS.ClearAll(False);
    DS.SetIndexType(itUInt32);
    Obj := DS.AddDataObject(False);
    DS.AddObjectIndex(Obj, High(Cardinal));
    Check('32-bit indices retain all bits', DS.GetObjectIndex(Obj, 0) = High(Cardinal));
  finally DS.Free; end;
end;

begin
  try
    TestFrameOwnershipAndRanges;
    TestAtomicEditsAndIndexValidation;
  except
    on E: Exception do begin Inc(Failures); Writeln('FAIL exception ', E.ClassName, ': ', E.Message); end;
  end;
  if Failures = 0 then Writeln('ALL CHECKS PASSED')
  else Writeln(Failures, ' CHECKS FAILED');
  ExitCode := Ord(Failures <> 0);
end.
