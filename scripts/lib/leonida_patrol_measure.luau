-- Messung (ohne Spielwirkung): Laufzeiten der Tick-Funktionen und Längen der Nearby-Listen.
-- Die Zeilen gehen über das Plugin (Op "logappend") nach <Spiel>\logs\leonida_patrol_measure.log.
-- Die Wrapper rufen die Originalfunktion unverändert auf; Fehler laufen wie vorher durch.
-- Der Plugin-Befehlskanal behält nur den letzten Befehl, deshalb höchstens ein Befehl je 0,25 s.
return function(M)
    local C, V, log = M.C, M.V, M.log
    local vt: any = (vise :: any).time
    local clk: any = nil
    if vt ~= nil and vt.clock ~= nil then
        clk = vt.clock
    end
    -- Optional diagnostic mode for testers. Normal patrols do not collect timings.
    local on = clk ~= nil and vise.storage.get("measure_performance") == true

    local MT: any = {}
    local acc: any = {}          -- name -> { n, sum, max, items }
    local tick_acc: any = {}     -- name -> ms in this tick
    local tick_sum = 0.0         -- ms of the wrapped tick functions in this tick
    local queue: any = {}        -- lines waiting for the plugin
    local q_head = 1
    local send_wait = 0.0
    local last_native_seq: number? = nil
    local native_idle_s = 0.0
    local since_flush = 0.0
    local since_spike = 9.0
    local run_s = 0.0
    local ticks = 0
    local tick_total = 0.0
    local tick_max = 0.0
    local slow_frames = 0
    local installed = false

    local function now(): number
        return if clk ~= nil then (clk :: any)() else 0
    end

    local function out(text: string)
        if #queue < 2000 then
            table.insert(queue, (string.gsub(text, '["\\]', "'")))
        end
    end

    local function add(name: string, t0: number, items: number, in_tick: boolean)
        local ms = (now() - t0) * 1000
        local a = acc[name]
        if a == nil then
            a = { n = 0, sum = 0.0, max = 0.0, items = 0 }
            acc[name] = a
        end
        a.n += 1
        a.sum += ms
        if ms > a.max then
            a.max = ms
        end
        a.items += items
        if in_tick then
            tick_acc[name] = (tick_acc[name] or 0) + ms
            tick_sum += ms
        end
    end

    -- books the time and hands on EVERY return value (keeping only the first broke V.unit_spot: tick handler dead)
    local function done(name: string, t0: number, ...: any): ...any
        add(name, t0, 0, true)
        return ...
    end

    -- a tick function: timed, same results and same errors as before
    function MT.timed(name: string, f: any, ...: any): ...any
        if not on then
            return f(...)
        end
        return done(name, now(), f(...))
    end

    -- the whole tick in blocks, so no code stays unmeasured: lap() starts, lap(name) books the time since the last one
    local lap_t = 0.0
    local lap_sum = 0.0
    local lap_top, lap_top_ms = "", 0.0
    function MT.lap(name: string?)
        if not on then
            return
        end
        if name ~= nil then
            local ms = (now() - lap_t) * 1000
            add("block." .. name, lap_t, 0, false)
            lap_sum += ms
            if ms > lap_top_ms then
                lap_top, lap_top_ms = name, ms
            end
        end
        lap_t = now()
    end

    -- a nearby list: its length and its cost (not added to the tick sum, the caller is timed already)
    function MT.list(label: string, f: any): any
        if not on then
            return f
        end
        return function(me: string)
            local t0 = now()
            local r = f(me)
            add("nearby." .. label, t0, #r, false)
            return r
        end
    end

    local TICK_FUNCS = {
        "update_respond", "update_locker", "update_backup", "update_scene", "update_yield", "update_command",
        "update_native", "update_radar", "update_events", "update_partner", "update_uniform", "update_voice",
        "update_drive_on", "update_group", "update_closeup", "update_screens", "update_intro", "update_teleport",
        "update_spawn_suspect", "update_places", "menu_build", "menu_tick", "snap_pre", "find_foot_suspect",
        "spawn_suspect", "flee_brake", "request_backup", "begin_scene", "update_services", "unit_spot",
        "update_station_icons", "update_station_prompts", "update_hud",
    }

    -- called once, after all modules are loaded and before the first tick
    function MT.install()
        if installed or not on then
            return
        end
        installed = true
        for _, name in TICK_FUNCS do
            local f = V[name]
            if type(f) == "function" then
                V[name] = function(...: any): ...any
                    return done(name, now(), f(...))
                end
            end
        end
        V.nearby_peds = MT.list("peds", V.nearby_peds)
        out(string.format("START Leonida Patrol measurement, no gameplay effect, clock %s", if on then "ok" else "missing"))
    end

    -- called at the end of each tick (after the mod's tick body), with the frame time dt in seconds
    function MT.tick_end(dt: number)
        if not on then
            return
        end
        ticks += 1
        tick_total += tick_sum
        if tick_sum > tick_max then
            tick_max = tick_sum
        end
        run_s += dt
        since_flush += dt
        since_spike += dt
        if dt > 0.04 then
            slow_frames += 1
        end

        local top = {}
        for name, ms in tick_acc do
            table.insert(top, { name = name, ms = ms })
        end
        table.sort(top, function(a: any, b: any) return a.ms > b.ms end)
        local parts = {}
        for i = 1, math.min(3, #top) do
            table.insert(parts, string.format("%s %.1f", top[i].name, top[i].ms))
        end
        local who = table.concat(parts, ", ")

        if since_spike >= 0.5 and (tick_sum >= 4 or lap_sum >= 4 or dt > 0.04) then
            since_spike = 0
            out(string.format("SPIKE t=%.1f s frame=%.1f ms ours=%.1f ms top: %s | whole tick %.1f ms, block %s %.1f", run_s, dt * 1000,
                tick_sum, who, lap_sum, lap_top, lap_top_ms))
        end

        tick_acc = {}
        tick_sum = 0.0
        lap_sum, lap_top, lap_top_ms = 0.0, "", 0.0

        if since_flush >= 30 then
            local avg = if ticks > 0 then tick_total / ticks else 0
            out(string.format("SUMMARY t=%.0f s ticks=%d our tick avg=%.2f ms max=%.1f ms frames>40ms=%d",
                run_s, ticks, avg, tick_max, slow_frames))
            local names = {}
            for name, _ in acc do
                table.insert(names, name)
            end
            table.sort(names, function(x: string, y: string) return acc[x].sum > acc[y].sum end)
            for _, name in names do
                local a = acc[name]
                out(string.format("  %s n=%d avg=%.3f max=%.2f sum=%.1f items avg=%.1f",
                    name, a.n, a.sum / math.max(a.n, 1), a.max, a.sum, a.items / math.max(a.n, 1)))
            end
            local top_blocks = {} -- also into vise.log: the file needs the plugin
            for _, name in names do
                if #top_blocks < 6 and string.sub(name, 1, 6) == "block." then
                    local a = acc[name]
                    table.insert(top_blocks, string.format("%s avg=%.2f max=%.1f", string.sub(name, 7), a.sum / math.max(a.n, 1), a.max))
                end
            end
            log("measure blocks (ms): " .. table.concat(top_blocks, ", "))
            acc = {}
            since_flush = 0
            ticks = 0
            tick_total = 0.0
            tick_max = 0.0
            slow_frames = 0
        end

        -- The plugin reads a single command slot; preserve the latest gameplay command
        -- until it has had time to be consumed. Diagnostics may wait during a busy patrol.
        if last_native_seq ~= V.native_seq then
            last_native_seq = V.native_seq
            native_idle_s = 0
        else
            native_idle_s += dt
        end
        send_wait -= dt
        if send_wait <= 0 and native_idle_s >= 0.25 and q_head <= #queue and V.send_native ~= nil then
            send_wait = 0.25
            local text = queue[q_head]
            q_head += 1
            local ok = pcall(V.send_native, { op = "logappend", text = text })
            last_native_seq = V.native_seq
            native_idle_s = 0
            if not ok then
                log("measure: sending a line failed, measurement off")
                on = false
            end
            if q_head > #queue then
                queue = {}
                q_head = 1
            end
        end
    end

    return MT
end
