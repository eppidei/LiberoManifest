@echo off
setlocal EnableExtensions DisableDelayedExpansion
REM ============================================================================
REM LiberoManifest.bat — Standalone Multi-Repo & Workspace Bootstrapper (Windows)
REM Usage:
REM   LiberoManifest.bat [sync|init|status] [--force-cfg] [--manifest <file>]
REM     sync   (default) Ensure local Git, sync REPO entries, copy templates
REM     init   Detach from LiberoManifest remote (if cloned) & initialize fresh Git
REM     status Show git status of workspace root and all manifest REPO entries
REM ============================================================================

set "ACTION=sync"
set "FORCE_CFG=0"
set "MANIFEST_OVERRIDE="

:ParseArgs
if "%~1"=="" goto :ArgsDone
if /i "%~1"=="sync"        ( set "ACTION=sync"   & shift & goto :ParseArgs )
if /i "%~1"=="init"        ( set "ACTION=init"   & shift & goto :ParseArgs )
if /i "%~1"=="status"      ( set "ACTION=status" & shift & goto :ParseArgs )
if /i "%~1"=="--force-cfg" ( set "FORCE_CFG=1"   & shift & goto :ParseArgs )
if /i "%~1"=="/force-cfg"  ( set "FORCE_CFG=1"   & shift & goto :ParseArgs )
if /i "%~1"=="--manifest"  ( set "MANIFEST_OVERRIDE=%~2" & shift & shift & goto :ParseArgs )
if /i "%~1"=="-h"          goto :Usage
if /i "%~1"=="--help"      goto :Usage
if /i "%~1"=="/?"          goto :Usage
echo [ERROR] Unknown argument: %~1
exit /b 1

:Usage
echo Usage: %~nx0 [sync^|init^|status] [--force-cfg] [--manifest ^<path^>]
echo   sync   ^(default^) Ensure local Git, sync REPO entries, copy missing templates
echo   init   Detach from LiberoManifest template remote ^(if cloned^) ^& run sync
echo   status Show git status of workspace root and all manifest REPO entries
exit /b 0

:ArgsDone
set "WORKSPACE_ROOT=%~dp0"
if "%WORKSPACE_ROOT:~-1%"=="\" set "WORKSPACE_ROOT=%WORKSPACE_ROOT:~0,-1%"

if defined MANIFEST_OVERRIDE (
    set "MANIFEST_FILE=%MANIFEST_OVERRIDE%"
) else if exist "%WORKSPACE_ROOT%\LiberoManifest.cfg" (
    set "MANIFEST_FILE=%WORKSPACE_ROOT%\LiberoManifest.cfg"
) else (
    echo [ERROR] Manifest file 'LiberoManifest.cfg' not found in '%WORKSPACE_ROOT%'.
    exit /b 1
)

echo ======================================================================
echo  LiberoManifest [%ACTION%]
echo  Workspace : %WORKSPACE_ROOT%
echo  Manifest  : %MANIFEST_FILE%
echo ======================================================================

call :CheckWinPathLength "%WORKSPACE_ROOT%\scripts"

if /i "%ACTION%"=="status" (
    call :RunStatus
    if errorlevel 1 exit /b 1
    exit /b 0
)

call :EnsureLocalGitRepo
if errorlevel 1 exit /b 1

call :EnsureGitignore

REM Pass 1: Clone or sync REPO entries (comments & blank lines filtered up front)
for /f "tokens=1-4 delims=|" %%A in ('findstr /r /v "^[ 	]*# ^[ 	]*$" "%MANIFEST_FILE%"') do (
    call :DispatchLine "1" "%%A" "%%B" "%%C" "%%D"
    if errorlevel 1 exit /b 1
)

REM Pass 2: Execute COPY rules (e.g. scripts/BuildCfgTemplate.tcl -> src/BuildCfg.tcl)
for /f "tokens=1-4 delims=|" %%A in ('findstr /r /v "^[ 	]*# ^[ 	]*$" "%MANIFEST_FILE%"') do (
    call :DispatchLine "2" "%%A" "%%B" "%%C" "%%D"
    if errorlevel 1 exit /b 1
)

