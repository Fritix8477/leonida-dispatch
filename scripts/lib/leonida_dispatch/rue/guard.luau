--!strict
-- V.run: one system of the main tick, kept apart from the others. VISE retires a tick handler for good after one
-- error, so an error in one system used to stop the whole mod until the next reload.
return function(M: any)
    local V, log, hint = M.V, M.log, M.hint
    local LIMIT, WINDOW_S, PAUSE_S = 10, 60, 30
    local errs: { [string]: { n: number, since: number, wait: number } } = {}
    local told: { [string]: boolean } = {}

    -- Own time per system since the last report, without the systems it called itself
    local HITCH_MS = 20
    local times: { [string]: { sum: number, worst: number } } = {}
    local inner = 0.0 -- time spent in systems called by the one running now

    -- pcall that also takes the time; a new worst from 20 ms on is logged at once, next to what happened then
    function V.timed(name: string, fn: any, ...: any): (boolean, any)
        local outer, t0 = inner, M.clock()
        inner = 0.0
        local ok, res = pcall(fn, ...)
        local total = (M.clock() - t0) * 1000
        local own = total - inner
        inner = outer + total
        local t = times[name]
        if t == nil then
            t = { sum = 0.0, worst = 0.0 }
            times[name] = t
        end
        local r = t :: any
        r.sum += own
        if own > r.worst then
            r.worst = own
            if own >= HITCH_MS then
                log(string.format("hitch: %s %.0f ms", name, own))
            end
        end
        return ok, res
    end

    -- the five highest worst times and the five highest loads per tick, then a fresh start
    function V.perf_report(ticks: number)
        local names: { string } = {}
        for name in times do
            table.insert(names, name)
        end
        local function top(value: (any) -> number): string
            table.sort(names, function(a, b) return value(times[a]) > value(times[b]) end)
            local out: { string } = {}
            for i = 1, math.min(5, #names) do
                out[i] = string.format("%s %.2f", names[i], value(times[names[i]]))
            end
            return table.concat(out, ", ")
        end
        log("perf worst ms: " .. top(function(t) return t.worst end))
        log("perf ms per tick: " .. top(function(t) return t.sum / math.max(ticks, 1) end))
        times = {}
    end

    -- true + the first result, or false after an error and while the system is paused.
    -- Paused, not off: a system that holds a camera or a hidden object must get the chance to put it back.
    function V.run(name: string, fn: any, ...: any): (boolean, any)
        if fn == nil then
            return false, nil -- its part is off (V.part)
        end
        local e = errs[name]
        if e ~= nil and M.clock() < e.wait then
            return false, nil
        end
        local ok, res = V.timed(name, fn, ...)
        if ok then
            return true, res
        end
        local now = M.clock()
        if e == nil or now - e.since > WINDOW_S then
            e = { n = 0, since = now, wait = 0 }
            errs[name] = e
        end
        local s = e :: any
        s.n += 1
        if s.n == 1 then
            log("error in " .. name .. ": " .. tostring(res))
        end
        if s.n >= LIMIT then
            s.n, s.since, s.wait = 0, now + PAUSE_S, now + PAUSE_S
            log(string.format("%s paused for %d s after %d errors, last: %s", name, PAUSE_S, LIMIT, tostring(res)))
            if not told[name] then
                told[name] = true
                pcall(hint, "PATROL", "A part of the mod has a problem (" .. name .. "). The rest keeps running.", 6)
            end
        end
        return false, nil
    end
end
