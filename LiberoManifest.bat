@echo off
setlocal EnableExtensions EnableDelayedExpansion
REM ============================================================================
REM LiberoManifest.bat — Create a Libero Project Git Repo + Folder Tree + Subtree
REM ============================================================================

set "SCRIPT_DIR=%~dp0"
if "!SCRIPT_DIR:~-1!"=="\" set "SCRIPT_DIR=!SCRIPT_DIR:~0,-1!"

set "MANIFEST_FILE=%CD%\LiberoManifest.cfg"
if not exist "!MANIFEST_FILE!" if exist "!SCRIPT_DIR!\LiberoManifest.cfg" (
    set "MANIFEST_FILE=!SCRIPT_DIR!\LiberoManifest.cfg"
)

REM Fixed internal layout (tightly coupled with LiberoScripts; not user-configurable)
set "SCRIPTS_PREFIX=scripts"
set "CFG_TEMPLATE_SRC=scripts/BuildCfgTemplate.tcl"
set "CFG_DEST=src/BuildCfg.tcl"

REM Built-in defaults for optional manifest fields
set "DEFAULT_SCRIPTS_REPO_URL=https://github.com/eppidei/LiberoScripts.git"
set "DEFAULT_SCRIPTS_BRANCH=main"

REM Values loaded from LiberoManifest.cfg
set "PROJECT_NAME="
set "SCRIPTS_REPO_URL="
set "SCRIPTS_BRANCH="

set "FORCE_CFG=0"
set "UPDATE_MODE=0"
set "TREE_ONLY=0"
set "SHOW_HELP=0"

REM 1. Parse operational CLI flags only
:parse_args
if "%~1"=="" goto :args_done
set "ARG=%~1"
set "NEXT_ARG=%~2"

if /i "!ARG!"=="-h"          (set "SHOW_HELP=1"   & shift & goto :parse_args)
if /i "!ARG!"=="--help"      (set "SHOW_HELP=1"   & shift & goto :parse_args)
if /i "!ARG!"=="/?"          (set "SHOW_HELP=1"   & shift & goto :parse_args)
if /i "!ARG!"=="help"        (set "SHOW_HELP=1"   & shift & goto :parse_args)
if /i "!ARG!"=="--force-cfg" (set "FORCE_CFG=1"   & shift & goto :parse_args)
if /i "!ARG!"=="/force-cfg"  (set "FORCE_CFG=1"   & shift & goto :parse_args)
if /i "!ARG!"=="--update"    (set "UPDATE_MODE=1" & shift & goto :parse_args)
if /i "!ARG!"=="/update"     (set "UPDATE_MODE=1" & shift & goto :parse_args)
if /i "!ARG!"=="--tree"      (set "TREE_ONLY=1"   & shift & goto :parse_args)
if /i "!ARG!"=="/tree"       (set "TREE_ONLY=1"   & shift & goto :parse_args)

for %%M in (-m -manifest --manifest) do (
    if /i "!ARG!"=="%%M" (
        if "!NEXT_ARG!"=="" (
            echo [ERROR] Missing file path after "!ARG!".
            echo [TIP  ] Pass a valid config file, e.g.: %~nx0 --manifest .\LiberoManifest.cfg
            exit /b 1
        )
        set "MANIFEST_FILE=!NEXT_ARG!"
        shift & shift & goto :parse_args
    )
)

echo [ERROR] Unsupported command-line argument "!ARG!".
echo [TIP  ] Project settings must be configured inside "LiberoManifest.cfg" ^(run %~nx0 --help for options^).
exit /b 1

:args_done
if "!SHOW_HELP!"=="1" (call :show_help & exit /b 0)

REM 2. Enforce presence of LiberoManifest.cfg
if not exist "!MANIFEST_FILE!" (
    echo [ERROR] Configuration file not found: "!MANIFEST_FILE!"
    echo [TIP  ] Copy "LiberoManifest.cfg" into "%CD%" ^(or pass --manifest ^<path^>^) and set PROJECT_NAME.
    exit /b 1
)

REM 3. Parse LiberoManifest.cfg and apply defaults for optional fields
set "CFG_PARSE_ERR=0"
call :load_manifest "!MANIFEST_FILE!"
if "!CFG_PARSE_ERR!"=="1" exit /b 1

if not defined SCRIPTS_REPO_URL set "SCRIPTS_REPO_URL=!DEFAULT_SCRIPTS_REPO_URL!"
if not defined SCRIPTS_BRANCH   set "SCRIPTS_BRANCH=!DEFAULT_SCRIPTS_BRANCH!"

