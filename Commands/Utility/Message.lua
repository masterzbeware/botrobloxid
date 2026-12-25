return {
    Execute = function()

        ----------------------------------------------------------------
        -- SERVICES
        ----------------------------------------------------------------

        local Players = game:GetService("Players")
        local TextChatService = game:GetService("TextChatService")

        local LocalPlayer = Players.LocalPlayer

        if not LocalPlayer then
            warn("[Message] LocalPlayer tidak ditemukan.")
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

                warn(
                    "[Message] Gagal load Admin.lua."
                )

                return

            end

        end


        ----------------------------------------------------------------
        -- VARIABLES
        ----------------------------------------------------------------

        local connectedPlayers = {}


        ----------------------------------------------------------------
        -- PARSER PERINTAH (MANDIRI)
        ----------------------------------------------------------------
        -- Message.lua meneruskan chat Admin / CommandTarget sebagai
        -- chat biasa, KECUALI pesan itu adalah perintah bot. Daftar
        -- perintah ditulis di file ini sendiri dan tidak memakai
        -- Perfix.lua: kosakata di bawah mengikuti perintah yang
        -- dipakai modul-modul lain.
        --
        -- Perintah ditulis dengan kata biasa: huruf besar/kecil dan
        -- tanda baca diabaikan, kata pengisi ("tolong", "dong",
        -- "siap", dll) dilewati, dan salah ketik satu huruf pada kata
        -- panjang (6 huruf atau lebih) tetap dikenali.
        --
        -- Format satu perintah (intent) pada INTENTS:
        --   Words           = { kata = poin }
        --   Phrases         = { ["dua kata"] = poin_tambahan }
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

        -- Memecah pesan menjadi daftar { raw = kata asli,
        -- norm = kata yang sudah dirapikan (untuk dicocokkan) }.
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

                -- Perintah berhenti milik formasi lain.
                unshield = 3,
                unhorseshoes = 3,
                unhorseshoe = 3,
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
        -- Kosakata semua perintah bot (follow, formasi, pose, sync,
        -- agree, dll). Pesan yang dikenali di sini tidak diteruskan
        -- sebagai chat biasa.
        ----------------------------------------------------------------

        local INTENTS = {

            -- Ikuti
            follow = {
                Words = {
                    ikuti = 2,
                    ikut = 2,
                    ikutin = 2,
                    mengikuti = 2,
                    follow = 2,
                    following = 2,
                    kejar = 2,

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

                    satu = 1,
                    banjar = 1,
                    lurus = 1,
                    tunggal = 1,

                    formasi = 0,
                    baris = 0,
                },

                Phrases = {
                    ["satu banjar"] = 2,
                    ["banjar tunggal"] = 2,
                    ["baris lurus"] = 2,
                },
            },

            -- Formasi melingkar
            circle = {
                Words = {
                    formasi = 1,
                    barisan = 1,

                    melingkar = 1,
                    lingkar = 1,
                    lingkaran = 1,

                    penuh = 0,
                },

                Phrases = {
                    ["lingkar penuh"] = 1,
                },
            },

            -- Formasi depan
            frontline = {
                Words = {
                    frontline = 2,

                    formasi = 1,
                    barisan = 1,
                    depan = 1,

                    saf = 0,
                    satu = 0,
                },

                Phrases = {
                    ["saf depan"] = 2,
                    ["satu saf"] = 2,
                },
            },

            -- Formasi belakang
            backline = {
                Words = {
                    backline = 2,

                    formasi = 1,
                    barisan = 1,
                    belakang = 1,

                    saf = 0,
                },

                Phrases = {
                    ["saf belakang"] = 2,
                },
            },

            -- Formasi tengah
            centerline = {
                Words = {
                    centerline = 2,

                    formasi = 1,
                    barisan = 1,
                    tengah = 1,

                    saf = 0,
                },

                Phrases = {
                    ["saf tengah"] = 2,
                },
            },

            -- Formasi tapal kuda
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

            -- Formasi pengamanan / berjaga
            shield = {
                Words = {
                    formasi = 1,
                    bentuk = 1,
                    barisan = 1,
                    baris = 1,
                    line = 1,

                    shield = 2,
                    pengamanan = 2,
                    pengaman = 2,
                    berjaga = 2,
                    jaga = 2,
                    jagain = 2,
                    kawal = 2,
                    mengawal = 2,
                    guard = 2,
                },
            },

            -- Formasi dua baris
            twoline = {
                Words = {
                    formasi = 1,
                    bentuk = 1,
                    barisan = 1,
                    baris = 1,
                    line = 1,

                    twoline = 2,
                    two = 1,
                    dua = 1,

                    banjar = 1,
                },
            },

            -- Formasi tiga baris
            threeline = {
                Words = {
                    threeline = 2,

                    three = 1,
                    tiga = 1,

                    formasi = 0,
                    bentuk = 0,
                    barisan = 0,
                    baris = 0,
                    banjar = 0,
                    line = 0,
                },

                Phrases = {
                    ["tiga baris"] = 2,
                    ["baris tiga"] = 2,
                    ["barisan tiga"] = 2,
                    ["tiga banjar"] = 2,
                    ["banjar tiga"] = 2,
                    ["three line"] = 2,
                },
            },

            -- Formasi ganda (carry)
            carrypair = {
                Priority = 1,

                Words = {
                    formasi = 1,

                    ganda = 2,
                },
            },

            uncarry = {
                Threshold = 3,
                Priority = 1,
                StrictRemainder = true,

                Words = {
                    uncarry = 3,
                },
            },

            -- Formasi rantai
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

            -- Sinkron dance
            sync = {
                Priority = 1,

                Words = {
                    sync = 2,
                    mirror = 2,
                    syncdance = 2,
                    dance = 2,
                },
            },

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

            -- Siaga
            standby = {
                Words = {
                    sedia = 2,
                    siaga = 2,
                    bersiap = 2,
                },
            },

            -- Istirahat
            rest = {
                Words = {
                    istirahat = 2,
                    beristirahat = 2,

                    ditempat = 0,
                },
            },

            unrest = {
                Threshold = 3,
                Priority = 1,
                StrictRemainder = true,

                Words = {
                    unistirahat = 3,
                    unrest = 3,
                },
            },

            -- Hormat
            salute = {
                Words = {
                    hormat = 2,
                    menghormat = 2,
                    penghormatan = 2,

                    beri = 0,
                    memberi = 0,
                    grak = 0,
                },
            },

            unsalute = {
                Threshold = 3,
                Priority = 1,
                StrictRemainder = true,

                Words = {
                    unhormat = 3,
                },
            },

            -- Beri salam (Greeting.lua)
            greeting = {
                Words = {
                    salam = 1,

                    beri = 0,
                },

                Phrases = {
                    ["beri salam"] = 1,
                },
            },

            ungreeting = {
                Threshold = 3,
                Priority = 1,
                StrictRemainder = true,

                Words = {
                    unsalam = 3,
                    ungreeting = 3,
                },
            },

            -- Pushup
            pushup = {
                Words = {
                    pushup = 2,

                    mulai = 0,
                },
            },

            unpushup = {
                Threshold = 3,
                Priority = 1,
                StrictRemainder = true,

                Words = {
                    unpushup = 3,
                },
            },

            -- Situp
            situp = {
                Words = {
                    situp = 2,

                    mulai = 0,
                },
            },

            unsitup = {
                Threshold = 3,
                Priority = 1,
                StrictRemainder = true,

                Words = {
                    unsitup = 3,
                },
            },

            -- Pamer otot
            flex = {
                Words = {
                    otot = 1,

                    pamer = 0,
                    tunjukkan = 0,
                    tunjukan = 0,
                    pose = 0,
                },

                Phrases = {
                    ["pamer otot"] = 1,
                    ["tunjukkan otot"] = 1,
                    ["tunjukan otot"] = 1,
                    ["pose otot"] = 1,
                },
            },

            unflex = {
                Threshold = 3,
                Priority = 1,
                StrictRemainder = true,

                Words = {
                    unflex = 3,
                },
            },

            -- Agree (mengerti / jelas / pertanyaan / pimpinan)
            agree_mengerti = {
                StrictRemainder = true,

                Words = {
                    mengerti = 2,
                    apakah = 0,
                },
            },

            agree_jelas = {
                StrictRemainder = true,

                Words = {
                    jelas = 2,
                },
            },

            agree_pertanyaan = {
                StrictRemainder = true,

                Words = {
                    ada = 0,
                    pertanyaan = 2,
                },
            },

            agree_siap = {
                Threshold = 1,
                StrictRemainder = true,

                Words = {
                    barisan = 1,
                    pimpin = 2,
                    pimpinan = 2,
                    pasukan = 2,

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

            -- Ucapan Natal (Greetings.lua).
            -- Frasa dikenali supaya tidak diteruskan sebagai chat biasa.
            christmas = {
                Threshold = 4,

                Words = {
                    selamat = 0,
                    natal = 0,
                    merry = 0,
                    christmas = 0,
                    ucapkan = 0,
                },

                Phrases = {
                    ["selamat natal"] = 5,
                    ["merry christmas"] = 5,
                },
            },

            -- Pemeriksaan kerapian / perlengkapan (Inspection.lua).
            -- Frasa dikenali supaya tidak diteruskan sebagai chat biasa.
            inspection = {
                Threshold = 4,

                Words = {
                    periksa = 0,
                    cek = 0,
                    check = 0,
                    kerapian = 0,
                    perlengkapan = 0,
                    mulai = 0,
                },

                Phrases = {
                    ["periksa kerapian"] = 5,
                    ["cek kerapian"] = 5,
                    ["check kerapian"] = 5,
                    ["periksa perlengkapan"] = 5,
                    ["cek perlengkapan"] = 5,
                    ["check perlengkapan"] = 5,
                },
            },

            -- Serahkan pimpinan ke pemain tertentu (AdminCommand.lua).
            transfer = {
                Threshold = 4,
                Priority = 2,

                Words = {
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

            -- Ambil alih pimpinan (AdminCommand.lua).
            takeover = {
                Threshold = 4,
                Priority = 2,

                Words = {
                    pimpinan = 0,
                    ambil = 0,
                    alih = 0,
                },

                Phrases = {
                    ["pimpinan saya ambil alih"] = 5,
                },
            },

            -- AdminCommand.lua: tambah / hapus admin, alihkan / kembalikan
            -- kendali. Dikenali supaya tidak diteruskan sebagai chat biasa.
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

            handover = {
                Threshold = 3,

                Words = {
                    alihkan = 3,
                    serahkan = 3,
                    pengalihan = 3,

                    kendali = 0,
                    kontrol = 0,
                    admincommand = 0,
                },
            },

            takeback = {
                Threshold = 3,

                Words = {
                    kembalikan = 3,

                    kendali = 0,
                    kontrol = 0,
                },

                Phrases = {
                    ["ambil kendali"] = 3,
                    ["ambil kontrol"] = 3,
                },
            },

            -- Siap grak / tegak grak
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

        -- Mengembalikan nama perintah yang cocok dengan pesan, atau nil
        -- jika pesan bukan perintah. Message.lua hanya perlu tahu apakah
        -- pesan itu perintah, jadi tidak ada penolakan karena ambigu:
        -- selama ada satu perintah yang cocok, pesan tidak diteruskan.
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

            -- Skor tiap perintah.
            local scores = {}

            for name, def in pairs(INTENTS) do
                local score = 0
                local counted = {}

                for index, token in ipairs(content) do
                    local word = resolveWord(token.norm, def.Words)

                    if word then
                        known[index] = true

                        -- Kata yang diulang hanya dihitung sekali.
                        if not counted[word] then
                            counted[word] = true
                            score += def.Words[word]
                        end
                    end
                end

                if def.Phrases then
                    for phrase, points in pairs(def.Phrases) do
                        if joined:find(" " .. phrase .. " ", 1, true) then
                            score += points
                        end
                    end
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
            local remainder = 0

            for index, token in ipairs(content) do
                if not known[index]
                    and not SELF_WORDS[token.norm]
                    and not CONNECTORS[token.norm] then

                    remainder += 1
                end
            end

            -- Ada perintah yang cocok?
            for name, def in pairs(INTENTS) do
                if (scores[name] or 0) >= (def.Threshold or 2)
                    and not (def.StrictRemainder and remainder > 0) then

                    return name
                end
            end

            return nil
        end


        ----------------------------------------------------------------
        -- CHECK EXCLUDED CHARACTER
        ----------------------------------------------------------------

        local function containsExcludedCharacter(message)

            if not message or message == "" then
                return true
            end


            ----------------------------------------------------------------
            -- PESAN YANG DIAWALI SIMBOL PERINTAH TIDAK DIBALAS
            --
            -- / \ @ ! # $ % ^ & * ( ) |
            --
            -- Pesan seperti ini bukan perintah (lihat Perfix.lua),
            -- tetapi juga bukan obrolan biasa, jadi tidak diteruskan.
            ----------------------------------------------------------------

            local blockedPrefixes = {

                ["/"] = true,
                ["\\"] = true,
                ["@"] = true,
                ["!"] = true,
                ["#"] = true,
                ["$"] = true,
                ["%"] = true,
                ["^"] = true,
                ["&"] = true,
                ["*"] = true,
                ["("] = true,
                [")"] = true,
                ["|"] = true,

            }

            local firstCharacter =
                message:match("^%s*(.)")

            if firstCharacter
                and blockedPrefixes[firstCharacter] then

                return true

            end


            ----------------------------------------------------------------
            -- CHARACTER YANG TIDAK BOLEH DIBALAS
            ----------------------------------------------------------------

            local excludedCharacters = {

                "!",
                "?",
                "/",
                "\\",
                ".",

            }


            for _, character in ipairs(
                excludedCharacters
            ) do

                if message:find(
                    character,
                    1,
                    true
                ) then

                    return true

                end

            end


            return false

        end


        ----------------------------------------------------------------
        -- SEND MESSAGE
        ----------------------------------------------------------------

        local function sendMessage(message)

            if not message
                or message == "" then

                return

            end


            local success, err =
                pcall(function()


                    ----------------------------------------------------
                    -- TEXT CHAT SYSTEM
                    ----------------------------------------------------

                    local textChannels =
                        TextChatService:FindFirstChild(
                            "TextChannels"
                        )


                    if not textChannels then

                        warn(
                            "[Message] TextChannels tidak ditemukan."
                        )

                        return

                    end


                    ----------------------------------------------------
                    -- GENERAL CHANNEL
                    ----------------------------------------------------

                    local generalChannel =
                        textChannels:FindFirstChild(
                            "RBXGeneral"
                        )


                    if not generalChannel then

                        warn(
                            "[Message] RBXGeneral tidak ditemukan."
                        )

                        return

                    end


                    ----------------------------------------------------
                    -- SEND
                    ----------------------------------------------------

                    generalChannel:SendAsync(
                        message
                    )

                end)


            if not success then

                warn(
                    "[Message] Gagal mengirim pesan:",
                    err
                )

            end

        end


        ----------------------------------------------------------------
        -- HANDLE MESSAGE
        ----------------------------------------------------------------

        local function handleMessage(
            message,
            sender
        )

            if not message
                or not sender then

                return

            end


            ----------------------------------------------------------------
            -- JANGAN BALAS CHAT BOT SENDIRI
            ----------------------------------------------------------------

            if sender == LocalPlayer then
                return
            end


            ----------------------------------------------------------------
            -- CHECK ADMIN
            ----------------------------------------------------------------

            local isAdmin = false

            pcall(function()

                isAdmin =
                    Admin:IsAdmin(sender)

            end)


            ----------------------------------------------------------------
            -- CHECK COMMAND TARGET
            ----------------------------------------------------------------

            local isCommandTarget =
                (
                    _G.BotVars.CommandTarget
                    == sender
                )


            ----------------------------------------------------------------
            -- SETELAH BOT DIALIHKAN KE AdminCommand.lua
            --
            -- Admin utama (Admin.lua) tidak boleh memberi perintah lagi,
            -- dan chat-nya tidak diteruskan. Hanya admin tambahan dari
            -- AdminCommand.lua yang bisa.
            ----------------------------------------------------------------

            if _G.BotVars.AdminHandover
                and Admin.AllowedUsers
                and Admin.AllowedUsers[sender.UserId] == true then

                isAdmin = false
                isCommandTarget = false

            end


            ----------------------------------------------------------------
            -- CLEAN MESSAGE
            ----------------------------------------------------------------

            local cleanMessage =
                message
                :gsub("^%s+", "")
                :gsub("%s+$", "")


            if cleanMessage == "" then
                return
            end


            ----------------------------------------------------------------
            -- COMMAND
            ----------------------------------------------------------------

            local lower =
                cleanMessage:lower()


            ----------------------------------------------------------------
            -- !STOP
            --
            -- HANYA ADMIN
            --
            -- Karena Message.lua bukan controller mode,
            -- !stop cukup diabaikan di sini.
            -- Controller lain yang menangani !stop.
            ----------------------------------------------------------------

            if lower == "!stop" then

                return

            end


            ----------------------------------------------------------------
            -- !MESSAGE
            --
            -- ADMIN:
            --     !message
            --
            -- COMMAND TARGET:
            --     !message
            ----------------------------------------------------------------

            if lower == "!message" then

                if not isAdmin
                    and not isCommandTarget then

                    print(
                        "[Message] !message ditolak:",
                        sender.Name
                    )

                    return

                end


                print(
                    "[Message] Mode aktif | Sender:",
                    sender.Name,
                    "| Admin:",
                    isAdmin,
                    "| CommandTarget:",
                    isCommandTarget
                )


                return

            end


            ----------------------------------------------------------------
            -- !MESSAGE PLAYER
            --
            -- HANYA ADMIN
            --
            -- Command ini hanya digunakan untuk memilih
            -- CommandTarget baru.
            ----------------------------------------------------------------

            local targetName =
                cleanMessage:match(
                    "^!message%s+(.+)$"
                )


            if targetName then

                if not isAdmin then

                    print(
                        "[Message] !message PLAYER ditolak:",
                        sender.Name,
                        "bukan Admin."
                    )

                    return

                end


                ----------------------------------------------------------------
                -- FIND TARGET
                ----------------------------------------------------------------

                local target = nil

                local searchName =
                    targetName:lower()


                ------------------------------------------------------------
                -- EXACT USERNAME / DISPLAY NAME
                ------------------------------------------------------------

                for _, player in ipairs(
                    Players:GetPlayers()
                ) do

                    if player.Name:lower()
                        == searchName
                        or player.DisplayName:lower()
                        == searchName then

                        target = player
                        break

                    end

                end


                ------------------------------------------------------------
                -- PREFIX USERNAME
                ------------------------------------------------------------

                if not target then

                    for _, player in ipairs(
                        Players:GetPlayers()
                    ) do

                        if player.Name:lower():sub(
                            1,
                            #searchName
                        ) == searchName then

                            target = player
                            break

                        end

                    end

                end


                ------------------------------------------------------------
                -- TARGET TIDAK DITEMUKAN
                ------------------------------------------------------------

                if not target then

                    warn(
                        "[Message] Player tidak ditemukan:",
                        targetName
                    )

                    return

                end


                ----------------------------------------------------------------
                -- SET COMMAND TARGET
                ----------------------------------------------------------------

                _G.BotVars.CommandTarget =
                    target


                print(
                    "[Message] CommandTarget sekarang:",
                    target.Name,
                    "| Dipilih oleh Admin:",
                    sender.Name
                )


                return

            end


            ----------------------------------------------------------------
            -- HANYA ADMIN / COMMAND TARGET
            ----------------------------------------------------------------

            if not isAdmin
                and not isCommandTarget then

                return

            end


            ----------------------------------------------------------------
            -- JANGAN FORWARD JIKA PESAN ADALAH PERINTAH
            --
            -- Contoh: berhenti, ikuti saya, formasi berjaga,
            -- formasi depan, formasi tengah, formasi diamond,
            -- formasi melingkar, formasi belakang.
            --
            -- Perintah dikenali oleh parser bahasa natural milik file
            -- ini (lihat DAFTAR PERINTAH di atas), tanpa Perfix.lua.
            ----------------------------------------------------------------

            local intent = classify(cleanMessage)

            if intent then

                print(
                    "[Message] Forward dilewati (perintah:",
                    tostring(intent) .. ")",
                    "| Sender:",
                    sender.Name
                )

                return

            end


            ----------------------------------------------------------------
            -- JANGAN FORWARD PERINTAH CARRY (FORMASI BERTINGKAT)
            --
            -- Cadangan jika intent carry belum terdaftar di parser
            -- (misalnya Carry.lua belum selesai dimuat), supaya pesan
            -- tidak ikut diteruskan dan bentrok dengan Carry.lua.
            --
            -- Contoh: formasi bertingkat, carry, uncarry.
            ----------------------------------------------------------------

            local carryWords = {

                bertingkat = true,
                carry = true,
                uncarry = true,

            }

            local normalized =
                lower:gsub(
                    "[^%w%s_]",
                    " "
                )

            for word in normalized:gmatch("%S+") do

                if carryWords[word] then

                    print(
                        "[Message] Forward dilewati (perintah carry)",
                        "| Sender:",
                        sender.Name
                    )

                    return

                end

            end


            ----------------------------------------------------------------
            -- JANGAN FORWARD PERINTAH PAMER OTOT (FLEX)
            --
            -- Cadangan jika intent flex belum terdaftar di parser
            -- (misalnya Flex.lua belum dimuat), supaya pesan tidak ikut
            -- diteruskan sebagai chat dan bentrok dengan Flex.lua.
            --
            -- Contoh: pamer otot, tunjukkan otot, tunjukan otot,
            -- pose otot.
            ----------------------------------------------------------------

            local flexPhrases = {

                "pamer otot",
                "tunjukkan otot",
                "tunjukan otot",
                "pose otot",

            }

            local flexText =
                " "
                .. (normalized:gsub("%s+", " "))
                .. " "

            for _, phrase in ipairs(flexPhrases) do

                if flexText:find(
                    " " .. phrase .. " ",
                    1,
                    true
                ) then

                    print(
                        "[Message] Forward dilewati (perintah pamer otot)",
                        "| Sender:",
                        sender.Name
                    )

                    return

                end

            end


            ----------------------------------------------------------------
            -- JANGAN FORWARD PERINTAH AMBIL ALIH PIMPINAN
            --
            -- "pimpinan saya ambil alih" ditangani AdminCommand.lua
            -- (bot membalas "Siap menerima perintah"). Pesan ini tidak
            -- boleh ikut diteruskan sebagai chat biasa, sehingga semua
            -- bot tidak mengulang kalimat Admin.
            --
            -- Cukup memuat kata pimpinan + ambil + alih, jadi urutan
            -- kata atau kata pengisi (tolong, dong, dll) tidak masalah.
            ----------------------------------------------------------------

            local takeoverWords = {}

            for word in normalized:gmatch("%S+") do

                takeoverWords[word] = true

            end

            if takeoverWords.pimpinan
                and takeoverWords.ambil
                and takeoverWords.alih then

                print(
                    "[Message] Forward dilewati (ambil alih pimpinan)",
                    "| Sender:",
                    sender.Name
                )

                return

            end


            ----------------------------------------------------------------
            -- IGNORE PESAN YANG MENGANDUNG
            -- ! ? / \ .
            ----------------------------------------------------------------

            if containsExcludedCharacter(
                cleanMessage
            ) then

                return

            end


            ----------------------------------------------------------------
            -- KIRIM PESAN YANG SAMA
            ----------------------------------------------------------------

            print(
                "[Message] Forward:",
                cleanMessage,
                "| Sender:",
                sender.Name
            )


            sendMessage(
                cleanMessage
            )

        end


        ----------------------------------------------------------------
        -- CONNECT PLAYER CHAT
        ----------------------------------------------------------------

        local function connectPlayerChat(
            player
        )

            if connectedPlayers[player] then
                return
            end


            connectedPlayers[player] = true


            player.Chatted:Connect(
                function(message)

                    handleMessage(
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

            connectPlayerChat(
                player
            )

        end


        ----------------------------------------------------------------
        -- PLAYER ADDED
        ----------------------------------------------------------------

        Players.PlayerAdded:Connect(
            function(player)

                connectPlayerChat(
                    player
                )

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
        -- READY
        ----------------------------------------------------------------

        print(
            "[Message] Loaded untuk:",
            LocalPlayer.Name
        )

    end
}
