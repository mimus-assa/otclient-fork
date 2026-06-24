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
2. **Visual Studio 2022 Community** (o 2026 Insiders) — https://visualstudio.microsoft.com/
   - En el instalador, marca el workload **"Desktop development with C++"**.
   - Eso ya incluye **MSVC, CMake y Ninja** — NO instales CMake aparte.
   - VS 2026 Insiders también funciona (ver trampa abajo sobre `VCPKG_ROOT`).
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

## 3. ⭐ Assets de sprites

Los sprites **NO están en el repo** (gitignored). Hay dos opciones:

**Opción A — Descarga automática al primer inicio (recomendado)**

El cliente descarga los assets automáticamente desde `dudantas/tibia-client` al arrancar
por primera vez. Déjalo completar — puede tardar varios minutos según tu conexión.
No canceles la descarga a mitad; si algo falla, borra `data\things\1511\*` y reabre.

**Opción B — Descarga manual**

1. Descarga el ZIP de assets:
   `https://downloads.ots.me/data/tibia-clients/windows/zip/Tibia15.11.c9d1cf.zip`
2. Extrae el ZIP.
3. Copia **el contenido** de `Tibia15.11.c9d1cf\assets\` dentro de:
   ```
   C:\otclient\data\things\1511\
   ```
   (Crea `1511\` si no existe. Los `.dat`/`.spr` y el catálogo deben quedar ahí directamente.)

> Puedes hacer esto en paralelo mientras vcpkg compila en el paso 4.

---

## 4. Compilar + empaquetar (script automático)

### VS 2022: "x64 Native Tools Command Prompt"

Abre **"x64 Native Tools Command Prompt for VS 2022"**
(Menú Inicio → busca ese nombre exacto; es distinta a PowerShell y CMD normales).

```
cd C:\otclient
scripts\build-windows.bat
```

### VS 2026 Insiders: script dedicado

Con VS 2026 Insiders, `vcvars64.bat` sobreescribe `VCPKG_ROOT` con el vcpkg interno de VS.
Usa el script dedicado que lo corrige:

```
cd C:\otclient
scripts\build-windows-vs2026.bat
```

El script hace todo:
- Llama `vcvars64.bat` de VS 2026 para configurar el entorno x64.
- Fuerza `VCPKG_ROOT=C:\vcpkg` (evita que VS lo sobreescriba).
- Corre `cmake --preset windows-release` (vcpkg instala las deps, ~30-90 min la primera vez).
- Compila `otclient.exe`.

Al terminar el exe estará en `C:\otclient\build\windows-release\bin\otclient.exe`.

**Empaquetar a mano** (el script `build-windows.bat` de VS 2022 hace esto automático):

```powershell
# Crea la carpeta dist
New-Item -ItemType Directory -Force C:\otclient\dist\otclient-windows
# Copia exe y archivos runtime
Copy-Item C:\otclient\build\windows-release\bin\otclient.exe C:\otclient\dist\otclient-windows\
Copy-Item C:\otclient\init.lua          C:\otclient\dist\otclient-windows\
Copy-Item C:\otclient\otclientrc.lua    C:\otclient\dist\otclient-windows\
Copy-Item C:\otclient\config.ini        C:\otclient\dist\otclient-windows\
Copy-Item C:\otclient\cacert.pem        C:\otclient\dist\otclient-windows\
Copy-Item C:\otclient\data    -Recurse -Destination C:\otclient\dist\otclient-windows\data    -Force
Copy-Item C:\otclient\modules -Recurse -Destination C:\otclient\dist\otclient-windows\modules -Force
Copy-Item C:\otclient\mods    -Recurse -Destination C:\otclient\dist\otclient-windows\mods    -Force
# Comprime
Compress-Archive -Path C:\otclient\dist\otclient-windows\* -DestinationPath C:\otclient\dist\otclient-windows.zip -Force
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
2. ✅ `web/src/routes/(app)/download/+page.svelte` — fila de Windows actualizada con link real
   (rama `feat/windows-download` del fork `mimus-assa/slenderaac`, pin actualizado en `otserv` main).
3. En el VPS, redesplegar la web para que tome el cambio:
   ```bash
   cd /root/otserv
   git pull origin main
   git -C web fetch origin
   git -C web checkout feat/windows-download
   docker compose up -d --build web
   ```

---

## Trampas conocidas y sus fixes

| Síntoma | Causa / solución |
|---|---|
| **`otclient.exe` cierra instantáneo al abrir, sin ventana ni mensaje (código `0xC0000374`)** | **Bug de inicialización estática con `/MT` + VS 2026.** `BS::thread_pool` se creaba como global estático antes de que el CRT de Windows inicializara su heap. **Fix aplicado en este repo** (`asyncdispatcher.cpp` + `main.cpp`): asegúrate de estar en la rama `main` actualizada. |
| `cmake` o `ninja` no encontrado | Abriste CMD/PowerShell normal. Usa **"x64 Native Tools Command Prompt for VS 2022"** o el script `build-windows-vs2026.bat` para VS 2026. |
| **VS 2026: vcpkg reinstala todo al cambiar la caché** | `vcvars64.bat` de VS 2026 sobreescribe `VCPKG_ROOT` con su vcpkg interno. Usa `scripts\build-windows-vs2026.bat` — fuerza `VCPKG_ROOT=C:\vcpkg` después de llamar `vcvars64.bat`. |
| Error protobuf `VERSION ""` en cmake | Hay cache viejo. El script borra `vcpkg_installed\windows-release\` automáticamente. Si corres cmake a mano, bórrala primero. |
| `vcpkg-cmake-wrapper.cmake:3 Could not find a configuration...` | Mismo que arriba: version mismatch del baseline vs overlay. El fix está en `CMakePresets.json` (`VCPKG_OVERLAY_PORTS`). Asegúrate de haber hecho `git pull` antes de compilar. |
| Compilación eterna la 1ª vez | Normal — vcpkg descarga y compila ~30 deps. No la canceles. |
| El exe abre pero sprites vacíos / todo `?` | Faltan los assets. La descarga automática los descargará al primer inicio. Si se cortó a mitad, borra `data\things\1511\*` y reabre el cliente. |
| "Falta una DLL" al ejecutar | Copia las `.dll` de `build\windows-release\bin\` junto al exe. El script ya las copia. |
| SmartScreen "Windows protegió tu PC" | El exe no está firmado. "Más información → Ejecutar de todas formas". |
| **Rendering glitcheado / pantalla negra en VirtualBox** | Mesa SVGA3D (driver virtual de VirtualBox) reporta `GL_MAX_RENDERBUFFER_SIZE = 8192` pero no puede crear un FBO de ese tamaño por VRAM insuficiente. **En hardware real (GPU integrada o dedicada) funciona correctamente.** Si debes usar VirtualBox: Configuración → Pantalla → Memoria de Video mínimo 128 MB + habilitar Aceleración 3D + controlador VMSVGA + instalar Guest Additions. |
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
