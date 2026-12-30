-- Leonida Dispatch: the kit for every talk. What can be said is data, and any part can add to any talk:
--   V.topic(group, { name, order, label = text or fn(ctx), show = fn(ctx), enabled = fn(ctx), again = true: the menu
--                    comes back, run = fn(ctx), list = fn(ctx) -> { { label, run } } a sub menu })
--   V.dialog(group, ctx)   opens the talk; ctx.alive() = false: the person is gone, nothing runs any more
--   V.sub_list(title, entries, ctx, back)   such a sub menu on its own
--   V.open_list(title, rows, on_pick, on_cancel)   a plain list, in the look of the radio
-- Groups: "passerby" (rue/people), "vehicle" (rue/parked), "stop" = extra rows of our own stop menus (rue/liens).

return function(M: any)
    local C: any, V: any = M.C, M.V
    local GameUI, log = M.GameUI, M.log

    C.MENU_ROWS = 12 -- the game's own menu; the radio scrolls
    local TITLES = { passerby = "PARLER", vehicle = "VEHICULE", stop = "CONTROLE" }
    V.talk_open = false
    V.menu_next = nil :: any -- a menu to open on the next tick (one menu closes before the next opens)

    -- a menu the game closed by itself leaves the flag behind
    function V.heal_talk()
        if V.talk_open and not GameUI.is_menu_open() and not V.radio_active() and not V.cop_menu_open then
            log("talk menu: flag was stuck, menu not open; reset")
            V.talk_open = false
        end
    end

    function V.close_talk()
        if V.talk_open then
            V.close_radio_dialog()
            GameUI.close_menu()
        end
        V.talk_open, V.menu_next = false, nil
    end

    function V.open_list(title: string, rows: { any }, on_pick: (number) -> (), on_cancel: (() -> ())?, still: (() -> boolean)?,
        return_to: string?, from: number?): boolean
        if V.talk_open then
            return false
        end
        local first = from or 1
        local shown: { any } = {}
        local more = V.UI == nil and #rows - first + 1 > C.MENU_ROWS
        local n = if more then C.MENU_ROWS - 1 else #rows - first + 1
        for i = first, first + n - 1 do
            table.insert(shown, rows[i])
        end
        if more then
            table.insert(shown, "Plus ...")
        end
        local ok, err = V.radio_dialog(title, shown, {
            valid = still, return_to = return_to,
            on_select = function(index: number)
                V.talk_open = false
                if more and index == n + 1 then
                    V.menu_next = function()
                        V.open_list(title, rows, on_pick, on_cancel, still, return_to, first + n)
                    end
                else
                    on_pick(first + index - 1)
                end
            end,
            on_cancel = function()
                V.talk_open = false
                if on_cancel ~= nil then
                    on_cancel()
                end
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("menu: " .. tostring(err))
        end
        return ok == true
    end

    local groups: { [string]: { list: { any }, add: (any) -> () } } = {}
    function V.topic(group: string, topic: any)
        local g = groups[group]
        if g == nil then
            local list, add = V.registry()
            g = { list = list, add = add }
            groups[group] = g
        end
        g.add(topic)
    end

    local function get(field: any, ctx: any, default: any): any
        if type(field) == "function" then
            return field(ctx)
        end
        return if field == nil then default else field
    end

    -- the topics to be seen right now
    function V.topics(group: string, ctx: any): { any }
        local out: { any } = {}
        local g = groups[group]
        for _, t in if g ~= nil then g.list else {} do
            -- a topic with an error is left out, the talk goes on without it
            local ok, row = pcall(function(): any
                if not get(t.show, ctx, true) then
                    return nil
                end
                return { topic = t, label = get(t.label, ctx, t.name), enabled = get(t.enabled, ctx, true) }
            end)
            if ok and row ~= nil then
                table.insert(out, row)
            elseif not ok then
                log("talk: topic " .. group .. "/" .. t.name .. ": " .. tostring(row))
            end
        end
        return out
    end

    local function alive(ctx: any): boolean
        return ctx.alive == nil or ctx.alive()
    end

    -- the sub menu of a topic; after an answer it is there again, "Retour" calls `back`, which opens the menu before
    function V.sub_list(title: string, t: any, ctx: any, back: () -> ())
        if not alive(ctx) then
            return
        end
        local entries = t.list(ctx)
        local names: { any } = {}
        for _, e in entries do
            table.insert(names, e[1])
        end
        table.insert(names, "Retour")
        V.open_list(title, names, function(i: number)
            local e = entries[i]
            if e == nil then
                V.menu_next = back
            elseif alive(ctx) then
                e[2](ctx)
                if alive(ctx) and V.menu_next == nil then
                    V.menu_next = function()
                        V.sub_list(title, t, ctx, back)
                    end
                end
            end
        end, function()
            V.menu_next = back
        end, ctx.alive)
    end

    function V.dialog(group: string, ctx: any): boolean
        if V.talk_open or not alive(ctx) then
            return false
        end
        local list = V.topics(group, ctx)
        if #list == 0 then
            return false
        end
        local rows: { any } = {}
        for _, r in list do
            table.insert(rows, if r.enabled then r.label else { text = r.label, enabled = false })
        end
        local function again()
            V.dialog(group, ctx)
        end
        local title = if ctx.title ~= nil then ctx.title else TITLES[group] or "PARLER"
        return V.open_list(title, rows, function(i: number)
            local t = list[i].topic
            if not alive(ctx) then
                return
            elseif t.list ~= nil then
                V.menu_next = function()
                    V.sub_list(title, t, ctx, again)
                end
                return
            end
            t.run(ctx)
            if t.again and V.menu_next == nil then
                V.menu_next = again
            end
        end, nil, ctx.alive)
    end
end