REM 4. Validate mandatory fields and check for unreplaced template placeholders
set "MISSING=0"
call :require_field PROJECT_NAME     "Set the new project folder name, e.g.: PROJECT_NAME = my_libero_reference_design"
call :require_field SCRIPTS_REPO_URL "Set a valid Git URL or leave empty for default: !DEFAULT_SCRIPTS_REPO_URL!"
call :require_field SCRIPTS_BRANCH   "Set a valid branch/tag or leave empty for default: !DEFAULT_SCRIPTS_BRANCH!"

if not "!MISSING!"=="0" (
    echo [ABORT] !MISSING! field^(s^) missing or invalid in "!MANIFEST_FILE!".
    exit /b 1
)

where git >nul 2>&1
if errorlevel 1 (
    echo [ERROR] "git" was not found in PATH.
    echo [TIP  ] Install Git for Windows and verify "git --version" works in your terminal.
    exit /b 1
)

for %%I in ("!PROJECT_NAME!") do (set "TARGET_REPO=%%~fI" & set "REPO_LEAF=%%~nxI")

if exist "!TARGET_REPO!" if "!UPDATE_MODE!"=="0" if "!FORCE_CFG!"=="0" if "!TREE_ONLY!"=="0" (
    echo [ERROR] Target project directory "!TARGET_REPO!" already exists.
    echo [TIP  ] Change PROJECT_NAME in "!MANIFEST_FILE!", or pass --tree ^(create missing folders^), --update ^(pull latest scripts^), or --force-cfg ^(reset !CFG_DEST!^).
    exit /b 1
)

echo ======================================================================
echo  Manifest     : !MANIFEST_FILE!
echo  Project Repo : !TARGET_REPO!
echo  Subtree      : !SCRIPTS_REPO_URL! ^(!SCRIPTS_BRANCH!^) -^> !SCRIPTS_PREFIX!
echo  Config Copy  : !CFG_TEMPLATE_SRC! -^> !CFG_DEST!
echo ======================================================================

if not exist "!TARGET_REPO!" (mkdir "!TARGET_REPO!" || exit /b 1)
pushd "!TARGET_REPO!" || exit /b 1

if not exist ".git" (
    echo [GIT ] Initializing "!REPO_LEAF!"...
    git init || goto :fail_in_repo
)

