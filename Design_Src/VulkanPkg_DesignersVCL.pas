unit VulkanPkg_DesignersVCL;

interface

  Uses
  System.Classes,
  Vcl.Dialogs,
  DesignIntf,
  DesignEditors,
  Vulkan_Components,
  Vulkan_WindowVCL,
  Vulkan_CommandLineVCL;

Type
  { The window's right-click menu: the title line and About, as on the
    other Vulkan Graphics components. }
  TvgWindowVCLEditor = class(TComponentEditor)
  public
    function  GetVerbCount: Integer; override;
    function  GetVerb(Index: Integer): string; override;
    procedure ExecuteVerb(Index: Integer); override;
  end;



procedure Register;


implementation


{ TvgWindowVCLEditor }

function TvgWindowVCLEditor.GetVerbCount: Integer;
begin
  Result := 2;
end;

function TvgWindowVCLEditor.GetVerb(Index: Integer): string;
begin
  case Index of
      0: Result := vgDesignTitle(Component);
      1: Result := '&About this component...';
  else
      Result := '';
  end;
end;

procedure TvgWindowVCLEditor.ExecuteVerb(Index: Integer);
begin
  case Index of
      0: ; // nothing to do
      1: MessageDlg(vgDesignTitle(Component) + sLineBreak + 'built by Datavis', mtInformation, [mbOK], 0);
  end;
end;

procedure Register;
begin

   RegisterComponents('Vulkan Graphics', [TvgWindowVCL, TvgCommandLineVCL]);
   RegisterComponentEditor(TvgWindowVCL, TvgWindowVCLEditor);

 //  RegisterComponentEditor (TvcInstance, TvcInstanceEditor);

end;

end.
