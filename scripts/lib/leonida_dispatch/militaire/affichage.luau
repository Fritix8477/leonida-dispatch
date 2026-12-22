-- Leonida Dispatch, service militaire : ce qui se dessine par-dessus le vol.
--   cadres sur les cibles (losange qui se ferme pendant l'accrochage), point d'impact des bombes, missiles, objectif ;
--   vitesse, altitude, coque et armes en bas ; les trois reponses radio.
-- compute() tourne avec la logique et range des positions a l'ecran ; draw() ne fait que dessiner.
return function(M: any)
    local C: any, V: any, call, pos = M.C, M.V, M.call, M.pos
    local A, W, X, D = M.A, M.W, M.X, M.D
    local F: any = { marks = {}, gauges = nil, flash = 0 }
    local sx_out, sy_out = buffer.create(16), buffer.create(16)

    local OLIVE, AMBER, RED, WHITE, DARK = { 158, 196, 92, 1 }, { 255, 178, 56, 1 }, { 236, 58, 48, 1 }, { 246, 250, 240, 1 }, { 14, 18, 10, 0.80 }
    F.colors = { olive = OLIVE, amber = AMBER, red = RED }

    local function project(x: number, y: number, z: number): (number?, number)
        local ok, on = pcall(vise.native.call, "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, sx_out, sy_out)
        if ok and on == true then
            local sx, sy = buffer.readf32(sx_out, 0), buffer.readf32(sy_out, 0)
            if sx > 0.01 and sx < 0.99 and sy > 0.01 and sy < 0.99 then return sx, sy end
        end
        return nil, 0
    end

    local FIRST: { [string]: number } = { threat = 1, impact = 2, foe = 3, point = 4, friend = 5, goal = 6 }
    function F.compute(me: string, plane: string?, dt: number)
        F.flash = math.max(0, F.flash - dt * 2.5)
        local marks = {}
        local px, py, pz = pos(plane or me)
        if px == nil then
            F.marks, F.gauges = marks, nil
            return
        end
        local ok_c, _, _, yaw = call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2) -- radians
        local function add(kind: string, x: number, y: number, z: number, extra: any?)
            local m = extra or {}
            m.kind = kind
            m.d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2 + (z - pz) ^ 2)
            local sx, sy = project(x, y, z)
            if sx == nil then
                if not m.edge_ok or not ok_c or type(yaw) ~= "number" then return end
                m.x, m.y = V.edge_point(yaw, x - px, y - py)
                m.edge = true
            else
                m.x, m.y = sx, sy
            end
            m.dist = V.fmt_dist(m.d)
            table.insert(marks, m)
        end
        local cur = X.cur
        local lock = W.lock
        local shown = 0
        for _, e in A.list do
            if not e.dead and shown < 6 and (e.hostile or (cur ~= nil and cur.goal ~= nil and cur.goal.e == e) or e.owner == "wing") then
                local x, y, z = pos(e.h)
                if x ~= nil then
                    shown += 1
                    add(if e.hostile then "foe" elseif e.owner == "wing" then "wing" else "friend", x, y, z, {
                        edge_ok = e.owner ~= "wing", lock = if lock ~= nil and lock.t == e then (if lock.on then 2 else 1) else 0,
                    })
                end
            end
        end
        if cur ~= nil then
            for _, p in cur.markers or {} do
                if not p.done then
                    add("point", p.x, p.y, p.z, { lock = if lock ~= nil and lock.t == p then (if lock.on then 2 else 1) else 0, edge_ok = false })
                end
            end
            local g = cur.goal
            if g ~= nil and g.e == nil then add("goal", g.x, g.y, g.z + 12, { edge_ok = true }) end
        end
        for _, s in W.shots do add("missile", s.x, s.y, s.z) end
        for _, b in W.drops do add("bomb", b.x, b.y, b.z) end
        for _, t in W.threats do
            if not t.lost then add("threat", t.x, t.y, t.z, { edge_ok = true }) end
        end
        if plane ~= nil and W.bombs > 0 and (cur == nil or W.points ~= nil) and M.up() > 60 then
            local x, y, z = W.impact_point(plane)
            if x ~= nil then add("impact", x, y, z) end
        end
        table.sort(marks, function(a, b) return (FIRST[a.kind] or 9) < (FIRST[b.kind] or 9) end) -- la place peut manquer
        F.marks = marks
        F.gauges = if plane ~= nil then { v = M.speed(plane), z = pz, up = M.up(), hull = W.hull } else nil
    end

    local FOUR, TWO = { { -1, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 } }, { { -1, -1 }, { 1, 1 } }
    -- quatre coins autour d'une cible ; deux quand il y a deja beaucoup a dessiner
    local function corners(x: number, y: number, r: number, col: any)
        local Draw = V.UI.draw
        local l, t = r * 0.55, 3
        for _, c in if #F.marks > 5 then TWO else FOUR do
            local cx, cy = x + c[1] * r, y + c[2] * r
            Draw.rect(if c[1] < 0 then cx else cx - l, cy, l, t, col)
            Draw.rect(cx, if c[2] < 0 then cy else cy - l, t, l, col)
        end
    end

    local function put(text: string, x: number, y: number, n: number, col: any, align: string?)
        if V.hud_write ~= nil and V.hud_kit.ready() then
            V.hud_write(text, x, y, n, "small", col, align)
        else
            V.put(text, x, y, n, "condensed", col, align)
        end
    end

    local function draw_marks()
        local Draw = V.UI.draw
        local W0, H0 = Draw.width(), Draw.height()
        local now = M.clock()
        for _, m in F.marks do
            if Draw.count() > 300 then return end -- le HUD et les messages passent d'abord
            local x, y = m.x * W0, m.y * H0
            if m.kind == "missile" or m.kind == "bomb" then
                Draw.shape("circle", x - 5, y - 5, 10, 10, if m.kind == "bomb" then WHITE else AMBER)
            elseif m.kind == "impact" then
                corners(x, y, 17, WHITE)
                Draw.shape("circle", x - 3.5, y - 3.5, 7, 7, RED)
            elseif m.kind == "threat" then
                if now % 0.5 < 0.32 then -- deux clignotements par seconde au plus
                    Draw.shape("tri_down", x - 15, y - 28, 30, 27, RED)
                end
                put(m.dist, x, y + 5, 11, RED, "center")
            elseif m.edge then
                Draw.shape("circle", x - 8, y - 8, 16, 16, if m.kind == "foe" then RED else OLIVE)
                put(m.dist, x, y + 13, 11, WHITE, "center")
            elseif m.kind == "goal" then
                Draw.shape("tri_down", x - 12, y - 24, 24, 22, OLIVE)
                put(m.dist, x, y - 42, 11, WHITE, "center")
            else
                local lock = m.lock or 0
                local col = if lock == 2 then RED elseif m.kind == "foe" or m.kind == "point" then AMBER else OLIVE
                local r = math.clamp(5000 / math.max(m.d, 60), 18, 40)
                if lock == 1 then r += 10 * (1 - (now * 1.6) % 1) end
                corners(x, y, r, col)
                put(m.dist, x, y + r + 6, 11, if lock == 2 then RED else WHITE, "center")
            end
        end
    end

    -- vitesse, altitude, coque ; missiles, bombes, leurres
    local function draw_gauges()
        local g = F.gauges
        if g == nil or D.open() ~= nil or not M.show_hud() then return end
        local Draw = V.UI.draw
        if V.toast_active() or Draw.count() > 270 then return end -- meme place que les messages
        local w, h = 560, 46
        local x, y = (Draw.width() - w) / 2, Draw.height() - 108
        if V.hud_kit ~= nil and V.hud_kit.ready() then
            V.hud_kit.stretch(if V.hud_kit.sprites.m_tag ~= nil then "m_gauge" else "tag", x, y, w, 24, 24)
        else
            Draw.rect(x, y, w, h, DARK)
        end
        local cy = y + 17
        put(string.format("%d KT", math.floor(g.v * 1.944 / 5 + 0.5) * 5), x + 40, cy, 13, WHITE)
        put(string.format("%d FT", math.floor(g.z * 3.281 / 20 + 0.5) * 20), x + 140, cy, 13, if g.up < 60 then AMBER else WHITE)
        put(string.format("COQUE %d %%", g.hull), x + 250, cy, 13, if g.hull < 50 then RED else OLIVE)
        local at = x + w - 34
        for _, s in { { "flare", W.flares }, { "bomb", W.bombs }, { "missile", W.missiles } } do
            if s[1] ~= "bomb" or (W.craft ~= nil and W.craft.bombs > 0) then
                put(tostring(s[2]), at, cy, 13, if s[2] == 0 then RED else WHITE, "right")
                at -= 24
                if V.hud_kit ~= nil and V.hud_kit.ready() and V.hud_kit.sprites["i_" .. s[1]] ~= nil then
                    V.hud_kit.piece("i_" .. s[1], at - 16, cy - 3, OLIVE, 18, 18)
                end
                at -= 30
            end
        end
    end

    local KEYS = { "mil_1", "mil_2", "mil_3" }
    local function draw_replies(options: any, ask: string, left: number)
        local Draw = V.UI.draw
        local w, row = 640, 42
        local h = 62 + #options * row + 12
        local x, y = (Draw.width() - w) / 2, Draw.height() - 250 - h
        Draw.rect(x, y, w, h, DARK)
        Draw.rect(x, y, w * left, 4, if left < 0.3 then RED else AMBER)
        V.put("REPONDRE PAR RADIO", x + 20, y + 16, 12, "condensed", OLIVE)
        V.put(ask, x + 20, y + 38, 12, "plain", WHITE, nil, w - 40)
        for i, o in options do
            local ry = y + 62 + (i - 1) * row
            local c = C.CONTROLS[KEYS[i]]
            local key = if V.pad then ({ "<", "^", ">" })[i] else c[1]
            Draw.rect(x + 14, ry, w - 28, row - 6, { 42, 52, 30, 0.92 })
            Draw.rect(x + 14, ry, 42, row - 6, OLIVE)
            V.put(key, x + 35, ry + 11, 15, "condensed", { 16, 20, 10, 1 }, "center")
            V.put(o.text, x + 70, ry + 12, 13, "plain", WHITE, nil, w - 100)
        end
    end

    function V.draw_military()
        if not V.mil_on or V.show ~= nil or V.card ~= nil then return end
        local Draw = V.UI.draw
        if F.flash > 0 then Draw.rect(0, 0, Draw.width(), Draw.height(), { 255, 255, 255, F.flash * 0.5 }) end
        draw_marks()
        draw_gauges()
        local options = D.open()
        if options ~= nil then
            local d = D.now
            V.record(draw_replies, options, d.rounds[d.n].ask, math.clamp(d.t / d.total, 0, 1))
        end
    end
    return F
end
