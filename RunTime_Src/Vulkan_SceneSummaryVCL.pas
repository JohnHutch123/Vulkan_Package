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

{ Scene Summary dialog (VCL).

  Shows vgBuildSceneSummary's tree for a TvgScene: the tree on the left, the
  selected node's properties on the right and, for a texture, its image
  underneath.  Read only.

    Detail     Overview / Standard / Full (Vulkan_SceneSummary)
    Refresh    builds the tree again from the scene as it is now
    Expand All opens every branch except object pages
    Copy       the selected branch as text, to the clipboard
    Save Image the selected texture's original bytes, to a file

  In the IDE: right-click a TvgScene or a scene loader > Scene Summary...
  (VulkanPkg_DataModuleReg).  In an application:

      uses Vulkan_SceneSummaryVCL;
      vgShowSceneSummary(MyScene);                 //modal
      vgShowSceneSummary(MyScene, nil, False);     //modeless, frees itself

  The form follows its scene: if the scene is freed, the tree is cleared.
  After the scene changes, press Refresh - the tree holds references into
  the scene and is not updated by itself.

  Built in code (no .dfm), so the unit is all there is to deploy. }

unit Vulkan_SceneSummaryVCL;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.ComCtrls,
  Vcl.ExtCtrls,
  Vcl.StdCtrls,
  Vcl.Dialogs,
  Vcl.Clipbrd,
  Vulkan_Components_Scene_Renderer,
  Vulkan_Components_TextureInspector,
  Vulkan_SceneSummary;

