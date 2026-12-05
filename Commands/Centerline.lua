-- Centerline.lua
-- MasterZ HUB
-- Formasi horizontal dinamis dengan Admin/Player di tengah.
--
-- Formasi menyesuaikan jumlah bot aktif.
--
-- Contoh:
-- 2 bot  : B1 | ADMIN | B2
-- 4 bot  : B1 B2 | ADMIN | B3 B4
-- 6 bot  : B1 B2 B3 | ADMIN | B4 B5 B6
-- 10 bot : B1 B2 B3 B4 B5 | ADMIN | B6 B7 B8 B9 B10
--
-- Jarak antarbot: 5 studs
-- Jarak bot terdekat ke target: 5 studs
--
-- Commands (bahasa natural, tanpa prefix):
-- centerline / formasi tengah / barisan tengah / saf tengah
-- centerline <player>   (hanya Admin)
-- berhenti / stop / bubar / uncenterline   (hanya Admin)
-- siap grak / tegak grak   (CommandTarget atau admin tambahan:
--                           menghentikan formasi yang sedang berjalan)

return {
    Execute = function()

        --------------------------------------------------
        -- SERVICES
        --------------------------------------------------

        local Players = game:GetService("Players")
        local RunService = game:GetService("RunService")
        local TextChatService = game:GetService("TextChatService")
        local ReplicatedStorage = game:GetService("ReplicatedStorage")

        local LocalPlayer = Players.LocalPlayer

        if not LocalPlayer then
            warn("[Centerline] LocalPlayer tidak ditemukan.")
            return
        end

        --------------------------------------------------
        -- GLOBAL MODE SYSTEM
        --------------------------------------------------

        _G.BotVars = _G.BotVars or {}

        local vars = _G.BotVars

        vars.ModeControllers = vars.ModeControllers or {}

        --------------------------------------------------
        -- NATURAL LANGUAGE (TANPA PREFIX)
        --------------------------------------------------
        -- Perintah ditulis di file ini sendiri (lihat parser di
        -- bawah), tidak memakai Perfix.lua, jadi perintah cukup
        -- ditulis dengan kata biasa.
        --------------------------------------------------

        --------------------------------------------------
        -- PARSER PERINTAH (MANDIRI)
        --------------------------------------------------
        -- Perintah file ini ditulis di sini sendiri dan tidak
        -- memakai Perfix.lua. Perintah ditulis dengan kata biasa:
        -- huruf besar/kecil dan tanda baca diabaikan, kata pengisi
        -- ("tolong", "dong", "siap", dll) dilewati, dan salah ketik
        -- satu huruf pada kata panjang (6 huruf atau lebih) tetap
        -- dikenali. Pesan yang diawali simbol bukan perintah.
        --
        -- Format satu perintah (intent) pada INTENTS:
        --   Words           = { kata = poin }
        --   Phrases         = { ["dua kata"] = poin_tambahan }
        --   Weak            = { kata = true }: kata lemah, hanya
        --                     dihitung jika ada kata penentu yang cocok
        --   Threshold       = skor minimal (default 2)
        --   Priority        = pemenang jika skor sama (default 0)
        --   StrictRemainder = true: tolak jika ada kata tak dikenal
        --   NegatedWords    = kata yang dibalik oleh "jangan"
        --------------------------------------------------

        local function makeSet(list)
            local set = {}

            for _, word in ipairs(list) do
                set[word] = true
            end

            return set
        end

        -- Kata pengisi: diabaikan sepenuhnya.
        local FILLERS = makeSet({
            "tolong", "dong", "donk", "deh", "ya", "yah", "yaa",
            "lah", "kah", "nih", "sih", "aja", "saja",
            "dulu", "sekarang", "segera", "cepat", "cepetan",
            "langsung", "usah", "now", "please", "pls", "plis",
            "bot", "bots", "semua", "semuanya", "kalian", "kamu",
            "anda", "kita", "kami", "all", "everyone",
            "bareng", "barengan", "bersama",
            "sir", "komandan", "siap", "t",
            "buat", "bikin", "membuat", "membentuk", "form", "make",
            "jadi", "menjadi",
        })

        -- Kata ganti diri: "saya" artinya pengirim, bukan nama pemain.
        local SELF_WORDS = makeSet({
            "saya", "aku", "gue", "gw", "gua", "ane", "ku",
            "me", "myself",
        })

        -- Kata sambung: bukan bagian dari nama pemain.
        local CONNECTORS = makeSet({
            "ke", "di", "kepada", "untuk", "pada", "dengan", "sama",
            "yang", "itu", "ini", "nya", "dan", "and", "to", "the", "a",
            "tempat", "sini", "situ", "kesini", "kemari", "here", "there",
            "sekitar", "around", "dari",
        })

        -- Kata negasi: "jangan ikuti saya" berarti berhenti.
        local NEGATIONS = makeSet({
            "jangan", "janganlah", "tidak", "tak", "gak", "ga",
            "nggak", "ngga", "enggak", "engga",
            "no", "not", "dont", "don",
        })

        -- Pesan yang DIAWALI simbol ini bukan perintah.
        local BLOCKED_PREFIXES = makeSet({
            "/", "\\", "@", "!", "#", "$", "%", "^",
            "&", "*", "(", ")", "|",
        })

        -- Pesan yang lebih panjang dari ini dianggap obrolan biasa.
        local MAX_TOKENS = 8

        -- "jalaaan" -> "jalan" (3 huruf sama atau lebih jadi 1)
        local function collapseRepeats(word)
            local result = {}
            local index = 1

            while index <= #word do
                local char = word:sub(index, index)
                local last = index

                while word:sub(last + 1, last + 1) == char do
                    last += 1
                end

                if last - index + 1 >= 3 then
                    table.insert(result, char)
                else
                    table.insert(result, word:sub(index, last))
                end

                index = last + 1
            end

            return table.concat(result)
        end

        -- True jika dua kata hanya beda satu huruf (salah ganti,
        -- kelebihan, kurang, atau dua huruf tertukar).
        local function nearlyEqual(a, b)
            if a == b then
                return true
            end

            local lengthA = #a
            local lengthB = #b

            if math.abs(lengthA - lengthB) > 1 then
                return false
            end

            local i = 1

            while i <= lengthA
                and i <= lengthB
                and a:sub(i, i) == b:sub(i, i) do

                i += 1

            end

            if i > lengthA or i > lengthB then
                return true
            end

            local restA = a:sub(i + 1)
            local restB = b:sub(i + 1)

            if restA == restB then
                return true
            end

            if restA == b:sub(i) then
                return true
            end

            if a:sub(i) == restB then
                return true
            end

            if a:sub(i, i) == b:sub(i + 1, i + 1)
                and a:sub(i + 1, i + 1) == b:sub(i, i)
                and a:sub(i + 2) == b:sub(i + 2) then

                return true

            end

            return false
        end

        -- Cocokkan satu kata dengan kamus (toleran salah ketik
        -- untuk kata dengan panjang 6 huruf atau lebih).
        local function resolveWord(norm, vocabulary)
            if vocabulary[norm] then
                return norm
            end

            if #norm >= 6 then
                for word in pairs(vocabulary) do
                    if #word >= 6 and nearlyEqual(norm, word) then
                        return word
                    end
                end
            end

            return nil
        end

        -- Memecah pesan menjadi daftar { raw = kata asli (untuk nama
        -- pemain), norm = kata yang sudah dirapikan (untuk dicocokkan) }.
        local function tokenize(text)
            local tokens = {}

            text = tostring(text or ""):lower()
            text = text:gsub("[^%w%s_]", " ")

            for word in text:gmatch("%S+") do
                table.insert(tokens, {
                    raw = word,
                    norm = collapseRepeats(word),
                })
            end

            return tokens
        end

        -- Kata gerak milik perintah ikuti. Dikenali (tanpa poin)
        -- agar "bubar jalan" tetap berarti berhenti, dan dipakai
        -- untuk membalik "jangan ikuti saya" menjadi berhenti.
        local FOLLOW_WORDS = {
            "ikuti", "ikut", "ikutin", "mengikuti", "follow",
            "following", "kejar", "bergerak", "gerak", "maju",
            "jalan", "berjalan", "ayo", "yuk", "mari", "move",
            "walk", "forward", "march",
        }

        -- Perintah berhenti (menghentikan semua mode).
        local function makeStopIntent()
            local words = {
                berhenti = 3,
                hentikan = 3,
                stop = 3,
                setop = 3,
                halt = 3,
                bubar = 3,
                unfollow = 3,
                unbackline = 3,
                uncenterline = 3,
                uncircle = 3,
                unfourline = 3,
                unfrontline = 3,
            }

            local negated = {}

            for _, word in ipairs(FOLLOW_WORDS) do
                words[word] = 0
                negated[word] = 1
            end

            return {
                Threshold = 3,
                Priority = 1,
                StrictRemainder = true,
                Words = words,
                NegatedWords = negated,
            }
        end

        --------------------------------------------------
        -- DAFTAR PERINTAH
        --------------------------------------------------
        -- centerline / formasi tengah / barisan tengah / saf tengah
        -- centerline <player>   (hanya Admin)
        -- berhenti / stop / bubar / uncenterline   (hanya Admin)
        -- siap grak / tegak grak   (CommandTarget atau admin tambahan)
        --------------------------------------------------

        local INTENTS = {

            centerline = {
                Words = {
                    centerline = 2,

                    formasi = 1,
                    barisan = 1,
                    tengah = 1,

                    -- Kata pendamping (bernilai 0) untuk "saf tengah".
                    saf = 0,
                },

                Phrases = {
                    ["saf tengah"] = 2,
                },
            },

            -- Siap grak / tegak grak: menghentikan formasi.
            -- Kata "siap" adalah kata pengisi, jadi "siap grak"
            -- dikenali lewat kata "grak" saja.
            carrystop = {
                Threshold = 2,
                Priority = -1,
                StrictRemainder = true,

                Words = {
                    grak = 2,
                    tegak = 0,
                },
            },

            -- Berhenti (menghentikan semua mode)
            stop = makeStopIntent(),

        }

        -- Mengembalikan: nama_intent, args, skor
        -- atau nil jika pesan bukan perintah.
        -- args = sisa kata yang tidak dikenal (misalnya nama pemain).
        local function classify(text)
            text = tostring(text or "")

            -- Pesan yang diawali simbol bukan perintah.
            local firstCharacter = text:match("^%s*(.)")

            if firstCharacter
                and BLOCKED_PREFIXES[firstCharacter] then

                return nil
            end

            -- Buang kata pengisi.
            local content = {}

            for _, token in ipairs(tokenize(text)) do
                if not FILLERS[token.norm] then
                    table.insert(content, token)
                end
            end

            if #content == 0 or #content > MAX_TOKENS then
                return nil
            end

            -- Negasi dan gabungan kata (untuk frasa).
            local known = {}
            local norms = {}
            local negated = false

            for index, token in ipairs(content) do
                norms[index] = token.norm

                if NEGATIONS[token.norm] then
                    negated = true
                    known[index] = true
                end
            end

            local joined = " " .. table.concat(norms, " ") .. " "

            -- Skor tiap intent.
            local scores = {}

            for name, def in pairs(INTENTS) do
                local strong = 0
                local weak = 0
                local counted = {}

                for index, token in ipairs(content) do
                    local word = resolveWord(token.norm, def.Words)

                    if word then
                        known[index] = true

                        -- Kata yang diulang hanya dihitung sekali.
                        if not counted[word] then
                            counted[word] = true

                            if def.Weak and def.Weak[word] then
                                weak += def.Words[word]
                            else
                                strong += def.Words[word]
                            end
                        end
                    end
                end

                if def.Phrases then
                    for phrase, points in pairs(def.Phrases) do
                        if joined:find(" " .. phrase .. " ", 1, true) then
                            strong += points
                        end
                    end
                end

                local score = strong

                if strong > 0 or not def.Weak then
                    score += weak
                end

                scores[name] = score
            end

            -- "jangan <perintah>" menjadi kebalikannya.
            if negated then
                for name, def in pairs(INTENTS) do
                    if def.NegatedWords then
                        for _, token in ipairs(content) do
                            if resolveWord(token.norm, def.NegatedWords) then
                                scores[name] = (scores[name] or 0)
                                    + (def.Threshold or 2)
                                break
                            end
                        end
                    end
                end
            end

            -- Sisa kata yang tidak dikenal (misalnya nama pemain).
            local args = {}

            for index, token in ipairs(content) do
                if not known[index]
                    and not SELF_WORDS[token.norm]
                    and not CONNECTORS[token.norm] then

                    table.insert(args, token.raw)
                end
            end

            -- Pilih pemenang.
            local bestName
            local bestScore
            local bestPriority

            for name, def in pairs(INTENTS) do
                local score = scores[name] or 0
                local priority = def.Priority or 0

                if score >= (def.Threshold or 2)
                    and not (def.StrictRemainder and #args > 0) then

                    if not bestName
                        or score > bestScore
                        or (score == bestScore
                            and priority > bestPriority) then

                        bestName = name
                        bestScore = score
                        bestPriority = priority
                    end
                end
            end

            if not bestName then
                return nil
            end

            -- Dua perintah dengan skor dan prioritas sama berarti
            -- ambigu: lebih aman diabaikan.
            for name, def in pairs(INTENTS) do
                if name ~= bestName
                    and (scores[name] or 0) == bestScore
                    and (def.Priority or 0) == bestPriority
                    and bestScore >= (def.Threshold or 2)
                    and not (def.StrictRemainder and #args > 0) then

                    return nil
                end
            end

            return bestName, args, bestScore
        end

        -- Cari nama pemain dari args (sisa kata yang tidak dikenal).
        -- Mencoba gabungan semua kata, lalu kata pertama, lalu kata
        -- terakhir. findPlayer = fungsi pencari pemain milik file ini.
        -- Mengembalikan teks nama yang cocok, atau nil.
        local function resolveTarget(args, findPlayer)
            if not args or #args == 0 then
                return nil
            end

            local candidates = {
                table.concat(args, " "),
                args[1],
                args[#args],
            }

            for _, candidate in ipairs(candidates) do
                if findPlayer(candidate) then
                    return candidate
                end
            end

            return nil
        end

        -- OPSIONAL: jika parser bersama (_G.BotVars.NLP) kebetulan ada,
        -- kosakata perintah file ini ikut didaftarkan ke sana supaya
        -- modul lain (misalnya Message.lua) tidak meneruskan perintah
        -- ini sebagai chat biasa. Parser file ini tetap berjalan sendiri
        -- walaupun Perfix.lua tidak dimuat.
        local function shareIntentsWithParser()
            local shared = _G.BotVars and _G.BotVars.NLP

            if type(shared) ~= "table"
                or type(shared.Intents) ~= "table" then

                return
            end

            for name, def in pairs(INTENTS) do
                local existing = shared.Intents[name]

                if not existing then
                    shared.Intents[name] = def
                else
                    existing.Words = existing.Words or {}
                    existing.Phrases = existing.Phrases or {}

                    for word, points in pairs(def.Words or {}) do
                        if existing.Words[word] == nil then
                            existing.Words[word] = points
                        end
                    end

                    for phrase, points in pairs(def.Phrases or {}) do
                        if existing.Phrases[phrase] == nil then
                            existing.Phrases[phrase] = points
                        end
                    end
                end
            end
        end

        shareIntentsWithParser()

        -- Kata perintah centerline (termasuk "saf tengah") ada di INTENTS
        -- pada parser mandiri di atas.

        --------------------------------------------------
        -- LOAD ADMIN
        --------------------------------------------------

        local adminOk, Admin = pcall(function()

            local source = game:HttpGet(
                "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Admin.lua"
            )

            local loader, compileError = loadstring(source)

            if not loader then
                error(compileError)
            end

            return loader()

        end)

        if not adminOk or not Admin then
            warn(
                "[Centerline] Gagal memuat Admin.lua:",
                Admin
            )
            return
        end

        --------------------------------------------------
        -- CONFIGURATION
        --------------------------------------------------

        -- Jarak antarbot yang bersebelahan.
        local formationSpacing = 6

        -- Jarak bot terdekat dari target.
        local targetGap = formationSpacing

        -- Toleransi kedatangan.
        local arrivalTolerance = 1.5

        --------------------------------------------------
        -- BOT ORDER
        --------------------------------------------------

local botOrder = {

    "11960661126", -- Bot 1
    "11960702834", -- Bot 2

    "11957234942", -- Bot 3
    "11954814620", -- Bot 4

    "11954816098", -- Bot 5
    "11960711816", -- Bot 6

    "11960770617", -- Bot 7
    "11965361702", -- Bot 8
    "11954797420", -- Bot 9
    "12033761173", -- Bot 10
    "12053266712", -- Bot 11
    "12054957255", -- Bot 12
    "12054957308", -- Bot 13
    "12059753347", -- Bot 14
    "12055471541", -- Bot 15


}

        --------------------------------------------------
        -- VARIABLES
        --------------------------------------------------

        local humanoid
        local myHRP

        local centering = false
        local targetPlayer = nil
        local centerlineConnection = nil

        --------------------------------------------------
        -- UPDATE CHARACTER
        --------------------------------------------------

        local function updateCharacter()

            local character =
                LocalPlayer.Character
                or LocalPlayer.CharacterAdded:Wait()

            humanoid =
                character:WaitForChild("Humanoid")

            myHRP =
                character:WaitForChild("HumanoidRootPart")

            humanoid.AutoRotate = true

        end

        updateCharacter()

        --------------------------------------------------
        -- SEND CHAT
        --------------------------------------------------

        local function sendChat(message)

            local success = false

            if TextChatService
                and TextChatService.TextChannels then

                local channel =
                    TextChatService.TextChannels:FindFirstChild(
                        "RBXGeneral"
                    )

                if channel then

                    success = pcall(function()
                        channel:SendAsync(message)
                    end)

                end
            end

            if not success then

                pcall(function()

                    local chatEvents =
                        ReplicatedStorage:FindFirstChild(
                            "DefaultChatSystemChatEvents"
                        )

                    local sayMessageRequest =
                        chatEvents
                        and chatEvents:FindFirstChild(
                            "SayMessageRequest"
                        )

                    if sayMessageRequest then

                        sayMessageRequest:FireServer(
                            message,
                            "All"
                        )

                    end

                end)

            end

        end

        --------------------------------------------------
        -- STOP CENTERLINE
        --------------------------------------------------

        local function stopCenterline()

            centering = false
            targetPlayer = nil

            if centerlineConnection then

                centerlineConnection:Disconnect()
                centerlineConnection = nil

            end

            if humanoid then
                humanoid.AutoRotate = true
            end

        end

        --------------------------------------------------
        -- REGISTER CONTROLLER
        --------------------------------------------------

        vars.ModeControllers.centerline = stopCenterline

        --------------------------------------------------
        -- STOP OTHER MODES
        --------------------------------------------------

        local function stopOtherModes()

            for name, stopFunction in pairs(
                vars.ModeControllers
            ) do

                if name ~= "centerline"
                    and type(stopFunction) == "function" then

                    pcall(stopFunction)

                end

            end

        end

        --------------------------------------------------
        -- FIND PLAYER
        --------------------------------------------------

        local function findPlayerByName(name)

            if not name or name == "" then
                return nil
            end

            name = name:lower()

            -- Exact username atau display name.
            for _, player in ipairs(
                Players:GetPlayers()
            ) do

                if player.Name:lower() == name
                    or player.DisplayName:lower() == name then

                    return player

                end

            end

            -- Username prefix.
            for _, player in ipairs(
                Players:GetPlayers()
            ) do

                if player.Name:lower():sub(
                    1,
                    #name
                ) == name then

                    return player

                end

            end

            -- Display name prefix.
            for _, player in ipairs(
                Players:GetPlayers()
            ) do

                if player.DisplayName:lower():sub(
                    1,
                    #name
                ) == name then

                    return player

                end

            end

            return nil

        end

        --------------------------------------------------
        -- GET ACTIVE BOTS
        --------------------------------------------------
        -- Hanya bot yang benar-benar berada di server.
        -- Urutan mengikuti botOrder.
        --------------------------------------------------

        local function getActiveBots()

            local activeBots = {}

            for _, botUserId in ipairs(botOrder) do

                local botPlayer =
                    Players:GetPlayerByUserId(
                        tonumber(botUserId)
                    )

                if botPlayer then

                    table.insert(
                        activeBots,
                        tostring(botUserId)
                    )

                end

            end

            return activeBots

        end

        --------------------------------------------------
        -- CALCULATE HORIZONTAL OFFSET
        --------------------------------------------------
        -- Jumlah bot genap:
        -- Jumlah bot kiri = jumlah bot kanan.
        --
        -- Jumlah bot ganjil:
        -- Satu sisi memiliki satu bot lebih banyak.
        --
        -- Contoh 2 bot:
        -- B1 = -5, B2 = +5
        --
        -- Contoh 4 bot:
        -- B1 = -10, B2 = -5
        -- B3 = +5,  B4 = +10
        --
        -- Contoh 6 bot:
        -- B1 = -15, B2 = -10, B3 = -5
        -- B4 = +5,  B5 = +10, B6 = +15
        --------------------------------------------------

        local function getHorizontalOffset(
            activeIndex,
            activeBotCount
        )

            local leftCount =
                math.floor(activeBotCount / 2)

            -- Bot berada di sisi kiri target.
            if activeIndex <= leftCount then

                return -(
                    targetGap
                    + (
                        (leftCount - activeIndex)
                        * formationSpacing
                    )
                )

            end

            -- Bot berada di sisi kanan target.
            return targetGap
                + (
                    (activeIndex - leftCount - 1)
                    * formationSpacing
                )

        end

        --------------------------------------------------
        -- START CENTERLINE
        --------------------------------------------------

        local function startCenterline(player)

            if not player then
                return
            end

            if not player:IsDescendantOf(Players) then

                warn(
                    "[Centerline] Target tidak tersedia."
                )

                return

            end

            --------------------------------------------------
            -- VALIDATE ACTIVE BOT
            --------------------------------------------------

            local activeBots = getActiveBots()

            local activeIndex = table.find(
                activeBots,
                tostring(LocalPlayer.UserId)
            )

            if not activeIndex then

                warn(
                    "[Centerline] Bot tidak aktif atau tidak terdaftar:",
                    LocalPlayer.UserId
                )

                return

            end

            --------------------------------------------------
            -- STOP OTHER MODES
            --------------------------------------------------

            stopOtherModes()

            --------------------------------------------------
            -- SET MODE
            --------------------------------------------------

            vars.ActiveMode = "centerline"

            --------------------------------------------------
            -- STOP OLD CONNECTION
            --------------------------------------------------

            if centerlineConnection then

                centerlineConnection:Disconnect()
                centerlineConnection = nil

            end

            --------------------------------------------------
            -- SET TARGET
            --------------------------------------------------

            centering = true
            targetPlayer = player

            vars.CommandTarget = player

            --------------------------------------------------
            -- LOG FORMATION
            --------------------------------------------------

            local activeBotCount = #activeBots

            local horizontalOffset =
                getHorizontalOffset(
                    activeIndex,
                    activeBotCount
                )

            print(
                "[Centerline] Target:",
                player.Name
            )

            print(
                "[Centerline] Active bots:",
                activeBotCount
            )

            print(
                "[Centerline] Bot index:",
                activeIndex,
                "| Offset:",
                horizontalOffset
            )

            --------------------------------------------------
            -- CHAT CONFIRMATION
            --------------------------------------------------

            -- Kirim konfirmasi hanya sekali per perintah, walaupun
            -- perintah yang sama terproses lebih dari sekali.
            local confirmNow = os.clock()

            if confirmNow - (_G.BotConfirmChatAt or -10) >= 1 then

                _G.BotConfirmChatAt = confirmNow

                sendChat(
                    "Siap!"
                )

            end

            --------------------------------------------------
            -- CENTERLINE LOOP
            --------------------------------------------------

            centerlineConnection =
                RunService.Heartbeat:Connect(function()

                    --------------------------------------------------
                    -- CHECK ACTIVE MODE
                    --------------------------------------------------

                    if vars.ActiveMode ~= "centerline" then

                        stopCenterline()
                        return

                    end

                    --------------------------------------------------
                    -- VALIDATE STATE
                    --------------------------------------------------

                    if not centering
                        or not humanoid
                        or not myHRP
                        or not myHRP.Parent
                        or humanoid.Health <= 0
                        or not targetPlayer then

                        return

                    end

                    --------------------------------------------------
                    -- TARGET CHARACTER
                    --------------------------------------------------

                    local targetCharacter =
                        targetPlayer.Character

                    if not targetCharacter then
                        return
                    end

                    local targetHRP =
                        targetCharacter:FindFirstChild(
                            "HumanoidRootPart"
                        )

                    if not targetHRP then
                        return
                    end

                    --------------------------------------------------
                    -- REFRESH ACTIVE BOTS
                    --------------------------------------------------
                    -- Dihitung ulang agar formasi menyesuaikan
                    -- saat bot masuk atau keluar server.
                    --------------------------------------------------

                    activeBots = getActiveBots()

                    activeBotCount = #activeBots

                    activeIndex = table.find(
                        activeBots,
                        tostring(LocalPlayer.UserId)
                    )

                    if not activeIndex then
                        return
                    end

                    --------------------------------------------------
                    -- RECALCULATE OFFSET
                    --------------------------------------------------

                    horizontalOffset =
                        getHorizontalOffset(
                            activeIndex,
                            activeBotCount
                        )

                    --------------------------------------------------
                    -- CALCULATE POSITION
                    --------------------------------------------------

                    local rightVector =
                        targetHRP.CFrame.RightVector

                    local targetPosition =
                        targetHRP.Position
                        + (
                            rightVector
                            * horizontalOffset
                        )

                    -- Samakan ketinggian dengan target.
                    targetPosition = Vector3.new(
                        targetPosition.X,
                        targetHRP.Position.Y,
                        targetPosition.Z
                    )

                    --------------------------------------------------
                    -- DISTANCE TO DESTINATION
                    --------------------------------------------------

                    local distanceToTarget =
                        (
                            myHRP.Position
                            - targetPosition
                        ).Magnitude

                    --------------------------------------------------
                    -- MOVE TO POSITION
                    --------------------------------------------------

                    if distanceToTarget > arrivalTolerance then

                        humanoid.AutoRotate = true

                        humanoid:MoveTo(
                            targetPosition
                        )

                        return

                    end

                    --------------------------------------------------
                    -- ARRIVED
                    -- FACE SAME DIRECTION AS TARGET
                    --------------------------------------------------

                    humanoid.AutoRotate = false

                    local targetRotation =
                        targetHRP.CFrame
                        - targetHRP.Position

                    myHRP.CFrame =
                        CFrame.new(myHRP.Position)
                        * targetRotation

                end)

        end

        --------------------------------------------------
        -- COMMAND HANDLER
        --------------------------------------------------

        local function handleCommand(message, sender)

            if not message or not sender then
                return
            end

            --------------------------------------------------
            -- PERINTAH TIDAK BOLEH MENGANDUNG SIMBOL
            --
            -- / \ @ ! # $ % ^ & * ( ) |
            --
            -- Perintah ditulis dengan kata biasa. Pesan yang memuat
            -- salah satu simbol di atas (di mana pun posisinya)
            -- diabaikan.
            --------------------------------------------------

            if type(message) ~= "string"
                or message:find("[/\\@!#$%%^&*()|]") then

                return

            end

            --------------------------------------------------
            -- ADMIN CHECK
            --------------------------------------------------

            local isAdmin = false

            pcall(function()
                isAdmin = Admin:IsAdmin(sender)
            end)

            local isCommandTarget =
                vars.CommandTarget == sender

            -- Admin tambahan dari AdminCommand.lua. Dicek langsung supaya
            -- tetap dikenali walaupun Admin.lua yang dimuat tidak
            -- memeriksa daftar admin tambahan.
            local isAdditionalAdmin =
                vars.AdditionalAdmins ~= nil
                and vars.AdditionalAdmins[sender.UserId] == true

            --------------------------------------------------
            -- SETELAH BOT DIALIHKAN KE AdminCommand.lua
            --
            -- Admin utama (Admin.lua) tidak boleh memberi perintah lagi.
            -- Hanya admin tambahan dari AdminCommand.lua yang bisa.
            --------------------------------------------------

            if vars.AdminHandover == true
                and Admin.AllowedUsers ~= nil
                and Admin.AllowedUsers[sender.UserId] == true then

                isAdmin = false
                isCommandTarget = false

            end

            --------------------------------------------------
            -- ANALYZE MESSAGE (NATURAL LANGUAGE)
            --------------------------------------------------

            local intent, args = classify(message)

            if not intent then
                return
            end

            --------------------------------------------------
            -- SIAP GRAK / TEGAK GRAK oleh CommandTarget atau admin
            -- tambahan (AdminCommand.lua)
            --
            -- Menghentikan formasi yang sedang berjalan (centerline
            -- maupun formasi lain) tanpa menghapus CommandTarget.
            -- Follow dan sync tidak dihentikan.
            --
            -- Admin tidak ditangani di sini: perintah itu sudah
            -- menghentikan semua mode lewat modul lain.
            --------------------------------------------------

            if intent == "carrystop" then

                if isAdmin then
                    return
                end

                if not isAdditionalAdmin
                    and not isCommandTarget then

                    return

                end

                if vars.ActiveMode ~= "follow" then
                    vars.ActiveMode = nil
                end

                for name, stopFunction in pairs(
                    vars.ModeControllers
                ) do

                    if name ~= "follow"
                        and name ~= "sync"
                        and type(stopFunction) == "function" then

                        pcall(stopFunction)

                    end

                end

                print(
                    "[Centerline] Siap grak | Sender:",
                    sender.Name
                )

                return

            end

            --------------------------------------------------
            -- STOP (berhenti / stop / bubar / uncenterline)
            -- HANYA ADMIN
            --------------------------------------------------

            if intent == "stop" then

                if not isAdmin then
                    return
                end

                vars.ActiveMode = nil
                vars.CommandTarget = nil

                for _, stopFunction in pairs(
                    vars.ModeControllers
                ) do

                    if type(stopFunction) == "function" then

                        pcall(stopFunction)

                    end

                end

                print(
                    "[Centerline] Formasi dihentikan."
                )

                return

            end

            --------------------------------------------------
            -- CENTERLINE (tanpa nama)
            -- ADMIN ATAU COMMAND TARGET
            --------------------------------------------------

            if intent == "centerline" and #args == 0 then

                if not isAdmin and not isCommandTarget then
                    return
                end

                startCenterline(sender)

                return

            end

            --------------------------------------------------
            -- CENTERLINE <nama pemain>
            -- HANYA ADMIN
            --------------------------------------------------

            local targetName = nil

            if intent == "centerline" and #args > 0 then
                targetName = resolveTarget(args, findPlayerByName)
            end

            if targetName then

                if not isAdmin then
                    return
                end

                local target =
                    findPlayerByName(targetName)

                if not target then

                    warn(
                        "[Centerline] Player tidak ditemukan:",
                        targetName
                    )

                    return

                end

                startCenterline(target)

                return

            end

        end

        --------------------------------------------------
        -- CHAT CONNECTIONS
        --------------------------------------------------

        local channel

        if TextChatService
            and TextChatService.TextChannels then

            channel =
                TextChatService.TextChannels:FindFirstChild(
                    "RBXGeneral"
                )

        end

        if channel then

            channel.MessageReceived:Connect(function(message)

                local textSource = message.TextSource

                if not textSource then
                    return
                end

                local sender =
                    Players:GetPlayerByUserId(
                        textSource.UserId
                    )

                if sender then

                    handleCommand(
                        message.Text,
                        sender
                    )

                end

            end)

        else

            local function connectPlayer(player)

                player.Chatted:Connect(function(message)

                    handleCommand(
                        message,
                        player
                    )

                end)

            end

            for _, player in ipairs(
                Players:GetPlayers()
            ) do

                connectPlayer(player)

            end

            Players.PlayerAdded:Connect(connectPlayer)

        end

        --------------------------------------------------
        -- CHARACTER RESPAWN
        --------------------------------------------------

        LocalPlayer.CharacterAdded:Connect(function()

            task.wait(1)

            updateCharacter()

            if vars.ActiveMode == "centerline"
                and targetPlayer then

                startCenterline(targetPlayer)

            end

        end)

        --------------------------------------------------
        -- DONE
        --------------------------------------------------

        print(
            "[Centerline] Loaded successfully."
        )

        print(
            "[Centerline] Jarak antarbot:",
            formationSpacing
        )

        print(
            "[Centerline] Jarak bot terdekat ke target:",
            targetGap
        )

        print(
            "[Centerline] Formasi menyesuaikan bot aktif."
        )

        print(
            "[Centerline] Ketik centerline atau formasi tengah untuk memulai."
        )

    end
}