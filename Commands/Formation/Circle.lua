-- Circle.lua
-- MasterZ HUB
-- Dynamic circle formation
-- Menghitung ulang formasi berdasarkan bot yang masih online.
-- Jika 10 bot menjadi 8 bot, lingkaran tetap terbentuk penuh.

return {
    Execute = function()

        --------------------------------------------------
        -- SERVICES
        --------------------------------------------------

        local Players = game:GetService("Players")
        local RunService = game:GetService("RunService")
        local TextChatService = game:GetService("TextChatService")
        local ReplicatedStorage = game:GetService("ReplicatedStorage")
        local HttpService = game:GetService("HttpService")

        local LocalPlayer = Players.LocalPlayer

        if not LocalPlayer then
            warn("[Circle] LocalPlayer tidak ditemukan.")
            return
        end

        --------------------------------------------------
        -- GLOBAL MODE SYSTEM
        --------------------------------------------------

        _G.BotVars = _G.BotVars or {}

        local vars = _G.BotVars

        vars.ModeControllers = vars.ModeControllers or {}

        --------------------------------------------------
        -- LOAD ADMIN
        --------------------------------------------------

        local Admin

        local adminOk, adminResult = pcall(function()
            local source = game:HttpGet(
                "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Admin.lua"
            )

            local loader, compileError = loadstring(source)

            if not loader then
                error(compileError)
            end

            return loader()
        end)

        if not adminOk or not adminResult then
            warn("[Circle] Gagal memuat Admin.lua:", adminResult)
            return
        end

        Admin = adminResult

        --------------------------------------------------
        -- LOAD DISTANCE
        --------------------------------------------------

        local Distance

        local distanceOk, distanceResult = pcall(function()
            local source = game:HttpGet(
                "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Distance.lua"
            )

            local loader, compileError = loadstring(source)

            if not loader then
                error(compileError)
            end

            return loader()
        end)

        if not distanceOk or not distanceResult then
            warn(
                "[Circle] Gagal memuat Distance.lua:",
                distanceResult
            )
            return
        end

        Distance = distanceResult

        --------------------------------------------------
        -- LOAD CONFIG
        --
        -- Semua pengaturan Circle ada di Config/Follow.json (kategori
        -- "circle"). File ini tidak menyimpan nilai pengaturan apa pun,
        -- bahkan sementara. Jika config gagal dimuat atau tidak lengkap,
        -- Circle tidak jalan.
        --------------------------------------------------

        local Config = nil

        do
            local ok, result = pcall(function()

                return HttpService:JSONDecode(game:HttpGet(
                    "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Config/Follow.json"
                ))

            end)

            if not ok or type(result) ~= "table" then

                warn(
                    "[Circle] Gagal load Config/Follow.json:",
                    tostring(result)
                )

                return

            end

            local circleConfig = result.circle

            if type(circleConfig) ~= "table" then

                warn(
                    "[Circle] Config/Follow.json: kategori 'circle' wajib ada"
                )

                return

            end

            local requiredTypes = {
                formation = {
                    adminCircleDistance = "number",
                    defaultBotCircleDistance = "number",
                },
                movement = {
                    arrivalTolerance = "number",
                },
                bots = {
                    botOrder = "table",
                },
            }

            for category, keys in pairs(requiredTypes) do

                local section = circleConfig[category]

                if type(section) ~= "table" then

                    warn(
                        "[Circle] Config/Follow.json: kategori 'circle."
                        .. category .. "' wajib ada"
                    )

                    return

                end

                for key, expectedType in pairs(keys) do

                    if type(section[key]) ~= expectedType then

                        warn(
                            "[Circle] Config/Follow.json: 'circle."
                            .. category .. "." .. key
                            .. "' wajib ada dan bertipe " .. expectedType
                        )

                        return

                    end

                end

            end

            Config = circleConfig
        end

        --------------------------------------------------
        -- VARIABLES
        --------------------------------------------------

        local humanoid
        local myHRP

        local circling = false
        local targetPlayer = nil
        local circleConnection = nil

        --------------------------------------------------
        -- NATURAL LANGUAGE (TANPA PREFIX)
        --------------------------------------------------
        -- Perintah ditulis di file ini sendiri (lihat parser di
        -- bawah), tidak memakai Perfix.lua, jadi perintah cukup
        -- ditulis dengan kata biasa:
        --
        -- Lingkaran di sekitar pengirim (Admin atau CommandTarget):
        --   formasi melingkar / formasi lingkar / formasi lingkaran /
        --   lingkar penuh / barisan melingkar
        --
        -- Lingkaran di sekitar pemain lain (HANYA Admin):
        --   circle trevkaro / lingkaran trevkaro
        --
        -- Berhenti (HANYA Admin):
        --   berhenti / stop / bubar / uncircle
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
        -- Lingkaran di sekitar pengirim (Admin atau CommandTarget):
        --   formasi melingkar / formasi lingkar / formasi lingkaran /
        --   lingkar penuh / barisan melingkar
        --
        -- Lingkaran di sekitar pemain lain (HANYA Admin):
        --   formasi melingkar trevkaro / formasi lingkaran trevkaro
        --
        -- Berhenti (HANYA Admin):
        --   berhenti / stop / bubar / uncircle
        --------------------------------------------------

        local INTENTS = {

            circle = {
                Words = {
                    formasi = 1,
                    barisan = 1,

                    melingkar = 1,
                    lingkar = 1,
                    lingkaran = 1,

                    -- Kata pendamping (bernilai 0) untuk "lingkar penuh".
                    penuh = 0,
                },

                Phrases = {
                    ["lingkar penuh"] = 1,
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

        -- Kata perintah circle (formasi melingkar / lingkar / lingkaran,
        -- lingkar penuh, barisan melingkar) ada di INTENTS pada parser
        -- mandiri di atas.

        --------------------------------------------------
        -- FORMATION DISTANCE
        --------------------------------------------------

        local adminCircleDistance = Config.formation.adminCircleDistance
        local defaultBotCircleDistance = Config.formation.defaultBotCircleDistance

        -- Jarak (studs) dari titik tujuan yang dianggap sudah sampai.
        local arrivalTolerance = Config.movement.arrivalTolerance

        --------------------------------------------------
        -- BOT ORDER
        --------------------------------------------------
        -- Urutan prioritas bot.
        -- Bot yang disconnect otomatis dilewati.
        -- Urutan relatif bot yang tersisa tetap konsisten.

local botOrder = Config.bots.botOrder

        --------------------------------------------------
        -- DYNAMIC ACTIVE BOT LIST
        --------------------------------------------------
        -- Hanya bot yang masih berada di server yang dihitung.
        --
        -- Contoh:
        -- 10 bot online = 10 posisi lingkaran
        --  9 bot online =  9 posisi lingkaran
        --  8 bot online =  8 posisi lingkaran
        --
        -- Karakter yang sedang respawn tetap diperhitungkan
        -- selama Player masih berada di server.

        local function getActiveBotOrder()
            local activeBots = {}

            for _, userId in ipairs(botOrder) do
                local numericUserId = tonumber(userId)

                if numericUserId then
                    local player =
                        Players:GetPlayerByUserId(numericUserId)

                    if player then
                        table.insert(
                            activeBots,
                            tostring(player.UserId)
                        )
                    end
                end
            end

            return activeBots
        end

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
                    local ok = pcall(function()
                        channel:SendAsync(message)
                    end)

                    success = ok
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
        -- STOP CIRCLE
        --------------------------------------------------

        local function stopCircle()
            circling = false
            targetPlayer = nil

            if circleConnection then
                circleConnection:Disconnect()
                circleConnection = nil
            end

            if humanoid then
                humanoid.AutoRotate = true
            end
        end

        --------------------------------------------------
        -- REGISTER CONTROLLER
        --------------------------------------------------

        vars.ModeControllers.circle = stopCircle

        --------------------------------------------------
        -- STOP OTHER MODES
        --------------------------------------------------

        local function stopOtherModes()
            for name, stopFunction in pairs(
                vars.ModeControllers
            ) do
                if name ~= "circle"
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

            -- Exact username / display name
            for _, player in ipairs(Players:GetPlayers()) do
                if player.Name:lower() == name
                    or player.DisplayName:lower() == name then

                    return player
                end
            end

            -- Username prefix
            for _, player in ipairs(Players:GetPlayers()) do
                if player.Name:lower():sub(1, #name) == name then
                    return player
                end
            end

            -- Display name prefix
            for _, player in ipairs(Players:GetPlayers()) do
                if player.DisplayName:lower():sub(1, #name) == name then
                    return player
                end
            end

            return nil
        end

        --------------------------------------------------
        -- START CIRCLE
        --------------------------------------------------

        local function startCircle(player)
            if not player then
                return
            end

            --------------------------------------------------
            -- VALIDATE TARGET
            --------------------------------------------------

            if not player:IsDescendantOf(Players) then
                warn("[Circle] Target tidak berada di server.")
                return
            end

            --------------------------------------------------
            -- STOP OTHER MODES
            --------------------------------------------------

            stopOtherModes()

            --------------------------------------------------
            -- SET ACTIVE MODE
            --------------------------------------------------

            vars.ActiveMode = "circle"

            --------------------------------------------------
            -- STOP OLD CONNECTION
            --------------------------------------------------

            if circleConnection then
                circleConnection:Disconnect()
                circleConnection = nil
            end

            --------------------------------------------------
            -- SET TARGET
            --------------------------------------------------

            circling = true
            targetPlayer = player
            vars.CommandTarget = player

            --------------------------------------------------
            -- DISPLAY ACTIVE BOT COUNT
            --------------------------------------------------

            local activeBots = getActiveBotOrder()

            print(
                "[Circle] Target:",
                player.Name
            )

            print(
                "[Circle] Bot online:",
                #activeBots,
                "dari",
                #botOrder
            )

            if #activeBots == 0 then
                warn("[Circle] Tidak ada bot yang terdaftar dan online.")
                stopCircle()
                return
            end

            --------------------------------------------------
            -- VALIDATE LOCAL BOT
            --------------------------------------------------

            local myIndex =
                table.find(
                    activeBots,
                    tostring(LocalPlayer.UserId)
                )

            if not myIndex then
                warn(
                    "[Circle] Bot ini tidak terdaftar dalam daftar bot aktif:",
                    LocalPlayer.Name
                )

                stopCircle()
                return
            end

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
            -- CIRCLE LOOP
            --------------------------------------------------

            circleConnection =
                RunService.Heartbeat:Connect(function()

                    --------------------------------------------------
                    -- VALIDATE MODE
                    --------------------------------------------------

                    if vars.ActiveMode ~= "circle" then
                        stopCircle()
                        return
                    end

                    if not circling then
                        return
                    end

                    if not humanoid
                        or not myHRP
                        or not myHRP.Parent then

                        return
                    end

                    if not targetPlayer
                        or not targetPlayer:IsDescendantOf(Players) then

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
                    -- RECALCULATE ACTIVE BOTS
                    --------------------------------------------------
                    -- Penting:
                    -- Hitung ulang setiap update sehingga ketika bot
                    -- disconnect, posisi bot yang tersisa bergeser
                    -- menjadi lingkaran baru tanpa celah.
                    --------------------------------------------------

                    local currentActiveBots =
                        getActiveBotOrder()

                    local totalBots =
                        #currentActiveBots

                    if totalBots == 0 then
                        return
                    end

                    local currentIndex =
                        table.find(
                            currentActiveBots,
                            tostring(LocalPlayer.UserId)
                        )

                    if not currentIndex then
                        -- Bot tidak lagi terdeteksi dalam daftar aktif.
                        return
                    end

                    --------------------------------------------------
                    -- CIRCLE RADIUS
                    --------------------------------------------------

                    local radius =
                        defaultBotCircleDistance

                    local targetIsAdmin = false

                    pcall(function()
                        targetIsAdmin =
                            Admin:IsAdmin(targetPlayer)
                    end)

                    if targetIsAdmin then
                        radius = adminCircleDistance
                    end

                    local specialDistance =
                        Distance:GetDistance(
                            tostring(LocalPlayer.UserId),
                            tostring(targetPlayer.UserId)
                        )

                    if specialDistance then
                        radius = specialDistance
                    end

                    --------------------------------------------------
                    -- RECALCULATE ANGLE
                    --------------------------------------------------
                    -- Angle menggunakan jumlah bot AKTIF, bukan
                    -- jumlah bot yang terdaftar di botOrder.
                    --
                    -- 8 bot  = 360 / 8 = 45 derajat
                    -- 9 bot  = 360 / 9 = 40 derajat
                    -- 10 bot = 360 / 10 = 36 derajat
                    --------------------------------------------------

                    local angle =
                        ((currentIndex - 1) / totalBots)
                        * math.pi * 2

                    local forward =
                        targetHRP.CFrame.LookVector

                    local right =
                        targetHRP.CFrame.RightVector

                    local offset =
                        (forward * math.cos(angle))
                        +
                        (right * math.sin(angle))

                    local targetPosition =
                        targetHRP.Position
                        +
                        (offset * radius)

                    --------------------------------------------------
                    -- DISTANCE TO POSITION
                    --------------------------------------------------

                    local distanceToTarget =
                        (
                            myHRP.Position
                            -
                            targetPosition
                        ).Magnitude

                    --------------------------------------------------
                    -- MOVE BOT
                    --------------------------------------------------

                    if distanceToTarget > arrivalTolerance then
                        humanoid.AutoRotate = true

                        humanoid:MoveTo(
                            targetPosition
                        )

                        return
                    end

                    --------------------------------------------------
                    -- FACE CENTER
                    --------------------------------------------------

                    humanoid.AutoRotate = false

                    local lookPosition =
                        Vector3.new(
                            targetHRP.Position.X,
                            myHRP.Position.Y,
                            targetHRP.Position.Z
                        )

                    if (lookPosition - myHRP.Position).Magnitude > 0.01 then
                        myHRP.CFrame =
                            CFrame.lookAt(
                                myHRP.Position,
                                lookPosition
                            )
                    end
                end)
        end

        --------------------------------------------------
        -- HANDLE COMMAND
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

            local intent, args = classify(message)

            if not intent then
                return
            end

            local commandTarget =
                vars.CommandTarget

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
                commandTarget = nil

            end

            --------------------------------------------------
            -- STOP (berhenti / stop / bubar / uncircle)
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

                print("[Circle] Semua mode dihentikan oleh admin.")
                return
            end

            --------------------------------------------------
            -- CIRCLE (tanpa nama)
            --------------------------------------------------

            if intent == "circle" and #args == 0 then
                if not isAdmin and sender ~= commandTarget then
                    return
                end

                startCircle(sender)
                return
            end

            --------------------------------------------------
            -- CIRCLE <nama pemain>
            -- Only an admin can select a new target.
            --------------------------------------------------

            local targetName = nil

            if intent == "circle" and #args > 0 then

                targetName =
                    resolveTarget(args, findPlayerByName)
                    or table.concat(args, " ")

            end

            if targetName then
                if not isAdmin then
                    return
                end

                local target =
                    findPlayerByName(targetName)

                if not target then
                    warn(
                        "[Circle] Player tidak ditemukan:",
                        targetName
                    )

                    return
                end

                startCircle(target)
                return
            end
        end

        --------------------------------------------------
        -- CHAT CONNECTION
        --------------------------------------------------
        -- Gunakan chat modern jika tersedia.
        -- Fallback Chatted hanya dipakai jika RBXGeneral tidak ada,
        -- agar satu command tidak memulai formasi dua kali.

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
            --------------------------------------------------
            -- LEGACY CHAT FALLBACK
            --------------------------------------------------

            local function connectPlayer(player)
                player.Chatted:Connect(function(message)
                    handleCommand(
                        message,
                        player
                    )
                end)
            end

            for _, player in ipairs(Players:GetPlayers()) do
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

            if vars.ActiveMode == "circle"
                and targetPlayer then

                startCircle(targetPlayer)
            end
        end)

        --------------------------------------------------
        -- DONE
        --------------------------------------------------

        print("[Circle] Dynamic Circle system loaded.")
        print("[Circle] Bot online akan dihitung ulang otomatis.")
        print("[Circle] Ketik circle atau lingkaran untuk membentuk ulang lingkaran.")
    end
}