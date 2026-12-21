unit Vulkan_StereoComposite;

(******************************************************************************
 *  Puts a stereo pair together in the window with a shader pass - for the    *
 *  displays that a plain copy of each eye into its half cannot do:           *
 *                                                                            *
 *    headset viewer - each eye bent for its lens (StereoDistort.frag)        *
 *    anaglyph       - both eyes over the whole window (StereoAnaglyph.frag)  *
 *                                                                            *
 *  Owned by the linker while TvgLinker.ComposesStereo, and rebuilt with its  *
 *  swap chain.  A render pass of its own, so it is the same whichever path   *
 *  the scene takes.  Recorded by TvgFrame.RecordStereoComposite, which does  *
 *  the layout transitions round it.                                          *
 ******************************************************************************)

{$INCLUDE VulkanPackage.inc}

interface

uses
  System.SysUtils,
  System.Classes,
  Vulkan,
  PasVulkan.Types,
  PasVulkan.Framework,
  Vulkan_StereoViewer,
  Vulkan_Components_Lookups,
  Vulkan_Components;

type
  TvgStereoComposer = class
  private type
    // As both fragment shaders declare it: std430, 52 bytes.
    TPush = record
      Map      : array[0..3] of TvkFloat;
      Tangents : array[0..3] of TvkFloat;
      Bend     : array[0..3] of TvkFloat;
      Layer    : TvkInt32;
    end;
  private
    fLinker     : TvgLinker;
    fDevice     : TpvVulkanDevice;
    fRenderPass : TVkRenderPass;
    fFrameBufs  : array of TVkFramebuffer;
    fSampler    : TVkSampler;
    fSetLayout  : TVkDescriptorSetLayout;
    fPool       : TVkDescriptorPool;
    fSets       : array of TVkDescriptorSet;   // per frame slot
    fViews      : array of TVkImageView;       // what each set holds
    fLayout     : TVkPipelineLayout;
    fPipeline   : TVkPipeline;
    function  LoadShader(const aFile: string): TVkShaderModule;
    procedure CreatePass;
    procedure CreateDescriptors;
    procedure CreatePipeline;
    procedure Release;
  public
    constructor Create(aLinker: TvgLinker);
    destructor  Destroy; override;

    // The three .spv files are where shaders are looked for.
    class function ShadersFound: Boolean; static;

    { Draws the eyes' layers (aEyes, SHADER_READ_ONLY) into swapchain image
      aImage (COLOR_ATTACHMENT, left so). }
    procedure Record_(aCB: TvgCommandBuffer; aFrame, aImage: Integer; aEyes: TVkImageView);
  end;

implementation

const
  SPV_VERT     = 'StereoComposite_vert.spv';
  SPV_DISTORT  = 'StereoDistort_frag.spv';
  SPV_ANAGLYPH = 'StereoAnaglyph_frag.spv';

class function TvgStereoComposer.ShadersFound: Boolean;
begin
  Result := (vgFindShaderFile(SPV_VERT) <> '') and (vgFindShaderFile(SPV_DISTORT) <> '') and
            (vgFindShaderFile(SPV_ANAGLYPH) <> '');
end;

constructor TvgStereoComposer.Create(aLinker: TvgLinker);
begin
  inherited Create;
  fLinker := aLinker;
  fDevice := aLinker.ScreenDevice.VulkanDevice;
  CreatePass;
  CreateDescriptors;
  CreatePipeline;
end;

destructor TvgStereoComposer.Destroy;
begin
  Release;
  inherited;
end;

procedure TvgStereoComposer.Release;
var
  F : TVkFramebuffer;
