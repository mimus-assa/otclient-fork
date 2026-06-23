@echo off
setlocal enabledelayedexpansion

:: ============================================================
:: build-windows.bat  —  Compila y empaqueta otclient.exe
:: Correr desde: x64 Native Tools Command Prompt for VS 2022
:: ============================================================

set "ROOT=%~dp0.."
cd /d "%ROOT%"

echo.
echo ============================================================
echo  TibiaRL Global — Windows Client Build
echo ============================================================
echo.

:: --- Verificar que estamos en el directorio correcto
if not exist "CMakePresets.json" (
    echo [ERROR] No se encontro CMakePresets.json
    echo         Corre este script desde C:\otclient\scripts\ o como:
    echo         cd C:\otclient ^& scripts\build-windows.bat
    exit /b 1
)

:: --- Verificar que cmake esta disponible (requiere x64 Native Tools)
cmake --version >nul 2>&1
if errorlevel 1 (
    echo [ERROR] cmake no encontrado.
    echo         Abre "x64 Native Tools Command Prompt for VS 2022" e intenta de nuevo.
    exit /b 1
)

:: --- VCPKG_ROOT
if "%VCPKG_ROOT%"=="" (
    if exist "C:\vcpkg\vcpkg.exe" (
        set "VCPKG_ROOT=C:\vcpkg"
        echo [INFO] VCPKG_ROOT no estaba seteado. Usando C:\vcpkg
    ) else (
        echo [ERROR] No se encontro vcpkg en C:\vcpkg y VCPKG_ROOT no esta seteado.
        echo         Instala vcpkg con:
        echo           git clone https://github.com/microsoft/vcpkg C:\vcpkg
        echo           C:\vcpkg\bootstrap-vcpkg.bat
        exit /b 1
    )
)
echo [OK] VCPKG_ROOT = %VCPKG_ROOT%

:: --- Limpiar vcpkg_installed para evitar conflictos de version de protobuf
if exist "vcpkg_installed\windows-release" (
    echo [INFO] Borrando vcpkg_installed\windows-release para evitar cache viejo...
    rmdir /s /q "vcpkg_installed\windows-release"
    echo [OK] Cache limpiado.
)

:: --- CMake configure (vcpkg instala deps aqui — tarda 30-90 min la primera vez)
echo.
echo [PASO 1/3] Configurando CMake y descargando dependencias...
echo           (La primera vez tarda 30-90 min — no canceles)
echo.

cmake --preset windows-release ^
    -DTOGGLE_BIN_FOLDER=ON ^
    -DOPTIONS_ENABLE_IPO=OFF ^
    -DOTCLIENT_BUILD_TESTS=OFF

if errorlevel 1 (
    echo.
    echo [ERROR] cmake configure fallo. Revisa los errores arriba.
    exit /b 1
)

:: --- Compilar
echo.
echo [PASO 2/3] Compilando otclient.exe...
echo.

cmake --build --preset windows-release --target otclient

if errorlevel 1 (
    echo.
    echo [ERROR] Compilacion fallida. Revisa los errores arriba.
    exit /b 1
)

set "EXE=build\windows-release\bin\otclient.exe"
if not exist "%EXE%" (
    echo [ERROR] No se encontro el binario en %EXE%
    exit /b 1
)
echo [OK] Binario: %EXE%

:: --- Empaquetar
echo.
echo [PASO 3/3] Empaquetando...
echo.

set "DIST=%ROOT%\dist\otclient-windows"

:: Limpiar dist anterior
if exist "%DIST%" rmdir /s /q "%DIST%"
mkdir "%DIST%"

:: Binario
copy /y "%EXE%" "%DIST%\otclient.exe" >nul

:: DLLs (triplet estatico, normalmente no hay DLLs, pero por si acaso)
for %%f in ("build\windows-release\bin\*.dll") do (
    copy /y "%%f" "%DIST%\" >nul
)

:: data/ (incluye things/1511/ con los assets)
if exist "data" (
    xcopy /e /i /q /y "data" "%DIST%\data\" >nul
    echo [OK] data\ copiado
) else (
    echo [WARN] No se encontro data\ — el cliente correra sin assets
)

:: modules/ (REQUERIDO — sin esto el cliente aborta al iniciar)
if exist "modules" (
    xcopy /e /i /q /y "modules" "%DIST%\modules\" >nul
    echo [OK] modules\ copiado
) else (
    echo [ERROR] No se encontro modules\ — el cliente no funcionara
    exit /b 1
)

:: mods/
if exist "mods" (
    xcopy /e /i /q /y "mods" "%DIST%\mods\" >nul
    echo [OK] mods\ copiado
)

:: Archivos raiz requeridos
for %%f in (init.lua config.ini cacert.pem otclientrc.lua) do (
    if exist "%%f" (
        copy /y "%%f" "%DIST%\%%f" >nul
        echo [OK] %%f copiado
    ) else (
        echo [WARN] %%f no encontrado — puede que no sea necesario en Windows
    )
)

:: Crear ZIP usando PowerShell
echo.
echo Creando ZIP...
set "ZIPFILE=%ROOT%\dist\otclient-windows.zip"
if exist "%ZIPFILE%" del /q "%ZIPFILE%"

powershell -NoProfile -Command ^
    "Compress-Archive -Path '%DIST%\*' -DestinationPath '%ZIPFILE%' -Force"

if errorlevel 1 (
    echo [ERROR] No se pudo crear el ZIP con PowerShell.
    echo         El directorio listo esta en: %DIST%
    echo         Comprimelo manualmente.
) else (
    echo [OK] ZIP creado: %ZIPFILE%
)

:: --- Resumen final
echo.
echo ============================================================
echo  === Build OK ===
echo  EXE listo : %DIST%\otclient.exe
if exist "%ZIPFILE%" echo  ZIP listo : %ZIPFILE%
echo.
echo  Probar: corre %DIST%\otclient.exe
echo  Subir al VPS:
echo    scp dist\otclient-windows.zip root@209.74.80.38:/var/www/downloads/
echo ============================================================
echo.

endlocal
