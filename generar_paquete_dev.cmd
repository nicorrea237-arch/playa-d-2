@echo off
rem Genera el paquete de desarrollo local: playa-d-descarga-dev-AAAAMMDD-HHMM.zip (en esta carpeta).
rem Contenido: carpeta app\ con el proyecto (sin .git, caches, logs, ZIPs ni docker-compose-prod.yml)
rem y como app\.env el .env.dev (solo credenciales del PostgreSQL local). Nunca credenciales de produccion.
setlocal
cd /d "%~dp0"

if not exist ".env.dev" (
  echo [ERROR] Falta .env.dev ^(el .env de desarrollo que va dentro del paquete^).
  goto error
)

for /f %%i in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmm"') do set STAMP=%%i
set STAGE=%TEMP%\playa-d-descarga-paquete-%STAMP%
set ZIP=%~dp0playa-d-descarga-dev-%STAMP%.zip

if exist "%STAGE%" rmdir /s /q "%STAGE%"
mkdir "%STAGE%\app" || goto error

echo Copiando el proyecto...
robocopy . "%STAGE%\app" /E /XD .git .claude .secretos node_modules dist /XF docker-compose-prod.yml generar_paquete_dev.cmd .env .env.dev *.zip *.log /NFL /NDL /NJH /NJS /NP >nul
if errorlevel 8 goto error

echo Copiando el .env de desarrollo...
copy /y ".env.dev" "%STAGE%\app\.env" >nul || goto error

echo Comprimiendo...
if exist "%ZIP%" del /q "%ZIP%"
powershell -NoProfile -Command "Compress-Archive -Path '%STAGE%\app' -DestinationPath '%ZIP%' -Force"
if errorlevel 1 goto error

echo Validando el contenido...
powershell -NoProfile -Command "Add-Type -AssemblyName System.IO.Compression.FileSystem; $z = [IO.Compression.ZipFile]::OpenRead('%ZIP%'); $n = @($z.Entries | ForEach-Object { $_.FullName -replace '\\','/' }); $z.Dispose(); $req = 'app/app/server/index.js','app/app/src/App.tsx','app/app/index.html','app/app/shared/plano-playa-d.js','app/app/public/img/plano-playa-d.svg','app/app/package.json','app/app/package-lock.json','app/docker-compose.yml','app/.env','app/levantar_entorno.cmd','app/Dockerfile','app/entrypoint.sh'; $faltan = @($req | Where-Object { $n -notcontains $_ }); $sobran = @($n | Where-Object { $_ -match '(^|/)(\.git|node_modules|dist|\.secretos)/|docker-compose-prod\.yml$|\.env\.dev$|\.zip$' }); if ($faltan.Count) { Write-Host ('Faltan en el ZIP: ' + ($faltan -join ', ')); exit 1 }; if ($sobran.Count) { Write-Host ('No deberian estar en el ZIP: ' + ($sobran -join ', ')); exit 1 }; Write-Host ('ZIP validado: ' + $n.Count + ' entradas')"
if errorlevel 1 goto error

rmdir /s /q "%STAGE%"
echo.
echo  Paquete generado: %ZIP%
echo  Probarlo segun la seccion 12.4 del SPEC (descomprimir en una carpeta nueva y doble click en levantar_entorno.cmd).
echo.
pause
exit /b 0

:error
echo.
echo  [ERROR] No se pudo generar el paquete.
if exist "%ZIP%" del /q "%ZIP%"
pause
exit /b 1
