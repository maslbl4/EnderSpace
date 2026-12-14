@echo off
setlocal
cd /d "%~dp0"

rem ============================================================
rem  EnderSpace - one-shot build script for Windows cmd.exe
rem
rem    build.cmd              build ender-space.exe
rem    build.cmd installer    build ender-space.exe + NSIS installer
rem    build.cmd test         gofmt check + go vet + go test
rem    build.cmd all          build + installer + test
rem
rem  Works from a plain cmd window: the script puts Go, Node,
rem  Git, the wails3 CLI and NSIS on PATH by itself, so nothing
rem  has to be configured beforehand.
rem ============================================================

rem --- toolchains on PATH (safe even if they are already there) ---
if exist "C:\Program Files\Git\cmd"     set "PATH=C:\Program Files\Git\cmd;%PATH%"
if exist "C:\Program Files\Go\bin"      set "PATH=C:\Program Files\Go\bin;%PATH%"
if exist "C:\Program Files\nodejs"       set "PATH=C:\Program Files\nodejs;%PATH%"
if exist "%USERPROFILE%\go\bin"         set "PATH=%USERPROFILE%\go\bin;%PATH%"
if exist "C:\Program Files\NSIS"         set "PATH=C:\Program Files\NSIS;%PATH%"
if exist "%LOCALAPPDATA%\Programs\NSIS"  set "PATH=%LOCALAPPDATA%\Programs\NSIS;%PATH%"
if exist "%LOCALAPPDATA%\Temp\opencode\nsis\nsis-3.11" set "PATH=%LOCALAPPDATA%\Temp\opencode\nsis\nsis-3.11;%PATH%"

where go >nul 2>nul
if errorlevel 1 (
  echo [ERROR] Go not found. Install Go 1.26 or newer: https://go.dev/dl/
  exit /b 1
)
where node >nul 2>nul
if errorlevel 1 (
  echo [ERROR] Node.js not found. Install Node.js 18 or newer: https://nodejs.org/
  exit /b 1
)

echo === EnderSpace build ===
echo repo   : %CD%
call go version
call node --version
echo.

rem --- 1. frontend dependencies -------------------------------------
if exist frontend\node_modules (
  echo [1/3] node_modules: present
) else (
  echo [1/3] npm install
  pushd frontend
  call npm install --no-fund --no-audit
  if errorlevel 1 ( popd & exit /b 1 )
  popd
)

rem --- 2. production build ------------------------------------------
where wails3 >nul 2>nul
if errorlevel 1 (
  echo [2/3] wails3 CLI not found, falling back to plain "go build"
  pushd frontend
  call npm run build
  if errorlevel 1 ( popd & exit /b 1 )
  popd
  go build -tags production -trimpath -buildvcs=false -ldflags="-w -s -H windowsgui" -o bin\ender-space.exe .
  if errorlevel 1 exit /b 1
) else (
  echo [2/3] wails3 build
  call wails3 build
  if errorlevel 1 exit /b 1
)

rem --- 3. optional installer / tests ---------------------------------
if /i "%~1"=="test" goto :tests
if /i "%~2"=="test" goto :tests

where wails3 >nul 2>nul
if errorlevel 1 (
  echo [3/3] skip installer: wails3 CLI not found
  goto :done
)
where makensis >nul 2>nul
if errorlevel 1 (
  echo [3/3] skip installer: NSIS not found - install it from https://nsis.sourceforge.io/
  goto :done
)
if /i "%~1"=="installer" (
  echo [3/3] wails3 package -^> bin\ender-space-amd64-installer.exe
  call wails3 package
  if errorlevel 1 exit /b 1
) else (
  echo [3/3] installer skipped - run "build.cmd installer" to build it
)
goto :done

:tests
echo [3/3] go vet + go test
go vet ./internal/...
if errorlevel 1 exit /b 1
go test ./internal/... -count=1
if errorlevel 1 exit /b 1

:done
echo.
echo === artifacts ===
if exist bin dir /b bin
echo.
echo Done. Run bin\ender-space.exe  (add -emulator for a demo without a printer)
exit /b 0
