(******************************************************************************
 *                                 vgVulkan                                  *
 ******************************************************************************
 * HUD overlay rasterizer.  CPU-side RGBA atlas: status panel + crosshair.   *
 * Blitted onto the swapchain after the scene (render or cached blit).       *
 * TvgHUDManager: the HUD's settings, TvgLinker's subcomponent Linker.HUD.   *
 ******************************************************************************)

unit Vulkan_HUD;

interface

{$INCLUDE VulkanPackage.inc}

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  PasVulkan.Math.Double,
  Vulkan_WorldAxes,
  Vulkan_Components_Camera;

const
  HUD_ATLAS_WIDTH     = 480;
  HUD_ATLAS_HEIGHT    = 176;
  HUD_PANEL_WIDTH     = 480;
  HUD_PANEL_HEIGHT    = 160;
  HUD_CROSSHAIR_SIZE  = 11;
  //The crosshair arms are inset by one pixel inside their atlas cell so the
  //dark halo that keeps them visible on a light background has somewhere to
  //go without bleeding into the panel above.
  HUD_CROSSHAIR_CELL  = HUD_CROSSHAIR_SIZE + 2;
  HUD_PANEL_MARGIN    = 8;
  HUD_CHAR_W          = 8;
  HUD_CHAR_H          = 8;
  HUD_GIZMO_MARGIN    = 40;  // gizmo centre is this far in from the right edge
  HUD_GIZMO_CY        = 40;  // gizmo centre, from the panel top
  HUD_GIZMO_LEN       = 22;  // axis arm length

type
  { What the HUD panel shows: one entry per line, and the axis gizmo.
    TvgHUDManager.Items picks them.  The panel closes up around hidden
    lines; with none shown and no gizmo only the crosshair is left. }
  TvgHUDItem = (
    hiAxisConvention,   // "HUD  axis Z-up"
    hiScreenCursor,     // cursor in window pixels
    hiWorldCursor,      // cursor in world units, on the tool manager's work plane
    hiSceneState,       // "Scene: redraw" / "Scene: blit (unchanged)"
    hiGPUTiming,        // "GPU 3.21 ms  Scene 2.90 ..." while TvgLinker.GPUTiming is on
    hiToolMode,         // the tool manager's mode, or its active tool
    hiViewMode,         // navigation (orbit/fly/walk) and projection
    hiCameraPosition,   // camera "Pos"
    hiCameraForward,    // camera "Fwd"
    hiCameraUp,         // camera "Up"
    hiCameraRight,      // camera "Rt"
    hiText,             // TvgHUDManager.Text
    hiAxisGizmo         // the X/Y/Z gizmo, top right of the panel
  );
  TvgHUDItems = set of TvgHUDItem;

const
  vgHUDAllItems     = [Low(TvgHUDItem)..High(TvgHUDItem)];
  vgHUDDefaultItems = [Low(TvgHUDItem)..High(TvgHUDItem)];

