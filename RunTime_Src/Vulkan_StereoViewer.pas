unit Vulkan_StereoViewer;

(******************************************************************************
 *  Headset viewers (phone-in-headset lenses) for a stereo window.            *
 *                                                                            *
 *  A viewer holds a screen - the window - in front of two lenses.  The       *
 *  lenses magnify it and bend it outwards (pincushion); the picture is drawn *
 *  bent the other way (barrel) so that it looks straight through them.       *
 *                                                                            *
 *  TvgViewerProfile describes one viewer: where its lenses are, how they     *
 *  bend, how much of the view they show.  Everything is worked in TANGENTS   *
 *  of the angle from the lens's axis:                                        *
 *                                                                            *
 *    screen tangent - of the angle to a screen point without the lens: its   *
 *                     distance from the lens's centre / ScreenToLensDistance *
 *    view tangent   - of the angle the eye sees that point at, through the   *
 *                     lens: screen tangent x (1 + k1 r^2 + k2 r^4), r the    *
 *                     screen tangent's length                                *
 *                                                                            *
 *  The same numbers as a Google Cardboard viewer profile, so one can be      *
 *  entered directly.  Pure maths: no device.                                 *
 ******************************************************************************)

{$INCLUDE VulkanPackage.inc}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math;

type
  // How a stereo window is looked at - see TvgLinker.StereoDisplay.
  TvgStereoDisplay = (
    sdPlain,           // video glasses, 3D TV or projector, free viewing
    sdHeadsetViewer);  // the window behind two lenses

  TvgViewerPreset = (vpCustom, vpCardboardV1, vpCardboardV2);

  { One eye's view as the tangents of its four half angles, each measured
    outwards from the straight-ahead direction (all positive in a usual
    viewer). }
  TvgEyeTangents = record
    Left, Right, Top, Bottom : Double;
    function Width  : Double;    // Left + Right
    function Height : Double;
    function Aspect : Double;
  end;

  // What the distortion shader is given for one half of the window.
  TvgLensMap = record
    ScaleX, ScaleY   : Double;   // window pixel -> screen tangent: pixel * Scale + Offset
    OffsetX, OffsetY : Double;   // (y down, as pixels)
    Tangents         : TvgEyeTangents;
  end;

  TvgViewerProfile = class(TPersistent)
  private
    fPreset               : TvgViewerPreset;
    fScreenWidth          : Double;
    fScreenHeight         : Double;
    fScreenToLensDistance : Double;
    fInterLensDistance    : Double;
    fLensVerticalOffset   : Double;
    fDistortionK1         : Double;
    fDistortionK2         : Double;
    fChromaticRed         : Double;
    fChromaticBlue        : Double;
    fFovOuter             : Double;
    fFovInner             : Double;
    fFovTop               : Double;
    fFovBottom            : Double;
    fRenderScale          : Double;
    fOnChange             : TNotifyEvent;
    procedure SetPreset(const Value: TvgViewerPreset);
    procedure SetField(var aField: Double; aValue, aMin, aMax: Double);
    procedure SetScreenWidth(const Value: Double);
    procedure SetScreenHeight(const Value: Double);
    procedure SetScreenToLensDistance(const Value: Double);
    procedure SetInterLensDistance(const Value: Double);
    procedure SetLensVerticalOffset(const Value: Double);
    procedure SetDistortionK1(const Value: Double);
    procedure SetDistortionK2(const Value: Double);
    procedure SetChromaticRed(const Value: Double);
    procedure SetChromaticBlue(const Value: Double);
    procedure SetFovOuter(const Value: Double);
    procedure SetFovInner(const Value: Double);
    procedure SetFovTop(const Value: Double);
    procedure SetFovBottom(const Value: Double);
    procedure SetRenderScale(const Value: Double);
    procedure Apply(aPreset: TvgViewerPreset);
    function  ScreenSize(aWindowW, aWindowH: Integer; out aW, aH: Double): Boolean;
  protected
    procedure Changed; virtual;
  public
    constructor Create;
    procedure Assign(Source: TPersistent); override;

    // Screen tangent -> view tangent, for one at distance aR from the axis.
    function  Distort(aR: Double): Double;
    // The other way, by bisection.
    function  Undistort(aR: Double): Double;

    { aView's lens (0 left half, 1 right half) over a window of aWindowW x
      aWindowH pixels.  False for an empty window. }
    function  LensMap(aView, aWindowW, aWindowH: Integer; out aMap: TvgLensMap): Boolean;

    { Where window pixel (aX, aY) of aView's half is in that eye's image, 0..1
      from its left and top.  False outside the picture (black), with aU, aV
      still set. }
    function  WindowToImage(aView, aWindowW, aWindowH: Integer; aX, aY: Double;
                            out aU, aV: Double): Boolean;
    // The other way: where image point (aU, aV) is seen in the window.
    function  ImageToWindow(aView, aWindowW, aWindowH: Integer; aU, aV: Double;
                            out aX, aY: Double): Boolean;

    property OnChange: TNotifyEvent read fOnChange write fOnChange;
  published
    { A known viewer's numbers.  Setting any of them changes it to vpCustom. }
    property Preset : TvgViewerPreset read fPreset write SetPreset default vpCardboardV2;

    { Metres.  The window stands for the viewer's screen: what it measures in
      the viewer, not on the desk, so a desktop window shows what a phone
      would.  ScreenHeight 0 follows the window's shape. }
    property ScreenWidth          : Double read fScreenWidth          write SetScreenWidth;
    property ScreenHeight         : Double read fScreenHeight         write SetScreenHeight;
    property ScreenToLensDistance : Double read fScreenToLensDistance write SetScreenToLensDistance;
    property InterLensDistance    : Double read fInterLensDistance    write SetInterLensDistance;
    // From the bottom of the screen, in the viewer's tray, up to the lens
    // centres.  Only a screen of known ScreenHeight is in a tray: with that
    // (or this) 0 the lenses are half way up.
    property LensVerticalOffset   : Double read fLensVerticalOffset   write SetLensVerticalOffset;

    property DistortionK1  : Double read fDistortionK1  write SetDistortionK1;
    property DistortionK2  : Double read fDistortionK2  write SetDistortionK2;
    // Radial scale of red and blue beside green, for lenses that split colours.
    property ChromaticRed  : Double read fChromaticRed  write SetChromaticRed;
    property ChromaticBlue : Double read fChromaticBlue write SetChromaticBlue;

    { Degrees, the most the lens shows on each side.  The screen's edge may
      come first. }
    property FovOuter  : Double read fFovOuter  write SetFovOuter;
    property FovInner  : Double read fFovInner  write SetFovInner;
    property FovTop    : Double read fFovTop    write SetFovTop;
    property FovBottom : Double read fFovBottom write SetFovBottom;

    { Size of the eye images beside their half of the window.  Above 1 keeps
      the middle, which the distortion enlarges, sharp. }
    property RenderScale : Double read fRenderScale write SetRenderScale;
  end;

implementation

{ TvgEyeTangents }

function TvgEyeTangents.Width: Double;
begin
  Result := Left + Right;
end;

function TvgEyeTangents.Height: Double;
begin
  Result := Top + Bottom;
end;

function TvgEyeTangents.Aspect: Double;
begin
  if Height > 0 then
    Result := Width / Height
  else
    Result := 1;
end;

{ TvgViewerProfile }

constructor TvgViewerProfile.Create;
begin
  inherited Create;
  fScreenWidth   := 0.122;     // a 5.5 inch phone on its side
  fChromaticRed  := 1;
  fChromaticBlue := 1;
  fRenderScale   := 1.4;
  Apply(vpCardboardV2);
end;

procedure TvgViewerProfile.Assign(Source: TPersistent);
var
  S : TvgViewerProfile;
begin
  if Source is TvgViewerProfile then
  begin
    S := TvgViewerProfile(Source);
    fPreset               := S.fPreset;
    fScreenWidth          := S.fScreenWidth;
    fScreenHeight         := S.fScreenHeight;
    fScreenToLensDistance := S.fScreenToLensDistance;
    fInterLensDistance    := S.fInterLensDistance;
    fLensVerticalOffset   := S.fLensVerticalOffset;
    fDistortionK1         := S.fDistortionK1;
    fDistortionK2         := S.fDistortionK2;
    fChromaticRed         := S.fChromaticRed;
    fChromaticBlue        := S.fChromaticBlue;
    fFovOuter             := S.fFovOuter;
    fFovInner             := S.fFovInner;
    fFovTop               := S.fFovTop;
    fFovBottom            := S.fFovBottom;
    fRenderScale          := S.fRenderScale;
    Changed;
  end
  else
    inherited Assign(Source);
end;

procedure TvgViewerProfile.Changed;
begin
  if Assigned(fOnChange) then
    fOnChange(Self);
end;

procedure TvgViewerProfile.Apply(aPreset: TvgViewerPreset);

  procedure Put(aToLens, aInterLens, aVertical, aK1, aK2, aFov: Double);
  begin
    fScreenToLensDistance := aToLens;
    fInterLensDistance    := aInterLens;
    fLensVerticalOffset   := aVertical;
    fDistortionK1         := aK1;
    fDistortionK2         := aK2;
    fFovOuter  := aFov;
    fFovInner  := aFov;
    fFovTop    := aFov;
    fFovBottom := aFov;
    fChromaticRed  := 1;
    fChromaticBlue := 1;
  end;

begin
  fPreset := aPreset;
  case aPreset of
    vpCardboardV1 : Put(0.042, 0.060, 0.035, 0.441, 0.156, 40);
    vpCardboardV2 : Put(0.039, 0.064, 0.035, 0.34,  0.55,  60);
  end;
end;

procedure TvgViewerProfile.SetPreset(const Value: TvgViewerPreset);
begin
  if Value = fPreset then exit;
  Apply(Value);
  Changed;
end;

procedure TvgViewerProfile.SetField(var aField: Double; aValue, aMin, aMax: Double);
var
  V : Double;
begin
  V := EnsureRange(aValue, aMin, aMax);
  if V = aField then exit;
  aField  := V;
  fPreset := vpCustom;
  Changed;
end;

// Not the viewer's own: they leave the preset alone.
procedure TvgViewerProfile.SetScreenWidth(const Value: Double);
var
  V : Double;
begin
  V := EnsureRange(Value, 0.02, 10);
  if V = fScreenWidth then exit;
  fScreenWidth := V;
  Changed;
end;

procedure TvgViewerProfile.SetScreenHeight(const Value: Double);
var
  V : Double;
begin
  V := EnsureRange(Value, 0, 10);
  if V = fScreenHeight then exit;
  fScreenHeight := V;
  Changed;
end;

procedure TvgViewerProfile.SetRenderScale(const Value: Double);
var
  V : Double;
begin
  V := EnsureRange(Value, 0.25, 4);
  if V = fRenderScale then exit;
  fRenderScale := V;
  Changed;
end;

procedure TvgViewerProfile.SetScreenToLensDistance(const Value: Double);
begin
  SetField(fScreenToLensDistance, Value, 0.005, 1);
end;

procedure TvgViewerProfile.SetInterLensDistance(const Value: Double);
begin
  SetField(fInterLensDistance, Value, 0.01, 0.5);
end;

procedure TvgViewerProfile.SetLensVerticalOffset(const Value: Double);
begin
  SetField(fLensVerticalOffset, Value, 0, 1);
end;

procedure TvgViewerProfile.SetDistortionK1(const Value: Double);
begin
  SetField(fDistortionK1, Value, 0, 10);   // negative would fold over
end;

procedure TvgViewerProfile.SetDistortionK2(const Value: Double);
begin
  SetField(fDistortionK2, Value, 0, 10);
end;

procedure TvgViewerProfile.SetChromaticRed(const Value: Double);
begin
  SetField(fChromaticRed, Value, 0.5, 2);
end;

procedure TvgViewerProfile.SetChromaticBlue(const Value: Double);
begin
  SetField(fChromaticBlue, Value, 0.5, 2);
end;

procedure TvgViewerProfile.SetFovOuter(const Value: Double);
begin
  SetField(fFovOuter, Value, 5, 85);
end;

procedure TvgViewerProfile.SetFovInner(const Value: Double);
begin
  SetField(fFovInner, Value, 5, 85);
end;

procedure TvgViewerProfile.SetFovTop(const Value: Double);
begin
  SetField(fFovTop, Value, 5, 85);
end;

procedure TvgViewerProfile.SetFovBottom(const Value: Double);
begin
  SetField(fFovBottom, Value, 5, 85);
end;

function TvgViewerProfile.Distort(aR: Double): Double;
var
  R2 : Double;
begin
  R2     := aR * aR;
  Result := aR * (1 + R2 * (fDistortionK1 + R2 * fDistortionK2));
end;

function TvgViewerProfile.Undistort(aR: Double): Double;
var
  Lo, Hi, M : Double;
  I         : Integer;
begin
  // Distort is increasing and never less than its argument.
  if aR <= 0 then Exit(0);
  Lo := 0;
  Hi := aR;
  for I := 1 to 60 do
  begin
    M := (Lo + Hi) * 0.5;
    if Distort(M) < aR then Lo := M else Hi := M;
  end;
  Result := (Lo + Hi) * 0.5;
end;

function TvgViewerProfile.ScreenSize(aWindowW, aWindowH: Integer; out aW, aH: Double): Boolean;
begin
  Result := (aWindowW > 1) and (aWindowH > 0);
  aW := fScreenWidth;
  aH := fScreenHeight;
  if Result and (aH <= 0) then
    aH := aW * aWindowH / aWindowW;
end;

function TvgViewerProfile.LensMap(aView, aWindowW, aWindowH: Integer; out aMap: TvgLensMap): Boolean;
var
  SW, SH         : Double;
  CX, Up         : Double;
  Inner, Outer   : Double;

  // The furthest the eye sees on a side: the lens's limit or the screen's edge.
  function Limit(aDistance, aFov: Double): Double;
  begin
    Result := Min(Tan(DegToRad(aFov)), Distort(Max(0, aDistance) / fScreenToLensDistance));
    if Result < 0.01 then Result := 0.01;   // never an empty view
  end;

begin
  FillChar(aMap, SizeOf(aMap), 0);
  Result := ScreenSize(aWindowW, aWindowH, SW, SH);
  if not Result then exit;

  // The lens's centre, from the left and from the bottom of the screen.
  if aView = 0 then
    CX := (SW - fInterLensDistance) * 0.5
  else
    CX := (SW + fInterLensDistance) * 0.5;
  if (fLensVerticalOffset > 0) and (fScreenHeight > 0) then
    Up := fLensVerticalOffset
  else
    Up := SH * 0.5;

  aMap.ScaleX  := SW / aWindowW / fScreenToLensDistance;
  aMap.ScaleY  := SH / aWindowH / fScreenToLensDistance;
  aMap.OffsetX := -CX / fScreenToLensDistance;
  aMap.OffsetY := -(SH - Up) / fScreenToLensDistance;

  Inner := Limit(fInterLensDistance * 0.5, fFovInner);
  Outer := Limit((SW - fInterLensDistance) * 0.5, fFovOuter);
  if aView = 0 then
  begin
    aMap.Tangents.Left  := Outer;
    aMap.Tangents.Right := Inner;
  end
  else
  begin
    aMap.Tangents.Left  := Inner;
    aMap.Tangents.Right := Outer;
  end;
  aMap.Tangents.Top    := Limit(SH - Up, fFovTop);
  aMap.Tangents.Bottom := Limit(Up, fFovBottom);
end;

function TvgViewerProfile.WindowToImage(aView, aWindowW, aWindowH: Integer; aX, aY: Double;
  out aU, aV: Double): Boolean;
var
  M         : TvgLensMap;
  TX, TY, K : Double;
begin
  aU := 0; aV := 0;
  Result := LensMap(aView, aWindowW, aWindowH, M);
  if not Result then exit;
  // As StereoDistort.frag.
  TX := aX * M.ScaleX + M.OffsetX;
  TY := aY * M.ScaleY + M.OffsetY;
  K  := TX * TX + TY * TY;
  K  := 1 + K * (fDistortionK1 + K * fDistortionK2);
  aU := (TX * K + M.Tangents.Left) / M.Tangents.Width;
  aV := (TY * K + M.Tangents.Top)  / M.Tangents.Height;
  Result := (aU >= 0) and (aU <= 1) and (aV >= 0) and (aV <= 1);
end;

function TvgViewerProfile.ImageToWindow(aView, aWindowW, aWindowH: Integer; aU, aV: Double;
  out aX, aY: Double): Boolean;
var
  M            : TvgLensMap;
  QX, QY, R, K : Double;
begin
  aX := 0; aY := 0;
  Result := LensMap(aView, aWindowW, aWindowH, M);
  if not Result then exit;
  QX := aU * M.Tangents.Width  - M.Tangents.Left;
  QY := aV * M.Tangents.Height - M.Tangents.Top;
  R  := Hypot(QX, QY);
  if R > 0 then K := Undistort(R) / R else K := 1;
  aX := (QX * K - M.OffsetX) / M.ScaleX;
  aY := (QY * K - M.OffsetY) / M.ScaleY;
end;

end.
