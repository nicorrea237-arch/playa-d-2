@echo off
setlocal EnableDelayedExpansion
title Playa D - Contenedores - entorno de desarrollo
cd /d "%~dp0"

rem Puerto de la app (PLAYA_D_PUBLIC_PORT del .env, por defecto 8797)
set "PORT=8797"
if exist ".env" (
  for /f "usebackq tokens=1,* delims==" %%a in (".env") do (
    if /i "%%a"=="PLAYA_D_PUBLIC_PORT" if not "%%b"=="" set "PORT=%%b"
  )
)
set "URL=http://localhost:%PORT%"

echo.
echo === Playa D - Contenedores - entorno de desarrollo local ===
echo.

rem 1. Docker Desktop instalado y corriendo
where docker >nul 2>&1
if errorlevel 1 (
  echo [ERROR] No se encontro Docker. Instala Docker Desktop desde https://www.docker.com/products/docker-desktop/
  echo         y volve a ejecutar este archivo.
  goto :fin_error
)
docker info >nul 2>&1
if errorlevel 1 (
  echo [ERROR] Docker Desktop no esta corriendo.
  echo         Abrilo desde el menu Inicio, espera a que diga "Engine running" y volve a ejecutar este archivo.
  goto :fin_error
)

rem 2. Construir y levantar app + base
echo Construyendo y levantando app y base de datos (la primera vez tarda unos minutos)...
docker compose up --build -d
if errorlevel 1 (
  echo.
  echo [ERROR] Fallo "docker compose up".
  goto :logs
)

rem 3. Esperar a que la app responda (hasta ~3 minutos)
echo.
echo Esperando a que la app responda en %URL% ...
set /a INTENTOS=0
:esperar
set /a INTENTOS+=1
curl.exe -fsS -o nul "%URL%/healthz" >nul 2>&1
if not errorlevel 1 goto :lista
if !INTENTOS! geq 90 (
  echo.
  echo [ERROR] La app no respondio en %URL%.
  goto :logs
)
rem ping en vez de timeout: timeout falla si la entrada estandar esta redirigida.
ping -n 3 127.0.0.1 >nul
goto :esperar

:lista
rem 4. Abrir el navegador
echo.
echo Listo: %URL%
echo   - Usuario inicial: dev@laemilia.com.ar (admin). Para cambiarlo, usar el selector "Ver como" (arriba).
echo   - Logs:            docker compose logs -f
echo   - Bajar entorno:   bajar_entorno.cmd
start "" "%URL%/"
endlocal
exit /b 0

:logs
rem 5. Mostrar logs para poder leer el error
echo.
echo ===== docker compose logs =====
docker compose logs --tail 150
:fin_error
echo.
pause
endlocal
exit /b 1