echo ======================================================================
echo  Workspace ready:
echo    1. Edit 'src\BuildCfg.tcl'
echo    2. Export *_recursive.tcl into 'src\'
echo    3. Run 'scripts\LiberoProject.tcl' in Libero ^(builds full src\ tree^)
echo ======================================================================
exit /b 0

REM ----------------------------------------------------------------------------
REM Subroutines
REM ----------------------------------------------------------------------------

:EnsureLocalGitRepo
where git >nul 2>nul
if errorlevel 1 (
    echo [ERROR] 'git' is required but was not found in PATH.
    exit /b 1
)
if not exist "%WORKSPACE_ROOT%\.git" (
    echo [GIT ] Initializing new local Git repository in '%WORKSPACE_ROOT%'
    git -C "%WORKSPACE_ROOT%" init
    if errorlevel 1 exit /b 1
    exit /b 0
)

set "ORIGIN_URL="
for /f "delims=" %%U in ('git -C "%WORKSPACE_ROOT%" remote get-url origin 2^>nul') do set "ORIGIN_URL=%%U"
if not defined ORIGIN_URL exit /b 0

echo "%ORIGIN_URL%" | findstr /i "LiberoManifest" >nul 2>nul
if errorlevel 1 exit /b 0

if /i "%ACTION%"=="init" (
    echo [GIT ] Detaching workspace from template repository ^(%ORIGIN_URL%^)
    rmdir /s /q "%WORKSPACE_ROOT%\.git"
    git -C "%WORKSPACE_ROOT%" init
    if errorlevel 1 exit /b 1
) else (
    echo [WARN] Workspace Git 'origin' still points to '%ORIGIN_URL%'.
    echo        Run '%~nx0 init' if starting a new FPGA project repository.
)
exit /b 0

:DispatchLine
set "PASS=%~1"
set "KIND=%~2"
set "F1=%~3"
set "F2=%~4"
set "F3=%~5"

call :Trim KIND
if "%KIND%"=="" exit /b 0
if "%KIND:~0,1%"=="#" exit /b 0

call :Trim F1
call :Trim F2
call :Trim F3

if "%PASS%"=="1" (
    if /i "%KIND%"=="REPO" (
        call :SyncRepo "%F1%" "%F2%" "%F3%"
        if errorlevel 1 exit /b 1
    )
    exit /b 0
)

if /i "%KIND%"=="REPO" exit /b 0
if /i "%KIND%"=="COPY" (
    call :CopyEntry "%F1%" "%F2%" "%F3%"
    if errorlevel 1 exit /b 1
    exit /b 0
)

echo [ERROR] Unknown manifest directive '%KIND%' in '%MANIFEST_FILE%'.
exit /b 1

:NormalizeRelPath
set "NP_VAL=%~2"
if not defined NP_VAL ( set "%~1=" & exit /b 0 )
set "NP_VAL=%NP_VAL:\=/%"
:StripLeadSlash
if defined NP_VAL if "%NP_VAL:~0,1%"=="/" ( set "NP_VAL=%NP_VAL:~1%" & goto :StripLeadSlash )
:StripTrailSlash
if defined NP_VAL if "%NP_VAL:~-1%"=="/" ( set "NP_VAL=%NP_VAL:~0,-1%" & goto :StripTrailSlash )
set "%~1=%NP_VAL%"
exit /b 0

:SyncRepo
call :NormalizeRelPath REL_P "%~1"
set "REPO_URL=%~2"
set "REPO_REF=%~3"

if "%REL_P%"=="" (
    echo [ERROR] Empty target path in REPO directive.
    exit /b 1
)
if "%REPO_URL%"=="" (
    echo [ERROR] Empty repository URL for REPO '%REL_P%'.
    exit /b 1
)

set "REL_WIN=%REL_P:/=\%"
set "ABS_P=%WORKSPACE_ROOT%\%REL_WIN%"

call :AppendGitignoreEntry "%REL_P%/"

if exist "%ABS_P%\.git" goto :UpdateExistingRepo

if exist "%ABS_P%\*" (
    for /f "delims=" %%X in ('dir /b /a "%ABS_P%" 2^>nul') do (
        echo [WARN] Directory '%REL_P%' already exists and is non-empty; skipping clone.
        exit /b 0
    )
)

