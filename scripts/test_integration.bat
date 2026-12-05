@echo off
rem Runs the public-API integration test on the VM, and on the web through
rem node when node is installed: dart2js output expects the browser's `self`,
rem so the web run prepends a one-line shim that node does not have.
setlocal
cd /d "%~dp0.."

pushd test_integration
call dart pub get || goto :fail
echo == VM ==
call dart run main.dart || (popd & goto :fail)
popd

where node >nul 2>&1
if errorlevel 1 (
  echo == Web: SKIPPED ^(node is not installed^)
  exit /b 0
)
echo == Web ^(dart2js on node^)
if not exist test_integration\build\web mkdir test_integration\build\web
call dart compile js -O2 test_integration\main.dart -o test_integration\build\web\main.js || goto :fail
echo globalThis.self = globalThis;> test_integration\build\web\prelude.js
copy /b test_integration\build\web\prelude.js + test_integration\build\web\main.js test_integration\build\web\main.node.js >nul || goto :fail
call node test_integration\build\web\main.node.js || goto :fail
exit /b 0

:fail
exit /b 1
