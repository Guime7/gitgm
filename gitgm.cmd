@echo off
set "GIT_SH="

if exist "%ProgramFiles%\Git\bin\sh.exe" (
    set "GIT_SH=%ProgramFiles%\Git\bin\sh.exe"
    goto :found
)
if exist "%ProgramFiles%\Git\usr\bin\sh.exe" (
    set "GIT_SH=%ProgramFiles%\Git\usr\bin\sh.exe"
    goto :found
)
if exist "%LocalAppData%\Programs\Git\bin\sh.exe" (
    set "GIT_SH=%LocalAppData%\Programs\Git\bin\sh.exe"
    goto :found
)
if exist "C:\Program Files (x86)\Git\bin\sh.exe" (
    set "GIT_SH=C:\Program Files (x86)\Git\bin\sh.exe"
    goto :found
)
if exist "C:\Program Files (x86)\Git\usr\bin\sh.exe" (
    set "GIT_SH=C:\Program Files (x86)\Git\usr\bin\sh.exe"
    goto :found
)

where /q sh.exe
if %ERRORLEVEL% equ 0 (
    set "GIT_SH=sh.exe"
    goto :found
)

echo [GitGM Erro] Nao foi possivel encontrar o executavel do Git Bash (sh.exe).
echo Verifique se o Git for Windows esta instalado.
exit /b 1

:found
"%GIT_SH%" "%~dp0gitgm.sh" %*
exit /b %ERRORLEVEL%