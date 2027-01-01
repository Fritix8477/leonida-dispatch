local T = require("vise_test")

T.test("garage: old OFF livery does not remove a selected police preset", function()
    local C,V = {},{hex=function(s)return s end,unhex=function(s)return s end}
    local parts = { [0x805D8F10]=0x95751F71, [0x8AC08784]=0x9D6D6B4C, [0xFDB508CB]=0x07446F7B }
    require("leonida_dispatch/garage/shop")({C=C,V=V,log=function()end,hint=function()end,valid=function()return true end,
        call=function(name,_,_,slot)
            if name == "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE" then return true,parts[slot] or 0 end
            return true,true
        end})
    V.shop_looks.D879B1C4 = {off={"livery"}}
    local job = V.shop_look_job("car","0xAB8A9425D879B1C4","D879B1C4")
    T.equal(#job.ops,0)
    V.shop_looks.D879B1C4 = {livery="66413F71"}
    job = V.shop_look_job("car","0xAB8A9425D879B1C4","D879B1C4")
    T.equal(#job.ops,2)
    T.equal(job.ops[1][2],0x95751F71)
    T.equal(job.ops[2][2],0x66413F71)
end)

T.test("garage: Montagne exposes the original 22 liveries even when the slot is unreadable", function()
    local C,V = {},{hex=function(s)return s end,unhex=function(s)return s end,
        shop_offer=function() return {name="Montagne"} end,show_aim=function() end}
    require("leonida_dispatch/garage/shop")({C=C,V=V,log=function()end,hint=function()end,valid=function()return true end,
        call=function(name)
            if name == "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE" then return true,0 end
            return true,true
        end})
    local s = { look_key="D879B1C4" }
    T.equal(V.shop_start(s,"car","0xAB8A9425D879B1C4"),true)
    T.equal(#s.shop.liveries,22)
    V.own_liveries.D879B1C4 = {0x12345678} -- put in by the plugin
    local more = { look_key="D879B1C4" }
    V.shop_start(more,"car","0xAB8A9425D879B1C4")
    T.equal(more.shop.liveries[23],0x12345678)
    V.own_liveries.D879B1C4 = nil
    T.equal(#V.shop_paints,16)
    T.truthy(s.shop.liv > 0)
    local found = false
    for _, row in s.shop.rows do if row.id == "livery" then found = true end end
    T.truthy(found)
    V.shop_looks.D879B1C4 = {livery="66413F71"}
    local job = V.shop_look_job("car","0xAB8A9425D879B1C4","D879B1C4")
    T.equal(job.ops[#job.ops][2],0x66413F71)
end)

T.test("garage: the police motorcycle gets its department's parts, and the civilian ones come off", function()
    local C, V = {}, { hex = function(s) return s end, unhex = function(s) return s end }
    local parts = { [0x983BA8FD] = 0x84B22D05, [0xFDB508CB] = 0x11111111 } -- a random bike with panniers
    require("leonida_dispatch/garage/shop")({ C = C, V = V, log = function() end, hint = function() end, valid = function() return true end,
        call = function(name, _, _, slot)
            if name == "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE" then return true, parts[slot] or 0 end
            return true, true
        end })
    local bikes, liveries = require("leonida_dispatch/garage/perso").bikes, {}
    T.equal(#bikes, 7)
    for _, bike in bikes do
        local job, put, off = V.shop_dress_show("bike", "0x9E726DFFC8D22DEC", bike.kit), {}, {}
        for _, op in job.ops do
            if op.slot ~= nil then put[op.slot] = op.item else table.insert(off, op) end
            T.truthy(op.item ~= 0)
        end
        T.equal(off, { { false, 0x84B22D05 } })
        T.equal({ put[0x6BB95519], put[0x6E24E5B7] }, { 0xDF00DD2C, 0x4FD248B1 }) -- siren, radio
        T.truthy(put[0x2964C66A] and put[0xFDB508CB] and put[0xACE68306])
        liveries[put[0x805D8F10]] = true
    end
    local n = 0
    for _ in liveries do n += 1 end
    T.equal(n, 7)
    T.equal({ bikes[1].name, tonumber("24157728", 16), liveries[0x24157728] }, { "Vice City Police", 0x24157728, true })
end)

T.test("garage: the service parts of the Montagne keep the livery and the paint of the chosen recipe", function()
    local C,V = {MODCMP_KEEP={0xD418625E}},{hex=function(s)return s end,unhex=function(s)return s end}
    require("leonida_dispatch/garage/shop")({C=C,V=V,log=function()end,hint=function()end,valid=function()return true end,
        call=function()return true,true end})
    local job = V.shop_dress_service("car","0xAB8A9425D879B1C4")
    local bar = false
    T.truthy(#job.ops > 100)
    for _, op in job.ops do
        T.truthy(op.slot ~= 0x805D8F10 and op.slot ~= 0xD418625E and not C.SHOP_PAINT_LAYERS[op.slot])
        if op.slot == 0x3B15E7E2 then bar = op.item == 0xB7EC0DD7 end
    end
    T.truthy(bar)
end)

-- A car as the game keeps it: changes wait in a queue, an add into a full or locked slot is lost without a word, and the
-- police preset keeps the paint slot locked.
local PAINT = 0xFDB508CB
local function shop_world(preset: boolean, model: string?)
    local perso = require("leonida_dispatch/garage/perso")
    local key = model or "D879B1C4"
    local w: any = { parts = {}, queue = {}, slot_of = {}, hexed = function(n) return string.format("%08X", n) end, said = {}, charged = 0 }
    local C, V
    C, V = { SHOW_INPUT_DELAY_S = 0 }, { pay = 5000, back_hit = function() return vise.input.pad_just_pressed("B") end, hex = function(s) return s end, unhex = function(s) return s end, show_aim = function() end,
        shop_offer = function() return { name = "Voiture" } end, take_show_car = function() w.taken = true end,
        close_showroom = function() end, charge = function(n) w.charged += n return true end }
    w.C, w.V, w.key = C, V, key
    local function call(name, _, _, a)
        if name == "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE" then return true, w.parts[a] or 0 end
        if name == "VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE" then table.insert(w.queue, { true, a }) end
        if name == "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE" then table.insert(w.queue, { false, a }) end
        return true, true
    end
    require("leonida_dispatch/garage/shop")({ C = C, V = V, log = function() end, hint = function() end, driver_of = function() return nil end,
        valid = function() return true end, call = call })
    for _, row in C.SHOP_ROWS do
        for k, options in perso.options do
            local listed = if row.id == "lights" then C.SHOP_LIGHT_SETS else options[row.id]
            for group in string.gmatch(listed or "", "%S+") do
                local last = nil
                for text in string.gmatch(group, "%x+") do last = tonumber(text, 16) end
                w.slot_of[last] = row.slots[1]
            end
        end
    end
    for _, p in V.shop_paints do w.slot_of[tonumber(p.item, 16)] = PAINT end
    for _, list in C.SHOP_LIVERIES do for text in string.gmatch(list, "%x+") do w.slot_of[tonumber(text, 16)] = 0x805D8F10 end end
    for _, text in perso.kits[key] do
        local slot, item = tonumber(string.sub(text, 1, 8), 16), tonumber(string.sub(text, 10), 16)
        w.slot_of[item] = slot
        w.parts[slot] = item
    end
    function w.flush()
        for _, op in w.queue do
            local slot = w.slot_of[op[2]] or op[2] -- an opener has a slot of its own
            if op[1] then
                if w.parts[slot] == nil and not (preset and slot == PAINT) then w.parts[slot] = op[2] end
            elseif w.parts[slot] == op[2] then
                w.parts[slot] = nil
            end
        end
        w.queue = {}
    end
    w.s = { look_key = key, models = { key }, idx = 1, variant = if preset then { key = "P1", preset = 1 } else { key = "CUSTOM", custom = true } }
    T.equal(V.shop_start(w.s, "car", "0x00000000" .. key), true)
    function w.row(id)
        for i, row in w.s.shop.rows do if row.id == id then w.s.shop.at = i return row end end
        return nil
    end
    function w.run(seconds)
        for _ = 1, math.ceil(seconds / 0.05) do
            if w.s.shop == nil then return end
            V.shop_step("me", 0.05, w.s)
            w.flush()
        end
    end
    function w.press(button)
        local seen = false
        for n = 1, 60 do -- a press right at the start of a run may go unseen
            if n % 20 == 1 then T.pad_press(button) end
            seen = vise.input.pad_just_pressed(button)
            if seen then break end
            T.wait(n % 20 == 0 and 120 or 1)
        end
        T.truthy(seen, "press not seen: " .. button)
        V.shop_step("me", 0.05, w.s)
        w.flush()
        T.wait(120)
    end
    return w
end

T.test("garage: a colour stays on the made-to-measure car, is paid once and comes back with the look", function()
    local w = shop_world(false)
    T.truthy(w.row("paint"))
    w.press("DPAD_RIGHT")
    w.press("DPAD_RIGHT") -- quick presses: only the last colour goes on the car
    w.run(2)
    local shop = w.s.shop
    T.equal(string.format("%d %s", shop.paint, shop.paints[shop.paint].name), "3 WHITE")
    local colour = shop.paints[shop.paint].item
    T.truthy(colour ~= 0x07446F7B)
    T.equal(w.parts[PAINT], colour)
    w.press("DPAD_LEFT")
    w.press("DPAD_RIGHT")
    w.press("X") -- at once: it pays by itself when the car has the colour
    w.run(2)
    T.equal(w.taken, true)
    T.equal(w.charged, w.C.SHOP_PAINT_PRICE)
    T.equal(w.V.shop_looks.D879B1C4.paint, w.hexed(colour))
    w.parts[PAINT] = 0x07446F7B
    local job = w.V.shop_look_job("car", "0x00000000D879B1C4", "D879B1C4")
    while not w.V.shop_look_step(job) do w.flush() end
    T.equal(w.parts[PAINT], colour)
end)

T.test("garage: a car built by the game's preset offers no paint, and always keeps a livery", function()
    local w = shop_world(true)
    T.equal(w.row("paint"), nil)
    w.row("livery")
    for _ = 1, 25 do w.press("DPAD_RIGHT") T.truthy(w.s.shop.liv > 0) end
end)

T.test("garage: the siren is never off, the push bar takes its lamps along", function()
    local w = shop_world(false)
    w.row("siren")
    local seen = {}
    for _ = 1, 5 do
        w.press("DPAD_RIGHT")
        w.run(1)
        T.truthy(w.parts[0x6BB95519] ~= nil)
        seen[w.parts[0x6BB95519]] = true
    end
    local n = 0
    for _ in seen do n += 1 end
    T.equal(n, 4)
    w.row("pushlights") w.press("DPAD_RIGHT") w.run(1)
    T.truthy(w.parts[0x635872AA] ~= nil)
    w.row("push")
    while w.s.shop.pick.push > 0 do w.press("DPAD_RIGHT") end
    w.run(1)
    T.equal({ w.parts[0x7057084C] == nil, w.parts[0x635872AA] == nil }, { true, true })
end)

T.test("garage: one build per model with a part list, the look driven last is kept", function()
    local C, V = { RANKS = { { name = "Recrue", xp = 0 } } }, { police_models = {}, hex = function(s) return s end, unhex = function(s) return s end }
    local M = { C = C, V = V, log = function() end, hint = function() end, valid = function() return true end, call = function() return true, 0 end }
    require("leonida_dispatch/garage/showroom")(M)
    local kits, one, others = require("leonida_dispatch/garage/perso").kits, 0, 0
    for model, offer in C.SHOP_PRESETS do
        if kits[string.sub(model, -8)] ~= nil then
            one += 1
            T.equal({ #offer.variants, offer.variants[1].key }, { 1, "CUSTOM" })
        else
            others += 1
            T.truthy(#offer.variants > 0 and offer.variants[1].custom == nil)
        end
        T.truthy(#offer.presets == 0 or offer.preset == offer.presets[1]) -- the backup units still use the preset
    end
    T.equal({ one, others }, { 8, 10 })
    local store = require("leonida_dispatch/technique/store")
    store.set("garage_livery_schema", 2)
    store.remove("garage_one_build")
    store.set("garage_issued_variants", { ["0x006FB8715D528CAE"] = "CUSTOM", ["0xAB8A9425D879B1C4"] = "P38332F67" })
    store.set("shop_looks", { ["5D528CAE"] = { livery = "888559CA" }, ["5D528CAE:CUSTOM"] = { livery = "2345C806" }, D879B1C4 = { livery = "66413F71" } })
    require("leonida_dispatch/garage/shop")(M)
    T.equal(V.shop_looks["5D528CAE"].livery, "2345C806")
    T.equal(V.shop_looks.D879B1C4.livery, "66413F71")
    T.equal(V.issued_look_key("0x006FB8715D528CAE"), "5D528CAE")
    -- driven last: "Police 1", never changed. The parts paid on the made-to-measure car stay in use
    store.remove("garage_one_build")
    store.set("garage_issued_variants", { ["0x006FB8715D528CAE"] = "P38332F67" })
    store.set("shop_looks", { ["5D528CAE:CUSTOM"] = { livery = "2345C806" } })
    require("leonida_dispatch/garage/shop")(M)
    T.equal(V.shop_looks["5D528CAE"].livery, "2345C806")
end)

T.test("garage: bar style, lamps and liveries change, B puts everything back, a paid choice comes back", function()
    local w = shop_world(false)
    local before = table.clone(w.parts)
    w.row("bar") w.press("DPAD_RIGHT")
    w.row("lights") w.press("DPAD_RIGHT")
    w.row("grille") w.press("DPAD_RIGHT")
    w.row("livery") w.press("DPAD_RIGHT")
    w.run(2)
    T.equal(w.parts[0x3B15E7E2], 0x60199928)
    T.equal(w.parts[0x2964C66A], 0x5603AC09)
    T.equal(w.parts[0xC8027E7E], 0xA8B17BE4)
    T.equal(w.parts[0x16C01131], 0x16C01131)
    T.truthy(w.parts[0x805D8F10] ~= before[0x805D8F10])
    w.press("B")
    T.equal(w.s.phase, "look")
    while not w.V.shop_look_step(w.s.look_job) do w.flush() end
    for slot, item in before do T.equal(w.parts[slot], item) end
    T.equal(w.parts[0xC8027E7E], nil)

    w.V.shop_start(w.s, "car", "0x00000000D879B1C4")
    w.row("bar") w.press("DPAD_LEFT") w.press("DPAD_LEFT") -- style 2 -> style 1 -> none: the side lights go with it
    w.run(2)
    T.equal(w.parts[0x3B15E7E2], nil)
    T.equal(w.parts[0x3DAFD9EE], nil)
    w.press("DPAD_RIGHT")
    w.run(2)
    w.press("X")
    w.run(1)
    T.equal(w.V.shop_looks.D879B1C4.picks.bar, "5D95D924")
    -- the next car of this model: fresh from the kit
    w.V.reset_shop_state("car")
    w.parts = table.clone(before)
    local job = w.V.shop_look_job("car", "0x00000000D879B1C4", "D879B1C4")
    while not w.V.shop_look_step(job) do w.flush() end
    T.equal(w.parts[0x3B15E7E2], 0x5D95D924)
    T.equal(w.parts[0x3DAFD9EE], nil)
end)

T.test("garage: full police look puts every lamp on, one row after the other", function()
    local w = shop_world(false, "9626C217")
    w.row("bar") w.press("DPAD_LEFT") -- style 1 -> none
    w.run(2)
    w.row("full") w.press("A")
    local most = 0
    for _ = 1, 100 do
        w.V.shop_step("me", 0.05, w.s)
        most = math.max(most, #w.queue)
        w.flush()
    end
    T.truthy(most <= 6)
    for _, slot in { 0x3B15E7E2, 0x3DAFD9EE, 0xC8027E7E, 0x1B69FD33, 0x42A54BA9, 0xAACA74E4, 0x89FF4ACF, 0x7057084C } do T.truthy(w.parts[slot] ~= nil) end
end)

T.test("garage: tant qu'il est ouvert, le telephone du jeu reste range", function()
    local off, C, V = 0, { RANKS = { { name = "Recrue", xp = 0 } } }, { police_models = {}, hex = function(s) return s end, unhex = function(s) return s end }
    local M = { C = C, V = V, log = function() end, hint = function() end, valid = function() return true end, is_dead = function() return false end,
        vehicle_of = function() return nil end, dist_between = function() return 0 end, is_cop_quiet = function() return false end,
        pos = function() return 0, 0, 0 end, on_duty = function() return true end, hex = function(h) return h end,
        call = function(name, _, _, h)
            if name == "PAD::DISABLE_CONTROL_ACTION" and h == 0x4CF871D0 then off += 1 end -- INPUT_PHONE
            return true, 0
        end }
    require("leonida_dispatch/technique/native")(M)
    require("leonida_dispatch/garage/showroom")(M)
    V.update_showroom("me", 0.05)
    T.equal(off, 0, "garage ferme : le telephone marche")
    V.show = { phase = "catalogue", t = 0, usual = 0, usual_n = 0, lag_ready = 0, lag_build = 0, build_n = 0 }
    for _ = 1, 3 do V.update_showroom("me", 0.05) end
    T.equal(off, 3, "a chaque image")
end)
