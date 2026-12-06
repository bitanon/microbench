@echo off
REM One-time setup: the global packages scripts\coverage.bat needs.

call dart pub global activate coverage
call dart pub global activate cobertura
call dart pub global activate junitreport
