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

{ Scene summary: what a loaded TvgScene is made of, as a tree.

  vgBuildSceneSummary walks a scene and returns a tree of TvgSummaryNode -
  each node a caption, a list of name/value properties and its children -
  with no user interface, so the same tree serves the VCL dialog
  (Vulkan_SceneSummaryVCL), a log, a test or a later FMX view.

    Scene                     counts, state, world origin, data bounds
      Data Stores (n)         one node per store: layout, counts, shaders,
        Store                 flags, bounds, textures
          Objects (n)         sdFull: one node per object, a page at a time
      Object Sets (n)         what each loader put in the scene and where it
                              is placed: transform, model and placed bounds,
                              its stores
      Textures (n)            every texture of every store, with its
                              encoded image (TvgSummaryNode.Image) for a
                              viewer
      Cameras (n)             position, target, projection, stereo
      World Axes              convention, up/forward/right, origin, bounds
      Lights (n)              KHR_lights_punctual lights a loader found
      Extensions (n)          sky box, level of detail ... (their public
                              properties, by RTTI)
      Rendering               linker, screen device, renderers, tool managers
      Loaded By               the loader, when the summary is built for one

  Detail levels: sdOverview stops at the groups and their counts;
  sdStandard adds one node per store, texture, camera, light and extension;
  sdFull adds every object and every property RTTI can read.

  Objects are listed lazily: a group's children are made when the node is
  first expanded (HasDeferredChildren / ExpandDeferred), a page of
  vgSummaryPageSize at a time, so a store of a million objects costs
  nothing until it is opened.

  Extending it.  vgRegisterSummaryProvider(TvgSomeClass, Proc) has Proc
  called for every node whose Subject is a TvgSomeClass (or descendant) -
  to add properties or children for a format's own data.
  vgRegisterSummarySection(Proc) has Proc called once per summary with the
  scene and the root, to add whole branches (layers, a hierarchy).  Both
  are unregistered with the matching Unregister call, which a design
  package does in its finalization.

  Read only, main thread.  The tree keeps references to the scene's
  objects (Subject, Image): rebuild it after the scene changes, and free it
  before the scene goes.  Subject is there so a later editor can act on the
  node it shows. }

unit Vulkan_SceneSummary;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.Rtti,
  System.TypInfo,
  System.Generics.Collections,
  PasVulkan.Math,
  PasVulkan.Math.Double,
  Vulkan_Components_Lookups,
  Vulkan_Components_Camera,
  Vulkan_Components_Light,
  Vulkan_Components,
  Vulkan_Components_Descriptors,
  Vulkan_Components_DataStore,
  Vulkan_Components_Scene_Renderer,
  Vulkan_Components_TextureInspector,
  Vulkan_Placement,
  Vulkan_WorldAxes;

type
  TvgSummaryDetail = (sdOverview, sdStandard, sdFull);

  { What a node shows - the viewer picks its icon and panel from it. }
  TvgSummaryKind = (skScene,
                    skGroup,       // a heading: Data Stores, Cameras ...
                    skDataStore,
                    skObject,
                    skTexture,     // Image holds the encoded picture
                    skCamera,
                    skAxes,
                    skLight,
                    skObjectSet,   // what one loader put in the scene
                    skExtension,
                    skComponent,   // linker, device, renderer, loader ...
                    skInfo,        // anything else
                    skMore);       // "... n more": expands to the next page

  TvgSummaryProperty = record
    Name  : string;
    Value : string;
  end;

  TvgSummaryNode = class;

  TvgSummaryExpander = reference to procedure(aNode: TvgSummaryNode);

  TvgSummaryNode = class
  private
    fCaption  : string;
    fKind     : TvgSummaryKind;
    fParent   : TvgSummaryNode;
    fChildren : TObjectList<TvgSummaryNode>;
    fProps    : TList<TvgSummaryProperty>;
    fSubject  : TObject;
    fImage    : TStream;
    fImageName: string;
    fExpander : TvgSummaryExpander;
    fDetail   : TvgSummaryDetail;
    function GetChild(Index: Integer): TvgSummaryNode;
    function GetChildCount: Integer;
    function GetProp(Index: Integer): TvgSummaryProperty;
    function GetPropCount: Integer;
  public
    constructor Create(aParent: TvgSummaryNode; aKind: TvgSummaryKind;
                       const aCaption: string; aSubject: TObject = nil);
    destructor Destroy; override;

    function  AddChild(aKind: TvgSummaryKind; const aCaption: string;
                       aSubject: TObject = nil): TvgSummaryNode;
    { Removes and frees aChild (a "more" node once its page is added). }
    procedure RemoveChild(aChild: TvgSummaryNode);

    procedure AddProp(const aName, aValue: string);
    procedure AddIntProp(const aName: string; aValue: Int64);
    procedure AddFloatProp(const aName: string; aValue: Double);
    procedure AddBoolProp(const aName: string; aValue: Boolean);
    procedure AddVecProp(const aName: string; const aValue: TpvVector3D); overload;
    procedure AddVecProp(const aName: string; const aValue: TpvVector3); overload;

    { The value of the first property called aName; '' when there is none. }
    function  ValueOf(const aName: string): string;
    function  HasProp(const aName: string): Boolean;
    { The first child whose caption starts with aCaption (case ignored). }
    function  FindChild(const aCaption: string): TvgSummaryNode;

    { Children made on first expansion: SetExpander stores the procedure,
      ExpandDeferred runs it once.  HasDeferredChildren is True until then,
      so a viewer can show the node as expandable. }
    procedure SetExpander(const aExpander: TvgSummaryExpander);
    function  HasDeferredChildren: Boolean;
    procedure ExpandDeferred;

    { The node and everything under it as indented text - Copy in the
      dialog, or a log.  Deferred children are not expanded. }
    function  AsText(aIndent: Integer = 0): string;

    property Caption   : string read fCaption write fCaption;
    property Kind      : TvgSummaryKind read fKind write fKind;
    property Parent    : TvgSummaryNode read fParent;
    property Subject   : TObject read fSubject write fSubject;
    property Detail    : TvgSummaryDetail read fDetail write fDetail;
    { An encoded image (PNG, JPEG ...) for a viewer: not owned, and owned
      by the scene - copy it before reading, never free it. }
    property Image     : TStream read fImage write fImage;
    property ImageName : string read fImageName write fImageName;

    property ChildCount : Integer read GetChildCount;
    property Children[Index: Integer] : TvgSummaryNode read GetChild;
    property PropCount  : Integer read GetPropCount;
    property Props[Index: Integer] : TvgSummaryProperty read GetProp;
  end;

  TvgSummaryProviderProc = procedure(aSubject: TObject; aNode: TvgSummaryNode;
                                     aDetail: TvgSummaryDetail);
  TvgSummarySectionProc  = procedure(aScene: TvgScene; aRoot: TvgSummaryNode;
                                     aDetail: TvgSummaryDetail);

