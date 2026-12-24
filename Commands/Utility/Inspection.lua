-- Inspection.lua
-- Pemeriksaan kerapian saat formasi "Backline" (Backline.lua) aktif.
--
-- Perintah (Admin atau CommandTarget):
--   periksa kerapian / periksa kerapian mulai / cek kerapian /
--   check kerapian / periksa perlengkapan / cek perlengkapan /
--   check perlengkapan
--
-- Urutan: "formasi belakang" (Backline.lua) -> "tegak grak" / "stop" /
-- "siap grak" -> "periksa kerapian mulai". Aba-aba itu tidak
-- memulai pemeriksaan; pemeriksaan baru mulai oleh perintah di atas,
-- juga setelah "stop" (formasi Backline sebelumnya tetap dikenali).
--
-- B1 (bot pertama di botOrder) menjadi pemeriksa. Dari barisannya B1 maju
-- ke jalur di depan barisan, lalu berhenti di depan B2:
--   1. chat  "Periksa kerapian <DisplayName>!"
--   2. memainkan animasi pemeriksaan (ANIMATION_ID)
--   3. setelah animasi selesai: chat "Pemeriksaan selesai!"
--   4. chat "<DisplayName> lengkap dan rapi!"
-- Lalu lanjut ke B3, B4, dan seterusnya. Setelah bot terakhir selesai,
-- B1 kembali ke posisinya di barisan.
--
-- Selama pemeriksaan, bot lain berhenti mengikuti target dan diam di
-- posisinya. Setelah selesai, semua bot tetap diam di posisinya dan
-- tidak mengikuti Target / CommandTarget lagi sampai ada perintah baru.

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

        local Distance = nil

        pcall(function()
            Distance = loadstring(game:HttpGet(
                "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Distance.lua"
            ))()
        end)

        --------------------------------------------------
        -- PENGATURAN
        --------------------------------------------------

        local ANIMATION_ID = "131440566114600"

        local LANE_FORWARD = 4      -- jalur jalan pemeriksa, di depan barisan
        local INSPECT_FORWARD = 2.5 -- jarak berdiri pemeriksa di depan bot
        local WALK_TIMEOUT = 8      -- batas waktu per titik jalan (detik)

        local ANIMATION_FALLBACK = 5 -- lama tunggu jika panjang animasi tidak terbaca
        local ANIMATION_MAX = 30     -- batas tunggu animasi (detik)

        local FREEZE_TIMEOUT = 300   -- batas bot lain menunggu pemeriksaan selesai (detik)
        local FINISH_DELAY = 1.5     -- jeda sebelum bot lain kembali mengikuti target (detik)

        -- false: setelah pemeriksaan semua bot diam di posisinya dan TIDAK
        -- mengikuti Target / CommandTarget lagi. true: kembali ke Backline.
        local FOLLOW_AFTER_INSPECTION = false

        -- Posisi barisan Backline (samakan dengan Backline.lua).
        local BACKLINE_DISTANCE = 6
        local BACKLINE_SPACING = 6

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

        -- Tanda baca dan huruf besar diabaikan, jadi "Cek, kerapian"
        -- sama dengan "cek kerapian".
        local COMMANDS = {
            ["periksa kerapian mulai"] = true,
            ["periksa kerapian"] = true,
            ["cek kerapian"] = true,
            ["check kerapian"] = true,
            ["periksa perlengkapan"] = true,
            ["cek perlengkapan"] = true,
            ["check perlengkapan"] = true,
        }

        --------------------------------------------------
        -- STATE
        --------------------------------------------------

        local generation = 0
        local running = false
        local currentTarget = nil
        local holdConnection = nil
        local inspectedCount = 0

        -- True jika formasi Backline pernah aktif dan belum digantikan mode
        -- lain. Tetap true setelah "stop" / "tegak grak" / "siap grak"
        -- (ActiveMode kosong), jadi pemeriksaan tetap bisa dimulai.
        local backlineFormed = false

        RunService.Heartbeat:Connect(function()

            local mode = vars.ActiveMode

            if mode == "backline" then

                backlineFormed = true

            elseif mode ~= nil then

                backlineFormed = false

            end

        end)

        local function getRoot(player)
            local character = player and player.Character

            return character
                and character:FindFirstChild("HumanoidRootPart")
        end

        local function getHumanoid()
            local character = LocalPlayer.Character

            return character
                and character:FindFirstChildOfClass("Humanoid")
        end

        local function flatDistance(a, b)
            return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
        end

        local function isValid(myGeneration)
            return myGeneration == generation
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
        -- KEMBALI KE BARISAN BACKLINE
        -- Dihitung di file ini sendiri (tidak memanggil Backline.lua)
        -- dengan rumus posisi barisan yang sama.
        --------------------------------------------------

        local function stopHold()
            if holdConnection then
                holdConnection:Disconnect()
                holdConnection = nil
            end

            local humanoid = getHumanoid()

            if humanoid then
                humanoid.AutoRotate = true
            end
        end

        local function holdBackline(target)
            if not FOLLOW_AFTER_INSPECTION then
                stopHold()
                return
            end

            stopHold()

            holdConnection = RunService.Heartbeat:Connect(function()

                if vars.ActiveMode ~= "backline"
                    or vars.CommandTarget ~= target then

                    stopHold()
                    return
                end

                local humanoid = getHumanoid()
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

                local distance = BACKLINE_DISTANCE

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
                    * BACKLINE_SPACING

                local cf = targetRoot.CFrame

                local goal = cf.Position
                    - cf.LookVector * distance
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

        -- Dipanggil mode lain / perintah stop untuk membatalkan pemeriksaan.
        vars.ModeControllers.inspection = function()
            generation = generation + 1
            running = false

            stopHold()
        end

        --------------------------------------------------
        -- ANIMASI PEMERIKSAAN
        --------------------------------------------------

        local function restoreNormalAnimation()
            local character = LocalPlayer.Character
            local humanoid = getHumanoid()

            if not character or not humanoid then
                return
            end

            local animator = humanoid:FindFirstChildOfClass("Animator")

            if animator then
                for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
                    if track.Priority == Enum.AnimationPriority.Action
                        or track.Priority == Enum.AnimationPriority.Action2
                        or track.Priority == Enum.AnimationPriority.Action3
                        or track.Priority == Enum.AnimationPriority.Action4 then

                        pcall(function()
                            track:Stop(0.15)
                        end)
                    end
                end
            end

            local animateScript = character:FindFirstChild("Animate")

            if animateScript and animateScript:IsA("LocalScript") then
                pcall(function()
                    animateScript.Enabled = false
                end)

                task.wait()

                pcall(function()
                    animateScript.Enabled = true
                end)
            end

            pcall(function()
                humanoid:ChangeState(Enum.HumanoidStateType.Running)
            end)
        end

        -- Memainkan animasi dan menunggu sampai selesai.
        local function playInspectionAnimation(myGeneration)
            local humanoid = getHumanoid()

            if not humanoid then
                return false
            end

            local track = nil

            for attempt = 1, 3 do

                if not isValid(myGeneration) then
                    return false
                end

                -- PlayEmoteAndGetAnimTrackById mengembalikan DUA nilai:
                -- (berhasil, track). Keduanya harus ditangkap, kalau tidak
                -- "track" berisi boolean, track.Stopped error, dan
                -- pemeriksa berhenti di bot pertama.
                local ok, played, result = pcall(function()
                    return humanoid:PlayEmoteAndGetAnimTrackById(
                        tonumber(ANIMATION_ID) or ANIMATION_ID
                    )
                end)

                if ok and played then
                    if typeof(played) == "Instance" then
                        track = played
                    elseif typeof(result) == "Instance" then
                        track = result
                    end
                end

                if track then
                    break
                end

                task.wait(0.1)

            end

            if not track then
                warn(
                    "[Inspection] Animasi gagal dimainkan:",
                    ANIMATION_ID
                )

                return false
            end

            local finished = false

            local connection = track.Stopped:Connect(function()
                finished = true
            end)

            local length = track.Length

            if not length or length <= 0 then
                length = ANIMATION_FALLBACK
            end

            local limit = math.min(length + 1.5, ANIMATION_MAX)
            local startTime = os.clock()

            while not finished
                and os.clock() - startTime < limit do

                if not isValid(myGeneration) then
                    break
                end

                task.wait(0.1)
            end

            connection:Disconnect()

            pcall(function()
                track:Stop(0.15)
            end)

            restoreNormalAnimation()

            return true
        end

        --------------------------------------------------
        -- PEMERIKSAAN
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

        local function inspectBot(humanoid, root, player, myGeneration, forward)
            local botRoot = getRoot(player)

            if not botRoot then
                -- Bot ini tidak ada / belum siap: lewati.
                return true
            end

            local lanePoint = botRoot.Position + forward * LANE_FORWARD
            local spotPoint = botRoot.Position + forward * INSPECT_FORWARD

            -- Turun dari jalur ke titik periksa di depan bot.
            if not walkTo(humanoid, root, lanePoint, myGeneration)
                or not walkTo(humanoid, root, spotPoint, myGeneration) then

                return false
            end

            -- Menghadap bot yang diperiksa.
            humanoid.AutoRotate = false

            root.CFrame = CFrame.lookAt(
                root.Position,
                Vector3.new(
                    botRoot.Position.X,
                    root.Position.Y,
                    botRoot.Position.Z
                )
            )

            local name = player.DisplayName

            sendChat("Periksa kerapian " .. name .. "!")
            task.wait(1.2)

            if not isValid(myGeneration) then
                return false
            end

            playInspectionAnimation(myGeneration)

            if not isValid(myGeneration) then
                return false
            end

            sendChat("Pemeriksaan selesai!")
            task.wait(1.2)

            if not isValid(myGeneration) then
                return false
            end

            sendChat(name .. " lengkap dan rapi!")
            task.wait(1.2)

            humanoid.AutoRotate = true

            -- Naik lagi ke jalur sebelum lanjut ke bot berikutnya.
            return walkTo(humanoid, root, lanePoint, myGeneration)
        end

        local function startInspection(target)
            if running then
                return
            end

            -- Daftar bot aktif sesuai urutan (B1, B2, B3, ...).
            local bots = {}

            for _, id in ipairs(botOrder) do

                local player = Players:GetPlayerByUserId(tonumber(id))

                if player and player ~= target then
                    table.insert(bots, player)
                end

            end

            local myIndex = table.find(bots, LocalPlayer)

            if #bots < 2 or not myIndex then
                return
            end

            generation = generation + 1

            local myGeneration = generation

            running = true
            currentTarget = target
            inspectedCount = 0

            -- Bot selain B1: berhenti mengikuti target dan diam di
            -- posisinya sampai pemeriksaan selesai.
            if myIndex ~= 1 then

                task.spawn(function()

                    if vars.ModeControllers.backline then
                        pcall(vars.ModeControllers.backline)
                    end

                    stopHold()

                    local startTime = os.clock()

                    while isValid(myGeneration)
                        and inspectedCount < #bots - 1
                        and os.clock() - startTime < FREEZE_TIMEOUT do

                        task.wait(0.2)
                    end

                    if isValid(myGeneration) then
                        task.wait(FINISH_DELAY)
                    end

                    -- Kembali mengikuti target (formasi Backline).
                    if vars.ActiveMode == "backline"
                        and vars.CommandTarget == target
                        and myGeneration == generation then

                        holdBackline(target)

                    end

                    if myGeneration == generation then
                        running = false
                    end

                end)

                return
            end

            -- B1: pemeriksa.
            task.spawn(function()

                local humanoid = getHumanoid()
                local root = getRoot(LocalPlayer)
                local targetRoot = getRoot(target)

                if not humanoid or not root then
                    running = false
                    return
                end

                -- Lepas sementara dari barisan Backline.
                if vars.ModeControllers.backline then
                    pcall(vars.ModeControllers.backline)
                end

                stopHold()

                humanoid.AutoRotate = true

                local home = root.Position
                local completed = true

                -- Maju ke jalur di depan barisan.
                local forward = (targetRoot or root).CFrame.LookVector

                if not walkTo(
                    humanoid,
                    root,
                    home + forward * LANE_FORWARD,
                    myGeneration
                ) then
                    completed = false
                end

                -- Periksa B2, B3, B4, dan seterusnya.
                if completed then

                    for index = 2, #bots do

                        if not isValid(myGeneration) then
                            completed = false
                            break
                        end

                        if not inspectBot(
                            humanoid,
                            root,
                            bots[index],
                            myGeneration,
                            forward
                        ) then
                            completed = false
                            break
                        end

                    end

                end

                -- Kembali ke jalur di atas posisi sendiri.
                if completed then

                    walkTo(
                        humanoid,
                        root,
                        home + forward * LANE_FORWARD,
                        myGeneration
                    )

                end

                humanoid.AutoRotate = true

                -- Kembali ke posisi semula di barisan dan menghadap ke depan
                -- (tidak mengikuti target lagi).
                if completed
                    and not FOLLOW_AFTER_INSPECTION
                    and myGeneration == generation then

                    if walkTo(humanoid, root, home, myGeneration) then

                        humanoid.AutoRotate = false

                        root.CFrame = CFrame.lookAt(
                            root.Position,
                            root.Position
                                + Vector3.new(forward.X, 0, forward.Z)
                        )

                        humanoid.AutoRotate = true

                    end

                end

                -- Sambung lagi barisan Backline.
                if vars.ActiveMode == "backline"
                    and vars.CommandTarget == target
                    and myGeneration == generation then

                    holdBackline(target)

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

            -- Laporan dari pemeriksa: hitung bot yang sudah selesai diperiksa.
            if running
                and table.find(botOrder, tostring(sender.UserId))
                and message:lower():find("lengkap dan rapi", 1, true) then

                inspectedCount = inspectedCount + 1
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

            -- Hanya berlaku setelah formasi Backline (juga setelah
            -- tegak grak / stop / siap grak).
            if not backlineFormed then
                return
            end

            startInspection(vars.CommandTarget)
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
