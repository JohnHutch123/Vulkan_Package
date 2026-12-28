unit Vulkan_LoadOptionsVCL;

{ A VCL dialog shown before a scene file loads, to set the loader's options:
  the glTF loader's RecomputeNormals and CreaseAngle, the STL loader's
  WeldVertices, the OBJ loader's SmoothWhenNoNormals...

  It is built from the loader's published properties (LoadOptionNames), so
  every loader gets its own without a form of its own, and a loader with no
  options shows none.

      vgUseLoadOptionsDialog;              // once, e.g. in FormCreate
      vgLoadSceneFile(Scene, FileName);    // asks first, when it has options

  Cancel raises EvgSceneLoadCancelled (an EAbort: VCL shows no message) and
  leaves the scene as it was.  OK keeps the choice for that loader type
  for the rest of the session, so the next file of the type starts from it
  (vgRememberLoadOptions); a loader dropped on a form keeps its own
  settings and starts from those.

  Editors: Boolean a check box, an enumeration a drop-down list; numbers
  (in the current locale's format), strings and sets (names separated by
  commas) an edit box.  Defaults puts back the loader class's own defaults. }

interface

uses
  System.SysUtils,
  System.Classes,
  System.TypInfo,
  System.UITypes,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Forms,
  Vcl.Graphics,
  Vcl.Dialogs,
  Vulkan_Components_Scene_Renderer,
  Vulkan_SceneLoaders;

type
  TvgLoadOptionsForm = class(TForm)
  private
    fLoader  : TvgSceneLoaderStorer;
    fProps   : TArray<PPropInfo>;
    fEditors : TList<TControl>;
    fOK      : TButton;
    fCancel  : TButton;
    fDefault : TButton;
    procedure Build(const aFileName: string);
    procedure ShowValues(aSource: TvgSceneLoaderStorer);
    procedure DefaultsClick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    function  EditorText(aIndex: Integer): string;
  public
    { Lists aLoader's options with its current values; nothing is changed
      until Apply. }
    constructor CreateFor(aOwner: TComponent; aLoader: TvgSceneLoaderStorer;
                          const aFileName: string);
    destructor Destroy; override;
    { Writes the editors' values to the loader.  Raises
      EvgSceneLoaderError naming the first that does not fit. }
    procedure Apply;
    // Shows the loader class's defaults (those of a new loader).
    procedure ShowDefaults;
    // The editor of option aName (TCheckBox, TComboBox or TEdit); nil if none.
    function  Editor(const aName: string): TControl;
    property  Loader : TvgSceneLoaderStorer read fLoader;
  end;

{ Shows the dialog for aLoader and, on OK, writes the choice to it.  True:
  OK (or no options to show); False: Cancel. }
function vgShowLoadOptionsDialog(aLoader: TvgSceneLoaderStorer;
                                 const aFileName: string): Boolean;

{ True: vgLoadSceneFile and vgAppendSceneFile show the dialog before each
  load whose loader has options (sets vgSceneLoadOptions); False: no
  dialog. }
procedure vgUseLoadOptionsDialog(aEnable: Boolean = True);

resourcestring
  vgLOCaption  = 'Load options - %s';
  vgLOHeading  = '%s options';
  vgLOOK       = 'OK';
  vgLOCancel   = 'Cancel';
  vgLODefaults = 'Defaults';

implementation

const
  cMargin     = 12;
  cLabelWidth = 150;
  cEditWidth  = 210;
  cRowGap     = 8;

{ TvgLoadOptionsForm }

constructor TvgLoadOptionsForm.CreateFor(aOwner: TComponent; aLoader: TvgSceneLoaderStorer;
  const aFileName: string);
begin
  inherited CreateNew(aOwner);
  fLoader  := aLoader;
  fProps   := vgSceneLoaderOptions(aLoader);
  fEditors := TList<TControl>.Create;
  BorderStyle := bsDialog;
  Position    := poScreenCenter;
  OnCloseQuery := FormCloseQuery;
  Build(aFileName);
  ShowValues(aLoader);
end;

destructor TvgLoadOptionsForm.Destroy;
begin
  fEditors.Free;
  inherited;
end;

procedure TvgLoadOptionsForm.Build(const aFileName: string);
  Var Info    : TvgSceneLoaderInfo;
      Heading : TLabel;
      Lbl, HintLbl : TLabel;
      Ctl     : TControl;
      Data    : PTypeData;
      Prop    : PPropInfo;
      Hint    : string;
      Top, I  : Integer;
      Kind    : TTypeKind;
begin
  Caption := Format(vgLOCaption, [ExtractFileName(aFileName)]);

  Heading := TLabel.Create(Self);
  Heading.Parent := Self;
  Heading.Left := cMargin;
  Heading.Top  := cMargin;
  Heading.Font.Style := [fsBold];
  If FindSceneLoaderClass(fLoader.ClassType, Info) then
    Heading.Caption := Format(vgLOHeading, [Info.Description])
  else
    Heading.Caption := Format(vgLOHeading, [fLoader.ClassName]);
  Top := Heading.Top + 24;

  For Prop in fProps do
  Begin
    Kind := Prop^.PropType^^.Kind;
    Data := GetTypeData(Prop^.PropType^);

    Lbl := TLabel.Create(Self);
    Lbl.Parent  := Self;
    Lbl.Left    := cMargin;
    Lbl.Top     := Top + 3;
    Lbl.Caption := String(Prop^.Name);

    If Prop^.PropType^ = TypeInfo(Boolean) then
    Begin
      Ctl := TCheckBox.Create(Self);
      TCheckBox(Ctl).Caption := '';
    End
    else
    If Kind = tkEnumeration then
    Begin
      Ctl := TComboBox.Create(Self);
      TComboBox(Ctl).Style := csDropDownList;
    End
    else
      Ctl := TEdit.Create(Self);

    Ctl.Parent := Self;
    Ctl.Left   := cMargin + cLabelWidth;
    Ctl.Top    := Top;
    Ctl.Width  := cEditWidth;

    //the list items need the parent first
    If Ctl is TComboBox then
      For I := Data^.MinValue to Data^.MaxValue do
        TComboBox(Ctl).Items.Add(GetEnumName(Prop^.PropType^, I));

    fEditors.Add(Ctl);
    Top := Top + Ctl.Height + cRowGap;

    Hint := fLoader.LoadOptionHint(String(Prop^.Name));
    If Hint <> '' then
    Begin
      Ctl.Hint := Hint;
      Ctl.ShowHint := True;
      HintLbl := TLabel.Create(Self);
      HintLbl.Parent     := Self;
      HintLbl.Left       := cMargin + cLabelWidth;
      HintLbl.Top        := Top - cRowGap + 1;
      HintLbl.AutoSize   := False;
      HintLbl.Width      := cEditWidth;
      HintLbl.WordWrap   := True;
      HintLbl.Font.Color := clGrayText;
      HintLbl.Caption    := Hint;
      HintLbl.AutoSize   := True;
      Top := HintLbl.Top + HintLbl.Height + cRowGap;
    End;
  End;

  Top := Top + cRowGap;
  fDefault := TButton.Create(Self);
  fDefault.Parent  := Self;
  fDefault.Caption := vgLODefaults;
  fDefault.Left    := cMargin;
  fDefault.Top     := Top;
  fDefault.OnClick := DefaultsClick;

  fCancel := TButton.Create(Self);
  fCancel.Parent      := Self;
  fCancel.Caption     := vgLOCancel;
  fCancel.Cancel      := True;
  fCancel.ModalResult := mrCancel;
  fCancel.Left        := cMargin + cLabelWidth + cEditWidth - fCancel.Width;
  fCancel.Top         := Top;

  fOK := TButton.Create(Self);
  fOK.Parent      := Self;
  fOK.Caption     := vgLOOK;
  fOK.Default     := True;
  fOK.ModalResult := mrOk;
  fOK.Left        := fCancel.Left - fOK.Width - cRowGap;
  fOK.Top         := Top;

  ClientWidth  := cMargin * 2 + cLabelWidth + cEditWidth;
  ClientHeight := Top + fOK.Height + cMargin;
end;

procedure TvgLoadOptionsForm.ShowValues(aSource: TvgSceneLoaderStorer);
  Var I     : Integer;
      Ctl   : TControl;
      Text  : string;
begin
  For I := 0 to High(fProps) do
  Begin
    Ctl  := fEditors[I];
    Text := vgLoadOptionText(aSource, fProps[I]);
    If Ctl is TCheckBox then
      TCheckBox(Ctl).Checked := SameText(Text, 'True')
    else
    If Ctl is TComboBox then
      TComboBox(Ctl).ItemIndex := TComboBox(Ctl).Items.IndexOf(Text)
    else
    If Ctl is TEdit then
      TEdit(Ctl).Text := Text;
  End;
end;

function TvgLoadOptionsForm.EditorText(aIndex: Integer): string;
  Var Ctl : TControl;
begin
  Ctl := fEditors[aIndex];
  Result := '';
  If Ctl is TCheckBox then
    Result := BoolToStr(TCheckBox(Ctl).Checked, True)
  else
  If Ctl is TComboBox then
    Result := TComboBox(Ctl).Text
  else
  If Ctl is TEdit then
    Result := TEdit(Ctl).Text;
end;

procedure TvgLoadOptionsForm.Apply;
  Var Trial : TvgSceneLoaderStorer;
      I     : Integer;
begin
  //every value tried on a spare loader first, so a bad one changes nothing
  Trial := TvgSceneLoaderStorerClass(fLoader.ClassType).Create(nil);
  Try
    For I := 0 to High(fProps) do
      vgSetLoadOptionText(Trial, GetPropInfo(Trial, String(fProps[I]^.Name)), EditorText(I));
  Finally
    Trial.Free;
  End;
  For I := 0 to High(fProps) do
    vgSetLoadOptionText(fLoader, fProps[I], EditorText(I));
end;

procedure TvgLoadOptionsForm.ShowDefaults;
  Var Fresh : TvgSceneLoaderStorer;
begin
  Fresh := TvgSceneLoaderStorerClass(fLoader.ClassType).Create(nil);
  Try
    ShowValues(Fresh);
  Finally
    Fresh.Free;
  End;
end;

procedure TvgLoadOptionsForm.DefaultsClick(Sender: TObject);
begin
  ShowDefaults;
end;

procedure TvgLoadOptionsForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  If ModalResult <> mrOk then exit;
  Try
    Apply;
  Except
    on E: EvgSceneLoaderError do
    Begin
      CanClose := False;
      MessageDlg(E.Message, mtError, [mbOK], 0);
    End;
  End;
end;

function TvgLoadOptionsForm.Editor(const aName: string): TControl;
  Var I : Integer;
begin
  For I := 0 to High(fProps) do
    If SameText(String(fProps[I]^.Name), aName) then
      Exit(fEditors[I]);
  Result := nil;
end;

{ dialog }

function vgShowLoadOptionsDialog(aLoader: TvgSceneLoaderStorer;
                                 const aFileName: string): Boolean;
  Var Form : TvgLoadOptionsForm;
begin
  Result := True;
  If not assigned(aLoader) or (Length(vgSceneLoaderOptions(aLoader)) = 0) then exit;

  //a loader made just for this load (no owner) starts from the last choice
  If aLoader.Owner = nil then
    vgRecallLoadOptions(aLoader);

  Form := TvgLoadOptionsForm.CreateFor(nil, aLoader, aFileName);
  Try
    Result := Form.ShowModal = mrOk;   //OK has applied the values
  Finally
    Form.Free;
  End;
  If Result then
    vgRememberLoadOptions(aLoader);
end;

procedure vgUseLoadOptionsDialog(aEnable: Boolean = True);
begin
  If aEnable then
    vgSceneLoadOptions :=
      function(aLoader: TvgSceneLoaderStorer; const aFileName: string): Boolean
      begin
        Result := vgShowLoadOptionsDialog(aLoader, aFileName);
      end
  else
    vgSceneLoadOptions := nil;
end;

end.
