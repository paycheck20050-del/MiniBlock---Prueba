-- MINI PRUEBA BLOCK V1.4 | Auto Block + Auto Parry (Cam Lock + Body Lock)
-- Archivo unico: ejecutalo directo, no hace falta writefile/appendfile.
--==================================================
-- MINI PRUEBA BLOCK V1.4
-- Auto Block + Auto Parry (Cam Lock + Body Lock). UI: Obsidian.
-- Comparte MiniBlock/Data.json con el script grande (M1 aprendidos).
--==================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local Stats = game:GetService("Stats")

local LocalPlayer = Players.LocalPlayer

local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"

local success, Library = pcall(function()
    return loadstring(game:HttpGet(repo .. "Library.lua"))()
end)

if not success or not Library then
    warn("MINI BLOCK: No se pudo cargar Obsidian.")
    return
end

local function notify(text)
    Library:Notify({Title = "MINI PRUEBA BLOCK", Description = text, Time = 3})
end

--==================================================
-- AJUSTES
--==================================================

local Settings = {
    BlockEnabled = false,
    Debug = false,
    StrictM1 = true,       -- solo bloquea M1 (IDs conocidos/aprendidos)

    BlockRange = 15,       -- distancia maxima del killer
    BlockDelay = 0,        -- retraso fijo en modo reactivo
    BlockGuard = 0.5,      -- minimo entre dos pulsaciones
    DetectWindow = 0.35,   -- ventana desde que empieza el golpe
    WallCheck = true,
    FacingCheck = true,
    LagComp = true,        -- compensa el ping en los filtros (rango y direccion)

    -- golpes muy rapidos (c00lkidd...): sin filtro de direccion, mas rango
    FastAttacks = true,
    FastHit = 0.30,        -- si el impacto medido es <= a esto, es rapido
    FastLength = 0.5,      -- sin impacto medido: M1 que dura <= a esto es rapido

    -- Auto Parry (Punch amarillo) + Cam Lock/Body Lock
    ParryEnabled = false,
    LockEnabled = false,   -- una sola opcion: camara + cuerpo, solo dentro del parry
    ParryDelay = 0,        -- segundos entre el amarillo y pulsar Punch
    ParryGuard = 0.6,      -- minimo entre dos parrys
    LockTime = 0.5,        -- segundos que apunta tras activarse el parry
    LockSpeed = 60,        -- velocidad del giro del cuerpo
    LockPrediction = 0.08, -- adelanto (s) al apuntar al killer
    LockRange = 30,        -- el killer debe estar dentro de esta distancia
    HueMin = 0.10,         -- que cuenta como amarillo (tono 0-1)
    HueMax = 0.22,
    SatMin = 0.45,
    ValMin = 0.55,

    -- Timing de impacto (Perfect Block): espera al momento del golpe
    PreciseTiming = false,
    DefaultHit = 0.25,     -- impacto (s) si aun no se midio ese golpe
    BlockLead = 0.1,       -- adelanto antes del impacto
    PingComp = true,       -- resta tu ping para que el Block llegue a tiempo

    AttackIds = {
        ["rbxassetid://18885909645"] = true,     -- c00lkidd
        ["rbxassetid://126830014841198"] = true, -- Slasher
        ["rbxassetid://105458270463374"] = true, -- John Doe
        ["rbxassetid://83829782357897"] = true,  -- 1x1x1x1
        ["rbxassetid://106538427162796"] = true, -- Noli
        ["rbxassetid://122709416391891"] = true, -- Sixer
        ["rbxassetid://88451353906104"] = true,  -- Nosferatu
        ["rbxassetid://123172382755876"] = true, -- Azure
    },

    IgnoreIds = {
        ["rbxassetid://18885919947"] = true,
        ["rbxassetid://85591573377728"] = true,
    },

    LearnEnabled = true,
    LearnUses = 2,
    LearnWindow = 12,
    LearnTolerance = 0.2,
    MaxM1Length = 1.05,    -- un M1 nunca dura mas que esto (el mas largo conocido: 0.97 s)
    LearnOnHit = false,

    M1Length = {
        ["c00lkidd"] = 0.37, ["slasher"] = 0.75, ["johndoe"] = 0.93,
        ["1x1x1x1"] = 0.90, ["noli"] = 0.92, ["sixer"] = 0.92,
        ["nosferatu"] = 0.97, ["azure"] = 0.92,
    },
}

local AttackWords = {
    "slash", "punch", "stab", "attack", "m1", "swing", "strike",
    "claw", "bite", "chop", "basic",
}

local IgnoreWords = {
    "idle", "walk", "run", "sprint", "jump", "fall", "climb",
    "stun", "hurt", "death", "emote", "dance", "spawn", "intro",
    "victory", "taunt", "behead", "gashing", "raging", "infection",
    "entangle", "charge", "dash", "trap", "footprint", "404", "mass",
    "eye", "rejuvenate",
}

local blockConn, healthConn, charConn = nil, nil, nil
local trackState = setmetatable({}, {__mode = "k"})
local blockButton = nil
local lastPress = 0
local warned = false
local useLog = {}

--==================================================
-- DATOS GUARDADOS
--==================================================

local DataFolder = "MiniBlock"
local DataFile = DataFolder .. "/Data.json"
local Learned, HitTimes = {}, {}

local saveQueued = false

-- agrupa los guardados: como mucho una escritura de archivo por segundo
local function saveData()
    if saveQueued then return end
    saveQueued = true

    task.delay(1, function()
        saveQueued = false

        pcall(function()
            if makefolder and isfolder and not isfolder(DataFolder) then
                makefolder(DataFolder)
            end
            writefile(DataFile, HttpService:JSONEncode({M1 = Learned, Hit = HitTimes}))
        end)
    end)
end

pcall(function()
    if isfile and isfile(DataFile) then
        local data = HttpService:JSONDecode(readfile(DataFile))
        for id, name in pairs(data.M1 or {}) do
            Learned[id] = name
            Settings.AttackIds[id] = true
        end
        for id, seconds in pairs(data.Hit or {}) do
            HitTimes[id] = seconds
        end
    end
end)