type
  TvgHUDInfo = record
    Items            : TvgHUDItems;
    Precision        : Integer;       // decimals of world values
    CursorX, CursorY : Integer;
    HasWorldCursor   : Boolean;
    WorldCursor      : TpvVector3D;
    HasToolManager   : Boolean;
    ToolModeText     : string;
    ViewModeText     : string;
    HasCamera        : Boolean;
    CameraPos        : TpvVector3D;
    CameraForward    : TpvVector3D;
    CameraUp         : TpvVector3D;
    CameraRight      : TpvVector3D;
    ExtraText        : string;
    GPUTimingText    : string;        // TvgGPUTimingStats.Summary; '' hides the line
    SceneReused      : Boolean;
    PanelOpaque      : Boolean;
    CrossHairON      : Boolean;
  end;

  //What changed in a TvgHUDManager.  hcEnabled: switched on or off.
  //hcContent: anything else that changes what is drawn.
  TvgHUDChange      = (hcEnabled, hcContent);
  TvgHUDChangeEvent = procedure(Sender: TObject; aChange: TvgHUDChange) of object;

  { The HUD's settings.  TvgLinker creates one as its subcomponent HUD, so
    they are edited in the Object Inspector under Linker.HUD and stored in
    the form with the linker.  Self-contained: it knows nothing of the
    linker, which hears of every change through OnChange and redraws.

    Items picks what the panel shows.  The live readouts (world cursor, tool
    mode, view mode) come from the linker's tool manager - see
    TvgBaseToolManager.HUDCursorWorld, HUDToolModeText and HUDViewModeText -
    so a descendant tool manager can say more. }
  TvgHUDManager = class(TComponent)
  private
    fEnabled            : Boolean;
    fText               : string;
    fPanelOpaque        : Boolean;
    fMouseMoveThreshold : Integer;
    fItems              : TvgHUDItems;
    fPrecision          : Integer;
    fOnChange           : TvgHUDChangeEvent;
    procedure SetEnabled(const Value: Boolean);
    procedure SetText(const Value: string);
    procedure SetPanelOpaque(const Value: Boolean);
    procedure SetMouseMoveThreshold(const Value: Integer);
    procedure SetItems(const Value: TvgHUDItems);
    procedure SetPrecision(const Value: Integer);
  protected
    procedure Changed(aChange: TvgHUDChange); virtual;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Assign(Source: TPersistent); override;

    //Shows or hides one item.
    procedure ShowItem(aItem: TvgHUDItem; aShow: Boolean);
    function  ItemShown(aItem: TvgHUDItem): Boolean;

    //Copies the settings the rasterizer reads into aInfo: Items, Precision,
    //Text and PanelOpaque.
    procedure FillInfo(var aInfo: TvgHUDInfo);

    //Set by the owner (TvgLinker) to hear of changes.
    property OnChange : TvgHUDChangeEvent read fOnChange write fOnChange;

  published
    property Enabled     : Boolean read fEnabled write SetEnabled default False;
    //Shown on its own line while hiText is in Items.
    property Text        : string  read fText write SetText;
    //True (default): panel/crosshair get an opaque backing so they composite
    //with a single blit each (see MouseMoveThreshold - this is what keeps
    //HUD-on redraws cheap).  False: transparent backing, letting the scene
    //show through, at the cost of falling back to one GPU blit per opaque
    //glyph run - can be hundreds of blits per redraw again.
    property PanelOpaque : Boolean read fPanelOpaque write SetPanelOpaque default True;
    //Minimum cursor movement (pixels, either axis) between HUD-triggered
    //redraws on MouseMove.  Each redraw re-rasterises and re-uploads the HUD
    //atlas and recomposites it, so redrawing on every WM_MOUSEMOVE (which
    //Windows can send on every pixel of motion) is wasteful.  0 disables
    //throttling and redraws on every move.
    property MouseMoveThreshold : Integer read fMouseMoveThreshold write SetMouseMoveThreshold default 2;
    //The lines, and the axis gizmo, the panel shows.
    property Items       : TvgHUDItems read fItems write SetItems default vgHUDDefaultItems;
    //Decimal places of world values (world cursor, camera position), 0..6.
    property Precision   : Integer read fPrecision write SetPrecision default 2;
  end;

procedure vgClearHUDInfo(out aInfo: TvgHUDInfo);
//aPanelHeight returns how tall the drawn content actually is, so the caller
//can blit just that much of the panel instead of the full HUD_PANEL_HEIGHT.
procedure vgRasterizeHUD(const aInfo: TvgHUDInfo; out aPixels: TBytes; out aPanelHeight: Integer);

implementation

type
  THudRGB = packed record
    R, G, B, A: Byte;
  end;
  PHudRGB = ^THudRGB;

