# Build del cliente — Linux (Ubuntu 22.04)

Guía para compilar `otclient` en Linux (protocolo 15.25). Verificado en `vm-linux` (Azure,
Ubuntu 22.04) — build limpio de referencia en la granja Azure Fase 4 (2026-08-07).

> El fork ya trae el preset `linux-release` (en `CMakePresets.json`, triplet `x64-linux`). El
> flujo recomendado para releases es `scripts/release-client.sh` (en el repo `otserv`), que
> compila + empaqueta + sube en un solo paso — esta guía es para compilar a mano.

## Prerrequisitos

```bash
sudo apt update
sudo apt install -y ninja-build git curl unzip cmake
# GCC 13 / G++ 13: Ubuntu 22.04 no lo trae de fábrica, se instala vía PPA
sudo add-apt-repository ppa:ubuntu-toolchain-r/test
sudo apt-get update
sudo apt-get install -y gcc-13 g++-13
```

- **cmake ≥ 3.24**, **ninja**, **gcc-13/g++-13** (el proyecto usa C++20; el gcc por defecto de
  22.04 es más viejo).
- vcpkg (¡clon COMPLETO, no shallow — el mismo motivo que en macOS: `builtin-baseline` falla
  con un clon `--depth 1`):
  ```bash
  git clone https://github.com/microsoft/vcpkg.git ~/vcpkg
  ~/vcpkg/bootstrap-vcpkg.sh -disableMetrics
  export VCPKG_ROOT=~/vcpkg
  ```

## Compilar

```bash
cd client
export VCPKG_ROOT=~/vcpkg CC=gcc-13 CXX=g++-13
cmake --preset linux-release -DTOGGLE_BIN_FOLDER=ON -DOPTIONS_ENABLE_IPO=OFF \
  -DOTCLIENT_BUILD_TESTS=OFF -DBUILD_STATIC_LIBRARY=ON
cmake --build --preset linux-release --target otclient
# Binario: client/build/linux-release/bin/otclient
```

- El **primer** `cmake --preset` compila las dependencias desde fuente para `x64-linux`
  (~10-90 min según la máquina; solo una vez, con ccache). Los builds siguientes son
  incrementales (~1-2 min si solo cambió código C++ ya tocado antes).

## El enlace estático (#103 — NO quitarlo)

El preset `linux-release` fija `CMAKE_EXE_LINKER_FLAGS="-static-libstdc++ -static-libgcc"`.
Sin esto, el binario queda enlazado contra los símbolos `GLIBCXX_3.4.31`/`3.4.32` que trae el
`libstdc++6` del PPA `ubuntu-toolchain-r/test` (el mismo PPA que instala GCC 13 arriba) — y un
Ubuntu 22.04 de fábrica solo llega a `GLIBCXX_3.4.30`. Sin el enlace estático, el ZIP publicado
no arranca en la máquina de ningún jugador de Linux que no tenga ese PPA instalado (bug #103,
cerrado 2026-08-07/08). Verificación rápida tras compilar:

```bash
ldd build/linux-release/bin/otclient | grep libstdc++   # debe no imprimir nada
objdump -T build/linux-release/bin/otclient | grep -o 'GLIBCXX_[0-9.]*' | sort -uV | tail -1
# debe ser 3.4.30 o vacío — nunca 3.4.31/3.4.32
```

## Probar

```bash
cd client
./build/linux-release/bin/otclient
```

Necesita los assets de `data/things/1525/` (no están en el repo — ver
`scripts/fetch-client-assets-1525.sh` en `otserv`) para no salir todo con `?`.

## Empaquetar y publicar

Usa `scripts/package-client.sh linux` y `scripts/release-client.sh` desde el repo `otserv` — ver
[`docs/release-client.md`](../docs/release-client.md). No hay un paso manual de empaquetado
documentado aparte porque el script ya lo cubre y evita que alguien reconstruya el ZIP a mano sin
los flags de arriba.

## Trampas conocidas

| Síntoma | Causa / arreglo |
|---|---|
| `version 'GLIBCXX_3.4.32' not found` al arrancar en otra máquina | Faltó el enlace estático del preset, o se compiló pasando `-DCMAKE_EXE_LINKER_FLAGS` vacío a mano por encima del preset. Ver sección "#103" arriba. |
| Error de compilador C++20 / `-fconcepts` etc. | Usa `gcc-13`/`g++-13` explícitamente (`CC`/`CXX`), no el gcc por defecto de 22.04. |
| CMake no encuentra vcpkg | `export VCPKG_ROOT=~/vcpkg` antes de `cmake --preset`. |
| Todo se ve `?` / sin sprites | Faltan los assets de `data/things/1525/` (gitignored; bajarlos con el script del repo `otserv`). |
