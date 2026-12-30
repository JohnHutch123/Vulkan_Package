@echo off
:: Compiles the shaders in this folder, in place (the package reads them from
:: here).  glslangValidator and spirv-val come from the Vulkan SDK.
::
:: Each prebuilt shader is one source with #ifdef variants, compiled to the
:: names a store loads with PrebuiltShaderVariants:
::   Vert  <Name>_vert.spv            float view-projection
::         <Name>Double_vert.spv      -DVG_DOUBLE     (renderer ShaderUseDouble)
::   VertInst  as Vert, and also
::         <Name>Inst_vert.spv        -DVG_INSTANCED  (instances carry idtMatrix)
::         <Name>InstDouble_vert.spv  -DVG_INSTANCED -DVG_DOUBLE
::   Every one of those also as <Name>...Stereo_vert.spv  -DVG_STEREO
::         (TvgLinker.Stereo: both eyes' view-projections, by gl_ViewIndex)
::   Frag  <Name>_frag.spv            no picking
::         <Name>Pick_frag.spv        -DVG_PICK       (SelectMode smStorageBuffer)
::         <Name>PickImage_frag.spv   -DVG_PICK_IMAGE (SelectMode smImageBuffer)
::   The two that pick also as <Name>Pick...Stereo_frag.spv  -DVG_STEREO
::   Plain <Name>_vert.spv, <Name>_frag.spv from <Name>.vert / <Name>.frag
:: A fourth argument adds a define of the shader's own.
::
:: set NOPAUSE=1 to skip the closing pause.

setlocal
set "HERE=%~dp0"
set "GLSLANG=glslangValidator.exe"
set "SPIRVVAL="
if defined VULKAN_SDK (
  set "GLSLANG=%VULKAN_SDK%\Bin\glslangValidator.exe"
  if exist "%VULKAN_SDK%\Bin\spirv-val.exe" set "SPIRVVAL=%VULKAN_SDK%\Bin\spirv-val.exe"
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%HERE%..\Tools\GenerateLightingInclude.ps1"
if errorlevel 1 exit /b 1
set "LIGHTING_INCLUDE=%HERE%."
set FAILED=0

::          output name            source                     own define
call :Plain TestTriangle
call :Vert  TestTriangleWithData   TestTriangleWithData.vert
call :Frag  TestTriangleWithData   TestTriangleWithData.frag
call :Vert  TestTextureRect        TestTextureRect.vert
call :Frag  TestTextureRect        TestTextureRect.frag
call :VertInst OBJ                 OBJ.vert
call :Frag  OBJ                    OBJ.frag
call :Frag  OBJTexture             OBJ.frag                   -DOBJ_TEXTURE
:: depth only, for the renderer's Shadow pass: no stereo and no double
:: variant (the light's matrix is a mat4), no fragment shader
call :Build "OBJShadow.vert" "OBJShadow_vert.spv"
call :Build "OBJShadow.vert" "OBJShadowInst_vert.spv" -DVG_INSTANCED
:: the sky is never picked: one fragment shader
call :Vert  SkyBox                 SkyBox.vert
call :Build "SkyBox.frag" "SkyBox_frag.spv"
:: environment mode: the renderer's environment behind the scene
call :Build "SkyBoxEnv.frag" "SkyBoxEnv_frag.spv"
:: puts a stereo pair together in the window (Vulkan_StereoComposite)
call :Build "StereoComposite.vert" "StereoComposite_vert.spv"
call :Build "StereoDistort.frag"   "StereoDistort_frag.spv"
call :Build "StereoAnaglyph.frag"  "StereoAnaglyph_frag.spv"

echo.
if %FAILED%==0 (echo All shaders compiled.) else (echo %FAILED% shader^(s^) FAILED.)
if not defined NOPAUSE pause
exit /b %FAILED%

:Plain
call :Build "%~1.vert" "%~1_vert.spv"
call :Build "%~1.frag" "%~1_frag.spv"
exit /b

:Vert
call :BuildVert "%~2" "%~1"       %3
call :BuildVert "%~2" "%~1Double" %3 -DVG_DOUBLE
exit /b

:VertInst
call :Vert  "%~1" "%~2" %3
call :BuildVert "%~2" "%~1Inst"       %3 -DVG_INSTANCED
call :BuildVert "%~2" "%~1InstDouble" %3 -DVG_INSTANCED -DVG_DOUBLE
exit /b

:: source, output without _vert.spv, defines: the mono and the stereo one
:BuildVert
call :Build "%~1" "%~2_vert.spv"       %3 %4 %5
call :Build "%~1" "%~2Stereo_vert.spv" %3 %4 %5 -DVG_STEREO
exit /b

:Frag
call :Build "%~2" "%~1_frag.spv"          %3
call :Build "%~2" "%~1Pick_frag.spv"            %3 -DVG_PICK
call :Build "%~2" "%~1PickImage_frag.spv"       %3 -DVG_PICK_IMAGE
call :Build "%~2" "%~1PickStereo_frag.spv"      %3 -DVG_PICK -DVG_STEREO
call :Build "%~2" "%~1PickImageStereo_frag.spv" %3 -DVG_PICK_IMAGE -DVG_STEREO
exit /b

:: source, output, defines
:Build
"%GLSLANG%" -V -I"%LIGHTING_INCLUDE%" %3 %4 %5 %6 "%HERE%%~1" -o "%HERE%%~2" >nul
if errorlevel 1 (
  echo FAILED   %~2
  "%GLSLANG%" -V -I"%LIGHTING_INCLUDE%" %3 %4 %5 %6 "%HERE%%~1" -o "%HERE%%~2"
  set /a FAILED+=1
  exit /b
)
if defined SPIRVVAL (
  "%SPIRVVAL%" "%HERE%%~2"
  if errorlevel 1 (
    echo INVALID  %~2
    set /a FAILED+=1
    exit /b
  )
)
echo ok       %~2
exit /b
