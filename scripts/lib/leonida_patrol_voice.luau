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
        kind_gas_exchange = 3.966,
        kind_shop_hold_up = 3.652,
        kind_workshop_clash = 4.360,
        kind_bar_exchange = 3.443,
        kind_bank_alert = 3.234,
        kind_street_clash = 3.652,
        kind_gang_crossfire = 5.266,
        kind_parking_ambush = 4.801,
        kind_gang_reckoning = 5.208,
        kind_reckless = 3.548,
        kind_hitrun = 2.839,
        kind_suspended = 4.105,
        kind_expired = 3.431,
        kind_robbery = 4.024,
        kind_shooter = 3.339,
        kind_roadrage = 3.490,
        kind_racing = 3.339,
        kind_driveoff = 3.269,
        kind_shoplift = 3.675,
        kind_drunk = 3.118,
        kind_disturbance = 3.048,
        kind_suspicious = 2.421,
        kind_weapon = 3.443,
        kind_dealing = 2.863,
        kind_trespass = 2.433,
        kind_getaway = 3.571,
        kind_road_hazard = 3.524,
        kind_bag_snatch = 3.002,
        intro_1 = 1.783,
        intro_2 = 3.060,
        kind_traffic = 2.015,
        kind_stolen = 2.723,
        kind_dui = 3.559,
        kind_fugitive = 2.805,
        kind_pursuit = 3.048,
        kind_accident = 1.853,
        j_cmd_hands = 2.375, j_cmd_out = 2.828, j_cmd_still = 1.678,
        place_none = 2.027,
        ask_1 = 2.329,
        ask_2 = 3.188,
        accept_1 = 4.244,
        accept_2 = 2.828,
        gone_1 = 2.688,
        gone_2 = 2.468,
        copy_1 = 1.585,
        copy_2 = 1.574,
        on_duty = 2.120,
        off_duty = 2.270,
        plate_clear = 2.375,
        plate_issue = 3.223,
        plate_stolen = 4.337,
        pursuit = 4.558,
        custody = 2.607,
        j_on_duty = 3.954,
        j_off_duty = 3.861,
        j_enroute = 3.942,
        j_stop = 4.442,
        j_tag = 0.831,
        j_end = 0.947,
        j_pursuit = 4.709,
        j_custody = 3.954,
        j_clear = 2.410,
        j_place_none = 1.353,
        j_a = 0.924,
        j_b = 0.900,
        j_c = 0.831,
        j_d = 0.982,
        j_e = 0.738,
        j_f = 1.051,
        j_g = 0.761,
        j_h = 0.970,
        j_j = 0.842,
        j_k = 0.819,
        j_l = 0.726,
        j_m = 0.784,
        j_n = 0.993,
        j_p = 0.866,
        j_r = 0.889,
        j_s = 0.924,
        j_t = 0.784,
        j_u = 1.179,
        j_v = 1.063,
        j_w = 0.924,
        j_x = 0.900,
        j_y = 0.959,
        j_z = 0.517,
        j_0 = 0.866,
        j_1 = 0.750,
        j_2 = 0.703,
        j_3 = 0.761,
        j_4 = 0.703,
        j_5 = 0.842,
        j_6 = 0.796,
        j_7 = 0.726,
        j_8 = 0.622,
        j_9 = 0.750,
        place_ambrosia = 1.945,
        j_place_ambrosia = 1.040,
        place_balsero = 1.806,
        j_place_balsero = 1.075,
        place_big_pine = 1.771,
        j_place_big_pine = 1.028,
        place_buckskin = 2.120,
        j_place_buckskin = 1.493,
        place_capri = 1.864,
        j_place_capri = 0.831,
        place_civic = 2.294,
        j_place_civic = 1.562,
        place_dalton = 2.294,
        j_place_dalton = 1.318,
        place_downtown = 1.841,
        j_place_downtown = 1.051,
        place_draper = 2.247,
        j_place_draper = 1.342,
        place_gloriana = 2.050,
        j_place_gloriana = 1.458,
        place_grayson = 1.655,
        j_place_grayson = 0.947,
        place_hamlet = 1.585,
        j_place_hamlet = 0.761,
        place_key_lento = 1.853,
        j_place_key_lento = 1.040,
        place_la_perle = 1.806,
        j_place_la_perle = 1.017,
        place_millport = 1.725,
        j_place_millport = 0.924,
        place_mountainside = 2.038,
        j_place_mountainside = 1.307,
        place_ocean_beach = 1.922,
        j_place_ocean_beach = 1.075,
        place_port_gellhorn = 2.096,
        j_place_port_gellhorn = 1.435,
        place_ranchers = 1.818,
        j_place_ranchers = 0.924,
        place_salton = 1.574,
        j_place_salton = 1.167,
        place_vice_beach = 2.038,
        j_place_vice_beach = 1.017,
        place_airport = 2.305,
        j_place_airport = 1.841,
        place_waning_sands = 2.131,
        j_place_waning_sands = 1.272,
        place_vice_city = 1.818,
        j_place_vice_city = 1.167,
        place_vice_dale = 1.864,
        j_place_vice_dale = 1.144,
        place_leonard = 2.096,
        j_place_leonard = 1.365,
        id_clear_1 = 2.828,
        id_clear_2 = 2.561,
        id_wanted_1 = 3.954,
        id_wanted_2 = 2.294,
        id_license_1 = 2.886,
        id_clear_3 = 2.445,
        id_clear_4 = 2.897,
        id_wanted_3 = 2.712,
        id_wanted_4 = 2.212,
        id_license_2 = 3.315,
        id_license_3 = 2.642,
        id_license_4 = 3.072,
        j_id_1 = 3.072,
        j_id_2 = 2.921,
        j_id_3 = 3.733,
        j_id_4 = 2.828,
        ch_u1_1 = 3.966,
        ch_u1_2 = 5.057,
        ch_u1_3 = 4.175,
        ch_u1_4 = 4.581,
        ch_u1_5 = 3.548,
        ch_u1_6 = 3.153,
        ch_u1_7 = 3.896,
        ch_u1_8 = 4.151,
        ch_u1_9 = 3.757,
        ch_u1_10 = 5.335,
        ch_dcopy_1 = 2.003,
        ch_u2_1 = 3.931,
        ch_u2_2 = 5.324,
        ch_u2_3 = 4.128,
        ch_u2_4 = 4.999,
        ch_u2_5 = 3.815,
        ch_u2_6 = 3.176,
        ch_u2_7 = 4.105,
        ch_u2_8 = 4.140,
        ch_u2_9 = 4.093,
        ch_u2_10 = 5.684,
        ch_dcopy_2 = 1.469,
        ch_u3_1 = 4.082,
        ch_u3_2 = 5.208,
        ch_u3_3 = 4.198,
        ch_u3_4 = 4.546,
        ch_u3_5 = 3.675,
        ch_u3_6 = 3.269,
        ch_u3_7 = 3.942,
        ch_u3_8 = 4.314,
        ch_u3_9 = 3.815,
        ch_u3_10 = 5.394,
        ch_dcopy_3 = 1.435,
        ch_u4_1 = 3.873,
        ch_u4_2 = 5.161,
        ch_u4_3 = 4.116,
        ch_u4_4 = 4.918,
        ch_u4_5 = 3.803,
        ch_u4_6 = 3.060,
        ch_u4_7 = 4.000,
        ch_u4_8 = 4.000,
        ch_u4_9 = 3.931,
        ch_u4_10 = 5.626,
        ch_dcopy_4 = 1.736,
        ch_u5_1 = 3.826,
        ch_u5_2 = 5.068,
        ch_u5_3 = 4.070,
        ch_u5_4 = 4.476,
        ch_u5_5 = 3.559,
        ch_u5_6 = 3.141,
        ch_u5_7 = 3.815,
        ch_u5_8 = 4.163,
        ch_u5_9 = 3.722,
        ch_u5_10 = 5.266,
        ch_dcopy_5 = 1.655,
        ch_d1 = 4.221,
        ch_d2 = 4.186,
        ch_d3 = 2.491,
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

    -- one of stem_1 .. stem_n (default 2)
    function V.voice_pick(stem: string, n: number?): string
        return stem .. "_" .. tostring(math.random(1, n or 2))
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

    -- "Ask for ID": the officer calls a wants/warrants check (10-29) in, dispatch answers
    -- by voice (random wording), and the same words appear as text when dispatch speaks.
    V.id_reply = nil :: { wait: number, text: string }?
    function V.radio_id(r: Record)
        if r.wants_run then
            return
        end
        r.wants_run = true
        local reply, text
        if r.warrant then
            reply = V.voice_pick("id_wanted", 4)
            text = "Mandat d'arret actif (" .. (r.warrant_for or "motif au dossier") .. "). Soyez prudent."
        elseif r.license ~= "Valid" then
            reply = V.voice_pick("id_license", 4)
            text = "Aucun mandat. Permis : " .. V.document_status(r.license) .. "."
        else
            reply = V.voice_pick("id_clear", 4)
            text = "Identite confirmee. Aucun mandat."
        end
        local ask = V.voice_pick("j_id", 4)
        local wait = 3.0
        if V.voice_enabled and not V.voice_broken and C.VOICE_LEN[ask] ~= nil then
            wait = C.VOICE_LEN[ask] + C.VOICE_GAP_S + 0.4
            V.say({ ask, reply })
        end
        V.id_reply = { wait = wait, text = text }
        log("radio id: " .. (if r.warrant then "wanted" else "clear/license") .. ", clips " .. ask .. " + " .. reply)
    end

    -- every tick
    function V.update_voice(dt: number)
        local pending = V.id_reply
        if pending ~= nil then
            pending.wait -= dt
            if pending.wait <= 0 then
                V.id_reply = nil
                M.hint("DISPATCH", pending.text, 7)
            end
        end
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
