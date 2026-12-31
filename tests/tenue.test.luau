-- Changement de tenue : la demande part au plugin rapide, sa reponse suffit, et l'ancien plugin prend le relais sinon.
local T = require("vise_test")

local FINISHED = "leonida.uniform.finished"

local function fixture(): any
    local V: any, C: any = {}, { HEAD_WAIT_S = 1.2 }
    require("leonida_dispatch/technique/native")({ C = C, V = V, log = vise.log, hint = function() end,
        call = function() return false end, valid = function() return true end, pos = function() return 0, 0, 0 end,
        dist_between = function() return 0 end, is_cop_quiet = function() return false end,
        hex = function(h: string): string return h end, on_duty = function() return true end })
    return V, C
end

T.test("tenue: la reponse du plugin rapide libere l'habillage aussitot", function()
    local V = fixture()
    T.truthy(V.uniform_ready(0.1), "rien en attente")
    local before = vise.storage.get("native_cmd")
    V.native_uniform(11, 12, 13, "14:9925C067")
    local cmd = vise.storage.get("uniform_cmd")
    T.equal(cmd.seq, V.native_seq)
    T.equal({ cmd.own, cmd.dst, cmd.src, cmd.pieces }, { 11, 12, 13, "14:9925C067" })
    T.equal(vise.storage.get("native_cmd"), before, "l'ancien plugin n'est pas sollicite")
    T.equal(V.uniform_ready(0.1), false)
    vise.events.emit(FINISHED, { seq = cmd.seq - 1, ok = true })
    T.equal(V.uniform_ready(0.1), false, "reponse d'une ancienne demande")
    vise.events.emit(FINISHED, { seq = cmd.seq, ok = true })
    T.truthy(V.uniform_ready(0.1))
end)

T.test("tenue: sans reponse, l'ancien plugin recoit la meme demande une seule fois", function()
    local V, C = fixture()
    V.native_uniform(21, 22, 23)
    local first = V.native_seq
    T.truthy(C.UNIFORM_ANSWER_S >= 2, "la lecture a cote du jeu prend 0,2 s ici, plus sur un petit PC")
    for _ = 1, 9 do
        T.equal(V.uniform_ready(C.UNIFORM_ANSWER_S / 10), false)
    end
    T.equal(V.native_seq, first)
    T.equal(V.uniform_ready(C.UNIFORM_ANSWER_S / 9), false)
    local cmd = vise.storage.get("native_cmd")
    T.equal({ cmd.op, cmd.own, cmd.dst, cmd.src, cmd.seq }, { "uniform", 21, 22, 23, first + 1 })
    vise.events.emit(FINISHED, { seq = first, ok = true })
    T.equal(V.uniform_ready(1.0), false, "une reponse tardive ne coupe pas l'attente de l'ancien plugin")
    T.equal(V.native_seq, first + 1)
    T.truthy(V.uniform_ready(0.3))
end)

T.test("tenue: un refus du plugin rapide passe tout de suite a l'ancien", function()
    local V = fixture()
    V.native_uniform(31, 32, 33)
    vise.events.emit(FINISHED, { seq = V.native_seq, ok = false })
    T.equal(V.uniform_ready(0.05), false)
    T.equal(vise.storage.get("native_cmd").own, 31)
end)

