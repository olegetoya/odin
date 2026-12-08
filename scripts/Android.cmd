@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run-android.ps1" %*
if errorlevel 1 pause
