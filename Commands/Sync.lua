return {
    Execute = function()

        --------------------------------------------------
        -- SERVICES
        --------------------------------------------------

        local Players = game:GetService("Players")
        local ReplicatedStorage = game:GetService("ReplicatedStorage")

        local LocalPlayer = Players.LocalPlayer

        if not LocalPlayer then
            warn("[Sync] LocalPlayer tidak ditemukan.")
            return
        end

        --------------------------------------------------
        -- GLOBAL SYSTEM
        --------------------------------------------------

        _G.BotVars = _G.BotVars or {}

        local vars = _G.BotVars

        vars.ModeControllers = vars.ModeControllers or {}

        --------------------------------------------------
        -- NATURAL LANGUAGE (TANPA PREFIX)
        --------------------------------------------------
        -- Perintah ditulis di file ini sendiri (lihat parser di
        -- bawah), tidak memakai Perfix.lua.
        --
        -- Sinkron dance ke pengirim (Admin atau CommandTarget):
        --   sync / mirror / syncdance / dance
        --   senam / joget
        --   mulai senam / mulai joget
        --   (Bot 1, 2, 3, 4, 5, 6, ... semua sinkron dance
        --    ke Admin yang mengetik perintah)
        --
        -- Batalkan sync (HANYA Admin):
        --   unsync / batalkan sync
        --
        -- Berhenti (HANYA Admin):
        --   berhenti / stop / bubar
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
        -- Sinkron dance ke pengirim (Admin atau CommandTarget):
        --   sync / mirror / syncdance / dance
        --   senam / joget
        --   mulai senam / mulai joget
        --
        -- Batalkan sync (HANYA Admin):
        --   unsync / batalkan sync
        --
        -- Berhenti (HANYA Admin):
        --   berhenti / stop / bubar
        --------------------------------------------------

        local INTENTS = {

            -- Sinkron dance ke pengirim.
            -- "mulai" hanya kata pendamping (0 poin) supaya
            -- "mulai senam" / "mulai, senam" / "mulai joget"
            -- tidak dianggap nama pemain.
            sync = {
                Priority = 1,

                Words = {
                    sync = 2,
                    mirror = 2,
                    syncdance = 2,
                    dance = 2,

                    senam = 2,
                    joget = 2,

                    mulai = 0,
                },
            },

            -- Batalkan sync: "unsync" / "batalkan sync".
            -- Kata sync / mirror / syncdance bernilai 1 di sini supaya
            -- "batalkan sync" (skor 3) menang atas intent sync (skor 2).
            unsync = {
                Threshold = 3,
                Priority = 2,
                StrictRemainder = true,

                Words = {
                    unsync = 3,

                    batalkan = 2,
                    batal = 2,

                    sync = 1,
                    mirror = 1,
                    syncdance = 1,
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

        --------------------------------------------------
        -- PREVENT DUPLICATE EXECUTE
        --------------------------------------------------

        if vars.SyncLoaded then
            warn("[Sync] Sync.lua sudah aktif.")
            return
        end

        vars.SyncLoaded = true

        --------------------------------------------------
        -- URUTAN BOT
        --------------------------------------------------
        -- Urutan bot (berdasarkan UserId) sama dengan modul
        -- formasi lain. Semua bot yang hadir di server
        -- sinkron dance ke Admin.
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
        -- SETTINGS
        --------------------------------------------------

        -- Jeda antar bot saat mengirim RequestSync (detik).
        -- Bot 1 langsung, Bot 2 setelah 1x jeda, dst.
        -- Isi 0 jika semua bot harus mengirim bersamaan.
        local SYNC_STEP_DELAY = 0.2

        -- Jeda setelah membatalkan sync sebelumnya sebelum
        -- sync baru dimulai (detik).
        local SWITCH_DELAY = 1.0

        --------------------------------------------------
        -- LOAD ADMIN MODULE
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
                "[Sync] Gagal memuat Admin.lua:",
                Admin
            )

            vars.SyncLoaded = false
            return
        end

        --------------------------------------------------
        -- FIND SYNC REMOTE
        -- ReplicatedStorage.Events.RequestSync
        --------------------------------------------------

        local Events =
            ReplicatedStorage:WaitForChild("Events", 10)

        if not Events then
            warn("[Sync] ReplicatedStorage.Events tidak ditemukan.")
            vars.SyncLoaded = false
            return
        end

        local RequestSync =
            Events:WaitForChild("RequestSync", 10)

        if not RequestSync
            or not RequestSync:IsA("RemoteEvent") then

            warn(
                "[Sync] RequestSync tidak tersedia atau bukan RemoteEvent."
            )

            vars.SyncLoaded = false
            return
        end

        print(
            "[Sync] Remote ditemukan:",
            RequestSync:GetFullName()
        )

        --------------------------------------------------
        -- REMOTE ACTIONS
        --------------------------------------------------

        -- Sinkron dance ke pemain target
        local function fireSync(target)

            local ok, err = pcall(function()
                RequestSync:FireServer(target)
            end)

            if not ok then
                warn(
                    "[Sync] Remote gagal (sync):",
                    err
                )
            end

            return ok

        end

        -- Membatalkan sync (RequestSync dengan nil)
        local function cancelSync()

            local ok, err = pcall(function()
                RequestSync:FireServer(nil)
            end)

            if not ok then
                warn(
                    "[Sync] Remote gagal (batal):",
                    err
                )
            end

            return ok

        end

        --------------------------------------------------
        -- STATE
        --------------------------------------------------

        local syncGeneration = 0
        local syncActive = false

        --------------------------------------------------
        -- STOP SYNC
        --------------------------------------------------
        -- Membatalkan langkah yang belum berjalan dan, jika
        -- bot ini sedang sync, mengirim RequestSync(nil).
        --------------------------------------------------

        local function stopSync(forceCancel)

            syncGeneration =
                syncGeneration + 1

            vars.SyncTarget = nil

            local wasActive = syncActive

            syncActive = false

            if wasActive or forceCancel == true then

                cancelSync()

                print("[Sync] Sync dibatalkan.")

            end

            return wasActive

        end

        --------------------------------------------------
        -- REGISTER SYNC CONTROLLER
        --------------------------------------------------
        -- Mode lain yang dimulai akan memanggil controller ini,
        -- jadi sync otomatis dibatalkan.
        --------------------------------------------------

        vars.ModeControllers.sync = stopSync

        --------------------------------------------------
        -- START SYNC
        --------------------------------------------------
        -- Setiap bot mengirim RequestSync(Admin) sesuai
        -- urutannya, dipisahkan SYNC_STEP_DELAY.
        --------------------------------------------------

        local function startSync(target)

            if not target then
                return
            end

            --------------------------------------------------
            -- BATALKAN SYNC SEBELUMNYA DULU
            --------------------------------------------------

            if syncActive then

                stopSync(true)

                -- Beri waktu server memproses pembatalan.
                task.wait(SWITCH_DELAY)

            end

            --------------------------------------------------
            -- BATALKAN LANGKAH LAMA
            --------------------------------------------------

            syncGeneration =
                syncGeneration + 1

            local generation =
                syncGeneration

            syncActive = false

            --------------------------------------------------
            -- POSISI BOT INI DI botOrder
            --------------------------------------------------

            local myIndex = nil

            for index, userId in ipairs(botOrder) do

                if tonumber(userId) == LocalPlayer.UserId then
                    myIndex = index
                    break
                end

            end

            if not myIndex then

                warn(
                    "[Sync] Bot ini tidak ada di botOrder:",
                    LocalPlayer.Name
                )

                return

            end

            --------------------------------------------------
            -- VALIDASI TARGET
            --------------------------------------------------

            if target == LocalPlayer then
                return
            end

            if not target:IsDescendantOf(Players) then

                warn(
                    "[Sync] Target tidak ada di server:",
                    target.Name
                )

                return

            end

            syncActive = true

            vars.SyncTarget = target

            print(
                "[Sync] Sync dimulai | Bot:",
                LocalPlayer.Name,
                "| Posisi:",
                myIndex,
                "| Target:",
                target.Name
            )

            --------------------------------------------------
            -- JADWAL BOT INI
            --------------------------------------------------

            task.spawn(function()

                local startTime = os.clock()

                local fireAt =
                    (myIndex - 1) * SYNC_STEP_DELAY

                -- Menunggu sampai waktu tertentu.
                -- False jika sync dibatalkan / diganti.
                while os.clock() < startTime + fireAt do

                    if generation ~= syncGeneration then
                        return
                    end

                    task.wait(0.05)

                end

                if generation ~= syncGeneration then
                    return
                end

                if not target:IsDescendantOf(Players) then
                    return
                end

                fireSync(target)

                print(
                    "[Sync] Sinkron dance ke:",
                    target.Name
                )

            end)

        end

        --------------------------------------------------
        -- ADMIN CHECK
        --------------------------------------------------

        local function isAdmin(sender)
            if not sender then
                return false
            end

            local ok, result = pcall(function()
                return Admin:IsAdmin(sender)
            end)

            return ok and result == true
        end

        --------------------------------------------------
        -- HANDLE COMMAND
        --------------------------------------------------

        local function handleCommand(sender, message)
            if not sender or not message then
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
            -- PERMISSIONS
            --------------------------------------------------

            local senderIsAdmin = isAdmin(sender)

            -- Pemain yang sedang diikuti bot (CommandTarget) juga boleh
            -- memulai sync, walau bukan Admin.
            local isCommandTarget =
                vars.CommandTarget == sender

            --------------------------------------------------
            -- SETELAH BOT DIALIHKAN KE AdminCommand.lua
            --
            -- Admin utama (Admin.lua) tidak boleh memberi perintah
            -- lagi. Hanya admin tambahan dari AdminCommand.lua yang
            -- bisa.
            --------------------------------------------------

            if vars.AdminHandover
                and Admin.AllowedUsers
                and Admin.AllowedUsers[sender.UserId] == true then

                senderIsAdmin = false
                isCommandTarget = false

            end

            --------------------------------------------------
            -- ANALISA PESAN (BAHASA NATURAL)
            --------------------------------------------------

            local intent, args = classify(message)

            if not intent then
                return
            end

            --------------------------------------------------
            -- SYNC / MIRROR / SYNCDANCE / DANCE / SENAM / JOGET
            -- (termasuk "mulai senam" / "mulai joget")
            -- ADMIN ATAU COMMAND TARGET. Target = pengirim perintah.
            --------------------------------------------------

            if intent == "sync" and #args == 0 then

                if not senderIsAdmin and not isCommandTarget then

                    print(
                        "[Sync] Perintah ditolak:",
                        sender.Name,
                        "bukan Admin."
                    )

                    return

                end

                print(
                    "[Sync] Perintah diterima dari:",
                    sender.Name
                )

                startSync(sender)
                return
            end

            --------------------------------------------------
            -- UNSYNC / BATALKAN SYNC
            -- HANYA ADMIN
            --------------------------------------------------

            if intent == "unsync" then

                if not senderIsAdmin then
                    return
                end

                stopSync(true)
                return
            end

            --------------------------------------------------
            -- STOP (berhenti / stop / bubar)
            -- HANYA ADMIN
            --------------------------------------------------

            if intent == "stop" then
                if not senderIsAdmin then
                    return
                end

                --------------------------------------------------
                -- CLEAR GLOBAL STATE
                --------------------------------------------------

                vars.ActiveMode = nil
                vars.CommandTarget = nil

                -- Perintah berhenti: batalkan sync.
                stopSync(true)

                --------------------------------------------------
                -- STOP ALL REGISTERED MODES
                --------------------------------------------------

                for _, stopFunction in pairs(
                    vars.ModeControllers
                ) do
                    if type(stopFunction) == "function" then
                        pcall(stopFunction)
                    end
                end

                print(
                    "[Sync] Perintah stop diproses oleh admin."
                )

                return
            end
        end

        --------------------------------------------------
        -- CHAT CONNECTIONS
        --------------------------------------------------

        local connections = {}
        vars.SyncConnections = connections

        --------------------------------------------------
        -- CONNECT PLAYER CHAT
        --------------------------------------------------

        local function connectPlayer(player)
            if connections[player] then
                connections[player]:Disconnect()
            end

            connections[player] = player.Chatted:Connect(
                function(message)
                    handleCommand(player, message)
                end
            )
        end

        --------------------------------------------------
        -- EXISTING PLAYERS
        --------------------------------------------------

        for _, player in ipairs(Players:GetPlayers()) do
            connectPlayer(player)
        end

        --------------------------------------------------
        -- PLAYER ADDED
        --------------------------------------------------

        connections.PlayerAdded =
            Players.PlayerAdded:Connect(function(player)
                connectPlayer(player)
            end)

        --------------------------------------------------
        -- PLAYER REMOVING
        --------------------------------------------------

        connections.PlayerRemoving =
            Players.PlayerRemoving:Connect(function(player)

                if connections[player] then
                    connections[player]:Disconnect()
                    connections[player] = nil
                end
            end)

        --------------------------------------------------
        -- GLOBAL INFO
        --------------------------------------------------

        vars.SyncRemote = RequestSync

        --------------------------------------------------
        -- CHARACTER RESPAWN
        --------------------------------------------------
        -- Sync hilang saat respawn, jadi langkah yang
        -- belum berjalan dibatalkan.
        --------------------------------------------------

        connections.CharacterAdded =
            LocalPlayer.CharacterAdded:Connect(function()
                syncGeneration = syncGeneration + 1
                syncActive = false
            end)

        --------------------------------------------------
        -- READY
        --------------------------------------------------

        print("----------------------------------------")
        print("[Sync] Loaded successfully.")
        print("[Sync] Remote:", RequestSync:GetFullName())
        print("[Sync] Commands:")
        print("[Sync] sync / mirror / syncdance / dance")
        print("[Sync] senam / joget")
        print("[Sync] mulai senam / mulai joget")
        print("[Sync] unsync / batalkan sync")
        print("[Sync] stop")
        print("----------------------------------------")

    end
}
