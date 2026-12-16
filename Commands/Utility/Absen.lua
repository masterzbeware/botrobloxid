-- Absen.lua
-- Absen bergiliran saat mode "ikuti saya" (Follow.lua) aktif.
--
-- Perintah (Admin atau CommandTarget):
--   absen / absen mulai / hitung mulai / berhitung / mulai berhitung
--
-- Mulai dari B1: keluar barisan (bot ganjil ke kanan, genap ke kiri),
-- maju ke depan target, chat "<DisplayName> Hadir!", lalu kembali lewat
-- jalur yang sama. Setelah itu giliran bot berikutnya.

return {
    Execute = function()

        local Players = game:GetService("Players")
        local TextChatService = game:GetService("TextChatService")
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

        local generation = 0
        local running = false
        local resuming = false
        local reported = {}

        -- Dipanggil mode lain / perintah stop untuk membatalkan absen.
        vars.ModeControllers.absen = function()
            if resuming then
                return
            end

            generation += 1
            running = false
        end

        local function isValid(myGeneration)
            return myGeneration == generation
                and vars.ActiveMode == "follow"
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

        local function takeTurn(target, myIndex, myGeneration)
            local character = LocalPlayer.Character
            local humanoid = character
                and character:FindFirstChildOfClass("Humanoid")
            local root = getRoot(LocalPlayer)
            local targetRoot = getRoot(target)

            if not humanoid or not root or not targetRoot then
                return
            end

            -- Lepas sementara dari barisan follow.
            if vars.ModeControllers.follow then
                vars.ModeControllers.follow()
            end

            humanoid.AutoRotate = true

            local cf = targetRoot.CFrame
            local side = (myIndex % 2 == 1) and 1 or -1
            local lane = cf.RightVector * (side * LANE_OFFSET)
            local front = cf.Position + cf.LookVector * FRONT_DISTANCE

            local home = root.Position
            local outPoint = home + lane
            local lanePoint = front + lane

            if walkTo(humanoid, root, outPoint, myGeneration)
                and walkTo(humanoid, root, lanePoint, myGeneration)
                and walkTo(humanoid, root, front, myGeneration) then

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

                if walkTo(humanoid, root, lanePoint, myGeneration)
                    and walkTo(humanoid, root, outPoint, myGeneration) then

                    walkTo(humanoid, root, home, myGeneration)
                end

            end

            humanoid.AutoRotate = true

            -- Sambung lagi Follow.lua tanpa chat "Siap!".
            if vars.ActiveMode == "follow"
                and myGeneration == generation
                and vars.StartFollow then

                _G.BotConfirmChatAt = os.clock()

                resuming = true
                pcall(vars.StartFollow, target)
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

        local function startAbsen(target)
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

            running = true
            reported = {}

            task.spawn(function()

                for index, userId in ipairs(bots) do

                    if not isValid(myGeneration) then
                        break
                    end

                    if index == myIndex then
                        takeTurn(target, myIndex, myGeneration)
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

            -- Hanya berlaku saat barisan "ikuti saya" aktif.
            if vars.ActiveMode ~= "follow" or not vars.CommandTarget then
                return
            end

            startAbsen(vars.CommandTarget)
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