var
  { Objects listed per page under a store's Objects node. }
  vgSummaryPageSize : Integer = 500;

{ The summary of aScene; the caller frees it.  aLoader, when given, adds a
  "Loaded By" branch for it (its published properties and warnings). }
function vgBuildSceneSummary(aScene: TvgScene;
                             aDetail: TvgSummaryDetail = sdStandard;
                             aLoader: TvgSceneLoaderStorer = nil): TvgSummaryNode;

{ Providers: see the note at the top. }
procedure vgRegisterSummaryProvider(aClass: TClass; aProc: TvgSummaryProviderProc);
procedure vgUnregisterSummaryProvider(aProc: TvgSummaryProviderProc);
procedure vgRegisterSummarySection(aProc: TvgSummarySectionProc);
procedure vgUnregisterSummarySection(aProc: TvgSummarySectionProc);

{ Calls every provider registered for aSubject's class or an ancestor -
  the builder does it for each node it makes; a section calls it for the
  nodes it makes. }
procedure vgApplySummaryProviders(aSubject: TObject; aNode: TvgSummaryNode;
                                  aDetail: TvgSummaryDetail);

{ Adds aSubject's readable properties to aNode, by RTTI: ordinals, floats,
  strings, sets, vectors and component references.  aPublishedOnly limits
  it to published ones (a component's design-time properties).  A getter
  that raises shows the exception's class instead of a value. }
procedure vgSummaryAddRtti(aNode: TvgSummaryNode; aSubject: TObject;
                           aPublishedOnly: Boolean = False);

{ Formatting the builder uses, for providers to match it. }
function vgSummaryFloat(aValue: Double): string;
function vgSummaryVec(const aValue: TpvVector3D): string; overload;
function vgSummaryVec(const aValue: TpvVector3): string; overload;
function vgSummaryCount(aValue: Int64): string;
function vgSummaryBytes(aValue: Int64): string;
function vgSummaryComponent(aComponent: TComponent): string;

{ The node's store, texture and object helpers, for providers that build
  their own branches the way the builder does. }
procedure vgSummaryAddStore(aParent: TvgSummaryNode; aStore: TvgObjectStore;
                            aIndex: Integer; aDetail: TvgSummaryDetail);
procedure vgSummaryAddStoreTextures(aParent: TvgSummaryNode; aStore: TvgObjectStore;
                                    const aStoreCaption: string; aDetail: TvgSummaryDetail);
function  vgSummaryStoreTextureCount(aStore: TvgObjectStore): Integer;
function  vgSummaryStoreCaption(aStore: TvgObjectStore; aIndex: Integer): string;

implementation

type
  TvgProviderRec = record
    ForClass : TClass;
    Proc     : TvgSummaryProviderProc;
  end;

var
  gProviders : TList<TvgProviderRec> = nil;
  gSections  : TList<TvgSummarySectionProc> = nil;

{ --------------------------------------------------------------------------
  Formatting
  -------------------------------------------------------------------------- }

function vgSummaryFloat(aValue: Double): string;
begin
  If IsNan(aValue) then
    Result := 'NaN'
  else
  If IsInfinite(aValue) then
  Begin
    If aValue > 0 then Result := 'Infinity' else Result := '-Infinity';
  End
  else
    Result := FormatFloat('0.####', aValue);
end;

function vgSummaryVec(const aValue: TpvVector3D): string;
begin
  Result := '(' + vgSummaryFloat(aValue.x) + ', ' + vgSummaryFloat(aValue.y) + ', ' +
                  vgSummaryFloat(aValue.z) + ')';
end;

function vgSummaryVec(const aValue: TpvVector3): string;
begin
  Result := '(' + vgSummaryFloat(aValue.x) + ', ' + vgSummaryFloat(aValue.y) + ', ' +
                  vgSummaryFloat(aValue.z) + ')';
end;

function vgSummaryCount(aValue: Int64): string;
begin
  Result := FormatFloat('#,##0', aValue);
end;

function vgSummaryBytes(aValue: Int64): string;
begin
  If aValue < 1024 then
    Result := IntToStr(aValue) + ' bytes'
  else
  If aValue < 1024 * 1024 then
    Result := FormatFloat('0.0', aValue / 1024) + ' KB'
  else
  If aValue < Int64(1024) * 1024 * 1024 then
    Result := FormatFloat('0.0', aValue / (1024 * 1024)) + ' MB'
  else
    Result := FormatFloat('0.00', aValue / (Int64(1024) * 1024 * 1024)) + ' GB';
end;

function vgSummaryComponent(aComponent: TComponent): string;
begin
  If not assigned(aComponent) then
    exit('(none)');
  If aComponent.Name <> '' then
    Result := aComponent.Name + ' (' + aComponent.ClassName + ')'
  else
    Result := aComponent.ClassName;
end;

function EnumText(aInfo: PTypeInfo; aValue: Integer): string;
begin
  Result := GetEnumName(aInfo, aValue);
end;

{ --------------------------------------------------------------------------
  TvgSummaryNode
  -------------------------------------------------------------------------- }

constructor TvgSummaryNode.Create(aParent: TvgSummaryNode; aKind: TvgSummaryKind;
                                  const aCaption: string; aSubject: TObject);
begin
  inherited Create;
  fParent   := aParent;
  fKind     := aKind;
  fCaption  := aCaption;
  fSubject  := aSubject;
  fChildren := TObjectList<TvgSummaryNode>.Create(True);
  fProps    := TList<TvgSummaryProperty>.Create;
  If assigned(aParent) then
    fDetail := aParent.fDetail;
end;

destructor TvgSummaryNode.Destroy;
begin
  fExpander := nil;
  FreeAndNil(fChildren);
  FreeAndNil(fProps);
  inherited;
end;

function TvgSummaryNode.AddChild(aKind: TvgSummaryKind; const aCaption: string;
                                 aSubject: TObject): TvgSummaryNode;
begin
  Result := TvgSummaryNode.Create(Self, aKind, aCaption, aSubject);
  fChildren.Add(Result);
end;

procedure TvgSummaryNode.RemoveChild(aChild: TvgSummaryNode);
begin
  fChildren.Remove(aChild);   //owned: frees it
end;

procedure TvgSummaryNode.AddProp(const aName, aValue: string);
  Var P : TvgSummaryProperty;
begin
  P.Name  := aName;
  P.Value := aValue;
  fProps.Add(P);
end;

procedure TvgSummaryNode.AddIntProp(const aName: string; aValue: Int64);
begin
  AddProp(aName, vgSummaryCount(aValue));
end;

procedure TvgSummaryNode.AddFloatProp(const aName: string; aValue: Double);
begin
  AddProp(aName, vgSummaryFloat(aValue));
end;

procedure TvgSummaryNode.AddBoolProp(const aName: string; aValue: Boolean);
begin
  If aValue then AddProp(aName, 'Yes') else AddProp(aName, 'No');
end;

procedure TvgSummaryNode.AddVecProp(const aName: string; const aValue: TpvVector3D);
begin
  AddProp(aName, vgSummaryVec(aValue));
end;

procedure TvgSummaryNode.AddVecProp(const aName: string; const aValue: TpvVector3);
begin
  AddProp(aName, vgSummaryVec(aValue));
end;

function TvgSummaryNode.ValueOf(const aName: string): string;
  Var I : Integer;
begin
  Result := '';
  For I := 0 to fProps.Count - 1 do
    If SameText(fProps[I].Name, aName) then
      exit(fProps[I].Value);
end;

function TvgSummaryNode.HasProp(const aName: string): Boolean;
  Var I : Integer;
begin
  Result := False;
  For I := 0 to fProps.Count - 1 do
    If SameText(fProps[I].Name, aName) then
      exit(True);
end;

function TvgSummaryNode.FindChild(const aCaption: string): TvgSummaryNode;
  Var I : Integer;
begin
  Result := nil;
  For I := 0 to fChildren.Count - 1 do
    If SameText(Copy(fChildren[I].Caption, 1, Length(aCaption)), aCaption) then
      exit(fChildren[I]);
end;

procedure TvgSummaryNode.SetExpander(const aExpander: TvgSummaryExpander);
begin
  fExpander := aExpander;
end;

function TvgSummaryNode.HasDeferredChildren: Boolean;
begin
  Result := assigned(fExpander);
end;

procedure TvgSummaryNode.ExpandDeferred;
  Var E : TvgSummaryExpander;
begin
  If not assigned(fExpander) then exit;
  E := fExpander;
  fExpander := nil;      //once, even if it raises
  E(Self);
end;

function TvgSummaryNode.AsText(aIndent: Integer): string;
  Var SB  : TStringBuilder;
      Pad : string;
      I   : Integer;
begin
  SB := TStringBuilder.Create;
  try
    Pad := StringOfChar(' ', aIndent * 2);
    SB.Append(Pad).Append(fCaption).Append(sLineBreak);
    For I := 0 to fProps.Count - 1 do
      SB.Append(Pad).Append('  - ').Append(fProps[I].Name).Append(': ')
        .Append(fProps[I].Value).Append(sLineBreak);
    If assigned(fExpander) then
      SB.Append(Pad).Append('  (not expanded)').Append(sLineBreak);
    For I := 0 to fChildren.Count - 1 do
      SB.Append(fChildren[I].AsText(aIndent + 1));
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function TvgSummaryNode.GetChild(Index: Integer): TvgSummaryNode;
begin
  Result := fChildren[Index];
end;

function TvgSummaryNode.GetChildCount: Integer;
begin
  Result := fChildren.Count;
end;

function TvgSummaryNode.GetProp(Index: Integer): TvgSummaryProperty;
begin
  Result := fProps[Index];
end;

function TvgSummaryNode.GetPropCount: Integer;
begin
  Result := fProps.Count;
end;

{ --------------------------------------------------------------------------
  Registry
  -------------------------------------------------------------------------- }

procedure vgRegisterSummaryProvider(aClass: TClass; aProc: TvgSummaryProviderProc);
  Var R : TvgProviderRec;
begin
  If not assigned(aClass) or not assigned(aProc) then exit;
  If not assigned(gProviders) then
    gProviders := TList<TvgProviderRec>.Create;
  R.ForClass := aClass;
  R.Proc     := aProc;
  gProviders.Add(R);
end;

procedure vgUnregisterSummaryProvider(aProc: TvgSummaryProviderProc);
  Var I : Integer;
      R : TvgProviderRec;
begin
  If not assigned(gProviders) then exit;
  For I := gProviders.Count - 1 downto 0 do
  Begin
    R := gProviders[I];
    If @R.Proc = @aProc then
      gProviders.Delete(I);
  End;
end;

procedure vgRegisterSummarySection(aProc: TvgSummarySectionProc);
begin
  If not assigned(aProc) then exit;
  If not assigned(gSections) then
    gSections := TList<TvgSummarySectionProc>.Create;
  gSections.Add(aProc);
end;

procedure vgUnregisterSummarySection(aProc: TvgSummarySectionProc);
  Var I : Integer;
      P : TvgSummarySectionProc;
begin
  If not assigned(gSections) then exit;
  For I := gSections.Count - 1 downto 0 do
  Begin
    P := gSections[I];
    If @P = @aProc then
      gSections.Delete(I);
  End;
end;

procedure vgApplySummaryProviders(aSubject: TObject; aNode: TvgSummaryNode;
                                  aDetail: TvgSummaryDetail);
  Var I     : Integer;
      Procs : TArray<TvgProviderRec>;
begin
  If not assigned(aSubject) or not assigned(gProviders) then exit;
  Procs := gProviders.ToArray;    //a provider may register another
  For I := 0 to High(Procs) do
    If aSubject.InheritsFrom(Procs[I].ForClass) then
    Try
      Procs[I].Proc(aSubject, aNode, aDetail);
    Except
      On E: Exception do
        aNode.AddProp('Provider error', E.Message);
    End;
end;

{ --------------------------------------------------------------------------
  RTTI
  -------------------------------------------------------------------------- }

function RttiValueText(const aValue: TValue): string;
  Var O : TObject;
begin
  Case aValue.Kind of
    tkFloat :
      Result := vgSummaryFloat(aValue.AsExtended);

    tkRecord :
      If aValue.TypeInfo = TypeInfo(TpvVector3D) then
        Result := vgSummaryVec(aValue.AsType<TpvVector3D>)
      else
      If aValue.TypeInfo = TypeInfo(TpvVector3) then
        Result := vgSummaryVec(aValue.AsType<TpvVector3>)
      else
        Result := '(' + string(aValue.TypeInfo^.Name) + ')';

    tkClass :
      Begin
        O := aValue.AsObject;
        If not assigned(O) then
          Result := '(none)'
        else
        If O is TComponent then
          Result := vgSummaryComponent(TComponent(O))
        else
          Result := O.ClassName;
      End;
  else
    Result := aValue.ToString;
  End;
end;

procedure vgSummaryAddRtti(aNode: TvgSummaryNode; aSubject: TObject;
                           aPublishedOnly: Boolean);
  Var Ctx  : TRttiContext;
      T    : TRttiType;
      P    : TRttiProperty;
      V    : TValue;
      S    : string;
      Seen : TList<string>;
begin
  If not assigned(aNode) or not assigned(aSubject) then exit;

  Ctx  := TRttiContext.Create;
  Seen := TList<string>.Create;
  try
    T := Ctx.GetType(aSubject.ClassType);
    If not assigned(T) then exit;

    //most derived first: a redeclared property is listed once
    For P in T.GetProperties do
    Begin
      If not P.IsReadable then continue;
      If aPublishedOnly and (P.Visibility <> mvPublished) then continue;
      If not aPublishedOnly and not (P.Visibility in [mvPublic, mvPublished]) then continue;
      If not assigned(P.PropertyType) then continue;
      If not (P.PropertyType.TypeKind in [tkInteger, tkChar, tkEnumeration, tkFloat,
                                          tkString, tkSet, tkWChar, tkLString,
                                          tkWString, tkUString, tkInt64, tkRecord,
                                          tkClass]) then continue;
      If Seen.Contains(LowerCase(P.Name)) then continue;
      Seen.Add(LowerCase(P.Name));

      Try
        V := P.GetValue(aSubject);
        S := RttiValueText(V);
      Except
        On E: Exception do
          S := '(' + E.ClassName + ')';
      End;
      aNode.AddProp(P.Name, S);
    End;
  finally
    Seen.Free;
    Ctx.Free;
  end;
end;

{ --------------------------------------------------------------------------
  Stores, objects, textures
  -------------------------------------------------------------------------- }

function vgSummaryStoreCaption(aStore: TvgObjectStore; aIndex: Integer): string;
begin
  If aStore.Name <> '' then
    Result := aStore.Name
  else
    Result := 'Store ' + IntToStr(aIndex);

  If aStore.ClassType <> TvgObjectStore then
    Result := Result + ' (' + aStore.ClassName + ')';
end;

{ Calls aProc for every texture of aStore that has a descriptor; Name is
  the descriptor item's name. }
type
  TvgTextureVisit = reference to procedure(const aName: string;
                                           aData: TvgDescriptor_Data_Texture);

procedure ForEachStoreTexture(aStore: TvgObjectStore; const aVisit: TvgTextureVisit);
  Var Res  : TvgDescriptorSet;
      I, J : Integer;
      DI   : TvgDescriptorItem;
      Arr  : TvgDescriptorArray;
      Data : TvgDescriptorData;
      N    : string;
begin
  If not assigned(aStore) then exit;
  Res := aStore.ObjectStoreRes;
  If not assigned(Res) or not assigned(Res.Descriptors) then exit;

  For I := 0 to Res.Descriptors.Count - 1 do
  Begin
    DI := Res.Descriptors.Items[I];
    If not assigned(DI) then continue;
    Arr := DI.Descriptor;
    If not (Arr is TvgDescriptorArray_Texture) then continue;

    For J := 0 to Integer(Arr.DescriptorCount) - 1 do
    Begin
      Data := Arr.DescriptorData[J];
      If not (Data is TvgDescriptor_Data_Texture) then continue;
      N := DI.Name;
      If Arr.DescriptorCount > 1 then
        N := N + '[' + IntToStr(J) + ']';
      aVisit(N, TvgDescriptor_Data_Texture(Data));
    End;
  End;
end;

function vgSummaryStoreTextureCount(aStore: TvgObjectStore): Integer;
  Var C : Integer;
begin
  C := 0;
  ForEachStoreTexture(aStore,
    procedure(const aName: string; aData: TvgDescriptor_Data_Texture)
    begin
      Inc(C);
    end);
  Result := C;
end;

const
  cTextureFormats : array[TTextureFormatKind] of string =
    ('Unknown', 'BMP', 'PNG', 'JPEG', 'GIF', 'ICO', 'WebP', 'DDS', 'KTX', 'KTX2',
     'PVR v3', 'TGA', 'QOI', 'Radiance HDR', 'OpenEXR');

procedure AddTextureNode(aParent: TvgSummaryNode; const aName, aStoreCaption: string;
                         aData: TvgDescriptor_Data_Texture; aDetail: TvgSummaryDetail);
  Var N   : TvgSummaryNode;
      F   : TvgDescriptor_PerFrame_Texture;
      Src : TvgTextureSource;
      Cap : string;
begin
  Cap := aName;
  If aStoreCaption <> '' then
    Cap := Cap + '  -  ' + aStoreCaption;
  N := aParent.AddChild(skTexture, Cap, aData);

  N.AddProp('Descriptor', aName);
  If aStoreCaption <> '' then
    N.AddProp('Store', aStoreCaption);
  N.AddIntProp('GLSL index', aData.GLSLIndex);

  F := aData.TextureFrame[0];
  If assigned(F) and F.HasTextureSource then
  Begin
    Src := F.TextureSource;
    If Src.FileName <> '' then
      N.AddProp('File', Src.FileName)
    else
      N.AddProp('File', '(embedded in the scene file)');
    N.AddProp('Format', cTextureFormats[Src.Info.FormatKind]);
    If (Src.Info.Width > 0) and (Src.Info.Height > 0) then
      N.AddProp('Size', IntToStr(Src.Info.Width) + ' x ' + IntToStr(Src.Info.Height))
    else
      N.AddProp('Size', 'unknown');
    If Src.Info.MipMapCount > 0 then
      N.AddIntProp('Mip maps', Src.Info.MipMapCount);
    N.AddBoolProp('sRGB', Src.Info.IsSRGB);
    N.AddProp('Encoded size', vgSummaryBytes(Src.DataSize));
    N.AddBoolProp('On the GPU', F.Active);

    N.Image     := Src.Stream;
    N.ImageName := Src.FileName;
    If N.ImageName = '' then
      N.ImageName := aName + '.' + LowerCase(cTextureFormats[Src.Info.FormatKind]);
  End
  else
    N.AddProp('File', '(no image loaded)');

  If aDetail = sdFull then
  Begin
    N.AddBoolProp('Shared by every frame', aData.SharedFrameData);
  End;

  vgApplySummaryProviders(aData, N, aDetail);
end;

procedure vgSummaryAddStoreTextures(aParent: TvgSummaryNode; aStore: TvgObjectStore;
                                    const aStoreCaption: string; aDetail: TvgSummaryDetail);
begin
  ForEachStoreTexture(aStore,
    procedure(const aName: string; aData: TvgDescriptor_Data_Texture)
    begin
      AddTextureNode(aParent, aName, aStoreCaption, aData, aDetail);
    end);
end;

procedure AddObjectNode(aParent: TvgSummaryNode; aObj: TvgObject; aDetail: TvgSummaryDetail);
  Var N     : TvgSummaryNode;
      S     : TvgObjectStore;
      I     : Integer;
      B     : TvgAABB;
      Lod   : TvgLodBand;
      Col   : TpvVector4;
begin
  S := aObj.DataStore;
  I := aObj.ObjIndex;
  N := aParent.AddChild(skObject, 'Object ' + IntToStr(I), aObj);

  N.AddIntProp('Index', I);
  If not assigned(S) or (I < 0) then exit;

  Try
    If S.IsObjectDeleted(I) then
    Begin
      N.AddProp('State', 'deleted');
      exit;
    End;

    N.AddIntProp('Vertices',  S.GetObjectVertexCount(I));
    N.AddIntProp('Indices',   S.GetObjectIndexCount(I));
    If S.ObjectHasInstances(I) then
      N.AddIntProp('Instances', S.GetObjectInstanceCount(I));

    N.AddBoolProp('Visible',    aObj.VisibleON);
    N.AddBoolProp('Selectable', aObj.Selectable);
    N.AddBoolProp('Locked',     aObj.LockON);
    N.AddBoolProp('Frozen',     aObj.FrozenON);

    B := S.GetObjectWorldBounds(I);
    If B.Valid then
    Begin
      N.AddVecProp('Bounds min (local)', B.Min);
      N.AddVecProp('Bounds max (local)', B.Max);
      N.AddVecProp('Size', B.Size);
    End
    else
      N.AddProp('Bounds', 'none');

    N.AddProp('Cull mode', EnumText(TypeInfo(TvgObjectCullMode), Ord(S.GetObjectCullMode(I))));

    Lod := S.GetObjectLod(I);
    If Lod.Metric <> lmNone then
      N.AddProp('Level of detail', EnumText(TypeInfo(TvgLodMetric), Ord(Lod.Metric)) +
                ' ' + vgSummaryFloat(Lod.Min) + ' .. ' + vgSummaryFloat(Lod.Max));

    If S.GetObjectColorOverride(I, Col) then
      N.AddProp('Colour override', '(' + vgSummaryFloat(Col.x) + ', ' + vgSummaryFloat(Col.y) + ', ' +
                vgSummaryFloat(Col.z) + ', ' + vgSummaryFloat(Col.w) + ')');
  Except
    On E: Exception do
      N.AddProp('Error', E.Message);
  End;

  vgApplySummaryProviders(aObj, N, aDetail);
end;

{ Adds objects aFirst .. of aStore to aNode, a page at a time; the last
  child is a "more" node that adds the next page when expanded. }
procedure AddObjectPage(aNode: TvgSummaryNode; aStore: TvgObjectStore; aFirst: Integer;
                        aDetail: TvgSummaryDetail);
  Var I, Last, Count, PageSize : Integer;
      O    : TvgObject;
      More : TvgSummaryNode;
      Next : Integer;
begin
  Count    := aStore.GetObjectCount;
  PageSize := Max(1, vgSummaryPageSize);
  Last     := Min(Count, aFirst + PageSize) - 1;

  For I := aFirst to Last do
  Begin
    O := aStore.GetObjectItem(I);
    If assigned(O) then
      AddObjectNode(aNode, O, aDetail);
  End;

  If Last < Count - 1 then
  Begin
    Next := Last + 1;
    More := aNode.AddChild(skMore, '... ' + vgSummaryCount(Count - Next) + ' more', aStore);
    More.SetExpander(
      procedure(aMore: TvgSummaryNode)
      var
        Owner : TvgSummaryNode;
      begin
        //the page goes in the Objects node, after the ones shown
        Owner := aMore.Parent;
        Owner.RemoveChild(aMore);
        AddObjectPage(Owner, aStore, Next, aDetail);
      end);
  End;
end;

function ResourceUseText(const aUse: TvgResourceUse): string;
begin
  Result := '';
  If RU_GLOBAL      in aUse then Result := Result + ', global';
  If RU_SCENE       in aUse then Result := Result + ', scene';
  If RU_OBJECTSTORE in aUse then Result := Result + ', store';
  If RU_MODEL       in aUse then Result := Result + ', model';
  If Result = '' then
    Result := 'none'
  else
    Result := Copy(Result, 3, MaxInt);
end;

procedure vgSummaryAddStore(aParent: TvgSummaryNode; aStore: TvgObjectStore;
                            aIndex: Integer; aDetail: TvgSummaryDetail);
  Var N, O   : TvgSummaryNode;
      Cap    : string;
      I      : Integer;
      Box    : TvgAABB;
      B      : TvgAABB;
      VTypes : TVertexDataTypes;
      ITypes : TInstanceDataTypes;
      VT     : TvgVertexDataType;
      IT     : TInstanceDataType;
      Shaders: string;
      Texs   : Integer;
begin
  Cap := vgSummaryStoreCaption(aStore, aIndex);
  N   := aParent.AddChild(skDataStore, Cap, aStore);

  Try
    N.AddProp('Class', aStore.ClassName);
    N.AddProp('Topology', EnumText(TypeInfo(TvgPrimitiveTopology), Ord(aStore.Topology)));
    N.AddIntProp('Objects', aStore.GetLiveObjectCount);
    N.AddIntProp('Vertices', aStore.TotalVertexCount);
    N.AddIntProp('Indices', aStore.TotalIndexCount);
    If aStore.TotalInstanceCount > 0 then
      N.AddIntProp('Instances', aStore.TotalInstanceCount);
    Texs := vgSummaryStoreTextureCount(aStore);
    N.AddIntProp('Textures', Texs);

    VTypes := [];
    For VT := Low(TvgVertexDataType) to High(TvgVertexDataType) do
      If aStore.IsVertexTypeSet(VT) then Include(VTypes, VT);
    ITypes := [];
    For IT := Low(TInstanceDataType) to High(TInstanceDataType) do
      If aStore.IsInstanceTypeSet(IT) then Include(ITypes, IT);
    N.AddProp('Vertex layout', TValue.From<TVertexDataTypes>(VTypes).ToString);
    If ITypes <> [] then
      N.AddProp('Instance layout', TValue.From<TInstanceDataTypes>(ITypes).ToString);
    N.AddProp('Index type', EnumText(TypeInfo(TIndexType), Ord(aStore.GetIndexType)));

    Shaders := aStore.BaseVertName;
    If aStore.BaseGeomName <> '' then Shaders := Shaders + ' / ' + aStore.BaseGeomName;
    If aStore.BaseFragName <> '' then Shaders := Shaders + ' / ' + aStore.BaseFragName;
    N.AddProp('Shaders', Shaders);

    N.AddBoolProp('Visible',    aStore.VisibleON);
    N.AddBoolProp('Selectable', aStore.SelectON);
    N.AddBoolProp('Locked',     aStore.LockON);
    N.AddBoolProp('Frozen',     aStore.FrozenON);
    N.AddBoolProp('In data bounds', aStore.InDataBounds);

    //bounds of its live objects, local to the scene's WorldOrigin
    Box.Reset;
    For I := 0 to aStore.GetObjectCount - 1 do
    Begin
      If not assigned(aStore.GetObjectItem(I)) then continue;
      If aStore.IsObjectDeleted(aStore.GetObjectItem(I).ObjIndex) then continue;
      B := aStore.GetObjectWorldBounds(aStore.GetObjectItem(I).ObjIndex);
      Box.GrowAABB(B);
    End;
    If Box.Valid then
    Begin
      N.AddVecProp('Bounds min (local)', Box.Min);
      N.AddVecProp('Bounds max (local)', Box.Max);
      N.AddVecProp('Size', Box.Size);
    End;

    If aDetail = sdFull then
    Begin
      N.AddProp('Resource use', ResourceUseText(aStore.ResourceUse));
      N.AddIntProp('Graphic pipelines', aStore.PipelineCount);
      N.AddBoolProp('GPU buffers made', aStore.BuffersCreated);
      N.AddBoolProp('Active', aStore.Active);
      N.AddFloatProp('Line width', aStore.LineWidth);
      N.AddFloatProp('Point size', aStore.PointSize);
      N.AddBoolProp('Depth test', aStore.DepthTest);
      N.AddIntProp('Vertex stride', aStore.GetStride(BINDING_VERTEX));
      N.AddIntProp('Wasted vertices', aStore.VertexWaste);
      N.AddIntProp('Wasted indices', aStore.IndexWaste);
    End;
  Except
    On E: Exception do
      N.AddProp('Error', E.Message);
  End;

  If (aDetail >= sdStandard) and (Texs > 0) then
    vgSummaryAddStoreTextures(N.AddChild(skGroup, 'Textures (' + IntToStr(Texs) + ')'),
                              aStore, '', aDetail);

  If (aDetail = sdFull) and (aStore.GetObjectCount > 0) then
  Begin
    O := N.AddChild(skGroup, 'Objects (' + vgSummaryCount(aStore.GetLiveObjectCount) + ')', aStore);
    O.SetExpander(
      procedure(aNode: TvgSummaryNode)
      begin
        AddObjectPage(aNode, aStore, 0, aDetail);
      end);
  End;

  vgApplySummaryProviders(aStore, N, aDetail);
end;

{ --------------------------------------------------------------------------
  Scene parts
  -------------------------------------------------------------------------- }

procedure AddCameraNode(aParent: TvgSummaryNode; const aName: string; aCam: TvgCamera;
                        aActive: Boolean; aDetail: TvgSummaryDetail);
  Var N   : TvgSummaryNode;
      Cap : string;
begin
  Cap := aName;
  If Cap = '' then Cap := aCam.Name;
  If Cap = '' then Cap := '(unnamed)';
  If aActive then Cap := Cap + '  (active)';
  N := aParent.AddChild(skCamera, Cap, aCam);

  N.AddBoolProp('Active', aActive);
  N.AddProp('Projection', EnumText(TypeInfo(TCameraProjectionType), Ord(aCam.ProjectionType)));
  N.AddVecProp('Position', aCam.Position);
  N.AddVecProp('Target',   aCam.Target);
  N.AddVecProp('Up',       aCam.UpVector);
  N.AddFloatProp('Distance', aCam.Distance);
  If aCam.ProjectionType = ptOrthographic then
    N.AddProp('Ortho extents', vgSummaryFloat(aCam.OrthLeft) + ' .. ' + vgSummaryFloat(aCam.OrthRight) +
              ' x ' + vgSummaryFloat(aCam.OrthBottom) + ' .. ' + vgSummaryFloat(aCam.OrthTop))
  else
    N.AddFloatProp('Field of view', aCam.FieldOfView);
  N.AddFloatProp('Near plane', aCam.NearPlane);
  N.AddFloatProp('Far plane',  aCam.FarPlane);
  N.AddFloatProp('Aspect ratio', aCam.AspectRatio);

  If aDetail = sdFull then
  Begin
    N.AddVecProp('Forward', aCam.ForwardVector);
    N.AddVecProp('Right',   aCam.RightVector);
    N.AddVecProp('Screen up', aCam.ViewUpVector);
    If assigned(aCam.Stereo) then
    Begin
      N.AddBoolProp('Stereo', aCam.Stereo.Enabled);
      N.AddFloatProp('Eye separation', aCam.Stereo.EyeSeparation);
      N.AddFloatProp('Convergence', aCam.Stereo.Convergence);
      N.AddBoolProp('Swap eyes', aCam.Stereo.SwapEyes);
    End;
  End;

  vgApplySummaryProviders(aCam, N, aDetail);
end;

procedure AddLightNode(aParent: TvgSummaryNode; const aLight: TvgLight; aIndex: Integer);
  Var N   : TvgSummaryNode;
      Cap : string;
begin
  Cap := aLight.Name;
  If Cap = '' then Cap := 'Light ' + IntToStr(aIndex);
  N := aParent.AddChild(skLight, Cap);

  N.AddProp('Type', EnumText(TypeInfo(TvgLightType), Ord(aLight.LightType)));
  N.AddVecProp('Colour', aLight.Color);
  N.AddFloatProp('Intensity', aLight.Intensity);
  If aLight.Range = 0 then
    N.AddProp('Range', 'infinite')
  else
    N.AddFloatProp('Range', aLight.Range);
  If aLight.LightType in [ltPoint, ltSpot] then
    N.AddVecProp('Position', aLight.Position);
  If aLight.LightType in [ltDirectional, ltSpot] then
    N.AddVecProp('Direction', aLight.Direction);
  If aLight.LightType = ltSpot then
  Begin
    N.AddFloatProp('Inner cone (deg)', RadToDeg(aLight.InnerConeAngle));
    N.AddFloatProp('Outer cone (deg)', RadToDeg(aLight.OuterConeAngle));
  End;
end;

procedure AddObjectSetNode(aParent: TvgSummaryNode; aScene: TvgScene;
                          aSet: TvgObjectSet; aIndex: Integer; aDetail: TvgSummaryDetail);
  Var N      : TvgSummaryNode;
      Cap    : string;
      Lo, Hi : TpvVector3D;
      T      : TvgSetTransform;
      I, Idx : Integer;
      Store  : TvgObjectStore;
begin
  Cap := aSet.Name;
  If Cap = '' then Cap := 'Object set ' + IntToStr(aIndex);
  N := aParent.AddChild(skObjectSet, Cap, aSet);

  If assigned(aSet.Loader) then
    N.AddProp('Loader', vgSummaryComponent(aSet.Loader))
  else
    N.AddProp('Loader', '(none)');
  N.AddIntProp('Stores', aSet.StoreCount);
  N.AddIntProp('Objects', aSet.ObjectCount);
  N.AddIntProp('Vertices', aSet.VertexCount);
  N.AddIntProp('Lights', aSet.LightCount);

  T := aSet.Transform;
  N.AddVecProp('Position', T.Position);
  N.AddVecProp('Rotation (deg)', T.Rotation);
  N.AddVecProp('Scale', T.Scale);
  N.AddProp('Pivot', EnumText(TypeInfo(TvgPivotMode), Ord(T.Pivot)));
  N.AddBoolProp('Pick whole', aSet.PickWhole);

  Try
    If aSet.GetModelBounds(Lo, Hi) then
    Begin
      N.AddVecProp('Model min', Lo);
      N.AddVecProp('Model max', Hi);
    End;
    If aSet.GetBounds(Lo, Hi) then
    Begin
      N.AddVecProp('Placed min (world)', Lo);
      N.AddVecProp('Placed max (world)', Hi);
    End
    else
      N.AddProp('Placed bounds', 'none');
  Except
    On E: Exception do
      N.AddProp('Bounds', E.Message);
  End;

  // Its stores, by the caption the Data Stores branch gives them; the
  // store itself is the subject.
  If aDetail >= sdStandard then
    For I := 0 to aSet.StoreCount - 1 do
    Begin
      Store := aSet.Stores[I];
      Idx   := aScene.SceneData.IndexOf(Store);
      N.AddChild(skInfo, vgSummaryStoreCaption(Store, Idx), Store);
    End;

  vgApplySummaryProviders(aSet, N, aDetail);
end;

procedure AddAxesNode(aRoot: TvgSummaryNode; aScene: TvgScene; aDetail: TvgSummaryDetail);
  Var N          : TvgSummaryNode;
      MinW, MaxW : TpvVector3D;
      Size       : TpvVector3D;
begin
  N := aRoot.AddChild(skAxes, 'World Axes');
  N.AddProp('Convention', EnumText(TypeInfo(TvgAxisConvention), Ord(vgAxisConvention)));
  N.AddVecProp('Up',      vgWorldUp);
  N.AddVecProp('Forward', vgWorldForward);
  N.AddVecProp('Right',   vgWorldRight);
  N.AddVecProp('World origin', aScene.WorldOrigin);

  Try
    If aScene.GetDataBounds(MinW, MaxW, False) then
    Begin
      N.AddVecProp('Data min (world)', MinW);
      N.AddVecProp('Data max (world)', MaxW);
      Size.x := MaxW.x - MinW.x;
      Size.y := MaxW.y - MinW.y;
      Size.z := MaxW.z - MinW.z;
      N.AddVecProp('Data size', Size);
      Size.x := (MaxW.x + MinW.x) * 0.5;
      Size.y := (MaxW.y + MinW.y) * 0.5;
      Size.z := (MaxW.z + MinW.z) * 0.5;
      N.AddVecProp('Data centre', Size);
    End
    else
      N.AddProp('Data bounds', 'none');
  Except
    On E: Exception do
      N.AddProp('Data bounds', E.Message);
  End;
end;

procedure AddRenderingNode(aRoot: TvgSummaryNode; aScene: TvgScene; aDetail: TvgSummaryDetail);
  Var N, C : TvgSummaryNode;
      I    : Integer;
      R    : TvgBaseRenderEngine;
      TMs  : TArray<TvgToolManager>;
begin
  N := aRoot.AddChild(skGroup, 'Rendering');
  N.AddProp('Linker', vgSummaryComponent(aScene.Linker));
  N.AddProp('Screen device', vgSummaryComponent(aScene.ScreenDevice));
  N.AddProp('Scene state', EnumText(TypeInfo(TvgSceneState), Ord(aScene.SceneState)));

  If assigned(aScene.RendererList) then
  Begin
    N.AddIntProp('Renderers', aScene.RendererList.Count);
    If aDetail >= sdStandard then
      For I := 0 to aScene.RendererList.Count - 1 do
      Begin
        R := aScene.RendererList[I];
        If not assigned(R) then continue;
        C := N.AddChild(skComponent, 'Renderer: ' + vgSummaryComponent(R), R);
        C.AddBoolProp('Active', R.Active);
        If aDetail = sdFull then
          vgSummaryAddRtti(C, R, True);
        vgApplySummaryProviders(R, C, aDetail);
      End;
  End;

  TMs := aScene.GetToolManagers;
  N.AddIntProp('Tool managers', Length(TMs));
  If aDetail >= sdStandard then
    For I := 0 to High(TMs) do
    Begin
      C := N.AddChild(skComponent, 'Tool manager: ' + vgSummaryComponent(TMs[I]), TMs[I]);
      If aDetail = sdFull then
        vgSummaryAddRtti(C, TMs[I], True);
      vgApplySummaryProviders(TMs[I], C, aDetail);
    End;

  If assigned(aScene.Linker) and (aDetail = sdFull) then
  Begin
    C := N.AddChild(skComponent, 'Linker: ' + vgSummaryComponent(aScene.Linker), aScene.Linker);
    vgSummaryAddRtti(C, aScene.Linker, True);
  End;
end;

procedure AddLoaderNode(aRoot: TvgSummaryNode; aLoader: TvgSceneLoaderStorer;
                        aDetail: TvgSummaryDetail);
  Var N, W : TvgSummaryNode;
      I    : Integer;
begin
  N := aRoot.AddChild(skComponent, 'Loaded By: ' + vgSummaryComponent(aLoader), aLoader);
  vgSummaryAddRtti(N, aLoader, True);

  If Length(aLoader.Warnings) > 0 then
  Begin
    W := N.AddChild(skGroup, 'Warnings (' + IntToStr(Length(aLoader.Warnings)) + ')');
    For I := 0 to High(aLoader.Warnings) do
      W.AddChild(skInfo, aLoader.Warnings[I]);
  End
  else
    N.AddProp('Warnings', 'none');

  vgApplySummaryProviders(aLoader, N, aDetail);
end;

function vgBuildSceneSummary(aScene: TvgScene; aDetail: TvgSummaryDetail;
                             aLoader: TvgSceneLoaderStorer): TvgSummaryNode;
  Var Root, G, X : TvgSummaryNode;
      I, Texs    : Integer;
      Names      : TArray<string>;
      ActiveName : string;
      Active     : TvgCamera;
      Cam        : TvgCamera;
      E          : TvgSceneExtension;
      Sections   : TArray<TvgSummarySectionProc>;
      Store      : TvgObjectStore;
      Objs, Verts: Int64;
begin
  If not assigned(aScene) then
  Begin
    Result := TvgSummaryNode.Create(nil, skScene, '(no scene)');
    Result.Detail := aDetail;
    exit;
  End;

  Root := TvgSummaryNode.Create(nil, skScene, vgSummaryComponent(aScene), aScene);
  Root.Detail := aDetail;
  Result := Root;

  //--- totals on the root ---------------------------------------------------
  Objs  := 0;
  Verts := 0;
  Texs  := 0;
  For I := 0 to aScene.SceneData.Count - 1 do
  Begin
    Store := aScene.SceneData[I];
    If not assigned(Store) then continue;
    Inc(Objs,  Store.GetLiveObjectCount);
    Inc(Verts, Store.TotalVertexCount);
    Inc(Texs,  vgSummaryStoreTextureCount(Store));
  End;

  Root.AddProp('Class', aScene.ClassName);
  If assigned(aScene.Owner) then
    Root.AddProp('Owner', vgSummaryComponent(aScene.Owner));
  Root.AddProp('State', EnumText(TypeInfo(TvgSceneState), Ord(aScene.SceneState)));
  Root.AddBoolProp('Active', aScene.Active);
  Root.AddIntProp('Data stores', aScene.SceneData.Count);
  Root.AddIntProp('Object sets', aScene.ObjectSetCount);
  Root.AddIntProp('Objects', Objs);
  Root.AddIntProp('Vertices', Verts);
  Root.AddIntProp('Textures', Texs);
  Root.AddIntProp('Cameras', aScene.Cameras.GetCameraCount);
  If assigned(aScene.Lights) then
    Root.AddIntProp('Lights', aScene.Lights.Count);
  Root.AddIntProp('Extensions', aScene.ExtensionCount);
  Root.AddVecProp('World origin', aScene.WorldOrigin);

  //--- data stores ----------------------------------------------------------
  G := Root.AddChild(skGroup, 'Data Stores (' + IntToStr(aScene.SceneData.Count) + ')');
  G.AddIntProp('Stores', aScene.SceneData.Count);
  G.AddIntProp('Objects', Objs);
  G.AddIntProp('Vertices', Verts);
  If aDetail >= sdStandard then
    For I := 0 to aScene.SceneData.Count - 1 do
      If assigned(aScene.SceneData[I]) then
        vgSummaryAddStore(G, aScene.SceneData[I], I, aDetail);

  //--- object sets: what each loader put in, and where ----------------------
  G := Root.AddChild(skGroup, 'Object Sets (' + IntToStr(aScene.ObjectSetCount) + ')');
  G.AddIntProp('Sets', aScene.ObjectSetCount);
  If aDetail >= sdStandard then
    For I := 0 to aScene.ObjectSetCount - 1 do
      If assigned(aScene.GetObjectSet(I)) then
        AddObjectSetNode(G, aScene, aScene.GetObjectSet(I), I, aDetail);

  //--- every texture, for browsing images -----------------------------------
  G := Root.AddChild(skGroup, 'Textures (' + IntToStr(Texs) + ')');
  G.AddIntProp('Textures', Texs);
  If aDetail >= sdStandard then
    For I := 0 to aScene.SceneData.Count - 1 do
      If assigned(aScene.SceneData[I]) then
        vgSummaryAddStoreTextures(G, aScene.SceneData[I],
                                  vgSummaryStoreCaption(aScene.SceneData[I], I), aDetail);

  //--- cameras --------------------------------------------------------------
  Names  := aScene.Cameras.GetCameraNames;
  Active := aScene.Cameras.GetActiveCamera;
  G := Root.AddChild(skGroup, 'Cameras (' + IntToStr(Length(Names)) + ')');
  ActiveName := '(none)';
  For I := 0 to High(Names) do
    If assigned(Active) and (aScene.Cameras.GetCamera(Names[I]) = Active) then
      ActiveName := Names[I];
  G.AddProp('Active camera', ActiveName);
  If aDetail >= sdStandard then
    For I := 0 to High(Names) do
    Begin
      Cam := aScene.Cameras.GetCamera(Names[I]);
      If assigned(Cam) then
        AddCameraNode(G, Names[I], Cam, Cam = Active, aDetail);
    End;

  //--- world axes -----------------------------------------------------------
  AddAxesNode(Root, aScene, aDetail);

  //--- lights ---------------------------------------------------------------
  If assigned(aScene.Lights) then
  Begin
    G := Root.AddChild(skGroup, 'Lights (' + IntToStr(aScene.Lights.Count) + ')');
    If aDetail >= sdStandard then
      For I := 0 to aScene.Lights.Count - 1 do
        AddLightNode(G, aScene.Lights[I], I);
  End;

  //--- extensions -----------------------------------------------------------
  G := Root.AddChild(skGroup, 'Extensions (' + IntToStr(aScene.ExtensionCount) + ')');
  If aDetail >= sdStandard then
    For I := 0 to aScene.ExtensionCount - 1 do
    Begin
      E := aScene.GetExtension(I);
      If not assigned(E) then continue;
      X := G.AddChild(skExtension, E.ClassName, E);
      vgSummaryAddRtti(X, E, False);
      vgApplySummaryProviders(E, X, aDetail);
    End;

  //--- rendering ------------------------------------------------------------
  AddRenderingNode(Root, aScene, aDetail);

  //--- the loader -----------------------------------------------------------
  If assigned(aLoader) then
    AddLoaderNode(Root, aLoader, aDetail);

  //--- registered sections, then providers for the scene itself -------------
  If assigned(gSections) then
  Begin
    Sections := gSections.ToArray;
    For I := 0 to High(Sections) do
    Try
      Sections[I](aScene, Root, aDetail);
    Except
      On Ex: Exception do
        Root.AddProp('Section error', Ex.Message);
    End;
  End;

  vgApplySummaryProviders(aScene, Root, aDetail);
end;

initialization

finalization
  FreeAndNil(gProviders);
  FreeAndNil(gSections);

end.
