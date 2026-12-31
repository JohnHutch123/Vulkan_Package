unit Vulkan_WindowVCL;

interface

//{$DEFINE DEBUGDESIGN}

uses
  System.SysUtils,
  System.Types,
  System.Classes,
  System.Generics.Collections,
  System.Character,
  System.UITypes,
  WinApi.Windows,
  WinApi.MultiMon,
//  vcl.Forms,
{$IFDEF DEBUGDESIGN}
  vcl.Dialogs,
{$ENDIF}
  VCL.Graphics,
  VCL.Controls,
  WinAPI.Messages,
  Vulkan,
  PasVulkan.Types,
  PasVulkan.Framework,
  Vulkan_Components,
  Vulkan_Assert,
  Vulkan_Components_Lookups;
//  Dialogs;

Type

  TvgWindowVCL = class(TCustomControl, IvgVulkanWindow)
  private
  //  function GetSurface: TvgSurface;
  //  procedure SetSurface(const Value: TvgSurface);

//    procedure WMSize(var Message: TWMSize); message WM_SIZE;
//    procedure WMPaint(var Message: TWMPaint); message WM_PAINT;
  (*
    procedure WMCommand(var Message: TWMCommand); message WM_COMMAND;
    procedure WMNotify(var Message: TWMNotify); message WM_NOTIFY;
    procedure WMSysColorChange(var Message: TWMSysColorChange); message WM_SYSCOLORCHANGE;
    procedure WMHScroll(var Message: TWMHScroll); message WM_HSCROLL;
    procedure WMVScroll(var Message: TWMVScroll); message WM_VSCROLL;
    procedure WMCompareItem(var Message: TWMCompareItem); message WM_COMPAREITEM;
    procedure WMDeleteItem(var Message: TWMDeleteItem); message WM_DELETEITEM;
    procedure WMDrawItem(var Message: TWMDrawItem); message WM_DRAWITEM;
    procedure WMMeasureItem(var Message: TWMMeasureItem); message WM_MEASUREITEM;
    procedure WMEraseBkgnd(var Message: TWmEraseBkgnd); message WM_ERASEBKGND;
    procedure WMWindowPosChanged(var Message: TWMWindowPosChanged); message WM_WINDOWPOSCHANGED;
    procedure WMWindowPosChanging(var Message: TWMWindowPosChanging); message WM_WINDOWPOSCHANGING;
    *)
    procedure WMSize(var Message: TWMSize); message WM_SIZE;
    procedure WMMove(var Message: TWMMove); message WM_MOVE;
    // Resize settling: WM_SIZE (re)starts it, it fires ResizeDelay ms after
    // the last size change and asks the linker to rebuild.
    procedure WMTimer(var Message: TWMTimer); message WM_TIMER;
    (*
    procedure WMSetCursor(var Message: TWMSetCursor); message WM_SETCURSOR;
    procedure WMKeyDown(var Message: TWMKeyDown); message WM_KEYDOWN;
    procedure WMSysKeyDown(var Message: TWMSysKeyDown); message WM_SYSKEYDOWN;
    procedure WMKeyUp(var Message: TWMKeyUp); message WM_KEYUP;
    procedure WMSysKeyUp(var Message: TWMSysKeyUp); message WM_SYSKEYUP;
    procedure WMChar(var Message: TWMChar); message WM_CHAR;
    procedure WMSysCommand(var Message: TWMSysCommand); message WM_SYSCOMMAND;
    procedure WMCharToItem(var Message: TWMCharToItem); message WM_CHARTOITEM;
    procedure WMParentNotify(var Message: TWMParentNotify); message WM_PARENTNOTIFY;
    procedure WMVKeyToItem(var Message: TWMVKeyToItem); message WM_VKEYTOITEM;
  *)
    procedure WMDestroy(var Message: TWMDestroy); message WM_DESTROY;
  (*
    procedure WMMouseActivate(var Message: TWMMouseActivate); message WM_MOUSEACTIVATE;
    procedure WMNCCalcSize(var Message: TWMNCCalcSize); message WM_NCCALCSIZE;
    procedure WMNCDestroy(var Message: TWMNCDestroy); message WM_NCDESTROY;
    procedure WMNCHitTest(var Message: TWMNCHitTest); message WM_NCHITTEST;
    procedure WMNCPaint(var Message: TWMNCPaint); message WM_NCPAINT;
    procedure WMQueryNewPalette(var Message: TMessage); message WM_QUERYNEWPALETTE;
    procedure WMPaletteChanged(var Message: TMessage); message WM_PALETTECHANGED;
    procedure WMWinIniChange(var Message: TMessage); message WM_WININICHANGE;
    procedure WMFontChange(var Message: TMessage); message WM_FONTCHANGE;
    procedure WMTimeChange(var Message: TMessage); message WM_TIMECHANGE;
    procedure WMSetFocus(var Message: TWMSetFocus); message WM_SETFOCUS;
    procedure WMKillFocus(var Message: TWMKillFocus); message WM_KILLFOCUS;
    procedure WMIMEStartComp(var Message: TMessage); message WM_IME_STARTCOMPOSITION;
    procedure WMIMEEndComp(var Message: TMessage); message WM_IME_ENDCOMPOSITION;
    procedure WMContextMenu(var Message: TWMContextMenu); message WM_CONTEXTMENU;
    procedure WMGesture(var Message: TMessage); message WM_GESTURE;
    procedure WMGestureNotify(var Message: TWMGestureNotify); message WM_GESTURENOTIFY;
    procedure WMTabletQuerySystemGestureStatus(var Message: TMessage); message WM_TABLET_QUERYSYSTEMGESTURESTATUS;
    procedure CMChanged(var Message: TCMChanged); message CM_CHANGED;
    procedure CMChildKey(var Message: TCMChildKey); message CM_CHILDKEY;
    procedure CMDialogKey(var Message: TCMDialogKey); message CM_DIALOGKEY;
    procedure CMDialogChar(var Message: TCMDialogChar); message CM_DIALOGCHAR;
    procedure CMVisibleChanged(var Message: TMessage); message CM_VISIBLECHANGED;
    procedure CMEnabledChanged(var Message: TMessage); message CM_ENABLEDCHANGED;
    procedure CMColorChanged(var Message: TMessage); message CM_COLORCHANGED;
    procedure CMFontChanged(var Message: TMessage); message CM_FONTCHANGED;
    procedure CMBorderChanged(var Message: TMessage); message CM_BORDERCHANGED;
    procedure CMCursorChanged(var Message: TMessage); message CM_CURSORCHANGED;
    procedure CMCtl3DChanged(var Message: TMessage); message CM_CTL3DCHANGED;
    procedure CMParentCtl3DChanged(var Message: TMessage); message CM_PARENTCTL3DCHANGED;
    procedure CMParentDoubleBufferedChanged(var Message: TMessage); message CM_PARENTDOUBLEBUFFEREDCHANGED;
    procedure CMShowingChanged(var Message: TMessage); message CM_SHOWINGCHANGED;
    procedure CMShowHintChanged(var Message: TMessage); message CM_SHOWHINTCHANGED;
    procedure CMEnter(var Message: TCMEnter); message CM_ENTER;
    procedure CMExit(var Message: TCMExit); message CM_EXIT;
    procedure CMDesignHitTest(var Message: TCMDesignHitTest); message CM_DESIGNHITTEST;
    procedure CMSysColorChange(var Message: TMessage); message CM_SYSCOLORCHANGE;
    procedure CMSysFontChanged(var Message: TMessage); message CM_SYSFONTCHANGED;
    procedure CMWinIniChange(var Message: TWMWinIniChange); message CM_WININICHANGE;
    procedure CMFontChange(var Message: TMessage); message CM_FONTCHANGE;
    procedure CMTimeChange(var Message: TMessage); message CM_TIMECHANGE;
    procedure CMDrag(var Message: TCMDrag); message CM_DRAG;
    procedure CNKeyDown(var Message: TWMKeyDown); message CN_KEYDOWN;
    procedure CNKeyUp(var Message: TWMKeyUp); message CN_KEYUP;
    procedure CNChar(var Message: TWMChar); message CN_CHAR;
    procedure CNSysKeyDown(var Message: TWMKeyDown); message CN_SYSKEYDOWN;
    procedure CNSysChar(var Message: TWMChar); message CN_SYSCHAR;
    procedure CMRecreateWnd(var Message: TMessage); message CM_RECREATEWND;
    procedure CMInvalidate(var Message: TMessage); message CM_INVALIDATE;
    *)

     Procedure SetDisabled ;
     Procedure SetDesigning;
     Procedure SetEnabled(aComp:TvgBaseComponent=nil); reintroduce;    //if aComp Set then SetEnabled
     Procedure DisableParent(ToRoot:Boolean=False); Virtual;  //If ToRoot True then disable will continue up to Root (Instance)


    function GetClearColor: TColor;
    procedure SetClearColor(const Value: TColor);
    function GetLinker: TvgLinker;
    procedure SetLinker(const Value: TvgLinker);
    function GetActive: Boolean;
    procedure SetActive(const Value: Boolean);

  protected

    fVulkanActive : Boolean;
    fLinker       : TvgLinker;

    fWinReady     : Boolean;
    fClearColor   : TColor;

    fDesignNavigation : Boolean;

    fMouseCapture : Boolean;  ///If true then when Button DOWN then all mouse moves are ssent to this window.  Release on Mouse Up
    ///  //default TRUE;

    // Captured-drag state.  While any button is held the window owns the
    // mouse and reports positions in screen space, converted back to
    // client-relative coordinates that may run outside the client area.
    // When the cursor reaches the edge of the monitor it is wrapped to the
    // opposite edge and fWrapOffset absorbs the jump, so the coordinates the
    // Linker sees keep moving smoothly and a drag (orbit) is unbounded.
    fCaptureButtons : set of TMouseButton;
    fWrapOffset     : TPoint;

    function  CapturedClientPos: TPoint;
    procedure WrapCursorAtScreenEdge;
    procedure EndCapture;
    procedure WMCaptureChanged(var Message: TMessage); message WM_CAPTURECHANGED;

    // Keys reach the tool manager (TvgLinker.KeyDown) while this window has
    // focus - which a click on it gives it.  Asks for every key, so Escape
    // and Enter come here rather than to the form's cancel/default button.
    procedure WMGetDlgCode(var Message: TWMGetDlgCode); message WM_GETDLGCODE;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    // Releases too, so a held key (first-person movement) knows to stop.
    procedure KeyUp(var Key: Word; Shift: TShiftState); override;
    // Losing focus - another control, another application - means the key
    // releases go elsewhere: the tool manager drops its held keys.
    procedure WMKillFocusVG(var Message: TWMKillFocus); message WM_KILLFOCUS;

    // The form designer keeps the mouse unless a control answers this with
    // 1 for the point.  See DesignNavigation.
    procedure CMDesignHitTestVG(var Message: TCMDesignHitTest); message CM_DESIGNHITTEST;
    // True when, in the form designer, the mouse goes to the tool manager.
    function  DesignNavigating: Boolean;

   procedure Notification(AComponent: TComponent; Operation: TOperation); override;

    procedure CreateParams(var Params: TCreateParams); override;

    procedure CreateHandle; override;
    procedure DestroyHandle; override;


  public
    constructor Create(AOwner: TComponent); Override;
    destructor Destroy; override;

