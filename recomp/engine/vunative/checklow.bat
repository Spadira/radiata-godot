@echo off
rem checklow.bat FILE... -- like check.bat, but compiles only these files (gen/vu1_X.cpp), one after the other, and links with the objects already there
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" -vcvars_ver=14.34 >nul
cd /d %~dp0
cl /nologo /c /std:c++20 /O2 /EHsc /Foobj\ check.cpp vu1_table.cpp %*
link /nologo /out:obj\check.exe obj\check.obj obj\vu1_table.obj obj\vu1_????????.obj
