# Compilar / re-distribuir el cliente Linux (TibiaRL Global)

Guía para (re)compilar `otclient` en Linux y **reemplazar el ZIP** que sirve el VPS en `/download`.

> **Por qué re-hacerlo:** el ZIP de Linux que está en producción se compiló cuando el cliente
> apuntaba a `http://`. El servidor ahora **fuerza HTTPS**, así que ese cliente viejo puede fallar
> el login. El `init.lua` del repo ya apunta a **`https://tibiarlglobal.lat/api/login`** — solo hay
> que recompilar con esa versión y re-subir.

---

## 0. Requisitos (Ubuntu 22.04)

```bash
sudo apt update
sudo apt install -y gcc-13 g++-13 ninja-build git curl unzip
# CMake 3.30+ (si el de apt es viejo, instalar de https://cmake.org o snap)
# vcpkg en ~/vcpkg:
git clone https://github.com/microsoft/vcpkg ~/vcpkg
~/vcpkg/bootstrap-vcpkg.sh
```

La **primera** compilación tarda bastante (vcpkg compila las deps). Las siguientes son rápidas (con ccache).

---

## 1. Conseguir el código CON el init.lua en https

El cambio a https vive en la rama **`chore/client-locale-en`** (commit `4c6ad81` o posterior).

**Si clonas de cero:**
```bash
git clone -b chore/client-locale-en https://github.com/mimus-assa/otclient ~/otclient
cd ~/otclient
```

**Si ya lo tienes clonado:**
```bash
cd ~/otclient
git fetch origin
git checkout chore/client-locale-en
git pull
```

**Verifica que apunta a https** (clave para que el login funcione):
```bash
grep -n 'tibiarlglobal.lat/api/login' init.lua
# Debe mostrar:  ["https://tibiarlglobal.lat/api/login"] = {  ... port = 443
```

---

## 2. Bajar los assets (~350 MB, no están en el repo)

Desde el orquestador (`otserv`) hay un script, o bájalos a mano al cliente:
```bash
# Opción A (desde el repo otserv): bash scripts/fetch-client-assets.sh
# Opción B (manual): bajar y extraer a ~/otclient/data/things/1511/
curl -L -o /tmp/t.zip "https://downloads.ots.me/data/tibia-clients/windows/zip/Tibia15.11.c9d1cf.zip"
mkdir -p ~/otclient/data/things/1511
unzip -q /tmp/t.zip "Tibia15.11.c9d1cf/assets/*" -d /tmp/tx
cp -r /tmp/tx/Tibia15.11.c9d1cf/assets/* ~/otclient/data/things/1511/
```
(Los assets son para correr/empaquetar, no para compilar.)

---

## 3. Compilar

```bash
cd ~/otclient
export VCPKG_ROOT=~/vcpkg CC=gcc-13 CXX=g++-13
cmake --preset linux-release -DTOGGLE_BIN_FOLDER=ON -DOPTIONS_ENABLE_IPO=OFF -DOTCLIENT_BUILD_TESTS=OFF -DBUILD_STATIC_LIBRARY=ON
cmake --build --preset linux-release --target otclient
# Binario: ~/otclient/build/linux-release/bin/otclient
```

---

## 4. Probar (opcional pero recomendado)

```bash
cd ~/otclient && ./build/linux-release/bin/otclient
```
Debe conectar a `tibiarlglobal.lat`, mostrar login y dejar entrar con una cuenta real.

---

## 5. Empaquetar el ZIP

```bash
cd ~/otclient
mkdir -p /tmp/otclient-linux
cp build/linux-release/bin/otclient /tmp/otclient-linux/
cp -r data /tmp/otclient-linux/          # incluye things/1511 con los assets
cp init.lua /tmp/otclient-linux/
[ -d mods ] && cp -r mods /tmp/otclient-linux/
[ -d layouts ] && cp -r layouts /tmp/otclient-linux/
cd /tmp && rm -f otclient-linux.zip && zip -rq otclient-linux.zip otclient-linux
ls -lh /tmp/otclient-linux.zip
```

---

## 6. Subir y REEMPLAZAR el ZIP en el VPS

El VPS sirve el cliente desde `/var/www/downloads/otclient-linux.zip` (la página `/download` ya lo
enlaza). Solo hay que sobrescribirlo:

```bash
scp /tmp/otclient-linux.zip root@209.74.80.38:/var/www/downloads/otclient-linux.zip
```

> Tras esto, `https://tibiarlglobal.lat/download` ya entrega el cliente nuevo (con login https).
> No hace falta reiniciar nada — Nginx sirve el archivo directo.

(Opcional: subirlo también como asset del **GitHub Release** en `mimus-assa/otclient` para versionarlo.)

---

## Trampas comunes

| Síntoma | Causa / arreglo |
|---|---|
| Login falla / "could not connect" | El `init.lua` apunta a `http` viejo. Verifica el paso 1 (debe ser `https` + `port = 443`). |
| Todo se ve `?` / sin sprites | Faltan los assets del paso 2 en `data/things/1511/`. |
| Error de compilador C++20 | Usa `gcc-13`/`g++-13` (no el gcc por defecto si es viejo). |
| CMake no encuentra vcpkg | `export VCPKG_ROOT=~/vcpkg` antes de `cmake --preset`. |
