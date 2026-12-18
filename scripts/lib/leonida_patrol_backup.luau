-- Leonida Patrol: backup unit and radio traffic.
-- Part of leonida_patrol.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.
--
-- Backup (experimental): a patrol car (VISE::_CREATE_VEHICLE, as the locker) and an
-- officer prepared off-camera when possible appear behind
-- the player, the officer is seated at the wheel, lights on, and drives to the
-- player (TASK_VEHICLE_DRIVE_TO_COORD, the pull-over task) or, in a pursuit, to the
-- suspect car. On scene it parks with the lights on. It clears when the call ends,
-- after C.BACKUP_STAY_S on scene, or when the player is far away.
--
-- Radio: other units talk on the radio now and then (text), and the player can
-- send short codes from the F4 menu (10-4, Code 4, 10-8, status).

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, pos, valid = M.log, M.hint, M.call, M.pos, M.valid
    local dist_between, vehicle_of, is_dead = M.dist_between, M.vehicle_of, M.is_dead
    local handle_buf, follow_blip, remove_blip = M.handle_buf, M.follow_blip, M.remove_blip
    local driver_of, rand, pick = M.driver_of, M.rand, M.pick

    C.BACKUP_SPAWN_M = 34
    local backup_model = "0x4A107770FE63D53A" -- vise-validate: model-hash
    local backup_officer = "0x9A48388B0AD1E29F" -- vise-validate: model-hash (Vice City patrol officer)
    C.BACKUP_COOLDOWN_S = 90
    C.BACKUP_ARRIVE_M = 22
    C.BACKUP_STAY_S = 180
    C.BACKUP_FAR_M = 400
    C.BACKUP_GIVE_UP_S = 150 -- not on scene after this: clears
    C.BACKUP_UNITS = { "2-Adam-12", "3-Lincoln-7", "1-Mary-4", "4-Edward-9", "2-Tom-3" }

    V.backup = nil :: any -- { phase, car, ped, model, x, y, z, h, t, unit, blip, task_t }
    V.backup_ready_at = 0.0
    V.want_backup = false

    local function delete(h: string?)
        if h ~= nil and valid(h) then
            V.keep_driver(h, false)
            V.delete_entity(h)
        end
    end

    -- Keep service vehicles out of view until their driver is confirmed at the wheel.
    function V.stage_unit_vehicle(car: string, staged: boolean)
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", car, not staged)
        call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", car, not staged, not staged, false)
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, staged)
    end

    local function remember_known(me: string, b: any, cars: boolean)
        table.clear(b.known)
        local entities = if cars then M.nearby_vehicles(me) else V.nearby_peds(me)
        for _, h in entities do
            b.known[h] = true
        end
    end

    -- the unit leaves: drives off on its own (DRIVE_WANDER) and is left to the game
    function V.release_backup(why: string?, gone: boolean?)
        local b = V.backup
        if b == nil then
            return
        end
        V.backup = nil
        remove_blip(b.blip)
        if b.model ~= nil then
            call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", b.model)
        end
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", backup_officer)
        if gone or not b.ready or b.car == nil or driver_of(b.car) ~= b.ped then
            delete(b.ped)
            delete(b.car)
        else
            if b.ped ~= nil and valid(b.ped) and b.car ~= nil and valid(b.car) then
                call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", b.car, false)
                V.ai("release", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", b.ped, b.car, 12.0, C.STYLE_NORMAL, false)
                V.keep_driver(b.ped, false)
                call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(b.ped))
                call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", handle_buf(b.car))
            else
                delete(b.ped)
                delete(b.car)
            end
        end
        log("backup: released (" .. tostring(why) .. ")")
        if why ~= nil and not gone then
            hint("RADIO", b.unit .. ": Code 4, effacement de la scene.", 5)
        end
    end

    function V.request_backup(me: string)
        if V.backup ~= nil then
            hint("RADIO", "Les renforts sont deja en route.", 3)
            return
        end
        local now = M.clock()
        if now < V.backup_ready_at then
            hint("RADIO", string.format("Le central : toutes les unites sont occupees. Reessayez dans %d s.", math.ceil(V.backup_ready_at - now)), 4)
            return
        end
        local preset = C.SHOP_PRESETS and C.SHOP_PRESETS[backup_model]
        local model: string? = if preset ~= nil then backup_model else next(V.police_models)
        local x, y, z = pos(me)
        if model == nil or x == nil then
            hint("RADIO", "Le central : aucune unite disponible (passer une fois a proximite d'une voiture de police).", 5)
            return
        end
        -- Keep the spawn within range of the nearby vehicle and pedestrian lists.
        local bx, by, bz, bh, how = V.unit_spot(me)
        local needs_distance = bx == nil or ((bx - (x :: number)) ^ 2 + ((by :: number) - (y :: number)) ^ 2 < 26 ^ 2)
        if needs_distance then
            local src = vehicle_of(me) or me
            local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", src)
            if not ok or type(fx) ~= "number" or type(fy) ~= "number" then
                fx, fy = 0, 1
            end
            local rx = (x :: number) - (fx :: number) * C.BACKUP_SPAWN_M
            local ry = (y :: number) - (fy :: number) * C.BACKUP_SPAWN_M
            local rz = V.ground_z(rx, ry, z :: number)
            if rz ~= nil and V.is_on_road(rx, ry, rz) then
                bx, by, bz, bh = rx, ry, rz + 0.5, math.atan2(-(fx :: number), fy :: number)
                how = "road behind the officer"
            end
        end
        if bx == nil then
            hint("RADIO", "Le central : aucun point d'arrivee accessible. Rapprochez-vous d'une route.", 5)
            return
        end
        call("STREAMING::REQUEST_MODEL", "u64->", model)
        call("STREAMING::REQUEST_MODEL", "u64->", backup_officer)
        V.backup = { phase = "load", model = model, preset = preset, x = bx :: number, y = by :: number, z = bz :: number,
            h = bh :: number, t = 0, unit = pick(C.BACKUP_UNITS), task_t = 99, known = {} }
        V.backup_ready_at = now + C.BACKUP_COOLDOWN_S
        log(string.format("backup: requested, model %s at (%.0f, %.0f), %s", model, bx :: number, by :: number, tostring(how)))
        hint("RADIO", "Vous : demande de renforts sur ma position.", 4)
        V.say({ "j_enroute" })
    end

    local function find_near(list: { string }, model: string, x: number, y: number, r: number, cars: boolean, skip: { [string]: boolean }): string?
        local best, distance = nil, r ^ 2
        for _, h in list do
            if not skip[h] and (if cars then driver_of(h) == nil else vehicle_of(h) == nil) then
                local hx, hy = pos(h)
                if hx ~= nil and hy ~= nil then
                    local d = (hx - x) ^ 2 + (hy - y) ^ 2
                    if d < distance then
                        local ok, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
                        if ok and type(m) == "string" and m:upper() == model:upper() then
                            best, distance = h, d
                        end
                    end
                end
            end
        end
        return best
    end

    local function lights_on(car: string)
        local ok, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", car)
        if ok and on ~= true then
            call("VEHICLE::SET_VEHICLE_SIREN", "h,b->", car, true) -- toggle
        end
        call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", car, true)
    end

    local function drive_to(b: any, tx: number, ty: number, tz: number, fast: boolean)
        V.ai("pull", "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
            b.ped, b.car, tx, ty, tz, if fast then 30.0 else 20.0, 1, 0,
            if fast then C.STYLE_FLEE else C.STYLE_NORMAL, 6.0, 12.0)
    end

    -- every tick on duty
    function V.update_backup(me: string, dt: number)
        if V.want_backup then
            V.want_backup = false
            V.open_backup_menu(me) -- police backup, ambulance or tow truck (lib/leonida_patrol_scene.luau)
        end
        if V.want_police_backup then
            V.want_police_backup = false
            V.request_backup(me)
        end
        local b = V.backup
        if b == nil then
            return
        end
        b.t += dt
        if b.phase == "load" then
            local ok_l, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", b.model)
            local ok_p, officer_loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", backup_officer)
            if ok_l and loaded == true and ok_p and officer_loaded == true and b.t <= 8 then
                remember_known(me, b, true)
                local ok, taken = call("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", b.model, b.x, b.y, b.z, b.h)
                if ok and taken == 0 then
                    return
                end
                if ok and taken == 1 then
                    b.phase, b.t = "find_car", 0
                    return
                end
                log("backup: car refused: " .. tostring(taken))
            elseif b.t < 8 then
                return
            end
            V.release_backup(nil, true)
            hint("RADIO", "Le central : aucune unite disponible pour le moment.", 4)
            return
        end
        if b.phase == "find_car" then
            local car = find_near(M.nearby_vehicles(me), b.model, b.x, b.y, 22, true, b.known)
            if car ~= nil then
                b.car = car
                V.stage_unit_vehicle(car, true)
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
                if b.preset ~= nil and not call("VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", car, b.preset.preset) then
                    log("backup: police preset refused")
                    V.release_backup(nil, true)
                    hint("RADIO", "Le central : aucun vehicule de police disponible.", 4)
                    return
                end
                local x, y, z = pos(car)
                if x ~= nil and y ~= nil and z ~= nil then
                    b.x, b.y, b.z = x, y, z
                end
                b.phase, b.t = "spawn_ped", 0
            elseif b.t > 7 then
                log("backup: spawned car not found")
                V.release_backup(nil, true)
                hint("RADIO", "Le central : aucune unite disponible pour le moment.", 4)
            end
            return
        end
        if b.car == nil or not valid(b.car) then
            V.release_backup(nil, true)
            return
        end
        if b.phase == "spawn_ped" then
            remember_known(me, b, false)
            local x, y = b.x + math.cos(b.h) * 2.5, b.y + math.sin(b.h) * 2.5
            local ok, taken = call("VISE::_CREATE_PED", "u64,v3,f32->i32", backup_officer, x, y, b.z + 0.3, b.h)
            if ok and taken == 1 then
                b.phase, b.t = "find_ped", 0
            elseif not ok or taken ~= 0 or b.t > 5 then
                log("backup: officer request failed: " .. tostring(taken))
                V.release_backup(nil, true)
                hint("RADIO", "Le central : aucun conducteur disponible.", 4)
            end
            return
        end
        if b.phase == "find_ped" then
            local ped = find_near(V.nearby_peds(me), backup_officer, b.x, b.y, 12, false, b.known)
            if ped ~= nil then
                b.ped = ped
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
                call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
                V.keep_driver(ped, true)
                call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, b.car, -1)
                b.phase, b.t = "seat", 0
            elseif b.t > 6 then
                log("backup: officer not found")
                V.release_backup(nil, true)
                hint("RADIO", "Le central : aucun conducteur disponible.", 4)
            end
            return
        end
        if b.ped == nil or not valid(b.ped) or is_dead(b.ped) then
            V.release_backup(nil, true)
            return
        end
        if b.phase == "seat" then
            if driver_of(b.car) == b.ped then
                V.show_spawned_ped(b.ped)
                V.stage_unit_vehicle(b.car, false)
                call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", b.car, true, true, false)
                lights_on(b.car)
                b.blip = follow_blip(b.car, C.COLOR_WHITE)
                b.ready, b.phase, b.t, b.task_t = true, "drive", 0, 99
                log("backup: police unit visible, officer confirmed at the wheel")
                hint("RADIO", b.unit .. ": 10-4, en route vers votre emplacement.", 5)
            elseif b.t > 2.5 then
                log("backup: officer failed to enter the driver's seat")
                V.release_backup(nil, true)
                hint("RADIO", "Le central : le vehicule de renfort n'a pas pu partir.", 4)
            end
            return
        end
        local d = dist_between(me, b.car)
        if d > C.BACKUP_FAR_M then
            V.release_backup("far away", true)
            return
        end
        local s = M.stop()
        if b.phase == "drive" then
            -- target: the suspect car in a pursuit, else the player
            local target = me
            local chase = s ~= nil and s.stage == "pursuit" and not s.foot
            if chase then
                target = s.vehicle
            end
            local td = dist_between(target, b.car)
            if not chase and td <= C.BACKUP_ARRIVE_M then
                call("VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", b.car, 8.0, 5, false, false)
                call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", b.car, true)
                b.phase, b.t = "scene", 0
                log(string.format("backup: on scene after %.0f m drive", td))
                hint("RADIO", b.unit .. ": sur scene.", 4)
                return
            end
            if b.t > C.BACKUP_GIVE_UP_S then
                V.release_backup("could not reach you", false)
                return
            end
            b.task_t += dt
            if b.task_t >= (if chase then 2 else 5) then
                b.task_t = 0
                local tx, ty, tz = pos(target)
                if tx ~= nil then
                    drive_to(b, tx :: number, ty :: number, tz :: number, chase or d > 150)
                end
            end
            return
        end
        if b.phase == "scene" then
            -- back on the road for a chase; else clear after a while or when the call ends
            if s ~= nil and s.stage == "pursuit" and not s.foot then
                call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", b.car, false)
                b.phase, b.t, b.task_t = "drive", 0, 99
                hint("RADIO", b.unit .. ": rejoindre la poursuite.", 4)
                return
            end
            if b.t > C.BACKUP_STAY_S or (s == nil and b.t > 20 and vehicle_of(me) ~= nil) then
                V.release_backup("done", false)
            end
        end
    end

    -- ---------------------------------------------------------------------
    -- Radio traffic
    -- ---------------------------------------------------------------------
    C.CHATTER = {
        "%s : 10-8, remise en service.",
        "%s : montrez-moi 10-97 a la station-service sur l'autoroute.",
        "%s : execution d'une assiette, en attente.",
        "%s : controle routier, berline blanche, deux occupants.",
        "%s : Code 4, un en garde a vue.",
        "%s : 10-7 pour la pause repas.",
        "%s : ignorance, mauvais vehicule.",
        "Le central : toute unite proche de la marina, signalement d'une fete bruyante.",
        "Le central : soyez a l'affut d'un pick-up rouge, vu pour la derniere fois en direction sud.",
        "%s : 10-15, en route vers le commissariat.",
        "Expedition : %s, copiez votre dernier ?",
        "%s : 10-4, effacement de la scene.",
        "Le central : attention a toutes les unites, le pont est ferme pour reparations.",
        "%s : demande de depanneuse, collision entre deux voitures, aucun blesse.",
    }
    -- the voice clip of each line above: { "u", line number of the unit clips }, { "d", clip id } or { "dcopy" }
    C.CHATTER_CLIP = {
        { "u", 1 }, { "u", 2 }, { "u", 3 }, { "u", 4 }, { "u", 5 }, { "u", 6 }, { "u", 7 },
        { "d", "ch_d1" }, { "d", "ch_d2" }, { "u", 8 }, { "dcopy" }, { "u", 9 }, { "d", "ch_d3" }, { "u", 10 },
    }
    C.CHATTER_MIN_S, C.CHATTER_MAX_S = 70, 160
    V.chatter_t = 90.0
    V.radio_chatter = vise.storage.get("radio_chatter") ~= false

    function V.update_chatter(dt: number)
        if not V.radio_chatter then
            return
        end
        V.chatter_t -= dt
        if V.chatter_t > 0 then
            return
        end
        V.chatter_t = C.CHATTER_MIN_S + rand() * (C.CHATTER_MAX_S - C.CHATTER_MIN_S)
        local s = M.stop()
        if s ~= nil and (s.stage == "pursuit" or s.stage == "stopped") then
            return -- the channel stays clear for the player
        end
        local i = math.floor(rand() * #C.CHATTER) + 1
        local ui = math.floor(rand() * #C.BACKUP_UNITS) + 1
        hint("RADIO", (string.gsub(C.CHATTER[i], "%%s", C.BACKUP_UNITS[ui])), 5)
        -- spoken too (clips made by tools/make_dispatch_voice.py: other units and dispatch)
        local c = C.CHATTER_CLIP[i]
        if c ~= nil and V.say ~= nil then
            local id = if c[1] == "u" then string.format("ch_u%d_%d", ui, c[2])
                elseif c[1] == "dcopy" then string.format("ch_dcopy_%d", ui) else c[2]
            V.say({ id }, true)
        end
    end

    -- the player's codes from the F4 menu
    C.CODES = {
        copy = { text = "Vous : 10-4, copie.", voice = { "j_clear" } },
        code4 = { text = "Vous : Code 4, la scene est securisee. Aucune autre unite n'est necessaire.", voice = { "j_clear" } },
        inservice = { text = "Vous : 10-8, remise en service.", voice = { "j_on_duty" } },
        status = { text = "Vous : le central, montrez-moi le statut ?", voice = nil },
    }
    function V.radio_code(id: string)
        local c = C.CODES[id]
        if c == nil then
            return
        end
        hint("RADIO", c.text, 4)
        if c.voice ~= nil then
            V.say(c.voice)
        end
        if id == "code4" and V.backup ~= nil then
            V.release_backup("code 4", false)
        elseif id == "status" then
            local s = M.stop()
            local what = if s ~= nil then "on a call, " .. string.lower(s.kind.title or "call")
                elseif V.respond ~= nil then "en route to " .. V.respond.place.name
                else "available"
            hint("RADIO", "Expedition : copie, vous montrez " .. what .. ".", 5)
        end
    end
end
