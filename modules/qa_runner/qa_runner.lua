-- Runner de escenarios de QA in-game (etapa 2 del #89).
--
-- SOLO vive en la rama qa/bot del fork: este módulo NUNCA se empaqueta en los
-- ZIPs públicos de /download (docs/superpowers/specs/2026-08-03-qa-bot-design.md,
-- regla dura: un bot en el cliente público contradice la filosofía del server).
--
-- Dormante por diseño: sin la variable de entorno QA_SCENARIO el módulo no hace
-- absolutamente nada, así que el cliente de esta rama se comporta normal.
--
-- Uso (Hito 0 — nacer, loguear, verificar, salir):
--   QA_SCENARIO=/ruta/escenario.lua \
--   QA_ACCOUNT=correo QA_PASSWORD=pass QA_CHARACTER="Nombre Exacto" \
--   [QA_REPORT=/ruta/qa-report.json] ./OTClient.app/Contents/MacOS/OTClient
--
-- Las credenciales viajan SOLO por variables de entorno: los escenarios se
-- versionan en el repo y no deben contener secretos.
--
-- Regla anti-mentira: cada paso dispara el mismo punto de entrada del jugador
-- (EnterGame.doLogin, CharacterList.doLogin), nunca una reimplementación.
-- Regla anti-flaky: nunca sleep fijo; esperar_hasta(condición, timeout) y un
-- timeout vencido es FAIL explícito con captura, no un cuelgue.

QaRunner = {}

local reporte = {
    escenario = nil,
    inicio_ms = nil,
    pasos = {},
    resultado = nil,
    motivo = nil,
}
local rutaReporte = nil
local escenario = nil
local terminado = false

local function log(msg)
    g_logger.info('[qa_runner] ' .. msg)
end

local escribirReporte -- declarado antes de paso(): se persiste en cada paso

local function paso(nombre, ok, detalle)
    table.insert(reporte.pasos, {
        nombre = nombre,
        ok = ok,
        detalle = detalle,
        t_ms = g_clock.millis() - reporte.inicio_ms,
    })
    log(string.format('%s %s%s', ok and 'ok  ' or 'FAIL', nombre,
        detalle and (' — ' .. detalle) or ''))
    -- Persistir en CADA paso, no solo al final: el cliente puede morir de
    -- SIGSEGV a mitad de un escenario (pasa de verdad en el teardown del
    -- logout) y un reporte que solo se escribe al terminar pierde justo la
    -- evidencia del fallo. El archivo es chico; el costo no importa.
    reporte.resultado = reporte.resultado or 'INCOMPLETO'
    escribirReporte()
end

function escribirReporte()
    local f = io.open(rutaReporte, 'w')
    if not f then
        log('no se pudo escribir el reporte en ' .. rutaReporte)
        return
    end
    f:write(json.encode(reporte, 2))
    f:write('\n')
    f:close()
    log('reporte en ' .. rutaReporte)
end

-- Un MessageBoxWindow visible en la raíz es un error de UI (login rechazado,
-- assets faltantes...). Sin esto, cualquier fallo se ve igual: un timeout ciego.
local function errorEnPantalla()
    local root = g_ui.getRootWidget()
    if not root then
        return nil
    end
    for _, hijo in ipairs(root:getChildren()) do
        if hijo:isVisible() and hijo:getStyleName() == 'MessageBoxWindow' then
            local titulo = hijo:getChildById('title')
            local tituloTexto = titulo and titulo:getText() or ''
            -- Solo los cuadros de ERROR cuentan. El flujo normal también usa
            -- MessageBoxWindow para avisos ("Connecting", "Please wait"), y
            -- tratarlos como fallo hacía que el runner abortara el login que
            -- estaba esperando: falso positivo del propio instrumento.
            if tituloTexto:lower():find('error', 1, true) then
                local texto = hijo:getChildById('content')
                return string.format('%s: %s', tituloTexto,
                    texto and texto:getText() or '?')
            end
        end
    end
    return nil
end

local function terminar(codigo, motivo)
    if terminado then
        return
    end
    terminado = true
    -- Escenarios `evidencia = true` (estándar 2026-08-11): el bot solo ejecuta
    -- los pasos y FOTOGRAFÍA; el veredicto bien/mal lo da el owner mirando las
    -- capturas en el reporte HTML, no el arnés. Por eso el resultado feliz es
    -- EVIDENCIA, nunca PASS: un PASS aquí afirmaría algo que nadie verificó.
    -- Un fallo del arnés (timeout, paso en rojo, error de Lua) sigue siendo
    -- FAIL: significa que ni siquiera se pudo recolectar la evidencia.
    if codigo == 0 and escenario and escenario.evidencia then
        reporte.resultado = 'EVIDENCIA'
    else
        reporte.resultado = (codigo == 0) and 'PASS' or 'FAIL'
    end
    reporte.motivo = motivo
    if codigo ~= 0 then
        -- La captura va por PHYSFS (el filesystem virtual del cliente), así que
        -- SIEMPRE es relativa al write dir; una ruta absoluta del OS falla con
        -- "not found". El orquestador la recoge de ahí.
        local png = 'qa-report.png'
        pcall(function() g_app.doScreenshot(png) end)
        reporte.captura = png
    end
    escribirReporte()
    -- Salida ORDENADA: g_app.exit() deja que el cliente cierre su ciclo (hilos
    -- del dispatcher, teardown de la UI). os.exit() desde un evento Lua mata el
    -- proceso con hilos en vuelo y provoca un SIGSEGV en
    -- UIWidget::onGeometryChange dentro de executeDeferEvents — un crash del
    -- propio arnés, no del cliente. El código de salida real lo decide el
    -- orquestador leyendo `resultado` del reporte, no el exit del proceso.
    reporte.codigo_deseado = codigo
    escribirReporte()

    -- Salir SIEMPRE con logout, también al fallar. Sin esto, un FAIL cortaba la
    -- conexión de golpe dejando a los NPCs enfocados en la conversación: la
    -- corrida siguiente decía `hi` y nadie contestaba (burbuja "..."), y el
    -- escenario fallaba por una causa heredada. Es la idempotencia que el spec
    -- exige: un escenario debe poder correr N veces con el mismo resultado.
    local function salir()
        scheduleEvent(function() g_app.exit() end, 500)
    end

    if g_game.isOnline() then
        pcall(function() g_game.safeLogout() end)
        local t0 = g_clock.millis()
        local function esperarDesconexion()
            if not g_game.isOnline() then
                log('logout de salida hecho: el mundo queda limpio')
                salir()
            elseif g_clock.millis() - t0 > 4000 then
                -- Degradar a forceLogout, igual que el camino de éxito: si el
                -- safeLogout se rechaza y el cliente sale igual, el personaje
                -- queda VIVO en memoria del server y la corrida siguiente
                -- reconecta con ese fantasma ignorando los fixtures de la DB
                -- (posición, storages...). Es la causa de una tanda entera de
                -- falsos rojos cazando el #84.
                log('el logout de salida no confirmó en 4 s; forceLogout para no dejar fantasma')
                pcall(function() g_game.forceLogout() end)
                salir()
            else
                scheduleEvent(esperarDesconexion, 200)
            end
        end
        esperarDesconexion()
    else
        salir()
    end
end

-- El primitivo del que cuelga todo: reevalúa `cond` cada 200 ms hasta que se
-- cumpla (-> paso ok y sigue) o venza el timeout (-> FAIL explícito y termina).
local function esperar_hasta(desc, cond, timeoutMs, luego)
    local t0 = g_clock.millis()
    local function tick()
        if terminado then
            return
        end
        local ok, res = pcall(cond)
        if ok and res then
            paso(desc, true)
            luego()
            return
        end
        -- Cortocircuito: si el personaje MURIÓ, todo lo que venga después es
        -- ruido (el server lo manda al templo, así que los pasos siguientes
        -- fallan por posición y el motivo real queda enterrado). Un escenario
        -- que cruza zona hostil debe subir la vida con el fixture `vida`: el
        -- personaje clonado nace con 150 HP y `nivel` no los toca.
        local lp = g_game.isOnline() and g_game.getLocalPlayer() or nil
        if lp and lp.getHealth and lp:getHealth() <= 0 then
            paso(desc, false, 'el personaje murió durante el escenario')
            terminar(1, 'el personaje murió (¿falta el fixture `vida` para esta zona?)')
            return
        end

        -- Cortocircuito: si el cliente ya está mostrando un error, no tiene
        -- sentido agotar el timeout — se falla con el motivo real.
        local err = errorEnPantalla()
        if err then
            paso(desc, false, 'el cliente mostró un error -> ' .. err)
            terminar(1, err)
            return
        end
        if g_clock.millis() - t0 > timeoutMs then
            paso(desc, false, 'timeout tras ' .. timeoutMs .. ' ms')
            terminar(1, desc)
            return
        end
        scheduleEvent(tick, 200)
    end
    tick()
end

local function cargarEscenario(ruta)
    -- io.open crudo, no loadfile: el framework reescribe loadfile/dofile hacia
    -- su filesystem virtual (PHYSFS) y truena con rutas absolutas del OS.
    local f, errAbrir = io.open(ruta, 'r')
    if not f then
        return nil, errAbrir
    end
    local contenido = f:read('*a')
    f:close()
    local fn, err = load(contenido, '@' .. ruta)
    if not fn then
        return nil, err
    end
    local ok, res = pcall(fn)
    if not ok then
        return nil, res
    end
    if type(res) ~= 'table' or type(res.name) ~= 'string' then
        return nil, 'el escenario debe devolver una tabla con al menos { name = "..." }'
    end
    return res
end

-- ---- Hito 0: nacer -> login HTTP -> personaje correcto online -> logout ----

local function flujoLogin(cuenta, password, personaje)
    -- El reloj del escenario arranca aquí: t_ms medido desde init incluía los
    -- 40 s de carga de assets y hacía ilegibles los tiempos de cada paso.
    reporte.inicio_ms = g_clock.millis()
    local limite = (escenario and escenario.timeout_global_ms) or 120000
    scheduleEvent(function()
        if not terminado then
            paso('timeout global', false, limite .. ' ms de escenario')
            terminar(1, 'timeout global del escenario')
        end
    end, limite)

    esperar_hasta('EnterGame cargado', function()
        return EnterGame ~= nil and CharacterList ~= nil
    end, 10000, function()
        -- El foco del personaje en la lista sale de last-used-character
        -- (CharacterList.rebuildCharactersList), así que se pre-siembra.
        g_settings.set('last-used-character', personaje)
        if escenario.host then
            EnterGame.setDefaultServer(escenario.host, escenario.port or 443,
                escenario.protocol or 1525)
        end
        -- OJO: NO usar EnterGame.setAccountName/setPassword. Esos setters pasan
        -- el valor por safeDecrypt() -> g_crypt.decrypt(), porque existen para
        -- restaurar credenciales GUARDADAS Y CIFRADAS. Con texto plano el pcall
        -- falla y devuelven '' — el cliente mandaba usuario y password vacíos y
        -- prod respondía "Email or password is not correct".
        -- Escribir en los campos es exactamente lo que hace un humano tecleando;
        -- el punto de entrada del login sigue siendo EnterGame.doLogin().
        local ventana = g_ui.getRootWidget():recursiveGetChildById('enterGameWindow')
            or g_ui.getRootWidget():recursiveGetChildById('enterGame')
        local campoCuenta = ventana and ventana:recursiveGetChildById('accountNameTextEdit')
        local campoPass = ventana and ventana:recursiveGetChildById('accountPasswordTextEdit')
        if not (campoCuenta and campoPass) then
            paso('campos de login encontrados', false,
                'no se pudo localizar accountNameTextEdit/accountPasswordTextEdit')
            terminar(1, 'UI de login inesperada')
            return
        end
        campoCuenta:setText(cuenta)
        campoPass:setText(password)
        if escenario.httpLogin ~= nil then
            -- Gotcha documentado en docs/release-client.md: httpLogin = false
            -- significa HTTPS (contraintuitivo). Prod usa false.
            EnterGame.setHttpLogin(escenario.httpLogin)
        end
        paso('credenciales y servidor seteados', true)
        EnterGame.doLogin()

        esperar_hasta('lista de personajes visible', function()
            return CharacterList.isVisible()
        end, 30000, function()
            CharacterList.doLogin()

            esperar_hasta('online en el juego', function()
                return g_game.isOnline()
            end, 30000, function()
                local nombre = g_game.getCharacterName()
                if nombre ~= personaje then
                    paso('personaje correcto', false,
                        string.format('esperaba %q, entró %q', personaje, tostring(nombre)))
                    terminar(1, 'entró con otro personaje')
                    return
                end
                paso('personaje correcto: ' .. nombre, true)

                -- Ventanas de login (el outfit del primer login y el aviso "For
                -- Your Information" del #93): tapan el centro de la pantalla y
                -- ensucian las capturas de evidencia del reporte HTML. Se cierran
                -- en cuanto aparezcan durante los primeros ~8 s (llegan async del
                -- server). El escenario que AFIRMA sobre el aviso declara
                -- `conservar_popups = true` y aquí se respeta.
                if not escenario.conservar_popups then
                    local intentos = 0
                    local function cerrarPopupsLogin()
                        pcall(function()
                            if modules.game_outfit and modules.game_outfit.destroy then
                                modules.game_outfit.destroy()
                            end
                            for _, hijo in ipairs(g_ui.getRootWidget():getChildren()) do
                                -- El título del MessageBoxWindow vive en un HIJO
                                -- ('title'), no en la ventana: getText() de la
                                -- ventana da '' y el aviso sobrevivía (lo cazó el
                                -- owner en las fotos del reporte).
                                local titulo = hijo.getChildById and hijo:getChildById('title')
                                local texto = (titulo and titulo.getText and titulo:getText())
                                    or (hijo.getText and hijo:getText())
                                if texto == 'For Your Information' then
                                    hijo:destroy()
                                end
                            end
                        end)
                        intentos = intentos + 1
                        if intentos < 20 then
                            scheduleEvent(cerrarPopupsLogin, 400)
                        end
                    end
                    cerrarPopupsLogin()
                end

                -- Con el personaje dentro, el escenario decide qué probar.
                -- Sin `correr` (caso login_smoke) el Hito 0 termina aquí.
                local function cerrar()
                    -- Un escenario NO puede aprobar con pasos en rojo. Sin esta guarda,
                    -- `api.paso(nombre, false)` seguido de `api.aprobar()` daba PASS y el
                    -- rojo quedaba enterrado entre los pasos: pasó de verdad en el #81,
                    -- donde una aserción intermedia mal escrita se escondió en un verde.
                    -- El escenario decide QUÉ afirmar; el arnés decide que un fallo cuenta.
                    local fallidos = {}
                    for _, p in ipairs(reporte.pasos) do
                        if not p.ok then
                            table.insert(fallidos, p.nombre)
                        end
                    end
                    if #fallidos > 0 then
                        terminar(1, #fallidos .. ' paso(s) en rojo: ' .. table.concat(fallidos, ' | '))
                        return
                    end
                    -- El logout NO es una aserción del escenario: es limpieza. Si el
                    -- personaje quedó in-fight (un monstruo lo atacó de camino), el
                    -- safeLogout se rechaza — eso no invalida lo que el escenario ya
                    -- probó. Se degrada a forceLogout (cerrar la conexión, como haría
                    -- un jugador cerrando el cliente) y el server lo saca al terminar
                    -- el combate; los fixtures ya saben esperar a que quede offline.
                    g_game.safeLogout()
                    local t0 = g_clock.millis()
                    local function esperarLogout()
                        if not g_game.isOnline() then
                            paso('logout limpio', true)
                            terminar(0)
                            return
                        end
                        if g_clock.millis() - t0 > 12000 then
                            paso('logout limpio rechazado (¿in-fight?) — forceLogout; el server lo saca al acabar el combate', true)
                            g_game.forceLogout()
                            scheduleEvent(function() terminar(0) end, 1500)
                            return
                        end
                        scheduleEvent(esperarLogout, 300)
                    end
                    esperarLogout()
                end

                if type(escenario.correr) == 'function' then
                    local api = {
                        paso = paso,
                        esperar_hasta = esperar_hasta,
                        -- Saludo desde la ventana del juego: canal por defecto,
                        -- que es lo que teclea el jugador para decir "hi".
                        hablar = function(texto) g_game.talk(texto) end,

                        -- Con la ventana de diálogo ABIERTA, el jugador escribe en la
                        -- consola de esa ventana y el cliente lo manda por el canal
                        -- NPCs (game_console.sendMessage con el tab "NPCs"), no por
                        -- el canal por defecto. Este es ese camino exacto.
                        hablar_a_npc = function(texto)
                            local c = modules.game_npctrade and modules.game_npctrade.controllerNpcTrader
                            if not c or not c.onConsoleTextClicked then
                                return false, 'la ventana de diálogo NPC no está disponible'
                            end
                            c:onConsoleTextClicked(texto)
                            return true
                        end,
                        captura = function(nombre)
                            -- Relativa: va al write dir de PHYSFS (ver terminar()).
                            local png = (nombre or 'captura') .. '.png'
                            pcall(function() g_app.doScreenshot(png) end)
                            reporte.capturas = reporte.capturas or {}
                            table.insert(reporte.capturas, png)
                            return png
                        end,
                        -- Lo que el jugador VE: el texto pintado en un widget.
                        texto_de = function(raiz, selector)
                            local w = raiz and raiz.findWidget and raiz:findWidget(selector)
                            return w and w.getText and w:getText() or nil
                        end,
                        fallar = function(motivo) terminar(1, motivo) end,
                        aprobar = cerrar,

                        -- ---- primitivas del mundo ----
                        posicion = function()
                            local lp = g_game.getLocalPlayer()
                            return lp and lp:getPosition() or nil
                        end,

                        -- Camina hasta `destino` por el mismo camino que un click en
                        -- el mapa: findPath + autoWalk. Devuelve false y el motivo si
                        -- no hay ruta, en vez de quedarse esperando un timeout ciego.
                        caminar_a = function(destino)
                            local lp = g_game.getLocalPlayer()
                            if not lp then
                                return false, 'sin localPlayer'
                            end
                            local desde = lp:getPosition()
                            if desde.x == destino.x and desde.y == destino.y and desde.z == destino.z then
                                return true, 'ya estaba ahí'
                            end
                            if desde.z ~= destino.z then
                                return false, 'el pathfinding del cliente no cruza pisos'
                            end
                            local dirs, resultado = g_map.findPath(desde, destino, 127, 0)
                            -- gamelib/const.lua expone PathFindResults.Ok (= 0)
                            if resultado ~= PathFindResults.Ok or not dirs or #dirs == 0 then
                                return false, 'sin ruta (PathFindResult=' .. tostring(resultado) .. ')'
                            end
                            g_game.autoWalk(dirs, desde)
                            return true, #dirs .. ' pasos'
                        end,

                        -- Usa el objeto de arriba de un tile: lo que hace el jugador
                        -- al hacer click derecho en una palanca, un cofre o un shrine.
                        usar_en = function(pos)
                            local tile = g_map.getTile(pos)
                            if not tile then
                                return false, 'no hay tile cargado en ' .. tostring(pos.x) .. ',' .. tostring(pos.y) .. ',' .. tostring(pos.z)
                            end
                            local cosa = tile:getTopUseThing()
                            if not cosa then
                                return false, 'el tile no tiene nada usable'
                            end
                            g_game.use(cosa)
                            return true, 'usado id=' .. tostring(cosa:getId())
                        end,

                        -- Ítems visibles en un tile: para afirmar que algo apareció
                        -- o desapareció del mundo (cofres, recompensas, puertas).
                        items_en = function(pos)
                            local tile = g_map.getTile(pos)
                            if not tile then
                                return nil
                            end
                            local ids = {}
                            for _, cosa in ipairs(tile:getThings()) do
                                if cosa.getId then
                                    table.insert(ids, cosa:getId())
                                end
                            end
                            return ids
                        end,

                        -- Busca una criatura visible por nombre (NPC o monstruo) alrededor
                        -- del jugador. Devuelve el objeto Creature del cliente, con el que
                        -- se puede afirmar outfit, posición o salud — lo que el jugador VE
                        -- de esa criatura, no lo que el server dice tener.
                        criatura_cerca = function(nombre)
                            local lp = g_game.getLocalPlayer()
                            if not lp then
                                return nil
                            end
                            for _, c in ipairs(g_map.getSpectators(lp:getPosition(), false)) do
                                if c:getName():lower() == nombre:lower() then
                                    return c
                                end
                            end
                            return nil
                        end,

                        -- Busca un texto en TODO lo que está pintado en pantalla.
                        -- Es la primitiva para verificar lo que el server le *dice*
                        -- al jugador: avisos de login, mensajes de la consola, popups.
                        -- Leer el widget ya pintado —en vez de escuchar el evento— es
                        -- lo que hace que funcione con mensajes que llegaron ANTES de
                        -- que el escenario empezara a correr, como los del login.
                        -- `patron` es un patrón de Lua; con `plano` se compara literal.
                        buscar_texto = function(patron, plano)
                            local encontrado, textoEncontrado = nil, nil
                            local function recorrer(w)
                                if encontrado or not w then
                                    return
                                end
                                if w.getText then
                                    local t = w:getText()
                                    if t and t ~= '' and string.find(t, patron, 1, plano ~= false) then
                                        encontrado, textoEncontrado = w, t
                                        return
                                    end
                                end
                                if w.getChildren then
                                    for _, hijo in ipairs(w:getChildren()) do
                                        recorrer(hijo)
                                    end
                                end
                            end
                            recorrer(g_ui.getRootWidget())
                            return encontrado, textoEncontrado
                        end,
                    }
                    local ok, err = pcall(escenario.correr, api)
                    if not ok then
                        paso('escenario', false, 'error de Lua: ' .. tostring(err))
                        terminar(1, 'el escenario lanzó un error')
                    end
                else
                    cerrar()
                end
            end)
        end)
    end)
end

function QaRunner.init()
    local rutaEscenario = os.getenv('QA_SCENARIO')
    if not rutaEscenario then
        return -- dormante: cliente normal
    end

    local cuenta = os.getenv('QA_ACCOUNT')
    local password = os.getenv('QA_PASSWORD')
    local personaje = os.getenv('QA_CHARACTER')
    rutaReporte = os.getenv('QA_REPORT') or 'qa-report.json'

    reporte.inicio_ms = g_clock.millis()

    local esc, err = cargarEscenario(rutaEscenario)
    if not esc then
        reporte.escenario = rutaEscenario
        paso('cargar escenario', false, tostring(err))
        terminar(1, 'escenario ilegible')
        return
    end
    escenario = esc
    reporte.escenario = esc.name
    -- La descripción del issue viaja al qa-report.json para el reporte HTML de evidencia.
    reporte.descripcion = esc.descripcion
    log('escenario: ' .. esc.name)

    if not (cuenta and password and personaje) then
        paso('credenciales por entorno', false,
            'faltan QA_ACCOUNT / QA_PASSWORD / QA_CHARACTER')
        terminar(1, 'sin credenciales')
        return
    end

    -- Un respiro para que el resto de los módulos termine de inicializar.
    -- El timeout global se arma DENTRO de flujoLogin, no aquí: el cliente
    -- bloquea su loop 40-120 s cargando assets al arrancar, y un timer armado
    -- antes de eso llega vencido y dispara en cuanto el loop reanuda — falló
    -- justo así, un segundo antes de que llegara la lista de personajes.
    scheduleEvent(function()
        flujoLogin(cuenta, password, personaje)
    end, 1000)
end

function QaRunner.terminate()
end
