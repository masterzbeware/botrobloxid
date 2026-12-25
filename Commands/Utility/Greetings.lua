-- Greetings.lua
-- Ucapan Natal: semua bot mengirim chat "🎄Merry Christmas🎄".
--
-- Perintah (Admin atau CommandTarget), cukup kata biasa:
--   selamat natal / merry christmas / ucapkan selamat natal /
--   ucapkan merry christmas
--
-- Tidak mengubah mode bot (ActiveMode / CommandTarget): bot tetap
-- mengikuti, berformasi, atau berpose seperti sebelumnya.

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

        local Admin = loadstring(game:HttpGet(
            "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Admin.lua"
        ))()

        --------------------------------------------------
        -- PENGATURAN
        --------------------------------------------------

        local GREETING_MESSAGE = "🎄Merry Christmas🎄"

        -- Frasa pemicu. Pesan yang berisi salah satu frasa ini (paling
        -- banyak MAX_WORDS kata) dianggap perintah.
        local PHRASES = {
            "selamat natal",
            "merry christmas",
        }

        local MAX_WORDS = 4

        -- Jeda minimal antar ucapan (detik), supaya perintah yang
        -- terkirim dua kali tidak membuat bot mengucapkan dua kali.
        local COOLDOWN = 3

        local lastGreetingAt = -math.huge

        --------------------------------------------------
        -- KIRIM CHAT
        --------------------------------------------------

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
        -- CHAT
        --------------------------------------------------

        local function isGreetingCommand(message)
            if message:find("[/\\@#$%%^&*()|]")
                or message:match("^%s*!") then

                return false
            end

            local text = message:lower()
                :gsub("[^%w%s]", " ")
                :gsub("%s+", " ")
                :match("^%s*(.-)%s*$")

            if text == "" then
                return false
            end

            local wordCount = 0

            for _ in text:gmatch("%S+") do
                wordCount += 1
            end

            if wordCount > MAX_WORDS then
                return false
            end

            local padded = " " .. text .. " "

            for _, phrase in ipairs(PHRASES) do
                if padded:find(" " .. phrase .. " ", 1, true) then
                    return true
                end
            end

            return false
        end

        local function handleMessage(message, sender)
            if type(message) ~= "string" or not sender then
                return
            end

            -- Chat bot sendiri / bot lain tidak dianggap perintah.
            if sender == LocalPlayer
                or sender.UserId == LocalPlayer.UserId then

                return
            end

            if not isGreetingCommand(message) then
                return
            end

            local isAdmin = false

            pcall(function()
                isAdmin = Admin:IsAdmin(sender)
            end)

            local isCommandTarget = vars.CommandTarget == sender

            -- Setelah dialihkan ke AdminCommand.lua, Admin utama tidak
            -- boleh memberi perintah lagi.
            if vars.AdminHandover
                and Admin.AllowedUsers
                and Admin.AllowedUsers[sender.UserId] == true then

                isAdmin = false
                isCommandTarget = false
            end

            if not isAdmin and not isCommandTarget then
                return
            end

            local now = os.clock()

            if now - lastGreetingAt < COOLDOWN then
                return
            end

            lastGreetingAt = now

            sendChat(GREETING_MESSAGE)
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
