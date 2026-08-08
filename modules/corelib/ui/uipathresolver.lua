-- Resolves module-relative UI paths in Lua before they reach the C++ layer.
--
-- Root cause being worked around: ResourceManager::resolvePath() resolves a
-- relative path against g_lua.getCurrentSourcePath(), but when the call happens
-- inside a callback (UI button, protocol packet, scheduled event) that context
-- can be unavailable — and the isPreDrawing() branch skips it entirely — so
-- 'file' resolves to '/file.otui' (the root) and the load fails. This breaks
-- every g_ui.loadUI/displayUI/importStyle('barename') call made from a
-- callback (imbuing, outfit, console channels, VIP add/edit, shop, stash,
-- character list, ...), while the same call works from a module's init().
--
-- The fix: wrap the three entry points and, when the argument is a relative
-- path, resolve it against the *calling file's* directory (debug.getinfo),
-- but only if the target file actually exists there. In every other case the
-- argument is forwarded untouched, so behavior is identical to before.

local function resolveCallerPath(path)
    if type(path) ~= 'string' or path == '' or path:sub(1, 1) == '/' then
        return path
    end

    -- level 3: 1 = resolveCallerPath, 2 = wrapper, 3 = caller
    local info = debug.getinfo(3, 'S')
    local src = info and info.source
    if not src or src:sub(1, 1) ~= '@' then
        return path
    end

    src = src:sub(2)
    if src:sub(1, 1) ~= '/' then
        return path
    end

    local dir = src:match('^(.*)/[^/]*$')
    if not dir or dir == '' then
        return path
    end

    local candidate = dir .. '/' .. path
    -- mirror g_resources.guessFilePath(candidate, 'otui')
    local candidateFile = candidate
    if candidate:sub(-5) ~= '.otui' then
        candidateFile = candidate .. '.otui'
    end

    if g_resources.fileExists(candidateFile) then
        return candidate
    end
    return path
end

if not g_ui.__pathResolverInstalled then
    g_ui.__pathResolverInstalled = true

    local origLoadUI = g_ui.loadUI
    local origDisplayUI = g_ui.displayUI
    local origImportStyle = g_ui.importStyle

    g_ui.loadUI = function(path, ...)
        return origLoadUI(resolveCallerPath(path), ...)
    end

    g_ui.displayUI = function(path, ...)
        return origDisplayUI(resolveCallerPath(path), ...)
    end

    g_ui.importStyle = function(path, ...)
        return origImportStyle(resolveCallerPath(path), ...)
    end
end

-- #106: UIWidget:setImageSource('images/conditions/foo.png') hits the same dead
-- end, through a door this shim didn't cover yet. Confirmed with the client's own
-- instrumentation (docs/backlog.md#bug-106): on a genuinely fresh login the very
-- first setImageSource call for these icons lands while g_drawPool.isPreDrawing()
-- is true, and resolvePath()'s predrawing branch always resolves to root ('/' +
-- path) without ever consulting the Lua call stack — reproduced 6/6 times with a
-- brand-new character, and 0/2 with an already-logged-in one, which is exactly why
-- it read as "intermittent" before: it's deterministic, just keyed to cold vs warm
-- login, not to chance. Fixing resolvePath()/isPreDrawing() itself would touch a
-- path shared by every resource load in the client; resolving in Lua before the
-- call reaches C++ avoids the broken branch entirely, same trade-off as #78.
--
-- Images always carry their own extension ('foo.png', never bare 'foo'), so this
-- reuses resolveCallerPath's caller-lookup but checks the candidate as-is instead
-- of forcing '.otui'. `base64` images pass raw encoded data as `source`, not a
-- path, and must never be touched.
local function resolveImageCallerPath(path)
    if type(path) ~= 'string' or path == '' or path:sub(1, 1) == '/' then
        return path
    end

    -- level 3: 1 = resolveImageCallerPath, 2 = wrapper, 3 = caller
    local info = debug.getinfo(3, 'S')
    local src = info and info.source
    if not src or src:sub(1, 1) ~= '@' then
        return path
    end

    src = src:sub(2)
    if src:sub(1, 1) ~= '/' then
        return path
    end

    local dir = src:match('^(.*)/[^/]*$')
    if not dir or dir == '' then
        return path
    end

    local candidate = dir .. '/' .. path
    -- mirror g_resources.guessFilePath(candidate, 'png'): most condition icons
    -- already carry '.png' (checked as-is), but at least one (guildwar-flag)
    -- declares its path with no extension at all, same as C++ handles it later.
    if g_resources.fileExists(candidate) or g_resources.fileExists(candidate .. '.png') then
        return candidate
    end
    return path
end

if not UIWidget.__setImageSourcePathResolverInstalled then
    UIWidget.__setImageSourcePathResolverInstalled = true

    local origSetImageSource = UIWidget.setImageSource
    UIWidget.setImageSource = function(self, source, base64, ...)
        if not base64 then
            source = resolveImageCallerPath(source)
        end
        return origSetImageSource(self, source, base64, ...)
    end
end