begin
  if not Assigned(fDevice) or (fDevice.Handle = VK_NULL_HANDLE) then exit;
  // The linker waits for the device before it frees this.
  if fPipeline <> VK_NULL_HANDLE then
    fDevice.Commands.DestroyPipeline(fDevice.Handle, fPipeline, nil);
  if fLayout <> VK_NULL_HANDLE then
    fDevice.Commands.DestroyPipelineLayout(fDevice.Handle, fLayout, nil);
  if fPool <> VK_NULL_HANDLE then
    fDevice.Commands.DestroyDescriptorPool(fDevice.Handle, fPool, nil);   // and its sets
  if fSetLayout <> VK_NULL_HANDLE then
    fDevice.Commands.DestroyDescriptorSetLayout(fDevice.Handle, fSetLayout, nil);
  if fSampler <> VK_NULL_HANDLE then
    fDevice.Commands.DestroySampler(fDevice.Handle, fSampler, nil);
  for F in fFrameBufs do
    if F <> VK_NULL_HANDLE then
      fDevice.Commands.DestroyFramebuffer(fDevice.Handle, F, nil);
  if fRenderPass <> VK_NULL_HANDLE then
    fDevice.Commands.DestroyRenderPass(fDevice.Handle, fRenderPass, nil);
  fFrameBufs  := nil;
  fRenderPass := VK_NULL_HANDLE;
  fPipeline   := VK_NULL_HANDLE;
  fLayout     := VK_NULL_HANDLE;
  fPool       := VK_NULL_HANDLE;
  fSetLayout  := VK_NULL_HANDLE;
  fSampler    := VK_NULL_HANDLE;
end;

function TvgStereoComposer.LoadShader(const aFile: string): TVkShaderModule;
var
  Path : string;
  S    : TMemoryStream;
  Info : TVkShaderModuleCreateInfo;
begin
  Result := VK_NULL_HANDLE;
  Path   := vgFindShaderFile(aFile);
  if Path = '' then
    raise EvgVulkanException.CreateFmt('Stereo composite: shader %s was not found', [aFile]);
  S := TMemoryStream.Create;
  try
    S.LoadFromFile(Path);
    FillChar(Info, SizeOf(Info), 0);
    Info.sType    := VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO;
    Info.codeSize := S.Size;
    Info.pCode    := S.Memory;
    VulkanCheckResult(fDevice.Commands.CreateShaderModule(fDevice.Handle, @Info, nil, @Result));
  finally
    S.Free;
  end;
end;

procedure TvgStereoComposer.CreatePass;
var
  Att  : TVkAttachmentDescription;
  Ref  : TVkAttachmentReference;
  Sub  : TVkSubpassDescription;
  Info : TVkRenderPassCreateInfo;
  FB   : TVkFramebufferCreateInfo;
  View : TVkImageView;
  I    : Integer;
begin
  FillChar(Att, SizeOf(Att), 0);
  Att.format         := fLinker.ImageFormat;
  Att.samples        := VK_SAMPLE_COUNT_1_BIT;
  Att.loadOp         := VK_ATTACHMENT_LOAD_OP_CLEAR;
  Att.storeOp        := VK_ATTACHMENT_STORE_OP_STORE;
  Att.stencilLoadOp  := VK_ATTACHMENT_LOAD_OP_DONT_CARE;
  Att.stencilStoreOp := VK_ATTACHMENT_STORE_OP_DONT_CARE;
  Att.initialLayout  := VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
  Att.finalLayout    := VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;

  Ref.attachment := 0;
  Ref.layout     := VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;

  FillChar(Sub, SizeOf(Sub), 0);
  Sub.pipelineBindPoint    := VK_PIPELINE_BIND_POINT_GRAPHICS;
  Sub.colorAttachmentCount := 1;
  Sub.pColorAttachments    := @Ref;

  FillChar(Info, SizeOf(Info), 0);
  Info.sType           := VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO;
  Info.attachmentCount := 1;
  Info.pAttachments    := @Att;
  Info.subpassCount    := 1;
  Info.pSubpasses      := @Sub;
  VulkanCheckResult(fDevice.Commands.CreateRenderPass(fDevice.Handle, @Info, nil, @fRenderPass));

  SetLength(fFrameBufs, fLinker.SwapChain.ImageCount);
  FillChar(FB, SizeOf(FB), 0);
  FB.sType           := VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO;
  FB.renderPass      := fRenderPass;
  FB.attachmentCount := 1;
  FB.pAttachments    := @View;
  FB.width           := fLinker.SwapChain.ImageWidth;
  FB.height          := fLinker.SwapChain.ImageHeight;
  FB.layers          := 1;
  for I := 0 to High(fFrameBufs) do
  begin
    View := fLinker.SwapChain.ImageView[I].Handle;
    VulkanCheckResult(fDevice.Commands.CreateFramebuffer(fDevice.Handle, @FB, nil, @fFrameBufs[I]));
  end;
end;

