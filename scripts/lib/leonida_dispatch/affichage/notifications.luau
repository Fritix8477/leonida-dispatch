-- Leonida Dispatch: the look of the messages. Same slanted blades, letters and picture as the patrol HUD (hud_unit.luau):
-- a coloured end with an icon says what kind of message it is, a thin line at the bottom shows how long it stays.
-- Only the drawing: which message is up, for how long and where stays in hud.luau, which draws its plain card whenever this
-- one cannot (picture not loaded, letters missing, text too long).
-- Part of leonida_dispatch.luau; the main script calls the returned function once with the helpers it needs.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local kit = V.hud_kit
    if kit == nil then
        return
    end
    local K = kit.slope
    local GREEN = { 34, 172, 96, 1 }
    local LINE = 22 -- one text line; the blade has a picture for each number of lines (tools/build-hud.mjs, NOTE_H)
    local MOST = 5
    local broken = false

    -- title of the message -> icon, colour. The first word that fits wins.
    local KINDS = {
        { "PURSUIT", "car", kit.red }, { "POURSUITE", "car", kit.red }, { "SUSPECT ARME", "gun", kit.red },
        { "WARRANT", "alert", kit.red }, { "RECHERCHE", "alert", kit.amber }, { "REPERE", "alert", kit.amber },
        { "AFFAIRES INTERNES", "alert", kit.amber }, { "BLESSURES", "medic", kit.red }, { "PARAMEDICAUX", "medic", kit.blue },
        { "RETROMINATION", "star", kit.amber }, { "AVANCEMENT", "star", GREEN }, { "EXPERIENCE", "star", GREEN },
        { "FELICITATION", "star", GREEN }, { "CONSIGNE REMPLIE", "check", GREEN }, { "ARRET JUSTIFIE", "check", GREEN },
        { "TERMINE", "check", GREEN }, { "CONSIGNES", "doc", kit.blue }, { "RAPPORT", "doc", kit.blue },
        { "CONTRAVENTION", "doc", kit.blue }, { "VERIFICATION", "doc", kit.blue }, { "COUR", "doc", kit.blue },
        { "ARRESTATION", "cuffs", kit.blue }, { "PRISONNIER", "cuffs", kit.blue }, { "ARRETER", "cuffs", kit.blue },
        { "PARTENAIRE", "partner", kit.blue }, { "ARRET DE CIRCULATION", "car", kit.blue }, { "PATROUILLE", "car", kit.blue },
        { "ACCIDENT", "car", kit.amber }, { "GARAGE", "wrench", kit.blue }, { "POLICE PARTS", "wrench", kit.blue },
        { "ESSAI D'ARME", "gun", kit.blue }, { "ARMURERIE", "gun", kit.blue }, { "ESSAYER", "partner", kit.blue },
        { "VESTIAIRE", "partner", kit.blue }, { "UNIFORME", "partner", kit.blue },
        { "DISPATCH", "radio", kit.blue }, { "CENTRAL", "radio", kit.blue }, { "RADIO", "radio", kit.blue },
    }

    local function kind_of(title: string, red: boolean, offer: boolean): (string, any)
        for _, k in KINDS do
            if string.find(title, k[1], 1, true) ~= nil then
                return if offer then "alert" else k[2], if offer then kit.red else k[3]
            end
        end
        return "shield", if red then kit.red else kit.blue
    end

    -- military service: its own words, and olive wherever the police cards are blue
    local MILITARY = {
        { "ALERTE", "missile", kit.red }, { "MISSION ECHOUEE", "alert", kit.red }, { "MISSION ACCOMPLIE", "star", kit.olive },
        { "MISSION ANNULEE", "flag", kit.amber }, { "MISSION", "crosshair", kit.amber }, { "PIRATE", "alert", kit.red },
        { "CABINE", "jet", kit.amber }, { "VOLEUR", "heli", kit.red }, { "ETAT-MAJOR", "star", kit.amber },
        { "HANGAR", "wrench", kit.olive }, { "ARMEMENT", "missile", kit.amber }, { "AILIER", "jet", kit.olive },
        { "FAUCON", "jet", kit.olive }, { "RAVITAILLEUR", "fuel", kit.olive }, { "EQUIPE AU SOL", "partner", kit.olive },
        { "PILOTE", "jet", kit.amber }, { "PASSAGER", "partner", kit.amber }, { "SKIPPER", "boat", kit.amber },
        { "GARDE-COTES", "boat", kit.olive }, { "OBSERVATEUR", "camera", kit.olive }, { "RENSEIGNEMENT", "camera", kit.olive },
        { "DELEGATION", "jet", kit.olive }, { "TOUR DE CONTROLE", "radio", kit.olive }, { "CONTROLE AERIEN", "radio", kit.olive },
        { "AVANCEMENT", "star", kit.olive }, { "MILITAIRE", "jet", kit.olive },
    }
    local function look_of(t: any, red: boolean, offer: boolean): (string, any)
        if not V.mil_on then
            return kind_of(t.title, red, offer)
        end
        for _, k in MILITARY do
            if string.find(t.title, k[1], 1, true) ~= nil then
                return k[2], k[3]
            end
        end
        local icon, tone = kind_of(t.title, red, offer)
        return icon, if tone == kit.blue then kit.olive else tone
    end

    -- everything that does not change while the message is up is worked out once per message and language
    local function layout(t: any, kicker: string?, head: string, red: boolean, note: boolean): any
        local words = table.concat(t.lines, " ") -- translated already
        local offer = kicker ~= nil and t.prompt ~= nil
        local icon, tone = look_of(t, red, offer)
        local l: any = { skin = if V.mil_on then "m_note" else "note", icon = icon, tone = tone, own = true, cap = if note then 11.5 else 13, head_cap = if note then 13 else 18,
            left = 52 + (if note then 13 else 18), lines = {} }
        local widest = if note then 404 else 700
        local room = widest - l.left - K * (26 + LINE * 3) - 26
        l.kicker = if kicker ~= nil then V.display_toast_title(kicker) else nil
        l.head = if kicker ~= nil then string.upper(head) else V.display_toast_title(head)
        local need = kit.measure(l.head, l.head_cap, "big")
        local lines, widest_line = kit.break_lines(words, l.cap, "body", room, MOST)
        if lines ~= nil then
            l.lines = lines
            need = math.max(need, widest_line)
        else -- Chinese: letters and line breaks of the kit
            l.own = false
            l.lines = V.wrap_lines(t, words, V.cap(l.cap, "plain"), room)
            for _, line in l.lines do
                need = math.max(need, V.UI.draw.measure(line, V.cap(l.cap, "plain"), "plain"))
            end
        end
        l.rows = 1 + #l.lines + (if l.kicker ~= nil then 1 else 0)
        if l.rows > MOST and l.kicker ~= nil then
            l.kicker, l.rows = nil, l.rows - 1
        end
        l.h = 26 + LINE * l.rows
        l.room = room
        l.w = math.clamp(l.left + need + K * l.h + 30, if note then 250 else 380, widest)
        return l
    end

    local function draw(t: any, a: number, l: any, note: boolean)
        local Draw = V.UI.draw
        local w, h, rows = l.w, l.h, l.rows
        local list = {}
        if t.prompt ~= nil then
            table.insert(list, t.prompt)
            if t.prompt.secondary ~= nil then
                table.insert(list, t.prompt.secondary)
            end
        end
        local x, y
        if note then
            x, y = 30 - (1 - a) * 22, 812 - h
        else
            x = (Draw.width() - w) / 2
            y = Draw.height() - 62 - h - (if #list > 0 then 38 else 0) + (1 - a) * 14
        end
        Draw.set_alpha(a)
        kit.stretch(l.skin .. rows, x, y, w, 46, 108)
        -- the coloured end lights up white for a moment, then takes its colour
        local age = M.clock_s() - (t.born or 0)
        local white = math.clamp(1 - age / 0.4, 0, 1) * 0.7
        local c = l.tone
        kit.piece("cap" .. rows, x, y, { c[1] + (255 - c[1]) * white, c[2] + (255 - c[2]) * white, c[3] + (255 - c[3]) * white, 1 })
        local size = if note or rows == 1 then 22 else 28
        kit.piece("i_" .. l.icon, x + (52 + K * h) / 2 - size / 2, y + (h - size) / 2, kit.white, size, size)

        local function at(top: number, cap: number): number -- the text follows the slant of the blade
            return x + K * (h - top - cap / 2) + l.left
        end
        local top = 15
        if l.kicker ~= nil then
            kit.write(l.kicker, at(top, 10.5), y + top, 10.5, "small", kit.dim, nil, l.room)
            top += LINE - 1
        end
        kit.write(l.head, at(top, l.head_cap), y + top, l.head_cap, "big", kit.white, nil, w - l.left - K * h - 18)
        top += LINE + l.head_cap - l.cap + 2
        for _, line in l.lines do
            if l.own then
                kit.write(line, at(top, l.cap), y + top, l.cap, "body", kit.soft, nil, nil, true)
            else
                V.put(line, at(top, l.cap), y + top, l.cap, "plain", kit.soft)
            end
            top += LINE
        end
        -- how long it stays
        local total = t.expires - (t.born or 0)
        local left = math.clamp((t.expires - M.clock_s()) / math.max(total, 0.1), 0, 1)
        local span = w - 52 - K * h - 6
        if left > 0.01 then
            Draw.rect(x + 52 + K * 3 + 2, y + h - 3, span * left, 3, { c[1], c[2], c[3], 0.95 })
        end
        if #list > 0 then
            kit.prompts(list, function(py: number): number
                return x + w - K * (py - y)
            end, y + h + 4)
        end
        Draw.set_alpha(1)
    end

    -- true = drawn; false = hud.luau draws its plain card
    function V.notify_skin(t: any, a: number, kicker: string?, head: string, red: boolean, note: boolean): boolean
        if broken or not kit.ready() then
            return false
        end
        local ok, done = pcall(function(): boolean
            if #t.lines > 12 then
                return false
            end
            local l = t.look
            if l == nil or l.lang ~= V.locale.current() or l.of ~= t.lines or l.note ~= note then
                l = layout(t, kicker, head, red, note)
                l.lang, l.of, l.note = V.locale.current(), t.lines, note
                t.look = l
            end
            if l.rows > MOST then
                return false
            end
            draw(t, a, l, note)
            return true
        end)
        if not ok then
            broken = true -- an error here must not take the messages down with it
            V.UI.draw.set_alpha(1)
            M.log("notifications: plain cards from now on: " .. tostring(done))
            return false
        end
        return done
    end
end
