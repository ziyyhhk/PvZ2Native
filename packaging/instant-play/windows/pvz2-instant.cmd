@echo off
rem pvz2-instant.cmd -- double-click entry point (runs the PowerShell launcher).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0pvz2-instant.ps1" %*
