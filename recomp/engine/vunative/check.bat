@echo off
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" -vcvars_ver=14.34 >nul
cd /d %~dp0
if not exist obj mkdir obj
cl /nologo /std:c++20 /O2 /EHsc /MP6 /Foobj\ /Feobj\check.exe check.cpp vu1_table.cpp gen\vu1_*.cpp