git rev-parse --verify HEAD >nul 2>&1
if errorlevel 1 (
    (
        echo # !REPO_LEAF!
        echo.
        echo 1. Populate `src/` ^(HDL in `src/hdl/`, constraints in `src/constraints/`, SoftConsole projects in `src/softconsole/`, and `*_recursive.tcl` in `src/`^).
        echo 2. Edit `!CFG_DEST!` ^(set `project.name`, `device`, `constraints`, `ext_repos`, and `softconsole`^).
        echo 3. Build everything headlessly ^(no GUI required^): `build.bat` ^(Windows^) or `./build.sh` ^(Linux^).
        echo 4. Or run `!SCRIPTS_PREFIX!/LiberoProject.tcl` inside Libero SoC.
        echo 5. Recreate empty folders after clone: `LiberoManifest.bat --tree`
        echo 6. Update scripts: `git subtree pull --prefix !SCRIPTS_PREFIX! !SCRIPTS_REPO_URL! !SCRIPTS_BRANCH! --squash`
        echo 7. Push scripts:   `git subtree push --prefix !SCRIPTS_PREFIX! !SCRIPTS_REPO_URL! !SCRIPTS_BRANCH!`
    ) > ReadMe.md || goto :fail_in_repo

    (
        echo @echo off
        echo call "%%~dp0!SCRIPTS_PREFIX:/=\!\run_build.bat" %%*
        echo exit /b %%ERRORLEVEL%%
    ) > build.bat || goto :fail_in_repo

    (
        echo #!/usr/bin/env bash
        echo exec "$^(cd "$^(dirname "${BASH_SOURCE[0]}"^)" && pwd^)/!SCRIPTS_PREFIX!/run_build.sh" "$@"
    ) > build.sh || goto :fail_in_repo

    (
        echo build/
        echo sc_workspace/
        echo !SCRIPTS_PREFIX!/pkgIndex.tcl
        echo *.prjx
        echo *.log
        echo *.Log
        echo BuildLog.txt
        echo *.jou
        echo *.dmp
        echo src/component/
        echo src/MSS/*.cxz
        echo src/MSS/*.xml
        echo src/MSS/*.html
        echo src/softconsole/*/*-debug/
        echo src/softconsole/*/*-release/
        echo src/softconsole/*/Debug/
        echo src/softconsole/*/Release/
        echo *.bak
    ) > .gitignore || goto :fail_in_repo

    git add ReadMe.md .gitignore build.bat build.sh || goto :fail_in_repo
    git commit -m "Initial commit for !REPO_LEAF!" || goto :fail_in_repo
)

set "PREFIX_WIN=!SCRIPTS_PREFIX:/=\!"
if not exist "!PREFIX_WIN!" (
    echo [SUBTREE] Adding LiberoScripts into "!SCRIPTS_PREFIX!"...
    git subtree add --prefix "!SCRIPTS_PREFIX!" "!SCRIPTS_REPO_URL!" "!SCRIPTS_BRANCH!" --squash || goto :fail_in_repo
) else if "!UPDATE_MODE!"=="1" (
    echo [SUBTREE] Updating LiberoScripts in "!SCRIPTS_PREFIX!"...
    git subtree pull --prefix "!SCRIPTS_PREFIX!" "!SCRIPTS_REPO_URL!" "!SCRIPTS_BRANCH!" --squash || goto :fail_in_repo
)

call :create_project_dirs || goto :fail_in_repo

set "SRC_WIN=!CFG_TEMPLATE_SRC:/=\!"
set "DST_WIN=!CFG_DEST:/=\!"
if not exist "!SRC_WIN!" (
    echo [ERROR] Template "!CFG_TEMPLATE_SRC!" not found after pulling "!SCRIPTS_PREFIX!".
    echo [TIP  ] Verify "!CFG_TEMPLATE_SRC!" exists in "!SCRIPTS_REPO_URL!" ^(!SCRIPTS_BRANCH!^).
    goto :fail_in_repo
)

for %%D in ("!DST_WIN!\..") do if not exist "%%~fD" (mkdir "%%~fD" || goto :fail_in_repo)
if not exist "!DST_WIN!" (
    copy /y "!SRC_WIN!" "!DST_WIN!" >nul || goto :fail_in_repo
    echo [COPY] Created "!CFG_DEST!" from "!CFG_TEMPLATE_SRC!"
) else if "!FORCE_CFG!"=="1" (
    copy /y "!DST_WIN!" "!DST_WIN!.bak" >nul
    copy /y "!SRC_WIN!" "!DST_WIN!" >nul || goto :fail_in_repo
    echo [COPY] Reset "!CFG_DEST!" from "!CFG_TEMPLATE_SRC!" ^(backup: "!CFG_DEST!.bak"^)
) else (
    echo [SKIP] Kept existing "!CFG_DEST!" ^(pass --force-cfg to overwrite^)
)

popd
echo [DONE] Project repository "!REPO_LEAF!" is ready.
exit /b 0

:fail_in_repo
set "ERR_CODE=!ERRORLEVEL!"
if "!ERR_CODE!"=="0" set "ERR_CODE=1"
popd
echo [ERROR] Setup failed ^(exit code !ERR_CODE!^).
exit /b !ERR_CODE!

:create_project_dirs
REM Fixed workspace directory layout required by LiberoScripts (not user-configurable).
REM Note: src\softconsole\hss is intentionally omitted so PullHssSubtree can add it via git subtree.
set "CREATED_DIRS=0"
set "EXISTING_DIRS=0"
for %%D in (
    "ext_repos"
    "src"
    "src\hdl"
    "src\components"
    "src\constraints"
    "src\clients"
    "src\clients\ram"
    "src\clients\snvm"
    "src\clients\spi"
    "src\clients\uprom"
    "src\clients\envm"
    "src\softconsole"
    "src\userscripts"
    "src\MSS"
) do (
    if not exist "%%~D\" (
        if exist "%%~D" (
            echo [ERROR] Cannot create folder "%%~D": a file with that name already exists.
            exit /b 1
        )
        mkdir "%%~D" || exit /b 1
        set "REL_SHOW=%%~D"
        echo [TREE] Created "!REL_SHOW:\=/!/"
        set /a CREATED_DIRS+=1
    ) else (
        set /a EXISTING_DIRS+=1
    )
)
if "!CREATED_DIRS!"=="0" (
    echo [TREE] Verified project folder tree ^(!EXISTING_DIRS! folder^(s^) already present^).
) else (
    echo [TREE] Created !CREATED_DIRS! folder^(s^) ^(!EXISTING_DIRS! already present^).
)
exit /b 0

:load_manifest
for /f "usebackq eol=# tokens=*" %%L in ("%~1") do (
    set "RAW_LINE=%%L"
    call :parse_manifest_line
    if "!CFG_PARSE_ERR!"=="1" exit /b 1
)
exit /b 0

:parse_manifest_line
call :trim RAW_LINE
if not defined RAW_LINE exit /b 0
if "!RAW_LINE:~0,1!"=="#" exit /b 0

REM Strip inline '#' comments
for /f "eol= tokens=1 delims=#" %%C in ("!RAW_LINE!") do set "CLEAN_LINE=%%C"
call :trim CLEAN_LINE
if not defined CLEAN_LINE exit /b 0

if "!CLEAN_LINE:~0,1!"=="=" (
    echo [ERROR] Missing key name before "=" in "!MANIFEST_FILE!": "!CLEAN_LINE!"
    echo [TIP  ] Every setting must use "KEY = VALUE" format ^(e.g., PROJECT_NAME = my_libero_reference_design^).
    set "CFG_PARSE_ERR=1"
    exit /b 1
)

REM Append '#' sentinel so an empty value after '=' (e.g. 'SCRIPTS_BRANCH =') still yields %%B='#'
set "K="
set "V_RAW="
for /f "eol= tokens=1,* delims==" %%A in ("!CLEAN_LINE!#") do (
    set "K=%%A"
    set "V_RAW=%%B"
)
if not defined V_RAW (
    echo [ERROR] Invalid syntax ^(missing "="^) in "!MANIFEST_FILE!": "!CLEAN_LINE!"
    echo [TIP  ] Every setting must use "KEY = VALUE" format ^(e.g., PROJECT_NAME = my_libero_reference_design^).
    set "CFG_PARSE_ERR=1"
    exit /b 1
)

set "V=!V_RAW:~0,-1!"
call :trim K
call :trim V

if /i "!K!"=="PROJECT_NAME"     (set "PROJECT_NAME=!V!"     & exit /b 0)
if /i "!K!"=="SCRIPTS_REPO_URL" (set "SCRIPTS_REPO_URL=!V!" & exit /b 0)
if /i "!K!"=="SCRIPTS_BRANCH"   (set "SCRIPTS_BRANCH=!V!"   & exit /b 0)

echo [WARN ] Unknown key "!K!" in "!MANIFEST_FILE!" ^(ignored^).
echo [TIP  ] Valid keys: PROJECT_NAME, SCRIPTS_REPO_URL, SCRIPTS_BRANCH
exit /b 0

:require_field
set "FNAME=%~1"
set "FTIP=%~2"
set "FVAL=!%FNAME%!"
if not defined FVAL (
    echo [ERROR] Missing mandatory field "!FNAME!" in "!MANIFEST_FILE!".
    echo [TIP  ] !FTIP!
    set /a MISSING+=1
    exit /b 0
)
if not "!FVAL!"=="!FVAL:<=!" (
    echo [ERROR] Field "!FNAME!" in "!MANIFEST_FILE!" still contains a template placeholder ^("!FVAL!"^).
    echo [TIP  ] Replace the placeholder value. !FTIP!
    set /a MISSING+=1
    exit /b 0
)
if not "!FVAL!"=="!FVAL:>=!" (
    echo [ERROR] Field "!FNAME!" in "!MANIFEST_FILE!" still contains a template placeholder ^("!FVAL!"^).
    echo [TIP  ] Replace the placeholder value. !FTIP!
    set /a MISSING+=1
    exit /b 0
)
exit /b 0

:trim
set "s=!%~1!"
:trim_l
if not defined s (set "%~1=" & exit /b 0)
if "!s:~0,1!"==" " (set "s=!s:~1!" & goto :trim_l)
if "!s:~0,1!"=="	" (set "s=!s:~1!" & goto :trim_l)
:trim_r
if not defined s (set "%~1=" & exit /b 0)
if "!s:~-1!"==" " (set "s=!s:~0,-1!" & goto :trim_r)
if "!s:~-1!"=="	" (set "s=!s:~0,-1!" & goto :trim_r)
for /f "eol= delims=" %%Q in ("!s!") do set "s=%%~Q"
set "%~1=!s!"
exit /b 0

:show_help
echo.
echo Usage:
echo   %~nx0 [--manifest ^<File^>] [--tree] [--update] [--force-cfg]
echo.
echo Options:
echo   -m, --manifest ^<File^>  Path to configuration file ^(default: .\LiberoManifest.cfg^)
echo   --tree                 Recreate any missing src/ workspace folders in an existing repo
echo   --update               Pull latest LiberoScripts subtree ^(and verify src/ folders^)
echo   --force-cfg            Overwrite !CFG_DEST! from !CFG_TEMPLATE_SRC! ^(creates .bak backup^)
echo   -h, --help, /?         Show this help message and exit
echo.
echo Configuration keys in LiberoManifest.cfg:
echo   PROJECT_NAME      [MANDATORY] Target project folder / Git repository name
echo   SCRIPTS_REPO_URL  [OPTIONAL ] Default: !DEFAULT_SCRIPTS_REPO_URL!
echo   SCRIPTS_BRANCH    [OPTIONAL ] Default: !DEFAULT_SCRIPTS_BRANCH!
echo.
exit /b 0