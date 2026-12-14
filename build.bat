@echo off
rem ===========================================================================
rem  MiniBin build script (Windows cmd).
rem  Needs only Windows 10+ built-ins: System32\curl.exe and System32\tar.exe
rem  (used to fetch flat assembler). Toolchain lives in .toolchain\ (git-ignored).
rem  FASM resolves include files against the current directory, so INCLUDE\*
rem  is flattened into .toolchain\.
rem ===========================================================================
setlocal
cd /d "%~dp0"
set "TC=%~dp0.toolchain"
set "CURL=%SystemRoot%\System32\curl.exe"
set "TAR=%SystemRoot%\System32\tar.exe"

if not exist "%TC%\FASM.EXE" goto fetch
if not exist "%TC%\win64w.inc" goto fetch
goto build

:fetch
echo [*] Fetching flat assembler 1.73.32 ...
if not exist "%TC%" mkdir "%TC%"
"%CURL%" -fsSL --retry 3 --retry-delay 2 -o "%TC%\fasmw.zip" https://flatassembler.net/fasmw17332.zip || goto err
"%TAR%" -xf "%TC%\fasmw.zip" -C "%TC%" || goto err
xcopy /E /I /Y /Q "%TC%\INCLUDE\*" "%TC%\" >nul || goto err
del /Q "%TC%\fasmw.zip"

:build
pushd "%TC%"
"%TC%\FASM.EXE" ..\minibin.asm ..\minibin.exe
set RC=%errorlevel%
popd
if not "%RC%"=="0" goto err
for %%A in (minibin.exe) do echo [+] built minibin.exe: %%~zA bytes
exit /b 0

:err
echo [!] build failed
exit /b 1
