@call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" >nul
cd /d %~dp0
cl /nologo /std:c++20 /EHsc /O2 /W3 /Foobj\ /Feobj\iop_trace.exe /DIOP_IOTRACE iop_test.cpp ..\src\emu\iop_machine.cpp ..\src\emu\spu2.cpp
