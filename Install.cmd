@echo off
rem Leonida Patrol installer: finds VISE and copies the mod into its scripts folder.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0installer\install.ps1" %*
if /i not "%~1"=="-Yes" pause
