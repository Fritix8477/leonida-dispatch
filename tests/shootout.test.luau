local T = require("vise_test")
local install = require("leonida_dispatch/missions/shootout")

local function fixture()
    local V, tasks, messages, dead = {}, {}, {}, {}
    local hidden, removed = {}, {}
    local positions = { player = { 95, 0, 0 }, suspect = { 0, 0, 0 } }
    local function pos(ped) return table.unpack(positions[ped] or { 0, 0, 0 }) end
    local function distance(a, p)
        local x, y = pos(a)
        return math.sqrt((x - p.x)^2 + (y - p.y)^2)
    end
    V.foot_street_z = function() return 0 end
    V.foot_ground_z = function() return 0 end
    V.roof_z = function() return nil end
    V.spawn_in_view = function() return false end
    V.native_give = function() return true end
    V.native_arm = function() end
    V.show_spawned_ped = function() end
    V.keep_driver = function() end
    V.delete_entity = function() end
    V.ped_on_spawn_level = function()return true end
    V.ai = function(_, name, _, ped, target)
        table.insert(tasks, { name, ped, target }); return true
    end
    local marked, xp = 0, 0
    install({ V = V, log = function() end, hint = function(_, body) table.insert(messages, body) end,
        call = function(name)
            if name == "PED::GET_PED_RELATIONSHIP_GROUP_HASH" then return true, 12 end
            if name == "PED::ADD_RELATIONSHIP_GROUP" then return true, true end
            if name == "STREAMING::REQUEST_MODEL" then return true end
            if name == "ENTITY::IS_ENTITY_VISIBLE" then return true, not hidden.suspect end
            if name == "ENTITY::GET_ENTITY_ALPHA" then return true, if hidden.suspect then 0 else 255 end
            return true, false
        end,
        pos = pos, valid = function(ped) return ped ~= nil end, is_dead = function(ped) return dead[ped] == true end,
        rand = function() return 0 end, pick = function(list) return list[1] end,
        dist_between = function(a,b) local x,y = pos(b); return distance(a,{x=x,y=y}) end,
        place_dist = distance, vehicle_of = function() return nil end,
        mark_search = function() marked += 1; return marked end, remove_blip = function() end,
        mark_enemy = function() return 17 end,
        remove_enemy = function(id) table.insert(removed,id) end,
        add_xp = function(amount) xp += amount end, next_call = function() end })
    return V, tasks, dead, positions, function() return marked, xp end, hidden, removed
end

T.test("shootout: preparation starts at a safe distance before the player arrives", function()
    local V = fixture()
    T.equal(V.begin_shootout("player", { id = "test", shootout = {2,0} }, {x=0,y=0,z=0}), true)
    V.update_shootout("player", 0.1)
    T.equal(V.shootout.phase, "prepare")
    T.equal(V.shootout.pending ~= nil, true)
    local p = V.shootout.pending
    T.equal((p.x - 95)^2 + p.y^2 > 22^2, true)
end)

T.test("shootout: le mode petit PC limite la scene a quatre suspects", function()
    local count = {}
    for _, light in { false, true } do
        local V = fixture()
        V.light_mode = light
        V.begin_shootout("player", { id = "test", shootout = { 4, 3 } }, { x = 0, y = 0, z = 0 })
        table.insert(count, V.shootout.goal - V.shootout.allies)
    end
    T.truthy(count[1] > 4, "scene normale inchangee")
    T.equal(count[2], 4)
end)

T.test("shootout: a confirmed hostile is marked and its blip disappears when neutralized",function()
    local V,_,dead,positions,_,_,removed=fixture()
    positions.player={55,0,0}
    V.shootout={phase="prepare",elapsed=0,prep_time=0,prep_done=false,goal=1,left=0,hostiles_spawned=0,allies_spawned=0,team_two=0,allies=0,
        kind={id="test"},place={x=0,y=0,z=0},actors={},spots={},reserve=0,
        pending={phase="arm",ped="suspect",armed=true,weapon="pistol",x=0,y=0,z=0,timer=0}}
    V.update_shootout("player",0.1)
    T.equal(V.shootout.actors[1].blip,17)
    dead.suspect=true
    V.update_shootout("player",0.7)
    T.equal(removed[1],17)
end)

