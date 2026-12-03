@echo off
setlocal
cd /d "%~dp0"
rem Baja app y base SIN borrar los datos (el volumen pgdata se conserva).
docker compose down
if errorlevel 1 (
  echo [ERROR] No se pudo bajar el entorno. Esta corriendo Docker Desktop?
  pause
  exit /b 1
)
echo Entorno detenido. Los datos de la base se conservan (levantar_entorno.cmd para volver).
pause
endlocal