procedure TvgStereoComposer.CreateDescriptors;
var
  Smp    : TVkSamplerCreateInfo;
  Bind   : TVkDescriptorSetLayoutBinding;
  Lay    : TVkDescriptorSetLayoutCreateInfo;
  Size   : TVkDescriptorPoolSize;
  Pool   : TVkDescriptorPoolCreateInfo;
  Alloc  : TVkDescriptorSetAllocateInfo;
  I      : Integer;
begin
  FillChar(Smp, SizeOf(Smp), 0);
  Smp.sType        := VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO;
  Smp.magFilter    := VK_FILTER_LINEAR;
  Smp.minFilter    := VK_FILTER_LINEAR;
  Smp.mipmapMode   := VK_SAMPLER_MIPMAP_MODE_NEAREST;
  Smp.addressModeU := VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
  Smp.addressModeV := VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
  Smp.addressModeW := VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
  VulkanCheckResult(fDevice.Commands.CreateSampler(fDevice.Handle, @Smp, nil, @fSampler));

  FillChar(Bind, SizeOf(Bind), 0);
  Bind.descriptorType  := VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
  Bind.descriptorCount := 1;
  Bind.stageFlags      := TVkShaderStageFlags(VK_SHADER_STAGE_FRAGMENT_BIT);
  FillChar(Lay, SizeOf(Lay), 0);
  Lay.sType        := VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
  Lay.bindingCount := 1;
  Lay.pBindings    := @Bind;
  VulkanCheckResult(fDevice.Commands.CreateDescriptorSetLayout(fDevice.Handle, @Lay, nil, @fSetLayout));

  SetLength(fSets,  fLinker.FrameCount);
  SetLength(fViews, fLinker.FrameCount);
  Size.type_           := VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
  Size.descriptorCount := Length(fSets);
  FillChar(Pool, SizeOf(Pool), 0);
  Pool.sType         := VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
  Pool.maxSets       := Length(fSets);
  Pool.poolSizeCount := 1;
  Pool.pPoolSizes    := @Size;
  VulkanCheckResult(fDevice.Commands.CreateDescriptorPool(fDevice.Handle, @Pool, nil, @fPool));

  FillChar(Alloc, SizeOf(Alloc), 0);
  Alloc.sType              := VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
  Alloc.descriptorPool     := fPool;
  Alloc.descriptorSetCount := 1;
  Alloc.pSetLayouts        := @fSetLayout;
  for I := 0 to High(fSets) do
  begin
    VulkanCheckResult(fDevice.Commands.AllocateDescriptorSets(fDevice.Handle, @Alloc, @fSets[I]));
    fViews[I] := VK_NULL_HANDLE;
  end;
end;

procedure TvgStereoComposer.CreatePipeline;
var
  Range  : TVkPushConstantRange;
  Lay    : TVkPipelineLayoutCreateInfo;
  Stages : array[0..1] of TVkPipelineShaderStageCreateInfo;
  VI     : TVkPipelineVertexInputStateCreateInfo;
  IA     : TVkPipelineInputAssemblyStateCreateInfo;
  VP     : TVkPipelineViewportStateCreateInfo;
  RS     : TVkPipelineRasterizationStateCreateInfo;
  MS     : TVkPipelineMultisampleStateCreateInfo;
  Blend  : TVkPipelineColorBlendAttachmentState;
  CB     : TVkPipelineColorBlendStateCreateInfo;
  Dyn    : array[0..1] of TVkDynamicState;
  DS     : TVkPipelineDynamicStateCreateInfo;
  Info   : TVkGraphicsPipelineCreateInfo;
  V, F   : TVkShaderModule;
  Frag   : string;