T.test("shootout: VISE donne lui-meme le suspect cree, meme s'il n'est pas retrouve autour du point", function()
    local V, _, _, positions = fixture()
    positions.player = { 55, 0, 0 }
    V.nearby_peds = function() return {} end
    V.place_spawned_ped = function() return true end
    local answer: any = { nil, false }
    V.created_ped = function(req) T.equal(req, 5); return answer[1], answer[2] end
    V.shootout = { phase = "prepare", elapsed = 0, prep_time = 0, prep_done = false, goal = 1, left = 0, attempt = 1, hostiles_spawned = 0,
        allies_spawned = 0, team_two = 0, allies = 0, kind = { id = "test" }, place = { x = 0, y = 0, z = 0 }, actors = {}, spots = {}, reserve = 0,
        pending = { phase = "find", req = 5, known = {}, model = "0x1", x = 0, y = 0, z = 0, timer = 0, poll = 0 } }
    local pending = V.shootout.pending
    V.update_shootout("player", 0.2)
    T.equal(pending.phase, "find")
    answer = { "suspect", true }
    V.update_shootout("player", 0.2)
    T.equal({ pending.phase, pending.ped, pending.req == nil }, { "arm", "suspect", true })
end)

T.test("shootout: an invisible unrecoverable actor is removed instead of blocking the objective", function()
    local V, _, _, positions, result, hidden, removed = fixture()
    hidden.suspect = true
    positions.player = {0,0,0}
    V.shootout = { phase="fight", elapsed=0, check=0, prep_done=true, place={x=0,y=0,z=0},
        actors={{ped="suspect",team=1,released=true,focus_player=true,weapon="pistol",blip=17}},
        kind={id="test"}, reserve=0, spots={}, swat=false, search_point={x=0,y=0,z=0}, first_search_point={x=0,y=0,z=0} }
    for _=1,20 do V.update_shootout("player",0.6) end
    T.equal(V.shootout.phase,"search")
    T.equal(V.shootout.left,0)
    local marked = result()
    T.equal(marked,1) -- evidence objective
    T.equal(removed[1],17) -- unreachable hostile no longer marked
end)

T.test("shootout: armed criminal attacks a classic patrol on approach", function()
    local V, tasks, _, positions = fixture()
    positions.player = {55,0,0}
    V.shootout = { phase="ready", elapsed=0, prep_done=true, place={x=0,y=0,z=0},
        actors={{ped="suspect",team=1,focus_player=true,weapon="pistol"}}, kind={}, team_two=0, reserve=0, spots={} }
    V.update_shootout("player",0.1)
    T.equal(V.shootout.phase,"fight")
    T.equal(tasks[1][1], "TASK::TASK_COMBAT_PED")
    T.equal(tasks[1][3], "player")
end)

T.test("shootout: le coequipier riposte lui aussi, sauf s'il attend sur ordre", function()
    for _, waiting in { false, true } do
        local V, _, _, positions = fixture()
        positions.player = { 55, 0, 0 }
        local order = nil
        V.native_give = function(ped, id, o) order = { ped, id, o.target, o.fight } return true end
        V.partner = { ped = "cop", joined = true, waiting = waiting }
        V.shootout = { phase = "ready", elapsed = 0, prep_done = true, place = { x = 0, y = 0, z = 0 },
            actors = { { ped = "suspect", team = 1, focus_player = true, weapon = "pistol" } }, kind = {}, team_two = 0, reserve = 0, spots = {} }
        V.update_shootout("player", 0.1)
        T.equal(order, if waiting then nil else { "cop", "pistol", "suspect", true })
    end
end)