const
  // 5x7 glyphs in the low 5 bits, chars 32..126.  Bit 4 = leftmost pixel.
  CFont8x8: array[0..94, 0..7] of Byte = (
    ($00,$00,$00,$00,$00,$00,$00,$00), // 32 space
    ($04,$04,$04,$04,$04,$00,$04,$00), // !
    ($0A,$0A,$00,$00,$00,$00,$00,$00), // "
    ($0A,$0A,$1F,$0A,$1F,$0A,$0A,$00), // #
    ($04,$0F,$14,$0E,$05,$1E,$04,$00), // $
    ($18,$19,$02,$04,$08,$13,$03,$00), // %
    ($08,$14,$14,$08,$15,$12,$0D,$00), // &
    ($04,$04,$00,$00,$00,$00,$00,$00), // '
    ($02,$04,$08,$08,$08,$04,$02,$00), // (
    ($08,$04,$02,$02,$02,$04,$08,$00), // )
    ($00,$04,$15,$0E,$15,$04,$00,$00), // *
    ($00,$04,$04,$1F,$04,$04,$00,$00), // +
    ($00,$00,$00,$00,$00,$04,$04,$08), // ,
    ($00,$00,$00,$1F,$00,$00,$00,$00), // -
    ($00,$00,$00,$00,$00,$00,$04,$00), // .
    ($01,$02,$02,$04,$08,$08,$10,$00), // /
    ($0E,$11,$13,$15,$19,$11,$0E,$00), // 0
    ($04,$0C,$04,$04,$04,$04,$0E,$00), // 1
    ($0E,$11,$01,$06,$08,$10,$1F,$00), // 2
    ($0E,$11,$01,$06,$01,$11,$0E,$00), // 3
    ($02,$06,$0A,$12,$1F,$02,$02,$00), // 4
    ($1F,$10,$1E,$01,$01,$11,$0E,$00), // 5
    ($06,$08,$10,$1E,$11,$11,$0E,$00), // 6
    ($1F,$01,$02,$04,$08,$08,$08,$00), // 7
    ($0E,$11,$11,$0E,$11,$11,$0E,$00), // 8
    ($0E,$11,$11,$0F,$01,$02,$0C,$00), // 9
    ($00,$00,$04,$00,$00,$04,$00,$00), // :
    ($00,$00,$04,$00,$00,$04,$04,$08), // ;
    ($02,$04,$08,$10,$08,$04,$02,$00), // <
    ($00,$00,$1F,$00,$1F,$00,$00,$00), // =
    ($08,$04,$02,$01,$02,$04,$08,$00), // >
    ($0E,$11,$01,$02,$04,$00,$04,$00), // ?
    ($0E,$11,$17,$15,$17,$10,$0E,$00), // @
    ($0E,$11,$11,$1F,$11,$11,$11,$00), // A
    ($1E,$11,$11,$1E,$11,$11,$1E,$00), // B
    ($0E,$11,$10,$10,$10,$11,$0E,$00), // C
    ($1E,$11,$11,$11,$11,$11,$1E,$00), // D
    ($1F,$10,$10,$1E,$10,$10,$1F,$00), // E
    ($1F,$10,$10,$1E,$10,$10,$10,$00), // F
    ($0E,$11,$10,$17,$11,$11,$0F,$00), // G
    ($11,$11,$11,$1F,$11,$11,$11,$00), // H
    ($0E,$04,$04,$04,$04,$04,$0E,$00), // I
    ($01,$01,$01,$01,$11,$11,$0E,$00), // J
    ($11,$12,$14,$18,$14,$12,$11,$00), // K
    ($10,$10,$10,$10,$10,$10,$1F,$00), // L
    ($11,$1B,$15,$15,$11,$11,$11,$00), // M
    ($11,$19,$15,$13,$11,$11,$11,$00), // N
    ($0E,$11,$11,$11,$11,$11,$0E,$00), // O
    ($1E,$11,$11,$1E,$10,$10,$10,$00), // P
    ($0E,$11,$11,$11,$15,$12,$0D,$00), // Q
    ($1E,$11,$11,$1E,$14,$12,$11,$00), // R
    ($0E,$11,$10,$0E,$01,$11,$0E,$00), // S
    ($1F,$04,$04,$04,$04,$04,$04,$00), // T
    ($11,$11,$11,$11,$11,$11,$0E,$00), // U
    ($11,$11,$11,$11,$11,$0A,$04,$00), // V
    ($11,$11,$11,$15,$15,$1B,$11,$00), // W
    ($11,$11,$0A,$04,$0A,$11,$11,$00), // X
    ($11,$11,$0A,$04,$04,$04,$04,$00), // Y
    ($1F,$01,$02,$04,$08,$10,$1F,$00), // Z
    ($0E,$08,$08,$08,$08,$08,$0E,$00), // [
    ($10,$08,$08,$04,$02,$02,$01,$00), // \
    ($0E,$02,$02,$02,$02,$02,$0E,$00), // ]
    ($04,$0A,$11,$00,$00,$00,$00,$00), // ^
    ($00,$00,$00,$00,$00,$00,$1F,$00), // _
    ($08,$04,$00,$00,$00,$00,$00,$00), // `
    ($00,$00,$0E,$01,$0F,$11,$0F,$00), // a
    ($10,$10,$1E,$11,$11,$11,$1E,$00), // b
    ($00,$00,$0E,$11,$10,$11,$0E,$00), // c
    ($01,$01,$0F,$11,$11,$11,$0F,$00), // d
    ($00,$00,$0E,$11,$1F,$10,$0E,$00), // e
    ($06,$08,$08,$1C,$08,$08,$08,$00), // f
    ($00,$00,$0F,$11,$11,$0F,$01,$0E), // g
    ($10,$10,$1E,$11,$11,$11,$11,$00), // h
    ($04,$00,$0C,$04,$04,$04,$0E,$00), // i
    ($02,$00,$06,$02,$02,$02,$12,$0C), // j
    ($10,$10,$12,$14,$18,$14,$12,$00), // k
    ($0C,$04,$04,$04,$04,$04,$0E,$00), // l
    ($00,$00,$1A,$15,$15,$15,$15,$00), // m
    ($00,$00,$1E,$11,$11,$11,$11,$00), // n
    ($00,$00,$0E,$11,$11,$11,$0E,$00), // o
    ($00,$00,$1E,$11,$11,$1E,$10,$10), // p
    ($00,$00,$0F,$11,$11,$0F,$01,$01), // q
    ($00,$00,$16,$19,$10,$10,$10,$00), // r
    ($00,$00,$0F,$10,$0E,$01,$1E,$00), // s
    ($08,$08,$1C,$08,$08,$08,$06,$00), // t
    ($00,$00,$11,$11,$11,$11,$0F,$00), // u
    ($00,$00,$11,$11,$11,$0A,$04,$00), // v
    ($00,$00,$11,$11,$15,$15,$0A,$00), // w
    ($00,$00,$11,$0A,$04,$0A,$11,$00), // x
    ($00,$00,$11,$11,$11,$0F,$01,$0E), // y
    ($00,$00,$1F,$02,$04,$08,$1F,$00), // z
    ($06,$08,$08,$10,$08,$08,$06,$00), // {
    ($04,$04,$04,$04,$04,$04,$04,$00), // |
    ($0C,$02,$02,$01,$02,$02,$0C,$00), // }
    ($00,$00,$08,$15,$02,$00,$00,$00)  // ~
  );

