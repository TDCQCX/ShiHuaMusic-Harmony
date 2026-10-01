@echo off
rem ============================================================
rem ShiHuaMusic (HarmonyOS) - full post-change verification.
rem
rem   1/4 verifier self-test       (tools\selftest.py)
rem   2/4 static baseline checks   (tools\verify.py)
rem   3/4 compile build            (hvigorw assembleHap)
rem   4/4 change audit, logged     (tools\audit.py --out)
rem
rem Usage (ALWAYS in the background, see HANDOFF.md 3.4):
rem   python C:\Users\TDCQCX\.codex\bin\bg.py run ^
rem     "D:\WXCode\ShiHuaMusic\tools\run-checks.bat" --shell cmd ^
rem     --name shihua-checks --cwd D:\WXCode\ShiHuaMusic
rem   python C:\Users\TDCQCX\.codex\bin\bg.py read shihua-checks --tail 80
rem
rem Exit codes are printed at the end as SELFTEST=/VERIFY=/BUILD=/AUDIT=.
rem   SELFTEST or VERIFY or BUILD nonzero -> must fix.
rem   AUDIT=1 -> protected file or known risk pattern hit; confirm each item,
rem              it is not necessarily an error.
rem
rem NOTE: keep this file ASCII-only. cmd reads .bat in the OEM
rem codepage, so UTF-8 Chinese here would be parsed as garbage.
rem ============================================================
setlocal
set "PY=D:\python\python.exe"
cd /d D:\WXCode\ShiHuaMusic

set "SELFTEST_EXIT=1"
set "VERIFY_EXIT=1"
set "BUILD_EXIT=skipped"
set "AUDIT_EXIT=skipped"

echo ############################################################
echo # 1/4 verifier self-test (proves the checks can actually fail)
echo ############################################################
"%PY%" tools\selftest.py
set "SELFTEST_EXIT=%ERRORLEVEL%"
echo SELFTEST_EXIT=%SELFTEST_EXIT%
if not "%SELFTEST_EXIT%"=="0" goto summary

echo.
echo ############################################################
echo # 2/4 static baseline checks
echo ############################################################
"%PY%" tools\verify.py --json
set "VERIFY_EXIT=%ERRORLEVEL%"
echo VERIFY_EXIT=%VERIFY_EXIT%
if not "%VERIFY_EXIT%"=="0" goto summary

echo.
echo ############################################################
echo # 3/4 assembleHap
echo ############################################################
set "DEVECO_SDK_HOME=D:\HUAWEICode\DevEco Studio\sdk"
set "NODE_HOME=D:\HUAWEICode\DevEco Studio\tools\node"
set "PATH=%NODE_HOME%;%PATH%"
call "D:\HUAWEICode\DevEco Studio\tools\hvigor\bin\hvigorw.bat" --mode module -p product=default assembleHap --no-daemon
set "BUILD_EXIT=%ERRORLEVEL%"
echo HVIGOR_EXIT=%BUILD_EXIT%
if not "%BUILD_EXIT%"=="0" goto summary

echo.
echo ############################################################
echo # 4/4 change audit
echo ############################################################
"%PY%" tools\audit.py --out
set "AUDIT_EXIT=%ERRORLEVEL%"
echo AUDIT_EXIT=%AUDIT_EXIT%

:summary
echo.
echo ############################################################
echo # SUMMARY  SELFTEST=%SELFTEST_EXIT%  VERIFY=%VERIFY_EXIT%  BUILD=%BUILD_EXIT%  AUDIT=%AUDIT_EXIT%
echo ############################################################
endlocal
