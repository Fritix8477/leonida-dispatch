-- Leonida Dispatch: the foundation. Everything else is a part that plugs in here and does not have to know the others.
--   V.part(name, M)   loads lib/<name>.luau. A part that fails is left out, the rest of the mod keeps running.
--   V.system{ name, tick = fn(me, dt) or "name of a V function", order, always, off = fn(reason) }
--                     runs every tick on duty (always = off duty too), each one guarded on its own (V.run). off: the
--                     shift ends or the script goes.
--   V.job{ name, title, on = fn() -> any, order, soft, hud = fn(h, me, lines), finish = fn(me) }
--                     something that keeps the officer busy. V.busy() names the running one, so nobody has to look into the
--                     others. soft = only other random events wait for it (V.busy(true)). The first running job in
--                     `order` owns the HUD box and the "finish" key.
--   V.talker{ name, order, open = fn(me) -> bool }  who answers the stop key (V.stop_key)
--                     when it is no stop, scene or officer; true = did.

return function(M: any)
    local V: any = M.V
    local log = M.log

    local failed: { string } = {}
    function V.part(name: string, deps: any): boolean
        local ok, err = pcall(function()
            (require :: any)(name)(deps)
        end)
        if not ok then
            table.insert(failed, (name:gsub("^leonida_dispatch/", "")))
            log("PART OFF: " .. name .. ": " .. tostring(err))
        end
        return ok
    end
    function V.failed_parts(): { string }
        return failed
    end

    -- sorted by `order`; the same name again replaces the old entry. Also for lists of other parts (V.registry)
    local function registry(): ({ any }, (any) -> ())
        local list: { any } = {}
        return list, function(entry: any)
            assert(type(entry.name) == "string", "an entry needs a name")
            entry.order = entry.order or 500
            for i, old in list do
                if old.name == entry.name then
                    table.remove(list, i)
                    break
                end
            end
            local at = #list + 1
            while at > 1 and list[at - 1].order > entry.order do
                at -= 1
            end
            table.insert(list, at, entry)
        end
    end

    V.registry = registry

    local systems, add_system = registry()
    V.system = add_system
    function V.run_systems(me: string, dt: number, on_duty: boolean)
        for _, s in systems do
            if on_duty or s.always then
                local fn = s.tick
                if type(fn) == "string" then
                    fn = V[fn] -- looked up late: nil when its part is off
                end
                if fn ~= nil then
                    V.run(s.name, fn, me, dt)
                end
            end
        end
    end
    function V.systems_off(reason: string)
        for _, s in systems do
            if s.off ~= nil then
                V.run(s.name .. " off", s.off, reason)
            end
        end
    end

    local jobs, add_job = registry()
    V.job = add_job
    local function running(j: any): boolean
        local ok, on = pcall(j.on)
        return ok and on ~= nil and on ~= false
    end
    function V.job_on(name: string): boolean
        for _, j in jobs do
            if j.name == name then
                return running(j)
            end
        end
        return false
    end
    -- the first running job that has this function gets the call; false = none
    function V.job_call(what: string, ...: any): boolean
        for _, j in jobs do
            if j[what] ~= nil and running(j) then
                j[what](...)
                return true
            end
        end
        return false
    end
    function V.current_job(soft: boolean?, except: string?): any
        for _, j in jobs do
            if (soft or not j.soft) and j.name ~= except and running(j) then
                return j
            end
        end
        return nil
    end
    -- the name of what the officer is busy with, or nil
    function V.busy(soft: boolean?, except: string?): string?
        local j = V.current_job(soft, except)
        return if j ~= nil then j.name else nil
    end

    local talkers, add_talker = registry()
    V.talker = add_talker
    function V.stop_key(me: string): boolean
        for _, t in talkers do
            local ok, done = V.run("talk " .. t.name, t.open, me)
            if ok and done then
                return true
            end
        end
        return false
    end
end
