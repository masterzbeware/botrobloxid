-- Horseshoes.lua
-- MasterZ HUB
-- Formasi tapal kuda (lingkaran terbuka) di sekitar Admin/Player.
--
-- Bot membentuk huruf U terbalik di depan dan di kedua sisi target,
-- sedangkan bagian belakang target terbuka.
--
--          B1  B2
--   B3  B8  A  B7  B4
--   B5                B6
--
--   A = Admin / Player (target)
--   B = Bot
--
-- (atas = depan target)
--
-- Formasi menyesuaikan bot aktif: bot aktif ke-1 menempati slot B1,
-- bot aktif ke-2 slot B2, dan seterusnya.
--
-- Jarak antar posisi: 6 studs
--
-- Commands (bahasa natural, tanpa prefix):
-- formasi tapal kuda / tapal kuda / lingkaran terbuka
-- formasi tapal kuda <player>   (hanya Admin)
-- berhenti / stop / bubar / unhorseshoes   (hanya Admin)

return {
    Execute = function()

        ----------------------------------------------------------------
        -- SERVICES
        ----------------------------------------------------------------

        local Players = game:GetService("Players")
        local RunService = game:GetService("RunService")
        local TextChatService = game:GetService("TextChatService")
        local ReplicatedStorage = game:GetService("ReplicatedStorage")

        local LocalPlayer = Players.LocalPlayer

        if not LocalPlayer then
            return
        end

        ----------------------------------------------------------------
        -- GLOBAL MODE SYSTEM
        ----------------------------------------------------------------

        _G.BotVars = _G.BotVars or {}
        _G.BotVars.ModeControllers =
            _G.BotVars.ModeControllers or {}

        ----------------------------------------------------------------
        -- LOAD ADMIN
        ----------------------------------------------------------------

        local Admin = loadstring(game:HttpGet(
            "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Admin.lua"
        ))()

        ----------------------------------------------------------------
        -- LOAD DISTANCE
        ----------------------------------------------------------------

        local Distance = loadstring(game:HttpGet(
            "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Distance.lua"
        ))()

        ----------------------------------------------------------------
        -- VARIABLES
        ----------------------------------------------------------------

        local humanoid
        local myHRP

        local horseshoeing = false
        local targetPlayer = nil
        local horseshoeConnection = nil

        ----------------------------------------------------------------
        -- NATURAL LANGUAGE (TANPA PREFIX)
        --
        -- Perintah ditulis di file ini sendiri (lihat parser di bawah),
        -- tidak memakai Perfix.lua.
        --
        -- Formasi di sekitar pengirim (Admin atau CommandTarget):
        --   formasi tapal kuda / tapal kuda / lingkaran terbuka
        --
        -- Formasi di sekitar pemain lain (HANYA Admin):
        --   formasi tapal kuda trevkaro / lingkaran terbuka trevkaro
        --
        -- Berhenti (HANYA Admin):
        --   berhenti / stop / bubar / unhorseshoes
        ----------------------------------------------------------------

        ----------------------------------------------------------------
        -- PARSER PERINTAH (MANDIRI)
        ----------------------------------------------------------------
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
        ----------------------------------------------------------------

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

        ----------------------------------------------------------------
        -- DAFTAR PERINTAH
        ----------------------------------------------------------------
        -- Formasi di sekitar pengirim (Admin atau CommandTarget):
        --   formasi tapal kuda / tapal kuda / lingkaran terbuka
        --
        -- Formasi di sekitar pemain lain (HANYA Admin):
        --   formasi tapal kuda trevkaro / lingkaran terbuka trevkaro
        --
        -- Berhenti (HANYA Admin):
        --   berhenti / stop / bubar / unhorseshoes
        ----------------------------------------------------------------

        local INTENTS = {

            -- Kata "tapal", "kuda", "lingkaran", dan "terbuka" dibuat
            -- kata pendamping (bernilai 0): dikenali parser, tetapi
            -- hanya frasa lengkapnya yang memicu perintah. Dengan
            -- begitu "formasi lingkaran" tetap milik Circle, dan
            -- "formasi terbuka" saja tidak ikut terbaca.
            horseshoes = {
                Words = {
                    formasi = 1,

                    tapalkuda = 2,
                    horseshoe = 2,
                    horseshoes = 2,

                    tapal = 0,
                    kuda = 0,
                    lingkaran = 0,
                    terbuka = 0,
                },

                Phrases = {
                    ["tapal kuda"] = 2,
                    ["lingkaran terbuka"] = 2,
                },
            },

            -- Berhenti (menghentikan semua mode)
            stop = makeStopIntent(),

        }

        -- "unhorseshoes" menghentikan semua mode, sama seperti
        -- unfrontline / unbackline.
        INTENTS.stop.Words.unhorseshoes = 3
        INTENTS.stop.Words.unhorseshoe = 3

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

        ----------------------------------------------------------------
        -- FORMATION DISTANCE
        ----------------------------------------------------------------

        -- Jarak satu satuan slot (studs), dipakai untuk baris dan kolom.
        local adminHorseshoeDistance = 6
        local defaultBotHorseshoeDistance = 6

        -- Toleransi kedatangan.
        local arrivalTolerance = 1.5

        ----------------------------------------------------------------
        -- FORMASI
        --
        --          B1  B2
        --   B3  B8  A  B7  B4
        --   B5                B6
        --
        -- right   : - ke kiri Target, + ke kanan Target
        -- forward : + ke depan Target, - ke belakang Target
        --
        -- Satuan slot dikali jarak. B1 dan B2 berada di depan target,
        -- masing-masing setengah satuan dari tengah, sehingga jarak
        -- antar keduanya satu satuan penuh.
        ----------------------------------------------------------------

        local slotOrder = {

            { right = -0.5, forward =  1 }, -- Slot 1 (B1) depan kiri
            { right =  0.5, forward =  1 }, -- Slot 2 (B2) depan kanan

            { right = -2,   forward =  0 }, -- Slot 3 (B3) kiri luar
            { right =  2,   forward =  0 }, -- Slot 4 (B4) kanan luar

            { right = -2,   forward = -1 }, -- Slot 5 (B5) ujung kiri
            { right =  2,   forward = -1 }, -- Slot 6 (B6) ujung kanan

            { right =  1,   forward =  0 }, -- Slot 7 (B7) kanan target
            { right = -1,   forward =  0 }, -- Slot 8 (B8) kiri target

            { right = -2,   forward = -2 }, -- Slot 9 (B9) ujung kiri belakang
            { right =  2,   forward = -2 }, -- Slot 10 (B10) ujung kanan belakang

            { right =  0,   forward =  2 }, -- Slot 11 (B11) depan tengah

        }

        ----------------------------------------------------------------
        -- BOT ORDER
        ----------------------------------------------------------------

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

        ----------------------------------------------------------------
        -- UPDATE CHARACTER
        ----------------------------------------------------------------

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

        ----------------------------------------------------------------
        -- SEND CHAT
        ----------------------------------------------------------------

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

                    if chatEvents then

                        local sayMessageRequest =
                            chatEvents:FindFirstChild(
                                "SayMessageRequest"
                            )

                        if sayMessageRequest then

                            sayMessageRequest:FireServer(
                                message,
                                "All"
                            )

                        end

                    end

                end)

            end

        end

        ----------------------------------------------------------------
        -- STOP HORSESHOES
        ----------------------------------------------------------------

        local function stopHorseshoes()

            horseshoeing = false
            targetPlayer = nil

            if horseshoeConnection then
                horseshoeConnection:Disconnect()
                horseshoeConnection = nil
            end

            if humanoid then
                humanoid.AutoRotate = true
            end

        end

        ----------------------------------------------------------------
        -- REGISTER CONTROLLER
        ----------------------------------------------------------------

        _G.BotVars.ModeControllers.horseshoes =
            stopHorseshoes

        ----------------------------------------------------------------
        -- STOP SEMUA MODE LAIN
        ----------------------------------------------------------------

        local function stopOtherModes()

            for name, stopFunction in pairs(
                _G.BotVars.ModeControllers
            ) do

                if name ~= "horseshoes"
                    and type(stopFunction) == "function" then

                    pcall(stopFunction)

                end

            end

        end

        ----------------------------------------------------------------
        -- FIND PLAYER
        ----------------------------------------------------------------

        local function findPlayerByName(name)

            if not name or name == "" then
                return nil
            end

            name = name:lower()

            -- Exact username atau display name.
            for _, player in ipairs(Players:GetPlayers()) do

                if player.Name:lower() == name
                    or player.DisplayName:lower() == name then

                    return player

                end

            end

            -- Username prefix.
            for _, player in ipairs(Players:GetPlayers()) do

                if player.Name:lower():sub(
                    1,
                    #name
                ) == name then

                    return player

                end

            end

            -- Display name prefix.
            for _, player in ipairs(Players:GetPlayers()) do

                if player.DisplayName:lower():sub(
                    1,
                    #name
                ) == name then

                    return player

                end

            end

            return nil

        end

        ----------------------------------------------------------------
        -- MENGAMBIL DAFTAR BOT AKTIF
        --
        -- Hanya bot yang benar-benar berada di server, sesuai urutan
        -- botOrder.
        ----------------------------------------------------------------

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

        ----------------------------------------------------------------
        -- START HORSESHOES
        ----------------------------------------------------------------

        local function startHorseshoes(player)

            if not player then
                return
            end

            if not player:IsDescendantOf(Players) then

                warn(
                    "[Horseshoes] Target tidak tersedia."
                )

                return

            end

            ------------------------------------------------------------
            -- VALIDASI BOT
            ------------------------------------------------------------

            local activeBots = getActiveBots()

            local activeIndex = table.find(
                activeBots,
                tostring(LocalPlayer.UserId)
            )

            if not activeIndex then

                warn(
                    "[Horseshoes] Bot tidak aktif atau tidak terdaftar:",
                    LocalPlayer.UserId
                )

                stopHorseshoes()

                return

            end

            ------------------------------------------------------------
            -- STOP MODE LAIN
            ------------------------------------------------------------

            stopOtherModes()

            ------------------------------------------------------------
            -- SET ACTIVE MODE
            ------------------------------------------------------------

            _G.BotVars.ActiveMode = "horseshoes"

            ------------------------------------------------------------
            -- STOP CONNECTION LAMA
            ------------------------------------------------------------

            if horseshoeConnection then
                horseshoeConnection:Disconnect()
                horseshoeConnection = nil
            end

            ------------------------------------------------------------
            -- SET STATE
            ------------------------------------------------------------

            horseshoeing = true
            targetPlayer = player

            _G.BotVars.CommandTarget = player

            -- Kirim konfirmasi hanya sekali per perintah, walaupun
            -- perintah yang sama terproses lebih dari sekali.
            local confirmNow = os.clock()

            if confirmNow - (_G.BotConfirmChatAt or -10) >= 1 then

                _G.BotConfirmChatAt = confirmNow

                sendChat(
                    "Siap!"
                )

            end

            ------------------------------------------------------------
            -- HORSESHOES LOOP
            ------------------------------------------------------------

            horseshoeConnection =
                RunService.Heartbeat:Connect(function()

                    ----------------------------------------------------
                    -- JIKA MODE SUDAH BERGANTI
                    ----------------------------------------------------

                    if _G.BotVars.ActiveMode ~= "horseshoes" then
                        stopHorseshoes()
                        return
                    end

                    ----------------------------------------------------
                    -- VALIDASI
                    ----------------------------------------------------

                    if not horseshoeing then
                        return
                    end

                    if not humanoid
                        or not myHRP
                        or not myHRP.Parent
                        or humanoid.Health <= 0 then

                        return
                    end

                    if not targetPlayer then
                        return
                    end

                    ----------------------------------------------------
                    -- TARGET CHARACTER
                    ----------------------------------------------------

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

                    ----------------------------------------------------
                    -- PERBARUI DAFTAR BOT AKTIF
                    --
                    -- Dihitung ulang agar formasi menyesuaikan saat
                    -- bot masuk atau keluar server.
                    ----------------------------------------------------

                    activeBots = getActiveBots()

                    activeIndex = table.find(
                        activeBots,
                        tostring(LocalPlayer.UserId)
                    )

                    if not activeIndex then
                        return
                    end

                    local slot = slotOrder[activeIndex]

                    -- Bot di luar jumlah slot tidak mendapat posisi.
                    if not slot then
                        return
                    end

                    ----------------------------------------------------
                    -- DISTANCE
                    ----------------------------------------------------

                    local distance =
                        defaultBotHorseshoeDistance

                    if Admin:IsAdmin(targetPlayer) then

                        distance =
                            adminHorseshoeDistance

                    end

                    local specialDistance =
                        Distance:GetDistance(
                            tostring(LocalPlayer.UserId),
                            tostring(targetPlayer.UserId)
                        )

                    if specialDistance then
                        distance = specialDistance
                    end

                    ----------------------------------------------------
                    -- POSISI HORSESHOES
                    ----------------------------------------------------

                    local targetPosition =
                        targetHRP.Position
                        + (
                            targetHRP.CFrame.RightVector
                            * (slot.right * distance)
                        )
                        + (
                            targetHRP.CFrame.LookVector
                            * (slot.forward * distance)
                        )

                    -- Samakan ketinggian dengan target.
                    targetPosition = Vector3.new(
                        targetPosition.X,
                        targetHRP.Position.Y,
                        targetPosition.Z
                    )

                    ----------------------------------------------------
                    -- JARAK KE POSISI TUJUAN
                    ----------------------------------------------------

                    local distanceToTarget =
                        (
                            myHRP.Position
                            - targetPosition
                        ).Magnitude

                    ----------------------------------------------------
                    -- JALAN KE POSISI
                    ----------------------------------------------------

                    if distanceToTarget > arrivalTolerance then

                        humanoid.AutoRotate = true

                        humanoid:MoveTo(
                            targetPosition
                        )

                        return

                    end

                    ----------------------------------------------------
                    -- SUDAH SAMPAI
                    -- MENGHADAP ARAH YANG SAMA DENGAN TARGET
                    ----------------------------------------------------

                    humanoid.AutoRotate = false

                    local targetRotation =
                        targetHRP.CFrame
                        - targetHRP.Position

                    myHRP.CFrame =
                        CFrame.new(myHRP.Position)
                        * targetRotation

                end)

        end

        ----------------------------------------------------------------
        -- COMMAND HANDLER
        ----------------------------------------------------------------

        local function handleCommand(message, sender)

            if not message or not sender then
                return
            end

            ------------------------------------------------------------
            -- PERINTAH TIDAK BOLEH MENGANDUNG SIMBOL
            --
            -- / \ @ ! # $ % ^ & * ( ) |
            --
            -- Perintah ditulis dengan kata biasa. Pesan yang memuat
            -- salah satu simbol di atas (di mana pun posisinya)
            -- diabaikan.
            ------------------------------------------------------------

            if type(message) ~= "string"
                or message:find("[/\\@!#$%%^&*()|]") then

                return

            end

            ------------------------------------------------------------
            -- ADMIN CHECK
            ------------------------------------------------------------

            local isAdmin = false

            pcall(function()
                isAdmin = Admin:IsAdmin(sender)
            end)

            local isCommandTarget =
                (_G.BotVars.CommandTarget == sender)

            ------------------------------------------------------------
            -- SETELAH BOT DIALIHKAN KE AdminCommand.lua
            --
            -- Admin utama (Admin.lua) tidak boleh memberi perintah lagi.
            -- Hanya admin tambahan dari AdminCommand.lua yang bisa.
            ------------------------------------------------------------

            if _G.BotVars.AdminHandover
                and Admin.AllowedUsers
                and Admin.AllowedUsers[sender.UserId] == true then

                isAdmin = false
                isCommandTarget = false

            end

            ------------------------------------------------------------
            -- ANALISA PESAN (BAHASA NATURAL)
            ------------------------------------------------------------

            local intent, args = classify(message)

            if not intent then
                return
            end

            ------------------------------------------------------------
            -- HORSESHOES (tanpa nama)
            -- ADMIN ATAU COMMAND TARGET
            ------------------------------------------------------------

            if intent == "horseshoes" and #args == 0 then

                if not isAdmin and not isCommandTarget then
                    return
                end

                startHorseshoes(sender)

                return
            end

            ------------------------------------------------------------
            -- HORSESHOES <nama pemain>
            -- HANYA ADMIN
            ------------------------------------------------------------

            local targetName = nil

            if intent == "horseshoes" and #args > 0 then
                targetName = resolveTarget(args, findPlayerByName)
            end

            if targetName then

                if not isAdmin then
                    return
                end

                local target =
                    findPlayerByName(targetName)

                if target then
                    startHorseshoes(target)
                end

                return
            end

            ------------------------------------------------------------
            -- STOP (berhenti / stop / bubar / unhorseshoes)
            -- HANYA ADMIN
            ------------------------------------------------------------

            if intent == "stop" then

                if not isAdmin then
                    return
                end

                _G.BotVars.ActiveMode = nil
                _G.BotVars.CommandTarget = nil

                for _, stopFunction in pairs(
                    _G.BotVars.ModeControllers
                ) do

                    if type(stopFunction) == "function" then
                        pcall(stopFunction)
                    end

                end

                return
            end

        end

        ----------------------------------------------------------------
        -- TEXT CHAT
        ----------------------------------------------------------------

        -- True jika chat modern (RBXGeneral) dipakai, supaya jalur
        -- Chatted di bawah tidak memproses pesan yang sama lagi.
        local textChatConnected = false

        if TextChatService
            and TextChatService.TextChannels then

            local channel =
                TextChatService.TextChannels:FindFirstChild(
                    "RBXGeneral"
                )

            if channel then

                textChatConnected = true

                channel.MessageReceived:Connect(
                    function(message)

                        local userId =
                            message.TextSource
                            and message.TextSource.UserId

                        local sender =
                            userId
                            and Players:GetPlayerByUserId(userId)

                        if sender then
                            handleCommand(message.Text, sender)
                        end

                    end
                )

            end

        end

        ----------------------------------------------------------------
        -- FALLBACK CHAT
        ----------------------------------------------------------------

        for _, player in ipairs(Players:GetPlayers()) do

            player.Chatted:Connect(function(message)

                if not textChatConnected then
                    handleCommand(message, player)
                end

            end)

        end

        ----------------------------------------------------------------
        -- PLAYER ADDED
        ----------------------------------------------------------------

        Players.PlayerAdded:Connect(function(player)

            player.Chatted:Connect(function(message)

                if not textChatConnected then
                    handleCommand(message, player)
                end

            end)

        end)

        ----------------------------------------------------------------
        -- CHARACTER RESPAWN
        ----------------------------------------------------------------

        LocalPlayer.CharacterAdded:Connect(function()

            task.wait(1)

            updateCharacter()

            if _G.BotVars.ActiveMode == "horseshoes"
                and targetPlayer then

                startHorseshoes(targetPlayer)

            end

        end)

        ----------------------------------------------------------------
        -- DONE
        ----------------------------------------------------------------

        print(
            "[Horseshoes] Loaded successfully."
        )

    end
}
