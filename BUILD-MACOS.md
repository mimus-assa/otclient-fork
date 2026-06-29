# Build del cliente — macOS (Apple Silicon)

Guía para compilar OTClient en macOS arm64 (Apple Silicon). Verificado en macOS 15.7
con Apple Clang 17 y un Mac M4 (2026-06-28).

> El fork ya trae el preset `macos-release` (en `CMakePresets.json`, triplet `arm64-osx`).
> No hay que inventar configuración.

## Prerrequisitos

```bash
# Herramientas de build (Homebrew)
brew install cmake ninja pkg-config autoconf automake libtool nasm sccache
```

- **cmake ≥ 3.24**, **ninja**, Apple Clang (viene con Xcode Command Line Tools: `xcode-select --install`).
- `sccache` lo usa el preset (`OPTIONS_ENABLE_SCCACHE=ON`).
- `autoconf/automake/libtool/nasm/pkg-config` los necesitan algunos ports de vcpkg al compilarse.

### vcpkg (¡clon COMPLETO, no shallow!)

```bash
git clone https://github.com/microsoft/vcpkg.git ~/vcpkg
~/vcpkg/bootstrap-vcpkg.sh -disableMetrics
export VCPKG_ROOT=~/vcpkg
```

> ⚠️ **No clones con `--depth 1`.** El proyecto fija un `builtin-baseline` y un clon
> shallow falla con `failed to git show versions/baseline.json`. Si ya clonaste shallow:
> `git -C ~/vcpkg fetch --unshallow`.

## Compilar

```bash
cd client
export VCPKG_ROOT=~/vcpkg
cmake --preset macos-release
cmake --build --preset macos-release --target otclient
```

- El **primer** `cmake --preset` compila ~44 dependencias desde fuente para `arm64-osx`
  (30-60 min, una sola vez; quedan cacheadas). Los builds siguientes son rápidos (sccache).
- Salida: **`OTClient.app`** (app bundle) en la raíz de `client/`.

## Correr

```bash
cd client
./OTClient.app/Contents/MacOS/OTClient
```

Lee `init.lua`, `modules/` y `data/` relativos al directorio de trabajo (corre desde `client/`).
Apunta al login de SlenderAAC en producción (ver `init.lua`).

> Warnings inofensivos al arrancar: `assets.json.sha256 not found` (solo un check de hash)
> y `catalog-sound.json not found` (faltan assets de sonido → sin audio; no afecta el juego).
> El warning de `ld: ignoring duplicate libraries` al linkear también es inofensivo.

## Nota de compatibilidad (fix ya aplicado en el fork)

`src/protobuf/CMakeLists.txt` guardaba la generación de los headers de protobuf bajo
`if(PROTOBUF_FOUND)` (mayúsculas). protobuf moderno en CONFIG-mode (6.x, el de vcpkg) setea
`protobuf_FOUND` (minúsculas), así que en macOS ese bloque se saltaba → no se generaban
`appearances.pb.h`/`sounds.pb.h`/`staticdata.pb.h` y el build fallaba con *"file not found"*.
Se cambió el guard a `if(protobuf_FOUND OR PROTOBUF_FOUND OR Protobuf_FOUND)` — es aditivo,
no afecta los builds de Linux/Windows (donde la condición vieja ya era verdadera).