begin
  FillChar(Range, SizeOf(Range), 0);
  Range.stageFlags := TVkShaderStageFlags(VK_SHADER_STAGE_FRAGMENT_BIT);
  Range.size       := SizeOf(TPush);
  FillChar(Lay, SizeOf(Lay), 0);
  Lay.sType                  := VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
  Lay.setLayoutCount         := 1;
  Lay.pSetLayouts            := @fSetLayout;
  Lay.pushConstantRangeCount := 1;
  Lay.pPushConstantRanges    := @Range;
  VulkanCheckResult(fDevice.Commands.CreatePipelineLayout(fDevice.Handle, @Lay, nil, @fLayout));

  if fLinker.HeadsetActive then
    Frag := SPV_DISTORT
  else
    Frag := SPV_ANAGLYPH;

  F := VK_NULL_HANDLE;
  V := LoadShader(SPV_VERT);
  try
    F := LoadShader(Frag);

    FillChar(Stages, SizeOf(Stages), 0);
    Stages[0].sType  := VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
    Stages[0].stage  := VK_SHADER_STAGE_VERTEX_BIT;
    Stages[0].module := V;
    Stages[0].pName  := 'main';
    Stages[1].sType  := VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
    Stages[1].stage  := VK_SHADER_STAGE_FRAGMENT_BIT;
    Stages[1].module := F;
    Stages[1].pName  := 'main';

    FillChar(VI, SizeOf(VI), 0);
    VI.sType := VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO;

    FillChar(IA, SizeOf(IA), 0);
    IA.sType    := VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO;
    IA.topology := VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;

    FillChar(VP, SizeOf(VP), 0);
    VP.sType         := VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO;
    VP.viewportCount := 1;
    VP.scissorCount  := 1;

    FillChar(RS, SizeOf(RS), 0);
    RS.sType       := VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO;
    RS.polygonMode := VK_POLYGON_MODE_FILL;
    RS.cullMode    := TVkCullModeFlags(VK_CULL_MODE_NONE);
    RS.frontFace   := VK_FRONT_FACE_COUNTER_CLOCKWISE;
    RS.lineWidth   := 1;

    FillChar(MS, SizeOf(MS), 0);
    MS.sType                := VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO;
    MS.rasterizationSamples := VK_SAMPLE_COUNT_1_BIT;

    FillChar(Blend, SizeOf(Blend), 0);
    Blend.colorWriteMask := TVkColorComponentFlags(VK_COLOR_COMPONENT_R_BIT) or
                            TVkColorComponentFlags(VK_COLOR_COMPONENT_G_BIT) or
                            TVkColorComponentFlags(VK_COLOR_COMPONENT_B_BIT) or
                            TVkColorComponentFlags(VK_COLOR_COMPONENT_A_BIT);
    FillChar(CB, SizeOf(CB), 0);
    CB.sType           := VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO;
    CB.attachmentCount := 1;
    CB.pAttachments    := @Blend;

    Dyn[0] := VK_DYNAMIC_STATE_VIEWPORT;
    Dyn[1] := VK_DYNAMIC_STATE_SCISSOR;
    FillChar(DS, SizeOf(DS), 0);
    DS.sType             := VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO;
    DS.dynamicStateCount := 2;
    DS.pDynamicStates    := @Dyn[0];

    FillChar(Info, SizeOf(Info), 0);
    Info.sType               := VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO;
    Info.stageCount          := 2;
    Info.pStages             := @Stages[0];
    Info.pVertexInputState   := @VI;
    Info.pInputAssemblyState := @IA;
    Info.pViewportState      := @VP;
    Info.pRasterizationState := @RS;
    Info.pMultisampleState   := @MS;
    Info.pColorBlendState    := @CB;
    Info.pDynamicState       := @DS;
    Info.layout              := fLayout;
    Info.renderPass          := fRenderPass;
    Info.basePipelineIndex   := -1;
    VulkanCheckResult(fDevice.Commands.CreateGraphicsPipelines(fDevice.Handle, vgPipelineCacheFor(fDevice), 1, @Info, nil, @fPipeline));
  finally
    fDevice.Commands.DestroyShaderModule(fDevice.Handle, V, nil);
    if F <> VK_NULL_HANDLE then
      fDevice.Commands.DestroyShaderModule(fDevice.Handle, F, nil);
  end;
end;

procedure TvgStereoComposer.Record_(aCB: TvgCommandBuffer; aFrame, aImage: Integer; aEyes: TVkImageView);
var
  Img   : TVkDescriptorImageInfo;
  Wr    : TVkWriteDescriptorSet;
  Beg   : TVkRenderPassBeginInfo;
  Clear : TVkClearValue;
  VP    : TVkViewport;
  SC    : TVkRect2D;
  Push  : TPush;
  Map   : TvgLensMap;
  V     : Integer;
  X, Y, W, H : Integer;
  Cmd   : TVkCommandBuffer;

  procedure Draw;
  begin
    fDevice.Commands.CmdSetScissor(Cmd, 0, 1, @SC);
    fDevice.Commands.CmdPushConstants(Cmd, fLayout, TVkShaderStageFlags(VK_SHADER_STAGE_FRAGMENT_BIT),
                                      0, SizeOf(Push), @Push);
    fDevice.Commands.CmdDraw(Cmd, 3, 1, 0, 0);
  end;

