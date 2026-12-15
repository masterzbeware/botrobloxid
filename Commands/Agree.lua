return {
    Execute = function()

        local Players = game:GetService("Players")
        local TextChatService = game:GetService("TextChatService")

        local LocalPlayer = Players.LocalPlayer
        if not LocalPlayer then
            return
        end

        _G.BotVars = _G.BotVars or {}
        _G.BotVars.ModeControllers = _G.BotVars.ModeControllers or {}

        local Admin = loadstring(game:HttpGet(
            "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Administrator/Admin.lua"
        ))()

        --------------------------------------------------
        -- NATURAL LANGUAGE (TANPA PREFIX)
        --------------------------------------------------
        -- Perintah ditulis di file ini sendiri (lihat parser di
        -- bawah), tidak memakai Perfix.lua.
        --
        -- Pertanyaan (tanda baca ? dan ! diabaikan parser):
        --   mengerti / mengerti? / mengerti?! / apakah kalian mengerti?
        --   jelas / jelas? / jelas?!
        --   ada pertanyaan / ada pertanyaan? / ada pertanyaan?!
        --
        -- Panggilan barisan (Admin, atau pemain yang sedang diikuti
        -- bot / CommandTarget), bot menjawab
        -- "Siap menerima perintah.":
        --   barisan / pimpin / pimpinan / pasukan
        --   pimpinan saya ambil alih / barisan saya ambil alih
        --
        -- Perintah (HANYA Admin):
        --   agree
        --   unagree / stop / berhenti / bubar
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
        -- Pertanyaan (tanda baca ? dan ! diabaikan parser):
        --   mengerti / apakah kalian mengerti?
        --   jelas
        --   ada pertanyaan
        --
        -- Panggilan barisan (Admin, CommandTarget, atau admin
        -- tambahan):
        --   barisan / pimpin / pimpinan / pasukan
        --   pimpinan saya ambil alih / barisan saya ambil alih
        --
        -- Perintah:
        --   agree
        --   unagree / stop / berhenti / bubar
        --   siap grak / tegak grak
        --------------------------------------------------

        local INTENTS = {

            agree_mengerti = {
                StrictRemainder = true,

                Words = {
                    mengerti = 2,

                    -- Kata pendamping (bernilai 0) untuk
                    -- "apakah kalian mengerti?".
                    apakah = 0,
                },
            },

            agree_jelas = {
                StrictRemainder = true,

                Words = {
                    jelas = 2,
                },
            },

            -- "pertanyaan" saja sudah cukup (2 poin), "ada" hanya
            -- kata pendamping (bernilai 0) untuk "ada pertanyaan".
            agree_pertanyaan = {
                StrictRemainder = true,

                Words = {
                    ada = 0,
                    pertanyaan = 2,
                },
            },

            -- Panggilan barisan / pimpinan, termasuk
            -- "pimpinan saya ambil alih".
            -- Threshold 1 supaya "barisan" sendirian tetap dikenali.
            -- StrictRemainder menolak "barisan depan" dan sejenisnya
            -- (perintah formasi modul lain).
            -- Intent ini juga yang membuat Message.lua tidak mengulang
            -- (echo) pesan tersebut, karena Message.lua melewati semua
            -- pesan yang dikenali parser.
            agree_siap = {
                Threshold = 1,
                StrictRemainder = true,

                Words = {
                    barisan = 1,
                    pimpin = 2,
                    pimpinan = 2,
                    pasukan = 2,

                    -- Kata pendamping (bernilai 0) untuk
                    -- "... saya ambil alih".
                    ambil = 0,
                    alih = 0,
                },
            },

            agree = {
                StrictRemainder = true,

                Words = {
                    agree = 2,
                },
            },

            unagree = {
                Threshold = 3,
                Priority = 1,
                StrictRemainder = true,

                Words = {
                    unagree = 3,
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

        local AGREE_MESSAGES = {
            "Yes, Sir!",
        }

        -- Respon otomatis untuk pertanyaan, berdasarkan nama intent.
        local QUESTION_RESPONSES = {
            agree_mengerti = "Siap, mengerti!",
            agree_jelas = "Siap, jelas!",
            agree_pertanyaan = "Siap, Tidak ada!",
        }

        local agreeing = false
        local agreeGeneration = 0

        local function sendChat(message)
            if not message then
                return false
            end

            if TextChatService and TextChatService.TextChannels then
                local channel = TextChatService.TextChannels:FindFirstChild("RBXGeneral")
                if channel then
                    local success = pcall(function()
                        channel:SendAsync(message)
                    end)
                    if success then
                        return true
                    end
                end
            end

            return false
        end

        local function stopAgree()
            agreeGeneration += 1
            agreeing = false
        end

        _G.BotVars.ModeControllers.agree = stopAgree

        local function stopOtherModes()
            for modeName, controller in pairs(_G.BotVars.ModeControllers) do
                if modeName ~= "agree" and type(controller) == "function" then
                    pcall(controller)
                end
            end
        end

        local function startAgree()
            agreeGeneration += 1
            local generation = agreeGeneration

            agreeing = true
            _G.BotVars.ActiveMode = "agree"
            stopOtherModes()

            if generation ~= agreeGeneration or not agreeing then
                return
            end

            -- Bot pertama yang menerima command memilih pesan.
            -- Bot lain menggunakan pilihan global yang sama.
            local selectedMessage = _G.BotVars.AgreeMessage

            if not selectedMessage then
                local randomObject = Random.new()
                selectedMessage = AGREE_MESSAGES[
                    randomObject:NextInteger(1, #AGREE_MESSAGES)
                ]
                _G.BotVars.AgreeMessage = selectedMessage
            end

            sendChat(selectedMessage)
        end

        -- Kata pemanggil barisan / pimpinan.
        -- Dicocokkan langsung (bukan lewat NLP.Intents) supaya kata
        -- "barisan" tidak bentrok dengan perintah formasi di modul lain
        -- (misalnya "barisan depan" atau "barisan belakang").
        local READY_WORDS = {
            barisan = true,
            pimpin = true,
            pimpinan = true,
            pasukan = true,
        }

        local READY_RESPONSE = "Siap menerima perintah."

        -- True jika pesan hanya berisi kata pemanggil (kata pengisi
        -- seperti "siap" diabaikan), misalnya "barisan" atau "siap pimpinan".
        local function isReadyCall(message)
            local found = false

            for _, token in ipairs(tokenize(message)) do
                if not FILLERS[token.norm] then
                    if READY_WORDS[token.norm] then
                        found = true
                    else
                        return false
                    end
                end
            end

            return found
        end

        local function handleCommand(message, sender)
            if not message or not sender then
                return
            end

            local isAdmin = false
            pcall(function()
                isAdmin = Admin:IsAdmin(sender)
            end)

            -- Pemain yang sedang diikuti bot (CommandTarget) juga boleh
            -- memanggil barisan / pimpinan / "ambil alih", walau bukan admin.
            local isCommandTarget =
                _G.BotVars.CommandTarget == sender

            -- Admin tambahan dari AdminCommand.lua. Dicek langsung supaya
            -- tetap dikenali walaupun Admin.lua yang dimuat tidak
            -- memeriksa daftar admin tambahan.
            local isAdditionalAdmin =
                _G.BotVars.AdditionalAdmins ~= nil
                and _G.BotVars.AdditionalAdmins[sender.UserId] == true

            -- Setelah bot dialihkan ke AdminCommand.lua
            -- (_G.BotVars.AdminHandover = true), Admin utama dari Admin.lua
            -- tidak boleh memberi perintah lagi. Hanya admin tambahan yang
            -- bisa. Admin utama kembali memimpin dengan mengetik
            -- "pimpinan saya ambil alih" (diproses AdminCommand.lua).
            if _G.BotVars.AdminHandover == true
                and Admin.AllowedUsers ~= nil
                and Admin.AllowedUsers[sender.UserId] == true then

                isAdmin = false
                isCommandTarget = false

            end

            if not isAdmin
                and not isCommandTarget
                and not isAdditionalAdmin then

                return

            end

            -- Barisan / pimpin / pimpinan: bot menjawab siap.
            if isReadyCall(message) then
                sendChat(READY_RESPONSE)
                return
            end

            local intent = classify(message)

            if not intent then
                return
            end

            -- Barisan / pimpin / pimpinan (termasuk "... saya ambil alih").
            if intent == "agree_siap" then

                -- "pimpinan saya ambil alih" dari Admin utama sudah dijawab
                -- AdminCommand.lua ("Siap menerima perintah"), jadi di sini
                -- tidak dijawab lagi supaya chat tidak terkirim dua kali.
                -- Pemain lain (CommandTarget / admin tambahan) tetap
                -- dijawab oleh Agree.lua.
                if Admin.AllowedUsers ~= nil
                    and Admin.AllowedUsers[sender.UserId] == true then

                    local calledWords = {}

                    for _, token in ipairs(tokenize(message)) do
                        calledWords[token.norm] = true
                    end

                    if calledWords.pimpinan
                        and calledWords.ambil
                        and calledWords.alih then

                        return

                    end

                end

                sendChat(READY_RESPONSE)
                return
            end

            -- Pertanyaan (jelas? / mengerti? / ada pertanyaan?) dijawab
            -- untuk Admin DAN CommandTarget (pemain yang sedang diikuti).
            local questionResponse = QUESTION_RESPONSES[intent]

            if questionResponse then
                sendChat(questionResponse)
                return
            end

            -- Siap grak / tegak grak (Admin, admin tambahan dari
            -- AdminCommand.lua, atau CommandTarget): menghentikan agree.
            -- Mode lain tidak ikut dihentikan.
            if intent == "carrystop" then

                if agreeing
                    or _G.BotVars.ActiveMode == "agree" then

                    if _G.BotVars.ActiveMode == "agree" then
                        _G.BotVars.ActiveMode = nil
                    end

                    _G.BotVars.AgreeMessage = nil
                    stopAgree()

                end

                return
            end

            -- Perintah lainnya tetap hanya untuk admin.
            if not isAdmin then
                return
            end

            if intent == "agree" then
                _G.BotVars.AgreeMessage = nil
                startAgree()
                return
            end


            if intent == "unagree" or intent == "stop" then
                if _G.BotVars.ActiveMode == "agree" then
                    _G.BotVars.ActiveMode = nil
                end

                _G.BotVars.AgreeMessage = nil
                stopAgree()
                return
            end
        end

        local connectedPlayers = {}

        local function connectPlayerChat(player)
            if connectedPlayers[player] then
                return
            end

            connectedPlayers[player] = true

            player.Chatted:Connect(function(message)
                handleCommand(message, player)
            end)
        end

        for _, player in ipairs(Players:GetPlayers()) do
            connectPlayerChat(player)
        end

        Players.PlayerAdded:Connect(function(player)
            connectPlayerChat(player)
        end)

        Players.PlayerRemoving:Connect(function(player)
            connectedPlayers[player] = nil
        end)

        LocalPlayer.CharacterAdded:Connect(function()
            task.wait(1)

            if _G.BotVars.ActiveMode == "agree" then
                agreeing = true

                local selectedMessage = _G.BotVars.AgreeMessage
                if selectedMessage then
                    task.wait(0.2)
                    sendChat(selectedMessage)
                end
            end
        end)

        return {
            Execute = function()
                return true
            end
        }

    end
}
