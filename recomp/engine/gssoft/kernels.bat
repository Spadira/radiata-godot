@echo off
rem gs_kernels.hlsl -> gen\*.h for Vulkan and Direct3D 12. Needs dxc from the Vulkan SDK; the results are kept, so only changes need it.
cd /d "%~dp0"
if "%VULKAN_SDK%"=="" echo Set VULKAN_SDK to the folder of the Vulkan SDK
if not exist gen mkdir gen
for %%k in (DRAW TAKE PUT KEEP SHOW LOOK LIGHT LAMPS SOFTEN CALM) do (
  "%VULKAN_SDK%\Bin\dxc.exe" -nologo -T cs_6_2 -E main -O3 -Wno-parentheses -Wno-shift-op-parentheses -Wno-logical-op-parentheses -D %%k -D VULKAN -spirv -fspv-target-env=vulkan1.1 -fvk-use-dx-layout gs_kernels.hlsl -Fh gen\vk_%%k.h -Vn vk_%%k || exit /b 1
  "%VULKAN_SDK%\Bin\dxc.exe" -nologo -T cs_6_2 -E main -O3 -Wno-parentheses -Wno-shift-op-parentheses -Wno-logical-op-parentheses -Wno-ignored-attributes -D %%k gs_kernels.hlsl -Fh gen\dx_%%k.h -Vn dx_%%k || exit /b 1
)
echo kernels done
