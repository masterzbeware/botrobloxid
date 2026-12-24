-- AdminCommand.lua
-- Menambahkan admin melalui command chat.
--
-- Command (tanpa prefix, cukup kata biasa):
-- tambah admin <username> / add admin <username>
-- hapus admin <username> / remove admin <username>
--
-- Admin baru hanya mendapatkan akses command:
-- follow
-- follow <player>
-- stop
--
-- Admin utama tetap ditentukan oleh Admin.lua.
--
-- Alihkan kendali (HANYA Admin utama):
--   alihkan kendali / serahkan kendali
--   Setelah dialihkan (_G.BotVars.AdminHandover = true), Admin utama
--   dari Admin.lua tidak bisa memberi perintah lagi ke modul yang
--   mengikuti pengalihan (Message, Backline, Carry, Centerline,
--   Chain, Circle, Frontline, Horseshoes, Shield, Threeline,
--   Twoline, Sync, Follow, Flex, Greeting, Pushup, Rest, Salute,
--   Situp, Standby). Hanya admin
--   tambahan dari AdminCommand.lua yang bisa. Admin utama tetap bisa
--   memakai perintah AdminCommand.lua (tambah/hapus admin, kembalikan
--   kendali). Pengalihan ditolak jika belum ada admin tambahan.
--
-- Serahkan pimpinan (HANYA Admin utama):
--   pimpinan saya serahkan kepada <username/displayname>
--   komando saya serahkan kepada <username/displayname>
--   saya serahkan tugas pimpinan kepada <username/displayname>
--   pimpinan selanjutnya dipegang oleh <username/displayname>
--   saya alihkan tanggung jawab kepada <username/displayname>
--   Pemain itu otomatis menjadi admin tambahan, kendali dialihkan
--   (sama seperti "alihkan kendali"), dan semua bot langsung
--   mengikuti pemain tersebut (lewat Follow.lua).
--
-- Ambil alih pimpinan (HANYA Admin utama):
--   pimpinan saya ambil alih
--   Kendali kembali ke Admin utama, semua admin tambahan dihapus
--   (jadi tidak ada yang bisa memberi perintah selain Admin utama),
--   dan Admin utama menjadi target. Bot TIDAK langsung mengikuti:
--   bot hanya mengirim chat, lalu mengikuti Admin utama setelah
--   Admin utama mengetik "ikuti saya".
--
-- Kembalikan kendali (HANYA Admin utama):
--   kembalikan kendali / ambil kendali

