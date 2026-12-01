@echo off
setlocal EnableExtensions EnableDelayedExpansion
REM ============================================================================
REM LiberoManifest.bat — Create a Libero Project Git Repo + LiberoScripts Subtree
REM All configuration values MUST be defined in LiberoManifest.cfg (no defaults)
REM ============================================================================

set "SCRIPT_DIR=%~dp0"
if "!SCRIPT_DIR:~-1!"=="\" set "SCRIPT_DIR=!SCRIPT_DIR:~0,-1!"

set "MANIFEST_FILE=%CD%\LiberoManifest.cfg"
if not exist "!MANIFEST_FILE!" if exist "!SCRIPT_DIR!\LiberoManifest.cfg" (
    set "MANIFEST_FILE=!SCRIPT_DIR!\LiberoManifest.cfg"
)

REM Zero built-in defaults: every value must come from LiberoManifest.cfg
set "PROJECT_NAME="
set "SCRIPTS_REPO_URL="
set "SCRIPTS_BRANCH="
set "SCRIPTS_PREFIX="
set "CFG_TEMPLATE_SRC="
set "CFG_DEST="

set "FORCE_CFG=0"
set "UPDATE_MODE=0"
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
echo [TIP  ] Project and repository settings must be set inside "LiberoManifest.cfg" ^(run %~nx0 --help for options^).
exit /b 1

:args_done
if "!SHOW_HELP!"=="1" (call :show_help & exit /b 0)

REM 2. Enforce presence of LiberoManifest.cfg
if not exist "!MANIFEST_FILE!" (
    echo [ERROR] Configuration file not found: "!MANIFEST_FILE!"
    echo [TIP  ] Copy "LiberoManifest.cfg" into "%CD%" ^(or pass --manifest ^<path^>^) and fill all mandatory fields.
    exit /b 1
)

REM 3. Parse LiberoManifest.cfg
set "CFG_PARSE_ERR=0"
call :load_manifest "!MANIFEST_FILE!"
if "!CFG_PARSE_ERR!"=="1" exit /b 1

REM 4. Validate all mandatory fields (collect all errors + tips before exiting)
set "MISSING=0"
call :require_field PROJECT_NAME     "Set the new project folder name, e.g.: PROJECT_NAME = ode_reference_design"
call :require_field SCRIPTS_REPO_URL "Set the LiberoScripts Git URL, e.g.: SCRIPTS_REPO_URL = https://github.com/my-org/LiberoScripts.git"
call :require_field SCRIPTS_BRANCH   "Set the branch or tag to pull, e.g.: SCRIPTS_BRANCH = main"
call :require_field SCRIPTS_PREFIX   "Set the target subtree folder inside the project, e.g.: SCRIPTS_PREFIX = scripts"
call :require_field CFG_TEMPLATE_SRC "Set the template source path, e.g.: CFG_TEMPLATE_SRC = scripts/BuildCfgTemplate.tcl"
call :require_field CFG_DEST         "Set the config destination path, e.g.: CFG_DEST = src/BuildCfg.tcl"

if not "!MISSING!"=="0" (
    echo [ABORT] !MISSING! mandatory field^(s^) missing or invalid in "!MANIFEST_FILE!".
    exit /b 1
)

where git >nul 2>&1
if errorlevel 1 (
    echo [ERROR] "git" was not found in PATH.
    echo [TIP  ] Install Git for Windows and verify "git --version" works in your terminal.
    exit /b 1
)

set "SCRIPTS_PREFIX=!SCRIPTS_PREFIX:\=/!"
if "!SCRIPTS_PREFIX:~0,1!"=="/" set "SCRIPTS_PREFIX=!SCRIPTS_PREFIX:~1!"
if "!SCRIPTS_PREFIX:~-1!"=="/"  set "SCRIPTS_PREFIX=!SCRIPTS_PREFIX:~0,-1!"

for %%I in ("!PROJECT_NAME!") do (set "TARGET_REPO=%%~fI" & set "REPO_LEAF=%%~nxI")