--==================================================
-- UTILIDADES
--==================================================

local function normalize(text)
    return (string.lower(tostring(text)):gsub("[^%w]", ""))
end

local function killerKey(killer)
    local text = normalize(killer.Name)
    for _, key in ipairs({"Character", "CharacterName", "Role", "Class", "Killer"}) do
        local value = killer:GetAttribute(key)
        if type(value) == "string" then
            text = text .. " " .. normalize(value)
        end
    end
    return text
end

local function getMyRoot()
    local character = LocalPlayer.Character
    return character and character:FindFirstChild("HumanoidRootPart")
end

local function getKillers()
    local list = {}
    local playersFolder = Workspace:FindFirstChild("Players")
    local killers = playersFolder and playersFolder:FindFirstChild("Killers")
    if killers then
        for _, model in ipairs(killers:GetChildren()) do
            list[#list + 1] = model
        end
    end
    return list
end

local pingCache, pingTime = 0, 0

-- ping en segundos, medido como mucho 4 veces por segundo
local function getPing()
    local now = os.clock()

    if now - pingTime > 0.25 then
        pingTime = now

        local ok, value = pcall(function()
            return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
        end)

        if ok and type(value) == "number" then
            pingCache = value / 1000
        end
    end

    return pingCache
end

--==================================================
-- PULSAR EL BOTON BLOCK
-- (senales de UI locales; no se usa FireServer ni remotes)
--==================================================

local function guiTarget(button)
    if button:IsA("GuiButton") then
        return button
    end
    return button:FindFirstChildWhichIsA("GuiButton", true) or button
end

local function findBlockButton()
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not playerGui then
        return nil
    end

    local best, bestScore = nil, 0
    for _, d in ipairs(playerGui:GetDescendants()) do
        if d:IsA("GuiObject") then
            local name = string.lower(d.Name)
            local score = 0
            if name == "block" then
                score = d:IsA("GuiButton") and 4 or 3
            elseif string.find(name, "block", 1, true) and d:IsA("GuiButton") then
                score = 1
            end
            if score > bestScore then
                best, bestScore = d, score
            end
        end
    end
    return best
end

local function fireSignal(button, name)
    local fired = 0
    pcall(function()
        local signal = button[name]
        if getconnections then
            for _, connection in ipairs(getconnections(signal)) do
                pcall(connection.Fire, connection)
                fired += 1
            end
        elseif firesignal then
            firesignal(signal)
            fired += 1
        end
    end)
    return fired
end

-- usa solo la primera senal que tenga conexiones del juego
local function pressButton(target)
    local button = guiTarget(target)

    if fireSignal(button, "Activated") > 0 then return "Activated" end
    if fireSignal(button, "MouseButton1Click") > 0 then return "MouseButton1Click" end

    if fireSignal(button, "MouseButton1Down") > 0 then
        fireSignal(button, "MouseButton1Up")
        return "MouseButton1Down"
    end

    -- respaldo: toque/clic simulado con VirtualInputManager
    pcall(function()
        local vim = game:GetService("VirtualInputManager")
        local inset = game:GetService("GuiService"):GetGuiInset()
        local pos = button.AbsolutePosition + button.AbsoluteSize / 2
        local x, y = pos.X, pos.Y + inset.Y

        if UserInputService.TouchEnabled then
            vim:SendTouchEvent(1, 0, x, y)
            task.wait(0.03)
            vim:SendTouchEvent(1, 2, x, y)
        else
            vim:SendMouseButtonEvent(x, y, 0, true, game, 0)
            task.wait()
            vim:SendMouseButtonEvent(x, y, 0, false, game, 0)
        end
    end)

    return "simulado"
end

local function pressBlock(wait)
    local now = os.clock()
    if now - lastPress < Settings.BlockGuard then
        return
    end

    if not blockButton or not blockButton.Parent then
        blockButton = findBlockButton()
    end

    if not blockButton then
        if not warned then
            warned = true
            notify("No se encontro el boton Block.")
        end
        return
    end

    lastPress = now
    local button = blockButton

    local function run()
        local ok, method = pcall(pressButton, button)
        if Settings.Debug then
            print("[BLOCK] pulsado via", ok and method or ("error: " .. tostring(method)))
        end
    end

    if wait <= 0 then
        task.spawn(run)
    else
        task.delay(wait, run)
    end
end


--==================================================
-- DETECCION DE ATAQUE (M1)
--==================================================

local function isActionTrack(track)
    local priority = track.Priority
    return not track.Looped
        and priority ~= Enum.AnimationPriority.Core
        and priority ~= Enum.AnimationPriority.Idle
        and priority ~= Enum.AnimationPriority.Movement
end

local function isAttackTrack(track)
    local animation = track.Animation

    if animation then
        if Settings.IgnoreIds[animation.AnimationId] then return false end
        if Settings.AttackIds[animation.AnimationId] then return true end
    end

    -- modo estricto: sin ID de M1 conocido/aprendido NO se bloquea (nada de adivinar por nombre)
    if Settings.StrictM1 then
        return false
    end

    local text = string.lower((animation and animation.Name or "") .. " " .. track.Name)

    for _, word in ipairs(IgnoreWords) do
        if string.find(text, word, 1, true) then return false end
    end
    for _, word in ipairs(AttackWords) do
        if string.find(text, word, 1, true) then return true end
    end
    return false
end

local function isFacing(killerRoot, myRoot)
    local direction = myRoot.Position - killerRoot.Position
    direction = Vector3.new(direction.X, 0, direction.Z)
    if direction.Magnitude < 0.1 then
        return true
    end
    -- con ping alto el giro del killer te llega tarde: se acepta un angulo mayor
    local threshold = 0.2

    if Settings.LagComp then
        threshold = 0.2 - math.clamp(getPing() * 5, 0, 0.5)
    end

    return killerRoot.CFrame.LookVector:Dot(direction.Unit) > threshold
end

local RayParams = RaycastParams.new()
RayParams.FilterType = Enum.RaycastFilterType.Exclude
RayParams.RespectCanCollide = true

local rayCharacter, rayFolder = nil, nil

-- la lista de ignorados solo se reconstruye si cambia el personaje o la carpeta
local function wallBetween(myRoot, killerRoot)
    local character = LocalPlayer.Character
    local playersFolder = Workspace:FindFirstChild("Players")

    if character ~= rayCharacter or playersFolder ~= rayFolder then
        rayCharacter, rayFolder = character, playersFolder

        local ignore = {}
        if character then ignore[#ignore + 1] = character end
        if playersFolder then ignore[#ignore + 1] = playersFolder end
        RayParams.FilterDescendantsInstances = ignore
    end

    return Workspace:Raycast(
        myRoot.Position, killerRoot.Position - myRoot.Position, RayParams
    ) ~= nil
end

local function checkAttack(killerRoot, myRoot, relaxed)
    local distance = (killerRoot.Position - myRoot.Position).Magnitude
    local range = Settings.BlockRange + (relaxed and 3 or 0)

    -- con ping alto ves al killer donde estaba hace un momento (mas lejos)
    if Settings.LagComp then
        local velocity = killerRoot.AssemblyLinearVelocity
        local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude

        range = range + math.min(speed * getPing(), 6)
    end

    if distance > range then
        return false, string.format("lejos (%.1f studs)", distance)
    end
    if Settings.FacingCheck and not relaxed and not isFacing(killerRoot, myRoot) then
        return false, "no te mira"
    end
    if Settings.WallCheck and wallBetween(myRoot, killerRoot) then
        return false, "hay pared"
    end
    return true
end

--==================================================
-- APRENDER M1 DE SKINS NUEVAS
--==================================================

local function m1Reference(killer, duration)
    local key = killerKey(killer)
    for name, length in pairs(Settings.M1Length) do
        if string.find(key, name, 1, true) then
            return length
        end
    end
    -- killer/skin desconocido: vale la de cualquier M1 conocido que dure casi lo mismo
    for _, length in pairs(Settings.M1Length) do
        if math.abs(duration - length) <= Settings.LearnTolerance then
            return length
        end
    end
    return nil
end

-- true si la duracion encaja con el M1 normal de ese killer
-- (descarta habilidades aprendidas por error como si fueran M1)
local function m1LengthOk(killer, track)
    local key = killerKey(killer)
    local reference = nil

    for name, length in pairs(Settings.M1Length) do
        if string.find(key, name, 1, true) then
            reference = length
            break
        end
    end

    local duration = track.Length / math.max(track.Speed, 0.01)

    if duration > Settings.MaxM1Length then
        return false
    end

    if not reference then
        return true
    end

    return math.abs(duration - reference) <= Settings.LearnTolerance + 0.1
end

-- nil = podria ser un M1 nuevo; si no, devuelve el motivo
local function learnReject(killer, track)
    local animation = track.Animation
    local id = animation and animation.AnimationId

    if not id then return "sin ID" end
    if Settings.AttackIds[id] then return "ya es M1" end
    if Settings.IgnoreIds[id] then return "ignorada" end
    if not isActionTrack(track) then return "prioridad/bucle" end

    local duration = track.Length / math.max(track.Speed, 0.01)

    -- demasiado larga para ser un M1 = habilidad
    if duration > Settings.MaxM1Length then
        return string.format("muy larga (%.2f s)", duration)
    end

    local reference = m1Reference(killer, duration)

    if not reference then return "sin M1 de referencia" end
    if math.abs(duration - reference) > Settings.LearnTolerance then
        return string.format("dura %.2f y su M1 %.2f", duration, reference)
    end

    local text = string.lower(animation.Name .. " " .. track.Name)
    for _, word in ipairs(IgnoreWords) do
        if string.find(text, word, 1, true) then return "nombre ignorado" end
    end
    return nil
end

local function learnM1(id, killerName, how)
    Settings.AttackIds[id] = true
    Learned[id] = killerName
    saveData()
    print("M1 APRENDIDO (" .. how .. "):", killerName, "|", id)
    notify("M1 aprendido: " .. killerName)
end

local function countUse(killer, track, st)
    if learnReject(killer, track) then
        return
    end

    local id = track.Animation.AnimationId
    local now = os.clock()
    local log = useLog[id]

    if not log then
        log = {}
        useLog[id] = log
    end

    log[#log + 1] = now
    while #log > 0 and now - log[1] > Settings.LearnWindow do
        table.remove(log, 1)
    end

    if #log >= Settings.LearnUses then
        useLog[id] = nil
        st.attack = true
        learnM1(id, killer.Name, "repeticion")
    end
end

-- al recibir dano: aprende el M1 y mide en que segundo pega
local lastHitLog = 0

local function onDamaged(drop)
    local now = os.clock()
    if now - lastHitLog < 0.3 then return end

    local root = getMyRoot()
    if not root then return end

    local best, bestDistance = nil, math.huge

    for track, st in pairs(trackState) do
        local killerRoot = st.killer and st.killer:FindFirstChild("HumanoidRootPart")

        if killerRoot and track.IsPlaying and now - st.started <= 1.4 then
            local distance = (killerRoot.Position - root.Position).Magnitude
            local candidate = st.attack
                or (not Settings.StrictM1 and learnReject(st.killer, track) == nil)

            if candidate and distance <= Settings.BlockRange + 6 and distance < bestDistance then
                best, bestDistance = track, distance
            end
        end
    end

    if not best then return end

    local st = trackState[best]
    local id = best.Animation and best.Animation.AnimationId
    if not id then return end

    lastHitLog = now
    local hitAt = now - st.started

    print(string.format(
        "GOLPE RECIBIDO: %s | %s | impacto a %.2f s | dist %.1f | -%.0f vida",
        st.killer.Name, id, hitAt, bestDistance, drop
    ))

    if not st.attack and Settings.LearnEnabled and Settings.LearnOnHit then
        st.attack = true
        learnM1(id, st.killer.Name, "golpe recibido")
    end

    -- promedio de los impactos medidos
    local old = HitTimes[id]
    local value = old and (old + hitAt) / 2 or hitAt
    HitTimes[id] = math.floor(value * 100 + 0.5) / 100
    saveData()
end


--==================================================
-- MOTOR DEL AUTO BLOCK
--==================================================

-- golpes muy rapidos: el impacto llega casi al empezar la animacion, no hay
-- tiempo para esperar a que el killer 'cuadre' de frente
local function isFastAttack(track)
    if not Settings.FastAttacks then
        return false
    end

    local animation = track.Animation
    local id = animation and animation.AnimationId
    local hit = id and HitTimes[id]

    if hit then
        return hit <= Settings.FastHit
    end

    return track.Length / math.max(track.Speed, 0.01) <= Settings.FastLength
end

-- Timing de impacto: espera al golpe, y SOLO bloquea si al llegar ese
-- momento la animacion sigue, el killer esta cerca, te mira y no hay pared
local function scheduleTimed(killerRoot, track, st)
    st.handled = true

    local animation = track.Animation
    local hit = (animation and HitTimes[animation.AnimationId]) or Settings.DefaultHit
    local lead = Settings.BlockLead + (Settings.PingComp and getPing() or 0)
    local wait = math.max(hit - lead - (os.clock() - st.started), 0)

    task.delay(wait, function()
        if not Settings.BlockEnabled then return end

        if not track.IsPlaying then
            if Settings.Debug then print("[BLOCK] finta: golpe cancelado") end
            return
        end

        local root = getMyRoot()
        if not root or not killerRoot.Parent then return end

        local ok, reason = checkAttack(killerRoot, root, isFastAttack(track))
        if not ok then
            if Settings.Debug then print("[BLOCK] finta descartada:", reason) end
            return
        end

        pressBlock(0)
    end)
end

local function evaluateAttack(killerRoot, track, st, root, now)
    if now - st.started <= Settings.DetectWindow then
        if Settings.PreciseTiming then
            scheduleTimed(killerRoot, track, st)
            return
        end

        local fast = isFastAttack(track)
        local ok, reason = checkAttack(killerRoot, root, fast)
        if ok then
            st.handled = true
            if Settings.Debug then
                print(string.format(
                    "[BLOCK] golpe detectado: %s%s | a %.3f s del inicio | ping %.0f ms",
                    st.killer.Name, fast and " (rapido)" or "", now - st.started, getPing() * 1000
                ))
            end
            pressBlock(math.clamp(Settings.BlockDelay, 0, 0.5))
        else
            st.reason = reason
        end
    elseif not st.reported then
        st.reported = true
        if Settings.Debug then
            print("[BLOCK] sin bloquear:", st.killer.Name, "|", st.reason or "?")
        end
    end
end

local animConns = {}
local hookedAnimators = setmetatable({}, {__mode = "k"})

-- registra (o reutiliza) el estado de una animacion de killer
local function registerTrack(killer, track, now)
    local position = track.TimePosition
    local st = trackState[track]

    -- animacion nueva, o repetida (el tiempo vuelve a 0)
    if not st or position < st.position - 0.1 then
        st = {
            started = now - position,
            position = position,
            killer = killer,
            handled = false,
            reported = false,
            attack = isAttackTrack(track)
                and (not Settings.StrictM1 or m1LengthOk(killer, track)),
        }
        trackState[track] = st

        if Settings.Debug then
            print("[BLOCK] anim:", killer.Name, "|",
                track.Animation and track.Animation.AnimationId or "?",
                "| largo:", string.format("%.2f", track.Length),
                "| M1:", tostring(st.attack))
        end

        if Settings.LearnEnabled and not st.attack then
            countUse(killer, track, st)
        end
    end

    st.position = position

    return st
end

-- AnimationPlayed avisa en el mismo instante en que llega la animacion,
-- sin esperar al siguiente frame (importa con ping alto o pocos FPS)
local function hookAnimator(killer, animator)
    if hookedAnimators[animator] then return end

    hookedAnimators[animator] = true

    animConns[#animConns + 1] = animator.AnimationPlayed:Connect(function(track)
        pcall(function()
            if not (Settings.BlockEnabled or Settings.LearnEnabled) then return end
            if not isActionTrack(track) then return end

            local killerRoot = killer:FindFirstChild("HumanoidRootPart")
            local root = getMyRoot()

            if not killerRoot or not root then return end

            local now = os.clock()
            local st = registerTrack(killer, track, now)

            if st.attack and Settings.BlockEnabled and not st.handled then
                evaluateAttack(killerRoot, track, st, root, now)
            end
        end)
    end)
end

-- lista de killers ya preparada (modelo, raiz, animator): se rehace 2 veces
-- por segundo en vez de buscar todo en cada frame
local killerCache = {}
local lastRefresh = 0
local lastLearnScan = 0
local NEAR_MARGIN = 12   -- por encima del rango: lag, modo rapido y killers que embisten

local function refreshKillers(now)
    lastRefresh = now

    local list = {}
    local playersFolder = Workspace:FindFirstChild("Players")
    local folder = playersFolder and playersFolder:FindFirstChild("Killers")

    if folder then
        for _, killer in ipairs(folder:GetChildren()) do
            local humanoid = killer:FindFirstChildOfClass("Humanoid")
            local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
            local killerRoot = killer:FindFirstChild("HumanoidRootPart")

            if killerRoot and animator then
                list[#list + 1] = {model = killer, root = killerRoot, animator = animator}
                hookAnimator(killer, animator)
            end
        end
    end

    killerCache = list

    -- olvida las animaciones que ya no suenan
    for track in pairs(trackState) do
        if not track.IsPlaying then
            trackState[track] = nil
        end
    end
end

local function scanTracks(entry, root, now, evaluate)
    for _, track in ipairs(entry.animator:GetPlayingAnimationTracks()) do
        if isActionTrack(track) then
            local st = registerTrack(entry.model, track, now)

            if evaluate and st.attack and Settings.BlockEnabled and not st.handled then
                evaluateAttack(entry.root, track, st, root, now)
            end
        end
    end
end

-- respaldo por frame: reintenta los filtros durante la ventana de deteccion.
-- Solo mira a los killers cercanos; el resto solo se escanea (10 veces por
-- segundo) para aprender M1 nuevos.
local function blockStep()
    local now = os.clock()

    if now - lastRefresh > 0.5 then
        refreshKillers(now)
    end

    local root = getMyRoot()
    if not root then return end

    local learnDue = Settings.LearnEnabled and now - lastLearnScan > 0.1

    if learnDue then
        lastLearnScan = now
    end

    local nearLimit = Settings.BlockRange + NEAR_MARGIN
    local myPosition = root.Position

    for _, entry in ipairs(killerCache) do
        local killerRoot = entry.root

        if killerRoot.Parent and entry.animator.Parent then
            local near = Settings.BlockEnabled
                and (killerRoot.Position - myPosition).Magnitude <= nearLimit

            if near then
                scanTracks(entry, root, now, true)
            elseif learnDue then
                scanTracks(entry, root, now, false)
            end
        end
    end
end

local function refreshLoop()
    useLog = {}
    table.clear(trackState)

    for _, connection in ipairs(animConns) do
        connection:Disconnect()
    end

    animConns = {}
    table.clear(hookedAnimators)
    killerCache = {}
    lastRefresh = 0

    if blockConn then
        blockConn:Disconnect()
        blockConn = nil
    end

    if Settings.BlockEnabled or Settings.LearnEnabled then
        blockConn = RunService.Heartbeat:Connect(function()
            pcall(blockStep)
        end)
    end
end

-- vigila tu vida (para aprender M1 y medir el impacto)
local lastHealth = 0

local function watchHealth(character)
    if healthConn then
        healthConn:Disconnect()
        healthConn = nil
    end

    local humanoid = character:WaitForChild("Humanoid", 10)
    if not humanoid then return end

    lastHealth = humanoid.Health

    healthConn = humanoid.HealthChanged:Connect(function(health)
        local drop = lastHealth - health
        lastHealth = health
        if drop > 1 then
            pcall(onDamaged, drop)
        end
    end)
end

if LocalPlayer.Character then
    task.spawn(watchHealth, LocalPlayer.Character)
end
charConn = LocalPlayer.CharacterAdded:Connect(function(character)
    task.spawn(watchHealth, character)
end)


--==================================================
-- AUTO PARRY + CAM LOCK / BODY LOCK
-- El parry se activa SOLO cuando el boton Punch se pone amarillo
-- (ventana que se abre tras un Block, tuyo o del Auto Block).
-- El lock es una sola opcion y solo existe durante el parry.
-- Todo por eventos: coste cero en reposo.
--==================================================

local setParry, inspectPunch, testParry

do
    local punchObj = nil
    local watched = {}
    local prevYellow = setmetatable({}, {__mode = "k"})
    local parryConns = {}
    local lastParry = 0
    local parryUntil = 0
    local parryTarget = nil
    local parryToken = 0
    local lockBound = false
    local lockActive = false
    local lockLast = os.clock()

    local function findAbilityButton(word)
        local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if not playerGui then return nil end

        local best, bestScore = nil, 0
        for _, d in ipairs(playerGui:GetDescendants()) do
            if d:IsA("GuiObject") then
                local name = string.lower(d.Name)
                local score = 0
                if name == word then
                    score = d:IsA("GuiButton") and 4 or 3
                elseif string.find(name, word, 1, true) and d:IsA("GuiButton") then
                    score = 1
                end
                if score > bestScore then
                    best, bestScore = d, score
                end
            end
        end
        return best
    end

    -- killer vivo mas cercano dentro de LockRange
    local function nearestKillerInRange()
        local root = getMyRoot()
        if not root then return nil end

        local best, bestDistance = nil, Settings.LockRange

        for _, killer in ipairs(getKillers()) do
            local killerRoot = killer:FindFirstChild("HumanoidRootPart")
            local humanoid = killer:FindFirstChildOfClass("Humanoid")

            if killerRoot and (not humanoid or humanoid.Health > 0) then
                local distance = (killerRoot.Position - root.Position).Magnitude
                if distance <= bestDistance then
                    best, bestDistance = killerRoot, distance
                end
            end
        end

        return best
    end

    local function pressPunch(wait)
        local button = punchObj
        if not button or not button.Parent then return end

        local function run()
            local ok, method = pcall(pressButton, button)
            if Settings.Debug then
                print("[PARRY] Punch pulsado via", ok and method or ("error: " .. tostring(method)))
            end
        end

        if wait <= 0 then
            task.spawn(run)
        else
            task.delay(wait, run)
        end
    end

    --==================================================
    -- COLORES DEL BOTON PUNCH
    --==================================================

    local function isYellow(color)
        local h, s, v = Color3.toHSV(color)

        return h >= Settings.HueMin and h <= Settings.HueMax
            and s >= Settings.SatMin and v >= Settings.ValMin
    end

    -- (solo lo usa la herramienta Inspeccionar)
    local function readColors(inst)
        local out = {}

        if inst:IsA("GuiObject") then
            if inst.BackgroundTransparency < 0.95 then
                out.BackgroundColor3 = inst.BackgroundColor3
            end
            if inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
                out.ImageColor3 = inst.ImageColor3
            end
            if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
                out.TextColor3 = inst.TextColor3
            end
        elseif inst:IsA("UIStroke") then
            out.StrokeColor = inst.Color
        elseif inst:IsA("UIGradient") then
            local keypoints = inst.Color.Keypoints
            if keypoints[1] then
                out.GradientColor = keypoints[1].Value
            end
        end

        return out
    end

    local function refreshWatched()
        if not punchObj or not punchObj.Parent then
            punchObj = findAbilityButton("punch")
        end

        watched = {}

        if not punchObj then return end

        watched[#watched + 1] = punchObj

        for _, d in ipairs(punchObj:GetDescendants()) do
            watched[#watched + 1] = d
        end

        local parent = punchObj.Parent
        if parent and parent:IsA("GuiObject") then
            watched[#watched + 1] = parent
        end
    end

    --==================================================
    -- CAM LOCK + BODY LOCK (solo mientras dura el parry)
    --==================================================

    local function stopLock()
        if lockBound then
            lockBound = false
            pcall(function()
                RunService:UnbindFromRenderStep("MiniParryLock")
            end)
        end

        if lockActive then
            lockActive = false

            local character = LocalPlayer.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")

            if humanoid then
                humanoid.AutoRotate = true
            end
        end
    end

    local function lockStep()
        local now = os.clock()
        local dt = math.clamp(now - lockLast, 0, 0.1)
        lockLast = now

        if now > parryUntil or not Settings.LockEnabled or not Settings.ParryEnabled then
            stopLock()
            return
        end

        local character = LocalPlayer.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")

        if not root or not humanoid then return end

        local target = parryTarget

        if not target or not target.Parent then
            target = nearestKillerInRange()
        end

        if not target then return end

        lockActive = true

        local velocity = Vector3.new(
            target.AssemblyLinearVelocity.X, 0, target.AssemblyLinearVelocity.Z
        )
        local aim = target.Position + velocity * Settings.LockPrediction

        local camera = Workspace.CurrentCamera
        if camera then
            camera.CFrame = CFrame.lookAt(camera.CFrame.Position, aim)
        end

        local flat = Vector3.new(aim.X, root.Position.Y, aim.Z)

        if (flat - root.Position).Magnitude > 0.5 then
            humanoid.AutoRotate = false

            local goal = CFrame.lookAt(root.Position, flat)
            local alpha = 1 - math.exp(-Settings.LockSpeed * dt)

            root.CFrame = root.CFrame:Lerp(goal, alpha)
        end
    end

    local function startLock()
        if lockBound or not Settings.LockEnabled then return end

        lockBound = true
        lockLast = os.clock()

        pcall(function()
            RunService:BindToRenderStep(
                "MiniParryLock", Enum.RenderPriority.Last.Value + 1, lockStep
            )
        end)
    end

    --==================================================
    -- PARRY
    --==================================================

    local function onYellow(why)
        local now = os.clock()

        if now - lastParry < Settings.ParryGuard then
            return
        end

        local killerRoot = nearestKillerInRange()

        if not killerRoot then
            if Settings.Debug then
                print("[PARRY] amarillo (" .. why .. ") pero no hay killer cerca")
            end
            return
        end

        lastParry = now
        parryTarget = killerRoot
        parryUntil = now + Settings.ParryDelay + Settings.LockTime

        if Settings.Debug then
            print("[PARRY] amarillo detectado en", why, "-> parry")
        end

        startLock()
        pressPunch(Settings.ParryDelay)
    end

    --==================================================
    -- VIGILANCIA POR EVENTOS (solo reacciona cuando cambia un color)
    --==================================================

    local function stopWatching()
        for _, connection in ipairs(parryConns) do
            pcall(function()
                connection:Disconnect()
            end)
        end

        parryConns = {}
        table.clear(prevYellow)
    end

    local function readOne(inst, prop)
        local ok, value = pcall(function()
            if prop == "GradientColor" then
                return inst.Color.Keypoints[1].Value
            end

            if prop == "StrokeColor" then
                return inst.Color
            end

            if prop == "BackgroundColor3" and inst.BackgroundTransparency >= 0.95 then
                return nil
            end

            return inst[prop]
        end)

        return ok and value or nil
    end

    -- {nombre interno, propiedad que se vigila}
    local function watchProps(inst)
        local list = {}

        if inst:IsA("GuiObject") then
            list[#list + 1] = {"BackgroundColor3", "BackgroundColor3"}

            if inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
                list[#list + 1] = {"ImageColor3", "ImageColor3"}
            end

            if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
                list[#list + 1] = {"TextColor3", "TextColor3"}
            end
        elseif inst:IsA("UIStroke") then
            list[#list + 1] = {"StrokeColor", "Color"}
        elseif inst:IsA("UIGradient") then
            list[#list + 1] = {"GradientColor", "Color"}
        end

        return list
    end

    local function watchOne(inst)
        if prevYellow[inst] then return end

        local prev = {}
        prevYellow[inst] = prev

        for _, pair in ipairs(watchProps(inst)) do
            local prop, signal = pair[1], pair[2]
            local color = readOne(inst, prop)

            -- estado inicial: no dispara nada aunque ya sea amarillo
            prev[prop] = color ~= nil and isYellow(color)

            local ok, connection = pcall(function()
                return inst:GetPropertyChangedSignal(signal):Connect(function()
                    local current = readOne(inst, prop)
                    local yellow = current ~= nil and isYellow(current)
                    local was = prev[prop]

                    prev[prop] = yellow

                    -- solo el paso de "no amarillo" a "amarillo"
                    if yellow and not was and Settings.ParryEnabled then
                        pcall(onYellow, inst.Name .. "." .. prop)
                    end
                end)
            end)

            if ok then
                parryConns[#parryConns + 1] = connection
            end
        end
    end

    local function startWatching()
        stopWatching()
        refreshWatched()

        if not punchObj then return end

        for _, inst in ipairs(watched) do
            watchOne(inst)
        end

        -- elementos que el juego cree despues dentro del Punch
        parryConns[#parryConns + 1] = punchObj.DescendantAdded:Connect(function(d)
            watched[#watched + 1] = d
            watchOne(d)
        end)
    end

    setParry = function(value)
        Settings.ParryEnabled = value
        parryToken += 1

        stopWatching()
        stopLock()
        parryUntil = 0

        if value then
            local token = parryToken

            -- vigilante ligero: solo reconecta si el boton desaparece o no existe
            task.spawn(function()
                while Settings.ParryEnabled and parryToken == token do
                    if not punchObj or not punchObj.Parent or #parryConns == 0 then
                        pcall(startWatching)
                    end

                    task.wait(1.5)
                end
            end)
        end
    end

    -- pulsala justo cuando el Punch esta amarillo (tras un Block)
    inspectPunch = function()
        refreshWatched()

        print("===== BOTON PUNCH =====")

        if not punchObj then
            print("Punch -> NO encontrado")
            return
        end

        print("Punch ->", punchObj:GetFullName(), punchObj.ClassName)

        for _, inst in ipairs(watched) do
            for prop, color in pairs(readColors(inst)) do
                local h, s, v = Color3.toHSV(color)

                print(string.format(
                    "%s | %s | RGB %d,%d,%d | H %.2f S %.2f V %.2f | amarillo: %s",
                    inst:GetFullName(), prop,
                    math.floor(color.R * 255), math.floor(color.G * 255),
                    math.floor(color.B * 255), h, s, v, tostring(isYellow(color))
                ))
            end
        end

        print("=======================")
    end

    testParry = function()
        refreshWatched()
        onYellow("prueba manual")
    end
end


--==================================================
-- HERRAMIENTAS
--==================================================

local capturing = false

local function captureAnimations(seconds)
    if capturing then return end
    capturing = true
    notify("Captura de " .. seconds .. " s: deja que los killers ataquen.")
    print("===== CAPTURA ANIMACIONES KILLER =====")

    task.spawn(function()
        local prev = {}
        local finish = os.clock() + seconds

        while os.clock() < finish do
            local root = getMyRoot()
            local current = {}

            for _, killer in ipairs(getKillers()) do
                local killerRoot = killer:FindFirstChild("HumanoidRootPart")
                local humanoid = killer:FindFirstChildOfClass("Humanoid")
                local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")

                if animator then
                    for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
                        current[track] = true

                        if not prev[track] and isActionTrack(track) then
                            local animation = track.Animation
                            local distance = "?"
                            if root and killerRoot then
                                distance = math.floor((killerRoot.Position - root.Position).Magnitude)
                            end

                            print(killer.Name, "|",
                                animation and animation.Name or track.Name, "|",
                                animation and animation.AnimationId or "?", "|",
                                "largo:", string.format("%.2f", track.Length),
                                "| dist:", distance,
                                "| bloquea:", tostring(isAttackTrack(track)),
                                "| aprende:", learnReject(killer, track) or "posible M1 nuevo")
                        end
                    end
                end
            end

            prev = current
            task.wait()
        end

        print("===== FIN DE LA CAPTURA =====")
        notify("Captura terminada: mira la consola.")
        capturing = false
    end)
end

local function copyLearned()
    local lines = {}
    for id, name in pairs(Learned) do
        local hit = HitTimes[id]
        lines[#lines + 1] = id .. " = " .. name
            .. (hit and (" | impacto " .. hit .. " s") or "")
    end
    table.sort(lines)

    local text = #lines > 0 and table.concat(lines, "\n") or "(no hay M1 aprendidos)"
    print("===== M1 APRENDIDOS =====\n" .. text)

    if setclipboard then
        pcall(setclipboard, text)
        notify("IDs copiados al portapapeles.")
    else
        notify("IDs enviados a la consola.")
    end
end

local function clearLearned()
    for id in pairs(Learned) do
        Settings.AttackIds[id] = nil
        Learned[id] = nil
    end
    for id in pairs(HitTimes) do
        HitTimes[id] = nil
    end
    saveData()
    notify("M1 aprendidos borrados.")
end

--==================================================
-- UI OBSIDIAN
--==================================================

local Window = Library:CreateWindow({
    Title = "MINI PRUEBA BLOCK",
    Footer = "V1.4 | Auto Block + Parry",
    ToggleKeybind = Enum.KeyCode.RightControl,
    Center = true,
    AutoShow = true,
    NotifySide = "Right",
})

local Tab = Window:AddTab("Block", "shield")
local Main = Tab:AddLeftGroupbox("Auto Block")
local Timing = Tab:AddRightGroupbox("Timing y filtros")
local Tools = Tab:AddRightGroupbox("Herramientas")
local Parry = Tab:AddLeftGroupbox("Auto Parry")

Main:AddToggle("AutoBlock", {
    Text = "Auto Block",
    Tooltip = "Pulsa Block cuando un killer cercano empieza su golpe basico (M1).",
    Default = false,
    Callback = function(Value)
        Settings.BlockEnabled = Value
        warned = false
        refreshLoop()
    end,
})

Main:AddToggle("StrictM1", {
    Text = "Solo M1 (estricto)",
    Tooltip = "Bloquea unicamente animaciones M1 conocidas o aprendidas, y que duren lo que el M1 normal de ese killer. Ignora habilidades.",
    Default = Settings.StrictM1,
    Callback = function(Value) Settings.StrictM1 = Value end,
})

Main:AddToggle("LearnOnHit", {
    Text = "Aprender M1 al recibir golpe",
    Tooltip = "Apagado por defecto: una habilidad tambien te pega y se podria aprender como M1 por error.",
    Default = Settings.LearnOnHit,
    Callback = function(Value) Settings.LearnOnHit = Value end,
})

Main:AddToggle("LearnM1", {
    Text = "Aprender M1 de skins",
    Tooltip = "Aprende el M1 de skins nuevas al repetirse la animacion o al recibir un golpe. Se guarda en MiniBlock/Data.json.",
    Default = Settings.LearnEnabled,
    Callback = function(Value)
        Settings.LearnEnabled = Value
        refreshLoop()
    end,
})

Main:AddSlider("MaxM1Length", {
    Text = "Duracion maxima de un M1 (s)",
    Default = Settings.MaxM1Length, Min = 0.5, Max = 1.5, Rounding = 2,
    Callback = function(Value) Settings.MaxM1Length = Value end,
})

Main:AddSlider("BlockRange", {
    Text = "Distancia de reaccion (studs)",
    Default = Settings.BlockRange, Min = 5, Max = 15, Rounding = 0,
    Callback = function(Value) Settings.BlockRange = Value end,
})

Main:AddSlider("BlockDelay", {
    Text = "Reaccion del Block (s)",
    Default = Settings.BlockDelay, Min = 0, Max = 0.5, Rounding = 2,
    Callback = function(Value) Settings.BlockDelay = Value end,
})

Timing:AddToggle("PreciseTiming", {
    Text = "Timing de impacto (Perfect Block)",
    Tooltip = "Espera al momento del impacto y solo bloquea si el killer sigue con el golpe, cerca y mirandote. El tiempo de impacto se mide cuando te golpean.",
    Default = false,
    Callback = function(Value) Settings.PreciseTiming = Value end,
})

Timing:AddToggle("PingComp", {
    Text = "Compensar ping",
    Tooltip = "Adelanta el Block segun tu ping para que llegue al servidor a tiempo.",
    Default = Settings.PingComp,
    Callback = function(Value) Settings.PingComp = Value end,
})

Timing:AddSlider("BlockLead", {
    Text = "Adelanto sobre el impacto (s)",
    Default = Settings.BlockLead, Min = 0, Max = 0.3, Rounding = 2,
    Callback = function(Value) Settings.BlockLead = Value end,
})

Timing:AddToggle("FastAttacks", {
    Text = "Modo golpe rapido (c00lkidd...)",
    Tooltip = "Para M1 muy rapidos: no espera a que el killer te mire de frente y amplia un poco el rango, asi el Block sale al instante.",
    Default = Settings.FastAttacks,
    Callback = function(Value) Settings.FastAttacks = Value end,
})

Timing:AddToggle("LagComp", {
    Text = "Compensar lag (ping alto)",
    Tooltip = "Con ping alto ves al killer mas lejos y girando tarde. Amplia el rango y el angulo para que los filtros no retrasen el Block.",
    Default = Settings.LagComp,
    Callback = function(Value) Settings.LagComp = Value end,
})

Timing:AddToggle("FacingCheck", {
    Text = "Solo si el killer me mira",
    Default = Settings.FacingCheck,
    Callback = function(Value) Settings.FacingCheck = Value end,
})

Timing:AddToggle("WallCheck", {
    Text = "Ignorar si hay pared",
    Default = Settings.WallCheck,
    Callback = function(Value) Settings.WallCheck = Value end,
})

Parry:AddToggle("AutoParry", {
    Text = "Auto Parry",
    Tooltip = "Pulsa Punch solo cuando el boton Punch se pone amarillo (despues de un Block, tuyo o del Auto Block).",
    Default = false,
    Callback = function(Value) setParry(Value) end,
})

Parry:AddToggle("CamBodyLock", {
    Text = "Cam Lock + Body Lock",
    Tooltip = "Apunta camara y cuerpo al killer SOLO durante el parry. Fuera del parry no hace nada.",
    Default = false,
    Callback = function(Value) Settings.LockEnabled = Value end,
})

Parry:AddSlider("ParryDelay", {
    Text = "Retraso del Punch (s)",
    Default = Settings.ParryDelay, Min = 0, Max = 0.3, Rounding = 2,
    Callback = function(Value) Settings.ParryDelay = Value end,
})

Parry:AddSlider("LockTime", {
    Text = "Duracion del lock (s)",
    Default = Settings.LockTime, Min = 0.2, Max = 1, Rounding = 2,
    Callback = function(Value) Settings.LockTime = Value end,
})

Parry:AddSlider("LockSpeed", {
    Text = "Velocidad del giro",
    Default = Settings.LockSpeed, Min = 20, Max = 100, Rounding = 0,
    Callback = function(Value) Settings.LockSpeed = Value end,
})

Parry:AddSlider("LockRange", {
    Text = "Distancia maxima del killer (studs)",
    Default = Settings.LockRange, Min = 10, Max = 40, Rounding = 0,
    Callback = function(Value) Settings.LockRange = Value end,
})

Tools:AddToggle("DebugBlock", {
    Text = "Debug (consola)",
    Tooltip = "Imprime cada golpe detectado y por que se bloqueo o se descarto.",
    Default = false,
    Callback = function(Value) Settings.Debug = Value end,
})

Tools:AddButton({
    Text = "Inspeccionar Punch (colores)",
    Tooltip = "Pulsalo justo cuando el Punch este amarillo. Imprime los colores en la consola.",
    Func = function()
        inspectPunch()
        notify("Colores enviados a la consola.")
    end,
})

Tools:AddButton({
    Text = "Probar parry (manual)",
    Func = function() testParry() end,
})

Tools:AddButton({
    Text = "Capturar animaciones de killer (30 s)",
    Func = function() captureAnimations(30) end,
})

Tools:AddButton({
    Text = "Copiar M1 aprendidos",
    Func = copyLearned,
})

Tools:AddButton({
    Text = "Borrar M1 aprendidos",
    Func = clearLearned,
})

Tools:AddButton({
    Text = "Descargar script (Unload)",
    Func = function() Library:Unload() end,
})

pcall(function()
    Library:OnUnload(function()
        Settings.BlockEnabled = false
        Settings.LearnEnabled = false
        Settings.LockEnabled = false
        setParry(false)
        refreshLoop()
        if healthConn then healthConn:Disconnect() end
        if charConn then charConn:Disconnect() end
    end)
end)

refreshLoop()
print("MINI PRUEBA BLOCK V1.4 cargada.")
notify("Mini prueba block cargada.")
