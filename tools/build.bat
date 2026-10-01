@echo off
rem ============================================================
rem ShiHuaMusic (HarmonyOS) - standard build script
rem
rem Run it via tools\run-checks.bat or bg.py in the BACKGROUND:
rem this machine has crashed before when several builds ran at once
rem (see HANDOFF.md 3.4).
rem
rem Pass criteria: log contains BUILD SUCCESSFUL and HVIGOR_EXIT=0.
rem The only acceptable warning is the missing signingConfigs one
rem (pre-existing state of this project).
rem
rem NOTE: keep this file ASCII-only. cmd reads .bat in the OEM
rem codepage, so UTF-8 Chinese here would be parsed as garbage.
rem ============================================================
chcp 65001 > nul
set "DEVECO_SDK_HOME=D:\HUAWEICode\DevEco Studio\sdk"
set "NODE_HOME=D:\HUAWEICode\DevEco Studio\tools\node"
set "PATH=%NODE_HOME%;%PATH%"
cd /d D:\WXCode\ShiHuaMusic
call "D:\HUAWEICode\DevEco Studio\tools\hvigor\bin\hvigorw.bat" --mode module -p product=default assembleHap --no-daemon
echo HVIGOR_EXIT=%ERRORLEVEL%
