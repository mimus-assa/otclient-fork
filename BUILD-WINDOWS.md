# Compilar el cliente en Windows (TibiaRL Global)

Guía paso a paso para compilar `otclient.exe` en una máquina/VM Windows y empaquetarlo
para distribución. Pensada para que sea **smooth** — sigue el orden tal cual.

> El cliente ya apunta a **`https://tibiarlglobal.lat/api/login`** (ver `init.lua`).
> No hay que cambiar nada de la conexión: clonas, compilas y conecta solo.

---

## 0. La VM (para no sufrir)

- Windows 10/11 **x64**.
- **≥ 4 vCPU, ≥ 8 GB RAM, ≥ 60 GB de disco libre** (Visual Studio + vcpkg + artefactos pesan mucho).
- La **primera** compilación tarda **30–90 min** (vcpkg compila todas las dependencias desde cero).
  Las siguientes son rápidas. Es normal, no la mates.

---

## 1. Prerequisitos (instalar en este orden)

1. **Git for Windows** — https://git-scm.com/download/win
2. **Visual Studio 2022 Community** — https://visualstudio.microsoft.com/
   - En el instalador, marca el workload **"Desktop development with C++"**.
   - Eso ya incluye **MSVC, CMake y Ninja** — NO necesitas instalar CMake aparte.
3. **vcpkg** (en una ruta **sin espacios**):
   ```powershell
   git clone https://github.com/microsoft/vcpkg C:\vcpkg
   C:\vcpkg\bootstrap-vcpkg.bat
   ```

---

## 2. Clonar el cliente

```powershell
git clone https://github.com/mimus-assa/otclient C:\otclient
cd C:\otclient
```
(No tiene submódulos; el clone simple basta.)

---

## 3. ⭐ Bajar los assets (el paso que TODOS olvidan)

Los sprites **NO están en el repo** (son ~350 MB, gitignored). Sin ellos **compila pero no corre**.

1. Descarga: `https://downloads.ots.me/data/tibia-clients/windows/zip/Tibia15.11.c9d1cf.zip`
2. Extrae el zip.
3. Copia **el contenido** de la carpeta `Tibia15.11.c9d1cf\assets\` dentro de:
   ```
   C:\otclient\data\things\1511\
   ```
   (Crea `1511` si no existe. Deben quedar ahí los `.dat`/`.spr`/catálogo, no una subcarpeta `assets`.)

> Los assets son solo para **correr/empaquetar**, no para compilar. Puedes bajarlos en
> paralelo mientras compila el paso 4.

---

## 4. Compilar

Abre **"x64 Native Tools Command Prompt for VS 2022"** (Menú Inicio → busca ese nombre).
Es importante usar esa terminal para que CMake encuentre el compilador.

```powershell
set VCPKG_ROOT=C:\vcpkg
cd C:\otclient
cmake --preset windows-release -DTOGGLE_BIN_FOLDER=ON -DOPTIONS_ENABLE_IPO=OFF -DOTCLIENT_BUILD_TESTS=OFF
cmake --build --preset windows-release --target otclient
```

- Si `cmake --preset` falla por nombre, verifica con `cmake --list-presets`.
- El binario queda en: `C:\otclient\build\windows-release\bin\otclient.exe`

---

## 5. Probar en la VM (antes de empaquetar)

Corre `otclient.exe`. Debe:
1. Abrir y conectar a `tibiarlglobal.lat`.
2. Mostrar la pantalla de login.
3. Entrar con una cuenta real → ver lista de personajes → entrar al mundo.

Si conecta y loguea, el build sirve.

---

## 6. Empaquetar

Crea una carpeta limpia (ej. `C:\dist\otclient-windows\`) y copia:

- `otclient.exe`
- la carpeta **`data\`** completa (incluye `things\1511\` con los assets)
- `init.lua`
- las carpetas `mods\` y `layouts\` (si existen)
- **todos los `.dll`** que estén junto al `otclient.exe` en `build\windows-release\bin\`
  (el preset usa triplet dinámico → el exe necesita esas DLLs al lado).

Comprime esa carpeta a **`otclient-windows.zip`**.

> **Verifica que esté completo:** corre el `otclient.exe` desde esa carpeta limpia (no desde
> la de build). Si abre y conecta, el paquete está completo. Si se queja de una DLL faltante,
> cópiala desde `build\windows-release\bin\`.

---

## 7. Subir y enlazar

1. Sube `otclient-windows.zip` como **GitHub Release** en `mimus-assa/otclient`
   (binarios pesados → Releases, no el repo).
2. Enlázalo desde la página de descargas de la web (`/download`), junto al de Linux.

---

## Trampas comunes

| Síntoma | Causa / arreglo |
|---|---|
| "CMake no encuentra compilador" | Abriste una terminal normal. Usa **"x64 Native Tools Command Prompt for VS 2022"**. |
| Compilación eterna la 1ª vez | Normal — vcpkg compila las deps. No la canceles. |
| El exe abre pero todo se ve `?` / sin sprites | Faltan los assets del paso 3 en `data\things\1511\`. |
| "Falta una DLL" al ejecutar | Copia las `.dll` de `build\windows-release\bin\` junto al exe. |
| SmartScreen "Windows protegió tu PC" | El exe no está firmado. "Más información → Ejecutar de todas formas". Firma de código = pendiente futuro. |
| vcpkg falla raro | Asegúrate de rutas **sin espacios** (`C:\otclient`, `C:\vcpkg`). |