procedure vgClearHUDInfo(out aInfo: TvgHUDInfo);
begin
  //The record holds strings: zero them through the compiler, then the rest.
  aInfo.ToolModeText := '';
  aInfo.ViewModeText := '';
  aInfo.ExtraText    := '';
  aInfo.CursorX      := 0;
  aInfo.CursorY      := 0;
  aInfo.HasWorldCursor := False;
  aInfo.WorldCursor  := TpvVector3D.Create(0, 0, 0);
  aInfo.HasToolManager := False;
  aInfo.HasCamera    := False;
  aInfo.CameraPos    := TpvVector3D.Create(0, 0, 0);
  aInfo.CameraForward := TpvVector3D.Create(0, 0, 0);
  aInfo.CameraUp     := TpvVector3D.Create(0, 0, 0);
  aInfo.CameraRight  := TpvVector3D.Create(0, 0, 0);
  aInfo.SceneReused  := False;
  aInfo.PanelOpaque  := False;
  aInfo.CrossHairON  := False;
  aInfo.Items        := vgHUDDefaultItems;
  aInfo.Precision    := 2;
end;

{ TvgHUDManager }

constructor TvgHUDManager.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  fEnabled            := False;
  fPanelOpaque        := True;
  fMouseMoveThreshold := 2;
  fItems              := vgHUDDefaultItems;
  fPrecision          := 2;
