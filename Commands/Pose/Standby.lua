return {
    Execute = function()

        ----------------------------------------------------------------
        -- SERVICES
        ----------------------------------------------------------------

        local Players = game:GetService("Players")
        local TextChatService = game:GetService("TextChatService")

        local LocalPlayer = Players.LocalPlayer

        if not LocalPlayer then
            warn("[Standby] LocalPlayer tidak ditemukan.")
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
                warn("[Standby] Gagal load Admin.lua.")
                return
            end
        end


        ----------------------------------------------------------------
        -- NATURAL LANGUAGE (TANPA PREFIX)
        --
        -- Perintah ditulis di file ini sendiri (lihat parser di bawah),
        -- tidak memakai Perfix.lua.
        --
        -- Aktifkan Standby (Admin atau CommandTarget):
        --   siap sedia / siaga / bersiap
        --
        -- Catatan: kata "siap" termasuk kata pengisi di parser file ini
        -- dan diabaikan, jadi "siap sedia" dikenali lewat
        -- kata "sedia".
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

        ----------------------------------------------------------------
        -- DAFTAR PERINTAH FILE INI
        ----------------------------------------------------------------

        local NLP = {
            Intents = {},
            Classify = classify,
        }

        do

            NLP.Intents.standby =
                NLP.Intents.standby
                or {
                    Words = {
                        sedia = 2,
                        siaga = 2,
                        bersiap = 2,
                    },
                }

        end


        ----------------------------------------------------------------
        -- FE ANIMATION ID
        ----------------------------------------------------------------

        local STANDBY_ANIMATION_ID =
            "73116589445136"


        ----------------------------------------------------------------
        -- CARA KERJA
        --
        -- Standby diaktifkan dengan perintah (Admin atau CommandTarget):
        --   siap sedia / siaga / bersiap
        --
        -- Setelah aktif:
        --
        -- Diam + tidak ada animasi lain
        --     -> animasi Standby dimainkan
        --
        -- Bergerak / jalan / ada animasi lain
        --     -> animasi Standby berhenti, dan dimainkan lagi
        --        begitu bot diam
        --
        -- Standby berakhir saat ada perintah lain (follow, circle,
        -- salute, sit, dll) atau stop.
        --
        -- Modul lain (misalnya Shield.lua) bisa menahan animasi lewat
        -- _G.BotVars.StandbyHold = true (animasi tidak dimainkan
        -- selama ditahan) dan menghentikannya seketika lewat
        -- _G.BotVars.StandbyHalt(). Siaga tetap aktif selama itu.
        ----------------------------------------------------------------


        ----------------------------------------------------------------
        -- SETTINGS
        ----------------------------------------------------------------

        -- Seberapa sering bot dicek sedang diam atau tidak (detik).
        local MONITOR_INTERVAL = 0.2

        -- Bot harus diam sebesar ini dulu sebelum animasi dimainkan (detik).
        local IDLE_DELAY = 0.3

        -- Jarak waktu antar percobaan jika animasi gagal dimainkan (detik).
        local RETRY_DELAY = 2

        -- Kecepatan horizontal di atas nilai ini dianggap bergerak.
        local MOVE_SPEED_THRESHOLD = 0.5


        ----------------------------------------------------------------
        -- STATE YANG DIANGGAP "DIAM"
        ----------------------------------------------------------------

        local IDLE_STATES = {
            [Enum.HumanoidStateType.Running] = true,
            [Enum.HumanoidStateType.RunningNoPhysics] = true,
            [Enum.HumanoidStateType.Landed] = true,
        }


        ----------------------------------------------------------------
        -- PRIORITY YANG DIANGGAP "ANIMASI LAIN"
        --
        -- Animasi bawaan (Idle / Movement / Core) diabaikan,
        -- hanya animasi Action (emote, dance, dll) yang dihitung.
        ----------------------------------------------------------------

        local ACTION_PRIORITIES = {
            [Enum.AnimationPriority.Action] = true,
            [Enum.AnimationPriority.Action2] = true,
            [Enum.AnimationPriority.Action3] = true,
            [Enum.AnimationPriority.Action4] = true,
        }


        ----------------------------------------------------------------
        -- MODE YANG MEMAINKAN ANIMASI SENDIRI
        --
        -- Selama salah satu mode ini aktif, Standby tidak dimainkan
        -- supaya animasi mode tersebut tidak tertimpa.
        -- Mode gerak/formasi (follow, circle, dll) tidak termasuk.
        ----------------------------------------------------------------

        local ANIMATION_MODES = {
            salute = true,
            sit = true,
            mydawgdance = true,
            agree = true,
            worship = true,
            rest = true,
            glowstick = true,
        }


        ----------------------------------------------------------------
        -- VARIABLES
        ----------------------------------------------------------------

        local standbyTrack = nil

        -- True setelah Admin mengetik siap sedia / siaga / bersiap.
        local standbyEnabled = false

        local playFailureWarned = false

        -- Mencegah monitor ganda jika module dijalankan ulang.
        local runId =
            (_G.BotVars.StandbyRunId or 0) + 1

        _G.BotVars.StandbyRunId = runId

        -- Status Standby dibagikan ke modul lain (misalnya Shield.lua
        -- memakainya untuk peringatan saat siap siaga).
        _G.BotVars.StandbyEnabled = false


        ----------------------------------------------------------------
        -- CEK TRACK MILIK STANDBY
        ----------------------------------------------------------------

        local function isStandbyTrack(track)

            if track == standbyTrack then
                return true
            end

            local ok, matched = pcall(function()

                local animation = track.Animation

                return animation ~= nil
                    and string.find(
                        animation.AnimationId,
                        STANDBY_ANIMATION_ID,
                        1,
                        true
                    ) ~= nil

            end)

            return ok and matched == true

        end


        ----------------------------------------------------------------
        -- CEK ADA ANIMASI LAIN (ACTION) YANG SEDANG DIMAINKAN
        ----------------------------------------------------------------

        local function hasOtherAnimation(humanoid)

            local animator =
                humanoid:FindFirstChildOfClass(
                    "Animator"
                )

            if not animator then
                return false
            end

            for _, track in ipairs(
                animator:GetPlayingAnimationTracks()
            ) do

                if ACTION_PRIORITIES[track.Priority]
                    and not isStandbyTrack(track) then

                    return true

                end

            end

            return false

        end


        ----------------------------------------------------------------
        -- CEK BOT SEDANG DIAM
        ----------------------------------------------------------------

        local function isIdle(humanoid, rootPart)

            ------------------------------------------------------------
            -- STANDBY BELUM DIAKTIFKAN
            ------------------------------------------------------------

            if not standbyEnabled then
                return false
            end


            ------------------------------------------------------------
            -- MODE ANIMASI AKTIF (salute, sit, dance, dll)
            ------------------------------------------------------------

            local activeMode = _G.BotVars.ActiveMode

            if activeMode and ANIMATION_MODES[activeMode] then
                return false
            end

            -- Ditahan modul lain (misalnya Shield.lua saat Target
            -- bergerak): animasi jangan dimainkan dulu.
            if _G.BotVars.StandbyHold then
                return false
            end

            if humanoid.Health <= 0 then
                return false
            end

            if humanoid.Sit then
                return false
            end

            if not IDLE_STATES[humanoid:GetState()] then
                return false
            end

            if humanoid.MoveDirection.Magnitude > 0.05 then
                return false
            end

            local velocity =
                rootPart.AssemblyLinearVelocity

            local horizontalSpeed =
                Vector3.new(
                    velocity.X,
                    0,
                    velocity.Z
                ).Magnitude

            if horizontalSpeed > MOVE_SPEED_THRESHOLD then
                return false
            end

            if hasOtherAnimation(humanoid) then
                return false
            end

            return true

        end


        ----------------------------------------------------------------
        -- STOP TRACK
        ----------------------------------------------------------------

        local function stopTrack(fadeTime)

            local fade =
                fadeTime or 0.15

            local stopped = false

            if standbyTrack then

                local oldTrack =
                    standbyTrack

                standbyTrack = nil

                stopped = true

                pcall(function()
                    oldTrack:Stop(fade)
                end)

            end


            ------------------------------------------------------------
            -- HENTIKAN JUGA TRACK STANDBY YANG MASIH BERJALAN DI
            -- ANIMATOR (jaga-jaga jika referensi track sudah hilang)
            ------------------------------------------------------------

            local character =
                LocalPlayer.Character

            local humanoid =
                character
                and character:FindFirstChildOfClass(
                    "Humanoid"
                )

            local animator =
                humanoid
                and humanoid:FindFirstChildOfClass(
                    "Animator"
                )

            if animator then

                for _, track in ipairs(
                    animator:GetPlayingAnimationTracks()
                ) do

                    if isStandbyTrack(track) then

                        stopped = true

                        pcall(function()
                            track:Stop(fade)
                        end)

                    end

                end

            end

            return stopped

        end


        ----------------------------------------------------------------
        -- HENTIKAN ANIMASI TANPA MENGAKHIRI SIAGA
        --
        -- Dipanggil modul lain (misalnya Shield.lua saat Target
        -- bergerak) untuk menghentikan animasi seketika. Siaga tetap
        -- aktif: animasi dimainkan lagi begitu StandbyHold dilepas
        -- dan bot sudah diam.
        ----------------------------------------------------------------

        _G.BotVars.StandbyHalt =
            function()

                return stopTrack(0)

            end


        ----------------------------------------------------------------
        -- REGISTER CONTROLLER
        --
        -- Dipanggil mode lain (follow, dance, salute, dll) saat
        -- perintah baru dimulai, atau saat Admin mengetik stop.
        -- Standby berakhir; ketik siap sedia lagi untuk mengaktifkan.
        ----------------------------------------------------------------

        _G.BotVars.ModeControllers.standby =
            function()

                if standbyEnabled then

                    print(
                        "[Standby] Siaga berakhir | Bot:",
                        LocalPlayer.Name
                    )

                end

                standbyEnabled = false
                _G.BotVars.StandbyEnabled = false

                -- Berhenti seketika supaya animasi mode berikutnya
                -- (misalnya hormat) bisa langsung dimainkan.
                local wasPlaying =
                    stopTrack(0)

                if wasPlaying then

                    task.wait(0.1)

                end

            end


        ----------------------------------------------------------------
        -- PLAY STANDBY TRACK (SATU KALI COBA)
        ----------------------------------------------------------------

        local function playStandbyTrack(humanoid)

            -- PlayEmoteAndGetAnimTrackById bisa mengembalikan
            -- (berhasil, track). Ambil AnimationTrack yang asli,
            -- bukan nilai pertama yang dikembalikan.
            local results =
                table.pack(
                    pcall(function()

                        return humanoid:
                            PlayEmoteAndGetAnimTrackById(
                                STANDBY_ANIMATION_ID
                            )

                    end)
                )

            local ok = results[1]
            local track = nil

            for index = 2, results.n do

                local value = results[index]

                if typeof(value) == "Instance"
                    and value:IsA("AnimationTrack") then

                    track = value
                    break

                end

            end

            -- Emote dilaporkan berhasil tetapi tidak ada track yang
            -- dikembalikan: cari track Standby di Animator.
            if ok and not track and results[2] == true then

                task.wait()

                local animator =
                    humanoid:FindFirstChildOfClass(
                        "Animator"
                    )

                if animator then

                    for _, candidate in ipairs(
                        animator:GetPlayingAnimationTracks()
                    ) do

                        if isStandbyTrack(candidate) then

                            track = candidate
                            break

                        end

                    end

                end

            end

            if not ok or not track then

                if not playFailureWarned then

                    playFailureWarned = true

                    warn(
                        "[Standby] FE Animation gagal dimainkan.",
                        "| Bot:",
                        LocalPlayer.Name,
                        "| Error:",
                        tostring(results[2])
                    )

                end

                return false

            end

            playFailureWarned = false

            -- Tahan pose selama bot masih diam.
            pcall(function()
                track.Looped = true
            end)

            standbyTrack = track

            print(
                "[Standby] FE Animation dimainkan:",
                STANDBY_ANIMATION_ID,
                "| Bot:",
                LocalPlayer.Name
            )


            ------------------------------------------------------------
            -- MONITOR TRACK
            ------------------------------------------------------------

            task.spawn(function()

                pcall(function()
                    track.Stopped:Wait()
                end)

                ----------------------------------------------------
                -- CLEANUP ONLY IF STILL SAME TRACK
                ----------------------------------------------------

                if standbyTrack == track then

                    standbyTrack = nil

                end

            end)

            return true

        end


        ----------------------------------------------------------------
        -- IDLE MONITOR
        --
        -- Diam + tidak ada animasi lain
        --     -> mainkan Standby (jika sudah diaktifkan)
        -- Bergerak / ada animasi lain / mode animasi aktif
        --     -> hentikan Standby
        ----------------------------------------------------------------

        task.spawn(function()

            local idleTime = 0
            local retryAt = 0

            while true do

                local delta =
                    task.wait(MONITOR_INTERVAL)


                --------------------------------------------------------
                -- MODULE DIJALANKAN ULANG
                --------------------------------------------------------

                if runId ~= _G.BotVars.StandbyRunId then

                    stopTrack(0.1)

                    return

                end


                --------------------------------------------------------
                -- CHARACTER
                --------------------------------------------------------

                local character =
                    LocalPlayer.Character

                local humanoid =
                    character
                    and character:FindFirstChildOfClass(
                        "Humanoid"
                    )

                local rootPart =
                    character
                    and character:FindFirstChild(
                        "HumanoidRootPart"
                    )

                if humanoid
                    and rootPart
                    and humanoid.Parent then

                    if isIdle(humanoid, rootPart) then

                        idleTime =
                            idleTime + delta

                        if not standbyTrack
                            and idleTime >= IDLE_DELAY
                            and os.clock() >= retryAt then

                            if not playStandbyTrack(humanoid) then

                                retryAt =
                                    os.clock() + RETRY_DELAY

                            end

                        end

                    else

                        idleTime = 0

                        if standbyTrack then

                            stopTrack(0.15)

                        end

                    end

                end

            end

        end)


        ----------------------------------------------------------------
        -- START STANDBY
        ----------------------------------------------------------------

        local function startStandby(sender)

            ------------------------------------------------------------
            -- HENTIKAN MODE ANIMASI (salute, sit, dance, dll)
            --
            -- Mode gerak/formasi (follow, circle, dll) TIDAK dihentikan,
            -- bot tetap di posisinya.
            ------------------------------------------------------------

            local activeMode = _G.BotVars.ActiveMode

            if activeMode and ANIMATION_MODES[activeMode] then

                local controller =
                    _G.BotVars.ModeControllers[activeMode]

                _G.BotVars.ActiveMode = nil

                if type(controller) == "function" then

                    pcall(controller)

                end

            end

            standbyEnabled = true
            _G.BotVars.StandbyEnabled = true

            print(
                "[Standby] Aktif | Bot:",
                LocalPlayer.Name,
                "| Admin:",
                sender.Name
            )

        end


        ----------------------------------------------------------------
        -- COMMAND HANDLER
        --
        -- siap sedia / siaga / bersiap
        -- ADMIN ATAU COMMAND TARGET (pemain yang sedang diikuti bot)
        ----------------------------------------------------------------

        local function handleCommand(message, sender)

            if not message or not sender then
                return
            end

            local isAdmin = false

            pcall(function()

                isAdmin =
                    Admin:IsAdmin(sender)

            end)

            local isCommandTarget =
                _G.BotVars.CommandTarget == sender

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

            if not isAdmin and not isCommandTarget then
                return
            end

            local intent, args

            if NLP then

                intent, args = NLP.Classify(
                    message,
                    NLP.Intents
                )

            end

            if intent == "standby" and #args == 0 then

                startStandby(sender)

            end

        end


        ----------------------------------------------------------------
        -- CHAT CONNECTION
        --
        -- Gunakan chat modern jika tersedia. Fallback Chatted hanya
        -- dipakai jika RBXGeneral tidak ada.
        ----------------------------------------------------------------

        local channel

        if TextChatService
            and TextChatService.TextChannels then

            channel =
                TextChatService.TextChannels:FindFirstChild(
                    "RBXGeneral"
                )

        end

        if channel then

            channel.MessageReceived:Connect(
                function(message)

                    local textSource =
                        message.TextSource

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

                end
            )

        else

            local function connectPlayer(player)

                player.Chatted:Connect(
                    function(message)

                        handleCommand(
                            message,
                            player
                        )

                    end
                )

            end

            for _, player in ipairs(
                Players:GetPlayers()
            ) do

                connectPlayer(player)

            end

            Players.PlayerAdded:Connect(
                connectPlayer
            )

        end


        ----------------------------------------------------------------
        -- CHARACTER RESPAWN
        ----------------------------------------------------------------

        LocalPlayer.CharacterAdded:Connect(
            function()

                -- Track lama sudah hilang bersama character lama.
                standbyTrack = nil

            end
        )


        ----------------------------------------------------------------
        -- READY
        ----------------------------------------------------------------

        print(
            "[Standby] Loaded untuk:",
            LocalPlayer.Name,
            "| FE Animation:",
            STANDBY_ANIMATION_ID
        )

    end
}
