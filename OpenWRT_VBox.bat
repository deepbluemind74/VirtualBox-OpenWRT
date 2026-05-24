@echo off
setlocal EnableDelayedExpansion

REM Change to script directory
cd /d "%~dp0"

REM VBoxManage path
set "VBOX=%ProgramFiles%\Oracle\VirtualBox\VBoxManage.exe"

REM Check VBoxManage
if not exist "%VBOX%" (
    echo Error: VBoxManage was not found:
    echo %VBOX%
    pause
    exit /b 1
)

echo Detecting latest OpenWrt release...
echo.

REM Detect latest OpenWrt release
powershell -NoProfile -ExecutionPolicy Bypass -Command "$html=(Invoke-WebRequest 'https://downloads.openwrt.org/releases/').Links.href; $versions=$html | Where-Object { $_ -match '^\d+\.\d+\.\d+/$' }; $latest=($versions | Sort-Object {[version]($_ -replace '/','')} -Descending | Select-Object -First 1).TrimEnd('/'); Set-Content -Path latest.txt -Value $latest"

if not exist latest.txt (
    echo Failed to detect latest release.
    pause
    exit /b 1
)

set /p VERSION=<latest.txt
del latest.txt

if "%VERSION%"=="" (
    echo Failed to detect latest release.
    pause
    exit /b 1
)

echo Latest release found: %VERSION%
echo.

REM Build URL
set "OPENWRT_URL=https://downloads.openwrt.org/releases/%VERSION%/targets/x86/64/openwrt-%VERSION%-x86-64-generic-ext4-combined.img.gz"

REM Dynamic filenames
set "GZFILE=openwrt-%VERSION%.img.gz"
set "IMGFILE=openwrt-%VERSION%.img"
set "VDIFILE=openwrt-%VERSION%.vdi"

REM =========================================================
REM Check existing VDI version
REM =========================================================

set "EXISTING_VDI="
set "CURRENT_VERSION="

for %%F in (openwrt-*.vdi) do (
    set "EXISTING_VDI=%%F"
)

if defined EXISTING_VDI (

    echo Found existing VDI:
    echo !EXISTING_VDI!
    echo.

    REM Extract version from filename
    set "CURRENT_VERSION=!EXISTING_VDI!"
    set "CURRENT_VERSION=!CURRENT_VERSION:openwrt-=!"
    set "CURRENT_VERSION=!CURRENT_VERSION:.vdi=!"

    echo Existing version: !CURRENT_VERSION!
    echo.

    REM Compare versions
    powershell -NoProfile -ExecutionPolicy Bypass -Command "if ([version]'!CURRENT_VERSION!' -ge [version]'%VERSION%') { exit 0 } else { exit 1 }"

    if not errorlevel 1 (
        echo Existing VDI is already up to date.
        echo Skipping download and conversion.
        echo.

        set "VDIFILE=!EXISTING_VDI!"
        goto RESIZE_MENU
    ) else (
        echo New version available.
        echo Old VDI will be kept.
        echo.
    )
)

REM =========================================================
REM Download only if file does not exist
REM =========================================================

if exist "%GZFILE%" (
    echo Found existing archive:
    echo %GZFILE%
    echo Skipping download.
) else (
    echo Downloading latest OpenWrt image...
    echo.

    powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-WebRequest -Uri '%OPENWRT_URL%' -OutFile '%GZFILE%'"

    if errorlevel 1 (
        echo Download failed.
        pause
        exit /b 1
    )

    echo Download complete.
)

echo.

REM =========================================================
REM Extract only if IMG file does not exist
REM =========================================================

if exist "%IMGFILE%" (
    echo Found extracted image:
    echo %IMGFILE%
    echo Skipping extraction.
) else (
    echo Extracting image...
    echo.

    powershell -NoProfile -ExecutionPolicy Bypass -Command "$inputFile='%GZFILE%'; $outputFile='%IMGFILE%'; $input=[System.IO.File]::OpenRead($inputFile); $output=[System.IO.File]::Create($outputFile); $gzip=New-Object System.IO.Compression.GZipStream($input,[System.IO.Compression.CompressionMode]::Decompress); $gzip.CopyTo($output); $gzip.Close(); $output.Close(); $input.Close();"

    if errorlevel 1 (
        echo Extraction failed.
        pause
        exit /b 1
    )

    echo Extraction complete.
)

echo.

REM =========================================================
REM Convert only if VDI does not exist
REM =========================================================

if exist "%VDIFILE%" (
    echo Existing VDI found:
    echo %VDIFILE%
    echo Skipping conversion.
) else (

    echo Converting image to VDI...
    echo.

    "%VBOX%" convertfromraw "%IMGFILE%" "%VDIFILE%" --format VDI

    if errorlevel 1 (
        echo Conversion failed.
        pause
        exit /b 1
    )

    REM Release possible VirtualBox lock
    "%VBOX%" closemedium disk "%VDIFILE%" >nul 2>&1

    REM Wait briefly
    timeout /t 2 /nobreak >nul
)

REM =========================================================
REM Resize menu
REM =========================================================



:RESIZE_MENU

echo.
echo ==========================================
<nul set /p=Expand options - current VDI Size: 
set "PATH=%PATH%;%ProgramFiles%\Oracle\VirtualBox"
for /f "tokens=2 delims=:" %%A in ('VBoxManage showmediuminfo "%VDIFILE%" ^| findstr /C:"Capacity:"') do (
    for /f "tokens=* delims= " %%B in ("%%A") do (
        echo %%B
    )
)
echo.
echo 1 = Expand VDI (no shrinking possible!)
echo 2 = Keep current size
echo ==========================================
echo.

set /p RESIZECHOICE=Select option (1-2): 

if "%RESIZECHOICE%"=="2" (
    echo.
    echo Keeping existing VDI size.
    goto CLEANUP
)

if not "%RESIZECHOICE%"=="1" (
    echo Invalid selection.
    pause
    exit /b 1
)

echo.

REM =========================================================
REM Ask for VDI size
REM =========================================================

set /p SIZE=Please enter the new VDI size in MB: 

REM Validate numeric input
echo %SIZE%|findstr /r "^[0-9][0-9]*$" >nul

if errorlevel 1 (
    echo Invalid input. Numbers only.
    pause
    exit /b 1
)

echo.
echo Resizing VDI to %SIZE% MB...
echo.

REM Resize VDI
"%VBOX%" modifymedium disk "%VDIFILE%" --resize %SIZE%

if errorlevel 1 (
    echo Resize failed.
    echo Please make sure VirtualBox is completely closed.
    pause
    exit /b 1
)

REM =========================================================
REM Cleanup
REM =========================================================

:CLEANUP

echo.
echo Cleaning up temporary files...
echo.

REM Delete downloaded archive
if exist "%GZFILE%" del /f /q "%GZFILE%"

REM Delete extracted IMG
if exist "%IMGFILE%" del /f /q "%IMGFILE%"

echo Done!
echo.
echo OpenWrt version: %VERSION%
echo VDI file: %VDIFILE%

if "%RESIZECHOICE%"=="1" (
    echo Size: %SIZE% MB
) else (
    echo Size unchanged
)

echo.
pause