end;

procedure TvgHUDManager.Assign(Source: TPersistent);
var
  Src : TvgHUDManager;
begin
  if Source is TvgHUDManager then
  begin
    Src := TvgHUDManager(Source);
    fText               := Src.fText;
    fPanelOpaque        := Src.fPanelOpaque;
    fMouseMoveThreshold := Src.fMouseMoveThreshold;
    fItems              := Src.fItems;
    fPrecision          := Src.fPrecision;
    Changed(hcContent);
    Enabled := Src.fEnabled;
  end
  else
    inherited Assign(Source);
end;

procedure TvgHUDManager.Changed(aChange: TvgHUDChange);
begin
  if Assigned(fOnChange) then
    fOnChange(Self, aChange);
end;

procedure TvgHUDManager.SetEnabled(const Value: Boolean);
begin
  if fEnabled = Value then
    Exit;
  fEnabled := Value;
  Changed(hcEnabled);
end;

procedure TvgHUDManager.SetText(const Value: string);
begin
  if fText = Value then
    Exit;
  fText := Value;
  Changed(hcContent);
end;

procedure TvgHUDManager.SetPanelOpaque(const Value: Boolean);
begin
  if fPanelOpaque = Value then
    Exit;
  fPanelOpaque := Value;
  Changed(hcContent);
end;

procedure TvgHUDManager.SetMouseMoveThreshold(const Value: Integer);
begin
  fMouseMoveThreshold := Max(0, Value);
end;

procedure TvgHUDManager.SetItems(const Value: TvgHUDItems);
begin
  if fItems = Value then
    Exit;
  fItems := Value;
  Changed(hcContent);
end;

procedure TvgHUDManager.SetPrecision(const Value: Integer);
var
  V : Integer;
begin
  V := EnsureRange(Value, 0, 6);
  if fPrecision = V then
    Exit;
  fPrecision := V;
  Changed(hcContent);
end;

procedure TvgHUDManager.ShowItem(aItem: TvgHUDItem; aShow: Boolean);
begin
  if aShow then
    Items := fItems + [aItem]
  else
    Items := fItems - [aItem];
end;

function TvgHUDManager.ItemShown(aItem: TvgHUDItem): Boolean;
begin
  Result := aItem in fItems;
end;

procedure TvgHUDManager.FillInfo(var aInfo: TvgHUDInfo);
begin
  aInfo.Items       := fItems;
  aInfo.Precision   := fPrecision;
  aInfo.ExtraText   := fText;
  aInfo.PanelOpaque := fPanelOpaque;
end;

