program AttachmentLoadTest;

{$APPTYPE CONSOLE}

{ Render pass attachments read back from a DFM, without a Vulkan device.

  An attachment's image format, usage and sample count are not published, so
  a render pass that was enabled at design time (and so saved its attachments
  in the DFM) reads them back with no usage bits.  Enabling it then made a
  depth/colour image with no usage on some drivers (Intel), which failed with
  "A framebuffer attachment needs an attachment usage bit".

  A built structure is no longer saved (DfmStorageTest); one saved with
  StoreStructure (hand-edited) still is, so this round trip uses that.

  This covers RestoreFormatForType, which SetEnabled calls: after a stream
  round trip the usage is empty, and restoring fills it in for the type while
  keeping the published values (the name) that were read back. }

uses
  System.SysUtils,
  System.Classes,
  Vulkan,
  Vulkan_Components_Lookups,
  Vulkan_Components;

type
  TAttachmentAccess = class(TvgAttachment);

var
  Failures : Integer = 0;

procedure Check(const Name: string; Got, Expect: Boolean);
begin
  if Got = Expect then
    Writeln(Format('  ok   %-58s %s', [Name, BoolToStr(Got, True)]))
  else
  begin
    Writeln(Format('  FAIL %-58s got %s expected %s',
      [Name, BoolToStr(Got, True), BoolToStr(Expect, True)]));
    Inc(Failures);
  end;
end;

function HasBit(A: TvgAttachment; Bit: TVkImageUsageFlags): Boolean;
begin
  Result := (TAttachmentAccess(A).fImageFormatProp.Usage and Bit) <> 0;
end;

function UsageOf(A: TvgAttachment): TVkImageUsageFlags;
begin
  Result := TAttachmentAccess(A).fImageFormatProp.Usage;
end;

procedure TestType(Linker: TvgLinker; aType: TvgAttachmentType;
                   const TypeName: string; Bit: TVkImageUsageFlags);
var
  RP, RP2 : TvgRenderPass;
  A, A2   : TvgAttachment;
  Stream  : TMemoryStream;
begin
  Writeln('--- ', TypeName, ' ---');

  RP     := TvgRenderPass.Create(nil);
  RP2    := TvgRenderPass.Create(nil);
  Stream := TMemoryStream.Create;
  try
    RP.Linker := Linker;
    RP.StoreStructure := True;   // a hand-edited structure: the only kind saved
    A := RP.Attachments.Add;
    A.AttachType := aType;
    A.Name       := 'Saved_' + TypeName;
    Check('set up in code: has its usage bit', HasBit(A, Bit), True);

    RP.Linker := nil;          // an unnamed linker can't be written as a reference
    Stream.WriteComponent(RP);
    Stream.Position := 0;
    Stream.ReadComponent(RP2);

    Check('read back: one attachment', RP2.Attachments.Count = 1, True);
    if RP2.Attachments.Count <> 1 then exit;
    A2 := RP2.Attachments.Items[0];
    Check('read back: type kept', A2.AttachType = aType, True);
    Check('read back: usage not streamed (empty)', UsageOf(A2) = 0, True);

    RP2.Linker := Linker;
    TAttachmentAccess(A2).RestoreFormatForType;
    Check('restored: has its usage bit', HasBit(A2, Bit), True);
    Check('restored: same usage as set up in code', UsageOf(A2) = UsageOf(A), True);
    Check('restored: name read back is kept', A2.Name = 'Saved_' + TypeName, True);

    // A second call leaves a set-up attachment alone.
    A2.Name := 'Renamed';
    TAttachmentAccess(A2).RestoreFormatForType;
    Check('second call changes nothing', A2.Name = 'Renamed', True);
  finally
    Stream.Free;
    RP2.Free;
    RP.Free;
  end;
  Writeln;
end;

var
  Linker : TvgLinker;
begin
  try
    Linker := TvgLinker.Create(nil);
    try
      TestType(Linker, atDepthStencil, 'DepthStencil', TVkImageUsageFlags(VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT));
      TestType(Linker, atColour,       'Colour',       TVkImageUsageFlags(VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT));
      TestType(Linker, atMSAA,         'MSAA',         TVkImageUsageFlags(VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT));
      TestType(Linker, atFrame,        'Frame',        TVkImageUsageFlags(VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT));
    finally
      Linker.Free;
    end;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      Inc(Failures);
    end;
  end;

  if Failures = 0 then
    Writeln('ALL CHECKS PASSED')
  else
    Writeln(Format('%d CHECK(S) FAILED', [Failures]));

  ExitCode := Ord(Failures <> 0);
end.
