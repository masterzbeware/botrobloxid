return {
    Execute = function()

        ----------------------------------------------------------------
        -- SERVICES
        ----------------------------------------------------------------

        local Players = game:GetService("Players")
        local RunService = game:GetService("RunService")
        local TextChatService = game:GetService("TextChatService")
        local ReplicatedStorage = game:GetService("ReplicatedStorage")
        local HttpService = game:GetService("HttpService")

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
        -- LOAD CONFIG
        --
        -- Semua pengaturan Follow ada di Config/Follow.json. File ini
        -- tidak menyimpan nilai pengaturan apa pun, bahkan sementara.
        -- Jika config gagal dimuat atau tidak lengkap, Follow tidak jalan.
        ----------------------------------------------------------------

        local Config = nil

        do
            local ok, result = pcall(function()

                return HttpService:JSONDecode(game:HttpGet(
                    "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Config/Follow.json"
                ))

            end)

            if not ok or type(result) ~= "table" then

                warn(
                    "[Follow] Gagal load Config/Follow.json:",
                    tostring(result)
                )

                return

            end

            local followConfig = result.follow

            if type(followConfig) ~= "table" then

                warn(
                    "[Follow] Config/Follow.json: kategori 'follow' wajib ada"
                )

                return

            end

            local requiredTypes = {
                distance = {
                    adminFollowDistance = "number",
                    defaultBotFollowDistance = "number",
                    distanceRefresh = "number",
                },
                movement = {
                    moveInterval = "number",
                    arrivalTolerance = "number",
                    moveRetargetDistance = "number",
                },
                bots = {
                    botOrder = "table",
                },
            }

            for category, keys in pairs(requiredTypes) do

                local section = followConfig[category]

                if type(section) ~= "table" then

                    warn(
                        "[Follow] Config/Follow.json: kategori '"
                        .. category .. "' wajib ada"
                    )

                    return

                end

                for key, expectedType in pairs(keys) do

                    if type(section[key]) ~= expectedType then

                        warn(
                            "[Follow] Config/Follow.json: '"
                            .. category .. "." .. key
                            .. "' wajib ada dan bertipe " .. expectedType
                        )

                        return

                    end

                end

            end

            Config = followConfig
        end

        ----------------------------------------------------------------
        -- VARIABLES
        ----------------------------------------------------------------

        local humanoid
        local myHRP

        local following = false
        local targetPlayer = nil
        local followConnection = nil

        ----------------------------------------------------------------
        -- NATURAL LANGUAGE (TANPA PREFIX)
        --
        -- Perintah ditulis di file ini sendiri (lihat parser di bawah),
        -- tidak memakai Perfix.lua, jadi perintah cukup ditulis dengan
        -- kata biasa:
        --
        -- Ikuti pengirim (Admin atau CommandTarget):
        --   ikuti saya / ikut aku / follow me
        --   maju jalan / bergerak maju jalan / ayo jalan
        --   satu banjar / formasi satu banjar / baris lurus /
        --   banjar tunggal
        --
        -- Ikuti pemain lain (HANYA Admin):
        --   ikuti trevkaro / follow trevkaro
        --
        -- Berhenti (HANYA Admin):
        --   berhenti / stop / bubar jalan / jangan ikuti saya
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
        -- Ikuti pengirim (Admin atau CommandTarget):
        --   ikuti saya / ikut aku / follow me
        --   maju jalan / bergerak maju jalan / ayo jalan
        --   satu banjar / formasi satu banjar / baris lurus /
        --   banjar tunggal
        --
        -- Ikuti pemain lain (HANYA Admin):
        --   ikuti trevkaro / follow trevkaro
        --
        -- Berhenti (HANYA Admin):
        --   berhenti / stop / bubar jalan / jangan ikuti saya
        ----------------------------------------------------------------

        local INTENTS = {

            follow = {
                Words = {
                    -- Kata kerja ikuti (kuat).
                    ikuti = 2,
                    ikut = 2,
                    ikutin = 2,
                    mengikuti = 2,
                    follow = 2,
                    following = 2,
                    kejar = 2,

                    -- Kata gerak (lemah, bernilai 1): baru berarti jika
                    -- berpasangan, misalnya "maju jalan" atau "ayo jalan".
                    bergerak = 1,
                    gerak = 1,
                    maju = 1,
                    jalan = 1,
                    berjalan = 1,
                    ayo = 1,
                    yuk = 1,
                    mari = 1,
                    move = 1,
                    walk = 1,
                    forward = 1,
                    march = 1,

                    -- Kata lemah (bernilai 1): baru berarti jika
                    -- berpasangan ("satu banjar", "banjar tunggal").
                    satu = 1,
                    banjar = 1,
                    lurus = 1,
                    tunggal = 1,

                    -- Kata pendamping (bernilai 0) untuk "formasi satu
                    -- banjar" dan "baris lurus".
                    formasi = 0,
                    baris = 0,
                },

                -- Frasa (poin tambahan) supaya follow menang atas
                -- formasi lain, misalnya "formasi satu banjar".
                Phrases = {
                    ["satu banjar"] = 2,
                    ["banjar tunggal"] = 2,
                    ["baris lurus"] = 2,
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

        -- Kata perintah follow (ikuti, maju jalan, satu banjar, baris lurus,
        -- banjar tunggal) ada di INTENTS pada parser mandiri di atas.

        ----------------------------------------------------------------
        -- DISTANCE
        ----------------------------------------------------------------

        local adminFollowDistance = Config.distance.adminFollowDistance
        local defaultBotFollowDistance = Config.distance.defaultBotFollowDistance

        -- Jarak dan status Admin target dihitung ulang tiap interval
        -- ini (detik), bukan setiap frame.
        local distanceRefresh = Config.distance.distanceRefresh

        -- Perintah jalan (MoveTo) dikirim paling sering sekali per
        -- interval ini (detik), bukan setiap frame.
        local moveInterval = Config.movement.moveInterval

        -- Jarak (studs) dari titik tujuan yang dianggap sudah sampai.
        local arrivalTolerance = Config.movement.arrivalTolerance

        -- Tujuan yang bergeser lebih jauh dari ini (studs) membuat
        -- MoveTo dikirim ulang langsung.
        local moveRetargetDistance = Config.movement.moveRetargetDistance

        ----------------------------------------------------------------
        -- BOT ORDER
        ----------------------------------------------------------------

local botOrder = Config.bots.botOrder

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

                    pcall(function()

                        channel:SendAsync(message)

                    end)

                    success = true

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
        -- STOP FOLLOW
        ----------------------------------------------------------------

        local function stopFollow()

            following = false
            targetPlayer = nil

            ------------------------------------------------------------
            -- CommandTarget SENGAJA TIDAK DIHAPUS.
            --
            -- Target yang sudah ditentukan Admin tetap mempunyai
            -- hak untuk mengganti mode:
            --
            -- !frontline
            -- !backline
            -- !circle
            -- !arrow
            -- !follow
            -- dll.
            --
            -- CommandTarget baru dihapus oleh !stop Admin.
            ------------------------------------------------------------

            if followConnection then

                followConnection:Disconnect()
                followConnection = nil

            end

            if humanoid then

                humanoid.AutoRotate = true

            end

        end

        ----------------------------------------------------------------
        -- REGISTER CONTROLLER
        ----------------------------------------------------------------

        _G.BotVars.ModeControllers.follow =
            stopFollow

        ----------------------------------------------------------------
        -- STOP SEMUA MODE LAIN
        ----------------------------------------------------------------

        local function stopOtherModes()

            for name, stopFunction in pairs(
                _G.BotVars.ModeControllers
            ) do

                if name ~= "follow"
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

            ------------------------------------------------------------
            -- EXACT USERNAME / DISPLAY NAME
            ------------------------------------------------------------

            for _, player in ipairs(
                Players:GetPlayers()
            ) do

                if player.Name:lower() == name
                    or player.DisplayName:lower() == name then

                    return player

                end

            end

            ------------------------------------------------------------
            -- USERNAME PREFIX
            ------------------------------------------------------------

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

            ------------------------------------------------------------
            -- DISPLAY NAME PREFIX
            ------------------------------------------------------------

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

        ----------------------------------------------------------------
        -- START FOLLOW
        ----------------------------------------------------------------

        local function startFollow(player)

            if not player then
                return
            end

            ------------------------------------------------------------
            -- STOP MODE LAIN
            ------------------------------------------------------------

            stopOtherModes()

            ------------------------------------------------------------
            -- SET ACTIVE MODE
            ------------------------------------------------------------

            _G.BotVars.ActiveMode =
                "follow"

            ------------------------------------------------------------
            -- STOP CONNECTION LAMA
            ------------------------------------------------------------

            if followConnection then

                followConnection:Disconnect()
                followConnection = nil

            end

            ------------------------------------------------------------
            -- SET FOLLOW STATE
            ------------------------------------------------------------

            following = true
            targetPlayer = player

            ------------------------------------------------------------
            -- PENTING:
            --
            -- Set CommandTarget ke target yang sedang di-follow.
            --
            -- Jadi jika Admin:
            -- !follow trevkaro
            --
            -- maka:
            -- CommandTarget = trevkaro
            --
            -- Jika trevkaro kemudian:
            -- !frontline
            -- !circle
            -- !backline
            -- !follow
            --
            -- semuanya tetap bisa menggunakan target tersebut.
            ------------------------------------------------------------

            _G.BotVars.CommandTarget =
                player

            ------------------------------------------------------------
            -- CHAT
            ------------------------------------------------------------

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
            -- CARI INDEX BOT
            ------------------------------------------------------------

            local myIndex =
                table.find(
                    botOrder,
                    tostring(LocalPlayer.UserId)
                )

            if not myIndex then

                stopFollow()

                return

            end

            ------------------------------------------------------------
            -- FOLLOW LOOP
            ------------------------------------------------------------

            -- Cache supaya pengecekan Admin dan jarak khusus tidak
            -- diulang setiap frame.
            local cachedFor = nil
            local cachedDistance = defaultBotFollowDistance
            local cachedDistanceAt = -math.huge

            -- Pelacak MoveTo supaya tidak dikirim setiap frame.
            local lastMoveAt = -math.huge
            local lastMoveTarget = nil

            -- Cache HumanoidRootPart target supaya tidak dicari
            -- dengan FindFirstChild setiap frame.
            local cachedTargetCharacter = nil
            local cachedTargetHRP = nil

            followConnection =
                RunService.Heartbeat:Connect(
                    function()

                        ------------------------------------------------
                        -- JIKA MODE SUDAH BERGANTI
                        ------------------------------------------------

                        if _G.BotVars.ActiveMode
                            ~= "follow" then

                            stopFollow()

                            return

                        end

                        ------------------------------------------------
                        -- VALIDASI
                        ------------------------------------------------

                        if not following then
                            return
                        end

                        if not humanoid
                            or not myHRP then

                            return

                        end

                        if not targetPlayer then
                            return
                        end

                        ------------------------------------------------
                        -- TARGET CHARACTER
                        ------------------------------------------------

                        local targetCharacter =
                            targetPlayer.Character

                        if not targetCharacter then
                            return
                        end

                        local targetHRP = cachedTargetHRP

                        -- Dicari ulang hanya jika karakter target
                        -- berganti atau HumanoidRootPart hilang.
                        if cachedTargetCharacter ~= targetCharacter
                            or not targetHRP
                            or targetHRP.Parent ~= targetCharacter then

                            cachedTargetCharacter = targetCharacter

                            targetHRP =
                                targetCharacter:FindFirstChild(
                                    "HumanoidRootPart"
                                )

                            cachedTargetHRP = targetHRP

                        end

                        if not targetHRP then
                            return
                        end

                        ------------------------------------------------
                        -- DISTANCE
                        ------------------------------------------------

                        local now = os.clock()

                        if cachedFor ~= targetPlayer
                            or now - cachedDistanceAt
                                >= distanceRefresh then

                            cachedFor = targetPlayer
                            cachedDistanceAt = now

                            local distance =
                                defaultBotFollowDistance

                            if Admin:IsAdmin(
                                targetPlayer
                            ) then

                                distance =
                                    adminFollowDistance

                            end

                            local specialDistance =
                                Distance:GetDistance(
                                    tostring(
                                        LocalPlayer.UserId
                                    ),
                                    tostring(
                                        targetPlayer.UserId
                                    )
                                )

                            if specialDistance then

                                distance =
                                    specialDistance

                            end

                            cachedDistance = distance

                        end

                        local distance = cachedDistance

                        ------------------------------------------------
                        -- POSISI BOT
                        ------------------------------------------------

                        local targetCFrame =
                            targetHRP.CFrame

                        local targetPosition =
                            targetCFrame.Position
                            -
                            (
                                targetCFrame.LookVector
                                *
                                (distance * myIndex)
                            )

                        ------------------------------------------------
                        -- JARAK
                        ------------------------------------------------

                        local distanceToTarget =
                            (
                                myHRP.Position
                                -
                                targetPosition
                            ).Magnitude

                        ------------------------------------------------
                        -- JALAN
                        ------------------------------------------------

                        if distanceToTarget > arrivalTolerance then

                            if not humanoid.AutoRotate then

                                humanoid.AutoRotate = true

                            end

                            -- MoveTo dikirim ulang tiap moveInterval,
                            -- atau langsung jika tujuan bergeser jauh.
                            if now - lastMoveAt >= moveInterval
                                or not lastMoveTarget
                                or (
                                    lastMoveTarget
                                    - targetPosition
                                ).Magnitude > moveRetargetDistance then

                                lastMoveAt = now
                                lastMoveTarget = targetPosition

                                humanoid:MoveTo(
                                    targetPosition
                                )

                            end

                            return

                        end

                        ------------------------------------------------
                        -- SUDAH SAMPAI
                        ------------------------------------------------

                        if humanoid.AutoRotate then

                            humanoid.AutoRotate = false

                        end

                        -- CFrame hanya ditulis jika arah hadap bot
                        -- berbeda dari arah hadap target, bukan
                        -- setiap frame.
                        local myCFrame =
                            myHRP.CFrame

                        if (
                            myCFrame.LookVector
                            - targetCFrame.LookVector
                        ).Magnitude > 0.01
                            or (
                                myCFrame.UpVector
                                - targetCFrame.UpVector
                            ).Magnitude > 0.01 then

                            local targetRotation =
                                targetCFrame
                                -
                                targetCFrame.Position

                            myHRP.CFrame =
                                CFrame.new(
                                    myCFrame.Position
                                )
                                *
                                targetRotation

                        end

                    end
                )

        end

        ----------------------------------------------------------------
        -- COMMAND HANDLER
        ----------------------------------------------------------------

        ----------------------------------------------------------------
        -- DIPANGGIL DARI AdminCommand.lua
        --
        -- Saat Admin utama menyerahkan pimpinan ("pimpinan saya serahkan
        -- kepada <nama>", dst), AdminCommand.lua memanggil fungsi ini
        -- supaya semua bot langsung mengikuti pemain tersebut.
        ----------------------------------------------------------------

        _G.BotVars.StartFollow = function(player)

            if not player or player == LocalPlayer then
                return
            end

            _G.BotVars.CommandTarget = player

            startFollow(player)

        end

        local function handleCommand(
            message,
            sender
        )

            if not sender then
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

                isAdmin =
                    Admin:IsAdmin(sender)

            end)

            ------------------------------------------------------------
            -- COMMAND TARGET CHECK
            ------------------------------------------------------------

            local isCommandTarget =
                (
                    _G.BotVars.CommandTarget
                    == sender
                )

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
            -- STOP (berhenti / stop / bubar jalan / jangan ikuti / unfollow)
            --
            -- HANYA ADMIN.
            --
            -- CommandTarget TIDAK boleh menggunakan perintah stop.
            ------------------------------------------------------------

            if intent == "stop" then

                if not isAdmin then
                    return
                end

                --------------------------------------------------------
                -- CLEAR GLOBAL STATE
                --------------------------------------------------------

                _G.BotVars.ActiveMode =
                    nil

                _G.BotVars.CommandTarget =
                    nil

                --------------------------------------------------------
                -- STOP SEMUA MODE
                --------------------------------------------------------

                for _, stopFunction in pairs(
                    _G.BotVars.ModeControllers
                ) do

                    if type(stopFunction) ==
                        "function" then

                        pcall(
                            stopFunction
                        )

                    end

                end

                return

            end

            ----------------------------------------------------------------
            -- FOLLOW
            --
            -- ADA 2 JENIS:
            --
            -- 1. ikuti saya / maju jalan (tanpa nama)
            --    Admin ATAU CommandTarget boleh.
            --
            -- 2. ikuti <nama pemain>
            --    HANYA Admin.
            ----------------------------------------------------------------

            if intent == "follow" and #args == 0 then

                ------------------------------------------------------------
                -- ADMIN ATAU COMMAND TARGET
                ------------------------------------------------------------

                if not isAdmin
                    and not isCommandTarget then

                    return

                end

                ------------------------------------------------------------
                -- FOLLOW KE SENDER
                ------------------------------------------------------------

                _G.BotVars.CommandTarget =
                    sender

                startFollow(
                    sender
                )

                return

            end

            ----------------------------------------------------------------
            -- FOLLOW PLAYER
            --
            -- HANYA ADMIN YANG BOLEH MEMILIH TARGET BARU.
            ----------------------------------------------------------------

            local targetName = nil

            if intent == "follow" and #args > 0 then

                for _, candidate in ipairs({
                    table.concat(args, " "),
                    args[1],
                    args[#args],
                }) do

                    if findPlayerByName(candidate) then

                        targetName = candidate
                        break

                    end

                end

            end

            if targetName then

                ------------------------------------------------------------
                -- TARGET BARU HANYA ADMIN
                ------------------------------------------------------------

                if not isAdmin then
                    return
                end

                ------------------------------------------------------------
                -- FIND PLAYER
                ------------------------------------------------------------

                local target =
                    findPlayerByName(
                        targetName
                    )

                if not target then
                    return
                end

                ------------------------------------------------------------
                -- SET COMMAND TARGET
                ------------------------------------------------------------

                _G.BotVars.CommandTarget =
                    target

                ------------------------------------------------------------
                -- START FOLLOW
                ------------------------------------------------------------

                startFollow(
                    target
                )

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
                            and Players:GetPlayerByUserId(
                                userId
                            )

                        if sender then

                            handleCommand(
                                message.Text,
                                sender
                            )

                        end

                    end
                )

            end

        end

        ----------------------------------------------------------------
        -- FALLBACK CHAT
        ----------------------------------------------------------------

        if not textChatConnected then

            for _, player in ipairs(
                Players:GetPlayers()
            ) do

                player.Chatted:Connect(
                    function(message)

                        handleCommand(
                            message,
                            player
                        )

                    end
                )

            end

        end

        ----------------------------------------------------------------
        -- PLAYER ADDED
        ----------------------------------------------------------------

        if not textChatConnected then

            Players.PlayerAdded:Connect(
                function(player)

                    player.Chatted:Connect(
                        function(message)

                            handleCommand(
                                message,
                                player
                            )

                        end
                    )

                end
            )

        end

        ----------------------------------------------------------------
        -- CHARACTER RESPAWN
        ----------------------------------------------------------------

        LocalPlayer.CharacterAdded:Connect(
            function()

                task.wait(1)

                updateCharacter()

                if _G.BotVars.ActiveMode
                    == "follow"
                    and targetPlayer then

                    startFollow(
                        targetPlayer
                    )

                end

            end
        )

    end
}