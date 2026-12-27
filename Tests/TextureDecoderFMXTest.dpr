program TextureDecoderFMXTest;

{ Vulkan_TextureDecoderFMX: using it makes FireMonkey's codecs the system
  texture decoder where there is none (Android, macOS, iOS, Linux), and
  leaves WIC in place on Windows.  No device needed. The decoding itself
  goes through TBitmapCodecManager, which needs FireMonkey's platform
  services, so here it is only compiled and wired; it is tried on a
  device. }

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes,
  Vulkan_Components_TextureInspector,
  Vulkan_TextureDecoderFMX,
  Vulkan_CommandLineFMX;   // compiled here too: the FMX command line needs a form to run

var
  Failures: Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then Writeln('  ok   ', Name)
  else begin Writeln('  FAIL ', Name); Inc(Failures); end;
end;

var
  W, H: Integer;
  P: TBytes;
begin
  Writeln('Vulkan_TextureDecoderFMX');
  Check('a system decoder is set', Assigned(vgSystemTextureDecoder));
  {$IFDEF MSWINDOWS}
  Check('Windows: WIC stays the system decoder',
        @vgSystemTextureDecoder = @vgDecodeTextureWIC);
  {$ELSE}
  Check('FireMonkey''s codecs are the system decoder',
        @vgSystemTextureDecoder = @vgDecodeTextureFMX);
  {$ENDIF}
  Check('no stream: False', not vgDecodeTextureFMX(nil, 16, W, H, P) and (P = nil));
  if Failures > 0 then
  begin
    Writeln(Failures, ' FAILED');
    Halt(1);
  end;
  Writeln('all passed');
end.
