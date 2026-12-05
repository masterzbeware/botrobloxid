return {
    Execute = function()

        ----------------------------------------------------------------
        -- SERVICES
        ----------------------------------------------------------------

        local Players = game:GetService("Players")
        local TextChatService = game:GetService("TextChatService")

        local LocalPlayer = Players.LocalPlayer

        if not LocalPlayer then
            warn("[Greeting] LocalPlayer tidak ditemukan.")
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

        local Admin

        do
            local success, result = pcall(function()

                return loadstring(game:HttpGet(
                    "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Admin.lua"
                ))()

            end)

            if success and result then

                Admin = result

            else

                warn("[Greeting] Gagal load Admin.lua.")
                return

            end
        end


        ----------------------------------------------------------------
        -- NATURAL LANGUAGE (TANPA PREFIX)
        --
        -- Perintah ditulis di file ini sendiri (lihat parser di bawah),
        -- tidak memakai Perfix.lua.
        --
        -- Beri salam di sekitar pengirim (Admin atau CommandTarget):
        --   beri salam / Beri salam!
        --
        -- Beri salam untuk pemain lain (HANYA Admin):
        --   beri salam trevkaro
        --
        -- Setelah perintah diterima, SEMUA bot (Bot 1, 2, 3, dst):
        --   1. mengirim chat "Selamat, Siang semua" atau
        --      "Selamat, Malam semua" sesuai waktu nyata (lihat
        --      pengaturan waktu di bawah), berurutan dari Bot 1
        --   2. memainkan animasi salam
        --
        -- Berhenti (HANYA Admin):
        --   berhenti / stop / bubar / unsalam / siap grak / tegak grak
        --
        -- siap grak / tegak grak juga boleh oleh CommandTarget
        -- (pemain yang sedang diikuti bot), dan hanya menghentikan
        -- animasi salam.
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
        -- Format satu perintah (intent) pada NLP.Intents:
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

        -- Kata negasi: "jangan <perintah>" berarti kebalikannya.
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

        -- Mengembalikan: nama_intent, args, skor
        -- atau nil jika pesan bukan perintah.
        -- args = sisa kata yang tidak dikenal (misalnya nama pemain).
        local function classify(text, intents)
            text = tostring(text or "")

            if type(intents) ~= "table" then
                return nil
            end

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

            for name, def in pairs(intents) do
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
                for name, def in pairs(intents) do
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

            for name, def in pairs(intents) do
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
            for name, def in pairs(intents) do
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

        -- Memilih nama pemain dari sisa kata (args): seluruh kata
        -- digabung, lalu kata pertama, lalu kata terakhir.
        local function resolveTarget(args, finder)
            if type(args) ~= "table" or #args == 0 then
                return nil
            end

            for _, candidate in ipairs({
                table.concat(args, " "),
                args[1],
                args[#args],
            }) do

                if candidate and finder(candidate) then
                    return candidate
                end

            end

            return nil
        end

        ----------------------------------------------------------------
        -- DAFTAR PERINTAH FILE INI
        ----------------------------------------------------------------

        local NLP = {
            Intents = {},
            Classify = classify,
            ResolveTarget = resolveTarget,
        }

        do

            -- Berhenti (menghentikan semua mode)
            NLP.Intents.stop = {
                Threshold = 3,
                Priority = 1,
                StrictRemainder = true,

                Words = {
                    berhenti = 3,
                    hentikan = 3,
                    stop = 3,
                    setop = 3,
                    halt = 3,
                    bubar = 3,
                },
            }

            NLP.Intents.greeting =
                NLP.Intents.greeting
                or {
                    Words = {
                        -- Kata "salam" lemah (bernilai 1): baru berarti
                        -- jika dipasangkan dengan "beri" lewat Phrases
                        -- di bawah.
                        salam = 1,

                        -- Kata pendamping (bernilai 0): dikenali supaya
                        -- tidak dianggap nama pemain, tapi tidak memicu
                        -- perintah sendirian.
                        beri = 0,
                    },

                    -- Frasa perintah (poin tambahan), sehingga hanya
                    -- "beri salam" yang memicu perintah.
                    Phrases = {
                        ["beri salam"] = 1,
                    },
                }

            -- Siap grak / tegak grak: dianggap perintah berhenti.
            -- Definisi sama dengan Carry.lua dan Salute.lua (carrystop),
            -- supaya tidak bentrok siapa pun yang dimuat lebih dulu.
            NLP.Intents.carrystop =
                NLP.Intents.carrystop
                or {
                    Threshold = 2,
                    Priority = -1,
                    StrictRemainder = true,

                    Words = {
                        grak = 2,
                        tegak = 0,
                    },
                }

            NLP.Intents.ungreeting =
                NLP.Intents.ungreeting
                or {
                    Threshold = 3,
                    Priority = 1,
                    StrictRemainder = true,

                    Words = {
                        unsalam = 3,
                        ungreeting = 3,
                    },
                }

        end


        ----------------------------------------------------------------
        -- FE ANIMATION ID
        ----------------------------------------------------------------

        local GREETING_ANIMATION_ID =
            "124124367946122"


        ----------------------------------------------------------------
        -- PESAN CHAT
        ----------------------------------------------------------------

        -- Pesan pertama: dikirim semua bot.
        local ACK_MESSAGE =
            "Siap, Laksanakan"

        -- Pesan kedua: dikirim semua bot setelah pesan pertama
        -- selesai dikirim semua bot. Siang atau malam ditentukan
        -- dari waktu nyata (lihat getGreetingMessage).
        local DAY_GREETING_MESSAGE =
            "Selamat, Siang semua"

        local NIGHT_GREETING_MESSAGE =
            "Selamat, Malam semua"


        ----------------------------------------------------------------
        -- PENGATURAN WAKTU (SIANG / MALAM)
        --
        -- Waktu nyata dihitung dari jam UTC ditambah selisih zona
        -- waktu di bawah, jadi hasilnya tidak bergantung pada
        -- pengaturan jam perangkat.
        --
        -- 7 = WIB. Ubah ke 8 untuk WITA, atau 9 untuk WIT.
        --
        -- Siang = jam 06:00 - 17:59, Malam = jam 18:00 - 05:59.
        ----------------------------------------------------------------

        local TIMEZONE_OFFSET_HOURS = 7
        local DAY_START_HOUR = 6
        local NIGHT_START_HOUR = 18


        ----------------------------------------------------------------
        -- PENGATURAN JEDA CHAT (detik)
        ----------------------------------------------------------------

        -- Jeda awal setelah perintah diterima sebelum bot pertama
        -- mengirim chat.
        local CHAT_START_DELAY = 0.5

        -- Jeda antar bot, supaya chat muncul berurutan Bot 1, 2, 3, dst.
        local CHAT_SPACING = 0.6

        -- Jeda antara bot terakhir mengirim pesan pertama dan bot
        -- pertama mengirim pesan kedua.
        local SECOND_MESSAGE_GAP = 1.5


        ----------------------------------------------------------------
        -- URUTAN BOT
        --
        -- Sama dengan modul lain: urutan berdasarkan UserId. Dipakai
        -- untuk menentukan giliran chat tiap bot (Bot 1, 2, 3, dst).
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

        }


        ----------------------------------------------------------------
        -- VARIABLES
        ----------------------------------------------------------------

        local greetingTrack = nil
        local playing = false

        local greetingGeneration = 0


        ----------------------------------------------------------------
        -- GET CHARACTER
        ----------------------------------------------------------------

        local function getCharacter()

            return LocalPlayer.Character
                or LocalPlayer.CharacterAdded:Wait()

        end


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
                        game:GetService("ReplicatedStorage"):FindFirstChild(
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


        ----------------------------------------------------------------
        -- PESAN SALAM SESUAI WAKTU NYATA
        ----------------------------------------------------------------

        local function getGreetingMessage()

            local now = os.date(
                "!*t",
                os.time() + (TIMEZONE_OFFSET_HOURS * 3600)
            )

            if now.hour >= DAY_START_HOUR
                and now.hour < NIGHT_START_HOUR then

                return DAY_GREETING_MESSAGE

            end

            return NIGHT_GREETING_MESSAGE

        end


        ----------------------------------------------------------------
        -- DAFTAR BOT AKTIF (YANG ADA DI SERVER, SESUAI botOrder)
        ----------------------------------------------------------------

        local function getActiveBots()

            local activeBots = {}

            for _, botUserId in ipairs(botOrder) do

                if Players:GetPlayerByUserId(
                    tonumber(botUserId)
                ) then

                    table.insert(
                        activeBots,
                        botUserId
                    )

                end

            end

            return activeBots

        end


        ----------------------------------------------------------------
        -- RESTORE NORMAL ANIMATION
        ----------------------------------------------------------------

        local function restoreNormalAnimation(generation)

            local character =
                LocalPlayer.Character

            if not character then
                return
            end

            local humanoid =
                character:FindFirstChildOfClass(
                    "Humanoid"
                )

            if not humanoid then
                return
            end


            ------------------------------------------------------------
            -- VALIDATE GENERATION
            ------------------------------------------------------------

            if generation
                and generation ~= greetingGeneration then

                return
            end


            ------------------------------------------------------------
            -- STOP GREETING TRACK
            ------------------------------------------------------------

            if greetingTrack then

                local oldTrack =
                    greetingTrack

                greetingTrack = nil

                pcall(function()
                    oldTrack:Stop(0.15)
                end)

            end


            ------------------------------------------------------------
            -- STOP ACTION TRACKS
            ------------------------------------------------------------

            local animator =
                humanoid:FindFirstChildOfClass(
                    "Animator"
                )

            if animator then

                for _, track in ipairs(
                    animator:GetPlayingAnimationTracks()
                ) do

                    if track.Priority
                        == Enum.AnimationPriority.Action
                        or track.Priority
                        == Enum.AnimationPriority.Action2
                        or track.Priority
                        == Enum.AnimationPriority.Action3
                        or track.Priority
                        == Enum.AnimationPriority.Action4 then

                        pcall(function()
                            track:Stop(0.15)
                        end)

                    end

                end

            end


            ------------------------------------------------------------
            -- RESTART DEFAULT ANIMATE SCRIPT
            ------------------------------------------------------------

            local animateScript =
                character:FindFirstChild("Animate")

            if animateScript
                and animateScript:IsA("LocalScript") then

                pcall(function()
                    animateScript.Enabled = false
                end)

                task.wait()


                --------------------------------------------------------
                -- VALIDATE GENERATION AGAIN
                --------------------------------------------------------

                if generation
                    and generation ~= greetingGeneration then

                    return
                end

                pcall(function()
                    animateScript.Enabled = true
                end)

            end


            ------------------------------------------------------------
            -- FORCE HUMANOID BACK TO RUNNING
            ------------------------------------------------------------

            if generation
                and generation ~= greetingGeneration then

                return
            end

            pcall(function()

                humanoid:ChangeState(
                    Enum.HumanoidStateType.Running
                )

            end)


            ------------------------------------------------------------
            -- DELAYED RUNNING STATE
            ------------------------------------------------------------

            local cleanupGeneration =
                generation or greetingGeneration

            task.defer(function()

                task.wait(0.1)

                if cleanupGeneration
                    ~= greetingGeneration then

                    return
                end

                if humanoid
                    and humanoid.Parent then

                    pcall(function()

                        humanoid:ChangeState(
                            Enum.HumanoidStateType.Running
                        )

                    end)

                end

            end)


            print(
                "[Greeting] Animasi normal dipulihkan."
            )

        end


        ----------------------------------------------------------------
        -- STOP GREETING
        ----------------------------------------------------------------

        local function stopGreeting()

            ------------------------------------------------------------
            -- INVALIDATE SEMUA PROSES LAMA
            -- (termasuk chat yang belum terkirim)
            ------------------------------------------------------------

            greetingGeneration =
                greetingGeneration + 1

            local generation =
                greetingGeneration

            playing = false


            ------------------------------------------------------------
            -- STOP TRACK
            ------------------------------------------------------------

            if greetingTrack then

                local oldTrack =
                    greetingTrack

                greetingTrack = nil

                pcall(function()
                    oldTrack:Stop(0.15)
                end)

            end


            ------------------------------------------------------------
            -- RESTORE ANIMATION
            ------------------------------------------------------------

            restoreNormalAnimation(
                generation
            )

            ------------------------------------------------------------
            -- PENTING:
            -- JANGAN CLEAR CommandTarget DI SINI
            --
            -- Supaya setelah Greeting:
            -- Target masih bisa follow
            -- Target masih bisa frontline
            -- Target masih bisa circle
            -- Target masih bisa fourline
            -- dll.
            ------------------------------------------------------------

        end


        ----------------------------------------------------------------
        -- REGISTER CONTROLLER
        ----------------------------------------------------------------

        _G.BotVars.ModeControllers.greeting =
            stopGreeting


        ----------------------------------------------------------------
        -- STOP OTHER MODES
        ----------------------------------------------------------------

        local function stopOtherModes()

            for name, stopFunction in pairs(
                _G.BotVars.ModeControllers
            ) do

                if name ~= "greeting"
                    and type(stopFunction) == "function" then

                    pcall(function()
                        stopFunction()
                    end)

                end

            end

        end


        ----------------------------------------------------------------
        -- JADWALKAN CHAT (SIAP, LAKSANAKAN -> SELAMAT SIANG/MALAM)
        --
        -- Semua bot mengirim pesan pertama berurutan (Bot 1, 2, 3,
        -- dst). Setelah bot terakhir selesai, semua bot mengirim
        -- pesan kedua, juga berurutan. Chat yang belum terkirim
        -- dibatalkan jika ada perintah baru atau stop.
        ----------------------------------------------------------------

        local function scheduleGreetingChat(generation)

            local activeBots =
                getActiveBots()

            local myIndex =
                table.find(
                    activeBots,
                    tostring(LocalPlayer.UserId)
                )

            if not myIndex then

                warn(
                    "[Greeting] Bot ini tidak ada di botOrder:",
                    LocalPlayer.Name,
                    "| Giliran chat disamakan dengan Bot 1."
                )

                myIndex = 1

            end

            local activeCount =
                math.max(#activeBots, 1)

            local firstAt =
                CHAT_START_DELAY
                + ((myIndex - 1) * CHAT_SPACING)

            -- Pesan "Siap, Laksanakan" tidak dikirim lagi, jadi chat salam
            -- langsung dikirim pada giliran bot ini (sama dengan firstAt).
            local secondAt = firstAt

            task.spawn(function()

                local startTime = os.clock()

                local function waitUntil(offset)

                    while os.clock() < startTime + offset do

                        if generation ~= greetingGeneration then
                            return false
                        end

                        task.wait(0.05)

                    end

                    return generation == greetingGeneration

                end


                ----------------------------------------------------
                -- PESAN 1: SIAP, LAKSANAKAN
                ----------------------------------------------------

                if not waitUntil(firstAt) then
                    return
                end

                -- (pesan "Siap, Laksanakan" tidak dikirim lagi)


                ----------------------------------------------------
                -- PESAN 2: SELAMAT SIANG / MALAM SEMUA
                ----------------------------------------------------

                if not waitUntil(secondAt) then
                    return
                end

                sendChat(getGreetingMessage())

            end)

        end


        ----------------------------------------------------------------
        -- PLAY GREETING
        --
        -- silent = true: hanya memainkan animasi (tanpa chat). Dipakai
        -- saat bot respawn supaya chat tidak terkirim dua kali.
        ----------------------------------------------------------------

        local function playGreeting(targetPlayer, silent)

            ------------------------------------------------------------
            -- NEW GENERATION
            ------------------------------------------------------------

            greetingGeneration =
                greetingGeneration + 1

            local generation =
                greetingGeneration


            ------------------------------------------------------------
            -- SET ACTIVE MODE
            ------------------------------------------------------------

            _G.BotVars.ActiveMode =
                "greeting"


            ------------------------------------------------------------
            -- SET COMMAND TARGET
            ------------------------------------------------------------

            if targetPlayer then

                _G.BotVars.CommandTarget =
                    targetPlayer

            end


            ------------------------------------------------------------
            -- STOP MODE LAIN
            ------------------------------------------------------------

            stopOtherModes()


            ------------------------------------------------------------
            -- VALIDATE GENERATION
            ------------------------------------------------------------

            if generation
                ~= greetingGeneration then

                return

            end


            ------------------------------------------------------------
            -- JADWALKAN CHAT
            ------------------------------------------------------------

            if not silent then

                scheduleGreetingChat(generation)

            end


            ------------------------------------------------------------
            -- STOP PREVIOUS GREETING
            ------------------------------------------------------------

            if greetingTrack then

                local oldTrack =
                    greetingTrack

                greetingTrack = nil

                pcall(function()
                    oldTrack:Stop(0.1)
                end)

            end


            ------------------------------------------------------------
            -- GET CHARACTER
            ------------------------------------------------------------

            local character =
                getCharacter()

            local humanoid =
                character:FindFirstChildOfClass(
                    "Humanoid"
                )

            if not humanoid then

                warn(
                    "[Greeting] Humanoid tidak ditemukan."
                )

                return

            end


            ------------------------------------------------------------
            -- BERHENTI BERGERAK DULU
            --
            -- Emote hanya bisa dimainkan saat Humanoid berdiri diam.
            -- Bot yang baru selesai mengikuti masih berlari, jadi
            -- percobaan pertama sering gagal. Karena itu bot dihentikan
            -- dulu dan percobaan diperpanjang.
            ------------------------------------------------------------

            pcall(function()

                local root =
                    character:FindFirstChild(
                        "HumanoidRootPart"
                    )

                if root then
                    humanoid:MoveTo(root.Position)
                end

            end)

            local maxAttempts = 15
            local success = false
            local result = nil

            for attempt = 1, maxAttempts do

                --------------------------------------------------------
                -- COMMAND SUDAH BERGANTI
                --------------------------------------------------------

                if generation
                    ~= greetingGeneration then

                    return

                end


                --------------------------------------------------------
                -- PLAY FE ANIMATION
                --------------------------------------------------------

                -- PlayEmoteAndGetAnimTrackById mengembalikan DUA nilai:
                -- (berhasil, AnimationTrack). Keduanya harus ditangkap,
                -- kalau tidak, track yang tersimpan hanya "true".
                local ok, emoteResult, emoteTrack =
                    pcall(function()

                        return humanoid:
                            PlayEmoteAndGetAnimTrackById(
                                tonumber(GREETING_ANIMATION_ID)
                                or GREETING_ANIMATION_ID
                            )

                    end)

                local track = nil

                if ok then

                    if typeof(emoteResult) == "Instance" then

                        track = emoteResult

                    elseif emoteResult == true
                        and typeof(emoteTrack) == "Instance" then

                        track = emoteTrack

                    end

                end

                if track then

                    success = true
                    result = track

                    break

                end

                result = emoteResult


                --------------------------------------------------------
                -- RETRY
                --------------------------------------------------------

                if attempt < maxAttempts then

                    task.wait(0.1)

                end

            end


            ----------------------------------------------------------------
            -- CADANGAN: MAINKAN LANGSUNG LEWAT ANIMATOR
            --
            -- Jika emote tetap ditolak, animasi dimainkan langsung
            -- dengan prioritas Action.
            ----------------------------------------------------------------

            if not success
                and generation == greetingGeneration then

                local animator =
                    humanoid:FindFirstChildOfClass(
                        "Animator"
                    )

                if animator then

                    local loadOk, loadedTrack =
                        pcall(function()

                            local animation =
                                Instance.new("Animation")

                            animation.AnimationId =
                                "rbxassetid://"
                                .. tostring(GREETING_ANIMATION_ID)

                            local newTrack =
                                animator:LoadAnimation(
                                    animation
                                )

                            newTrack.Priority =
                                Enum.AnimationPriority.Action

                            newTrack.Looped = false

                            newTrack:Play(0.1)

                            return newTrack

                        end)

                    if loadOk and loadedTrack then

                        success = true
                        result = loadedTrack

                    else

                        result = loadedTrack

                    end

                end

            end


            ----------------------------------------------------------------
            -- VALIDATE GENERATION AFTER RETRY
            ----------------------------------------------------------------

            if generation
                ~= greetingGeneration then

                if result then

                    pcall(function()
                        result:Stop(0)
                    end)

                end

                return

            end


            ----------------------------------------------------------------
            -- RESULT
            ----------------------------------------------------------------

            if success and result then

                greetingTrack = result
                playing = true

                print(
                    "[Greeting] FE Animation berhasil dimainkan:",
                    GREETING_ANIMATION_ID,
                    "| Bot:",
                    LocalPlayer.Name,
                    "| Target:",
                    _G.BotVars.CommandTarget
                        and _G.BotVars.CommandTarget.Name
                        or "None"
                )


                --------------------------------------------------------
                -- MONITOR TRACK
                --------------------------------------------------------

                task.spawn(function()

                    local track = result

                    local trackGeneration =
                        generation

                    if not track then
                        return
                    end

                    pcall(function()
                        track.Stopped:Wait()
                    end)


                    ----------------------------------------------------
                    -- CLEANUP ONLY IF STILL SAME TRACK
                    ----------------------------------------------------

                    if greetingTrack == track
                        and playing
                        and trackGeneration
                            == greetingGeneration then

                        greetingTrack = nil

                    end

                end)

            else

                warn(
                    "[Greeting] FE Animation gagal dimainkan setelah",
                    maxAttempts,
                    "percobaan.",
                    "| Bot:",
                    LocalPlayer.Name,
                    "| Last Error:",
                    result
                )

            end

        end


        ----------------------------------------------------------------
        -- FIND PLAYER
        ----------------------------------------------------------------

        local function findPlayerByName(name)

            if not name or name == "" then
                return nil
            end

            local search =
                name:lower()

            ------------------------------------------------------------
            -- EXACT MATCH
            ------------------------------------------------------------

            for _, player in ipairs(
                Players:GetPlayers()
            ) do

                if player.Name:lower()
                    == search then

                    return player

                end

            end


            ------------------------------------------------------------
            -- PREFIX MATCH
            ------------------------------------------------------------

            for _, player in ipairs(
                Players:GetPlayers()
            ) do

                if player.Name:lower():sub(
                    1,
                    #search
                ) == search then

                    return player

                end

            end

            return nil

        end


        ----------------------------------------------------------------
        -- COMMAND HANDLER
        ----------------------------------------------------------------

        local function handleCommand(
            message,
            sender
        )

            if not message or not sender then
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

            local intent, args

            if NLP then

                intent, args = NLP.Classify(
                    message,
                    NLP.Intents
                )

            end

            if not intent then
                return
            end


            ----------------------------------------------------------------
            -- TEGAK GRAK / SIAP GRAK oleh CommandTarget (bukan admin)
            --
            -- Pemain yang sedang diikuti bot cukup menghentikan
            -- animasi salam. CommandTarget dan mode lain
            -- (follow, formasi) tidak dihentikan.
            ----------------------------------------------------------------

            if intent == "carrystop"
                and not isAdmin
                and isCommandTarget then

                if playing
                    or _G.BotVars.ActiveMode == "greeting" then

                    print(
                        "[Greeting] Tegak grak | CommandTarget:",
                        sender.Name
                    )

                    if _G.BotVars.ActiveMode == "greeting" then

                        _G.BotVars.ActiveMode = nil

                    end

                    stopGreeting()

                end

                return

            end


            ----------------------------------------------------------------
            -- STOP (berhenti / stop / bubar)
            --
            -- HANYA ADMIN
            ----------------------------------------------------------------

            if intent == "stop"
                or intent == "carrystop" then

                if not isAdmin then

                    print(
                        "[Greeting] stop ditolak:",
                        sender.Name,
                        "bukan Admin."
                    )

                    return

                end


                print(
                    "[Greeting] Stop | Admin:",
                    sender.Name
                )


                --------------------------------------------------------
                -- CLEAR GLOBAL MODE
                --------------------------------------------------------

                _G.BotVars.ActiveMode = nil
                _G.BotVars.CommandTarget = nil


                --------------------------------------------------------
                -- STOP SEMUA MODE
                --------------------------------------------------------

                for _, stopFunction in pairs(
                    _G.BotVars.ModeControllers
                ) do

                    if type(stopFunction)
                        == "function" then

                        pcall(function()
                            stopFunction()
                        end)

                    end

                end

                return

            end


            ----------------------------------------------------------------
            -- UNSALAM
            --
            -- HANYA ADMIN
            ----------------------------------------------------------------

            if intent == "ungreeting" then

                if not isAdmin then

                    print(
                        "[Greeting] unsalam ditolak:",
                        sender.Name,
                        "bukan Admin."
                    )

                    return

                end


                print(
                    "[Greeting] UnSalam | Admin:",
                    sender.Name
                )


                if _G.BotVars.ActiveMode
                    == "greeting" then

                    _G.BotVars.ActiveMode = nil

                end


                stopGreeting()

                return

            end


            ----------------------------------------------------------------
            -- BERI SALAM (tanpa nama)
            --
            -- ADMIN:
            --     beri salam
            --     -> Target = Admin
            --
            -- COMMAND TARGET:
            --     beri salam
            --     -> Target = dirinya sendiri
            --
            -- PLAYER BIASA:
            --     ditolak
            ----------------------------------------------------------------

            if intent == "greeting" and #args == 0 then

                if not isAdmin
                    and not isCommandTarget then

                    print(
                        "[Greeting] beri salam ditolak:",
                        sender.Name
                    )

                    return

                end


                print(
                    "[Greeting] Command diterima | Sender:",
                    sender.Name,
                    "| Admin:",
                    isAdmin,
                    "| CommandTarget:",
                    isCommandTarget
                )


                --------------------------------------------------------
                -- TARGET = SENDER
                --------------------------------------------------------

                _G.BotVars.CommandTarget =
                    sender


                playGreeting(sender)

                return

            end


            ----------------------------------------------------------------
            -- BERI SALAM <nama pemain>
            --
            -- HANYA ADMIN
            ----------------------------------------------------------------

            local targetName = nil

            if intent == "greeting" and #args > 0 then

                targetName =
                    NLP.ResolveTarget(
                        args,
                        findPlayerByName
                    )

            end

            if targetName then

                if not isAdmin then

                    print(
                        "[Greeting] Target command ditolak:",
                        sender.Name,
                        "bukan Admin."
                    )

                    return

                end


                local target =
                    findPlayerByName(targetName)

                if not target then

                    warn(
                        "[Greeting] Player tidak ditemukan:",
                        targetName
                    )

                    return

                end


                print(
                    "[Greeting] Target dipilih:",
                    target.Name,
                    "| Admin:",
                    sender.Name
                )


                _G.BotVars.CommandTarget =
                    target


                playGreeting(target)

                return

            end

        end


        ----------------------------------------------------------------
        -- CHAT HANDLER
        ----------------------------------------------------------------

        local connectedPlayers = {}


        local function connectPlayerChat(player)

            if connectedPlayers[player] then
                return
            end

            connectedPlayers[player] = true

            player.Chatted:Connect(
                function(message)

                    handleCommand(
                        message,
                        player
                    )

                end
            )

        end


        ----------------------------------------------------------------
        -- EXISTING PLAYERS
        ----------------------------------------------------------------

        for _, player in ipairs(
            Players:GetPlayers()
        ) do

            connectPlayerChat(player)

        end


        ----------------------------------------------------------------
        -- PLAYER ADDED
        ----------------------------------------------------------------

        Players.PlayerAdded:Connect(
            function(player)

                connectPlayerChat(player)

            end
        )


        ----------------------------------------------------------------
        -- PLAYER REMOVING
        ----------------------------------------------------------------

        Players.PlayerRemoving:Connect(
            function(player)

                connectedPlayers[player] = nil

            end
        )


        ----------------------------------------------------------------
        -- CHARACTER RESPAWN
        ----------------------------------------------------------------

        LocalPlayer.CharacterAdded:Connect(
            function()

                task.wait(1)


                --------------------------------------------------------
                -- INVALIDATE TRACK LAMA
                --------------------------------------------------------

                greetingGeneration =
                    greetingGeneration + 1

                local generation =
                    greetingGeneration

                greetingTrack = nil
                playing = false


                --------------------------------------------------------
                -- JIKA MASIH MODE GREETING
                --------------------------------------------------------

                if _G.BotVars.ActiveMode
                    == "greeting" then

                    task.wait(0.5)


                    ----------------------------------------------------
                    -- PASTIKAN BELUM ADA COMMAND BARU
                    ----------------------------------------------------

                    if generation
                        ~= greetingGeneration then

                        return

                    end


                    ----------------------------------------------------
                    -- AMBIL TARGET LAMA
                    ----------------------------------------------------

                    local target =
                        _G.BotVars.CommandTarget


                    ----------------------------------------------------
                    -- PLAY GREETING LAGI (TANPA CHAT)
                    ----------------------------------------------------

                    playGreeting(target, true)

                end

            end
        )


        ----------------------------------------------------------------
        -- READY
        ----------------------------------------------------------------

        print(
            "[Greeting] Loaded untuk:",
            LocalPlayer.Name,
            "| FE Animation:",
            GREETING_ANIMATION_ID
        )

    end
}
