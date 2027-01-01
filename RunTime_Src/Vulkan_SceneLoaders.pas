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

{ Scene loader registry.

  TvgSceneLoaderStorer is abstract: each file format has its own descendant
  (TvgSceneLoader_OBJ, TvgSceneLoaderStorer_STL).  A loader
  registers itself here once, so that a data module, the Object Inspector and
  the designer can offer "load this file with that loader" without knowing
  the loader's class:

      initialization
        RegisterSceneLoader(TvgSceneLoaderStorer_STL, 'STL',
                            'STL mesh', '.stl', 'FileName');
      finalization
        UnregisterSceneLoader(TvgSceneLoaderStorer_STL);

  aFileNameProp names the loader's published string property that takes the
  file to load; vgLoadSceneFile sets it through RTTI and calls LoadScene.

  Core runtime unit (VulkanPkgR290/R370): no VCL, no design-time units. }

unit Vulkan_SceneLoaders;

interface

uses
  System.SysUtils,
  System.Classes,
  System.TypInfo,
  System.Generics.Collections,
  Vulkan_Components_Scene_Renderer,
  Vulkan_Components_Lookups;

type
  TvgSceneLoaderStorerClass = class of TvgSceneLoaderStorer;

  TvgSceneLoaderInfo = record
    Name         : string;                     //'STL' - what SceneLoaderType holds
    Description  : string;                     //'STL mesh'
    Extensions   : string;                     //'.gltf;.glb'
    FileNameProp : string;                     //published string property taking the file
    LoaderClass  : TvgSceneLoaderStorerClass;

    Function HandlesFile(const aFileName: string): Boolean;
    Function DialogFilter: string;             //'STL mesh (*.stl)|*.stl'
  end;

  EvgSceneLoaderError = class(Exception);
  // The load-options dialog was cancelled: nothing was loaded.  An EAbort,
  // so a VCL or FMX application shows no message for it.
  EvgSceneLoadCancelled = class(EAbort);

  { Shown by vgLoadSceneFile (and vgAppendSceneFile) after the loader has
    its file name and before it loads, when the loader has options
    (vgSceneLoaderOptions).  Returns False to cancel the load.  Set by
    Vulkan_LoadOptionsVCL's vgUseLoadOptionsDialog, or by your own. }
  TvgSceneLoadOptionsFunc = reference to function(aLoader: TvgSceneLoaderStorer;
                                                  const aFileName: string): Boolean;

procedure RegisterSceneLoader(aClass: TvgSceneLoaderStorerClass;
                              const aName, aDescription, aExtensions: string;
                              const aFileNameProp: string = 'FileName');
procedure UnregisterSceneLoader(aClass: TvgSceneLoaderStorerClass);

function  SceneLoaders: TArray<TvgSceneLoaderInfo>;
function  FindSceneLoader(const aName: string; out aInfo: TvgSceneLoaderInfo): Boolean;
function  FindSceneLoaderClass(aClass: TClass; out aInfo: TvgSceneLoaderInfo): Boolean;
function  FindSceneLoaderForFile(const aFileName: string; out aInfo: TvgSceneLoaderInfo): Boolean;

{ Open-dialog filter: every registered format first, then each one, then
  all files. }
function  SceneLoaderDialogFilter: string;

{ The options a pre-load dialog offers for aLoader: its class's
  LoadOptionNames that it really publishes, less its registered file-name
  property, and then PickWhole, which every loader has (select the model as
  one, or its parts).  Empty: no dialog. }
function  vgSceneLoaderOptions(aLoader: TvgSceneLoaderStorer): TArray<PPropInfo>;

{ An option's value as text and back (enumerations and sets by name, numbers
  in the current locale, as the Object Inspector shows them).
  vgSetLoadOptionText raises EvgSceneLoaderError naming the option when the
  text does not fit it. }
function  vgLoadOptionText(aLoader: TvgSceneLoaderStorer; aProp: PPropInfo): string;
procedure vgSetLoadOptionText(aLoader: TvgSceneLoaderStorer; aProp: PPropInfo; const aText: string);

