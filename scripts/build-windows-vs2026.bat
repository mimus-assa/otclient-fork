@echo off
setlocal enabledelayedexpansion

set "ROOT=%~dp0.."
cd /d "%ROOT%"

echo.
echo ============================================================
echo  TibiaRL Global - Windows Client Build (VS 2026 Insiders)
echo ============================================================
echo.

if not exist "CMakePresets.json" (
    echo [ERROR] No se encontro CMakePresets.json. Corre desde C:\otclient.
    exit /b 1
)

:: --- Entorno x64 de VS 2026 Insiders
set "VCVARS=C:\Program Files\Microsoft Visual Studio\18\Insiders\VC\Auxiliary\Build\vcvars64.bat"
if not exist "%VCVARS%" (
    echo [ERROR] No se encontro vcvars64.bat en: %VCVARS%
    exit /b 1
)
echo [OK] Configurando entorno x64 de VS 2026 Insiders...
call "%VCVARS%"

:: --- Verificar cl.exe es x64
cl 2>&1 | findstr /i "x64" >nul
if errorlevel 1 (
    echo [WARN] cl.exe puede no ser x64 - continuando de todas formas
) else (
    echo [OK] Compilador x64 confirmado
)

:: --- VCPKG_ROOT (forzar C:\vcpkg, vcvars64 lo sobreescribe con el vcpkg interno de VS)
set "VCPKG_ROOT=C:\vcpkg"
if not exist "%VCPKG_ROOT%\vcpkg.exe" (
    echo [ERROR] vcpkg no encontrado en %VCPKG_ROOT%
    exit /b 1
)
echo [OK] VCPKG_ROOT = %VCPKG_ROOT%

:: --- CMake configure
echo.
echo [PASO 1/2] Configurando CMake (vcpkg ya instalado, deberia ser rapido)...
echo.

cmake --preset windows-release ^
    -DTOGGLE_BIN_FOLDER=ON ^
    -DOPTIONS_ENABLE_IPO=OFF ^
    -DOTCLIENT_BUILD_TESTS=OFF ^
    -DOPTIONS_ENABLE_SCCACHE=OFF

if errorlevel 1 (
    echo.
    echo [ERROR] cmake configure fallo. Revisa los errores arriba.
    exit /b 1
)

:: --- Compilar
echo.
echo [PASO 2/2] Compilando otclient.exe (puede tardar 10-30 min)...
echo.

cmake --build --preset windows-release --target otclient

if errorlevel 1 (
    echo.
    echo [ERROR] Compilacion fallida.
    exit /b 1
)

set "EXE=build\windows-release\bin\otclient.exe"
if not exist "%EXE%" (
    echo [ERROR] No se encontro el binario en %EXE%
    exit /b 1
)

echo.
echo [OK] Binario listo: %EXE%
echo.
echo ============================================================
echo  === Build OK ===
echo  Siguiente paso: scripts\build-windows.bat para empaquetar
echo ============================================================
echo.
endlocal
