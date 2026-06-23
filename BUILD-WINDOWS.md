# Compilar el cliente en Windows (TibiaRL Global)

Guía paso a paso para compilar `otclient.exe` y empaquetarlo para distribución.
Una vez que tengas los prerequisitos, el script `scripts\build-windows.bat` hace
**compilar + empaquetar** en un solo paso.

> El cliente ya apunta a **`https://tibiarlglobal.lat/api/login`** (ver `init.lua`).
> No hay nada de conexión que cambiar: clonas, compilas y conecta solo.

---

## 0. La máquina

- Windows 10/11 **x64**.
- **≥ 4 vCPU, ≥ 8 GB RAM, ≥ 60 GB de disco libre** (Visual Studio + vcpkg + artefactos pesan mucho).
- La **primera** compilación tarda **30–90 min** (vcpkg compila todas las dependencias desde cero).
  Las siguientes son rápidas gracias al cache. Es normal, no la mates.

---

## 1. Prerequisitos (instalar una sola vez, en este orden)

1. **Git for Windows** — https://git-scm.com/download/win
2. **Visual Studio 2022 Community** — https://visualstudio.microsoft.com/
   - En el instalador, marca el workload **"Desktop development with C++"**.
   - Eso ya incluye **MSVC, CMake y Ninja** — NO instales CMake aparte.
3. **vcpkg** (en `C:\vcpkg`, sin espacios en la ruta):
   ```
   git clone https://github.com/microsoft/vcpkg C:\vcpkg
   C:\vcpkg\bootstrap-vcpkg.bat
   ```

---

## 2. Clonar el cliente

```
git clone https://github.com/mimus-assa/otclient C:\otclient
```

(No tiene submódulos; clone simple basta.)

---

## 3. ⭐ Bajar los assets (el paso que todos olvidan)

Los sprites **NO están en el repo** (~350 MB, gitignored). Sin ellos **compila pero no corre**.

1. Descarga el ZIP de assets:
   `https://downloads.ots.me/data/tibia-clients/windows/zip/Tibia15.11.c9d1cf.zip`
2. Extrae el ZIP.
3. Copia **el contenido** de `Tibia15.11.c9d1cf\assets\` dentro de:
   ```
   C:\otclient\data\things\1511\
   ```
   (Crea `1511\` si no existe. Los `.dat`/`.spr` y el catálogo deben quedar ahí directamente,
   no dentro de una subcarpeta `assets`.)

> Puedes bajar los assets en paralelo mientras vcpkg compila en el paso 4.

---

## 4. Compilar + empaquetar (script automático)

Abre **"x64 Native Tools Command Prompt for VS 2022"**
(Menú Inicio → busca ese nombre exacto; es distinta a PowerShell y CMD normales).

```
cd C:\otclient
scripts\build-windows.bat
```

El script hace todo:
- Verifica que `VCPKG_ROOT` esté seteado (lo setea a `C:\vcpkg` si no lo está).
- Limpia `vcpkg_installed\windows-release\` si existe (para evitar conflictos de versión).
- Corre `cmake --preset windows-release` (vcpkg instala las deps, ~30-90 min la primera vez).
- Compila `otclient.exe`.
- Empaqueta todo en `C:\otclient\dist\otclient-windows\`.
- Crea `C:\otclient\dist\otclient-windows.zip`.

Al terminar verás:
```
=== Build OK ===
ZIP listo: C:\otclient\dist\otclient-windows.zip
```

---

## 5. Probar antes de distribuir

Corre `C:\otclient\dist\otclient-windows\otclient.exe`.

Debe:
1. Abrir sin errores.
2. Mostrar la pantalla de login conectada a `tibiarlglobal.lat`.
3. Login con una cuenta real → lista de personajes → entrar al mundo.

Si funciona desde esa carpeta limpia (no desde `build\`), el paquete está listo.

---

## 6. Subir y enlazar

1. Sube `otclient-windows.zip` al VPS:
   ```
   scp C:\otclient\dist\otclient-windows.zip root@209.74.80.38:/var/www/downloads/otclient-windows.zip
   ```
2. Actualiza `web/src/routes/(app)/download/+page.svelte` — cambia la fila de Windows de
   "Coming soon" al link de descarga real.

---

## Trampas conocidas y sus fixes

| Síntoma | Causa / solución |
|---|---|
| `cmake` o `ninja` no encontrado | Abriste CMD/PowerShell normal. Usa **"x64 Native Tools Command Prompt for VS 2022"**. |
| Error protobuf `VERSION ""` en cmake | Hay cache viejo. El script borra `vcpkg_installed\windows-release\` automáticamente. Si corres cmake a mano, bórrala primero. |
| `vcpkg-cmake-wrapper.cmake:3 Could not find a configuration...` | Mismo que arriba: version mismatch del baseline vs overlay. El fix está en `CMakePresets.json` (`VCPKG_OVERLAY_PORTS`). Asegúrate de haber hecho `git pull` antes de compilar. |
| Compilación eterna la 1ª vez | Normal — vcpkg descarga y compila ~30 deps. No la canceles. |
| El exe abre pero sprites vacíos / todo `?` | Faltan los assets en `data\things\1511\` (paso 3). |
| "Falta una DLL" al ejecutar | Copia las `.dll` de `build\windows-release\bin\` junto al exe. El script ya las copia. |
| SmartScreen "Windows protegió tu PC" | El exe no está firmado. "Más información → Ejecutar de todas formas". |
| vcpkg falla con rutas raras | Rutas con espacios. Mantén `C:\otclient` y `C:\vcpkg` sin espacios. |

---

## Re-compilar después de cambios

Si solo cambiaste `init.lua` u otros archivos Lua/datos (no C++):
- No recompiles. Copia el archivo al ZIP directamente — `init.lua` se lee en runtime.

Si cambiaste código C++:
```
cd C:\otclient
scripts\build-windows.bat
```
El script detecta el cache de vcpkg y salta la instalación de deps (~2-5 min en lugar de 90).