return {
    Execute = function()

        --------------------------------------------------
        -- SERVICES
        --------------------------------------------------

        local Players = game:GetService("Players")
        local TextChatService = game:GetService("TextChatService")

        --------------------------------------------------
        -- GLOBAL
        --------------------------------------------------

        _G.BotVars = _G.BotVars or {}

        -- Shared runtime admin list.
        -- UserId = true
        _G.BotVars.AdditionalAdmins =
            _G.BotVars.AdditionalAdmins or {}

        -- True = bot sudah dialihkan ke AdminCommand.lua: Admin utama
        -- dari Admin.lua tidak bisa memberi perintah, hanya admin tambahan.
        if _G.BotVars.AdminHandover == nil then
            _G.BotVars.AdminHandover = false
        end

        --------------------------------------------------
        -- NATURAL LANGUAGE (TANPA PREFIX)
        --------------------------------------------------
        -- Perintah ditulis di file ini sendiri (lihat parser di
        -- bawah), tidak memakai Perfix.lua.
        --
        -- Tambah admin (HANYA Admin utama):
        --   tambah admin trevkaro / add admin trevkaro
        --
        -- Hapus admin (HANYA Admin utama):
        --   hapus admin trevkaro / remove admin trevkaro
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

        --------------------------------------------------
        -- DAFTAR PERINTAH
        --------------------------------------------------
        -- Tambah admin (HANYA Admin utama):
        --   tambah admin trevkaro / add admin trevkaro
        --
        -- Hapus admin (HANYA Admin utama):
        --   hapus admin trevkaro / remove admin trevkaro
        --------------------------------------------------

        local INTENTS = {

            addadmin = {
                Threshold = 3,

                Words = {
                    addadmin = 3,
                    tambahadmin = 3,
                    tambahkanadmin = 3,

                    add = 1,
                    tambah = 1,
                    tambahkan = 1,
                },

                Phrases = {
                    ["add admin"] = 2,
                    ["tambah admin"] = 2,
                    ["tambahkan admin"] = 2,
                },
            },

            removeadmin = {
                Threshold = 3,

                Words = {
                    removeadmin = 3,
                    hapusadmin = 3,
                    unadmin = 3,

                    remove = 1,
                    hapus = 1,
                    copot = 1,
                    cabut = 1,
                },

                Phrases = {
                    ["remove admin"] = 2,
                    ["hapus admin"] = 2,
                    ["copot admin"] = 2,
                    ["cabut admin"] = 2,
                },
            },

            -- Alihkan kendali ke admin tambahan (AdminCommand.lua).
            handover = {
                Threshold = 3,

                Words = {
                    alihkan = 3,
                    serahkan = 3,
                    pengalihan = 3,

                    -- Kata pendamping (bernilai 0).
                    kendali = 0,
                    kontrol = 0,
                    admincommand = 0,
                },
            },

            -- Kembalikan kendali ke Admin utama (Admin.lua).
            takeback = {
                Threshold = 3,

                Words = {
                    kembalikan = 3,

                    -- Kata pendamping (bernilai 0).
                    kendali = 0,
                    kontrol = 0,
                },

                Phrases = {
                    ["ambil kendali"] = 3,
                    ["ambil kontrol"] = 3,
                },
            },

            -- Serahkan pimpinan ke pemain tertentu. Skor frasa (5) lebih
            -- tinggi dari handover (3), jadi kalimat ini yang menang.
            transfer = {
                Threshold = 4,
                Priority = 2,

                Words = {
                    -- Kata pendamping (bernilai 0): dikenali parser
                    -- supaya tidak dianggap nama pemain.
                    pimpinan = 0,
                    komando = 0,
                    tugas = 0,
                    selanjutnya = 0,
                    dipegang = 0,
                    oleh = 0,
                    tanggung = 0,
                    jawab = 0,
                    serahkan = 0,
                    alihkan = 0,
                },

                Phrases = {
                    ["pimpinan saya serahkan"] = 5,
                    ["komando saya serahkan"] = 5,
                    ["saya serahkan tugas pimpinan"] = 5,
                    ["pimpinan selanjutnya dipegang"] = 5,
                    ["saya alihkan tanggung jawab"] = 5,
                },
            },

            -- Admin utama mengambil alih pimpinan kembali.
            takeover = {
                Threshold = 4,
                Priority = 2,

                Words = {
                    -- Kata pendamping (bernilai 0).
                    pimpinan = 0,
                    ambil = 0,
                    alih = 0,
                },

                Phrases = {
                    ["pimpinan saya ambil alih"] = 5,
                },
            },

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

        --------------------------------------------------
        -- LOAD ADMIN
        --------------------------------------------------

        local Admin = loadstring(game:HttpGet(
            "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Admin.lua"
        ))()

        --------------------------------------------------
        -- HELPER
        --------------------------------------------------

        local function isMainAdmin(player)

            if not player then
                return false
            end

            return Admin.AllowedUsers[player.UserId] == true
        end

        local function isAdmin(player)

            if not player then
                return false
            end

            if isMainAdmin(player) then
                return true
            end

            return _G.BotVars.AdditionalAdmins[player.UserId] == true
        end

        local function findPlayer(name)

            if not name or name == "" then
                return nil
            end

            local lowerName = name:lower()

            -- Exact username
            for _, player in ipairs(Players:GetPlayers()) do

                if player.Name:lower() == lowerName then
                    return player
                end

            end

            -- Username/display-name prefix
            for _, player in ipairs(Players:GetPlayers()) do

                if player.Name:lower():sub(
                    1,
                    #lowerName
                ) == lowerName then

                    return player

                end

                if player.DisplayName:lower():sub(
                    1,
                    #lowerName
                ) == lowerName then

                    return player

                end

            end

            return nil

        end

        local function sendChat(message)

            pcall(function()

                local channel =
                    TextChatService.TextChannels
                    and TextChatService.TextChannels:FindFirstChild(
                        "RBXGeneral"
                    )

                if channel then
                    channel:SendAsync(message)
                end

            end)

        end

        --------------------------------------------------
        -- COMMAND HANDLER
        --------------------------------------------------

        -- Pesan yang sama dari pengirim yang sama bisa tiba dua kali
        -- (lewat OnIncomingMessage dan Chatted). Penanda ini dipakai untuk
        -- mengabaikan yang kedua.
        local lastHandledKey = nil
        local lastHandledAt = -math.huge

        local function handleCommand(message, sender)

            if not isMainAdmin(sender) then
                return
            end

            -- Abaikan pesan kembar (lihat lastHandledKey di atas) supaya
            -- perintah dan chat balasan tidak diproses dua kali.
            local handledKey =
                tostring(sender.UserId) .. "|" .. tostring(message)

            local handledNow = os.clock()

            if handledKey == lastHandledKey
                and handledNow - lastHandledAt < 1 then

                return

            end

            lastHandledKey = handledKey
            lastHandledAt = handledNow

            local intent, args = classify(message)

            --------------------------------------------------
            -- SERAHKAN PIMPINAN KE PEMAIN
            --
            -- HANYA ADMIN UTAMA (sudah dicek di atas).
            -- Target menjadi admin tambahan, kendali dialihkan,
            -- dan semua bot mengikuti target.
            --------------------------------------------------

            --------------------------------------------------
            -- AMBIL ALIH PIMPINAN
            --
            -- HANYA ADMIN UTAMA (sudah dicek di atas).
            -- Kendali kembali ke Admin utama, admin tambahan dihapus,
            -- dan semua bot mengikuti Admin utama.
            --------------------------------------------------

            if intent == "takeover" then

                _G.BotVars.AdminHandover = false

                for userId in pairs(_G.BotVars.AdditionalAdmins) do
                    _G.BotVars.AdditionalAdmins[userId] = nil
                end

                -- Bot TIDAK langsung mengikuti. Admin utama dijadikan
                -- target, bot hanya mengirim chat, lalu baru mengikuti
                -- setelah target mengetik "ikuti saya" (Follow.lua).
                _G.BotVars.CommandTarget = sender

                -- Kirim konfirmasi hanya sekali per perintah, walaupun
                -- pesan yang sama terproses lebih dari sekali
                -- (OnIncomingMessage dan Chatted).
                local takeoverChatNow = os.clock()

                if takeoverChatNow
                    - (_G.AdminCommandChatAt or -10) >= 1 then

                    _G.AdminCommandChatAt = takeoverChatNow

                    sendChat("Siap menerima perintah")

                end

                print(
                    "[AdminCommand] Pimpinan diambil alih oleh:",
                    sender.Name
                )

                return

            end

            if intent == "transfer" then

                local targetName =
                    resolveTarget(args, findPlayer)

                local target =
                    targetName and findPlayer(targetName)

                if not target then

                    sendChat("Player tidak ditemukan.")

                    return

                end

                if isMainAdmin(target) then

                    sendChat(
                        target.Name
                        .. " sudah menjadi admin utama."
                    )

                    return

                end

                _G.BotVars.AdditionalAdmins[
                    target.UserId
                ] = true

                _G.BotVars.AdminHandover = true

                -- Semua bot mengikuti target (fungsi dari Follow.lua).
                if type(_G.BotVars.StartFollow) == "function" then

                    pcall(_G.BotVars.StartFollow, target)

                else

                    warn(
                        "[AdminCommand] Follow.lua belum dimuat, "
                        .. "bot tidak bisa mengikuti."
                    )

                end

                print(
                    "[AdminCommand] Pimpinan diserahkan ke:",
                    target.Name,
                    target.UserId
                )

                return

            end

            --------------------------------------------------
            -- ALIHKAN / KEMBALIKAN KENDALI
            --
            -- HANYA ADMIN UTAMA (sudah dicek di atas).
            --------------------------------------------------

            if intent == "handover"
                or intent == "takeback" then

                local function sendOnce(text)

                    local now = os.clock()

                    if now - (_G.AdminCommandChatAt or -10) >= 1 then

                        _G.AdminCommandChatAt = now

                        sendChat(text)

                    end

                end

                if intent == "handover" then

                    if next(_G.BotVars.AdditionalAdmins) == nil then

                        sendOnce(
                            "Belum ada admin tambahan. "
                            .. "Tambahkan admin dulu."
                        )

                        return

                    end

                    _G.BotVars.AdminHandover = true

                    sendOnce(
                        "Kendali dialihkan ke admin tambahan."
                    )

                    print(
                        "[AdminCommand] Kendali dialihkan ke admin tambahan."
                    )

                else

                    _G.BotVars.AdminHandover = false

                    sendOnce(
                        "Kendali dikembalikan ke admin utama."
                    )

                    print(
                        "[AdminCommand] Kendali dikembalikan ke admin utama."
                    )

                end

                return

            end

            if intent ~= "addadmin"
                and intent ~= "removeadmin" then

                return
            end

            --------------------------------------------------
            -- NAMA PEMAIN
            --------------------------------------------------
            -- Kata "admin" pada "tambah admin <nama>" ikut
            -- terbaca sebagai sisa kata, jadi kemunculan
            -- pertamanya dibuang. Pemain yang bernama "admin"
            -- ditulis: tambah admin admin.
            --------------------------------------------------

            local nameArgs = {}
            local skippedAdminWord = false

            for _, word in ipairs(args) do
                if not skippedAdminWord
                    and word:lower() == "admin" then

                    skippedAdminWord = true
                else
                    table.insert(nameArgs, word)
                end
            end

            local targetName = nil

            if #nameArgs > 0 then
                targetName =
                    resolveTarget(nameArgs, findPlayer)
                    or table.concat(nameArgs, " ")
            end

            --------------------------------------------------
            -- ADDADMIN
            --------------------------------------------------

            if intent == "addadmin" and targetName then

                local target =
                    findPlayer(targetName)

                if not target then

                    sendChat(
                        "Player tidak ditemukan."
                    )

                    return

                end

                if isMainAdmin(target) then

                    sendChat(
                        target.Name
                        .. " sudah menjadi admin utama."
                    )

                    return

                end

                _G.BotVars.AdditionalAdmins[
                    target.UserId
                ] = true

                sendChat(
                    target.Name
                    .. " sekarang menjadi admin."
                )

                print(
                    "[AdminCommand] Added admin:",
                    target.Name,
                    target.UserId
                )

                return

            end

            --------------------------------------------------
            -- REMOVEADMIN
            --------------------------------------------------

            if intent == "removeadmin" and targetName then

                local target =
                    findPlayer(targetName)

                if not target then

                    sendChat(
                        "Player tidak ditemukan."
                    )

                    return

                end

                if isMainAdmin(target) then

                    sendChat(
                        "Admin utama tidak dapat dihapus."
                    )

                    return

                end

                _G.BotVars.AdditionalAdmins[
                    target.UserId
                ] = nil

                -- Tidak ada admin tambahan lagi: pengalihan dibatalkan
                -- supaya tidak ada yang terkunci dari perintah bot.
                if next(_G.BotVars.AdditionalAdmins) == nil
                    and _G.BotVars.AdminHandover then

                    _G.BotVars.AdminHandover = false

                    sendChat(
                        "Tidak ada admin tambahan. "
                        .. "Kendali dikembalikan ke admin utama."
                    )

                end

                sendChat(
                    target.Name
                    .. " sudah bukan admin."
                )

                print(
                    "[AdminCommand] Removed admin:",
                    target.Name,
                    target.UserId
                )

                return

            end

        end

        --------------------------------------------------
        -- TEXT CHAT
        --------------------------------------------------

        -- True jika chat modern (RBXGeneral) dipakai, supaya jalur
        -- Chatted di bawah tidak memproses pesan yang sama lagi
        -- (kalau tidak, setiap perintah diproses dua kali dan
        -- setiap sendChat terkirim dobel).
        local textChatConnected = false

        if TextChatService
            and TextChatService.TextChannels then

            local channel =
                TextChatService.TextChannels:FindFirstChild(
                    "RBXGeneral"
                )

            if channel then

                textChatConnected = true

                channel.OnIncomingMessage =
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

            end

        end

        --------------------------------------------------
        -- FALLBACK CHAT
        --------------------------------------------------

        local function connectPlayer(player)

            player.Chatted:Connect(
                function(message)

                    if not textChatConnected then

                        handleCommand(
                            message,
                            player
                        )

                    end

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

        print(
            "[AdminCommand] Loaded successfully"
        )

    end
}
