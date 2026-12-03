@echo off
setlocal
cd /d "%~dp0"
echo ATENCION: esto BORRA la base de datos local (contenedores, movimientos, usuarios) y la deja como recien instalada.
echo Cerra esta ventana para cancelar, o
pause
docker compose down -v
if errorlevel 1 (
  echo [ERROR] No se pudo bajar el entorno. Esta corriendo Docker Desktop?
  pause
  exit /b 1
)
echo Base borrada. Al ejecutar levantar_entorno.cmd se vuelve a crear con los datos de prueba.
pause
endlocal