echo [REPO] Cloning '%REPO_URL%' -^> '%REL_P%'
git clone "%REPO_URL%" "%ABS_P%"
if errorlevel 1 exit /b 1
if "%REPO_REF%"=="" exit /b 0

call :CheckoutRef "%ABS_P%" "%REPO_REF%" "0"
if errorlevel 1 exit /b 1
exit /b 0

:UpdateExistingRepo
echo [REPO] Checking existing repository: %REL_P%
set "IS_DIRTY="
for /f "delims=" %%S in ('git -C "%ABS_P%" status --porcelain 2^>nul') do set "IS_DIRTY=1"
if defined IS_DIRTY (
    echo [WARN] Uncommitted changes in '%REL_P%'; skipping update to protect local edits.
    exit /b 0
)

git -C "%ABS_P%" fetch --prune --tags origin
if errorlevel 1 exit /b 1

if not "%REPO_REF%"=="" (
    call :CheckoutRef "%ABS_P%" "%REPO_REF%" "1"
    if errorlevel 1 exit /b 1
    exit /b 0
)

REM No explicit ref -> fast-forward current branch if tracking origin
set "CUR_BRANCH="
for /f "delims=" %%B in ('git -C "%ABS_P%" symbolic-ref --quiet --short HEAD 2^>nul') do set "CUR_BRANCH=%%B"
if defined CUR_BRANCH (
    git -C "%ABS_P%" show-ref --verify --quiet "refs/remotes/origin/%CUR_BRANCH%"
    if not errorlevel 1 (
        git -C "%ABS_P%" merge --ff-only "origin/%CUR_BRANCH%"
        if errorlevel 1 exit /b 1
    )
)
exit /b 0

:CheckoutRef
set "CO_DIR=%~1"
set "CO_REF=%~2"
set "DO_MERGE=%~3"

git -C "%CO_DIR%" show-ref --verify --quiet "refs/remotes/origin/%CO_REF%"
if not errorlevel 1 (
    git -C "%CO_DIR%" show-ref --verify --quiet "refs/heads/%CO_REF%"
    if not errorlevel 1 (
        git -C "%CO_DIR%" checkout "%CO_REF%"
        if errorlevel 1 exit /b 1
    ) else (
        git -C "%CO_DIR%" checkout -b "%CO_REF%" --track "origin/%CO_REF%"
        if errorlevel 1 exit /b 1
    )
    if "%DO_MERGE%"=="1" (
        git -C "%CO_DIR%" merge --ff-only "origin/%CO_REF%"
        if errorlevel 1 exit /b 1
    )
    exit /b 0
)

git -C "%CO_DIR%" show-ref --verify --quiet "refs/tags/%CO_REF%"
if not errorlevel 1 (
    git -C "%CO_DIR%" checkout "tags/%CO_REF%"
    if errorlevel 1 exit /b 1
    exit /b 0
)

git -C "%CO_DIR%" checkout "%CO_REF%"
if errorlevel 1 exit /b 1
exit /b 0

:CopyEntry
call :NormalizeRelPath SRC_REL "%~1"
call :NormalizeRelPath DST_REL "%~2"
set "CP_MODE=%~3"
if "%CP_MODE%"=="" set "CP_MODE=once"

set "SRC_WIN=%SRC_REL:/=\%"
set "DST_WIN=%DST_REL:/=\%"
set "SRC_ABS=%WORKSPACE_ROOT%\%SRC_WIN%"
set "DST_ABS=%WORKSPACE_ROOT%\%DST_WIN%"

if not exist "%SRC_ABS%" (
    echo [ERROR] Template/source file not found: '%SRC_ABS%' ^(verify its REPO cloned cleanly^)
    exit /b 1
)

for %%P in ("%DST_ABS%") do (
    if not exist "%%~dpP" mkdir "%%~dpP"
)

if not exist "%DST_ABS%" (
    copy /y "%SRC_ABS%" "%DST_ABS%" >nul
    if errorlevel 1 exit /b 1
    echo [COPY] Initialized '%DST_REL%' from '%SRC_REL%'
    exit /b 0
)

