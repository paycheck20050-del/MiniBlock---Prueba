-- MINI PRUEBA V0.12: parte 1 de 6 (pegar y ejecutar en orden)
writefile("MiniFarmBlock.lua", [==[
--==================================================
-- MINI PRUEBA V0.12: FARM REGALOS + AUTO BLOCK + AUTO PARRY
-- Auto Block reescrito. Script independiente.
--==================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer

local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"

local success, Library = pcall(function()
    return loadstring(game:HttpGet(repo .. "Library.lua"))()
end)

if not success or not Library then
    warn("MINI: No se pudo cargar Obsidian.")
    return
end

local function notify(text)
    Library:Notify({
        Title = "MINI PRUEBA",
        Description = text,
        Time = 3,
    })
end

local Settings = {
    FarmEnabled = false,
    BlockEnabled = false,
    ParryEnabled = false,
    SlateEnabled = false, -- Auto Slateskin Potion (Noob)
    SlateInterval = 2,    -- segundos entre intentos de beber la pocion
    Debug = false,       -- imprime por que se bloquea o se descarta

    -- Farm Regalos
    FarmSettle = 0.1,    -- espera tras teletransportarte
    FarmWait = 0.25,     -- espera tras interactuar
    FarmTries = 2,       -- intentos por regalo
    FarmRescan = 3,      -- segundos de espera si no hay regalos
    FarmHeight = 2,      -- studs por encima del regalo

    -- Auto Block
    BlockRange = 15,     -- distancia maxima del killer (5 a 15)
    BlockDelay = 0,      -- segundos entre detectar el golpe y pulsar Block
    BlockGuard = 0.5,    -- minimo entre dos pulsaciones del mismo boton
    DetectWindow = 0.35, -- segundos desde que empieza el golpe en los que
                         -- se sigue comprobando rango / direccion / pared
    WallCheck = true,    -- no bloquea si hay una pared entre los dos
    AntiBait = false,    -- espera al momento del impacto y descarta fintas
    BaitDefaultHit = 0.25, -- impacto (s) si aun no se conoce el de ese golpe
    BlockLead = 0.1,     -- Anti-bait: pulsa Block esto antes del impacto

    -- Auto Parry
    ParryDelay = 0.1,    -- segundos entre el Block y el Punch
    ParryLockTime = 0.6, -- segundos que apunta camara/cuerpo tras el Block
    LockSpeed = 60,      -- velocidad del giro del cuerpo
    LockPrediction = 0.08, -- adelanto (s) al apuntar al killer

    -- IDs de animaciones de M1 (salen en la captura de la consola)
    AttackIds = {
        ["rbxassetid://18885909645"] = true,     -- c00lkidd (0.37 s)
        ["rbxassetid://126830014841198"] = true, -- Slasher (0.75 s)
        ["rbxassetid://105458270463374"] = true, -- John Doe (0.93 s)
        ["rbxassetid://83829782357897"] = true,  -- 1x1x1x1 (0.90 s)
        ["rbxassetid://106538427162796"] = true, -- Noli (0.92 s)
        ["rbxassetid://122709416391891"] = true, -- Sixer (0.92 s)
        ["rbxassetid://88451353906104"] = true,  -- Nosferatu (0.97 s)
        ["rbxassetid://123172382755876"] = true, -- Azure (0.92 s)
    },

    -- animaciones que NO son M1 (habilidades capturadas)
    IgnoreIds = {
        ["rbxassetid://18885919947"] = true,    -- c00lkidd (0.77 s)
        ["rbxassetid://85591573377728"] = true, -- Slasher (1.13 s)
    },

    -- Aprender el M1 de skins con animaciones nuevas
    LearnEnabled = true,
    LearnUses = 2,         -- veces que se repite la animacion...
    LearnWindow = 12,      -- ...dentro de estos segundos
    LearnTolerance = 0.2,  -- diferencia permitida con la duracion del M1 normal
    LearnOnHit = true,     -- tambien aprende cuando te golpean

    -- duracion del M1 normal de cada killer (nombre sin espacios, minusculas)
    M1Length = {
        ["c00lkidd"] = 0.37,
        ["slasher"] = 0.75,
        ["johndoe"] = 0.93,
        ["1x1x1x1"] = 0.90,
        ["noli"] = 0.92,
        ["sixer"] = 0.92,
        ["nosferatu"] = 0.97,
        ["azure"] = 0.92,
    },
}

local GiftKeywords = {"gift", "present", "regalo"}

-- si el objeto se llama asi NO es un regalo
local GiftIgnore = {"wall", "pared", "spawn", "location", "marker", "point"}

-- nombres del golpe basico (M1)
local AttackWords = {
    "slash", "punch", "stab", "attack", "m1", "swing", "strike",
    "claw", "bite", "chop", "basic",
}

-- habilidades y animaciones que NO son el M1
local IgnoreWords = {
    "idle", "walk", "run", "sprint", "jump", "fall", "climb",
    "stun", "hurt", "death", "emote", "dance", "spawn", "intro",
    "victory", "taunt",
    "behead", "gashing", "raging", "infection", "entangle", "charge",
    "dash", "trap", "footprint", "404", "mass", "eye", "rejuvenate",
}

-- estado
local farmToken = 0
local blockConn = nil
local trackState = setmetatable({}, {__mode = "k"})
local abilityButtons = {}
local lastPress = {}
local pressing = {}
local blockWarned = {}
local hookedButton = nil
local hookConns = {}
local OwnHooks = {}
local lastHook = 0
local useLog = {}
local parryUntil = 0
local parryTarget = nil

--==================================================
-- DATOS GUARDADOS (M1 aprendidos y momento del impacto)
--==================================================

local DataFolder = "MiniBlock"
local DataFile = DataFolder .. "/Data.json"
local Learned = {}   -- [id] = nombre del killer
local HitTimes = {}  -- [id] = segundos hasta el impacto

local function saveData()
    pcall(function()
        if makefolder and isfolder and not isfolder(DataFolder) then
            makefolder(DataFolder)
        end

        writefile(DataFile, HttpService:JSONEncode({
            M1 = Learned,
            Hit = HitTimes,
        }))
    end)
end
--

local function loadData()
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
end

loadData()

--==================================================
-- UTILIDADES
--==================================================

local function normalize(text)
    return (string.lower(tostring(text)):gsub("[^%w]", ""))
end
--

local KillerKeys = {"Character", "CharacterName", "Role", "Class", "Killer"}

-- nombre normalizado del killer (modelo + atributos)
local function killerKey(killer)
    local text = normalize(killer.Name)

    for _, key in ipairs(KillerKeys) do
        local value = killer:GetAttribute(key)

        if type(value) == "string" then
            text = text .. " " .. normalize(value)
        end
    end

    return text
end
--

local function getMyRoot()
    local character = LocalPlayer.Character

    return character and character:FindFirstChild("HumanoidRootPart")
end
--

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
--

-- killer vivo mas cercano dentro del rango (+3 de margen)
local function nearestKillerRoot()
    local root = getMyRoot()

    if not root then
        return nil
    end

    local best = nil
    local bestDistance = Settings.BlockRange + 3

    for _, killer in ipairs(getKillers()) do
        local killerRoot = killer:FindFirstChild("HumanoidRootPart")
        local humanoid = killer:FindFirstChildOfClass("Humanoid")

        if killerRoot and (not humanoid or humanoid.Health > 0) then
            local distance = (killerRoot.Position - root.Position).Magnitude

            if distance <= bestDistance then
                bestDistance = distance
                best = killerRoot
            end
        end
    end

    return best
end
]==])
print("Parte 1 de 6 guardada")
-- MINI PRUEBA V0.12: parte 2 de 6 (pegar y ejecutar en orden)
appendfile("MiniFarmBlock.lua", [==[

--==================================================
-- BUSCAR REGALOS (solo partida: Workspace.Map.Ingame)
--==================================================

local function nameMatches(text, keywords)
    text = string.lower(text)

    for _, keyword in ipairs(keywords) do
        if string.find(text, keyword, 1, true) then
            return true
        end
    end

    return false
end
--

local function isInsideCharacter(object)
    local model = object:FindFirstAncestorWhichIsA("Model")

    while model do
        if model:FindFirstChildOfClass("Humanoid") then
            return true
        end

        model = model:FindFirstAncestorWhichIsA("Model")
    end

    return false
end
--

local function getRootPart(object)
    if object:IsA("BasePart") then
        return object
    end

    if object:IsA("Model") then
        return object.PrimaryPart
            or object:FindFirstChildWhichIsA("BasePart", true)
    end

    return object:FindFirstChildWhichIsA("BasePart", true)
end
--

-- texto del prompt + nombre de sus padres cercanos
local function promptText(prompt)
    local text = prompt.ActionText .. " " .. prompt.ObjectText
        .. " " .. prompt.Name

    local parent = prompt.Parent

    for _ = 1, 4 do
        if not parent or parent == Workspace then
            break
        end

        text = text .. " " .. parent.Name
        parent = parent.Parent
    end

    return text
end
--

local function hasGiftAncestor(object, stopAt)
    local parent = object.Parent

    while parent and parent ~= stopAt do
        if nameMatches(parent.Name, GiftKeywords) then
            return true
        end

        parent = parent.Parent
    end

    return false
end
--

-- un regalo real se puede recoger: prompt activo o ClickDetector
local function hasInteraction(object)
    for _, d in ipairs(object:GetDescendants()) do
        if (d:IsA("ProximityPrompt") and d.Enabled)
            or d:IsA("ClickDetector") then
            return true
        end
    end

    return false
end
--

local function findGifts()
    local items = {}
    local map = Workspace:FindFirstChild("Map")
    local ingame = map and map:FindFirstChild("Ingame")

    -- sin carpeta Ingame = lobby, no hay regalos de partida
    if not ingame then
        return items
    end

    local function add(object, root, prompt)
        if not root then
            return
        end

        if nameMatches(object.Name, GiftIgnore)
            or nameMatches(root.Name, GiftIgnore)
            or (object.Parent and nameMatches(object.Parent.Name, GiftIgnore)) then
            return
        end

        for _, other in ipairs(items) do
            if (other.Root.Position - root.Position).Magnitude < 2 then
                return
            end
        end

        items[#items + 1] = {Object = object, Root = root, Prompt = prompt}
    end

    local count = 0

    for _, object in ipairs(ingame:GetDescendants()) do
        count += 1

        if count % 250 == 0 then
            task.wait()
        end

        if object.Parent then
            if object:IsA("ProximityPrompt") then
                if object.Enabled
                    and nameMatches(promptText(object), GiftKeywords)
                    and not isInsideCharacter(object) then
                    local part = object.Parent

                    if part and part:IsA("Attachment") then
                        part = part.Parent
                    end

                    local root = nil

                    if part and part:IsA("BasePart") then
                        root = part
                    else
                        local model = object:FindFirstAncestorWhichIsA("Model")
                        root = model and getRootPart(model)
                    end

                    add(object, root, object)
                end
            elseif (object:IsA("Model") or object:IsA("BasePart"))
                and nameMatches(object.Name, GiftKeywords)
                and not hasGiftAncestor(object, ingame)
                and not isInsideCharacter(object)
                and hasInteraction(object) then
                add(
                    object,
                    getRootPart(object),
                    object:FindFirstChildWhichIsA("ProximityPrompt", true)
                )
            end
        end
    end

    return items
end

--==================================================
-- FARM REGALOS
--==================================================

local function interactGift(item, root)
    local prompt = item.Prompt

    if prompt then
        pcall(function()
            prompt.HoldDuration = 0
            prompt.RequiresLineOfSight = false
            prompt.MaxActivationDistance = math.max(prompt.MaxActivationDistance, 20)
        end)

        if fireproximityprompt then
            pcall(fireproximityprompt, prompt)
        else
            pcall(function()
                prompt:InputHoldBegin()
                task.wait()
                prompt:InputHoldEnd()
            end)
        end
    end

    local click = item.Object:FindFirstChildWhichIsA("ClickDetector", true)

    if click and fireclickdetector then
        pcall(fireclickdetector, click)
    end

    if firetouchinterest then
        pcall(function()
            firetouchinterest(root, item.Root, 0)
            firetouchinterest(root, item.Root, 1)
        end)
    end
end
--

local function giftGone(item)
    if not item.Object.Parent or not item.Root.Parent then
        return true
    end

    local prompt = item.Prompt

    if prompt and (not prompt.Parent or not prompt.Enabled) then
        return true
    end

    return false
end
--

local function collectGift(item, token)
    for _ = 1, Settings.FarmTries do
        if not (Settings.FarmEnabled and farmToken == token) then
            return false
        end

        if giftGone(item) then
            return true
        end

        local root = getMyRoot()

        if not root then
            return false
        end

        root.AssemblyLinearVelocity = Vector3.zero
        root.CFrame = item.Root.CFrame * CFrame.new(0, Settings.FarmHeight, 0)

        task.wait(Settings.FarmSettle)
        interactGift(item, root)
        task.wait(Settings.FarmWait)

        if giftGone(item) then
            return true
        end
    end

    return false
end
--

local function farmLoop(token)
    while Settings.FarmEnabled and farmToken == token do
        local ok, items = pcall(findGifts)
        local root = getMyRoot()

        if not ok or #items == 0 or not root then
            task.wait(Settings.FarmRescan)
        else
            local start = root.Position

            table.sort(items, function(a, b)
                return (a.Root.Position - start).Magnitude
                    < (b.Root.Position - start).Magnitude
            end)

            for _, item in ipairs(items) do
                if not (Settings.FarmEnabled and farmToken == token) then
                    break
                end

                pcall(collectGift, item, token)
            end
        end

        task.wait()
    end
end
--

local function setFarm(value)
    Settings.FarmEnabled = value
    farmToken += 1

    if value then
        task.spawn(farmLoop, farmToken)
    end
end
]==])
print("Parte 2 de 6 guardada")
-- MINI PRUEBA V0.12: parte 3 de 6 (pegar y ejecutar en orden)
appendfile("MiniFarmBlock.lua", [==[

--==================================================
-- PULSAR BOTONES (Block / Punch)
--==================================================

local function guiTarget(button)
    if button:IsA("GuiButton") then
        return button
    end

    return button:FindFirstChildWhichIsA("GuiButton", true) or button
end
--

local function findAbilityButton(word)
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")

    if not playerGui then
        return nil
    end

    local best = nil
    local bestScore = 0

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
                best = d
                bestScore = score
            end
        end
    end

    return best
end
--

local function fakeInput(button, state)
    local pos = button.AbsolutePosition + button.AbsoluteSize / 2

    return {
        UserInputType = Enum.UserInputType.Touch,
        UserInputState = state,
        KeyCode = Enum.KeyCode.Unknown,
        Position = Vector3.new(pos.X, pos.Y, 0),
        Delta = Vector3.zero,
    }
end
--

-- dispara las conexiones de una senal; devuelve cuantas son DEL JUEGO
-- (no cuenta las que puso este script en el boton Block)
local function fireSignal(button, name, ...)
    local fired = 0
    local args = table.pack(...)

    pcall(function()
        local signal = button[name]

        if getconnections then
            for _, connection in ipairs(getconnections(signal)) do
                pcall(connection.Fire, connection, table.unpack(args, 1, args.n))
                fired += 1
            end
        elseif firesignal then
            firesignal(signal, table.unpack(args, 1, args.n))
            fired += 1
        end
    end)

    if button == hookedButton and OwnHooks[name] then
        fired = math.max(fired - OwnHooks[name], 0)
    end

    return fired
end
--

-- antes disparaba 4 senales a la vez (podia activar la habilidad varias
-- veces). Ahora usa solo la primera que tenga conexiones del juego.
local function pressButton(target)
    local button = guiTarget(target)

    if fireSignal(button, "Activated") > 0 then
        return "Activated"
    end

    if fireSignal(button, "MouseButton1Click") > 0 then
        return "MouseButton1Click"
    end

    if fireSignal(button, "MouseButton1Down") > 0 then
        fireSignal(button, "MouseButton1Up")

        return "MouseButton1Down"
    end

    if fireSignal(button, "InputBegan", fakeInput(button, Enum.UserInputState.Begin)) > 0 then
        task.wait()
        fireSignal(button, "InputEnded", fakeInput(button, Enum.UserInputState.End))

        return "InputBegan"
    end

    -- respaldo: toque (celular) o clic (PC) simulado en el centro del boton
    pcall(function()
        local vim = game:GetService("VirtualInputManager")
        local inset = game:GetService("GuiService"):GetGuiInset()
        local pos = button.AbsolutePosition + button.AbsoluteSize / 2
        local x = pos.X
        local y = pos.Y + inset.Y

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
--

local function runPress(word, button)
    pressing[word] = true

    local ok, method = pcall(pressButton, button)

    if Settings.Debug then
        print("[BLOCK] " .. word .. " pulsado via",
            ok and method or ("error: " .. tostring(method)))
    end

    task.delay(0.25, function()
        pressing[word] = nil
    end)
end
--

local function pressAbility(word, label, wait)
    local now = os.clock()

    if now - (lastPress[word] or 0) < Settings.BlockGuard then
        return false
    end

    local button = abilityButtons[word]

    if not button or not button.Parent then
        button = findAbilityButton(word)
        abilityButtons[word] = button
    end

    if not button then
        if not blockWarned[word] then
            blockWarned[word] = true
            notify("No se encontro el boton " .. label .. ".")
        end

        return false
    end

    lastPress[word] = now

    if wait <= 0 then
        task.spawn(runPress, word, button)
    else
        task.delay(wait, runPress, word, button)
    end

    return true
end
--

-- tras un Block: pulsa Punch y mantiene camara/cuerpo apuntando al killer
local function startParry(killerRoot, blockWait)
    if not Settings.ParryEnabled then
        return
    end

    local punchWait = blockWait + Settings.ParryDelay

    parryTarget = killerRoot
    parryUntil = os.clock() + punchWait + Settings.ParryLockTime

    pressAbility("punch", "Punch (parry)", punchWait)
end
--

local function unhookBlockButton()
    for _, connection in ipairs(hookConns) do
        pcall(function()
            connection:Disconnect()
        end)
    end

    hookConns = {}
    hookedButton = nil

    for key in pairs(OwnHooks) do
        OwnHooks[key] = nil
    end
end
--

-- detecta cuando TU pulsas Block a mano para hacer el parry solo
local function hookBlockButton()
    local button = abilityButtons.block

    if not button or not button.Parent then
        button = findAbilityButton("block")
        abilityButtons.block = button
    end

    if not button then
        return
    end

    local target = guiTarget(button)

    if target == hookedButton then
        return
    end

    unhookBlockButton()
    hookedButton = target

    local function onPress()
        -- ignora las pulsaciones que hace este mismo script
        if pressing.block or not Settings.ParryEnabled then
            return
        end

        startParry(nearestKillerRoot(), 0)
    end

    pcall(function()
        hookConns[#hookConns + 1] = target.Activated:Connect(onPress)
        OwnHooks.Activated = (OwnHooks.Activated or 0) + 1
    end)

    pcall(function()
        hookConns[#hookConns + 1] = target.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1 then
                onPress()
            end
        end)

        OwnHooks.InputBegan = (OwnHooks.InputBegan or 0) + 1
    end)
end
--

-- imprime que senales usa el juego en los botones Block y Punch
local function inspectButtons()
    print("===== BOTONES Block / Punch =====")

    for _, word in ipairs({"block", "punch"}) do
        local button = findAbilityButton(word)

        if not button then
            print(word, "-> NO encontrado")
        else
            local target = guiTarget(button)

            print(word, "->", button:GetFullName(), button.ClassName,
                "visible:", tostring(button.Visible))

            for _, name in ipairs({
                "Activated", "MouseButton1Click", "MouseButton1Down",
                "MouseButton1Up", "InputBegan", "InputEnded", "TouchTap",
            }) do
                local count = "?"

                pcall(function()
                    count = #getconnections(target[name])
                end)

                print("    " .. name, count)
            end
        end
    end

    print("=================================")
end
]==])
print("Parte 3 de 6 guardada")
-- MINI PRUEBA V0.12: parte 4 de 6 (pegar y ejecutar en orden)
appendfile("MiniFarmBlock.lua", [==[

--==================================================
-- DETECCION DE ATAQUE (M1)
--==================================================

-- ataque = solo el golpe basico (M1): por ID conocido/aprendido o por nombre
local function isAttackTrack(track)
    local priority = track.Priority

    if priority == Enum.AnimationPriority.Core
        or priority == Enum.AnimationPriority.Idle
        or priority == Enum.AnimationPriority.Movement then
        return false
    end

    if track.Looped then
        return false
    end

    local animation = track.Animation

    if animation then
        if Settings.IgnoreIds[animation.AnimationId] then
            return false
        end

        if Settings.AttackIds[animation.AnimationId] then
            return true
        end
    end

    local text = string.lower(
        (animation and animation.Name or "") .. " " .. track.Name
    )

    for _, word in ipairs(IgnoreWords) do
        if string.find(text, word, 1, true) then
            return false
        end
    end

    for _, word in ipairs(AttackWords) do
        if string.find(text, word, 1, true) then
            return true
        end
    end

    return false
end
--

-- el killer tiene que estar mirando hacia ti
local function isFacing(killerRoot, myRoot)
    local direction = myRoot.Position - killerRoot.Position
    direction = Vector3.new(direction.X, 0, direction.Z)

    if direction.Magnitude < 0.1 then
        return true
    end

    return killerRoot.CFrame.LookVector:Dot(direction.Unit) > 0.2
end
--

local RayParams = RaycastParams.new()
RayParams.FilterType = Enum.RaycastFilterType.Exclude
RayParams.RespectCanCollide = true

-- true si hay una pared/estructura entre tu y el killer
local function wallBetween(myRoot, killerRoot)
    local ignore = {}
    local playersFolder = Workspace:FindFirstChild("Players")

    if LocalPlayer.Character then
        ignore[#ignore + 1] = LocalPlayer.Character
    end

    if playersFolder then
        ignore[#ignore + 1] = playersFolder
    end

    RayParams.FilterDescendantsInstances = ignore

    local result = Workspace:Raycast(
        myRoot.Position,
        killerRoot.Position - myRoot.Position,
        RayParams
    )

    return result ~= nil
end
--

-- distancia + direccion + pared; devuelve ok y el motivo si falla
local function checkAttack(killerRoot, myRoot)
    local distance = (killerRoot.Position - myRoot.Position).Magnitude

    if distance > Settings.BlockRange then
        return false, string.format("lejos (%.1f studs)", distance)
    end

    if not isFacing(killerRoot, myRoot) then
        return false, "no te mira"
    end

    if Settings.WallCheck and wallBetween(myRoot, killerRoot) then
        return false, "hay pared"
    end

    return true
end

--==================================================
-- APRENDER M1 DE SKINS
--==================================================

-- duracion del M1 normal de este killer; si no se conoce el nombre,
-- vale la de cualquier M1 conocido que dure casi lo mismo
local function m1Reference(killer, duration)
    local key = killerKey(killer)

    for name, length in pairs(Settings.M1Length) do
        if string.find(key, name, 1, true) then
            return length
        end
    end

    for _, length in pairs(Settings.M1Length) do
        if math.abs(duration - length) <= Settings.LearnTolerance then
            return length
        end
    end

    return nil
end
--

-- nil = podria ser un M1 nuevo; si no, el motivo por el que no se aprende
local function learnReject(killer, track)
    local animation = track.Animation
    local id = animation and animation.AnimationId

    if not id then
        return "sin ID"
    end

    if Settings.AttackIds[id] then
        return "ya es M1"
    end

    if Settings.IgnoreIds[id] then
        return "ignorada (habilidad)"
    end

    local priority = track.Priority

    if priority == Enum.AnimationPriority.Core
        or priority == Enum.AnimationPriority.Idle
        or priority == Enum.AnimationPriority.Movement then
        return "prioridad"
    end

    if track.Looped then
        return "bucle"
    end

    local duration = track.Length / math.max(track.Speed, 0.01)
    local reference = m1Reference(killer, duration)

    if not reference then
        return "sin M1 de referencia"
    end

    if math.abs(duration - reference) > Settings.LearnTolerance then
        return string.format("dura %.2f y su M1 %.2f", duration, reference)
    end

    local text = string.lower(animation.Name .. " " .. track.Name)

    for _, word in ipairs(IgnoreWords) do
        if string.find(text, word, 1, true) then
            return "nombre ignorado"
        end
    end

    return nil
end
--

local function learnM1(id, killerName, how)
    Settings.AttackIds[id] = true
    Learned[id] = killerName
    saveData()

    print("M1 APRENDIDO (" .. how .. "):", killerName, "|", id)
    notify("M1 aprendido: " .. killerName)
end
--

-- cuenta las veces que un killer repite una animacion desconocida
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
--

-- se llama cada vez que EMPIEZA una animacion de accion de un killer
local function onPlayStart(killer, track, st)
    if Settings.Debug then
        local animation = track.Animation

        print("[BLOCK] anim:", killer.Name, "|",
            animation and animation.AnimationId or "?", "| largo:",
            string.format("%.2f", track.Length), "| M1:", tostring(st.attack))
    end

    if Settings.LearnEnabled and not st.attack then
        countUse(killer, track, st)
    end
end

--==================================================
-- GOLPE RECIBIDO: aprende el M1 y mide cuando pega
--==================================================

local lastHitLog = 0

local function onDamaged(drop)
    local now = os.clock()

    if now - lastHitLog < 0.3 then
        return
    end

    local root = getMyRoot()

    if not root then
        return
    end

    -- animacion de killer mas cercana que acaba de empezar
    local best = nil
    local bestDistance = math.huge

    for track, st in pairs(trackState) do
        local killerRoot = st.killer
            and st.killer:FindFirstChild("HumanoidRootPart")

        if killerRoot and track.IsPlaying and now - st.started <= 1.4 then
            local distance = (killerRoot.Position - root.Position).Magnitude
            local candidate = st.attack

            if not candidate then
                candidate = learnReject(st.killer, track) == nil
            end

            if candidate
                and distance <= Settings.BlockRange + 6
                and distance < bestDistance then
                best = track
                bestDistance = distance
            end
        end
    end

    if not best then
        return
    end

    local st = trackState[best]
    local animation = best.Animation
    local id = animation and animation.AnimationId

    if not id then
        return
    end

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

    -- promedio de los impactos medidos de esta animacion
    local old = HitTimes[id]
    local value = old and (old + hitAt) / 2 or hitAt

    HitTimes[id] = math.floor(value * 100 + 0.5) / 100
    saveData()
end
]==])
print("Parte 4 de 6 guardada")
-- MINI PRUEBA V0.12: parte 5 de 6 (pegar y ejecutar en orden)
appendfile("MiniFarmBlock.lua", [==[

--==================================================
-- AUTO BLOCK (motor)
--==================================================

local function triggerBlock(killerRoot, wait)
    wait = math.clamp(wait, 0, 0.5)

    if pressAbility("block", "Block (Guest 1337)", wait) then
        startParry(killerRoot, wait)
    end
end
--

-- Anti-bait: no pulsa al empezar el golpe, espera al momento del impacto
-- y solo bloquea si la animacion sigue y el killer sigue cerca y mirandote
local function scheduleAntiBait(killerRoot, track, st)
    st.handled = true

    local animation = track.Animation
    local hit = (animation and HitTimes[animation.AnimationId])
        or Settings.BaitDefaultHit
    local elapsed = os.clock() - st.started
    local wait = math.max(hit - Settings.BlockLead - elapsed, 0)

    task.delay(wait, function()
        if not Settings.BlockEnabled then
            return
        end

        if not track.IsPlaying then
            if Settings.Debug then
                print("[BLOCK] finta: el killer cancelo el golpe")
            end

            return
        end

        local root = getMyRoot()

        if not root or not killerRoot.Parent then
            return
        end

        local ok, reason = checkAttack(killerRoot, root)

        if not ok then
            if Settings.Debug then
                print("[BLOCK] finta descartada:", reason)
            end

            return
        end

        triggerBlock(killerRoot, 0)
    end)
end
--

local function isActionTrack(track)
    local priority = track.Priority

    return not track.Looped
        and priority ~= Enum.AnimationPriority.Core
        and priority ~= Enum.AnimationPriority.Idle
        and priority ~= Enum.AnimationPriority.Movement
end
--

local function evaluateAttack(killerRoot, track, st, root, now)
    if now - st.started <= Settings.DetectWindow then
        if Settings.AntiBait then
            scheduleAntiBait(killerRoot, track, st)

            return
        end

        local ok, reason = checkAttack(killerRoot, root)

        if ok then
            st.handled = true

            if Settings.Debug then
                print("[BLOCK] golpe detectado:", st.killer.Name)
            end

            triggerBlock(killerRoot, Settings.BlockDelay)
        else
            st.reason = reason
        end
    elseif not st.reported then
        st.reported = true

        if Settings.Debug then
            print("[BLOCK] sin bloquear:", st.killer.Name, "|",
                st.reason or "?")
        end
    end
end
--

local function blockStep()
    local now = os.clock()

    if Settings.ParryEnabled and now - lastHook > 1 then
        lastHook = now
        pcall(hookBlockButton)
    end

    local root = getMyRoot()

    if not root then
        return
    end

    local seen = {}

    for _, killer in ipairs(getKillers()) do
        local killerRoot = killer:FindFirstChild("HumanoidRootPart")
        local humanoid = killer:FindFirstChildOfClass("Humanoid")
        local animator = humanoid
            and humanoid:FindFirstChildOfClass("Animator")

        if killerRoot and animator then
            for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
                if isActionTrack(track) then
                    seen[track] = true

                    local position = track.TimePosition
                    local st = trackState[track]

                    -- animacion nueva, o la misma repetida (el tiempo vuelve a 0)
                    if not st or position < st.position - 0.1 then
                        st = {
                            started = now - position,
                            position = position,
                            killer = killer,
                            handled = false,
                            reported = false,
                            attack = isAttackTrack(track),
                        }

                        trackState[track] = st
                        onPlayStart(killer, track, st)
                    end

                    st.position = position

                    if st.attack and Settings.BlockEnabled and not st.handled then
                        evaluateAttack(killerRoot, track, st, root, now)
                    end
                end
            end
        end
    end

    for track in pairs(trackState) do
        if not seen[track] then
            trackState[track] = nil
        end
    end
end
--

local function refreshBlockLoop()
    useLog = {}

    for track in pairs(trackState) do
        trackState[track] = nil
    end

    if blockConn then
        blockConn:Disconnect()
        blockConn = nil
    end

    if Settings.BlockEnabled or Settings.ParryEnabled
        or Settings.LearnEnabled then
        blockConn = RunService.Heartbeat:Connect(function()
            pcall(blockStep)
        end)
    end
end
--

local function setBlock(value)
    Settings.BlockEnabled = value
    blockWarned = {}
    refreshBlockLoop()
end

--==================================================
-- AUTO PARRY (camara + cuerpo hacia el killer, solo tras un Block)
--==================================================

local lockLast = os.clock()
local lockActive = false

local function parryLockStep()
    local now = os.clock()
    local dt = math.clamp(now - lockLast, 0, 0.1)
    lockLast = now

    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local humanoid = character
        and character:FindFirstChildOfClass("Humanoid")

    if not root or not humanoid then
        return
    end

    if now > parryUntil then
        if lockActive then
            lockActive = false
            humanoid.AutoRotate = true
        end

        return
    end

    local target = parryTarget

    if not target or not target.Parent then
        target = nearestKillerRoot()
    end

    if not target then
        return
    end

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
--

local function setParry(value)
    Settings.ParryEnabled = value
    blockWarned = {}

    pcall(function()
        RunService:UnbindFromRenderStep("MiniParryLock")
    end)

    if value then
        pcall(function()
            RunService:BindToRenderStep(
                "MiniParryLock",
                Enum.RenderPriority.Last.Value + 1,
                parryLockStep
            )
        end)
    else
        unhookBlockButton()
        parryUntil = 0
        lockActive = false

        local character = LocalPlayer.Character
        local humanoid = character
            and character:FindFirstChildOfClass("Humanoid")

        if humanoid then
            humanoid.AutoRotate = true
        end
    end

    refreshBlockLoop()
end

--==================================================
-- AUTO SLATESKIN (Noob)
--==================================================

local slateToken = 0

-- intenta beber la Slateskin Potion en bucle; si esta en cooldown el
-- juego ignora la pulsacion, asi que se usa siempre que este disponible
local function slateLoop(token)
    while Settings.SlateEnabled and slateToken == token do
        if getMyRoot() then
            pcall(pressAbility, "slateskin", "Slateskin Potion", 0)
        end

        task.wait(Settings.SlateInterval)
    end
end
--

local function setSlate(value)
    Settings.SlateEnabled = value
    slateToken += 1
    blockWarned.slateskin = nil

    if value then
        task.spawn(slateLoop, slateToken)
    end
end

--==================================================
-- VIGILAR TU VIDA (golpes recibidos)
--==================================================

local healthConn = nil
local charConn = nil
local lastHealth = 0

local function watchHealth(character)
    if healthConn then
        healthConn:Disconnect()
        healthConn = nil
    end

    local humanoid = character:WaitForChild("Humanoid", 10)

    if not humanoid then
        return
    end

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
]==])
print("Parte 5 de 6 guardada")
-- MINI PRUEBA V0.12: parte 6 de 6 (pegar y ejecutar en orden)
appendfile("MiniFarmBlock.lua", [==[

--==================================================
-- HERRAMIENTAS (captura, copiar y borrar IDs)
--==================================================

local capturing = false

-- imprime las animaciones de accion de los killers y si se bloquearian
local function captureAnimations(seconds)
    if capturing then
        return
    end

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
                local animator = humanoid
                    and humanoid:FindFirstChildOfClass("Animator")

                if animator then
                    for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
                        current[track] = true

                        if not prev[track] and isActionTrack(track) then
                            local animation = track.Animation
                            local distance = "?"

                            if root and killerRoot then
                                distance = math.floor(
                                    (killerRoot.Position - root.Position).Magnitude
                                )
                            end

                            print(
                                killer.Name, "|",
                                animation and animation.Name or track.Name, "|",
                                animation and animation.AnimationId or "?", "|",
                                tostring(track.Priority), "| largo:",
                                string.format("%.2f", track.Length), "| dist:",
                                distance, "| bloquea:",
                                tostring(isAttackTrack(track)), "| aprende:",
                                learnReject(killer, track) or "posible M1 nuevo"
                            )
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
--

local function copyLearned()
    local lines = {}

    for id, name in pairs(Learned) do
        local hit = HitTimes[id]

        lines[#lines + 1] = id .. " = " .. name
            .. (hit and (" | impacto " .. hit .. " s") or "")
    end

    table.sort(lines)

    local text = #lines > 0
        and table.concat(lines, "\n")
        or "(no hay M1 aprendidos)"

    print("===== M1 APRENDIDOS =====\n" .. text)

    if setclipboard then
        pcall(setclipboard, text)
        notify("IDs copiados al portapapeles.")
    else
        notify("IDs enviados a la consola.")
    end
end
--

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
    Title = "MINI PRUEBA",
    Footer = "V0.12 | Farm + Auto Block + Auto Parry",
    ToggleKeybind = Enum.KeyCode.RightControl,
    Center = true,
    AutoShow = true,
    NotifySide = "Right",
})

local AutoTab = Window:AddTab("Auto", "shield")
local FarmGroup = AutoTab:AddLeftGroupbox("Farm")
local BlockGroup = AutoTab:AddRightGroupbox("Defensa")
local ToolsGroup = AutoTab:AddLeftGroupbox("Herramientas")

FarmGroup:AddToggle("FarmGifts", {
    Text = "Farm Regalos (Riesgo de ban ⚠️)",
    Tooltip = "Te teletransporta a cada regalo de la partida e interactua al instante. Te quedas donde estuvo el ultimo regalo.",
    Default = false,

    Callback = function(Value)
        setFarm(Value)

        if Value then
            notify("Por favor, activa y desactiva Killers en Ajustes.")
        end
    end,
})

BlockGroup:AddToggle("AutoBlock", {
    Text = "Auto Block",
    Tooltip = "Pulsa Block (Guest 1337) cuando un killer cercano empieza su golpe basico (M1).",
    Default = false,

    Callback = function(Value)
        setBlock(Value)
    end,
})

BlockGroup:AddToggle("AntiBait", {
    Text = "Anti-bait (fintas)",
    Tooltip = "Espera al momento del impacto y solo bloquea si el killer sigue con el golpe, cerca y mirandote. Mide el impacto cuando te golpean (mira la consola).",
    Default = false,

    Callback = function(Value)
        Settings.AntiBait = Value
    end,
})

BlockGroup:AddToggle("WallCheck", {
    Text = "Ignorar si hay pared",
    Default = Settings.WallCheck,

    Callback = function(Value)
        Settings.WallCheck = Value
    end,
})

BlockGroup:AddToggle("AutoParry", {
    Text = "Auto Parry (Cam Lock + Body Lock)",
    Tooltip = "Tras bloquear (solo o a mano) pulsa Punch y apunta camara y cuerpo al killer unos instantes.",
    Default = false,

    Callback = function(Value)
        setParry(Value)
    end,
})

BlockGroup:AddToggle("AutoSlateskin", {
    Text = "Auto Slateskin (Noob)",
    Tooltip = "Bebe la Slateskin Potion siempre que este disponible (sin cooldown). Solo funciona si juegas como Noob.",
    Default = false,

    Callback = function(Value)
        setSlate(Value)
    end,
})

BlockGroup:AddToggle("LearnM1", {
    Text = "Aprender M1 de skins",
    Tooltip = "Aprende el M1 de una skin nueva al repetirse la animacion o al recibir un golpe. Se guarda en MiniBlock/Data.json.",
    Default = Settings.LearnEnabled,

    Callback = function(Value)
        Settings.LearnEnabled = Value
        refreshBlockLoop()
    end,
})

BlockGroup:AddSlider("BlockRange", {
    Text = "Distancia de reaccion (studs)",
    Default = Settings.BlockRange,
    Min = 5,
    Max = 15,
    Rounding = 0,

    Callback = function(Value)
        Settings.BlockRange = Value
    end,
})

BlockGroup:AddSlider("BlockDelay", {
    Text = "Reaccion del Block (s)",
    Default = Settings.BlockDelay,
    Min = 0,
    Max = 0.5,
    Rounding = 2,

    Callback = function(Value)
        Settings.BlockDelay = Value
    end,
})

BlockGroup:AddSlider("BlockLead", {
    Text = "Anti-bait: adelanto (s)",
    Default = Settings.BlockLead,
    Min = 0,
    Max = 0.3,
    Rounding = 2,

    Callback = function(Value)
        Settings.BlockLead = Value
    end,
})

BlockGroup:AddSlider("ParryDelay", {
    Text = "Parry despues del Block (s)",
    Default = Settings.ParryDelay,
    Min = 0,
    Max = 0.5,
    Rounding = 2,

    Callback = function(Value)
        Settings.ParryDelay = Value
    end,
})

ToolsGroup:AddToggle("DebugBlock", {
    Text = "Debug del Block (consola)",
    Tooltip = "Imprime cada golpe detectado y por que se bloqueo o se descarto.",
    Default = false,

    Callback = function(Value)
        Settings.Debug = Value
    end,
})

ToolsGroup:AddButton({
    Text = "Capturar animaciones de killer (30 s)",

    Func = function()
        captureAnimations(30)
    end,
})

ToolsGroup:AddButton({
    Text = "Inspeccionar botones Block/Punch",

    Func = function()
        inspectButtons()
        notify("Botones enviados a la consola.")
    end,
})

ToolsGroup:AddButton({
    Text = "Copiar M1 aprendidos",

    Func = function()
        copyLearned()
    end,
})

ToolsGroup:AddButton({
    Text = "Borrar M1 aprendidos",

    Func = function()
        clearLearned()
    end,
})

ToolsGroup:AddButton({
    Text = "Descargar script (Unload)",

    Func = function()
        Library:Unload()
    end,
})

pcall(function()
    Library:OnUnload(function()
        farmToken += 1
        Settings.FarmEnabled = false
        setBlock(false)
        setParry(false)
        setSlate(false)

        Settings.LearnEnabled = false
        refreshBlockLoop()

        if healthConn then
            healthConn:Disconnect()
        end

        if charConn then
            charConn:Disconnect()
        end
    end)
end)

-- el aprendizaje de M1 corre desde el inicio
refreshBlockLoop()

print("MINI PRUEBA V0.12 cargada.")
notify("Mini prueba V0.12 cargada correctamente.")
]==])
print("Parte 6 de 6 guardada")

local fn, err = loadstring(readfile("MiniFarmBlock.lua"))
if fn then
    fn()
else
    warn("MINI error:", err)
end