T.test("tenue: Lucia ne recoit pas la copie de Jason, et chacun retrouve ses vetements", function()
    local V: any, C: any, duty, on = { nearby_peds = function() return {} end }, {}, true, {}
    require("leonida_dispatch/carriere/uniform")({ C = C, V = V, log = function() end, hint = function() end,
        vehicle_of = function() end, is_dead = function() return false end, valid = function() return true end,
        call = function() return false end, on_duty = function() return duty end })
    V.outfit_put_on = function(coll) table.insert(on, coll); return true end
    V.outfit_release = function() end
    V.outfit_copy = function(ped) return if ped == "lucia" then 21 else 11 end
    V.uniform_owner("jason", nil) -- le jeu n'a pas encore repondu
    V.uniform_owner("jason", "jason")
    V.own_coll, V.cop_coll, V.uniform_worn = 11, 12, true
    V.uniform_owner("lucia", "lucia")
    T.equal({ V.own_coll == nil, V.cop_coll == nil, V.uniform_worn, V.uniform_retry }, { true, true, false, 1 })
    V.wear_uniform("lucia")
    T.equal({ #on, V.own_coll }, { 0, 21 }, "sa propre copie, rien de Jason")
    V.cop_coll = 22
    duty = false -- fin de service, puis retour a Jason encore en uniforme
    V.uniform_owner("jason", "jason")
    T.equal({ on[1], V.cop_coll }, { 11, 12 })
    V.uniform_owner("lucia", "lucia")
    T.equal(V.cop_coll, 22)
end)

T.test("tenue: le gilet refait l'uniforme depuis un policier, jamais depuis une copie du joueur", function()
    local C: any, V: any = {}, { nearby_peds = function() return { "cop" } end }
    local copied, on, filled = {}, {}, 0
    require("leonida_dispatch/carriere/uniform")({ C = C, V = V, log = function() end, hint = function() end,
        vehicle_of = function() end, is_dead = function() return false end, valid = function() return true end,
        call = function(name)
            if name == "ENTITY::GET_ENTITY_MODEL" then return true, C.UNIFORMS[V.uniform_pick].m end
            return false
        end, on_duty = function() return true end })
    V.outfit_copy = function(ped) table.insert(copied, ped); return 30 + #copied end
    V.outfit_put_on = function(coll) table.insert(on, coll); return true end
    V.outfit_release = function() end
    V.give_armour = function() filled += 1 end
    V.own_coll, V.cop_coll, V.uniform_worn, V.vest_item, V.vest_want = 11, 12, true, 0x63EEBFA8, true
    V.update_uniform("me", 0.1)
    T.equal({ V.vest_want, #copied, #on }, { false, 0, 0 }, "la tenue portee n'est pas recopiee")
    T.equal(V.fetch.ped, "cop", "le policier modele est repris")

    -- ses propres vetements : la copie du joueur suffit, et un second gilet ne lui met pas l'uniforme
    V.fetch, V.uniform_worn, V.cop_coll, V.vest_want = nil, false, nil, true
    V.update_uniform("me", 0.1)
    T.equal({ copied[1], #on, V.fetch == nil }, { "me", 1, true })
    V.uniform_worn, V.vest_want = true, true
    V.update_uniform("me", 0.1)
    T.equal({ #on, V.fetch == nil }, { 1, true })

    -- uniforme pas confirme par un plugin : la copie du joueur n'est pas remise, il garde ce qu'il porte
    V.uniform_ready = function() return true end
    for _, sure in { false, true } do
        table.clear(on)
        V.dress, V.fetch, V.cop_coll, V.vest_fill, V.uniform_sure, V.head_job = nil, nil, 40, true, sure, { t = 0 }
        V.update_uniform("me", 0.1)
        T.equal(on, if sure then { 40 } else {})
    end
end)

T.test("tenue: seule la reponse positive du plugin confirme l'uniforme", function()
    local V = fixture()
    for _, ok in { false, true } do
        V.native_uniform(11, 12, 13)
        vise.events.emit(FINISHED, { seq = V.native_seq, ok = ok })
        T.equal(V.uniform_sure, ok)
    end
end)

local function dressed(health: { hp: number }, around: any): any
    local C: any, V: any = {}, { nearby_peds = function() return { "npc" } end }
    require("leonida_dispatch/carriere/uniform")({ C = C, V = V, log = function() end, hint = function() end,
        vehicle_of = function() end, valid = function() return true end, dist_between = function() return around.d end,
        is_dead = function(h) return h == "me" and health.hp <= 0 end,
        call = function(name)
            if name == "ENTITY::GET_ENTITY_HEALTH" then return true, health.hp end
            if name == "PED::IS_PED_PERFORMING_MELEE_ACTION" then return true, around.melee end
            return false
        end, on_duty = function() return true end })
    V.outfit_copy = function() return 30 end
    V.outfit_release = function() end
    V.own_coll, V.uniform_worn = 11, true
    V.asked = 0
    V.take_queued = function() if V.look_want then V.asked += 1; V.look_want = false end return false end
    function V.run(s) for _ = 1, s * 10 do V.update_uniform("me", 0.1) end end
    return V
end

T.test("tenue: apres des coups, l'uniforme est remis une fois, quand la bagarre est finie", function()
    local health, around = { hp = 180 }, { d = 1, melee = true }
    local V = dressed(health, around)
    V.run(1)
    for _ = 1, 3 do health.hp -= 10; V.run(2) end
    T.equal(V.asked, 0, "pas pendant les coups")
    V.run(3)
    T.equal(V.asked, 1)
    V.run(20)
    T.equal(V.asked, 1, "une seule fois")

    around.melee = false -- blesse sans bagarre, puis par quelqu'un de trop loin
    health.hp -= 10
    V.run(20)
    around.melee, around.d = true, 30
    health.hp -= 10
    V.run(20)
    T.equal(V.asked, 1)

    health.hp = 0 -- mort, puis reveil : le jeu a remis la tenue de l'histoire
    V.run(5)
    health.hp = 180
    V.run(4)
    T.equal(V.asked, 2)
end)

T.test("tenue: l'essai de l'option officier ne coupe plus l'uniforme, et une ancienne coupure est reparee une fois", function()
    local store = require("leonida_dispatch/technique/store")
    local function enabled(morph, on, fixed)
        for key, value in { morph_on_duty = morph, uniform_on_duty = on, fix_uniform_morph = fixed } do
            if value == "absent" then store.remove(key) else store.set(key, value) end
        end
        return dressed({ hp = 100 }, { d = 1 }).uniform_enabled
    end
    T.equal(enabled(false, false, "absent"), true, "la sauvegarde de Fritix")
    T.equal(enabled(false, false, true), false, "coupe ensuite par le joueur : respecte")
    T.equal(enabled("absent", false, "absent"), false, "coupe par le joueur, option officier jamais touchee")
    for _, key in { "morph_on_duty", "uniform_on_duty", "fix_uniform_morph" } do store.remove(key) end
end)

T.test("tenue: gauche et droite choisissent seulement, valider met la tenue, revenir oublie le choix", function()
    local C: any, V: any = {}, { nearby_peds = function() return {} end }
    require("leonida_dispatch/carriere/uniform")({ C = C, V = V, log = function() end, hint = function() end,
        vehicle_of = function() end, is_dead = function() return false end, valid = function() return true end,
        call = function() return false end, on_duty = function() return true end })
    V.take_queued = function() return false end
    local worn, at = V.uniform_pick, V.piece_label("full")
    V.shop_pick = { row = C.SHOP[1], dir = 1 }
    V.update_uniform("me", 0.1)
    V.shop_pick = { row = C.SHOP[2], dir = -1 } -- sans coiffe
    V.update_uniform("me", 0.1)
    T.truthy(V.piece_label("full") ~= at)
    T.equal({ V.piece_label("hat"), V.uniform_pick, next(V.pieces) == nil, V.look_want }, { "Aucun", worn, true, false }, "rien n'est mis")
    V.draft = nil -- retour
    T.equal({ V.piece_label("full"), V.piece_label("hat") }, { at, "Standard" })
    V.shop_pick = { row = C.SHOP[1], dir = 1 }
    V.update_uniform("me", 0.1)
    local chosen = V.piece_label("full")
    V.shop_pick = {}
    V.update_uniform("me", 0.1)
    T.equal({ V.piece_label("full"), V.uniform_pick ~= worn, V.look_want, V.draft == nil }, { chosen, true, true, true })
    -- la tenue NOOSE garde son propre choix
    local police = V.uniform_pick
    V.duty_mode = "swat"
    local heavy = V.swat_uniform_pick
    V.change_piece("me", V.uniform_rows()[1], 1)
    T.equal(V.swat_uniform_pick, heavy)
    V.equip_pieces()
    T.equal({ V.swat_uniform_pick ~= heavy, V.uniform_pick }, { true, police })
end)