set "DO_OVERWRITE=0"
if /i "%CP_MODE%"=="always" set "DO_OVERWRITE=1"
if "%FORCE_CFG%"=="1" set "DO_OVERWRITE=1"

if "%DO_OVERWRITE%"=="1" (
    copy /y "%DST_ABS%" "%DST_ABS%.bak" >nul
    copy /y "%SRC_ABS%" "%DST_ABS%" >nul
    if errorlevel 1 exit /b 1
    echo [COPY] Refreshed '%DST_REL%' from '%SRC_REL%' - backup saved to '%DST_REL%.bak'
) else (
    echo [SKIP] '%DST_REL%' already exists - kept existing file; pass --force-cfg to reset
)
exit /b 0

:RunStatus
if exist "%WORKSPACE_ROOT%\.git" (
    echo --- [ROOT] . ---
    git -C "%WORKSPACE_ROOT%" status -sb
)
for /f "tokens=1-2 delims=|" %%A in ('findstr /r /v "^[ 	]*# ^[ 	]*$" "%MANIFEST_FILE%"') do (
    call :StatusLine "%%A" "%%B"
)
exit /b 0

:StatusLine
set "S_KIND=%~1"
set "S_PATH=%~2"
call :Trim S_KIND
if /i not "%S_KIND%"=="REPO" exit /b 0
call :Trim S_PATH
call :NormalizeRelPath S_PATH "%S_PATH%"
set "S_WIN=%S_PATH:/=\%"
if exist "%WORKSPACE_ROOT%\%S_WIN%\.git" (
    echo --- [REPO] %S_PATH% ---
    git -C "%WORKSPACE_ROOT%\%S_WIN%" status -sb
) else (
    echo --- [REPO] %S_PATH% [not cloned] ---
)
exit /b 0

:EnsureGitignore
set "GI_FILE=%WORKSPACE_ROOT%\.gitignore"
set "GI_NEW=0"
if not exist "%GI_FILE%" (
    set "GI_NEW=1"
    (
        echo # Libero SoC generated project ^& build artifacts
    ) > "%GI_FILE%"
)
for %%E in (
    "build/"
    "*.prjx"
    "*.log"
    "*.Log"
    "BuildLog.txt"
    "*.jou"
    "*.dmp"
    "src/MSS/*.cxz"
    "src/MSS/*.xml"
    "src/MSS/*.html"
    "*.bak"
) do call :AppendGitignoreEntry "%%~E"

if "%GI_NEW%"=="1" echo [INIT] Created '.gitignore' with Libero SoC ignore rules
exit /b 0

:AppendGitignoreEntry
set "ENTRY=%~1"
set "GI_FILE=%WORKSPACE_ROOT%\.gitignore"
if not exist "%GI_FILE%" exit /b 0
findstr /l /x /c:"%ENTRY%" "%GI_FILE%" >nul 2>nul
if errorlevel 1 (
    >> "%GI_FILE%" echo %ENTRY%
)
exit /b 0

:CheckWinPathLength
set "CHECK_STR=%~1"
setlocal EnableDelayedExpansion
set "LEN=0"
:LenLoop
if defined CHECK_STR (
    set "CHECK_STR=!CHECK_STR:~1!"
    set /a LEN+=1
    goto :LenLoop
)
if !LEN! GEQ 90 (
    echo [WARN] Scripts path is !LEN! chars ^>= 90; Libero SoC on Windows may reject deep paths!
)
endlocal
exit /b 0

:Trim
set "TR_TMP=%~1"
call set "TR_VAL=%%%TR_TMP%%%"
if not defined TR_VAL exit /b 0
setlocal EnableDelayedExpansion
set "STR=!TR_VAL:	= !"
for /f "tokens=* delims= " %%T in ("!STR!") do set "STR=%%T"
:TrimRight
if defined STR if "!STR:~-1!"==" " (
    set "STR=!STR:~0,-1!"
    goto :TrimRight
)
if not defined STR ( endlocal & set "%TR_TMP%=" & exit /b 0 )
for /f "delims=" %%R in ("!STR!") do ( endlocal & set "%TR_TMP%=%%R" )
exit /b 0