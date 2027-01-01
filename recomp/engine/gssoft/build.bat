@echo off
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
cd /d "%~dp0"
cl /nologo /c /std:c++20 /O2 /EHsc /fp:precise /arch:AVX2 /W3 gs_soft_span8.cpp
cl /nologo /std:c++20 /O2 /EHsc /fp:fast /W3 /I "%VULKAN_SDK%\Include" gsreplay.cpp gs_soft.cpp gs_gpu.cpp gs_textures.cpp gs_vulkan.cpp gs_d3d12.cpp gs_soft_span8.obj user32.lib /Fe:gsreplay.exe
