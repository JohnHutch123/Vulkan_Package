program SurfaceFormatTest;

{$APPTYPE CONSOLE}

{ Which window format a swap chain takes (Vulkan_Components), with no
  device: with SRGB set and no ImagesColorSpaces listed, the first 8-bit
  sRGB format with the sRGB non-linear colour space - also when the GPU
  lists B8G8R8A8_UNORM first, as Windows drivers do - so linear light is
  shown with the display's gamma; without SRGB, or with none offered, the
  first format; -1 for an empty list.  vgIsSRGBFormat tells them apart. }

uses
  System.SysUtils,
  Vulkan,
  Vulkan_Components;

var
  Failures : Integer = 0;

procedure Check(const Name: string; OK: Boolean);
begin
  if OK then
    Writeln('  ok   ', Name)
  else
  begin
    Inc(Failures);
    Writeln('  FAIL ', Name);
  end;
end;

function SF(aFormat: TVkFormat; aSpace: TVkColorSpaceKHR = VK_COLOR_SPACE_SRGB_NONLINEAR_KHR): TVkSurfaceFormatKHR;
begin
  Result.format := aFormat;
  Result.colorSpace := aSpace;
end;

var
  WinList, UnormOnly, HDRFirst, Empty : array of TVkSurfaceFormatKHR;
begin
  Writeln('--- vgIsSRGBFormat ---');
  Check('B8G8R8A8_SRGB', vgIsSRGBFormat(VK_FORMAT_B8G8R8A8_SRGB));
  Check('R8G8B8A8_SRGB', vgIsSRGBFormat(VK_FORMAT_R8G8B8A8_SRGB));
  Check('B8G8R8A8_UNORM is not', not vgIsSRGBFormat(VK_FORMAT_B8G8R8A8_UNORM));
  Check('A2B10G10R10_UNORM is not', not vgIsSRGBFormat(VK_FORMAT_A2B10G10R10_UNORM_PACK32));

  Writeln('--- vgChooseSurfaceFormat ---');
  WinList := [SF(VK_FORMAT_B8G8R8A8_UNORM), SF(VK_FORMAT_B8G8R8A8_SRGB),
              SF(VK_FORMAT_A2B10G10R10_UNORM_PACK32)];
  Check('SRGB: the sRGB format, though UNORM is listed first', vgChooseSurfaceFormat(WinList, True) = 1);
  Check('no SRGB: the first', vgChooseSurfaceFormat(WinList, False) = 0);
  UnormOnly := [SF(VK_FORMAT_B8G8R8A8_UNORM), SF(VK_FORMAT_R8G8B8A8_UNORM)];
  Check('SRGB but none offered: the first', vgChooseSurfaceFormat(UnormOnly, True) = 0);
  HDRFirst := [SF(VK_FORMAT_R8G8B8A8_SRGB, VK_COLOR_SPACE_HDR10_ST2084_EXT),
               SF(VK_FORMAT_R8G8B8A8_SRGB)];
  Check('an sRGB format in another colour space is passed over', vgChooseSurfaceFormat(HDRFirst, True) = 1);
  Empty := nil;
  Check('none: -1', vgChooseSurfaceFormat(Empty, True) = -1);

  if Failures = 0 then
    Writeln('All surface format tests passed.')
  else
    Writeln(Failures, ' surface format test(s) FAILED.');
  ExitCode := Ord(Failures > 0);
end.
