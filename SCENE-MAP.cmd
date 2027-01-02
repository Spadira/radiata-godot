@echo off
cd /d "%~dp0"
if exist "RadiataStories-Godot.exe" (
    "RadiataStories-Godot.exe" --headless -- scene-map=open
) else (
    if not exist local.cmd (
        echo Set the Godot path in local.cmd first.
        pause
        exit /b 1
    )
    call "%~dp0local.cmd"
    goto source
)
goto done
:source
"%GODOT%" --headless --path "%~dp0godot" -- scene-map=open
:done
if errorlevel 1 pause