if exist "!TARGET_REPO!" if "!UPDATE_MODE!"=="0" if "!FORCE_CFG!"=="0" (
    echo [ERROR] Target project directory "!TARGET_REPO!" already exists.
    echo [TIP  ] Change PROJECT_NAME in "!MANIFEST_FILE!", or pass --update ^(to pull latest scripts^) / --force-cfg ^(to reset !CFG_DEST!^).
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
        echo 1. Edit `!CFG_DEST!` ^(set `project.name`, `device`, and `constraints`^).
        echo 2. Export `*_recursive.tcl` from Libero into `src/`.
        echo 3. Run `!SCRIPTS_PREFIX!/LiberoProject.tcl` in Libero SoC.
        echo 4. Update scripts: `git subtree pull --prefix !SCRIPTS_PREFIX! !SCRIPTS_REPO_URL! !SCRIPTS_BRANCH! --squash`
        echo 5. Push scripts:   `git subtree push --prefix !SCRIPTS_PREFIX! !SCRIPTS_REPO_URL! !SCRIPTS_BRANCH!`
    ) > ReadMe.md || goto :fail_in_repo

    (
        echo build/
        echo !SCRIPTS_PREFIX!/pkgIndex.tcl
        echo *.prjx
        echo *.log
        echo *.Log
        echo BuildLog.txt
        echo *.jou
        echo *.dmp
        echo src/MSS/*.cxz
        echo src/MSS/*.xml
        echo src/MSS/*.html
        echo *.bak
    ) > .gitignore || goto :fail_in_repo

    git add ReadMe.md .gitignore || goto :fail_in_repo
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

set "SRC_WIN=!CFG_TEMPLATE_SRC:/=\!"
set "DST_WIN=!CFG_DEST:/=\!"
if not exist "!SRC_WIN!" (
    echo [ERROR] Template "!CFG_TEMPLATE_SRC!" not found after pulling "!SCRIPTS_PREFIX!".
    echo [TIP  ] Verify CFG_TEMPLATE_SRC in "!MANIFEST_FILE!" and ensure the file exists in "!SCRIPTS_REPO_URL!" ^(!SCRIPTS_BRANCH!^).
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
    echo [TIP  ] Every setting must use "KEY = VALUE" format ^(e.g., PROJECT_NAME = my_project^).
    set "CFG_PARSE_ERR=1"
    exit /b 1
)

REM Append '#' sentinel so an empty value after '=' (e.g. 'PROJECT_NAME =') still yields %%B='#'
set "K="
set "V_RAW="
for /f "eol= tokens=1,* delims==" %%A in ("!CLEAN_LINE!#") do (
    set "K=%%A"
    set "V_RAW=%%B"
)
if not defined V_RAW (
    echo [ERROR] Invalid syntax ^(missing "="^) in "!MANIFEST_FILE!": "!CLEAN_LINE!"
    echo [TIP  ] Every setting must use "KEY = VALUE" format ^(e.g., PROJECT_NAME = my_project^).
    set "CFG_PARSE_ERR=1"
    exit /b 1
)

set "V=!V_RAW:~0,-1!"
call :trim K
call :trim V

if /i "!K!"=="PROJECT_NAME"     (set "PROJECT_NAME=!V!"     & exit /b 0)
if /i "!K!"=="SCRIPTS_REPO_URL" (set "SCRIPTS_REPO_URL=!V!" & exit /b 0)
if /i "!K!"=="SCRIPTS_BRANCH"   (set "SCRIPTS_BRANCH=!V!"   & exit /b 0)
if /i "!K!"=="SCRIPTS_PREFIX"   (set "SCRIPTS_PREFIX=!V!"   & exit /b 0)
if /i "!K!"=="CFG_TEMPLATE_SRC" (set "CFG_TEMPLATE_SRC=!V!" & exit /b 0)
if /i "!K!"=="CFG_DEST"         (set "CFG_DEST=!V!"         & exit /b 0)

echo [WARN ] Unknown key "!K!" in "!MANIFEST_FILE!" ^(ignored^).
echo [TIP  ] Valid keys: PROJECT_NAME, SCRIPTS_REPO_URL, SCRIPTS_BRANCH, SCRIPTS_PREFIX, CFG_TEMPLATE_SRC, CFG_DEST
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
echo   %~nx0 [--manifest ^<File^>] [--update] [--force-cfg]
echo.
echo Options:
echo   -m, --manifest ^<File^>  Path to configuration file ^(default: .\LiberoManifest.cfg^)
echo   --update               Pull latest LiberoScripts subtree in an existing project repo
echo   --force-cfg            Overwrite CFG_DEST from CFG_TEMPLATE_SRC ^(creates .bak backup^)
echo   -h, --help, /?         Show this help message and exit
echo.
echo Mandatory keys in LiberoManifest.cfg:
echo   PROJECT_NAME, SCRIPTS_REPO_URL, SCRIPTS_BRANCH, SCRIPTS_PREFIX, CFG_TEMPLATE_SRC, CFG_DEST
echo.
exit /b 0