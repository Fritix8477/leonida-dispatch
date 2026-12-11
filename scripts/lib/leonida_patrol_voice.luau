-- Leonida Patrol: dispatch and officer radio voice clips.
-- Part of leonida_patrol.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.

type Record = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log = M.log
    local player_ped = M.player_ped
    local pos = M.pos

    -- ---------------------------------------------------------------------------
    -- Dispatch voice: radio clips (Piper voice en_US-lessac-high + ffmpeg radio
    -- effect, made by tools/make_dispatch_voice.py) in leonida_patrol/voice/.
    -- vise.audio.play plays one sound at a time (a new call cuts the old one), so
    -- the clips of a message are queued and started one after another by length.
    -- ---------------------------------------------------------------------------
    C.VOICE_DIR = "leonida_patrol/voice/"
    C.VOICE_GAP_S = 0.06
    C.VOICE_PLACE_M = 2500 -- farther than this from every place: "near your position"
    C.VOICE_LEN = {
        intro_1 = 1.75,
        intro_2 = 1.50,
        kind_traffic = 1.72,
        kind_stolen = 2.27,
        kind_dui = 2.31,
        kind_fugitive = 2.51,
        kind_pursuit = 3.75,
        place_none = 0.93,
        ask_1 = 1.93,
        ask_2 = 1.99,
        accept_1 = 4.60,
        accept_2 = 4.48,
        gone_1 = 3.84,
        gone_2 = 3.42,
        copy_1 = 1.41,
        copy_2 = 1.26,
        on_duty = 2.37,
        off_duty = 3.05,
        plate_clear = 2.24,
        plate_issue = 3.08,
        plate_stolen = 4.95,
        pursuit = 4.88,
        custody = 2.48,
        j_on_duty = 2.45,
        j_off_duty = 3.76,
        j_enroute = 3.26,
        j_stop = 2.78,
        j_tag = 0.21,
        j_end = 0.62,
        j_pursuit = 4.16,
        j_custody = 4.55,
        j_clear = 3.09,
        j_place_none = 0.89,
        j_a = 0.26,
        j_b = 0.44,
        j_c = 0.47,
        j_d = 0.57,
        j_e = 0.40,
        j_f = 0.65,
        j_g = 0.50,
        j_h = 0.44,
        j_j = 0.45,
        j_k = 0.43,
        j_l = 0.26,
        j_m = 0.39,
        j_n = 0.57,
        j_p = 0.30,
        j_r = 0.52,
        j_s = 0.37,
        j_t = 0.48,
        j_u = 0.66,
        j_v = 0.38,
        j_w = 0.37,
        j_x = 0.55,
        j_y = 0.46,
        j_z = 0.36,
        j_0 = 0.52,
        j_1 = 0.28,
        j_2 = 0.18,
        j_3 = 0.35,
        j_4 = 0.32,
        j_5 = 0.24,
        j_6 = 0.30,
        j_7 = 0.43,
        j_8 = 0.19,
        j_9 = 0.43,
        place_ambrosia = 0.96,
        j_place_ambrosia = 0.98,
        place_balsero = 0.96,
        j_place_balsero = 0.87,
        place_big_pine = 1.04,
        j_place_big_pine = 1.04,
        place_buckskin = 1.13,
        j_place_buckskin = 1.24,
        place_capri = 0.87,
        j_place_capri = 0.91,
        place_civic = 1.39,
        j_place_civic = 1.48,
        place_dalton = 1.09,
        j_place_dalton = 1.32,
        place_downtown = 1.18,
        j_place_downtown = 1.01,
        place_draper = 1.12,
        j_place_draper = 1.29,
        place_gloriana = 1.35,
        j_place_gloriana = 1.13,
        place_grayson = 0.79,
        j_place_grayson = 0.95,
        place_hamlet = 0.86,
        j_place_hamlet = 0.81,
        place_key_lento = 0.94,
        j_place_key_lento = 0.90,
        place_la_perle = 0.92,
        j_place_la_perle = 0.91,
        place_millport = 0.93,
        j_place_millport = 0.92,
        place_mountainside = 1.03,
        j_place_mountainside = 1.05,
        place_ocean_beach = 0.98,
        j_place_ocean_beach = 1.18,
        place_port_gellhorn = 1.11,
        j_place_port_gellhorn = 1.26,
        place_ranchers = 0.83,
        j_place_ranchers = 0.83,
        place_salton = 0.71,
        j_place_salton = 0.88,
        place_vice_beach = 1.00,
        j_place_vice_beach = 1.02,
        place_airport = 1.30,
        j_place_airport = 1.39,
        place_waning_sands = 1.02,
        j_place_waning_sands = 1.17,
        place_vice_city = 0.89,
        j_place_vice_city = 1.19,
        place_vice_dale = 1.06,
        j_place_vice_dale = 1.00,
        place_leonard = 1.11,
        j_place_leonard = 1.30,
    }
    -- area names with points (districts from vise-menu's world POI catalog plus the
    -- impound places); the nearest point names the area
    C.VOICE_PLACES = {
        { "ambrosia", -2677.4, 3248.9 }, { "ambrosia", -2888.3, 4299.7 },
        { "balsero", -2863.7, 780.9 }, { "big_pine", -4700.0, -2460.5 },
        { "buckskin", -4225.3, 923.3 }, { "capri", -4377.8, -1893.2 },
        { "capri", -6477.0, 489.9 }, { "capri", -7095.4, 248.7 },
        { "civic", -1585.4, -167.4 }, { "civic", -2146.2, -776.7 },
        { "dalton", 1771.8, -887.5 }, { "downtown", 36.3, 134.9 },
        { "draper", -7412.7, 5068.4 }, { "gloriana", 672.5, -1838.8 },
        { "grayson", -5766.7, 6596.1 }, { "grayson", -7309.1, 4865.8 },
        { "hamlet", -2237.9, -3328.7 }, { "hamlet", -2678.0, -3583.6 },
        { "key_lento", -2779.9, -6201.7 }, { "la_perle", -637.0, 1944.5 },
        { "millport", -735.4, 6163.7 }, { "mountainside", -3137.5, 6953.7 },
        { "ocean_beach", 1419.7, 1321.0 }, { "port_gellhorn", -1540.5, 1195.4 },
        { "port_gellhorn", -5613.1, 5045.0 }, { "port_gellhorn", -6246.4, 3168.4 },
        { "ranchers", -1448.5, 6525.1 }, { "salton", -1327.8, -423.7 },
        { "vice_beach", 1352.7, 2245.7 }, { "vice_beach", 1344.9, 2573.6 },
        { "vice_beach", 1464.0, 381.6 }, { "airport", -2208.1, 149.9 },
        { "waning_sands", -293.0, 3651.2 }, { "vice_city", -1253.7, -1382.9 },
        { "vice_dale", -743.0, 719.2 }, { "leonard", 146.1, 4096.9 },
    }
    V.voice_enabled = vise.storage.get("dispatch_voice") ~= false
    V.voice_queue = {} :: { string }
    V.voice_wait = 0.0
    V.voice_broken = false

    -- clip id for the area around a world point
    function V.voice_place(x: number, y: number): string
        local best, best_d = "none", C.VOICE_PLACE_M
        for _, pl in C.VOICE_PLACES do
            local d = math.sqrt((pl[2] - x) ^ 2 + (pl[3] - y) ^ 2)
            if d < best_d then
                best, best_d = pl[1], d
            end
        end
        return "place_" .. best
    end

    -- one of id_1 / id_2
    function V.voice_pick(stem: string): string
        return stem .. "_" .. tostring(math.random(1, 2))
    end

    -- replace whatever is being said with these clips (append = after it)
    function V.say(ids_in: { string }, append: boolean?)
        if not V.voice_enabled or V.voice_broken or type(vise.audio) ~= "table" then
            return
        end
        -- only clips that exist (a new call without its "kind_" clip must not
        -- switch the voice off for the session)
        local ids: { string } = {}
        for _, id in ids_in do
            if C.VOICE_LEN[id] ~= nil then
                table.insert(ids, id)
            end
        end
        if append and #V.voice_queue > 0 then
            for _, id in ids do
                table.insert(V.voice_queue, id)
            end
            return
        end
        if append and V.voice_wait > 0 then
            V.voice_queue = table.clone(ids) -- starts once the current clip is done
            return
        end
        V.voice_queue = table.clone(ids)
        V.voice_wait = 0
    end

    C.PLACE_NAMES = {
        ambrosia = "Ambrosia", balsero = "Balsero", big_pine = "Big Pine", buckskin = "Buckskin Swamp",
        capri = "Capri", civic = "Vice Civic Center", dalton = "Dalton Island", downtown = "Downtown",
        draper = "Draper Island", gloriana = "Gloriana Key", grayson = "Grayson", hamlet = "Hamlet",
        key_lento = "Key Lento", la_perle = "La Perle", millport = "Millport", mountainside = "Mountainside",
        ocean_beach = "Ocean Beach", port_gellhorn = "Port Gellhorn", ranchers = "Ranchers", salton = "Salton",
        vice_beach = "Vice Beach", airport = "Vice City Airport", waning_sands = "Waning Sands",
        vice_city = "Vice City", vice_dale = "Vice-Dale", leonard = "Leonard County",
    }

    -- the area's name around the player, for text
    function V.voice_place_name(): string
        return C.PLACE_NAMES[V.area_of(player_ped())] or "Leonida"
    end

    -- the area id around the player ("none" when far from every named place)
    function V.area_of(me: string?): string
        if me == nil then
            return "none"
        end
        local x, y = pos(me)
        if x == nil or y == nil then
            return "none"
        end
        return string.sub(V.voice_place(x :: number, y :: number), 7) -- strip "place_"
    end

    -- Jason calls the stop in (10-50, area, tag), dispatch answers with the plate
    function V.radio_stop(r: Record)
        local ids = { "j_stop", "j_place_" .. V.area_of(player_ped()), "j_tag" }
        for k = 1, #r.plate do
            local ch = string.lower(string.sub(r.plate, k, k))
            if ch ~= " " then
                table.insert(ids, "j_" .. ch)
            end
        end
        table.insert(ids, "j_end")
        table.insert(ids, V.voice_pick("copy"))
        if r.stolen then
            table.insert(ids, "plate_stolen")
        elseif r.registration ~= "Valid" or r.insurance ~= "Valid" then
            table.insert(ids, "plate_issue")
        else
            table.insert(ids, "plate_clear")
        end
        V.say(ids)
    end

    -- every tick
    function V.update_voice(dt: number)
        if #V.voice_queue == 0 then
            return
        end
        V.voice_wait -= dt
        if V.voice_wait > 0 then
            return
        end
        local id = table.remove(V.voice_queue, 1)
        local ok, played = pcall(vise.audio.play, C.VOICE_DIR .. id .. ".opus")
        if not ok or played ~= true then
            log("dispatch voice: could not play " .. id .. " (" .. tostring(played) .. "), voice off until reload")
            V.voice_broken = true
            V.voice_queue = {}
            return
        end
        V.voice_wait = (C.VOICE_LEN[id] or 1.5) + C.VOICE_GAP_S
    end
end