{ What the user last chose for this loader class in this session, so a
  loader vgLoadSceneFile makes for each load starts from it.
  vgRememberLoadOptions keeps aLoader's options; vgRecallLoadOptions puts
  them back on aLoader (nothing if none were kept);
  vgForgetLoadOptions drops them all. }
procedure vgRememberLoadOptions(aLoader: TvgSceneLoaderStorer);
procedure vgRecallLoadOptions(aLoader: TvgSceneLoaderStorer);
procedure vgForgetLoadOptions;

var
  { nil (the default): no dialog.  See TvgSceneLoadOptionsFunc. }
  vgSceneLoadOptions : TvgSceneLoadOptionsFunc = nil;

{ Loads aFileName into aScene.

  With a given aLoader the file replaces only that loader's object set
  (TvgObjectSet), so several loaders compose one scene.  With none, a loader
  is made for the load and the file replaces the whole scene; what it
  loaded still becomes a set of its own, with no loader, named after the
  file (TvgScene.AddObjectSetFor), so it is picked whole as the loader's
  PickWhole says.

    aLoader       a loader to use (e.g. one dropped on a form, carrying its
                  own settings) - or nil to create one of aLoaderType just
                  for this load.
    aLoaderType   registered loader name; '' picks one by aLoader's class or
                  by the file's extension.

  Raises EvgSceneLoaderError with the reason when it can't. }
procedure vgLoadSceneFile(aScene: TvgScene; const aFileName: string;
                          aLoader: TvgSceneLoaderStorer = nil;
                          const aLoaderType: string = ''); Overload;

{ The same, also handing back the loader's Warnings: what the load got past
  without failing, such as an OBJ material library that was not found.
  Empty after a clean load. }
procedure vgLoadSceneFile(aScene: TvgScene; const aFileName: string;
                          out aWarnings: TArray<string>;
                          aLoader: TvgSceneLoaderStorer = nil;
                          const aLoaderType: string = ''); Overload;

{ Adds aFileName's contents to aScene, keeping what is already there, and
  returns the stores it added - for a TvgInstanceSet, say.

  The file is loaded into a private staging scene (with aScene's
  WorldOrigin) by the same loaders as vgLoadSceneFile, so any registered
  format works and no loader needs to know; its stores are then moved into
  aScene with AddDataStoreLive.  Only the geometry is added: the file's
  lights (a warning says how many) and cameras are not, and nor is a
  layer/hierarchy model - vgLoadSceneFile builds none either.  A load that
  fails raises with aScene untouched.  A given aLoader must have no Scene:
  pointing a loader at another scene clears the one it had.  The stores
  added become a set of their own in aScene, with no loader, named after
  the file (TvgScene.AddObjectSetFor), picked whole as the loader's
  PickWhole says. }
function vgAppendSceneFile(aScene: TvgScene; const aFileName: string;
                           aLoader: TvgSceneLoaderStorer = nil;
                           const aLoaderType: string = ''): TArray<TvgObjectStore>; Overload;
function vgAppendSceneFile(aScene: TvgScene; const aFileName: string;
                           out aWarnings: TArray<string>;
                           aLoader: TvgSceneLoaderStorer = nil;
                           const aLoaderType: string = ''): TArray<TvgObjectStore>; Overload;

resourcestring
  vgSLNoScene       = 'No scene to load into.';
  vgSLLoaderHasScene = 'A loader given to vgAppendSceneFile must have no Scene: pointing it at another clears the one it has.';
  vgSLLightsSkipped = '%d light(s) in the file were not added: appending adds geometry only.';
  vgSLNotReady      = 'The scene is not ready to take more data.';
  vgSLNoFile        = 'No scene file given.';
  vgSLFileMissing   = 'Scene file not found: %s';
  vgSLNoLoaderType  = 'No scene loader is registered with the name "%s".';
  vgSLNoLoaderExt   = 'No scene loader is registered for "%s" files.  Install the package that provides one.';
  vgSLNoFileProp    = '%s has no published string property "%s" to take the file name.';
  vgSLCancelled     = 'Loading %s was cancelled.';
  vgSLBadOption     = '"%s" is not a valid value for %s.';

implementation


var
  gLoaders : TList<TvgSceneLoaderInfo> = nil;
  gRemembered : TObjectDictionary<string, TStringList> = nil;

function Loaders: TList<TvgSceneLoaderInfo>;
begin
  If not assigned(gLoaders) then
    gLoaders := TList<TvgSceneLoaderInfo>.Create;
  Result := gLoaders;
end;

{ TvgSceneLoaderInfo }

function TvgSceneLoaderInfo.HandlesFile(const aFileName: string): Boolean;
  Var Name, Ext : string;
begin
  //By the end of the name, so a compound extension ('.wrl.gz') matches
  //where ExtractFileExt would only see '.gz'.
  Result := False;
  Name := LowerCase(ExtractFileName(aFileName));
  For Ext in LowerCase(Extensions).Split([';']) do
    If (Ext <> '') and (Length(Name) > Length(Ext)) and Name.EndsWith(Ext) then
      Exit(True);
end;

function TvgSceneLoaderInfo.DialogFilter: string;
  Var Mask : string;
begin
  //'.stl;.stla' -> '*.stl;*.stla'
  Mask   := '*' + StringReplace(Extensions, ';', ';*', [rfReplaceAll]);
  Result := Format('%s (%s)|%s', [Description, Mask, Mask]);
end;

{ registry }

procedure RegisterSceneLoader(aClass: TvgSceneLoaderStorerClass;
                              const aName, aDescription, aExtensions: string;
                              const aFileNameProp: string = 'FileName');
  Var Info : TvgSceneLoaderInfo;
      I    : Integer;
begin
  If not assigned(aClass) then exit;

  Info.Name         := aName;
  Info.Description  := aDescription;
  Info.Extensions   := aExtensions;
  Info.FileNameProp := aFileNameProp;
  Info.LoaderClass  := aClass;

  If Info.Name = '' then
    Info.Name := aClass.ClassName;
  If Info.Description = '' then
    Info.Description := Info.Name;

  //re-registering replaces (a package reloaded in the IDE)
  For I := Loaders.Count - 1 downto 0 do
    If (Loaders[I].LoaderClass = aClass) or SameText(Loaders[I].Name, Info.Name) then
      Loaders.Delete(I);

  Loaders.Add(Info);

  //a dropped loader must stream from a .dfm
  RegisterClass(aClass);
end;

procedure UnregisterSceneLoader(aClass: TvgSceneLoaderStorerClass);
  Var I : Integer;
begin
  If not assigned(gLoaders) then exit;

  For I := gLoaders.Count - 1 downto 0 do
    If gLoaders[I].LoaderClass = aClass then
      gLoaders.Delete(I);
end;

function SceneLoaders: TArray<TvgSceneLoaderInfo>;
begin
  Result := Loaders.ToArray;
end;

function FindSceneLoader(const aName: string; out aInfo: TvgSceneLoaderInfo): Boolean;
  Var Info : TvgSceneLoaderInfo;
begin
  For Info in Loaders do
    If SameText(Info.Name, aName) then
    Begin
      aInfo := Info;
      Exit(True);
    End;
  Result := False;
end;

function FindSceneLoaderClass(aClass: TClass; out aInfo: TvgSceneLoaderInfo): Boolean;
  Var Info : TvgSceneLoaderInfo;
begin
  //most derived registration wins: exact class first, then an ancestor
  For Info in Loaders do
    If Info.LoaderClass = aClass then
    Begin
      aInfo := Info;
      Exit(True);
    End;

  For Info in Loaders do
    If assigned(aClass) and aClass.InheritsFrom(Info.LoaderClass) then
    Begin
      aInfo := Info;
      Exit(True);
    End;

  Result := False;
end;

function FindSceneLoaderForFile(const aFileName: string; out aInfo: TvgSceneLoaderInfo): Boolean;
  Var Info : TvgSceneLoaderInfo;
begin
  For Info in Loaders do
    If Info.HandlesFile(aFileName) then
    Begin
      aInfo := Info;
      Exit(True);
    End;
  Result := False;
end;

function SceneLoaderDialogFilter: string;
  Var Info    : TvgSceneLoaderInfo;
      AllMask : string;
begin
  Result  := '';
  AllMask := '';

  For Info in Loaders do
  Begin
    If AllMask <> '' then AllMask := AllMask + ';';
    AllMask := AllMask + '*' + StringReplace(Info.Extensions, ';', ';*', [rfReplaceAll]);
    Result  := Result + '|' + Info.DialogFilter;
  End;

  If AllMask <> '' then
    Result := 'All scene files|' + AllMask + Result + '|';

  Result := Result + 'All files (*.*)|*.*';
end;

function vgSceneLoaderOptions(aLoader: TvgSceneLoaderStorer): TArray<PPropInfo>;
  Var Info     : TvgSceneLoaderInfo;
      FileProp : string;
      Name     : string;
      Prop     : PPropInfo;
begin
  Result := nil;
  If not assigned(aLoader) then exit;
  FileProp := 'FileName';
  If FindSceneLoaderClass(aLoader.ClassType, Info) and (Info.FileNameProp <> '') then
    FileProp := Info.FileNameProp;
  For Name in aLoader.LoadOptionNames do
  Begin
    If SameText(Name, FileProp) then Continue;
    If SameText(Name, 'PickWhole') then Continue;   // added last, below
    Prop := GetPropInfo(aLoader, Name);
    If assigned(Prop) and assigned(Prop^.SetProc) then
      Result := Result + [Prop];
  End;
  Prop := GetPropInfo(aLoader, 'PickWhole');
  If assigned(Prop) and assigned(Prop^.SetProc) then
    Result := Result + [Prop];
end;

function vgLoadOptionText(aLoader: TvgSceneLoaderStorer; aProp: PPropInfo): string;
begin
  Result := '';
  If not assigned(aLoader) or not assigned(aProp) then exit;
  Case aProp^.PropType^^.Kind of
    tkInteger          : Result := IntToStr(GetOrdProp(aLoader, aProp));
    tkInt64            : Result := IntToStr(GetInt64Prop(aLoader, aProp));
    tkFloat            : Result := FloatToStr(GetFloatProp(aLoader, aProp));
    tkEnumeration      : Result := GetEnumProp(aLoader, aProp);
    tkSet              : Result := GetSetProp(aLoader, aProp, False);
    tkString, tkLString, tkUString, tkWString
                       : Result := GetStrProp(aLoader, aProp);
  End;
end;

procedure vgSetLoadOptionText(aLoader: TvgSceneLoaderStorer; aProp: PPropInfo; const aText: string);
  Var I : Int64;
      F : Extended;
begin
  If not assigned(aLoader) or not assigned(aProp) then exit;
  Try
    Case aProp^.PropType^^.Kind of
      tkInteger, tkInt64 :
        Begin
          If not TryStrToInt64(Trim(aText), I) then Abort;
          If aProp^.PropType^^.Kind = tkInt64 then
            SetInt64Prop(aLoader, aProp, I)
          else
            SetOrdProp(aLoader, aProp, Integer(I));
        End;
      tkFloat :
        Begin
          If not TryStrToFloat(Trim(aText), F) then Abort;
          SetFloatProp(aLoader, aProp, F);
        End;
      tkEnumeration : SetEnumProp(aLoader, aProp, Trim(aText));
      tkSet         : SetSetProp(aLoader, aProp, aText);
      tkString, tkLString, tkUString, tkWString
                    : SetStrProp(aLoader, aProp, aText);
    End;
  Except
    on E: EvgSceneLoaderError do raise;
    on Exception do
      raise EvgSceneLoaderError.CreateFmt(vgSLBadOption, [aText, String(aProp^.Name)]);
  End;
end;

procedure vgRememberLoadOptions(aLoader: TvgSceneLoaderStorer);
  Var List : TStringList;
      Prop : PPropInfo;
begin
  If not assigned(aLoader) then exit;
  If not assigned(gRemembered) then
    gRemembered := TObjectDictionary<string, TStringList>.Create([doOwnsValues]);
  List := TStringList.Create;
  For Prop in vgSceneLoaderOptions(aLoader) do
    List.Add(String(Prop^.Name) + List.NameValueSeparator + vgLoadOptionText(aLoader, Prop));
  gRemembered.AddOrSetValue(aLoader.ClassName, List);
end;

procedure vgRecallLoadOptions(aLoader: TvgSceneLoaderStorer);
  Var List : TStringList;
      Prop : PPropInfo;
      Name : string;
begin
  If not assigned(aLoader) or not assigned(gRemembered) then exit;
  If not gRemembered.TryGetValue(aLoader.ClassName, List) then exit;
  For Prop in vgSceneLoaderOptions(aLoader) do
  Begin
    Name := String(Prop^.Name);
    If List.IndexOfName(Name) >= 0 then
      Try
        vgSetLoadOptionText(aLoader, Prop, List.ValueFromIndex[List.IndexOfName(Name)]);
      Except
        on EvgSceneLoaderError do ;   //a value that no longer fits: keep the loader's
      End;
  End;
end;

procedure vgForgetLoadOptions;
begin
  If assigned(gRemembered) then
    gRemembered.Clear;
end;

procedure vgLoadSceneFile(aScene: TvgScene; const aFileName: string;
                          aLoader: TvgSceneLoaderStorer = nil;
                          const aLoaderType: string = '');
  Var Warnings : TArray<string>;
begin
  vgLoadSceneFile(aScene, aFileName, Warnings, aLoader, aLoaderType);
end;

procedure vgLoadSceneFile(aScene: TvgScene; const aFileName: string;
                          out aWarnings: TArray<string>;
                          aLoader: TvgSceneLoaderStorer = nil;
                          const aLoaderType: string = '');
  Var Info     : TvgSceneLoaderInfo;
      Loader   : TvgSceneLoaderStorer;
      Owned    : Boolean;
      PropInfo : PPropInfo;
begin
  If not assigned(aScene) then
    raise EvgSceneLoaderError.Create(vgSLNoScene);

  If Trim(aFileName) = '' then
    raise EvgSceneLoaderError.Create(vgSLNoFile);

  If not FileExists(aFileName) then
    raise EvgSceneLoaderError.CreateFmt(vgSLFileMissing, [aFileName]);

  //which loader: the named type, else the given loader's, else by extension
  If aLoaderType <> '' then
  Begin
    If not FindSceneLoader(aLoaderType, Info) then
      raise EvgSceneLoaderError.CreateFmt(vgSLNoLoaderType, [aLoaderType]);
  End
  else
  If assigned(aLoader) then
  Begin
    If not FindSceneLoaderClass(aLoader.ClassType, Info) then
    Begin
      //unregistered loader component: assume the usual property name
      Info := Default(TvgSceneLoaderInfo);
      Info.Name         := aLoader.ClassName;
      Info.FileNameProp := 'FileName';
      Info.LoaderClass  := TvgSceneLoaderStorerClass(aLoader.ClassType);
    End;
  End
  else
  If not FindSceneLoaderForFile(aFileName, Info) then
    raise EvgSceneLoaderError.CreateFmt(vgSLNoLoaderExt, [ExtractFileExt(aFileName)]);

  //a given loader of another type can't do this file: use a fresh one
  Owned := not assigned(aLoader) or not aLoader.InheritsFrom(Info.LoaderClass);
  If Owned then
  Begin
    Loader := Info.LoaderClass.Create(nil);
    //a loader made just for this load replaces the whole scene, as every
    //load did before object sets: it is freed straight after, so a set of
    //its own would outlive it with nothing to reload it
    Loader.ReplacesScene := True;
  End
  else
    Loader := aLoader;

  Try
    PropInfo := GetPropInfo(Loader, Info.FileNameProp);
    If not assigned(PropInfo) or not assigned(PropInfo^.SetProc) or
       not (PropInfo^.PropType^.Kind in [tkString, tkLString, tkUString, tkWString]) then
      raise EvgSceneLoaderError.CreateFmt(vgSLNoFileProp, [Loader.ClassName, Info.FileNameProp]);

    SetStrProp(Loader, PropInfo, aFileName);

    //the options dialog, before the scene is touched: cancelling leaves it
    If assigned(vgSceneLoadOptions) and (Length(vgSceneLoaderOptions(Loader)) > 0) then
      If not vgSceneLoadOptions(Loader, aFileName) then
        raise EvgSceneLoadCancelled.CreateFmt(vgSLCancelled, [ExtractFileName(aFileName)]);

    //TvgSceneLoaderStorer.SetScene clears the loader's previous scene, so
    //only point it at the scene when it changes
    If Loader.Scene <> aScene then
      Loader.Scene := aScene;

    Loader.LoadScene;
    aWarnings := Copy(Loader.Warnings);   //before an owned loader is freed
  Finally
    If Owned then
      Loader.Free;
  End;
end;

function vgAppendSceneFile(aScene: TvgScene; const aFileName: string;
                           aLoader: TvgSceneLoaderStorer = nil;
                           const aLoaderType: string = ''): TArray<TvgObjectStore>;
  Var Warnings : TArray<string>;
begin
  Result := vgAppendSceneFile(aScene, aFileName, Warnings, aLoader, aLoaderType);
end;

function vgAppendSceneFile(aScene: TvgScene; const aFileName: string;
                           out aWarnings: TArray<string>;
                           aLoader: TvgSceneLoaderStorer = nil;
                           const aLoaderType: string = ''): TArray<TvgObjectStore>;
  Var Staging : TvgScene;
      Stores  : TArray<TvgObjectStore>;
      S       : TvgObjectStore;
      I       : Integer;
      Whole   : Boolean;
      NewSet  : TvgObjectSet;
begin
  Result := nil;
  If not assigned(aScene) then
    raise EvgSceneLoaderError.Create(vgSLNoScene);
  If assigned(aLoader) and assigned(aLoader.Scene) then
    raise EvgSceneLoaderError.Create(vgSLLoaderHasScene);
  //AddDataStoreLive takes stores only from a scene loaded or loading
  If not (aScene.SceneState in [SS_READY, SS_LOADING]) then
    raise EvgSceneLoaderError.Create(vgSLNotReady);

  Staging := TvgScene.Create(nil);
  Try
    //positions arrive relative to the origin of the scene they will join
    Staging.WorldOrigin := aScene.WorldOrigin;

    vgLoadSceneFile(Staging, aFileName, aWarnings, aLoader, aLoaderType);

    If Staging.Lights.Count > 0 then
      aWarnings := aWarnings + [Format(vgSLLightsSkipped, [Staging.Lights.Count])];

    SetLength(Stores, Staging.SceneData.Count);
    For I := 0 to High(Stores) do
      Stores[I] := Staging.SceneData[I];

    //Picked whole or by parts, as the load was told (its set's PickWhole).
    Whole := True;
    For I := 0 to High(Stores) do
      If assigned(Stores[I].ObjectSet) then
      Begin
        Whole := Stores[I].ObjectSet.PickWhole;
        Break;
      End;

    //What goes with the stores - level-of-detail groups - while their
    //objects are still in the staging scene.
    Staging.MoveExtensionsTo(aScene);

    For I := 0 to High(Stores) do
    Begin
      S := Stores[I];
      Staging.ExtractDataStore(S);
      If not aScene.AddDataStoreLive(S) then
      Begin
        //refused (checked for above, so unexpected): this one is the
        //caller's to free; the rest go with the staging scene
        S.Free;
        raise EvgSceneLoaderError.Create(vgSLNotReady);
      End;
      Result := Result + [S];
    End;

    //The file is one model in its new scene too: a set of its own.
    NewSet := aScene.AddObjectSetFor(ExtractFileName(aFileName), Result);
    If assigned(NewSet) then
      NewSet.PickWhole := Whole;
  Finally
    //A caller's loader must not keep the staging scene.  Last: letting go
    //clears the scene it had, so only once the stores have left it.
    If assigned(aLoader) and (aLoader.Scene = Staging) then
      aLoader.Scene := nil;
    Staging.Free;
  End;
end;

initialization

finalization
  FreeAndNil(gRemembered);
  FreeAndNil(gLoaders);

end.