procedure vgRasterizeHUD(const aInfo: TvgHUDInfo; out aPixels: TBytes; out aPanelHeight: Integer);
var
  W, H : Integer;

  function Pix(aX, aY: Integer): PHudRGB;
  begin
    Result := PHudRGB(@aPixels[(aY * W + aX) * 4]);
  end;

  procedure Put(aX, aY: Integer; aR, aG, aB: Byte);
  begin
    if (aX < 0) or (aY < 0) or (aX >= W) or (aY >= H) then
      Exit;
    with Pix(aX, aY)^ do
    begin
      R := aR;
      G := aG;
      B := aB;
      A := 255;
    end;
  end;

  // Opaque fill so the caller can composite a rect with a single GPU blit.
  // vkCmdBlitImage is a raw copy with no alpha blending, so a HUD atlas that
  // is mostly transparent (as this one is, glyph pixels aside) can only be
  // composited pixel-run-by-pixel-run without punching black holes through
  // the scene - which is what previously turned every HUD redraw into
  // hundreds of tiny blits.  Giving the panel/crosshair backing a solid
  // colour removes the need for that.
  procedure FillRect(aX0, aY0, aX1, aY1: Integer; aR, aG, aB: Byte);
  var
    X, Y: Integer;
  begin
    for Y := aY0 to aY1 - 1 do
      for X := aX0 to aX1 - 1 do
        Put(X, Y, aR, aG, aB);
  end;

  procedure DrawChar(aX, aY: Integer; aCh: Char; aR, aG, aB: Byte);
  var
    Idx, Row, Col, OX, OY: Integer;
    Bits: Byte;
  begin
    Idx := Ord(aCh) - 32;
    if (Idx < 0) or (Idx > 94) then
      Idx := Ord('?') - 32;
    for Row := 0 to 7 do
    begin
      Bits := CFont8x8[Idx, Row];
      for Col := 0 to 4 do
        if (Bits and (1 shl (4 - Col))) <> 0 then
          for OY := -1 to 1 do
            for OX := -1 to 1 do
              Put(aX + Col + OX, aY + Row + OY, 0, 0, 0);
    end;
    for Row := 0 to 7 do
    begin
      Bits := CFont8x8[Idx, Row];
      for Col := 0 to 4 do
        if (Bits and (1 shl (4 - Col))) <> 0 then
          Put(aX + Col, aY + Row, aR, aG, aB);
    end;
  end;

  procedure DrawText(aX, aY: Integer; const aText: string; aR, aG, aB: Byte);
  var
    I, X: Integer;
  begin
    X := aX;
    for I := 1 to Length(aText) do
    begin
      if X + HUD_CHAR_W > HUD_PANEL_WIDTH - 4 then
        Break;
      DrawChar(X, aY, aText[I], aR, aG, aB);
      Inc(X, HUD_CHAR_W);
    end;
  end;

  procedure DrawLine(aX0, aY0, aX1, aY1: Integer; aR, aG, aB: Byte);
  var
    DX, DY, SX, SY, Err, E2: Integer;
  begin
    DX := Abs(aX1 - aX0);
    DY := Abs(aY1 - aY0);
    if aX0 < aX1 then SX := 1 else SX := -1;
    if aY0 < aY1 then SY := 1 else SY := -1;
    Err := DX - DY;
    while True do
    begin
      Put(aX0, aY0, aR, aG, aB);
      if (aX0 = aX1) and (aY0 = aY1) then
        Break;
      E2 := Err * 2;
      if E2 > -DY then
      begin
        Dec(Err, DY);
        Inc(aX0, SX);
      end;
      if E2 < DX then
      begin
        Inc(Err, DX);
        Inc(aY0, SY);
      end;
    end;
  end;

  function VecText(const aPrefix: string; const aV: TpvVector3D; aDecimals: Integer): string;
  begin
    Result := Format('%s %6.*f %6.*f %6.*f',
                     [aPrefix, aDecimals, aV.X, aDecimals, aV.Y, aDecimals, aV.Z]);
  end;

  // The opaque backing goes in after the text, under it: every pixel of the
  // panel the text and gizmo left empty.  Done last because how tall the
  // panel is depends on which lines are shown.
  procedure FillBacking(aHeight: Integer; aR, aG, aB: Byte);
  var
    X, Y: Integer;
    P   : PHudRGB;
  begin
    for Y := 0 to aHeight - 1 do
      for X := 0 to HUD_PANEL_WIDTH - 1 do
      begin
        P := Pix(X, Y);
        if P^.A = 0 then
        begin
          P^.R := aR;
          P^.G := aG;
          P^.B := aB;
          P^.A := 255;
        end;
      end;
  end;

  procedure TextLine(var aY: Integer; const aText: string; aR, aG, aB: Byte; aGap: Integer = 12);
  begin
    DrawText(8, aY, aText, aR, aG, aB);
    Inc(aY, aGap);
  end;

  procedure DrawAxisGizmo;
  var
    CX, CY, Len: Integer;
    Right, Up: TpvVector3D;

    procedure Axis(const aWorld: TpvVector3D; aR, aG, aB: Byte; aLabel: Char);
    var
      SX, SY, EX, EY: Integer;
    begin
      SX := Round(aWorld.Dot(Right) * Len);
      SY := Round(-aWorld.Dot(Up) * Len);
      EX := CX + SX;
      EY := CY + SY;
      DrawLine(CX, CY, EX, EY, aR, aG, aB);
      DrawChar(EX + 1, EY - 3, aLabel, aR, aG, aB);
    end;

  begin
    CX  := HUD_PANEL_WIDTH - HUD_GIZMO_MARGIN;
    CY  := HUD_GIZMO_CY;
    Len := HUD_GIZMO_LEN;
    if aInfo.HasCamera then
    begin
      Right := aInfo.CameraRight;
      Up    := aInfo.CameraUp;
    end else
    begin
      Right := vgWorldRight;
      Up    := vgWorldUp;
    end;
    Axis(vgWorldRight,   220,  60,  60, 'X');
    Axis(vgWorldUp,       60, 200,  80, 'Y');
    Axis(vgWorldForward,  60, 120, 255, 'Z');
    Put(CX, CY, 240, 240, 240);
  end;

  procedure DrawCrosshair;
  var
    X0, Y0, C, I, OX, OY: Integer;
  begin
    X0 := 1;
    Y0 := HUD_PANEL_HEIGHT + 1;
    C  := HUD_CROSSHAIR_SIZE div 2;

    // Halo pass first, arms second - drawing them interleaved would let a
    // later arm pixel's halo paint over an earlier arm pixel.
    for I := 0 to HUD_CROSSHAIR_SIZE - 1 do
      for OY := -1 to 1 do
        for OX := -1 to 1 do
        begin
          Put(X0 + I + OX, Y0 + C + OY, 0, 0, 0);
          Put(X0 + C + OX, Y0 + I + OY, 0, 0, 0);
        end;

    for I := 0 to HUD_CROSSHAIR_SIZE - 1 do
    begin
      Put(X0 + I, Y0 + C, 255, 255, 255);
      Put(X0 + C, Y0 + I, 255, 255, 255);
    end;
    Put(X0 + C, Y0 + C, 255, 220, 80);
  end;