T.test("shootout: both patrol types must collect evidence before the call completes", function()
    for _, swat in {false,true} do
        local V, _, dead, positions, result = fixture()
        local secured = 0
        V.note = function(event) if event == "secured" then secured += 1 end end
        dead.suspect = true
        positions.player = {0,0,0}
        V.shootout = { phase="fight", elapsed=0, check=0, prep_done=true, place={x=0,y=0,z=0},
            actors={{ped="suspect",team=1,released=true}}, kind={}, reserve=0, spots={}, swat=swat,
            search_point={x=0,y=0,z=0}, first_search_point={x=0,y=0,z=0} }
        V.update_shootout("player",0.1)
        T.equal(V.shootout.phase,"search")
        local count, earned = result()
        T.equal(count,1)
        T.equal(earned,0)
        T.equal(V.check_shootout_scene("player"),true)
        T.equal(V.shootout,nil)
        local _, xp = result()
        T.equal(xp,if swat then 130 else 80)
        T.equal(secured,1)
    end
end)

local function long_fight()
    local V, tasks, dead, positions, result = fixture()
    positions.player = {30,0,0}
    V.shootout = { phase="fight", elapsed=0, check=0, prep_done=true, place={x=0,y=0,z=0},
        actors={{ped="suspect",team=1,released=true,focus_player=true,weapon="pistol"}},
        kind={id="test"}, reserve=0, spots={}, swat=false, search_point={x=0,y=0,z=0}, first_search_point={x=0,y=0,z=0} }
    return V, positions, dead, tasks, result
end

T.test("shootout: a fight that lasts is never cut off while the player is there", function()
    local V = long_fight()
    for _ = 1, 1200 do -- ten minutes
        V.update_shootout("player", 0.5)
    end
    T.truthy(V.shootout ~= nil)
    T.equal(V.shootout.phase, "fight")
end)

T.test("shootout: leaving the area for good hands the call over, coming back in time does not", function()
    local V, positions = long_fight()
    positions.player = {300,0,0}
    for _ = 1, 60 do V.update_shootout("player", 0.5) end -- 30 s away
    T.truthy(V.shootout ~= nil)
    positions.player = {60,0,0}
    V.update_shootout("player", 0.5)
    positions.player = {300,0,0}
    for _ = 1, 60 do V.update_shootout("player", 0.5) end
    T.truthy(V.shootout ~= nil)
    for _ = 1, 30 do V.update_shootout("player", 0.5) end
    T.equal(V.shootout, nil)
end)

