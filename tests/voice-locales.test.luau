local T = require("vise_test")
local new_voice = require("leonida_dispatch/radio/voice")
local packs = require("leonida_dispatch/radio/voice_packs")

T.test("voice: each language has its own files and measured queue durations", function()
    local language, hash = "fr", 0x072B3FF4
    local emitted, handlers = {}, {}
    local C = {}
    local V = { locale = { current = function() return language end } }
    local mock = {
        storage = { get = function() return nil end },
        native = { call = function() return hash end },
        events = {
            on = function(name, callback) handlers[name] = callback end,
            emit = function(name, value)
                if name == "lp.rs.voice.play" then table.insert(emitted, value) end
            end,
        },
    }
    new_voice({ C = C, V = V, vise = mock, log = function() end,
        player_ped = function() return nil end, pos = function() return nil end,
        hint = function() end })
    handlers["lp.rs.pong"]("voice")

    for _, code in { "fr", "en", "es", "de", "zh-CN" } do
        language = code
        V.say({ "intro_1", "kind_gang_crossfire_3", "j_end" })
        V.update_voice(1)
        T.equal(emitted[#emitted], "leonida_dispatch/voice/" .. code .. "/intro_1.opus")
        local duration = packs[code].dispatch.intro_1 + C.VOICE_GAP_S
        T.equal(V.voice_wait, duration)
        V.update_voice(duration / 2)
        T.equal(emitted[#emitted], "leonida_dispatch/voice/" .. code .. "/intro_1.opus")
        V.update_voice(duration)
        T.equal(emitted[#emitted], "leonida_dispatch/voice/" .. code .. "/kind_gang_crossfire_3.opus")
        V.update_voice(packs[code].dispatch.kind_gang_crossfire_3 + 1)
        T.equal(emitted[#emitted], "leonida_dispatch/voice/" .. code .. "/jason_j_end.opus")
    end

    -- languages without recordings: dispatch speaks English
    for _, code in { "ru", "uk", "tr" } do
        language = code
        V.say({ "intro_1" })
        V.update_voice(20)
        T.equal(emitted[#emitted], "leonida_dispatch/voice/en/intro_1.opus")
        T.equal(V.voice_wait, packs.en.dispatch.intro_1 + C.VOICE_GAP_S)
    end

    -- a chosen voice language wins over the language of the texts
    V.voice_language, language = "de", "ru"
    V.say({ "intro_1" })
    V.update_voice(20)
    T.equal(emitted[#emitted], "leonida_dispatch/voice/de/intro_1.opus")
    V.voice_language = "auto"

    language = "zh-CN"
    hash = 0xD058819F
    V.say({ "j_cmd_hands" })
    V.update_voice(2)
    T.equal(emitted[#emitted], "leonida_dispatch/voice/zh-CN/lucia_j_cmd_hands.opus")
    T.equal(V.voice_wait, packs["zh-CN"].lucia.j_cmd_hands + C.VOICE_GAP_S)

    language = "unknown"
    V.say({ "intro_1", "nonexistent" })
    T.equal(#V.voice_queue, 1)
    V.update_voice(1)
    T.equal(emitted[#emitted], "leonida_dispatch/voice/intro_1.opus")
end)
