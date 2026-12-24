@echo off
setlocal
title Build SteamClone.exe

set "SRC=%~dp0"
set "BLD=%TEMP%\SteamCloneBuild"
set "SED=%BLD%\SteamClone.sed"
set "OUT=%BLD%\SteamClone.exe"

echo ============================================
echo  Build SteamClone.exe (Windows IExpress)
echo ============================================
echo.

if not exist "%SRC%SteamClone.ps1" (
  echo [ERROR] SteamClone.ps1 not found next to this script.
  goto :fail
)
if not exist "%SRC%bootstrap.ps1" (
  echo [ERROR] bootstrap.ps1 not found next to this script.
  goto :fail
)

if exist "%BLD%" rd /s /q "%BLD%" >nul 2>&1
md "%BLD%" >nul 2>&1
copy /y "%SRC%SteamClone.ps1" "%BLD%\" >nul
copy /y "%SRC%SteamClone.cmd" "%BLD%\" >nul
copy /y "%SRC%bootstrap.ps1"  "%BLD%\" >nul

> "%SED%" echo [Version]
>>"%SED%" echo Class=IEXPRESS
>>"%SED%" echo SEDVersion=3
>>"%SED%" echo [Options]
>>"%SED%" echo PackagePurpose=SFD
>>"%SED%" echo ShowInstallProgramWindow=0
>>"%SED%" echo HideExtractAnimation=1
>>"%SED%" echo UseLongFileName=1
>>"%SED%" echo InsideCompressed=0
>>"%SED%" echo CAB_FixedSize=0
>>"%SED%" echo CAB_ResvCodeSigning=0
>>"%SED%" echo RebootMode=N
>>"%SED%" echo InstallPrompt=
>>"%SED%" echo DisplayLicense=
>>"%SED%" echo FinishMessage=
>>"%SED%" echo TargetName=%OUT%
>>"%SED%" echo FriendlyName=SteamClonePortable
>>"%SED%" echo AppLaunched=powershell.exe -NoProfile -ExecutionPolicy Bypass -File bootstrap.ps1
>>"%SED%" echo PostInstallCmd=
>>"%SED%" echo SourceFiles=SampleFiles
>>"%SED%" echo [Strings]
>>"%SED%" echo InstallPrompt=
>>"%SED%" echo DisplayNames=SteamClonePortable
>>"%SED%" echo [SampleFiles]
>>"%SED%" echo Source1=%BLD%\SteamClone.ps1
>>"%SED%" echo Source2=%BLD%\SteamClone.cmd
>>"%SED%" echo Source3=%BLD%\bootstrap.ps1

echo Building with IExpress (quiet mode)...
"%WINDIR%\System32\iexpress.exe" /N /Q "%SED%"
call :wait
if exist "%OUT%" goto :done

echo Quiet mode produced nothing, retrying in normal mode...
"%WINDIR%\System32\iexpress.exe" /N "%SED%"
call :wait
if exist "%OUT%" goto :done

echo.
echo [ERROR] IExpress did not create SteamClone.exe.
echo If an IExpress window appeared, follow its prompts or read its error message.
echo You can also open the generated SED manually: "%SED%"
goto :fail

:done
copy /y "%OUT%" "%SRC%SteamClone.exe" >nul
echo.
echo [OK] SteamClone.exe created next to this script:
echo   "%SRC%SteamClone.exe"
for %%F in ("%SRC%SteamClone.exe") do echo   Size: %%~zF bytes
echo.
echo NOTE: This is a self-extracting package (PowerShell script inside),
echo       not a natively compiled program. Antivirus may flag it.
echo       Double-click it to launch; pass it to others as a single file.
echo.
pause
exit /b 0

:wait
for /L %%i in (1,1,30) do (
  if exist "%OUT%" exit /b 0
  timeout /t 1 /nobreak >nul 2>&1
)
exit /b 0

:fail
echo.
pause
exit /b 1
