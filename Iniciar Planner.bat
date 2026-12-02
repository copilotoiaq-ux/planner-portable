@echo off
title Planner - no cierres esta ventana
cd /d "%~dp0"

if not exist "%~dp0planner-servidor.ps1" (
  echo.
  echo   No encuentro planner-servidor.ps1 junto a este archivo:
  echo   %~dp0
  echo.
  echo   Descomprime la carpeta completa y abre este archivo desde ella.
  echo.
  pause
  exit /b 1
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0planner-servidor.ps1"

echo.
echo   ============================================
echo    El Planner se ha detenido.
echo   ============================================
echo.
echo   Si ves un error arriba, copialo para revisarlo.
echo   Si no ves nada, vuelve a abrir este archivo.
echo.
pause