{$if defined(Android)}
    Procedure SurfaceWinPlatformCallback(Var aWindow:PVkAndroidANativeWindow);
{$ifend}
{$if defined(Wayland) and defined(Unix)}
    Procedure SurfaceWinPlatformCallback(var aDisplay:PVkWaylandDisplay;var aSurface:PVkWaylandSurface );
{$ifend}
{$if defined(Win32) or defined(Win64)}
    Procedure SurfaceWinPlatformCallback(var aWinInstance : TVkHWND;Var aModInstance : TVkHINSTANCE);
{$ifend}
{$if defined(XCB) and defined(Unix)}
    Procedure SurfaceWinPlatformCallback(Var aConnection:PVkXCBConnection; Var aWindow:TVkXCBWindow);
{$ifend}
{$if defined(XLIB) and defined(Unix)}
    Procedure SurfaceWinPlatformCallback(Var aDisplay:PVkXLIBDisplay; Var aWindow:TVkXLIBWindow);
{$ifend}
{$if defined(MoltenVK_IOS) and defined(Darwin)}
    Procedure SurfaceWinPlatformCallback(Var aView:PVkVoid );
{$ifend}
{$if defined(MoltenVK_MacOS) and defined(Darwin)}
    Procedure SurfaceWinPlatformCallback(Var aView:PVkVoid );
{$ifend}

    Procedure Paint ; Override;

    function MouseActivate(Button: TMouseButton; Shift: TShiftState; X, Y: Integer; HitTest: Integer): TMouseActivate; Override;

    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); Override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); Override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState;     X, Y: Integer); Override;