var
  AxisName, Line: string;
  LineY, Decs, GizmoBottom: Integer;
  Shown: TvgHUDItems;
begin
  W := HUD_ATLAS_WIDTH;
  H := HUD_ATLAS_HEIGHT;
  SetLength(aPixels, W * H * 4);
  FillChar(aPixels[0], Length(aPixels), 0);

  Shown := aInfo.Items;
  Decs  := EnsureRange(aInfo.Precision, 0, 6);
  LineY := 6;

  if hiAxisConvention in Shown then
  begin
    if vgAxisConvention = acZUp then
      AxisName := 'Z-up'
    else
      AxisName := 'Y-up';
    TextLine(LineY, 'HUD  axis ' + AxisName, 200, 210, 230);
  end;

  if hiScreenCursor in Shown then
    TextLine(LineY, Format('Cursor  %d, %d', [aInfo.CursorX, aInfo.CursorY]), 255, 220, 80);

  if hiWorldCursor in Shown then
  begin
    if aInfo.HasWorldCursor then
      Line := Format('World  %.*f, %.*f, %.*f',
                     [Decs, aInfo.WorldCursor.X, Decs, aInfo.WorldCursor.Y, Decs, aInfo.WorldCursor.Z])
    else if aInfo.HasToolManager then
      Line := 'World  (off the work plane)'
    else
      Line := 'World  (no tool manager)';
    TextLine(LineY, Line, 255, 200, 120);
  end;

  if hiSceneState in Shown then
  begin
    if aInfo.SceneReused then
      Line := 'Scene: blit (unchanged)'
    else
      Line := 'Scene: redraw';
    TextLine(LineY, Line, 180, 200, 160, 14);
  end;

  if (hiGPUTiming in Shown) and (aInfo.GPUTimingText <> '') then
    TextLine(LineY, aInfo.GPUTimingText, 230, 170, 230);

  if hiToolMode in Shown then
  begin
    if aInfo.ToolModeText <> '' then
      Line := 'Tool: ' + aInfo.ToolModeText
    else
      Line := 'Tool: (none)';
    TextLine(LineY, Line, 150, 220, 220);
  end;

  if hiViewMode in Shown then
  begin
    if aInfo.ViewModeText <> '' then
      Line := 'View: ' + aInfo.ViewModeText
    else
      Line := 'View: (none)';
    TextLine(LineY, Line, 150, 220, 220);
  end;

  if Shown * [hiCameraPosition, hiCameraForward, hiCameraUp, hiCameraRight] <> [] then
  begin
    if aInfo.HasCamera then
    begin
      if hiCameraPosition in Shown then
        TextLine(LineY, VecText('Pos', aInfo.CameraPos, Decs), 210, 210, 210);
      if hiCameraForward in Shown then
        TextLine(LineY, VecText('Fwd', aInfo.CameraForward, 2), 60, 120, 255);
      if hiCameraUp in Shown then
        TextLine(LineY, VecText('Up ', aInfo.CameraUp, 2), 60, 200, 80);
      if hiCameraRight in Shown then
        TextLine(LineY, VecText('Rt ', aInfo.CameraRight, 2), 220, 60, 60);
    end
    else
      TextLine(LineY, 'Camera: (none)', 160, 160, 160);
  end;

  if (hiText in Shown) and (aInfo.ExtraText <> '') then
    TextLine(LineY, aInfo.ExtraText, 200, 200, 140);

  if hiAxisGizmo in Shown then
    DrawAxisGizmo;

  // How tall the content actually is, so the caller blits just that much
  // instead of the full fixed-size panel.  The gizmo sits at a fixed
  // position whatever the text, so a short text block must not clip it.
  // Nothing shown at all: no panel, only the crosshair.
  if LineY > 6 then
    aPanelHeight := LineY + 2
  else
    aPanelHeight := 0;
  if hiAxisGizmo in Shown then
  begin
    GizmoBottom := HUD_GIZMO_CY + HUD_GIZMO_LEN + HUD_CHAR_H + 4;
    if aPanelHeight < GizmoBottom then
      aPanelHeight := GizmoBottom;
  end;
  if aPanelHeight > HUD_PANEL_HEIGHT then
    aPanelHeight := HUD_PANEL_HEIGHT;

  //The crosshair deliberately gets no backing in either mode - it is small
  //enough to composite as opaque spans, and a solid box following the mouse
  //around looks worse than the halo does.
  if aInfo.PanelOpaque and (aPanelHeight > 0) then
    FillBacking(aPanelHeight, 18, 22, 30);

  If aInfo.CrossHairON then
    DrawCrosshair;
end;

end.
