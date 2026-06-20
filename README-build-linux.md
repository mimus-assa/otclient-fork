# Build y run de OTClient en Linux (sub-ciclo A)

Cliente del server (fork de mehah/otclient), protocolo **15.11**. Esta guía es para
**compilar y correr en Linux** y conectar al Canary 15.11 local.

## 1. Assets 15.11 (requeridos — no se commitean)

El cliente no renderiza sin los assets. Colócalos en `data/things/<versión>/`:

- Fuente A — **cliente oficial de Tibia** (15.x): copia el contenido de su carpeta
  `packages/Tibia/assets/` (en Windows: `%localappdata%/Tibia/packages/Tibia/assets`).
- Fuente B — un **pack 15.x** de comunidad (otservers.online / downloads.ots.me).

```bash
ls data/things/        # ver la carpeta de versión que espera el cliente (p.ej. 1500/1511)
# copia los assets (.lzma + appearances.dat + catalog-content.json) a data/things/<versión>/
```

## 2. Build (Docker, reproducible)

Desde la carpeta `client/`:

```bash
docker build -t otserv-client .
```

## 3. Run (Linux con X11)

```bash
xhost +local:docker
docker run -it --rm \
  --env DISPLAY \
  --volume /tmp/.X11-unix:/tmp/.X11-unix \
  --device /dev/dri --device /dev/snd \
  --network host \
  --volume "$(pwd)/data/things:/app/data/things" \
  otserv-client
```

`--network host` permite que el cliente alcance el server local (`127.0.0.1:3000` login,
`127.0.0.1:7172` juego).

## 4. Conectar

1. Asegúrate de que el stack del server esté arriba (`docker compose up -d` en el repo `otserv`,
   con el mapa pre-descargado — ver README del orquestador).
2. En el cliente, elige el server por defecto (login `http://localhost:3000/api/login`,
   protocolo 1511).
3. Loguea con una cuenta registrada en la web (http://localhost:3000).
4. Selecciona personaje → entra al mundo.

## Notas

- Los assets 15.11 van en `data/things/<versión>/` y **no se commitean** (IP de CipSoft + tamaño).
- El soporte 15.11 en OTClient es fundacional ("only bytes"): pueden salir warnings/bugs — se
  documentan como hallazgos de bug-hunting, no bloquean el "entré al mundo".
- Alternativa sin Docker: build nativo con CMake + vcpkg (ver Wiki de mehah/otclient).