//Interface calls
    Procedure vgWindowSizeCallback(var WinWidth, WinHeight : TpvUInt32);  //pixels
    Procedure vgWindowInvalidate( DoPaint:Boolean);
    Procedure vgWindowBackgroundColor(Var aColor:TVkClearValue);
    Function  vgWindowGetSurface(var aSurface :TVkSurfaceKHR):Boolean;

    Function vgCrossHairON :Boolean;

  published
    Property Active     : Boolean read GetActive write SetActive stored false;  //don't store this value
    Property Align ;
    Property Color;
    Property ClearColor : TColor read GetClearColor Write SetClearColor;
    Property VulkanLink : TvgLinker read GetLinker write SetLinker ;

    { True: in the form designer, while Vulkan is active and the linker has
      a tool manager, the mouse in this window orbits, pans and dollies the
      camera (the tool manager's OrbitButton / PanButton / DollyButton)
      instead of going to the designer.  Only navigation: nothing is
      selected or edited at design time.  The camera is not stored in the
      form, so moving it does not mark the form modified.  While it is on,
      select the window in the Structure view or Object Inspector, or
      deactivate first.  Wheel and keys still go to the designer.  Inactive,
      the designer behaves as usual.  Default True. }
    Property DesignNavigation : Boolean read fDesignNavigation write fDesignNavigation default True;
  end;

implementation

Const
  vgResizeTimerID = $5647;   //'VG' - WM_TIMER id for resize settling


{ TvgSurfaceVCL }

constructor TvgWindowVCL.Create(AOwner: TComponent);

begin
  inherited;

  fClearColor :=   0;  //black
  fMouseCapture := True;
  fDesignNavigation := True;
  // Capture is managed here (see MouseDown/MouseUp) for every button.  VCL's
  // own left-button capture would release it on left-up before MouseUp runs,
  // cutting short drags that still hold another button.
  ControlStyle := ControlStyle - [csCaptureMouse];

  // Focusable, so keys reach the tool manager.
  TabStop := True;
end;

function TvgWindowVCL.DesignNavigating: Boolean;
begin
  Result := fDesignNavigation and
            (csDesigning in ComponentState) and
            assigned(fLinker) and fLinker.Active and
            assigned(fLinker.ToolManager);
end;

procedure TvgWindowVCL.CMDesignHitTestVG(var Message: TCMDesignHitTest);
begin
  //a drag already under way keeps the mouse until its last button is up
  If DesignNavigating or (fCaptureButtons <> []) then
    Message.Result := 1
  else
    Message.Result := 0;
end;

procedure TvgWindowVCL.WMGetDlgCode(var Message: TWMGetDlgCode);
begin
  inherited;
  Message.Result := Message.Result or DLGC_WANTARROWS or DLGC_WANTALLKEYS;
end;

procedure TvgWindowVCL.KeyDown(var Key: Word; Shift: TShiftState);
begin
  // VCL virtual-key codes are the VGK_* codes the tool manager expects.
  If assigned(fLinker) and fLinker.KeyDown(Key, Shift) then
    Key := 0;    // used: the form does not see it

  inherited KeyDown(Key, Shift);
end;

procedure TvgWindowVCL.KeyUp(var Key: Word; Shift: TShiftState);
begin
  If assigned(fLinker) and fLinker.KeyUp(Key, Shift) then
    Key := 0;

  inherited KeyUp(Key, Shift);
end;

procedure TvgWindowVCL.WMKillFocusVG(var Message: TWMKillFocus);
begin
  inherited;
  If assigned(fLinker) then
    fLinker.FocusLost;
end;

procedure TvgWindowVCL.CreateHandle;
begin
  inherited;   //important;

  fWinReady := True;

  If assigned(fLinker) then
  Begin
    fLinker.WindowReady        :=True;
    fLinker.NeedSurfaceRebuild := True;
    fLinker.FlagSwapChainRebuild;
  End;


end;

procedure TvgWindowVCL.CreateParams(var Params: TCreateParams);
begin
  inherited;

   //added to what VCL sets (visibility, enabled state, bidi ...), not instead of it
   Params.Style  :=Params.Style or
                   WS_CHILD or
                   WS_CLIPCHILDREN or
                   WS_CLIPSIBLINGS or
                   WS_GROUP or
                   WS_TABSTOP;

   Params.ExStyle:=Params.ExStyle or
                   WS_EX_WINDOWEDGE;

   Params.WindowClass.style:=CS_VREDRAW +
                             CS_HREDRAW +
                             CS_DBLCLKS +
                             CS_OWNDC;


end;

destructor TvgWindowVCL.Destroy;
begin

  If assigned(fLinker) then
  Begin
    fLinker.WindowIntf := Nil;
    fLinker            := nil;
  End;

  fWinReady := False;

  inherited;
end;

procedure TvgWindowVCL.DestroyHandle;
begin
  If HandleAllocated then
    KillTimer(Handle, vgResizeTimerID);

  If assigned(fLinker) then
  Begin
    fLinker.WindowReady        :=False;
    fLinker.NeedSurfaceRebuild := False;
  End;

  inherited;
end;

procedure TvgWindowVCL.DisableParent(ToRoot:Boolean=False);
begin
  If assigned(fLinker) and fLinker.Active then
     fLinker.disableParent(ToRoot);
end;

function TvgWindowVCL.GetActive: Boolean;
begin
   //the window is live when its linker is, however the session was started:
   //fVulkanActive only followed this window's own Active
   Result:= assigned(fLinker) and fLinker.Active;
end;

function TvgWindowVCL.GetClearColor: TColor;
begin
  Result:= fClearColor;
end;

function TvgWindowVCL.GetLinker: TvgLinker;
begin
  Result := fLinker;
end;

function TvgWindowVCL.MouseActivate(Button: TMouseButton; Shift: TShiftState; X, Y, HitTest: Integer): TMouseActivate;
begin
  Result := inherited MouseActivate(Button, Shift, X, Y, HitTest);
end;

function TvgWindowVCL.CapturedClientPos: TPoint;
// Current cursor position, read in screen space and made client-relative,
// plus the wrap offset.  Reading the cursor directly (rather than trusting
// the message's packed 16-bit coordinates) keeps it consistent with the
// wrap performed in WrapCursorAtScreenEdge, even for messages that were
// queued before the cursor jumped.
begin
  GetCursorPos(Result);
  Result := ScreenToClient(Result);
  Inc(Result.X, fWrapOffset.X);
  Inc(Result.Y, fWrapOffset.Y);
end;

procedure TvgWindowVCL.WrapCursorAtScreenEdge;
// When the cursor touches an outer edge of its monitor (one with no other
// monitor beyond it) move it to the opposite edge and record the jump in
// fWrapOffset.  The next CapturedClientPos then reports the same virtual
// position as before the jump, so the drag sees no discontinuity.
const
  EDGE   = 1;   // pixels from the edge that count as "at the edge"
  MARGIN = 8;   // pixels inside the opposite edge to land on
var
  Pt, NewPt : TPoint;
  Mon       : HMONITOR;
  MI        : TMonitorInfo;
  R         : TRect;

  function NoMonitorAt(aX, aY: Integer): Boolean;
  begin
    Result := MonitorFromPoint(Point(aX, aY), MONITOR_DEFAULTTONULL) = 0;
  end;

begin
  GetCursorPos(Pt);
  Mon := MonitorFromPoint(Pt, MONITOR_DEFAULTTONEAREST);
  MI.cbSize := SizeOf(MI);
  If not GetMonitorInfo(Mon, @MI) then exit;
  R := MI.rcMonitor;

  NewPt := Pt;

  If (Pt.X <= R.Left + EDGE) and NoMonitorAt(R.Left - 1, Pt.Y) then
    NewPt.X := R.Right - 1 - MARGIN
  else
  If (Pt.X >= R.Right - 1 - EDGE) and NoMonitorAt(R.Right, Pt.Y) then
    NewPt.X := R.Left + MARGIN;

  If (Pt.Y <= R.Top + EDGE) and NoMonitorAt(Pt.X, R.Top - 1) then
    NewPt.Y := R.Bottom - 1 - MARGIN
  else
  If (Pt.Y >= R.Bottom - 1 - EDGE) and NoMonitorAt(Pt.X, R.Bottom) then
    NewPt.Y := R.Top + MARGIN;

  If (NewPt.X = Pt.X) and (NewPt.Y = Pt.Y) then exit;

  SetCursorPos(NewPt.X, NewPt.Y);
  // Windows may clip the request; use where the cursor actually landed.
  GetCursorPos(NewPt);

  Inc(fWrapOffset.X, Pt.X - NewPt.X);
  Inc(fWrapOffset.Y, Pt.Y - NewPt.Y);
end;

procedure TvgWindowVCL.EndCapture;
begin
  fCaptureButtons := [];
  fWrapOffset     := Point(0, 0);
  If GetCapture = Handle then
    ReleaseCapture;
end;

procedure TvgWindowVCL.WMCaptureChanged(var Message: TMessage);
// Capture taken away mid-drag (Alt+Tab, a modal dialog, another window
// calling SetCapture).  No MouseUp will arrive, so release the held buttons
// here; otherwise the ToolManager would keep treating hover as a drag.
  var B : TMouseButton;
      P : TPoint;
begin
  inherited;

  If fCaptureButtons = [] then exit;
  If HWND(Message.LParam) = Handle then exit;

  P := CapturedClientPos;
  If assigned(fLinker) then
    For B in fCaptureButtons do
      Case B of
        mbLeft   : fLinker.MouseUp(vgmbLeft,   [], P.X, P.Y);
        mbMiddle : fLinker.MouseUp(vgmbMiddle, [], P.X, P.Y);
        mbRight  : fLinker.MouseUp(vgmbRight,  [], P.X, P.Y);
      End;

  fCaptureButtons := [];
  fWrapOffset     := Point(0, 0);
end;

procedure TvgWindowVCL.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
  var P : TPoint;
begin
  inherited;

  If not assigned(fLinker) then exit;

  // A click gives the window focus, so the keys that follow go to its tools.
  // Not in the form designer: keys go to the designer there.
  If not (csDesigning in ComponentState) and CanFocus and not Focused then
    SetFocus;

  If fMouseCapture then
  Begin
    If fCaptureButtons = [] then
    Begin
      // First button of a drag: take the mouse and start a fresh wrap offset.
      fWrapOffset := Point(0, 0);
      SetCapture(Handle);
    End
    else
    Begin
      // Extra button during a drag: report it in the drag's (possibly
      // wrapped) coordinates so the ToolManager's last position stays valid.
      P := CapturedClientPos;
      X := P.X;
      Y := P.Y;
    End;
    Include(fCaptureButtons, Button);
  End;

  Case Button of
     mbLeft   :fLinker.MouseDown(vgmbLeft, Shift, X, Y);
     mbMiddle :fLinker.MouseDown(vgmbMiddle, Shift, X, Y);
     mbRight  :fLinker.MouseDown(vgmbRight, Shift, X, Y);

  End;

//    TvgMouseButton  = ( vgmbLeft, vgmbRight, vgmbMiddle );

end;

procedure TvgWindowVCL.MouseMove(Shift: TShiftState; X, Y: Integer);
  var P : TPoint;
begin
  inherited;

  If not assigned(fLinker) then exit;

  If fCaptureButtons <> [] then
  Begin
    // Captured drag: work in screen space so the position stays valid
    // outside the client area, then wrap at the monitor edge.
    P := CapturedClientPos;
    fLinker.MouseMove(Shift, P.X, P.Y);
    WrapCursorAtScreenEdge;
  End
  else
    fLinker.MouseMove(Shift, X, Y);

end;

procedure TvgWindowVCL.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
  var P : TPoint;
begin
  inherited;

  // Report the release at the same (possibly wrapped) position the drag
  // was last reported at, so the ToolManager sees a consistent end point.
  If fCaptureButtons <> [] then
  Begin
    P := CapturedClientPos;
    X := P.X;
    Y := P.Y;
  End;

  If assigned(fLinker) then
  begin
    Case Button of
      mbLeft   : fLinker.MouseUp(vgmbLeft, Shift, X, Y);
      mbMiddle : fLinker.MouseUp(vgmbMiddle, Shift, X, Y);
      mbRight  : fLinker.MouseUp(vgmbRight, Shift, X, Y);
    End;
  end;

  // Keep capture until the last held button is released.
  Exclude(fCaptureButtons, Button);
  If fCaptureButtons = [] then
    EndCapture;
end;

procedure TvgWindowVCL.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(aComponent, Operation);

  CustomAssert(assigned(aComponent),'aComponent not assigned',self);

  Case Operation of
     opInsert : Begin
                  If not vgLinkable(aComponent) then exit;   //still being constructed: told again once it is

                  //designer convenience: a linker dropped on the form joins an
                  //unlinked window.  Never while a form loads (the stored
                  //VulkanLink, or none, is what counts) nor at run time.
                  If (aComponent is TvgLinker) and Not assigned(fLinker) and
                     (csDesigning in ComponentState) and
                     not (csLoading in ComponentState) and
                     not (assigned(Owner) and (csLoading in Owner.ComponentState)) then
                  Begin
                    SetLinker(TvgLinker(aComponent));
                  end;
                End;

     opRemove : Begin

                  If (aComponent is TvgLinker) and assigned(fLinker) and (TvgLinker(aComponent)=fLinker)  then
                  Begin
                      fLinker := nil;
                    //  ShowMessage('Remove Notification to Window from WinLink');
                  End;
                end;
  end;
end;

procedure TvgWindowVCL.Paint;
  var B: Boolean;
begin
    //canvas MAY BE available to draw AFTER Vulkan
    //NVIDEA yes
    //INTEL NO

  If assigned(fLinker) and (fLinker.Active) then
  Begin
     B:= True;
     fLinker.TriggerWindowRepaint ;
  end else
     B:= False;

  If B  then
  Begin
   //Canvas.TextOut(50,50,'Enabled');

  End else
  Begin
    Canvas.Pen.Width:=2;
    Canvas.Rectangle(2,2,Width-2,Height-2) ;
  End;
 (*

 // Canvas.Pen.Color:=clRed;
  Canvas.Pen.Width:=1;
  Canvas.MoveTo(0,0);
  Canvas.LineTo(100,100);
  *)
end;

procedure TvgWindowVCL.SetActive(const Value: Boolean);
begin

  If GetActive=Value then exit;
  fVulkanActive := False;
  If not HandleAllocated then exit;

  fVulkanActive := Value;

  If fVulkanActive then
    SetEnabled
  else
    SetDisabled;

end;

procedure TvgWindowVCL.SetClearColor(const Value: TColor);
begin
  if fClearColor = Value then exit;
  fClearColor := Value;

  //live: the render pass and background-dependent stores follow it
  if assigned(fLinker) then
    fLinker.BackgroundColorChanged;
end;

procedure TvgWindowVCL.SetDesigning;
begin

end;

procedure TvgWindowVCL.SetDisabled;
begin
  fVulkanActive := False;

  If assigned(fLinker) and fLinker.Active and NOT fLinker.StateChanging then
  Begin
    fLinker.DisableParent(False);
    EXit;
  End;
//  vgWindowInvalidate(True);
end;

procedure TvgWindowVCL.SetEnabled(aComp:TvgBaseComponent=nil);
begin
  fVulkanActive:=False;
  If not assigned(fLinker) then exit;

  If assigned(fLinker) and
    assigned(fLinker.ScreenDevice) and
    assigned(fLinker.ScreenDevice.Instance) and
    NOT (fLinker.ScreenDevice.Instance.Active) then
  Begin
    fLinker.ScreenDevice.Instance.Active := True;
    exit;
  end;

  fVulkanActive := True;
  vgWindowInvalidate(True);
end;

procedure TvgWindowVCL.SetLinker(const Value: TvgLinker);
  Var OldLinker : TvgLinker;
begin
  If fLinker=Value then exit;
  If assigned( fLinker) then
  Begin
     OldLinker := fLinker;
     fLinker   := Nil;
     OldLinker.RemoveFreeNotification(self);

     //release the old linker too, or two linkers present to this window.
     //fLinker is already nil, so the linker does not call back.  Not while
     //the linker is being freed: its destructor is what called us, has
     //freed its surface already, and clears WindowIntf itself.
     If not (csDestroying in OldLinker.ComponentState) and
        (OldLinker.WindowIntf = IvgVulkanWindow(self)) then
        OldLinker.WindowIntf := nil;
  End;

  fLinker := Value;
 Try
  If assigned(fLinker) then
  Begin

     If (fLinker.WindowIntf<>IvgVulkanWindow(self))  then
         fLinker.WindowIntf := Self;

     If fLinker.Active then
     Begin
       fLinker.WindowReady        := True;
       fLinker.NeedSurfaceRebuild := True;
       fLinker.FlagSwapChainRebuild;
     end;

     fLinker.FreeNotification(self);
  End;
 Except
   //leave nothing half linked, and let the caller see why
   OldLinker := fLinker;
   fLinker   := nil;
   If assigned(OldLinker) and (OldLinker.WindowIntf = IvgVulkanWindow(self)) then
      OldLinker.WindowIntf := nil;
   raise;
 End;
end;

procedure TvgWindowVCL.vgWindowSizeCallback(var WinWidth, WinHeight: TpvUInt32);
begin
   WinWidth  := Width  ;
   WinHeight := Height ;
end;

function TvgWindowVCL.vgCrossHairON: Boolean;
begin
  Result := (Cursor = crNone ) ;
end;

procedure TvgWindowVCL.vgWindowBackgroundColor(var aColor: TVkClearValue);
  Var C : TColorRef;
begin
  //system colours (clBtnFace ...) resolve to RGB; Vulkan wants 0..1 per channel
  C:= ColorToRGB(fClearColor);

  aColor.color.float32[0]:=GetRValue(C) / 255;
  aColor.color.float32[1]:=GetGValue(C) / 255;
  aColor.color.float32[2]:=GetBValue(C) / 255;
  aColor.color.float32[3]:=1.0;

end;

function TvgWindowVCL.vgWindowGetSurface(var aSurface: TVkSurfaceKHR): Boolean;
begin
  Result:=False;
end;

procedure TvgWindowVCL.vgWindowInvalidate( DoPaint:Boolean);
begin

  Invalidate;
  If DoPaint then
    Update;

end;

procedure TvgWindowVCL.WMDestroy(var Message: TWMDestroy);
begin
  //The handle is going - the form is closing, or the window is being
  //recreated (new parent ...).  The surface made on it is no longer valid,
  //so the session stops.  The link itself stays: CreateHandle reconnects a
  //recreated window, and Destroy drops the link when the window is freed.
  If assigned(fLinker) then
  Begin
    If fLinker.Active then
       Self.DisableParent(True);
    fLinker.WindowReady := False;
  End;

  inherited;
end;

procedure TvgWindowVCL.WMMove(var Message: TWMMove);
begin
  Inherited;

  If (csDesigning in self.ComponentState) then
  Begin
     DisableParent(True);
{$IFDEF DEBUGDESIGN}
     ShowMessage('Window Moved in Design State');
{$ENDIF}
  end;
end;

procedure TvgWindowVCL.WMSize(var Message: TWMSize);
begin
  Inherited;

  If (csDesigning in self.ComponentState) then
  Begin
     DisableParent(True);
{$IFDEF DEBUGDESIGN}
     ShowMessage('Window resized in Design State');
{$ENDIF}
  end else
  If assigned(fLinker) and fLinker.Active then
  Begin
    fLinker.WindowResized;
    //one rebuild when the size settles, not one per step of a drag;
    //SetTimer with the same id restarts the count
    If fLinker.ResizePending then
      SetTimer(Handle, vgResizeTimerID, Cardinal(fLinker.ResizeDelay), nil);
  End;

end;

procedure TvgWindowVCL.WMTimer(var Message: TWMTimer);
begin
  If Message.TimerID <> vgResizeTimerID then
  Begin
    inherited;
    exit;
  End;

  //False: the frame is still being dragged - keep the timer and ask again
  If not assigned(fLinker) or fLinker.WindowResizeSettled then
    KillTimer(Handle, vgResizeTimerID);
  Message.Result := 0;
end;

{$if defined(Android)}
Procedure TvgWindowVCL.SurfaceWinPlatformCallback(Var aWindow:PVkAndroidANativeWindow);
    Begin
      aWindow:=0;
    end;
{$ifend}
{$if defined(Wayland) and defined(Unix)}
Procedure TvgWindowVCL.SurfaceWinPlatformCallback(var aDisplay:PVkWaylandDisplay;var aSurface:PVkWaylandSurface );
    Begin
      aDisplay:=0;
      aSurface:=0;
    end;
{$ifend}
{$if defined(Win32) or defined(Win64)}
Procedure TvgWindowVCL.SurfaceWinPlatformCallback(var aWinInstance : TVkHWND;Var aModInstance : TVkHINSTANCE);
    Begin
      aWinInstance:= Handle;   //calls handleneeded
      aModInstance:= HInstance;
    end;
{$ifend}
{$if defined(XCB) and defined(Unix)}
Procedure TvgWindowVCL.SurfaceWinPlatformCallback(Var aConnection:PVkXCBConnection; Var aWindow:TVkXCBWindow);
    Begin
      aConnection:=0;
      aWindow:=0;
    end;
{$ifend}
{$if defined(XLIB) and defined(Unix)}
Procedure TvgWindowVCL.SurfaceWinPlatformCallback(Var aDisplay:PVkXLIBDisplay; Var aWindow:TVkXLIBWindow);
    Begin
      aDisplay:=0;
      aWindow:=0;
    end;
{$ifend}
{$if defined(MoltenVK_IOS) and defined(Darwin)}
Procedure TvgWindowVCL.SurfaceWinPlatformCallback(Var aView:PVkVoid );
    Begin
      aView:=0;
    end;
{$ifend}
{$if defined(MoltenVK_MacOS) and defined(Darwin)}
Procedure TvgWindowVCL.SurfaceWinPlatformCallback(Var aView:PVkVoid );
    Begin
      aView:=0;
    end;
{$ifend}


end.
