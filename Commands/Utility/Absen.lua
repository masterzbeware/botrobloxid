-- Absen.lua
-- Absen bergiliran saat mode "ikuti saya" (Follow.lua) atau
-- "formasi tengah" (Frontline.lua) aktif.
--
-- Perintah (Admin atau CommandTarget):
--   absen / absen mulai / hitung mulai / berhitung / mulai berhitung
--
-- Mulai dari B1: keluar barisan (bot ganjil ke kanan, genap ke kiri),
-- maju ke depan target, chat "<DisplayName> Hadir!", lalu kembali lewat
-- jalur yang sama. Setelah itu giliran bot berikutnya.
--
-- Formasi tengah (Frontline.lua): bot maju lurus dari posisi barisannya
-- ke depan target, geser ke titik lapor, chat "<DisplayName> Hadir!",
-- lalu kembali ke posisi barisan semula.

return {
    Execute = function()

        local Players = game:GetService("Players")
        local TextChatService = game:GetService("TextChatService")
        local RunService = game:GetService("RunService")
        local ReplicatedStorage = game:GetService("ReplicatedStorage")

        local LocalPlayer = Players.LocalPlayer

        if not LocalPlayer then
            return
        end

        _G.BotVars = _G.BotVars or {}

        local vars = _G.BotVars

        vars.ModeControllers = vars.ModeControllers or {}

        local Admin = loadstring(game:HttpGet(
            "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Admin.lua"
        ))()

        --------------------------------------------------
        -- PENGATURAN
        --------------------------------------------------

        local FRONT_DISTANCE = 4   -- jarak titik lapor di depan target
        local LANE_OFFSET = 4      -- jarak jalur samping dari barisan
        local WALK_TIMEOUT = 8     -- batas waktu per titik jalan (detik)
        local TURN_TIMEOUT = 25    -- lewati bot yang tidak melapor (detik)
        local RETURN_TIMEOUT = 10  -- batas tunggu bot kembali (detik)
        local FRONTLINE_FRONT_DISTANCE = 3 -- jarak titik lapor di depan target (formasi tengah)

        -- Posisi barisan formasi tengah (samakan dengan Frontline.lua).
        local FRONTLINE_DISTANCE = 6 -- jarak baris depan dari target
        local FRONTLINE_SPACING = 6  -- jarak antar bot

        local botOrder = {

            "11960702834", -- Bot 1
            "11957234942", -- Bot 2

            "11954814620", -- Bot 3
            "11960661126", -- Bot 4

            "11954816098", -- Bot 5
            "11960770617", -- Bot 6

            "11965361702", -- Bot 7
            "11954797420", -- Bot 8
            "12033761173", -- Bot 9
            "12053266712", -- Bot 10
            "12054957255", -- Bot 11

        }

        local COMMANDS = {
            ["absen"] = true,
            ["absen mulai"] = true,
            ["hitung mulai"] = true,
            ["berhitung"] = true,
            ["mulai berhitung"] = true,
        }

        --------------------------------------------------
        -- STATE
        --------------------------------------------------

        -- Mode barisan yang mendukung absen.
        local SUPPORTED_MODES = {
            follow = true,
            frontline = true,
        }

        local currentMode = nil

        -- Menahan posisi formasi tengah setelah giliran absen selesai.
        local holdConnection = nil
        local stopHold = nil

        local generation = 0
        local running = false
        local resuming = false
        local reported = {}

        -- Dipanggil mode lain / perintah stop untuk membatalkan absen.
        vars.ModeControllers.absen = function()
            if stopHold then
                stopHold()
            end

            if resuming then
                return
            end

            generation += 1
            running = false
        end

        local function isValid(myGeneration)
            return myGeneration == generation
                and currentMode ~= nil
                and vars.ActiveMode == currentMode
        end

        local function getRoot(player)
            local character = player and player.Character

            return character
                and character:FindFirstChild("HumanoidRootPart")
        end

        local function flatDistance(a, b)
            return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
        end

        local function sendChat(message)
            local channels = TextChatService:FindFirstChild("TextChannels")
            local channel = channels and channels:FindFirstChild("RBXGeneral")

            if channel then
                pcall(function()
                    channel:SendAsync(message)
                end)

                return
            end

            pcall(function()
                ReplicatedStorage.DefaultChatSystemChatEvents
                    .SayMessageRequest:FireServer(message, "All")
            end)
        end

        --------------------------------------------------
        -- GILIRAN BOT INI
        --------------------------------------------------

        --------------------------------------------------
        -- KEMBALI KE FORMASI TENGAH
        -- Dihitung di file ini sendiri (tidak memanggil Frontline.lua)
        -- dengan rumus posisi barisan yang sama.
        --------------------------------------------------

        local Distance = nil

        pcall(function()
            Distance = loadstring(game:HttpGet(
                "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Distance.lua"
            ))()
        end)

        stopHold = function()
            if holdConnection then
                holdConnection:Disconnect()
                holdConnection = nil
            end

            local character = LocalPlayer.Character
            local humanoid = character
                and character:FindFirstChildOfClass("Humanoid")

            if humanoid then
                humanoid.AutoRotate = true
            end
        end

        local function holdFrontline(target)
            stopHold()

            holdConnection = RunService.Heartbeat:Connect(function()

                if vars.ActiveMode ~= "frontline"
                    or vars.CommandTarget ~= target then

                    stopHold()
                    return
                end

                local character = LocalPlayer.Character
                local humanoid = character
                    and character:FindFirstChildOfClass("Humanoid")
                local root = getRoot(LocalPlayer)
                local targetRoot = getRoot(target)

                if not humanoid
                    or not root
                    or not targetRoot
                    or humanoid.Health <= 0 then

                    return
                end

                local activeBots = {}

                for _, id in ipairs(botOrder) do
                    if Players:GetPlayerByUserId(tonumber(id)) then
                        table.insert(activeBots, id)
                    end
                end

                local index = table.find(
                    activeBots,
                    tostring(LocalPlayer.UserId)
                )

                if not index then
                    return
                end

                local distance = FRONTLINE_DISTANCE

                if Distance then
                    local special = nil

                    pcall(function()
                        special = Distance:GetDistance(
                            tostring(LocalPlayer.UserId),
                            tostring(target.UserId)
                        )
                    end)

                    if special then
                        distance = special
                    end
                end

                local offset = (index - (#activeBots + 1) / 2)
                    * FRONTLINE_SPACING

                local cf = targetRoot.CFrame

                local goal = cf.Position
                    + cf.LookVector * distance
                    + cf.RightVector * offset

                if (root.Position - goal).Magnitude > 1.5 then
                    humanoid.AutoRotate = true
                    humanoid:MoveTo(goal)
                    return
                end

                -- Sudah sampai: menghadap arah yang sama dengan target.
                humanoid.AutoRotate = false
                root.CFrame = CFrame.new(root.Position) * (cf - cf.Position)

            end)
        end

        local function walkTo(humanoid, root, position, myGeneration)
            local startTime = os.clock()

            while os.clock() - startTime < WALK_TIMEOUT do

                if not isValid(myGeneration)
                    or humanoid.Health <= 0
                    or not root.Parent then

                    return false
                end

                if flatDistance(root.Position, position) <= 1.5 then
                    return true
                end

                humanoid:MoveTo(position)
                task.wait(0.1)

            end

            return true
        end

        local function takeTurn(target, myIndex, myGeneration, mode)
            local character = LocalPlayer.Character
            local humanoid = character
                and character:FindFirstChildOfClass("Humanoid")
            local root = getRoot(LocalPlayer)
            local targetRoot = getRoot(target)

            if not humanoid or not root or not targetRoot then
                return
            end

            -- Lepas sementara dari barisan (follow / frontline).
            local releaseMode = vars.ModeControllers[mode]

            if releaseMode then
                releaseMode()
            end

            stopHold()

            humanoid.AutoRotate = true

            local cf = targetRoot.CFrame
            local home = root.Position
            local front
            local path

            if mode == "frontline" then

                -- Formasi tengah: maju lurus dari posisi barisan ke
                -- baris depan target, lalu geser ke titik lapor.
                front = cf.Position
                    + cf.LookVector * FRONTLINE_FRONT_DISTANCE

                local lateral = (home - cf.Position):Dot(cf.RightVector)

                path = {
                    front + cf.RightVector * lateral,
                    front,
                }

            else

                local side = (myIndex % 2 == 1) and 1 or -1
                local lane = cf.RightVector * (side * LANE_OFFSET)

                front = cf.Position + cf.LookVector * FRONT_DISTANCE

                path = {
                    home + lane,
                    front + lane,
                    front,
                }

            end

            local arrived = true

            for _, point in ipairs(path) do
                if not walkTo(humanoid, root, point, myGeneration) then
                    arrived = false
                    break
                end
            end

            if arrived then

                -- Menghadap target saat lapor.
                humanoid.AutoRotate = false

                root.CFrame = CFrame.lookAt(
                    root.Position,
                    Vector3.new(
                        targetRoot.Position.X,
                        root.Position.Y,
                        targetRoot.Position.Z
                    )
                )

                sendChat(LocalPlayer.DisplayName .. " Hadir!")
                task.wait(1)

                humanoid.AutoRotate = true

                local returned = true

                for index = #path - 1, 1, -1 do
                    if not walkTo(humanoid, root, path[index], myGeneration) then
                        returned = false
                        break
                    end
                end

                if returned then
                    walkTo(humanoid, root, home, myGeneration)
                end

            end

            humanoid.AutoRotate = true

            -- Sambung lagi formasi (Follow.lua / Frontline.lua) tanpa chat "Siap!".
            local resumeMode = nil

            if mode == "follow" then
                resumeMode = vars.StartFollow
            elseif mode == "frontline" then
                resumeMode = holdFrontline
            end

            if vars.ActiveMode == mode
                and myGeneration == generation
                and resumeMode then

                _G.BotConfirmChatAt = os.clock()

                resuming = true
                pcall(resumeMode, target)
                resuming = false

            end
        end

        --------------------------------------------------
        -- MENUNGGU GILIRAN BOT LAIN
        --------------------------------------------------

        local function waitForBot(userId, home, myGeneration)
            local startTime = os.clock()

            while not reported[userId] do

                if not isValid(myGeneration)
                    or os.clock() - startTime > TURN_TIMEOUT then

                    return
                end

                task.wait(0.1)

            end

            -- Sudah lapor, tunggu sampai kembali ke posisi awal.
            startTime = os.clock()

            while isValid(myGeneration)
                and os.clock() - startTime < RETURN_TIMEOUT do

                local root = getRoot(Players:GetPlayerByUserId(userId))

                if not root or not home
                    or flatDistance(root.Position, home) <= 3 then

                    return
                end

                task.wait(0.1)

            end
        end

        local function startAbsen(target, mode)
            if running then
                return
            end

            local bots = {}
            local homes = {}
            local myIndex = nil

            for _, id in ipairs(botOrder) do

                local userId = tonumber(id)
                local player = Players:GetPlayerByUserId(userId)

                if player and player ~= target then

                    table.insert(bots, userId)

                    local root = getRoot(player)
                    homes[userId] = root and root.Position

                    if player == LocalPlayer then
                        myIndex = #bots
                    end

                end

            end

            if not myIndex then
                return
            end

            generation += 1

            local myGeneration = generation

            currentMode = mode

            running = true
            reported = {}

            task.spawn(function()

                for index, userId in ipairs(bots) do

                    if not isValid(myGeneration) then
                        break
                    end

                    if index == myIndex then
                        takeTurn(target, myIndex, myGeneration, mode)
                    else
                        waitForBot(userId, homes[userId], myGeneration)
                    end

                end

                if myGeneration == generation then
                    running = false
                end

            end)
        end

        --------------------------------------------------
        -- CHAT
        --------------------------------------------------

        local function handleMessage(message, sender)
            if type(message) ~= "string" or not sender then
                return
            end

            -- Laporan dari bot lain ("####" jika kena filter chat).
            if table.find(botOrder, tostring(sender.UserId)) then

                if message:lower():find("hadir", 1, true)
                    or message:match("^[#%s!]+$") then

                    reported[sender.UserId] = true
                end

                return
            end

            if message:find("[/\\@#$%%^&*()|]")
                or message:match("^%s*!") then

                return
            end

            local text = message:lower()
                :gsub("[^%w%s]", " ")
                :gsub("%s+", " ")
                :match("^%s*(.-)%s*$")

            if not COMMANDS[text] then
                return
            end

            local isAdmin = false

            pcall(function()
                isAdmin = Admin:IsAdmin(sender)
            end)

            local isCommandTarget = vars.CommandTarget == sender

            if vars.AdminHandover
                and Admin.AllowedUsers
                and Admin.AllowedUsers[sender.UserId] == true then

                isAdmin = false
                isCommandTarget = false
            end

            if not isAdmin and not isCommandTarget then
                return
            end

            -- Hanya berlaku saat barisan "ikuti saya" (follow) atau
            -- "formasi tengah" (frontline) aktif.
            if not SUPPORTED_MODES[vars.ActiveMode] or not vars.CommandTarget then
                return
            end

            startAbsen(vars.CommandTarget, vars.ActiveMode)
        end

        local channels = TextChatService:FindFirstChild("TextChannels")
        local channel = channels and channels:FindFirstChild("RBXGeneral")

        if channel then

            channel.MessageReceived:Connect(function(message)

                local source = message.TextSource

                if source then
                    handleMessage(
                        message.Text,
                        Players:GetPlayerByUserId(source.UserId)
                    )
                end

            end)

        else

            local function connectPlayer(player)
                player.Chatted:Connect(function(message)
                    handleMessage(message, player)
                end)
            end

            for _, player in ipairs(Players:GetPlayers()) do
                connectPlayer(player)
            end

            Players.PlayerAdded:Connect(connectPlayer)

        end

    end
}