T.test("shootout: aucun suspect sous un toit, meme si le batiment se charge apres le choix", function()
    local V = fixture()
    local wall = 20
    V.foot_ground_z = function(x, y)
        if x * x + y * y < wall * wall then return nil, true end
        return 0
    end
    T.equal(V.begin_shootout("player", { id = "test", shootout = { 3, 0 } }, { x = 0, y = 0, z = 0 }), true)
    T.truthy(#V.shootout.spots >= 10)
    for _, spot in V.shootout.spots do
        T.truthy(spot.x ^ 2 + spot.y ^ 2 >= wall * wall)
    end
    wall = 500
    local before = #V.shootout.spots
    V.update_shootout("player", 0.1)
    T.equal({ V.shootout.pending == nil, #V.shootout.spots }, { true, before - 1 })
end)

T.test("suspect: un sol couvert par un toit est refuse, un sol degage est garde", function()
    local V: any, C: any = {}, {}
    require("leonida_dispatch/suspects/suspect")(setmetatable({ C = C, V = V }, { __index = function() return function() end end }))
    local roof: number? = nil
    V.ground_z = function(_, _, zref) return if zref > 100 then roof or 3 else 3 end
    T.equal({ V.foot_ground_z(0, 0, 3) }, { 3 })
    roof = 4.5 -- une marche, un trottoir, une voiture basse
    T.equal({ V.foot_ground_z(0, 0, 3) }, { 3 })
    roof = 9
    T.equal(select(2, V.foot_ground_z(0, 0, 3)), true)
    T.equal(V.foot_ground_z(0, 0, 3) == nil, true)
end)

T.test("suspect: un toit bas et plat convient a un tireur, pas un arbre ni une tour", function()
    local V: any = {}
    require("leonida_dispatch/suspects/suspect")(setmetatable({ C = {}, V = V }, { __index = function() return function() end end }))
    local height, slope = 6, 0
    V.ground_z = function(x) return height + x * slope end
    T.equal(V.roof_z(0, 0, 0), 6)
    slope = 1
    T.equal(V.roof_z(0, 0, 0), nil)
    slope, height = 0, 40
    T.equal(V.roof_z(0, 0, 0), nil)
    height = 0
    T.equal(V.roof_z(0, 0, 0), nil)
end)

T.test("shootout: un tireur se place au bord du toit, face au policier, et la preuve reste dans la rue", function()
    local V, _, _, positions = fixture()
    -- un batiment carre de 24 m, haut de 6 m
    local function inside(x, y) return math.max(math.abs(x), math.abs(y)) <= 12 end
    V.foot_ground_z = function(x, y) if inside(x, y) then return nil, true end return 0 end
    V.roof_z = function(x, y) return if math.max(math.abs(x), math.abs(y)) <= 11.2 then 6 else nil end
    positions.player = { 50, 0, 0 }
    V.begin_shootout("player", { id = "test", shootout = { 4, 0 } }, { x = 0, y = 0, z = 0 })
    local s = V.shootout
    s.allies, s.roofs = 0, 1
    local roof = nil
    for i = 1, 3 do
        s.spot_poll = 0
        V.update_shootout("player", 0.1)
        local p = s.pending
        T.truthy(p ~= nil)
        if p.roof then roof = p end
        if i == 1 then T.equal(p.roof, nil, "le premier suspect est dans la rue") end
        p.phase, p.ped, p.armed, p.weapon = "arm", "g" .. i, true, "pistol"
        positions[p.ped] = { p.x, p.y, p.z }
        V.update_shootout("player", 0.1)
        T.truthy(s.search_point.z < 3, "preuve au niveau de la rue")
    end
    T.truthy(roof ~= nil)
    T.truthy(roof.x > 8 and roof.x <= 11.2 and roof.z > 6, "au bord, du cote du policier")
    T.equal(s.roofs, 0, "un seul tireur en hauteur")
end)

T.test("shootout: le dernier tireur du toit hors de vue s'enfuit, il ne bloque pas la mission", function()
    for _, street_gunman in { true, false } do
        local V, _, _, positions, _, _, removed = fixture()
        positions.player, positions.suspect, positions.other = { 30, 0, 0 }, { 0, 0, 6.8 }, { 5, 0, 0 }
        local actors = { { ped = "suspect", team = 1, released = true, roof = true, z = 6.8, focus_player = true, weapon = "pistol", blip = 17 } }
        if street_gunman then
            table.insert(actors, { ped = "other", team = 1, released = true, z = 0, focus_player = true, weapon = "pistol" })
        end
        V.shootout = { phase = "fight", elapsed = 0, check = 0, prep_done = true, place = { x = 0, y = 0, z = 0 }, street = 0,
            actors = actors, kind = { id = "test" }, reserve = 0, spots = {}, swat = false,
            search_point = { x = 0, y = 0, z = 0 }, first_search_point = { x = 0, y = 0, z = 0 } }
        for _ = 1, 40 do V.update_shootout("player", 0.6) end
        T.equal(V.shootout.phase, "fight", "24 s : il est encore la")
        for _ = 1, 20 do V.update_shootout("player", 0.6) end
        T.equal(V.shootout.phase, if street_gunman then "fight" else "search")
        T.equal(#removed, if street_gunman then 0 else 1)
    end
end)