type
  TvgSceneSummaryForm = class(TForm)
  private
    fScene      : TvgScene;
    fLoader     : TvgSceneLoaderStorer;
    fRoot       : TvgSummaryNode;
    fDetail     : TvgSummaryDetail;
    fStamp      : Integer;            // bumped by every rebuild
    fFreeOnClose: Boolean;

    fTop        : TPanel;
    fDetailBox  : TComboBox;
    fRefreshBtn : TButton;
    fExpandBtn  : TButton;
    fCopyBtn    : TButton;
    fSaveBtn    : TButton;
    fTree       : TTreeView;
    fSplitter   : TSplitter;
    fRight      : TPanel;
    fProps      : TListView;
    fImageSplit : TSplitter;
    fImagePanel : TPanel;
    fImageInfo  : TLabel;
    fFitBox     : TCheckBox;
    fScroll     : TScrollBox;
    fImage      : TImage;
    fStatus     : TStatusBar;
    fSaveDialog : TSaveDialog;

    procedure BuildControls;
    procedure SetScene(aScene: TvgScene);
    procedure SetLoader(aLoader: TvgSceneLoaderStorer);
    procedure SetDetail(aValue: TvgSummaryDetail);

    procedure ClearView;
    procedure FillChildren(aTreeNode: TTreeNode; aNode: TvgSummaryNode; aFrom: Integer = 0);
    function  AddTreeNode(aParent: TTreeNode; aNode: TvgSummaryNode): TTreeNode;
    procedure LoadNextPage(aMoreItem: TTreeNode);
    procedure ShowNode(aNode: TvgSummaryNode);
    procedure ShowImage(aNode: TvgSummaryNode);
    procedure ApplyFit;
    procedure UpdateStatus;

    procedure TreeExpanding(Sender: TObject; Node: TTreeNode; var AllowExpansion: Boolean);
    procedure TreeChange(Sender: TObject; Node: TTreeNode);
    procedure TreeDblClick(Sender: TObject);
    procedure DetailChange(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure ExpandClick(Sender: TObject);
    procedure CopyClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure FitClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    { AOwner may be nil.  aLoader, when given, adds its Loaded By branch. }
    constructor CreateFor(AOwner: TComponent; aScene: TvgScene;
                          aLoader: TvgSceneLoaderStorer = nil;
                          aDetail: TvgSummaryDetail = sdStandard);
    destructor Destroy; override;

    { Builds the tree again from the scene. }
    procedure Rebuild;

    { The selected node's summary node; nil for none. }
    function SelectedNode: TvgSummaryNode;

    property Scene  : TvgScene read fScene write SetScene;
    property Loader : TvgSceneLoaderStorer read fLoader write SetLoader;
    property Detail : TvgSummaryDetail read fDetail write SetDetail;
    { The summary shown; rebuilt by Rebuild, nil once the scene is freed. }
    property Root   : TvgSummaryNode read fRoot;
    property Tree   : TTreeView read fTree;
    property PropertyList : TListView read fProps;
    { Free the form when it closes (set by a modeless vgShowSceneSummary). }
    property FreeOnClose : Boolean read fFreeOnClose write fFreeOnClose;
  end;

{ Shows the summary of aScene.  Modal: returns when it is closed.  Modeless:
  returns the form at once, which frees itself when closed (nil for modal). }
function vgShowSceneSummary(aScene: TvgScene; aLoader: TvgSceneLoaderStorer = nil;
                            aModal: Boolean = True;
                            aDetail: TvgSummaryDetail = sdStandard): TvgSceneSummaryForm;

{ Largest side, in pixels, a texture is decoded at for the viewer: bigger
  images are shrunk while they are decoded, so an 8192 texture does not
  need hundreds of megabytes in the 32-bit IDE. }
var
  vgSummaryPreviewSize : Integer = 2048;

{ Decodes an encoded image (PNG, JPEG, BMP, GIF, TIFF, ICO, WebP, DDS where
  Windows has the codec) into aBitmap, shrunk to aMaxSize.  aStream is read
  from its start and left where it was.  False when it cannot be decoded. }
function vgSummaryDecodeImage(aStream: TStream; aMaxSize: Integer; aBitmap: TBitmap): Boolean;

implementation

const
  cDetailNames : array[TvgSummaryDetail] of string = ('Overview', 'Standard', 'Full');

{ --------------------------------------------------------------------------
  Image decoding
  -------------------------------------------------------------------------- }

function vgSummaryDecodeImage(aStream: TStream; aMaxSize: Integer; aBitmap: TBitmap): Boolean;
  Var Buf    : TMemoryStream;
      OldPos : Int64;
      W, H   : Integer;
      Pixels : TBytes;
      Y, X   : Integer;
      Src    : PByte;
      Dst    : PByte;
      WIC    : TWICImage;
begin
  Result := False;
  If not assigned(aStream) or not assigned(aBitmap) or (aStream.Size = 0) then exit;

  Buf    := TMemoryStream.Create;
  OldPos := aStream.Position;
  try
    aStream.Position := 0;
    Buf.CopyFrom(aStream, aStream.Size);
    aStream.Position := OldPos;

    //too big: let WIC shrink it while it decodes
    Buf.Position := 0;
    If (aMaxSize > 0) and vgDecodeTextureScaled(Buf, aMaxSize, W, H, Pixels) and
       (W > 0) and (H > 0) and (Length(Pixels) >= W * H * 4) then
    Begin
      aBitmap.PixelFormat := pf32bit;
      aBitmap.SetSize(W, H);
      For Y := 0 to H - 1 do
      Begin
        Src := @Pixels[Y * W * 4];
        Dst := aBitmap.ScanLine[Y];
        For X := 0 to W - 1 do
        Begin
          //RGBA to the bitmap's BGRA
          Dst[0] := Src[2];
          Dst[1] := Src[1];
          Dst[2] := Src[0];
          Dst[3] := Src[3];
          Inc(Src, 4);
          Inc(Dst, 4);
        End;
      End;
      exit(True);
    End;

    //fits: decode as it is
    Buf.Position := 0;
    WIC := TWICImage.Create;
    try
      Try
        WIC.LoadFromStream(Buf);
        Result := (WIC.Width > 0) and (WIC.Height > 0);
        If Result then
        Begin
          aBitmap.PixelFormat := pf24bit;
          aBitmap.SetSize(WIC.Width, WIC.Height);
          aBitmap.Canvas.Brush.Color := clWhite;
          aBitmap.Canvas.FillRect(Rect(0, 0, WIC.Width, WIC.Height));
          aBitmap.Canvas.Draw(0, 0, WIC);
        End;
      Except
        Result := False;
      End;
    finally
      WIC.Free;
    end;
  finally
    Buf.Free;
  end;
end;

{ --------------------------------------------------------------------------
  TvgSceneSummaryForm
  -------------------------------------------------------------------------- }

constructor TvgSceneSummaryForm.CreateFor(AOwner: TComponent; aScene: TvgScene;
                                          aLoader: TvgSceneLoaderStorer;
                                          aDetail: TvgSummaryDetail);
begin
  inherited CreateNew(AOwner);
  fDetail := aDetail;
  BuildControls;
  SetLoader(aLoader);
  SetScene(aScene);   //rebuilds
  If not assigned(aScene) then
    Rebuild;          //shows "(no scene)"
end;

destructor TvgSceneSummaryForm.Destroy;
begin
  If assigned(fScene) then
    fScene.RemoveFreeNotification(Self);
  fScene := nil;
  If assigned(fLoader) then
    fLoader.RemoveFreeNotification(Self);
  fLoader := nil;
  If assigned(fTree) then
  Begin
    fTree.OnChange    := nil;
    fTree.OnExpanding := nil;
    fTree.Items.Clear;
  End;
  FreeAndNil(fRoot);
  inherited;
end;

procedure TvgSceneSummaryForm.BuildControls;
  Var D   : TvgSummaryDetail;
      Col : TListColumn;
      L   : TLabel;
      X   : Integer;

  function AddButton(const aCaption: string; aWidth: Integer; aClick: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Parent  := fTop;
    Result.Caption := aCaption;
    Result.SetBounds(X, 8, aWidth, 25);
    Result.OnClick := aClick;
    Inc(X, aWidth + 6);
  end;

begin
  Caption     := 'Scene Summary';
  Position    := poScreenCenter;
  Width       := 1040;
  Height      := 700;
  BorderIcons := [biSystemMenu, biMaximize];
  OnClose     := FormClose;

  //--- tool bar ---------------------------------------------------------------
  fTop := TPanel.Create(Self);
  fTop.Parent     := Self;
  fTop.Align      := alTop;
  fTop.Height     := 41;
  fTop.BevelOuter := bvNone;

  L := TLabel.Create(Self);
  L.Parent  := fTop;
  L.Caption := 'Detail:';
  L.SetBounds(8, 13, 40, 15);

  fDetailBox := TComboBox.Create(Self);
  fDetailBox.Parent := fTop;
  fDetailBox.Style  := csDropDownList;
  fDetailBox.SetBounds(52, 9, 110, 23);
  For D := Low(TvgSummaryDetail) to High(TvgSummaryDetail) do
    fDetailBox.Items.Add(cDetailNames[D]);
  fDetailBox.ItemIndex := Ord(fDetail);
  fDetailBox.OnChange  := DetailChange;

  X := 174;
  fRefreshBtn := AddButton('&Refresh', 80, RefreshClick);
  fExpandBtn  := AddButton('&Expand All', 90, ExpandClick);
  fCopyBtn    := AddButton('&Copy', 70, CopyClick);
  fSaveBtn    := AddButton('&Save Image...', 100, SaveClick);
  fSaveBtn.Enabled := False;

  //--- status -----------------------------------------------------------------
  fStatus := TStatusBar.Create(Self);
  fStatus.Parent     := Self;
  fStatus.SimplePanel := True;

  //--- tree -------------------------------------------------------------------
  fTree := TTreeView.Create(Self);
  fTree.Parent        := Self;
  fTree.Align         := alLeft;
  fTree.Width         := 380;
  fTree.ReadOnly      := True;
  fTree.HideSelection := False;
  fTree.RowSelect     := True;
  fTree.OnExpanding   := TreeExpanding;
  fTree.OnChange      := TreeChange;
  fTree.OnDblClick    := TreeDblClick;

  fSplitter := TSplitter.Create(Self);
  fSplitter.Parent := Self;
  fSplitter.Align  := alLeft;
  fSplitter.Left   := fTree.Left + fTree.Width + 1;
  fSplitter.Width  := 5;

  //--- properties and image ---------------------------------------------------
  fRight := TPanel.Create(Self);
  fRight.Parent     := Self;
  fRight.Align      := alClient;
  fRight.BevelOuter := bvNone;

  fImagePanel := TPanel.Create(Self);
  fImagePanel.Parent     := fRight;
  fImagePanel.Align      := alBottom;
  fImagePanel.Height     := 320;
  fImagePanel.BevelOuter := bvNone;
  fImagePanel.Visible    := False;

  fImageSplit := TSplitter.Create(Self);
  fImageSplit.Parent  := fRight;
  fImageSplit.Align   := alBottom;
  fImageSplit.Height  := 5;
  fImageSplit.Visible := False;

  fProps := TListView.Create(Self);
  fProps.Parent      := fRight;
  fProps.Align       := alClient;
  fProps.ViewStyle   := vsReport;
  fProps.ReadOnly    := True;
  fProps.RowSelect   := True;
  fProps.GridLines   := True;
  Col := fProps.Columns.Add;
  Col.Caption := 'Property';
  Col.Width   := 200;
  Col := fProps.Columns.Add;
  Col.Caption  := 'Value';
  Col.AutoSize := True;

  fImageInfo := TLabel.Create(Self);
  fImageInfo.Parent := fImagePanel;
  fImageInfo.Align  := alTop;
  fImageInfo.AlignWithMargins := True;

  fFitBox := TCheckBox.Create(Self);
  fFitBox.Parent  := fImagePanel;
  fFitBox.Align   := alTop;
  fFitBox.Caption := 'Fit to window';
  fFitBox.Checked := True;
  fFitBox.AlignWithMargins := True;
  fFitBox.OnClick := FitClick;

  fScroll := TScrollBox.Create(Self);
  fScroll.Parent := fImagePanel;
  fScroll.Align  := alClient;
  fScroll.Color  := clAppWorkSpace;
  fScroll.ParentColor := False;

  fImage := TImage.Create(Self);
  fImage.Parent := fScroll;
  fImage.Center := True;

  fSaveDialog := TSaveDialog.Create(Self);
  fSaveDialog.Options := [ofOverwritePrompt, ofPathMustExist, ofEnableSizing];
  fSaveDialog.Filter  := 'Image files|*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.tga;*.dds;*.ktx;*.ktx2;*.hdr;*.exr;*.webp|All files|*.*';
end;

procedure TvgSceneSummaryForm.SetScene(aScene: TvgScene);
begin
  If fScene = aScene then
  Begin
    If assigned(aScene) then Rebuild;
    exit;
  End;
  If assigned(fScene) then
    fScene.RemoveFreeNotification(Self);
  fScene := aScene;
  If assigned(fScene) then
    fScene.FreeNotification(Self);
  Rebuild;
end;

procedure TvgSceneSummaryForm.SetLoader(aLoader: TvgSceneLoaderStorer);
begin
  If fLoader = aLoader then exit;
  If assigned(fLoader) then
    fLoader.RemoveFreeNotification(Self);
  fLoader := aLoader;
  If assigned(fLoader) then
    fLoader.FreeNotification(Self);
end;

procedure TvgSceneSummaryForm.SetDetail(aValue: TvgSummaryDetail);
begin
  If fDetail = aValue then exit;
  fDetail := aValue;
  If assigned(fDetailBox) then
    fDetailBox.ItemIndex := Ord(aValue);
  Rebuild;
end;

procedure TvgSceneSummaryForm.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  If Operation <> opRemove then exit;
  If AComponent = fLoader then
    fLoader := nil;
  If AComponent = fScene then
  Begin
    //everything the tree points at is going
    fScene := nil;
    ClearView;
    If assigned(fStatus) then
      fStatus.SimpleText := 'The scene was freed.';
  End;
end;

procedure TvgSceneSummaryForm.ClearView;
begin
  Inc(fStamp);
  If assigned(fTree) then
    fTree.Items.Clear;
  If assigned(fProps) then
    fProps.Items.Clear;
  If assigned(fImage) then
    fImage.Picture.Assign(nil);
  If assigned(fImagePanel) then
  Begin
    fImagePanel.Visible := False;
    fImageSplit.Visible := False;
  End;
  If assigned(fSaveBtn) then
    fSaveBtn.Enabled := False;
  FreeAndNil(fRoot);
end;

procedure TvgSceneSummaryForm.Rebuild;
  Var RootItem : TTreeNode;
begin
  If not assigned(fTree) then exit;

  Screen.Cursor := crHourGlass;
  fTree.Items.BeginUpdate;
  try
    ClearView;
    If assigned(fScene) then
      Caption := 'Scene Summary - ' + vgSummaryComponent(fScene)
    else
      Caption := 'Scene Summary';

    fRoot := vgBuildSceneSummary(fScene, fDetail, fLoader);

    RootItem := AddTreeNode(nil, fRoot);
    FillChildren(RootItem, fRoot);
    RootItem.Expanded := True;
    fTree.Selected := RootItem;
  finally
    fTree.Items.EndUpdate;
    Screen.Cursor := crDefault;
  end;
  ShowNode(fRoot);
  UpdateStatus;
end;

function TvgSceneSummaryForm.AddTreeNode(aParent: TTreeNode; aNode: TvgSummaryNode): TTreeNode;
begin
  Result := fTree.Items.AddChildObject(aParent, aNode.Caption, aNode);
  //children are made when it is first expanded
  Result.HasChildren := (aNode.ChildCount > 0) or aNode.HasDeferredChildren or
                        (aNode.Kind = skMore);
end;

procedure TvgSceneSummaryForm.FillChildren(aTreeNode: TTreeNode; aNode: TvgSummaryNode;
                                           aFrom: Integer);
  Var I : Integer;
begin
  For I := aFrom to aNode.ChildCount - 1 do
    AddTreeNode(aTreeNode, aNode.Children[I]);
end;

procedure TvgSceneSummaryForm.TreeExpanding(Sender: TObject; Node: TTreeNode;
                                            var AllowExpansion: Boolean);
  Var N     : TvgSummaryNode;
      Stamp : Integer;
begin
  N := TvgSummaryNode(Node.Data);
  If not assigned(N) then exit;

  If N.Kind = skMore then
  Begin
    //the "more" item is replaced by the next page: not while the tree is
    //still expanding it
    AllowExpansion := False;
    Stamp := fStamp;
    TThread.ForceQueue(nil,
      procedure
      begin
        If (Stamp = fStamp) and not (csDestroying in ComponentState) then
          LoadNextPage(Node);
      end);
    exit;
  End;

  If Node.Count > 0 then exit;    //already filled

  Screen.Cursor := crHourGlass;
  fTree.Items.BeginUpdate;
  try
    Try
      N.ExpandDeferred;
    Except
      On E: Exception do
        N.AddChild(skInfo, 'Error: ' + E.Message);
    End;
    FillChildren(Node, N);
    Node.HasChildren := Node.Count > 0;
  finally
    fTree.Items.EndUpdate;
    Screen.Cursor := crDefault;
  end;
  UpdateStatus;
end;

procedure TvgSceneSummaryForm.LoadNextPage(aMoreItem: TTreeNode);
  Var ParentItem : TTreeNode;
      ParentNode : TvgSummaryNode;
      More       : TvgSummaryNode;
      Shown      : Integer;
begin
  If not assigned(aMoreItem) then exit;
  More       := TvgSummaryNode(aMoreItem.Data);
  ParentItem := aMoreItem.Parent;
  If not assigned(More) or (More.Kind <> skMore) or not assigned(ParentItem) then exit;
  ParentNode := TvgSummaryNode(ParentItem.Data);

  Screen.Cursor := crHourGlass;
  fTree.Items.BeginUpdate;
  try
    //the tree shows every child of ParentNode but the "more" one ...
    aMoreItem.Delete;
    Shown := ParentItem.Count;
    //... which frees itself and adds the next page to ParentNode
    More.ExpandDeferred;
    FillChildren(ParentItem, ParentNode, Shown);
  finally
    fTree.Items.EndUpdate;
    Screen.Cursor := crDefault;
  end;
  If Shown < ParentItem.Count then
    fTree.Selected := ParentItem.Item[Shown];
end;

procedure TvgSceneSummaryForm.TreeDblClick(Sender: TObject);
  Var Item : TTreeNode;
begin
  Item := fTree.Selected;
  If assigned(Item) and assigned(Item.Data) and
     (TvgSummaryNode(Item.Data).Kind = skMore) then
    LoadNextPage(Item);
end;

procedure TvgSceneSummaryForm.TreeChange(Sender: TObject; Node: TTreeNode);
begin
  If assigned(Node) then
    ShowNode(TvgSummaryNode(Node.Data))
  else
    ShowNode(nil);
end;

function TvgSceneSummaryForm.SelectedNode: TvgSummaryNode;
begin
  Result := nil;
  If assigned(fTree.Selected) then
    Result := TvgSummaryNode(fTree.Selected.Data);
end;

procedure TvgSceneSummaryForm.ShowNode(aNode: TvgSummaryNode);
  Var I  : Integer;
      LI : TListItem;
      P  : TvgSummaryProperty;
begin
  fProps.Items.BeginUpdate;
  try
    fProps.Items.Clear;
    If assigned(aNode) then
    Begin
      For I := 0 to aNode.PropCount - 1 do
      Begin
        P  := aNode.Props[I];
        LI := fProps.Items.Add;
        LI.Caption := P.Name;
        LI.SubItems.Add(P.Value);
      End;
      If aNode.Kind = skMore then
      Begin
        LI := fProps.Items.Add;
        LI.Caption := 'Next page';
        LI.SubItems.Add('Double-click or expand to list the next ' +
                        IntToStr(vgSummaryPageSize) + ' objects');
      End;
    End;
  finally
    fProps.Items.EndUpdate;
  end;
  ShowImage(aNode);
end;

procedure TvgSceneSummaryForm.ShowImage(aNode: TvgSummaryNode);
  Var Bmp : TBitmap;
      Has : Boolean;
begin
  Has := assigned(aNode) and assigned(aNode.Image) and (aNode.Image.Size > 0);
  fSaveBtn.Enabled := Has;
  If not Has then
  Begin
    fImagePanel.Visible := False;
    fImageSplit.Visible := False;
    fImage.Picture.Assign(nil);
    exit;
  End;

  fImagePanel.Visible := True;
  fImageSplit.Visible := True;
  fImageSplit.Top     := fImagePanel.Top - fImageSplit.Height;

  Bmp := TBitmap.Create;
  try
    If vgSummaryDecodeImage(aNode.Image, vgSummaryPreviewSize, Bmp) then
    Begin
      fImage.Picture.Assign(Bmp);
      fImageInfo.Caption := Format('%s - shown at %d x %d', [aNode.ImageName, Bmp.Width, Bmp.Height]);
    End
    else
    Begin
      fImage.Picture.Assign(nil);
      fImageInfo.Caption := aNode.ImageName + ' - no preview for this format (Save Image keeps the original)';
    End;
  finally
    Bmp.Free;
  end;
  ApplyFit;
end;

procedure TvgSceneSummaryForm.ApplyFit;
begin
  If fFitBox.Checked then
  Begin
    fImage.AutoSize     := False;
    fImage.Align        := alClient;
    fImage.Stretch      := True;
    fImage.Proportional := True;
  End
  else
  Begin
    fImage.Align        := alNone;
    fImage.Stretch      := False;
    fImage.Proportional := False;
    fImage.AutoSize     := True;
    fImage.Left := 0;
    fImage.Top  := 0;
  End;
end;

procedure TvgSceneSummaryForm.UpdateStatus;
begin
  If not assigned(fRoot) or not assigned(fScene) then
  Begin
    fStatus.SimpleText := '';
    exit;
  End;
  fStatus.SimpleText := Format('%s   Stores %s   Objects %s   Vertices %s   Textures %s   Cameras %s   Detail %s',
    [fRoot.Caption, fRoot.ValueOf('Data stores'), fRoot.ValueOf('Objects'),
     fRoot.ValueOf('Vertices'), fRoot.ValueOf('Textures'), fRoot.ValueOf('Cameras'),
     cDetailNames[fDetail]]);
end;

procedure TvgSceneSummaryForm.DetailChange(Sender: TObject);
begin
  If fDetailBox.ItemIndex >= 0 then
    SetDetail(TvgSummaryDetail(fDetailBox.ItemIndex));
end;

procedure TvgSceneSummaryForm.RefreshClick(Sender: TObject);
begin
  Rebuild;
end;

procedure TvgSceneSummaryForm.ExpandClick(Sender: TObject);
  Var Item : TTreeNode;
      N    : TvgSummaryNode;
begin
  Screen.Cursor := crHourGlass;
  fTree.Items.BeginUpdate;
  try
    Item := fTree.Items.GetFirstNode;
    While assigned(Item) do
    Begin
      N := TvgSummaryNode(Item.Data);
      //object pages stay shut: a store can hold millions
      If assigned(N) and (N.Kind <> skMore) and not N.HasDeferredChildren and
         Item.HasChildren then
        Item.Expand(False);
      Item := Item.GetNext;
    End;
  finally
    fTree.Items.EndUpdate;
    Screen.Cursor := crDefault;
  end;
end;

procedure TvgSceneSummaryForm.CopyClick(Sender: TObject);
  Var N : TvgSummaryNode;
begin
  N := SelectedNode;
  If not assigned(N) then N := fRoot;
  If assigned(N) then
    Clipboard.AsText := N.AsText;
end;

procedure TvgSceneSummaryForm.SaveClick(Sender: TObject);
  Var N      : TvgSummaryNode;
      F      : TFileStream;
      OldPos : Int64;
begin
  N := SelectedNode;
  If not assigned(N) or not assigned(N.Image) then exit;

  fSaveDialog.FileName := ExtractFileName(N.ImageName);
  fSaveDialog.DefaultExt := Copy(ExtractFileExt(N.ImageName), 2, MaxInt);
  If not fSaveDialog.Execute then exit;

  F := TFileStream.Create(fSaveDialog.FileName, fmCreate);
  try
    OldPos := N.Image.Position;
    try
      N.Image.Position := 0;
      F.CopyFrom(N.Image, N.Image.Size);
    finally
      N.Image.Position := OldPos;
    end;
  finally
    F.Free;
  end;
end;

procedure TvgSceneSummaryForm.FitClick(Sender: TObject);
begin
  ApplyFit;
end;

procedure TvgSceneSummaryForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  If fFreeOnClose then
    Action := caFree;
end;

{ -------------------------------------------------------------------------- }

function vgShowSceneSummary(aScene: TvgScene; aLoader: TvgSceneLoaderStorer;
                            aModal: Boolean; aDetail: TvgSummaryDetail): TvgSceneSummaryForm;
  Var F : TvgSceneSummaryForm;
begin
  Result := nil;
  F := TvgSceneSummaryForm.CreateFor(nil, aScene, aLoader, aDetail);
  If aModal then
  Begin
    try
      F.ShowModal;
    finally
      F.Free;
    end;
  End
  else
  Begin
    F.FreeOnClose := True;
    F.Show;
    Result := F;
  End;
end;

end.
