object Form1: TForm1
  Left = 0
  Top = 0
  Caption = 'Form1'
  ClientHeight = 640
  ClientWidth = 800
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  TextHeight = 15
  object Panel1: TPanel
    Left = 0
    Top = 0
    Width = 201
    Height = 640
    Align = alLeft
    TabOrder = 0
    object Button1: TButton
      Left = 32
      Top = 104
      Width = 75
      Height = 25
      Caption = 'Enable'
      TabOrder = 0
      OnClick = Button1Click
    end
    object Button2: TButton
      Left = 32
      Top = 160
      Width = 75
      Height = 25
      Caption = 'Scene Data'
      TabOrder = 1
      OnClick = Button2Click
    end
  end
  object vgInstance1: TvgInstance
    ApplicationName = 'Vulkan Graphics'
    APIVersion = VG_API_VERSION_1_3
    EngineName = 'Vulkan Graphics Engine'
    Extensions = <
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_device_group_creation'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '23'
        ExtImplementationProp = 'VK_KHR_display'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_external_fence_capabilities'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_external_memory_capabilities'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_external_semaphore_capabilities'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_get_display_properties2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_KHR_get_physical_device_properties2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_get_surface_capabilities2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '25'
        ExtImplementationProp = 'VK_KHR_surface'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_surface_maintenance1'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_surface_protected_capabilities'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '6'
        ExtImplementationProp = 'VK_KHR_win32_surface'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '10'
        ExtImplementationProp = 'VK_EXT_debug_report'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_debug_utils'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_direct_mode_display'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_surface_maintenance1'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '5'
        ExtImplementationProp = 'VK_EXT_swapchain_colorspace'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_external_memory_capabilities'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_portability_enumeration'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_LUNARG_direct_driver_loading'
      end
      item
        ExtLayerIndexProp = '5'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_layer_settings'
      end>
    Layers = <
      item
        Description = 'NVIDIA Optimus layer'
        LayerNameProp = 'VK_LAYER_NV_optimus'
        LaySpecVersionProp = '4211029'
        LayImplementationProp = '1'
      end
      item
        Description = 'NVIDIA Presentation Layer'
        LayerNameProp = 'VK_LAYER_NV_present'
        LaySpecVersionProp = '4211029'
        LayImplementationProp = '1'
      end
      item
        Description = 'Steam Overlay Layer'
        LayerNameProp = 'VK_LAYER_VALVE_steam_overlay'
        LaySpecVersionProp = '4202632'
        LayImplementationProp = '1'
      end
      item
        Description = 'Steam Pipeline Caching Layer'
        LayerNameProp = 'VK_LAYER_VALVE_steam_fossilize'
        LaySpecVersionProp = '4202632'
        LayImplementationProp = '1'
      end
      item
        Description = 'Debugging capture layer for RenderDoc'
        LayerNameProp = 'VK_LAYER_RENDERDOC_Capture'
        LaySpecVersionProp = '4211012'
        LayImplementationProp = '47'
      end
      item
        Description = 'LunarG API dump layer'
        LayerNameProp = 'VK_LAYER_LUNARG_api_dump'
        LaySpecVersionProp = '4211058'
        LayImplementationProp = '2'
      end
      item
        Description = 'GFXReconstruct Capture Layer Version 1.0.5'
        LayerNameProp = 'VK_LAYER_LUNARG_gfxreconstruct'
        LaySpecVersionProp = '4211058'
        LayImplementationProp = '4194309'
      end
      item
        Description = 'Khronos Synchronization2 layer'
        LayerNameProp = 'VK_LAYER_KHRONOS_synchronization2'
        LaySpecVersionProp = '4211058'
        LayImplementationProp = '1'
      end
      item
        Description = 'Khronos Validation Layer'
        LayerMode = VGL_OPTIONAL
        LayerNameProp = 'VK_LAYER_KHRONOS_validation'
        LaySpecVersionProp = '4211058'
        LayImplementationProp = '1'
      end
      item
        Description = 'Execution Monitoring Layer'
        LayerNameProp = 'VK_LAYER_LUNARG_monitor'
        LaySpecVersionProp = '4211058'
        LayImplementationProp = '2'
      end
      item
        Description = 'LunarG image capture layer'
        LayerNameProp = 'VK_LAYER_LUNARG_screenshot'
        LaySpecVersionProp = '4211058'
        LayImplementationProp = '1'
      end
      item
        Description = 'Khronos Profiles layer'
        LayerNameProp = 'VK_LAYER_KHRONOS_profiles'
        LaySpecVersionProp = '4211058'
        LayImplementationProp = '1'
      end
      item
        Description = 'Khronos Shader object layer'
        LayerNameProp = 'VK_LAYER_KHRONOS_shader_object'
        LaySpecVersionProp = '4211058'
        LayImplementationProp = '1'
      end
      item
        Description = 
          'Crash Diagnostic Layer is a crash/hang debugging tool that helps' +
          ' determines GPU progress in a Vulkan application.'
        LayerNameProp = 'VK_LAYER_LUNARG_crash_diagnostic'
        LaySpecVersionProp = '4211058'
        LayImplementationProp = '1'
      end>
    RenderToScreen = True
    Left = 264
    Top = 56
  end
  object vgPhysicalDevice1: TvgPhysicalDevice
    DeviceSelect = vgdsIndex
    DeviceIndex = 0
    Instance = vgInstance1
    LogicalDevice = vgScreenRenderDevice1
    Left = 264
    Top = 128
  end
  object vgScreenRenderDevice1: TvgScreenRenderDevice
    Extensions = <
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_16bit_storage'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_8bit_storage'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_bind_memory2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_buffer_device_address'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_calibrated_timestamps'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_compute_shader_derivatives'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_KHR_cooperative_matrix'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_copy_commands2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_copy_memory_indirect'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_create_renderpass2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '3'
        ExtImplementationProp = 'VK_KHR_dedicated_allocation'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_depth_clamp_zero_one'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_depth_stencil_resolve'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_descriptor_update_template'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '4'
        ExtImplementationProp = 'VK_KHR_device_group'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_draw_indirect_count'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_driver_properties'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_dynamic_rendering'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_dynamic_rendering_local_read'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_external_fence'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_external_fence_win32'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_external_memory'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_external_memory_win32'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_external_semaphore'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_external_semaphore_win32'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_KHR_format_feature_flags2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_fragment_shader_barycentric'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_KHR_fragment_shading_rate'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_get_memory_requirements2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_global_priority'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_image_format_list'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_imageless_framebuffer'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_index_type_uint8'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_internally_synchronized_queues'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_line_rasterization'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_load_store_op_none'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_KHR_maintenance1'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_maintenance10'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_maintenance2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_maintenance3'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_KHR_maintenance4'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_maintenance5'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_maintenance6'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_maintenance7'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_maintenance8'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_maintenance9'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_map_memory2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_multiview'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_pipeline_binary'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_pipeline_executable_properties'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_pipeline_library'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_present_id'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_present_id2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_present_mode_fifo_latest_ready'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_present_wait'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_present_wait2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_KHR_push_descriptor'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_relaxed_block_layout'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_robustness2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '3'
        ExtImplementationProp = 'VK_KHR_sampler_mirror_clamp_to_edge'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '14'
        ExtImplementationProp = 'VK_KHR_sampler_ycbcr_conversion'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_separate_depth_stencil_layouts'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_atomic_int64'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_bfloat16'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_clock'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_draw_parameters'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_expect_assume'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_float16_int8'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '4'
        ExtImplementationProp = 'VK_KHR_shader_float_controls'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_float_controls2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_fma'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_integer_dot_product'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_maximal_reconvergence'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_non_semantic_info'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_quad_control'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_relaxed_extended_instruction'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_subgroup_extended_types'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_KHR_shader_subgroup_rotate'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_subgroup_uniform_control_flow'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_terminate_invocation'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_shader_untyped_pointers'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_spirv_1_4'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_storage_buffer_storage_class'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '70'
        ExtImplementationProp = 'VK_KHR_swapchain'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_swapchain_maintenance1'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_swapchain_mutable_format'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_synchronization2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_KHR_timeline_semaphore'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_unified_image_layouts'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_uniform_buffer_standard_layout'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_variable_pointers'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_vertex_attribute_divisor'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_video_decode_av1'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '9'
        ExtImplementationProp = 'VK_KHR_video_decode_h264'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '8'
        ExtImplementationProp = 'VK_KHR_video_decode_h265'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '8'
        ExtImplementationProp = 'VK_KHR_video_decode_queue'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_video_decode_vp9'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '14'
        ExtImplementationProp = 'VK_KHR_video_encode_h264'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '14'
        ExtImplementationProp = 'VK_KHR_video_encode_h265'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_video_encode_intra_refresh'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_KHR_video_encode_quantization_map'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '12'
        ExtImplementationProp = 'VK_KHR_video_encode_queue'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_video_maintenance1'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_video_maintenance2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '8'
        ExtImplementationProp = 'VK_KHR_video_queue'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '3'
        ExtImplementationProp = 'VK_KHR_vulkan_memory_model'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_win32_keyed_mutex'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_workgroup_memory_explicit_layout'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_zero_initialize_workgroup_memory'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_4444_formats'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_attachment_feedback_loop_dynamic_state'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_attachment_feedback_loop_layout'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_blend_operation_advanced'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_border_color_swizzle'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_buffer_device_address'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_calibrated_timestamps'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_color_write_enable'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_conditional_rendering'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_conservative_rasterization'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '12'
        ExtImplementationProp = 'VK_EXT_custom_border_color'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_custom_resolve'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_depth_bias_control'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_depth_clamp_control'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_depth_clamp_zero_one'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_depth_clip_control'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_depth_clip_enable'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_depth_range_unrestricted'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_descriptor_buffer'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_descriptor_heap'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_descriptor_indexing'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_device_address_binding_report'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_device_fault'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_device_generated_commands'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_discard_rectangles'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_dynamic_rendering_unused_attachments'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_extended_dynamic_state'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_extended_dynamic_state2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_extended_dynamic_state3'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_external_memory_host'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_fragment_shader_interlock'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '4'
        ExtImplementationProp = 'VK_EXT_full_screen_exclusive'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_global_priority'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_global_priority_query'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_graphics_pipeline_library'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '3'
        ExtImplementationProp = 'VK_EXT_hdr_metadata'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_host_image_copy'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_host_query_reset'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_image_2d_view_of_3d'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_image_robustness'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_image_sliced_view_of_3d'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_image_view_min_lod'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_index_type_uint8'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_inline_uniform_block'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_legacy_vertex_attributes'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_line_rasterization'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_load_store_op_none'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_memory_budget'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_memory_decompression'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_memory_priority'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_mesh_shader'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_multi_draw'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_mutable_descriptor_type'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_nested_command_buffer'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_non_seamless_cube_map'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_pageable_device_local_memory'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_pci_bus_info'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '3'
        ExtImplementationProp = 'VK_EXT_pipeline_creation_cache_control'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_pipeline_creation_feedback'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_pipeline_robustness'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_post_depth_coverage'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_present_mode_fifo_latest_ready'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '3'
        ExtImplementationProp = 'VK_EXT_present_timing'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_primitive_topology_list_restart'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_primitives_generated_query'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_private_data'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_provoking_vertex'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_queue_family_foreign'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_robustness2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_sample_locations'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_sampler_filter_minmax'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_scalar_block_layout'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_separate_stencil_usage'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_64bit_indexing'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_atomic_float'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_demote_to_helper_invocation'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_image_atomic_int64'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_long_vector'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_module_identifier'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_object'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_replicated_composites'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_subgroup_ballot'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_subgroup_partitioned'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_subgroup_vote'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_uniform_buffer_unsized_array'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_shader_viewport_index_layer'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_subgroup_size_control'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_swapchain_maintenance1'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_texel_buffer_alignment'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_tooling_info'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_transform_feedback'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '3'
        ExtImplementationProp = 'VK_EXT_vertex_attribute_divisor'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_vertex_attribute_robustness'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_vertex_input_dynamic_state'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_ycbcr_2plane_444_formats'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_ycbcr_image_arrays'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_zero_initialize_device_memory'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_acquire_winrt_display'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_clip_space_w_scaling'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_compute_occupancy_priority'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_compute_shader_derivatives'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_cooperative_matrix'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_cooperative_matrix2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '4'
        ExtImplementationProp = 'VK_NV_cooperative_vector'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_copy_memory_indirect'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_NV_corner_sampled_image'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_coverage_reduction_mode'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_dedicated_allocation'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_dedicated_allocation_image_aliasing'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_descriptor_pool_overallocation'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_NV_device_diagnostic_checkpoints'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_NV_device_diagnostics_config'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '3'
        ExtImplementationProp = 'VK_NV_device_generated_commands'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_NV_device_generated_commands_compute'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_disk_cache_utils'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_external_compute_queue'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_external_memory'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_external_memory_win32'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_fill_rectangle'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_fragment_coverage_to_color'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_fragment_shader_barycentric'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_fragment_shading_rate_enums'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_framebuffer_mixed_samples'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_geometry_shader_passthrough'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_inherited_viewport_scissor'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_internal_nvpresent'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_linear_color_attachment'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_low_latency'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_NV_low_latency2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_memory_decompression'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_mesh_shader'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_present_metering'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_push_constant_bank'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_raw_access_chains'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_NV_representative_fragment_test'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_sample_mask_override_coverage'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_NV_scissor_exclusive'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_shader_atomic_float16_vector'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_NV_shader_image_footprint'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_shader_sm_builtins'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_shader_subgroup_partitioned'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '3'
        ExtImplementationProp = 'VK_NV_shading_rate_image'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_viewport_array2'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_viewport_swizzle'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_NV_win32_keyed_mutex'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NVX_multiview_per_view_attributes'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_AMD_buffer_marker'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_GOOGLE_hlsl_functionality1'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_GOOGLE_user_type'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '13'
        ExtImplementationProp = 'VK_KHR_acceleration_structure'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '4'
        ExtImplementationProp = 'VK_KHR_deferred_host_operations'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_ray_query'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_ray_tracing_maintenance1'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_ray_tracing_pipeline'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_KHR_ray_tracing_position_fetch'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_EXT_opacity_micromap'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_pipeline_library_group_handles'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_ray_tracing_invocation_reorder'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '4'
        ExtImplementationProp = 'VK_NV_cluster_acceleration_structure'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_NV_cuda_kernel_launch'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_optical_flow'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_partitioned_acceleration_structure'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '3'
        ExtImplementationProp = 'VK_NV_ray_tracing'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_ray_tracing_invocation_reorder'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_NV_ray_tracing_motion_blur'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '2'
        ExtImplementationProp = 'VK_NVX_binary_import'
      end
      item
        ExtLayerIndexProp = '4294967295'
        ExtSpecVersionProp = '4'
        ExtImplementationProp = 'VK_NVX_image_view_handle'
      end
      item
        ExtLayerIndexProp = '2'
        ExtSpecVersionProp = '1'
        ExtImplementationProp = 'VK_EXT_validation_cache'
      end
      item
        ExtLayerIndexProp = '2'
        ExtSpecVersionProp = '4'
        ExtImplementationProp = 'VK_EXT_debug_marker'
      end>
    Layers = <
      item
        Description = 'NVIDIA Optimus layer'
        LayerNameProp = 'VK_LAYER_NV_optimus'
        LaySpecVersionProp = '4211029'
        LayImplementationProp = '1'
      end
      item
        Description = 'NVIDIA Presentation Layer'
        LayerNameProp = 'VK_LAYER_NV_present'
        LaySpecVersionProp = '4211029'
        LayImplementationProp = '1'
      end
      item
        Description = 'Khronos Validation Layer'
        LayerNameProp = 'VK_LAYER_KHRONOS_validation'
        LaySpecVersionProp = '4211058'
        LayImplementationProp = '1'
      end>
    PhysicalDevice = vgPhysicalDevice1
    DescriptorIndexingON = True
    DynamicRenderingON = True
    ShaderObjectsON = False
    Scene = vgScene1
    Left = 264
    Top = 208
  end
  object vgLinker1: TvgLinker
    ScreenDevice = vgScreenRenderDevice1
    Renderer = vgRenderEngine_Single1
    FrameCount = 3
    SwapChain.ImagesColorSpaces = <
      item
        ImageFormat = B8G8R8A8_UNORM
        ColorSpace = SRGB_NONLINEAR_KHR
      end
      item
        ImageFormat = B8G8R8A8_SRGB
        ColorSpace = SRGB_NONLINEAR_KHR
      end
      item
        ImageFormat = R8G8B8A8_UNORM
        ColorSpace = SRGB_NONLINEAR_KHR
      end
      item
        ImageFormat = R8G8B8A8_SRGB
        ColorSpace = SRGB_NONLINEAR_KHR
      end
      item
        ImageFormat = A2B10G10R10_UNORM_PACK32
        ColorSpace = SRGB_NONLINEAR_KHR
      end>
    SwapChain.PresentModes = <
      item
        PresentMode = PM_MAILBOX
      end
      item
        PresentMode = PM_FIFO
      end
      item
        PresentMode = PM_FIFO_RELAXED
      end
      item
        PresentMode = PM_IMMEDIATE
      end
      item
        PresentMode = PM_SHARED_DEMAND_REFRESH
      end
      item
        PresentMode = PM_SHARED_CONTINUOUS_REFRESH
      end>
    SwapChain.ImageSharingMode = SM_EXCLUSIVE
    SwapChain.ImageUsage = [IU_TRANSFER_SRC, IU_TRANSFER_DST, IU_COLOR_ATTACHMENT]
    SwapChain.CompositeAlpha = [CA_OPAQUE]
    SwapChain.ForceCompositeAlpha = False
    SwapChain.Clipped = True
    SwapChain.SRGB = True
    SwapChain.ImageViewType = IVT_2D
    SwapChain.ComponentRed = CS_IDENTITY
    SwapChain.ComponentGreen = CS_IDENTITY
    SwapChain.ComponentBlue = CS_IDENTITY
    SwapChain.ComponentAlpha = CS_IDENTITY
    SwapChain.ImageAspectFlags = [IA_COLOR_BIT]
    ToolManager = vgToolManager1
    RenderTarget = RT_SCREEN
    ViewerProfile.Preset = vpCustom
    ViewerProfile.ScreenWidth = 0.122000000000000000
    ViewerProfile.ScreenToLensDistance = 0.039000000000000000
    ViewerProfile.InterLensDistance = 0.064000000000000000
    ViewerProfile.LensVerticalOffset = 0.035000000000000010
    ViewerProfile.DistortionK1 = 0.340000000000000000
    ViewerProfile.DistortionK2 = 0.550000000000000200
    ViewerProfile.ChromaticRed = 1.000000000000000000
    ViewerProfile.ChromaticBlue = 1.000000000000000000
    ViewerProfile.FovOuter = 60.000000000000000000
    ViewerProfile.FovInner = 60.000000000000000000
    ViewerProfile.FovTop = 60.000000000000000000
    ViewerProfile.FovBottom = 60.000000000000000000
    ViewerProfile.RenderScale = 1.400000000000000000
    HUD.Enabled = True
    Left = 256
    Top = 296
  end
  object vgScene1: TvgScene
    Linker = vgLinker1
    Left = 432
    Top = 72
    CameraList = <
      item
        Name = 'Default'
        IsDefault = True
        PositionX = 0.204475173574728600
        PositionY = 1.395886550509162000
        PositionZ = 10.286462679677940000
        TargetX = 0.217000007629394500
        TargetY = 1.575000047683716000
        UpZ = 1.000000000000000000
        NearPlane = 0.435651477436638900
        FarPlane = 17.794544466150310000
        Stereo.EyeSeparation = 0.064000000000000000
      end>
  end
  object vgToolManager1: TvgToolManager
    Linker = vgLinker1
    MouseSensitivity = 0.400000005960464500
    Scene = vgScene1
    Renderer = vgRenderEngine_Single1
    FirstPerson.RunMultiplier = 4.000000000000000000
    FirstPerson.SlowMultiplier = 0.250000000000000000
    FirstPerson.LookSensitivity = 1.000000000000000000
    FirstPerson.EyeHeight = 1.700000000000000000
    FirstPerson.StepHeight = 0.400000000000000000
    FirstPerson.MaxSlope = 45.000000000000000000
    FirstPerson.HeightSmoothing = 0.100000000000000000
    DollySensitivity = 1.000000000000000000
    Left = 544
    Top = 72
  end
  object vgRenderEngine_Single1: TvgRenderEngine_Single
    Linker = vgLinker1
    RenderPass.Linker = vgLinker1
    RenderPass.ColourFormat = B8G8R8A8_UNORM
    RenderPass.DepthFormat = DB_D32_SFLOAT
    RenderPass.BufDepthON = True
    RenderPass.BufStencilON = False
    RenderPass.BufDepthCompare = CO_LESS_OR_EQUAL
    RenderPass.MSAASample = COUNT_04_BIT
    RenderPass.SubPassSet = [SPS_G_BUFFER]
    GlobalRes.Descriptors = <
      item
        Name = 'ModelViewProj'
        DescriptorName = 'UBO_4x4MatrixD'
      end
      item
        Name = 'Lights'
        DescriptorName = 'StorageBuffer_Light'
      end
      item
        Name = 'ShadowMatrix'
        DescriptorName = 'UBO_4x4MatrixS'
      end
      item
        Name = 'ShadowMap'
        DescriptorName = 'Descriptor_ShadowMap'
      end>
    SelectMode = smNone
    MVPMatrixON = False
    ShaderUseDouble = True
    Scene = vgScene1
    Left = 432
    Top = 160
  end
  object vgSceneLoader_OBJ1: TvgSceneLoader_OBJ
    Scene = vgScene1
    FileName = 'D:\Large Data Files\OBJ Files\Part of a mining machine.obj'
    Left = 656
    Top = 152
  end
end
