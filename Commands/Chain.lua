return {
    Execute = function()

        --------------------------------------------------
        -- SERVICES
        --------------------------------------------------

        local Players = game:GetService("Players")
        local ReplicatedStorage = game:GetService("ReplicatedStorage")

        local LocalPlayer = Players.LocalPlayer

        if not LocalPlayer then
            warn("[Chain] LocalPlayer tidak ditemukan.")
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
        -- Formasi Rantai / bergandengan (Admin atau CommandTarget):
        --   formasi rantai / formasi berantai
        --   (Bot 1 gandeng Bot 2, Bot 3 gandeng Bot 4,
        --    Bot 5 gandeng Bot 6, Bot 7 gandeng Bot 8)
        --
        -- Lepas gandengan:
        --   unchain (HANYA Admin)
        --   siap grak / tegak grak (Admin, admin tambahan, atau
        --   CommandTarget)
        --
        -- Berhenti (HANYA Admin):
        --   berhenti / stop / bubar
        --
        -- Catatan: kata "formasi" dikenal parser file ini, jadi
        -- tidak dianggap nama pemain.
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
        -- Formasi Rantai / bergandengan (Admin atau CommandTarget):
        --   formasi rantai / formasi berantai
        --
        -- Lepas gandengan:
        --   unchain (HANYA Admin)
        --   siap grak / tegak grak (Admin, admin tambahan, atau
        --   CommandTarget)
        --
        -- Berhenti (HANYA Admin):
        --   berhenti / stop / bubar
        --------------------------------------------------

        local INTENTS = {

            chain = {
                Priority = 1,

                Words = {
                    formasi = 1,

                    rantai = 2,
                    berantai = 2,
                },
            },

            unchain = {
                Threshold = 3,
                Priority = 1,
                StrictRemainder = true,

                Words = {
                    unchain = 3,
                },
            },

            -- Siap grak / tegak grak: dianggap perintah berhenti.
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
        -- PREVENT DUPLICATE EXECUTE
        --------------------------------------------------

        if vars.ChainLoaded then
            warn("[Chain] Chain.lua sudah aktif.")
            return
        end

        vars.ChainLoaded = true

        --------------------------------------------------
        -- FORMASI RANTAI
        --------------------------------------------------
        -- Urutan bot (berdasarkan UserId) sama dengan modul
        -- formasi lain. Bot berpasangan dan saling bergandengan
        -- tangan:
        --
        --   Bot 1 gandeng Bot 2
        --   Bot 3 gandeng Bot 4
        --   Bot 5 gandeng Bot 6
        --   Bot 7 gandeng Bot 8
        --
        -- Bot bernomor ganjil meminta gandengan, bot bernomor
        -- genap menerima. Jika salah satu bot pasangan tidak ada
        -- di server, pasangan itu dilewati.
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

        -- Jeda sebelum bot menerima gandengan setelah diminta (detik).
        local ACCEPT_DELAY = 1.5

        -- Jeda antara PromptAction dan AskCarry (detik).
        local PROMPT_DELAY = 0.3

        -- Jeda setelah membatalkan formasi sebelumnya (Chain atau
        -- Carry) sebelum formasi baru dimulai (detik).
        local SWITCH_DELAY = 1.0

        -- Perintah remote untuk menerima gandengan.
        -- Remote spy yang tersedia hanya PromptAction, AskCarry, dan
        -- CancelAll. Perintah terima di bawah mengikuti pola Carry.lua
        -- (cmd "Carry" + pilihan + firstPlr). Jika remote spy untuk
        -- terima Gandeng Tangan berbeda, ubah nilainya di sini.
        local ACCEPT_CMD = "Carry"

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
                "[Chain] Gagal memuat Admin.lua:",
                Admin
            )

            vars.ChainLoaded = false
            return
        end

        --------------------------------------------------
        -- FIND CARRY REMOTE
        -- ReplicatedStorage.CarryReplic.CarryRemotes.CarryRemote
        -- ReplicatedStorage.CarryReplic.CarryChoices["Gandeng Tangan"]
        --------------------------------------------------

        local CarryReplic =
            ReplicatedStorage:WaitForChild("CarryReplic", 10)

        if not CarryReplic then
            warn("[Chain] ReplicatedStorage.CarryReplic tidak ditemukan.")
            vars.ChainLoaded = false
            return
        end

        local CarryRemotes =
            CarryReplic:WaitForChild("CarryRemotes", 10)

        if not CarryRemotes then
            warn("[Chain] CarryReplic.CarryRemotes tidak ditemukan.")
            vars.ChainLoaded = false
            return
        end

        local CarryRemote =
            CarryRemotes:WaitForChild("CarryRemote", 10)

        if not CarryRemote
            or not CarryRemote:IsA("RemoteEvent") then

            warn(
                "[Chain] CarryRemote tidak tersedia atau bukan RemoteEvent."
            )

            vars.ChainLoaded = false
            return
        end

        local CarryChoices =
            CarryReplic:WaitForChild("CarryChoices", 10)

        if not CarryChoices then
            warn("[Chain] CarryReplic.CarryChoices tidak ditemukan.")
            vars.ChainLoaded = false
            return
        end

        local GandengTangan =
            CarryChoices:WaitForChild("Gandeng Tangan", 10)

        if not GandengTangan then
            warn("[Chain] CarryChoices[\"Gandeng Tangan\"] tidak ditemukan.")
            vars.ChainLoaded = false
            return
        end

        print(
            "[Chain] Remote ditemukan:",
            CarryRemote:GetFullName()
        )

        --------------------------------------------------
        -- REMOTE ACTIONS
        --------------------------------------------------

        local function fireCarry(payload)

            local ok, err = pcall(function()
                CarryRemote:FireServer(payload)
            end)

            if not ok then
                warn(
                    "[Chain] Remote gagal:",
                    payload.cmd,
                    err
                )
            end

            return ok

        end

        -- PromptAction
        local function promptAction()

            return fireCarry({
                cmd = "PromptAction",
            })

        end

        -- Meminta gandengan ke pemain lain
        local function askChain(target)

            return fireCarry({
                cmd = "AskCarry",
                carrychoicesss = GandengTangan,
                targetPlr = target,
            })

        end

        -- Menerima gandengan dari pemain yang meminta
        local function acceptChain(asker)

            return fireCarry({
                cmd = ACCEPT_CMD,
                carrychoicesss = GandengTangan,
                firstPlr = asker,
            })

        end

        -- Melepas semua gandengan / carry
        local function cancelAll()

            return fireCarry({
                cmd = "CancelAll",
            })

        end

        --------------------------------------------------
        -- STATE
        --------------------------------------------------

        local chainGeneration = 0
        local chainActive = false

        --------------------------------------------------
        -- STOP CHAIN
        --------------------------------------------------
        -- Membatalkan langkah yang belum berjalan dan,
        -- jika bot ini ikut formasi rantai, mengirim CancelAll.
        --------------------------------------------------

        local function stopChain(forceCancel)

            chainGeneration =
                chainGeneration + 1

            local wasActive = chainActive

            chainActive = false

            if wasActive or forceCancel == true then

                cancelAll()

                print("[Chain] Gandengan dilepas.")

            end

            return wasActive

        end

        --------------------------------------------------
        -- REGISTER CHAIN CONTROLLER
        --------------------------------------------------

        vars.ModeControllers.chain = stopChain

        --------------------------------------------------
        -- START CHAIN (FORMASI RANTAI)
        --------------------------------------------------
        -- Berpasangan berdasarkan urutan botOrder:
        --
        --   Bot 1 gandeng Bot 2
        --   Bot 3 gandeng Bot 4
        --   Bot 5 gandeng Bot 6
        --   Bot 7 gandeng Bot 8
        --
        -- Bot bernomor ganjil meminta gandengan ke pasangannya:
        --   1. membuka prompt (PromptAction)
        --   2. meminta gandengan (AskCarry, Gandeng Tangan)
        -- Bot bernomor genap menerima gandengan dari pasangannya
        -- setelah ACCEPT_DELAY.
        --
        -- Semua pasangan berjalan bersamaan.
        --------------------------------------------------

        local function startChain(sender)

            --------------------------------------------------
            -- BATALKAN FORMASI SEBELUMNYA OTOMATIS
            -- (Chain sendiri atau Carry.lua), jadi tidak perlu
            -- mengetik stop dulu.
            --------------------------------------------------

            local released = false

            -- Chain sendiri (CancelAll)
            if chainActive then

                stopChain(true)

                released = true

            end

            -- Carry.lua (Declinecarry)
            local carryController =
                vars.ModeControllers.carry

            if type(carryController) == "function" then

                local ok, wasActive =
                    pcall(carryController)

                if ok and wasActive == true then
                    released = true
                end

            end

            -- Beri waktu server memproses pembatalan.
            if released then
                task.wait(SWITCH_DELAY)
            end

            --------------------------------------------------
            -- BATALKAN LANGKAH LAMA
            --------------------------------------------------

            chainGeneration =
                chainGeneration + 1

            local generation =
                chainGeneration

            chainActive = false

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
                    "[Chain] Bot ini tidak ada di botOrder:",
                    LocalPlayer.Name
                )

                return

            end

            --------------------------------------------------
            -- PASANGAN
            --------------------------------------------------

            local isAsker =
                (myIndex % 2 == 1)

            local partnerIndex =
                isAsker
                and (myIndex + 1)
                or (myIndex - 1)

            local partnerUserId =
                botOrder[partnerIndex]

            local partner =
                partnerUserId
                and Players:GetPlayerByUserId(
                    tonumber(partnerUserId)
                )

            if not partner then

                warn(
                    "[Chain] Pasangan Bot",
                    partnerIndex,
                    "tidak ada di server."
                )

                return

            end

            chainActive = true

            print(
                "[Chain] Formasi Rantai dimulai | Bot:",
                LocalPlayer.Name,
                "| Bot",
                myIndex,
                isAsker and "meminta gandengan ke" or "menerima gandengan dari",
                "Bot",
                partnerIndex,
                "(" .. partner.Name .. ")",
                "| Admin:",
                sender and sender.Name or "None"
            )

            --------------------------------------------------
            -- JADWAL BOT INI
            --------------------------------------------------

            task.spawn(function()

                local startTime = os.clock()

                -- Menunggu sampai waktu tertentu.
                -- False jika formasi dibatalkan / diganti.
                local function waitUntil(offset)

                    while os.clock() < startTime + offset do

                        if generation ~= chainGeneration then
                            return false
                        end

                        task.wait(0.05)

                    end

                    return generation == chainGeneration

                end

                ----------------------------------------------
                -- BOT GANJIL: PROMPT, LALU MINTA GANDENGAN
                ----------------------------------------------

                if isAsker then

                    promptAction()

                    if not waitUntil(PROMPT_DELAY) then
                        return
                    end

                    if not partner:IsDescendantOf(Players) then
                        return
                    end

                    askChain(partner)

                    print(
                        "[Chain] Meminta gandengan ke:",
                        partner.Name
                    )

                    return

                end

                ----------------------------------------------
                -- BOT GENAP: TERIMA GANDENGAN
                ----------------------------------------------

                if not waitUntil(ACCEPT_DELAY) then
                    return
                end

                if not partner:IsDescendantOf(Players) then
                    return
                end

                acceptChain(partner)

                print(
                    "[Chain] Menerima gandengan dari:",
                    partner.Name
                )

            end)

        end

        --------------------------------------------------
        -- ADMIN CHECK
        --------------------------------------------------
        -- Setelah bot dialihkan ke AdminCommand.lua
        -- (vars.AdminHandover = true), Admin utama dari Admin.lua tidak
        -- boleh memberi perintah lagi. Hanya admin tambahan dari
        -- AdminCommand.lua yang bisa.
        --------------------------------------------------

        local function isLockedOut(sender)
            return vars.AdminHandover == true
                and Admin.AllowedUsers ~= nil
                and Admin.AllowedUsers[sender.UserId] == true
        end

        local function isAdmin(sender)
            if not sender then
                return false
            end

            if isLockedOut(sender) then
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
            -- memulai formasi, walau bukan Admin.
            local isCommandTarget =
                vars.CommandTarget == sender
                and not isLockedOut(sender)

            -- Admin tambahan dari AdminCommand.lua. Dicek langsung supaya
            -- tetap dikenali walaupun Admin.lua yang dimuat tidak
            -- memeriksa daftar admin tambahan.
            local isAdditionalAdmin =
                vars.AdditionalAdmins ~= nil
                and vars.AdditionalAdmins[sender.UserId] == true

            --------------------------------------------------
            -- ANALISA PESAN (BAHASA NATURAL)
            --------------------------------------------------

            local intent, args = classify(message)

            if not intent then
                return
            end

            --------------------------------------------------
            -- FORMASI RANTAI
            -- ADMIN ATAU COMMAND TARGET
            --------------------------------------------------

            if intent == "chain" and #args == 0 then

                if not senderIsAdmin and not isCommandTarget then

                    print(
                        "[Chain] Perintah ditolak:",
                        sender.Name,
                        "bukan Admin."
                    )

                    return

                end

                print(
                    "[Chain] Perintah diterima dari:",
                    sender.Name
                )

                startChain(sender)
                return
            end

            --------------------------------------------------
            -- UNCHAIN
            -- HANYA ADMIN
            --------------------------------------------------

            if intent == "unchain" then

                if not senderIsAdmin then
                    return
                end

                stopChain(true)
                return
            end

            --------------------------------------------------
            -- SIAP GRAK / TEGAK GRAK
            -- Melepas gandengan (CancelAll), sama seperti unchain.
            --
            -- Admin: selalu melepas gandengan.
            -- Admin tambahan (AdminCommand.lua) atau CommandTarget:
            -- melepas gandengan hanya jika formasi rantai sedang
            -- berjalan.
            --------------------------------------------------

            if intent == "carrystop" then

                if senderIsAdmin then

                    stopChain(true)
                    return

                end

                if isAdditionalAdmin or isCommandTarget then
                    stopChain(false)
                end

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

                -- Perintah berhenti: kirim CancelAll.
                stopChain(true)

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
                    "[Chain] Perintah stop diproses oleh admin."
                )

                return
            end
        end

        --------------------------------------------------
        -- CHAT CONNECTIONS
        --------------------------------------------------

        local connections = {}
        vars.ChainConnections = connections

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
        -- CHARACTER RESPAWN
        --------------------------------------------------
        -- Gandengan hilang saat respawn, jadi langkah yang
        -- belum berjalan dibatalkan.
        --------------------------------------------------

        connections.CharacterAdded =
            LocalPlayer.CharacterAdded:Connect(function()
                chainGeneration = chainGeneration + 1
                chainActive = false
            end)

        --------------------------------------------------
        -- READY
        --------------------------------------------------

        print("----------------------------------------")
        print("[Chain] Loaded successfully.")
        print("[Chain] Remote:", CarryRemote:GetFullName())
        print("[Chain] Commands:")
        print("[Chain] formasi rantai / formasi berantai")
        print("[Chain] unchain")
        print("[Chain] stop")
        print("----------------------------------------")

    end
}