begin
  if (aFrame < 0) or (aFrame > High(fSets)) or (aImage < 0) or (aImage > High(fFrameBufs)) then exit;
  Cmd := aCB.VulkanCommandBuffer.Handle;

  // The slot's last submission has finished (its fence was waited on), so its
  // set is free to change.
  if fViews[aFrame] <> aEyes then
  begin
    Img.sampler     := fSampler;
    Img.imageView   := aEyes;
    Img.imageLayout := VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
    FillChar(Wr, SizeOf(Wr), 0);
    Wr.sType           := VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
    Wr.dstSet          := fSets[aFrame];
    Wr.descriptorCount := 1;
    Wr.descriptorType  := VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
    Wr.pImageInfo      := @Img;
    fDevice.Commands.UpdateDescriptorSets(fDevice.Handle, 1, @Wr, 0, nil);
    fViews[aFrame] := aEyes;
  end;

  W := fLinker.SwapChain.ImageWidth;
  H := fLinker.SwapChain.ImageHeight;

  FillChar(Clear, SizeOf(Clear), 0);
  Clear.color.float32[3] := 1;
  FillChar(Beg, SizeOf(Beg), 0);
  Beg.sType                    := VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO;
  Beg.renderPass               := fRenderPass;
  Beg.framebuffer              := fFrameBufs[aImage];
  Beg.renderArea.extent.width  := W;
  Beg.renderArea.extent.height := H;
  Beg.clearValueCount          := 1;
  Beg.pClearValues             := @Clear;
  fDevice.Commands.CmdBeginRenderPass(Cmd, @Beg, VK_SUBPASS_CONTENTS_INLINE);

  fDevice.Commands.CmdBindPipeline(Cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, fPipeline);
  fDevice.Commands.CmdBindDescriptorSets(Cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, fLayout, 0, 1, @fSets[aFrame], 0, nil);

  // The whole window, so gl_FragCoord and the maps are in window pixels.
  FillChar(VP, SizeOf(VP), 0);
  VP.width    := W;
  VP.height   := H;
  VP.maxDepth := 1;
  fDevice.Commands.CmdSetViewport(Cmd, 0, 1, @VP);

  FillChar(Push, SizeOf(Push), 0);
  if fLinker.HeadsetActive then
  begin
    for V := 0 to 1 do
      if fLinker.ActiveViewerProfile.LensMap(V, W, H, Map) then
      begin
        fLinker.GetViewRect(V, X, Y, W, H);
        SC.offset.x      := X;
        SC.offset.y      := Y;
        SC.extent.width  := W;
        SC.extent.height := H;
        W := fLinker.SwapChain.ImageWidth;
        H := fLinker.SwapChain.ImageHeight;

        Push.Map[0] := Map.ScaleX;
        Push.Map[1] := Map.ScaleY;
        Push.Map[2] := Map.OffsetX;
        Push.Map[3] := Map.OffsetY;
        Push.Tangents[0] := Map.Tangents.Left;
        Push.Tangents[1] := Map.Tangents.Right;
        Push.Tangents[2] := Map.Tangents.Top;
        Push.Tangents[3] := Map.Tangents.Bottom;
        Push.Bend[0] := fLinker.ActiveViewerProfile.DistortionK1;
        Push.Bend[1] := fLinker.ActiveViewerProfile.DistortionK2;
        Push.Bend[2] := fLinker.ActiveViewerProfile.ChromaticRed;
        Push.Bend[3] := fLinker.ActiveViewerProfile.ChromaticBlue;
        Push.Layer   := V;
        Draw;
      end;
  end
  else
  begin
    SC.offset.x      := 0;
    SC.offset.y      := 0;
    SC.extent.width  := W;
    SC.extent.height := H;
    Push.Map[0] := 1 / W;
    Push.Map[1] := 1 / H;
    Draw;
  end;

  fDevice.Commands.CmdEndRenderPass(Cmd);
end;

end.
