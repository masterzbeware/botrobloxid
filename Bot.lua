-- Bot.lua
-- MasterZ HUB
-- Modular Command Loader
-- Mendukung subfolder seperti Commands/Dance/MyDawgDance.lua
-- dan Commands/Pose/Salute.lua

--------------------------------------------------
-- REPOSITORY
--------------------------------------------------

local repoBase =
    "https://raw.githubusercontent.com/masterzbeware/botrobloxid/main/Commands/"

local obsidianRepo =
    "https://raw.githubusercontent.com/deividcomsono/Obsidian/main/"

--------------------------------------------------
-- LOAD OBSIDIAN
--------------------------------------------------

local libraryOk, Library = pcall(function()
    local source = game:HttpGet(
        obsidianRepo .. "Library.lua"
    )

    local loader, compileError = loadstring(source)

    if not loader then
        error(
            compileError or
            "Gagal compile Obsidian Library"
        )
    end

    return loader()
end)

if not libraryOk or not Library then
    error(
        "[Bot.lua] Gagal load Obsidian Library: "
        .. tostring(Library)
    )
end

--------------------------------------------------
-- GLOBAL VARIABLES
--------------------------------------------------

_G.BotVars = {
    Players = game:GetService("Players"),
    TextChatService = game:GetService("TextChatService"),
    RunService = game:GetService("RunService"),
    LocalPlayer = game:GetService("Players").LocalPlayer,

    -- Global command state
    CommandTarget = nil,
    ActiveMode = nil,

    -- Mode controllers
    ModeControllers = {},

    

    -- Additional admins
    AdditionalAdmins = {},

    -- Loaded modules
    Modules = {},

    -- UI tabs
    Tabs = {},
}

--------------------------------------------------
-- CREATE WINDOW
--------------------------------------------------

local windowOk, Window = pcall(function()
    return Library:CreateWindow({
        Title = "MasterZ HUB",
        Footer = "1.0.0",
        Icon = 0,
    })
end)

if not windowOk or not Window then
    error(
        "[Bot.lua] Gagal membuat Window: "
        .. tostring(Window)
    )
end

_G.BotVars.Library = Library
_G.BotVars.MainWindow = Window

--------------------------------------------------
-- COMMAND FILES
--------------------------------------------------

local commandFiles = {
    "Utility/Main.lua",
    "Utility/Agree.lua",
    "Formation/Backline.lua",

    -- Dance subfolder
    "Dance/MyDawgDance.lua",

    "Formation/Circle.lua",
    "Movement/Follow.lua",
    "Utility/Absen.lua",
    "Utility/Inspection.lua",
    "Utility/Greetings.lua",
    "Admin/AdminCommand.lua",
    "Formation/Frontline.lua",
    

    -- Pose subfolder
    "Pose/Salute.lua",
    "Pose/Flex.lua",
    "Pose/Pushup.lua",
    "Pose/Situp.lua",
    "Pose/Greeting.lua",
    "Pose/Rest.lua",
    "Pose/Standby.lua",

    "Utility/Sync.lua",

    "Movement/Carry.lua",
    "Movement/Chain.lua",
    "Formation/Horseshoes.lua",
    "Formation/Centerline.lua",
    "Formation/Shield.lua",
    "Formation/Twoline.lua",
    "Formation/Threeline.lua",
    "Diamond.lua",
    "Utility/Message.lua"
}

--------------------------------------------------
-- LOAD COMMAND MODULES
--------------------------------------------------

for _, fileName in ipairs(commandFiles) do
    local url = repoBase .. fileName

    print("[Bot.lua] Mengambil:", url)

    --------------------------------------------------
    -- DOWNLOAD SOURCE
    --------------------------------------------------

    local httpOk, source = pcall(function()
        return game:HttpGet(url)
    end)

    if not httpOk then
        warn(
            "[Bot.lua] HTTP GAGAL:",
            fileName,
            tostring(source)
        )
        continue
    end

    if type(source) ~= "string" or source == "" then
        warn(
            "[Bot.lua] Source kosong:",
            fileName
        )
        continue
    end

    --------------------------------------------------
    -- COMPILE SOURCE
    --------------------------------------------------

    local loader, compileError = loadstring(source)

    if not loader then
        warn(
            "[Bot.lua] SYNTAX ERROR:",
            fileName,
            tostring(compileError)
        )
        continue
    end

    --------------------------------------------------
    -- EXECUTE MODULE CHUNK
    --------------------------------------------------

    local moduleOk, moduleTable = pcall(loader)

    if not moduleOk then
        warn(
            "[Bot.lua] MODULE ERROR:",
            fileName,
            tostring(moduleTable)
        )
        continue
    end

    if type(moduleTable) ~= "table" then
        warn(
            "[Bot.lua] Return module bukan table:",
            fileName
        )
        continue
    end

    --------------------------------------------------
    -- REGISTER MODULE
    -- Dance/MyDawgDance.lua -> mydawgdance
    -- Pose/Salute.lua -> salute
    --------------------------------------------------

    local key = fileName:match("([^/]+)%.lua$")

    if not key then
        warn(
            "[Bot.lua] Nama module tidak valid:",
            fileName
        )
        continue
    end

    key = key:lower()

    _G.BotVars.Modules[key] = moduleTable

    print("[Bot.lua] Loaded:", key)
end

--------------------------------------------------
-- EXECUTION FUNCTION
--------------------------------------------------

local function jalankan(name)
    name = name:lower()

    local module = _G.BotVars.Modules[name]

    if not module then
        warn(
            "[Bot.lua] Module tidak ditemukan:",
            name
        )
        return false
    end

    if type(module.Execute) ~= "function" then
        warn(
            "[Bot.lua] Module tidak memiliki Execute():",
            name
        )
        return false
    end

    local executeOk, executeError = pcall(function()
        module.Execute()
    end)

    if not executeOk then
        warn(
            "[Bot.lua] EXECUTE ERROR:",
            name,
            tostring(executeError)
        )
        return false
    end

    print("[Bot.lua] Executed:", name)

    return true
end

--------------------------------------------------
-- EXECUTION ORDER
--------------------------------------------------

local executionOrder = {
    "main",
    "agree",
    "backline",
    "frontline",
    "twoline",
    "threeline",
    "diamond",

    "circle",
    "follow",
    "absen",
    "inspection",
    "greetings",
    "admincommand",

    "rest",
    "salute",
    "flex",
    "pushup",
    "situp",
    "greeting",
    "standby",
    "sync",
    "carry",
    "chain",
    "horseshoes",

    "centerline",
    "shield",
    "message",

    "mydawgdance",
}

--------------------------------------------------
-- EXECUTE COMMANDS
--------------------------------------------------

for _, name in ipairs(executionOrder) do
    jalankan(name)
end

--------------------------------------------------
-- FINISHED
--------------------------------------------------

print(
    "[Bot.lua] Proses pemuatan command selesai."
)
