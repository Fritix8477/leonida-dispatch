-- Leonida Patrol: play as a police officer in GTA VI (VISE Luau mod)
--
-- Go on duty at your police station, take dispatch callouts, pull drivers over,
-- check licenses, search cars, write citations, chase suspects who run, arrest
-- them and drive them back to the station for booking. You earn XP and ranks.
--
-- Built for VISE 0.3.2 on game build 1.0.2.1. VISE 0.3.2 cannot spawn new peds
-- or vehicles from Luau, so every suspect is a real driver from the traffic
-- around you. Only natives with verified 1.0.2.1 signatures are called.
--
-- Keyboard (hold Alt)          Controller (hold LB)
--   Alt+P  go on / off duty      LB + D-pad Down
--   Alt+Y  accept a callout      LB + D-pad Right
--   Alt+E  pull over / stop      LB + D-pad Up
--   Alt+X  end current callout   LB + D-pad Left
--   Alt+T  call prisoner transport   RB + D-pad Right
--   Alt+L  emergency lights          L3 once in a car (or RB + D-pad Up)
--   Alt+K  siren sound               L3 twice in a car: lights + siren (or RB + D-pad Down)
--   Alt+H  show / hide the HUD       (F4 menu; RB + D-pad Left opens it)
-- At a stopped car or a suspect, walk up and use the game's interact button on
-- the "TALK" prompt. Everything is also in F4 -> Extensions & Custom Menus.

-- constants live in one table: Luau allows only 200 locals per function
local C: any = {}
-- mutable state of the newer features, for the same reason
local V: any = {}

local GameUI = require("game_ui")
local MenuBridge = require("menu_bridge")
-- VISE 0.4.0 UI kit: the traffic stop page in the game's pause-menu look.
-- Without it (older VISE) the stop falls back to the plain list menu.
do
    local ok, kit = pcall(require, "ui_kit")
    V.UI = if ok then kit else nil
    if not ok then
        vise.log("leonida_patrol: ui_kit not available, plain stop menu: " .. tostring(kit))
    end
end

-- ---------------------------------------------------------------------------
-- Tuning
-- ---------------------------------------------------------------------------

C.CALLOUT_MIN_S = 45 -- seconds between dispatch calls, minimum
C.CALLOUT_MAX_S = 110
C.CALLOUT_ACCEPT_S = 20 -- how long a dispatch call waits for you
C.PULLOVER_RANGE_M = 40 -- how close you must be to pull a callout car over
C.STATION_RADIUS_M = 30 -- duty toggle and booking radius around the station
C.PURSUIT_SPEED = 27.0 -- metres per second a fleeing car tries to hold
C.FLEE_SPEED = 45.0 -- top speed handed to the flee driving task
C.STYLE_NORMAL = 786603 -- driving style: obey traffic
C.STYLE_FLEE = 1074528293 -- driving style: rushed, overtakes, ignores lights
C.PULL_ASIDE_RIGHT_M = 4.0 -- how far right of its lane a stopped car parks
C.PURSUIT_LOST_M = 450 -- the suspect is lost beyond this distance...
C.PURSUIT_LOST_S = 12 -- ...for this many seconds
C.LOAD_IN_CAR_M = 12 -- a cuffed suspect gets in your car within this range
C.TRANSPORT_WAIT_S = 8

C.COLOR_RED = 0x333FC632
C.COLOR_YELLOW = 0x96085F9C
C.COLOR_WHITE = 0x41DD2EAF
-- VISE 0.3.2's game_ui defaults to BLIP_STYLE_DEBUG_PINK, which makes a blip but
-- draws nothing. The player waypoint style is the one the game draws.
C.BLIP_STYLE_WAYPOINT = 0x85C4987B

C.RANKS = {
    { xp = 0, name = "Cadet" },
    { xp = 250, name = "Officer" },
    { xp = 750, name = "Senior Officer" },
    { xp = 1500, name = "Sergeant" },
    { xp = 3000, name = "Lieutenant" },
    { xp = 6000, name = "Captain" },
}

C.CALLOUTS = {
    {
        id = "traffic", title = "Traffic violation",
        brief = "A driver just ran a red light near you.",
        flee = 0.08, warrant = 0.08, contraband = 0.2, violation = true,
    },
    {
        id = "stolen", title = "Stolen vehicle",
        brief = "A car reported stolen was seen in your area.",
        flee = 0.5, warrant = 0.15, contraband = 0.3, stolen = true,
    },
    {
        id = "dui", title = "Possible drunk driver",
        brief = "Callers report a car swerving across lanes.",
        flee = 0.2, warrant = 0.05, contraband = 0.15, dui = true,
    },
    {
        id = "fugitive", title = "Wanted fugitive",
        brief = "A driver with an active warrant was spotted.",
        flee = 0.4, warrant = 1.0, contraband = 0.4,
    },
    {
        id = "pursuit", title = "Pursuit in progress",
        brief = "Units need help: a suspect is fleeing at high speed.",
        flee = 1.0, warrant = 0.5, contraband = 0.5, start_pursuit = true,
    },
}

C.FIRST_NAMES = {
    "Marco", "Denise", "Tyrell", "Ashley", "Ramon", "Kayla", "Dwayne", "Brianna",
    "Hector", "Crystal", "Luis", "Tammy", "Andre", "Jolene", "Rico", "Shannon",
}
C.LAST_NAMES = {
    "Alvarez", "Boone", "Castillo", "Dupree", "Ellison", "Fuentes", "Garrity",
    "Holloway", "Ibarra", "Jessup", "Kowalski", "LaRue", "Mendez", "Nolan",
    "Ortega", "Pruitt", "Quintero", "Rourke", "Sandoval", "Tillman",
}
-- contraband found in a search, and whether it alone justifies an arrest
C.CONTRABAND = {
    { text = "an open bottle of rum", arrest = false },
    { text = "a bag of pills with no prescription", arrest = true },
    { text = "an unregistered handgun", arrest = true },
    { text = "a box of stolen electronics", arrest = true },
    { text = "a stack of fake IDs", arrest = true },
}

-- ---------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------

-- Park-Miller generator: every product stays below 2^53, so it is exact in a double
local rng_state = 20240611
local function rand(): number -- 0 <= r < 1
    rng_state = (rng_state * 16807) % 2147483647
    return (rng_state - 1) / 2147483646
end
local function rand_int(lo: number, hi: number): number
    return lo + math.floor(rand() * (hi - lo + 1))
end
local function pick(list: { any }): any
    return list[rand_int(1, #list)]
end

local function log(msg: string)
    vise.log("leonida_patrol: " .. msg)
end

local function call(name: string, sig: string, ...: any): (boolean, any, any, any)
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then
        return false, nil, nil, nil
    end
    return true, a, b, c
end

local function valid(h: any): boolean
    if type(h) ~= "string" or not vise.native.handle_valid(h) then
        return false
    end
    local ok, exists = call("ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    return ok and exists == true
end

local function handle_buf(h: string): buffer
    local b = buffer.create(16)
    buffer.writestring(b, 0, h)
    return b
end

local function player_ped(): string?
    local ok, ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if ok and vise.native.handle_valid(ped) then
        return ped
    end
    return nil
end

local function pos(h: string): (number?, number?, number?)
    local ok, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if ok and type(x) == "number" then
        return x, y, z
    end
    return nil, nil, nil
end

local function dist(ax: number, ay: number, az: number, bx: number, by: number, bz: number): number
    local dx, dy, dz = ax - bx, ay - by, az - bz
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function dist_between(a: string, b: string): number
    local ax, ay, az = pos(a)
    local bx, by, bz = pos(b)
    if ax == nil or bx == nil then
        return math.huge
    end
    return dist(ax :: number, ay :: number, az :: number, bx :: number, by :: number, bz :: number)
end

local function vehicle_of(ped: string): string?
    local ok, veh = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if ok and valid(veh) then
        return veh
    end
    return nil
end

local function is_dead(ped: string): boolean
    local ok, dead = call("PED::IS_PED_DEAD_OR_DYING", "h,b->b", ped, true)
    return ok and dead == true
end

local function speed(h: string): number
    local ok, s = call("ENTITY::GET_ENTITY_SPEED", "h->f32", h)
    if ok and type(s) == "number" then
        return s
    end
    return 0
end

local function driver_of(veh: string): string?
    local ok, d = call("VEHICLE::GET_DRIVER_OF_VEHICLE", "h->h", veh)
    if ok and valid(d) then
        return d
    end
    return nil
end

-- is this ped police? (no logging; C.COP_GROUP is set further down at load)
local function is_cop_quiet(ped: string): boolean
    local ok_c, cop = pcall(vise.native.call, "PED::_IS_PED_A_COP", "h->b", ped)
    local ok_g, group = pcall(vise.native.call, "PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32", ped)
    local g = if ok_g and type(group) == "number" then group % 0x100000000 else -1
    return (ok_c and cop == true) or g == C.COP_GROUP % 0x100000000
end

-- Messages: small notices drawn by our own HUD (the game's hint box covers half
-- the screen). Newest on top, at most 3, each for `seconds`.
type Toast = { title: string, lines: { string }, expires: number }
local toasts: { Toast } = {}
local clock_s = 0.0 -- seconds since the script started, advanced on the tick
C.TOAST_WRAP = 58 -- characters per line

local function wrap(text: string, width: number): { string }
    local lines: { string } = {}
    local line = ""
    for word in string.gmatch(text, "%S+") do
        if line == "" then
            line = word
        elseif #line + 1 + #word <= width then
            line ..= " " .. word
        else
            table.insert(lines, line)
            line = word
        end
    end
    if line ~= "" then
        table.insert(lines, line)
    end
    return lines
end

-- Controls as text: the controller chord while a pad is connected, else the key.
C.CONTROLS = {
    duty = { "Alt+P", "LB + D-pad Down" },
    accept = { "Alt+Y", "D-pad Right" },
    stop = { "Alt+E", "D-pad Left" },
    finish = { "Alt+X", "LB + D-pad Left" },
    transport = { "Alt+T", "RB + D-pad Right" },
    lights = { "Alt+L", "L3" },
    siren = { "Alt+K", "L3 twice" },
}

local function pad_in_use(): boolean
    local ok, on = pcall(vise.input.pad_connected)
    return ok and on == true
end

local function ctl(name: string): string
    local c = C.CONTROLS[name]
    return if pad_in_use() then c[2] else c[1]
end

-- the game's own big hint box, kept for going on / off duty
local function banner(title: string, body: string, seconds: number)
    local _, err = GameUI.hint(title, body, seconds)
    if err then
        log(title .. ": " .. body .. " (hint box: " .. tostring(err) .. ")")
    end
end

local function hint(title: string, body: string, seconds: number?)
    table.insert(toasts, 1, { title = title, lines = wrap(body, C.TOAST_WRAP), expires = clock_s + (seconds or 7) })
    while #toasts > 3 do
        table.remove(toasts)
    end
    log(title .. ": " .. body)
end

-- ---------------------------------------------------------------------------
-- Saved state
-- ---------------------------------------------------------------------------

-- kind is "police" (city police station, blue shield) or "sheriff" (county
-- sheriff's department, gold star badge)
-- builtin is the id of a station that ships with the mod (nil for your own)
type Station = { x: number, y: number, z: number, kind: string, builtin: string? }

C.MAX_STATIONS = 32
C.SAME_SPOT_M = 40 -- two stations closer than this are the same station

-- Stations that come with the mod, so every player has them from the start.
-- Coordinates were taken in game (build 1.0.2.1) with "Add ... station here".
C.BUILTIN_STATIONS = {
    -- Key Lento Police Dept., at the entrance arcade
    { builtin = "key_lento_pd", kind = "police", x = -2770.49, y = -6238.07, z = 3.83 },
}

local function as_station(v: any, kind: string?): Station?
    if type(v) == "table" and type(v.x) == "number" and type(v.y) == "number" and type(v.z) == "number" then
        local k = kind or v.kind
        return { x = v.x, y = v.y, z = v.z, kind = if k == "sheriff" then "sheriff" else "police" }
    end
    return nil
end

local function planar_dist(a: Station, b: Station): number
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-- built-in stations you removed in the menu stay removed
local function load_hidden_builtins(): { [string]: boolean }
    local hidden: { [string]: boolean } = {}
    local saved = vise.storage.get("hidden_builtin_stations")
    if type(saved) == "table" then
        for _, id in saved do
            if type(id) == "string" then
                hidden[id] = true
            end
        end
    end
    return hidden
end

local hidden_builtins = load_hidden_builtins()

local function load_stations(): { Station }
    local list: { Station } = {}
    for _, b in C.BUILTIN_STATIONS do
        if not hidden_builtins[b.builtin :: string] then
            table.insert(list, { x = b.x, y = b.y, z = b.z, kind = b.kind, builtin = b.builtin })
        end
    end
    local own: { Station } = {}
    local saved = vise.storage.get("stations")
    if type(saved) == "table" then
        for _, v in saved do
            local s = as_station(v, nil)
            if s ~= nil then
                table.insert(own, s)
            end
        end
    end
    -- version 0.1.0 saved one station under "station": keep it as a police station
    local old = as_station(vise.storage.get("station"), "police")
    if old ~= nil and #own == 0 then
        table.insert(own, old)
    end
    -- your own stations, minus any that sit on a built-in one
    for _, s in own do
        local dup = false
        for _, b in C.BUILTIN_STATIONS do
            if planar_dist(s, b) < C.SAME_SPOT_M then
                dup = true
            end
        end
        if not dup and #list < C.MAX_STATIONS then
            table.insert(list, s)
        end
    end
    return list
end

local function load_num(key: string): number
    local v = vise.storage.get(key)
    return if type(v) == "number" then v else 0
end


-- one-time fix (2026-12-11): a stray menu press saved a station at
-- (-2350.5, -5535.4); drop saved stations within 40 m of it once
local function remove_stray_station_once()
    if vise.storage.get("fix_stray_station_1") == true then
        return
    end
    vise.storage.set("fix_stray_station_1", true)
    local saved = vise.storage.get("stations")
    if type(saved) ~= "table" then
        return
    end
    local kept = {}
    local dropped = 0
    for _, st in saved do
        if type(st) == "table" and type(st.x) == "number" and type(st.y) == "number"
            and math.abs(st.x - (-2350.45)) < 40 and math.abs(st.y - (-5535.43)) < 40 then
            dropped += 1
        else
            table.insert(kept, st)
        end
    end
    if dropped > 0 then
        vise.storage.set("stations", kept)
        log(string.format("removed %d stray station(s) near (-2350, -5535)", dropped))
    end
end
remove_stray_station_once()

local stations: { Station } = load_stations()
local xp = load_num("xp")
local arrests = load_num("arrests")
local citations = load_num("citations")
local pursuits_won = load_num("pursuits_won")
local show_hud = vise.storage.get("show_hud") ~= false
local callouts_enabled = vise.storage.get("callouts_enabled") ~= false

local function rank_of(points: number): (string, number?)
    local name, next_xp = C.RANKS[1].name, nil
    for i, r in C.RANKS do
        if points >= r.xp then
            name = r.name
            next_xp = if C.RANKS[i + 1] then C.RANKS[i + 1].xp else nil
        end
    end
    return name, next_xp
end

local function add_xp(amount: number, why: string)
    local before = rank_of(xp)
    xp = math.max(0, xp + amount)
    vise.storage.set("xp", xp)
    local after = rank_of(xp)
    local sign = if amount >= 0 then "+" else ""
    hint("PATROL", string.format("%s%d XP: %s", sign, amount, why), 6)
    if after ~= before then
        hint("PROMOTION", "You have been promoted to " .. after .. "!", 8)
    end
end

-- ---------------------------------------------------------------------------
-- Live state
-- ---------------------------------------------------------------------------

type Item = { text: string, arrest: boolean }
type Record = {
    name: string,
    plate: string, -- shown "ABC D12"; spelled on the radio
    age: number,
    address: string,
    license: string, -- "Valid" | "Suspended" | "Expired" | "None"
    priors: { string },
    warrant: boolean,
    warrant_for: string?,
    stolen: boolean,
    owner: string, -- registered owner of the car
    registration: string, -- "Valid" | "Expired"
    insurance: string, -- "Valid" | "None"
    bac: number, -- blood alcohol, per cent
    dui: boolean, -- bac at or over the limit
    contraband: Item?, -- in the car
    carry: Item?, -- on the driver
    honest: boolean, -- answers questions truthfully
    nervous: boolean,
    evaded: boolean,
    checked: boolean, -- ID / license seen
    searched: boolean, -- car searched
    plate_run: boolean,
    breath_tested: boolean,
    frisked: boolean,
}

type Stop = {
    kind: any, -- one of C.CALLOUTS, or the self-initiated stop
    stage: string, -- "locate" | "pursuit" | "halting" | "stopped"
    vehicle: string,
    driver: string,
    record: Record,
    blip: number?,
    prompt: any?,
    timer: number,
    lost_timer: number,
    boxed_timer: number,
    driver_out: boolean,
    ai_ok: boolean, -- a driving task (pull aside / flee) was handed to the driver
    ai_timer: number, -- seconds since that task was (re)issued
    held: boolean, -- BRING_VEHICLE_TO_HALT already applied
}

type Prisoner = {
    ped: string,
    stage: string, -- "cuffed" | "boarding" | "loading" | "in_car" | "transport"
    task_timer: number?,
    blip: number?,
    timer: number,
    seat_try: number,
    name: string,
}

local on_duty = false
-- A hot reload (new script version) must keep duty and the uniform state; a
-- game start must not. VISE 0.4.0 drops storage writes made in on_unload, so
-- the tick stamps the game timer (MISC::GET_GAME_TIMER, verified "->i32", ms
-- since the game started) every few seconds. On the first tick: the timer a
-- little above the stamp = same game (script reload); anything else = new game.
V.resume_duty = false -- decided on the first tick
V.saved_on_duty = vise.storage.get("on_duty_saved") == true
V.session_stamp = vise.storage.get("session_ms")
V.stamp_timer = 0.0
C.SESSION_GAP_MS = 60000
C.STAMP_EVERY_S = 5
for _, old in { "resume_duty", "hot_reload", "uniform_head_kept" } do
    vise.storage.remove(old)
end

V.last_stamp = nil -- the last game timer this run saw
V.save_loaded = false -- set when the timer went back (save loaded while running)

function V.stamp_session()
    local ok, now_ms = call("MISC::GET_GAME_TIMER", "->i32")
    if ok and type(now_ms) == "number" then
        -- the timer counts from the save load: going back means a save was
        -- loaded while the script ran, which put the own clothes back on
        local last = V.last_stamp
        if type(last) == "number" and now_ms + 1000 < last and V.forget_uniform ~= nil then
            log("session: game timer went back, a save was loaded")
            V.save_loaded = true
        end
        V.last_stamp = now_ms
        vise.storage.set("session_ms", now_ms)
    end
end

-- first tick: same game as the last stamp?
function V.same_session(): boolean
    local ok, now_ms = call("MISC::GET_GAME_TIMER", "->i32")
    local saved = V.session_stamp
    local same = ok and type(now_ms) == "number" and type(saved) == "number"
        and now_ms >= saved and now_ms - saved < C.SESSION_GAP_MS
    log(string.format("session: game timer %s, last stamp %s -> %s", tostring(now_ms), tostring(saved),
        if same then "script reload" else "new game"))
    return same
end
V.resuming = false -- set while going back on duty after a reload
local saved_max_wanted = 5 -- the game's own cap, read again when the shift starts
local stop: Stop? = nil
local prisoners: { Prisoner } = {}

-- Blips fixed to an entity (BLIP_ADD_FOR_ENTITY) draw nothing in 1.0.2.1, while
-- coordinate blips do. So a moving target gets a coordinate blip that
-- update_follow_blips moves with MAP::SET_BLIP_COORDS (verified "i32,v3->b").
local function follow_blip(h: string, color: number): number?
    local x, y, z = pos(h)
    if x == nil then
        return nil
    end
    local id, err = GameUI.blip({ coords = { x = x, y = y, z = z }, style = C.BLIP_STYLE_WAYPOINT, color = color })
    log("target marker: " .. (if id ~= nil then "blip " .. tostring(id) else "failed: " .. tostring(err)))
    return id
end

local function move_blip(id: number?, h: string)
    if id == nil or not valid(h) then
        return
    end
    local x, y, z = pos(h)
    if x ~= nil then
        call("MAP::SET_BLIP_COORDS", "i32,v3->b", id, x, y, z)
    end
end

local offer: any = nil -- a dispatch call waiting to be accepted
local offer_timer = 0
local next_callout = 30
local station_blips: { [number]: number } = {} -- station index -> map blip id
local station_prompts: { [number]: any } = {} -- station index -> duty prompt
local talk_open = false
local show_icons = vise.storage.get("show_station_icons") ~= false

-- HUD text and station icons, written on the tick and read by the render thread
local hud_lines: { string } = {}
type IconDraw = { x: number, y: number, size: number, image: string, label: string }
local icon_draws: { IconDraw } = {}
-- the red on-screen marker over the suspect car (nil when none)
V.suspect_draw = nil
V.follow_accum = 0.0
local screen_w, screen_h = 1920, 1080
-- The overlay draws in output pixels, but on LarpCity the game reports its own
-- 3840x2160 render target, so icons landed 1.5x too far right and down. The
-- player picks their resolution in the menu; 1 = trust the game.
C.SCREEN_PRESETS = { { w = 0, h = 0 }, { w = 1920, h = 1080 }, { w = 2560, h = 1440 }, { w = 3840, h = 2160 } }
V.saved_preset = vise.storage.get("icon_screen_preset")
V.screen_preset = if type(V.saved_preset) == "number" and C.SCREEN_PRESETS[V.saved_preset] ~= nil then V.saved_preset else 1
V.want_screen_read = false

local function screen_preset_name(): string
    local p = C.SCREEN_PRESETS[V.screen_preset]
    return if p.w == 0 then "Auto" else string.format("%dx%d", p.w, p.h)
end

-- queued from the menu / keys, run on the tick
local want_duty = false
local want_accept = false
local want_stop = false
local want_end = false
local want_transport = false
V.want_lights = false
V.want_siren = false
local want_add_station: string? = nil -- "police" | "sheriff"
local want_remove_station = false
V.want_restock = false
V.pending_confirm = nil
V.pending_confirm_until = 0.0

-- true on the second request for the same action within 5 s
local function confirm(action: string): boolean
    if V.pending_confirm == action and clock_s <= V.pending_confirm_until then
        V.pending_confirm = nil
        return true
    end
    V.pending_confirm = action
    V.pending_confirm_until = clock_s + 5
    return false
end
local want_callout_now = false

-- ---------------------------------------------------------------------------
-- Blips and prompts
-- ---------------------------------------------------------------------------

local function remove_blip(id: number?)
    if id ~= nil then
        GameUI.remove_blip(id)
    end
end

local function remove_prompt(p: any)
    if type(p) == "table" then
        pcall(function()
            p:remove()
        end)
    end
end

-- The map can only show the game's own blip icons, and no police icon is known
-- for 1.0.2.1, so stations get a coloured marker on the map (white = police,
-- yellow = sheriff) and our own shield / star badge on screen (see on_hud).
C.STATION_BLIP_SCALE = 1.6 -- bigger than the game's own markers, so ours stand out

-- A blip's name must be one of the game's text labels. Each station borrows the
-- label of the police impound lot nearest to it (impounds sit next to their
-- stations) and VISE::_SET_TEXT_LABEL gives that label the station's name, such
-- as "Key Lento Police Department". Places, label hashes and coordinates come
-- from VISE's world POI catalog (plugins/vise-menu/src/world_poi_catalog.hpp).
-- `full` replaces "<place> Police/Sheriff's Department" where that reads wrong.
C.IMPOUNDS = {
    { place = "Ambrosia", label = 0x6D169DCE, x = -2888.3, y = 4299.7 },
    { place = "Capri", label = 0x293960CF, x = -7095.4, y = 248.7 },
    { place = "Hamlet", label = 0x1A2BB80F, x = -2678.0, y = -3583.6 },
    { place = "Key Lento", label = 0x89928CB0, x = -2779.9, y = -6201.7 },
    { place = "Leonard County", label = 0x49D69AD9, x = 146.1, y = 4096.9 },
    { place = "Leonida", label = 0xD3BDF462, x = -2546.4, y = 7919.4, full = "Leonida Highway Patrol" },
    { place = "Port Gellhorn", label = 0xBBCE07EB, x = -6246.4, y = 3168.4 },
    { place = "Vice Beach", label = 0x0BFA5526, x = 1344.9, y = 2573.6 },
    { place = "Vice Beach", label = 0x1765E4E1, x = 1464.0, y = 381.6 },
    { place = "Vice City", label = 0x6F84BD46, x = -1253.7, y = -1382.9 },
    { place = "Vice-Dale", label = 0x1AFC6C9A, x = -743.0, y = 719.2 },
}
C.IMPOUND_MATCH_M = 600 -- a station takes the name of an impound this close

local function department(kind: string): string
    return if kind == "sheriff" then "Sheriff's Department" else "Police Department"
end

-- the impound that names a station, or nil when none is close enough
local function station_impound(s: Station): any
    local best, best_d = nil, C.IMPOUND_MATCH_M
    for _, imp in C.IMPOUNDS do
        local dx, dy = s.x - imp.x, s.y - imp.y
        local d = math.sqrt(dx * dx + dy * dy)
        if d < best_d then
            best, best_d = imp, d
        end
    end
    return best
end

local function station_name(s: Station): string
    local imp = station_impound(s)
    if imp == nil then
        return department(s.kind)
    end
    return imp.full or (imp.place .. " " .. department(s.kind))
end

local set_labels: { number } = {} -- label hashes this script gave words

local function text_buffer(words: string): buffer
    local b = buffer.create(#words + 1) -- zero-filled, so the last byte is the NUL
    buffer.writestring(b, 0, words)
    return b
end

local function clear_station_labels()
    for _, hash in set_labels do
        pcall(vise.native.call, "VISE::_CLEAR_TEXT_LABEL", "u32->b", hash)
    end
    set_labels = {}
end

-- give every station's borrowed label the station's name (first station wins
-- when two share an impound)
local function set_station_labels()
    clear_station_labels()
    local used: { [number]: boolean } = {}
    for _, s in stations do
        local imp = station_impound(s)
        if imp ~= nil and not used[imp.label] then
            used[imp.label] = true
            local words = station_name(s)
            local ok, shown = pcall(vise.native.call, "VISE::_SET_TEXT_LABEL", "u32,buf->b", imp.label, text_buffer(words))
            if ok then
                table.insert(set_labels, imp.label)
            end
            log(string.format("map name %q: %s", words, if ok then tostring(shown) else "error " .. tostring(shown)))
        end
    end
end

local function clear_station_markers()
    for _, id in station_blips do
        remove_blip(id)
    end
    station_blips = {}
    for _, p in station_prompts do
        remove_prompt(p)
    end
    station_prompts = {}
end

local function refresh_station_blips()
    clear_station_markers()
    for i, s in stations do
        local id, err = GameUI.blip({
            coords = { x = s.x, y = s.y, z = s.z },
            style = C.BLIP_STYLE_WAYPOINT,
            color = if s.kind == "sheriff" then C.COLOR_YELLOW else C.COLOR_WHITE,
            scale = C.STATION_BLIP_SCALE,
        })
        if id ~= nil then
            station_blips[i] = id
            local imp = station_impound(s)
            if imp ~= nil then
                call("MAP::_BLIP_SET_TEXT_BY_HASH", "i32,u32->", id, imp.label)
            end
        end
        log(string.format("map marker %s at (%.1f, %.1f): %s", s.kind, s.x, s.y,
            if id ~= nil then "blip " .. tostring(id) else "failed: " .. tostring(err)))
    end
end

-- a save load can wipe script blips: put them back when one has gone
local function check_station_blips()
    for i, s in stations do
        local id = station_blips[i]
        local ok, bx, by = false, nil, nil
        if id ~= nil then
            ok, bx, by = call("MAP::GET_BLIP_COORDS", "i32->v3", id)
        end
        if not ok or type(bx) ~= "number" or math.abs(bx - s.x) > 5 or math.abs((by :: number) - s.y) > 5 then
            refresh_station_blips()
            return
        end
    end
end


local function save_stations()
    local list = {}
    for _, s in stations do
        if s.builtin == nil then -- built-in stations come from the mod, not the save
            table.insert(list, { x = s.x, y = s.y, z = s.z, kind = s.kind })
        end
    end
    vise.storage.set("stations", list)
    vise.storage.remove("station")
    local hidden = {}
    for id in hidden_builtins do
        table.insert(hidden, id)
    end
    table.sort(hidden)
    vise.storage.set("hidden_builtin_stations", hidden)
end

-- ---------------------------------------------------------------------------
-- Finding a suspect in traffic
-- ---------------------------------------------------------------------------

-- VEHICLE::GET_CLOSEST_VEHICLE crashes the game in 1.0.2.1: model 0 always,
-- and real model hashes too when that model is not loaded (null CModelInfo
-- read at +0x4AAD563, seen twice). So we never call it. Instead we ask for the
-- closest ped at points around the search area (PED::GET_CLOSEST_PED, confirmed
-- in game) and take the car that ped is driving.
C.POINTS_PER_TICK = 6
C.PED_ANY = -1
V.traffic_search_broken = false -- set if the search native ever errors
V.traffic_buf = buffer.create(16)

-- GET_CLOSEST_PED's five bool flags decide who it returns; one set may skip
-- people in cars. If a search finds no driver, the mod tries the other 31 sets
-- (one per pass) and keeps the first that finds one (storage "traffic_ped_flags").
V.saved_tflags = vise.storage.get("traffic_ped_flags")
V.traffic_flags = { true, false, false, false, true }
V.traffic_flags_known = false
if type(V.saved_tflags) == "table" and #V.saved_tflags == 5 then
    V.traffic_flags = V.saved_tflags :: any
    V.traffic_flags_known = true
end

local function mask_flags(mask: number): { boolean }
    local f = {}
    for bit = 0, 4 do
        table.insert(f, (mask // (2 ^ bit)) % 2 == 1)
    end
    return f
end

local function tflags_text(f: { boolean }): string
    local t = {}
    for _, v in f do
        table.insert(t, if v then "1" else "0")
    end
    return table.concat(t)
end

local function traffic_ped_at(x: number, y: number, z: number, radius: number, f: { boolean }): string?
    buffer.fill(V.traffic_buf, 0, 0)
    local ok, found = pcall(vise.native.call, "PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,i32->b",
        x, y, z, radius, f[1], f[2], V.traffic_buf, f[3], f[4], f[5], C.PED_ANY)
    if not ok then
        V.traffic_search_broken = true
        log("traffic search stopped for this session: " .. tostring(found))
        return nil
    end
    if found ~= true then
        return nil
    end
    local h = buffer.readstring(V.traffic_buf, 0, 16)
    return if valid(h) then h else nil
end

type Search = {
    mode: string, -- "callout" | "ahead"
    kind: any,
    x: number, y: number, z: number, radius: number,
    fx: number, fy: number, -- player facing (for "ahead")
    px: number, py: number,
    my_car: string?,
    index: number,
    points: { { number } },
    best_veh: string?, best_drv: string?, best_score: number,
    flags: { boolean },
    probe: number, -- -1 = normal pass, 0..31 = trying flag set `probe`
    hits: number, people: number, in_cars: number, drivers: number,
    seen: { [string]: boolean },
}
local search: Search? = nil

-- PED::GET_PED_NEARBY_VEHICLES ("h,u64->", research note) writes a pointer to
-- a game-managed array of vehicle handles into the u64 we pass. The array's
-- layout is not documented, so we read it with vise.memory.read (checked, it
-- cannot crash) and keep every 16-byte slot that is a live vehicle
-- (ENTITY::GET_ENTITY_TYPE == 2). GET_CLOSEST_PED never returns people in cars.
V.nearby_out = buffer.create(8)
V.nearby_broken = false
V.nearby_dumped = false -- the "none found" dump is logged once

local function nearby_vehicles(me: string): { string }
    local list: { string } = {}
    if V.nearby_broken then
        return list
    end
    buffer.fill(V.nearby_out, 0, 0)
    local ok, err = pcall(vise.native.call, "PED::GET_PED_NEARBY_VEHICLES", "h,buf->", me, V.nearby_out)
    if not ok then
        V.nearby_broken = true
        log("nearby vehicles stopped for this session: " .. tostring(err))
        return list
    end
    local lo, hi = buffer.readu32(V.nearby_out, 0), buffer.readu32(V.nearby_out, 4)
    local addr = hi * 4294967296 + lo
    if addr < 65536 then
        log("nearby vehicles: no array (" .. string.format("0x%08X%08X", hi, lo) .. ")")
        return list
    end
    local mem = vise.memory.read(addr, 1024) or vise.memory.read(addr, 256)
    if mem == nil then
        log(string.format("nearby vehicles: array at 0x%X not readable", addr))
        return list
    end
    local seen: { [string]: boolean } = {}
    local size = buffer.len(mem)
    local off = 0
    while off + 16 <= size do
        local h = buffer.readstring(mem, off, 16)
        if not seen[h] and vise.native.handle_valid(h) then
            seen[h] = true
            local ok_e, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", h)
            if ok_e and exists == true then
                local ok_t, kind = pcall(vise.native.call, "ENTITY::GET_ENTITY_TYPE", "h->u32", h)
                if ok_t and kind == 2 then
                    table.insert(list, h)
                end
            end
        end
        off += 8
    end
    if #list == 0 and not V.nearby_dumped then
        V.nearby_dumped = true
        local hex = {}
        for i = 0, math.min(63, size - 1) do
            table.insert(hex, string.format("%02X", buffer.readu8(mem, i)))
        end
        log("nearby vehicles: none found; array starts " .. table.concat(hex))
    end
    return list
end

-- The same for people: PED::GET_PED_NEARBY_PEDS ("h,buf,i32->", research sig
-- "h,u64,i32->" corroborated: ped, out array pointer, ped type to ignore) fills
-- a game array like the vehicle list above. Slots with GET_ENTITY_TYPE == 1.
V.nearby_peds_broken = false

function V.nearby_peds(me: string): { string }
    local list: { string } = {}
    if V.nearby_peds_broken then
        return list
    end
    buffer.fill(V.nearby_out, 0, 0)
    local ok, err = pcall(vise.native.call, "PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", me, V.nearby_out, -1)
    if not ok then
        V.nearby_peds_broken = true
        log("nearby peds stopped for this session: " .. tostring(err))
        return list
    end
    local lo, hi = buffer.readu32(V.nearby_out, 0), buffer.readu32(V.nearby_out, 4)
    local addr = hi * 4294967296 + lo
    if addr < 65536 then
        log("nearby peds: no array")
        return list
    end
    local mem = vise.memory.read(addr, 1024) or vise.memory.read(addr, 256)
    if mem == nil then
        return list
    end
    local seen: { [string]: boolean } = {}
    local off = 0
    while off + 16 <= buffer.len(mem) do
        local h = buffer.readstring(mem, off, 16)
        if h ~= me and not seen[h] and vise.native.handle_valid(h) then
            seen[h] = true
            local ok_e, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", h)
            if ok_e and exists == true then
                local ok_t, kind = pcall(vise.native.call, "ENTITY::GET_ENTITY_TYPE", "h->u32", h)
                if ok_t and kind == 1 then
                    table.insert(list, h)
                end
            end
        end
        off += 8
    end
    return list
end

-- where to look: a grid of small circles over the area
local function search_points(mode: string, cx: number, cy: number, fx: number, fy: number): { { number } }
    local pts: { { number } } = {}
    if mode == "ahead" then
        for _, d in { -14, -7, 0, 7, 14 } do -- along the player's facing
            table.insert(pts, { cx + fx * d, cy + fy * d, 8 })
        end
        return pts
    end
    for ring = 1, 4 do
        local r = ring * 50
        local n = ring * 6
        for i = 0, n - 1 do
            local a = (i + rand()) / n * math.pi * 2
            table.insert(pts, { cx + math.cos(a) * r, cy + math.sin(a) * r, 30 })
        end
    end
    return pts
end

-- how good a candidate is (lower is better), or nil when it does not qualify
local function score_candidate(s: Search, veh: string): number?
    local vx, vy = pos(veh)
    if vx == nil then
        return nil
    end
    local dx, dy = (vx :: number) - s.px, (vy :: number) - s.py
    local d = math.sqrt(dx * dx + dy * dy)
    if s.mode == "ahead" then
        if d < 3 or d > 45 then
            return nil
        end
        local along = (dx * s.fx + dy * s.fy) / d
        if along < 0.8 then
            return nil -- not in front of the player
        end
        return d
    end
    -- the game's nearby-vehicle list only reaches a few dozen metres, so a
    -- callout takes any driven car from 12 m out, preferring moving ones ~60 m away
    if d < 12 or d > 250 then
        return nil
    end
    local moving = speed(veh) > 2
    return math.abs(d - 60) + rand() * 30 + (if moving then 0 else 80)
end

local function start_search(me: string, mode: string, kind: any): boolean
    if V.traffic_search_broken then
        return false
    end
    local px, py, pz = pos(me)
    if px == nil then
        return false
    end
    local my_car = vehicle_of(me)
    local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", my_car or me)
    if not ok or type(fx) ~= "number" then
        fx, fy = 0, 1
    end
    local cx, cy, radius = px :: number, py :: number, 220
    if mode == "ahead" then
        cx, cy, radius = (px :: number) + fx * 22, (py :: number) + fy * 22, 26
    end
    search = {
        mode = mode, kind = kind,
        x = cx, y = cy, z = pz :: number, radius = radius,
        fx = fx, fy = fy :: number, px = px :: number, py = py :: number,
        my_car = my_car, index = 1, points = search_points(mode, cx, cy, fx, fy :: number),
        best_veh = nil, best_drv = nil, best_score = math.huge,
        flags = V.traffic_flags, probe = 31, -- no flag set returns people in cars (all 32 tried in game)
        hits = 0, people = 0, in_cars = 0, drivers = 0, seen = {},
    }
    -- first choice: the game's own list of vehicles near the player
    local s = search :: Search
    local cars = nearby_vehicles(me)
    for _, veh in cars do
        if veh ~= my_car then
            s.in_cars += 1
            local drv = driver_of(veh)
            if drv ~= nil and drv ~= me and not is_dead(drv) and not is_cop_quiet(drv) then
                s.drivers += 1
                -- the list's slots may be short-lived handles; ask the game for
                -- the car again through its driver to get a lasting one
                local car = vehicle_of(drv) or veh
                local sc = score_candidate(s, car)
                if sc ~= nil and sc < s.best_score then
                    s.best_veh, s.best_drv, s.best_score = car, drv, sc
                end
            end
        end
    end
    log(string.format("nearby vehicles: %d cars, %d with a driver, suspect %s", s.in_cars, s.drivers,
        if s.best_veh ~= nil then "yes" else "no"))
    if s.best_veh ~= nil then
        s.points = {} -- done: no ped probing needed
        s.probe = 31
    end
    return true
end


-- runs part of the search; returns true when it has finished
-- runs part of the search; returns true when it has finished
local function step_search(me: string): boolean
    local s = search
    if s == nil then
        return true
    end
    local done = 0
    while done < C.POINTS_PER_TICK and s.index <= #s.points do
        local pt = s.points[s.index]
        s.index += 1
        done += 1
        local ped = traffic_ped_at(pt[1], pt[2], s.z, pt[3], s.flags)
        if V.traffic_search_broken then
            return true
        end
        if ped ~= nil then
            s.hits += 1
        end
        if ped ~= nil and ped ~= me and not s.seen[ped] and not is_dead(ped) then
            s.seen[ped] = true
            s.people += 1
            local veh = vehicle_of(ped)
            if veh ~= nil then
                s.in_cars += 1
            end
            if veh ~= nil and veh ~= s.my_car and driver_of(veh) == ped and not is_cop_quiet(ped) then
                s.drivers += 1
                local sc = score_candidate(s, veh)
                if sc ~= nil and sc < s.best_score then
                    s.best_veh, s.best_drv, s.best_score = veh, ped, sc
                end
            end
        end
    end
    return s.index > #s.points
end

C.STREETS = {
    "Palm Avenue", "Bayview Road", "Coral Way", "Mangrove Lane", "Pelican Drive",
    "Harbor Street", "Sawgrass Court", "Cypress Boulevard", "Sunset Terrace", "Marlin Road",
    "Orange Grove Drive", "Seagrape Lane", "Heron Way", "Key Street", "Lighthouse Road",
}
C.PRIORS = {
    "Petty theft", "Driving under the influence", "Possession of a controlled substance",
    "Disorderly conduct", "Reckless driving", "Driving with a suspended license",
    "Simple battery", "Trespassing", "Vandalism", "Resisting an officer",
}
C.WARRANTS = {
    "Failure to appear in court", "Probation violation", "Aggravated assault",
    "Grand theft auto", "Unpaid child support", "Burglary",
}
-- found on the driver in a frisk
C.CARRY = {
    { text = "a folding knife", arrest = false },
    { text = "a bag of cocaine", arrest = true },
    { text = "a roll of cash and a scale", arrest = true },
    { text = "a loaded handgun with no permit", arrest = true },
    { text = "a few loose pills", arrest = true },
}
C.LEGAL_BAC = 0.08

-- a Florida-style tag "ABC D12" (no I, O, Q: easy to read out)
C.PLATE_LETTERS = "ABCDEFGHJKLMNPRSTUVWXYZ"
function V.make_plate(): string
    local function letter(): string
        local k = rand_int(1, #C.PLATE_LETTERS)
        return string.sub(C.PLATE_LETTERS, k, k)
    end
    return letter() .. letter() .. letter() .. " " .. letter() .. tostring(rand_int(0, 9)) .. tostring(rand_int(0, 9))
end

local function make_record(kind: any): Record
    local license = "Valid"
    local roll = rand()
    if roll < 0.10 then
        license = "Suspended"
    elseif roll < 0.18 then
        license = "Expired"
    elseif roll < 0.22 then
        license = "None"
    end
    local contraband = nil
    if rand() < (kind.contraband or 0) then
        contraband = pick(C.CONTRABAND)
    end
    local carry = nil
    if rand() < (kind.contraband or 0) * 0.6 then
        carry = pick(C.CARRY)
    end
    local priors = {}
    for _ = 1, (if rand() < 0.35 then rand_int(1, 3) else 0) do
        table.insert(priors, string.format("%s (%d)", pick(C.PRIORS), rand_int(2012, 2025)))
    end
    local bac = 0.0
    if kind.dui == true and rand() < 0.85 then
        bac = 0.08 + rand() * 0.12
    elseif rand() < 0.08 then
        bac = 0.02 + rand() * 0.09
    end
    bac = math.floor(bac * 100 + 0.5) / 100
    local name = pick(C.FIRST_NAMES) .. " " .. pick(C.LAST_NAMES)
    local stolen = kind.stolen == true
    local warrant = rand() < (kind.warrant or 0)
    local guilty = warrant or stolen or bac >= C.LEGAL_BAC or contraband ~= nil or carry ~= nil
    return {
        name = name,
        plate = V.make_plate(),
        age = rand_int(18, 74),
        address = string.format("%d %s", rand_int(100, 9899), pick(C.STREETS)),
        license = license,
        priors = priors,
        warrant = warrant,
        warrant_for = if warrant then pick(C.WARRANTS) else nil,
        stolen = stolen,
        owner = if stolen then pick(C.FIRST_NAMES) .. " " .. pick(C.LAST_NAMES) else name,
        registration = if rand() < 0.12 then "Expired" else "Valid",
        insurance = if rand() < 0.12 then "None" else "Valid",
        bac = bac,
        dui = bac >= C.LEGAL_BAC,
        contraband = contraband,
        carry = carry,
        honest = not guilty or rand() < 0.35,
        nervous = guilty and rand() < 0.7,
        evaded = false,
        checked = false,
        searched = false,
        plate_run = false,
        breath_tested = false,
        frisked = false,
    }
end

local function arrest_justified(r: Record): boolean
    return r.warrant or r.stolen or r.dui or r.evaded
        or (r.contraband ~= nil and r.contraband.arrest)
        or (r.carry ~= nil and r.carry.arrest)
end

-- Fine catalog. `applies` says whether the offence really happened; `proof`
-- names the check that shows it (a ticket backed by a check earns more).
C.OFFENSES = {
    { text = "Running a red light", fine = 150, proof = nil,
        applies = function(r: Record, kind: any): boolean return kind.violation == true or kind.id == "self" end },
    { text = "Speeding", fine = 180, proof = nil,
        applies = function(r: Record, kind: any): boolean return kind.id == "self" end },
    { text = "Reckless driving", fine = 350, proof = nil,
        applies = function(r: Record, kind: any): boolean return kind.id == "dui" or r.evaded end },
    { text = "Driving on a suspended license", fine = 500, proof = "checked",
        applies = function(r: Record, kind: any): boolean return r.license == "Suspended" end },
    { text = "Expired driver's license", fine = 120, proof = "checked",
        applies = function(r: Record, kind: any): boolean return r.license == "Expired" end },
    { text = "Driving without a license", fine = 300, proof = "checked",
        applies = function(r: Record, kind: any): boolean return r.license == "None" end },
    { text = "No proof of insurance", fine = 300, proof = "plate_run",
        applies = function(r: Record, kind: any): boolean return r.insurance ~= "Valid" end },
    { text = "Expired registration", fine = 100, proof = "plate_run",
        applies = function(r: Record, kind: any): boolean return r.registration ~= "Valid" end },
    { text = "Open container", fine = 200, proof = "searched",
        applies = function(r: Record, kind: any): boolean
            return r.contraband ~= nil and not r.contraband.arrest
        end },
    { text = "Driving under the influence", fine = 1000, proof = "breath_tested",
        applies = function(r: Record, kind: any): boolean return r.dui end },
}

local function citation_justified(r: Record, kind: any): boolean
    for _, o in C.OFFENSES do
        if o.applies(r, kind) then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Checks at a stop: plate, ID, questions, breath test, frisk
-- ---------------------------------------------------------------------------

function V.plate_text(r: Record): string
    local t = string.format("Tag %s registered to %s. Registration: %s. Insurance: %s.", r.plate, r.owner,
        if r.registration == "Valid" then "valid" else "EXPIRED",
        if r.insurance == "Valid" then "valid" else "NONE ON FILE")
    if r.stolen then
        t ..= " VEHICLE REPORTED STOLEN."
    end
    return t
end

function V.run_plate(r: Record)
    r.plate_run = true
    hint("PLATE CHECK", V.plate_text(r), 9)
    V.show_registration(r)
end

-- ---------------------------------------------------------------------------
-- Document cards (top right): the driver's license after "Ask for license and
-- ID", the registration after a plate check. Built on the tick as plain text,
-- drawn by the HUD; cleared when the stop ends.
-- ---------------------------------------------------------------------------
V.card = nil
V.doc_extra = {} -- record -> { dob, dl, exp, reg_exp } (made once per driver)
C.GAME_YEAR = 2026

function V.doc_data(r: Record): { [string]: string }
    local d = V.doc_extra[r]
    if d ~= nil then
        return d
    end
    local m, day = rand_int(1, 12), rand_int(1, 28)
    local born = C.GAME_YEAR - r.age
    local last = string.match(r.name, "(%S+)$") or "X"
    local exp_year = if r.license == "Expired" then C.GAME_YEAR - rand_int(1, 2) else C.GAME_YEAR + rand_int(1, 6)
    local reg_year = if r.registration == "Expired" then C.GAME_YEAR - 1 else C.GAME_YEAR + 1
    d = {
        dob = string.format("%02d/%02d/%d", m, day, born),
        dl = string.format("%s%03d-%03d-%02d-%03d-%d", string.upper(string.sub(last, 1, 1)), rand_int(100, 999),
            rand_int(100, 999), born % 100, rand_int(0, 999), rand_int(0, 9)),
        exp = string.format("%02d/%02d/%d", m, day, exp_year),
        reg_exp = string.format("%02d/%02d/%d", rand_int(1, 12), rand_int(1, 28), reg_year),
    }
    V.doc_extra[r] = d
    return d
end

function V.show_license(r: Record)
    local d = V.doc_data(r)
    local first, last = string.match(r.name, "^(%S+)%s+(.+)$")
    local none = r.license == "None"
    local stamp, bad = "VALID", false
    if none then
        stamp, bad = "NO LICENSE", true
    elseif r.license ~= "Valid" then
        stamp, bad = string.upper(r.license), true
    end
    V.card = {
        rec = r,
        photo = true,
        band = if none then "IDENTIFICATION CARD" else "DRIVER LICENSE",
        name = string.upper((last or r.name) .. ", " .. (first or "")),
        lines = {
            r.address,
            "DOB " .. d.dob .. "   Age " .. tostring(r.age),
            (if none then "ID " else "DL ") .. d.dl,
            "EXP " .. d.exp,
        },
        stamp = stamp,
        stamp_bad = bad,
        foot_l = if r.warrant then "WARRANT: " .. string.upper(r.warrant_for or "on file") else "Warrant: none",
        foot_l_bad = r.warrant,
        foot_r = "Priors: " .. tostring(#r.priors),
    }
end

function V.show_registration(r: Record)
    local d = V.doc_data(r)
    local stamp, bad = "VALID", false
    if r.stolen then
        stamp, bad = "STOLEN", true
    elseif r.registration ~= "Valid" then
        stamp, bad = "EXPIRED", true
    elseif r.insurance ~= "Valid" then
        stamp, bad = "NO INSURANCE", true
    end
    V.card = {
        rec = r,
        photo = false,
        band = "VEHICLE REGISTRATION",
        name = "TAG " .. r.plate,
        lines = {
            "Owner: " .. r.owner,
            "Registration: " .. (if r.registration == "Valid" then "valid until " else "EXPIRED ") .. d.reg_exp,
            "Insurance: " .. (if r.insurance == "Valid" then "valid" else "NONE ON FILE"),
        },
        stamp = stamp,
        stamp_bad = bad,
        foot_l = if r.stolen then "REPORTED STOLEN" else "Dept. of Motor Vehicles",
        foot_l_bad = r.stolen,
        foot_r = "",
    }
end

-- draws V.card top right with the UI kit (game font; called from V.kit_hud)
function V.draw_doc()
    local c = V.card
    if c == nil then
        return
    end
    local UI = V.UI
    local Draw = UI.draw
    local ink = { 28, 40, 60, 1 }
    local W = 480
    local band_h, foot_h = 40, 38
    local body_h = if c.photo then 150 else 56 + #c.lines * 28
    local H = band_h + body_h + foot_h
    local x, y = Draw.width() - W - 56, 150
    Draw.rect(x, y, W, H, { 245, 240, 226, 0.97 })
    Draw.rect(x, y, W, band_h, { 31, 79, 140, 1 })
    Draw.rect(x, y + H - foot_h, W, foot_h, { 227, 220, 202, 0.97 })
    local cond = function(cap: number): number
        return Draw.cap_size(cap, "condensed")
    end
    UI.text("LEONIDA", x + 18, y + 13, { size = cond(15), face = "condensed", capline = true, tracking = 1.5 })
    UI.text(c.band, x + W - 18, y + 13, { size = cond(15), face = "condensed", capline = true, tracking = 1.5, align = "right" })
    local tx = x + 20
    local ty = y + band_h + 16
    if c.photo then
        local px, py = x + 18, ty
        Draw.rect(px, py, 100, 124, { 201, 194, 178, 1 })
        Draw.shape("circle", px + 30, py + 18, 40, 44, { 143, 135, 120, 1 })
        Draw.round_rect(px + 14, py + 68, 72, 56, 22, { 143, 135, 120, 1 })
        tx = x + 134
    end
    UI.text(c.name, tx, ty, { size = cond(22), face = "condensed", capline = true, color = ink, max_width = x + W - tx - 16 })
    local ly = ty + 36
    local small = Draw.cap_size(13, "plain")
    for _, line in c.lines do
        UI.text(line, tx, ly, { size = small, capline = true, color = ink, max_width = x + W - tx - 16 })
        ly += 25
    end
    local scap = cond(14)
    local sw = Draw.measure(c.stamp, scap, "condensed", 1.2) + 24
    local sx, sy = x + W - sw - 16, y + band_h + body_h - 38
    Draw.rect(sx, sy, sw, 28, if c.stamp_bad then { 166, 45, 45, 1 } else { 59, 122, 54, 1 })
    UI.text(c.stamp, sx + 12, sy + 7, { size = scap, face = "condensed", capline = true, tracking = 1.2 })
    local fy = y + H - foot_h + 12
    UI.text(c.foot_l, x + 18, fy, { size = small, capline = true,
        color = if c.foot_l_bad then { 168, 30, 30, 1 } else ink, face = if c.foot_l_bad then "bold" else "plain" })
    if c.foot_r ~= "" then
        UI.text(c.foot_r, x + W - 18, fy, { size = small, capline = true, color = ink, align = "right" })
    end
end

function V.id_text(r: Record): string
    local lic = if r.license == "None" then "NO LICENSE ON FILE" elseif r.license == "Valid" then "valid"
        else string.upper(r.license)
    local t = string.format("%s, %d, %s. License: %s.", r.name, r.age, r.address, lic)
    if #r.priors > 0 then
        t ..= " Priors: " .. table.concat(r.priors, ", ") .. "."
    else
        t ..= " No priors."
    end
    if r.warrant then
        t ..= " ACTIVE WARRANT: " .. (r.warrant_for or "on file") .. "."
    end
    return t
end

C.QUESTIONS = {
    "Do you know why I stopped you?",
    "Where are you headed?",
    "Have you been drinking tonight?",
    "Anything illegal in the car?",
    "Is this your car?",
}

-- the driver's answer to question `q`
function V.answer(r: Record, kind: any, q: number): string
    local tell = if r.nervous then " (avoids eye contact)" else ""
    if q == 1 then
        if kind.violation and r.honest then
            return "Yeah... the light was already red, sorry officer."
        end
        return pick({ "No idea, officer.", "Was I speeding?", "I didn't do anything wrong." }) .. tell
    elseif q == 2 then
        return pick({ "Just heading home.", "Going to work.", "Picking up a friend.", "Grabbing some food." }) .. tell
    elseif q == 3 then
        if r.bac >= 0.05 then
            local slur = " (slurred speech, smells of alcohol)"
            return (if r.honest then "Just a couple of beers." else "No, nothing, I swear.") .. slur
        elseif r.bac > 0 then
            return "One beer with dinner, hours ago."
        end
        return "No, officer."
    elseif q == 4 then
        local item = r.contraband or r.carry
        if item ~= nil and r.honest then
            return "...there's " .. item.text .. "."
        end
        return "No, nothing." .. tell
    end
    if r.stolen then
        return (if r.honest then "It's... a friend's car." else "Yeah, it's mine.") .. " (cannot name the owner)"
    end
    return "Yes, it's mine."
end

function V.breath_test(r: Record)
    r.breath_tested = true
    local verdict = if r.bac >= C.LEGAL_BAC then "OVER the legal limit" else "under the legal limit"
    V.result("BREATHALYZER", string.format("%.2f %% BAC: %s (%.2f).", r.bac, verdict, C.LEGAL_BAC))
end

function V.frisk(r: Record)
    r.frisked = true
    if r.carry ~= nil then
        V.result("FRISK", "You found " .. r.carry.text .. ".")
    else
        V.result("FRISK", "Nothing on them.")
    end
end

-- ---------------------------------------------------------------------------
-- Vehicle control
-- ---------------------------------------------------------------------------

local function hold_vehicle(veh: string)
    call("VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", veh, 10.0, 5, false, false)
    call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", veh, true)
end

-- engine off + handbrake. NOT SET_VEHICLE_UNDRIVEABLE: the game's AI makes a
-- driver leave an undriveable car and walk off.
local function lock_vehicle(veh: string)
    call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, false, true, true)
    call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", veh, true)
end

-- EXPERIMENTAL (user-approved 2026-12-11): driving AI for stops and pursuits.
-- Research signatures ("corroborated" in VISE 0.4.0 docs, not game-tested):
--   TASK_VEHICLE_DRIVE_TO_COORD      h,h,v3,f32,i32,u64,i32,f32,f32->
--   TASK_VEHICLE_MISSION_PED_TARGET  h,h,h,i32,f32,u32,f32,f32,b->  (mission 8 = flee)
--   TASK_VEHICLE_DRIVE_WANDER        h,h,f32,u32,b->
--   SET_BLOCKING_OF_NON_TEMPORARY_EVENTS / SET_PED_KEEP_TASK  h,b->
-- Each group switches itself off for the session after its first error.
V.ai_off = {} :: { [string]: boolean }

function V.ai(group: string, name: string, sig: string, ...: any): boolean
    if V.ai_off[group] then
        return false
    end
    local ok, err = pcall(vise.native.call, name, sig, ...)
    if not ok then
        V.ai_off[group] = true
        log("driving ai '" .. group .. "' off for this session: " .. name .. ": " .. tostring(err))
    end
    return ok
end

-- the driver ignores honking, crashes, being shot at: stays in the car
function V.keep_driver(drv: string, on: boolean)
    V.ai("keep", "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", drv, on)
    V.ai("keep", "PED::SET_PED_KEEP_TASK", "h,b->", drv, on)
end

-- drive a little ahead and to the right of the lane, then stop there
function V.pull_aside(veh: string, drv: string): boolean
    local x, y, z = pos(veh)
    local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", veh)
    if x == nil or not ok or type(fx) ~= "number" or type(fy) ~= "number" then
        return false
    end
    local ahead = math.clamp(speed(veh) * 2.5, 15, 40)
    local r = C.PULL_ASIDE_RIGHT_M
    -- right of the heading (fx, fy) is (fy, -fx)
    local tx = (x :: number) + fx * ahead + fy * r
    local ty = (y :: number) + fy * ahead - fx * r
    V.keep_driver(drv, true)
    local done = V.ai("pull", "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
        drv, veh, tx, ty, z :: number, 8.0, 1, 0, C.STYLE_NORMAL, 2.5, 12.0)
    log(string.format("pull aside: task %s, target %.1f m ahead, %.1f m right", tostring(done), ahead, r))
    return done
end

-- drive away from the player as fast as the road allows
function V.flee(veh: string, drv: string, me: string): boolean
    V.keep_driver(drv, true)
    local done = V.ai("flee", "TASK::TASK_VEHICLE_MISSION_PED_TARGET", "h,h,h,i32,f32,u32,f32,f32,b->",
        drv, veh, me, 8, C.FLEE_SPEED, C.STYLE_FLEE, 0.0, 0.0, false)
    log("flee task: " .. tostring(done))
    return done
end

V.pending_drive = nil -- { veh, drv, wait }: a reseated driver, driven on shortly

-- every tick
function V.update_drive_on(dt: number)
    local pd = V.pending_drive
    if pd == nil then
        return
    end
    pd.wait -= dt
    if pd.wait > 0 then
        return
    end
    V.pending_drive = nil
    if valid(pd.drv) and valid(pd.veh) and not is_dead(pd.drv) then
        log("order out: driver back in the car: " .. tostring(vehicle_of(pd.drv) == pd.veh))
        V.drive_on(pd.veh, pd.drv)
    end
end

-- hand a released driver back to normal traffic
function V.drive_on(veh: string, drv: string)
    V.keep_driver(drv, false)
    if vehicle_of(drv) == veh then
        V.ai("wander", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", drv, veh, 12.0, C.STYLE_NORMAL, false)
    end
end

local function release_vehicle(veh: string)
    if not valid(veh) then
        return
    end
    call("VEHICLE::SET_VEHICLE_UNDRIVEABLE", "h,b->", veh, false)
    call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", veh, false)
    call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, true, true, false)
end

-- ---------------------------------------------------------------------------
-- Ending a stop
-- ---------------------------------------------------------------------------

local function clear_stop(release: boolean)
    V.card = nil
    local s = stop
    if s == nil then
        return
    end
    remove_blip(s.blip)
    remove_prompt(s.prompt)
    if talk_open then
        if V.stop_page ~= nil then
            V.close_stop_page()
        else
            GameUI.close_menu()
        end
        talk_open = false
    end
    if release then
        release_vehicle(s.vehicle)
        if s.driver_out and valid(s.driver) and valid(s.vehicle) and not is_dead(s.driver) then
            call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.vehicle, 1)
            call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", s.driver, s.vehicle, -1)
            -- the seat change shows a frame or so later: drive on in a second
            V.pending_drive = { veh = s.vehicle, drv = s.driver, wait = 1.0 }
        elseif valid(s.driver) and valid(s.vehicle) and not is_dead(s.driver) then
            V.drive_on(s.vehicle, s.driver)
        end
    end
    stop = nil
    next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
end

-- ---------------------------------------------------------------------------
-- Prisoners
-- ---------------------------------------------------------------------------

-- EXPERIMENTAL: prisoners walk after you and get into your car by themselves.
-- AI task natives are not verified for 1.0.2.1; these two have research
-- signatures ("corroborated"): TASK_GO_TO_ENTITY "h,h,i32,f32,f32->" (ped,
-- target, duration ms or -1, stop distance, speed 1 walk / 2 run) and
-- TASK_ENTER_VEHICLE "h,h,i32,i32,f32,i32->" (ped, car, timeout ms, seat,
-- speed, flags). If either errors, prisoners stand frozen and are seated
-- directly, as before.
V.tasks_broken = false

local function task_call(name: string, sig: string, ...: any): boolean
    if V.tasks_broken then
        return false
    end
    local ok, err = pcall(vise.native.call, name, sig, ...)
    if not ok then
        V.tasks_broken = true
        log("prisoner tasks off for this session: " .. name .. ": " .. tostring(err))
    end
    return ok
end

local function prisoner_follow(p: Prisoner, me: string)
    local d = dist_between(me, p.ped)
    local speed = if d > 8 then 2.0 else 1.0
    task_call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", p.ped, me, -1, 2.0, speed)
end

local function take_into_custody(ped: string, name: string)
    local car = vehicle_of(ped)
    if car ~= nil then
        call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", ped)
    end
    if V.tasks_broken then
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
    end
    local blip = follow_blip(ped, C.COLOR_YELLOW)
    table.insert(prisoners, {
        ped = ped, stage = "cuffed", blip = blip, timer = 0, seat_try = 1, name = name, task_timer = 0,
    })
end

local function free_prisoner(p: Prisoner)
    remove_blip(p.blip)
    if valid(p.ped) then
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p.ped, false)
    end
end

local function book_prisoner(p: Prisoner, by_transport: boolean)
    remove_blip(p.blip)
    if valid(p.ped) then
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p.ped, false)
        call("PED::DELETE_PED", "buf->", handle_buf(p.ped))
    end
    arrests += 1
    vise.storage.set("arrests", arrests)
    if by_transport then
        add_xp(40, p.name .. " picked up by prisoner transport")
    else
        add_xp(80, p.name .. " booked at the station")
    end
end

-- ---------------------------------------------------------------------------
-- Talking to the driver
-- ---------------------------------------------------------------------------

local function finish_with_arrest(s: Stop)
    local r = s.record
    if arrest_justified(r) then
        local bonus = if r.evaded then 40 else 0
        add_xp(100 + bonus, "lawful arrest of " .. r.name)
    else
        add_xp(-50, "wrongful arrest, " .. r.name .. " had done nothing to justify it")
    end
    take_into_custody(s.driver, r.name)
    V.say({ "j_custody", "custody" })
    hint("ARREST", r.name .. " is cuffed and follows you. Get in your car: they get in too. Then drive to the station. Or call transport (" .. ctl("transport") .. ").", 9)
    clear_stop(false)
    -- the car stays where it is; leave it to the game
    call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", handle_buf(s.vehicle))
end

local function finish_with_citation(s: Stop, o: any)
    local r = s.record
    if o.applies(r, s.kind) then
        citations += 1
        vise.storage.set("citations", citations)
        local backed = o.proof == nil or (r :: any)[o.proof] == true
        add_xp(if backed then 50 else 35, string.format("$%d ticket to %s: %s", o.fine, r.name, string.lower(o.text)))
    else
        add_xp(-10, string.format("ticket for %s, %s will contest it", string.lower(o.text), r.name))
    end
    if arrest_justified(r) then
        hint("DISPATCH", "Heads up: " .. r.name .. " should have been arrested.", 6)
    end
    V.radio_clear()
    clear_stop(true)
end

-- Jason clears the stop (10-98)
function V.radio_clear()
    V.say({ "j_clear", V.voice_pick("copy") })
end

local function finish_with_release(s: Stop)
    local r = s.record
    if arrest_justified(r) then
        add_xp(-25, "you let " .. r.name .. " go with a reason to arrest them")
    elseif citation_justified(r, s.kind) then
        add_xp(5, "verbal warning for " .. r.name)
    else
        add_xp(15, "polite stop, " .. r.name .. " was clean")
    end
    V.radio_clear()
    clear_stop(true)
end

-- out of the car and stay out: the driver's old drive task (kept with
-- SET_PED_KEEP_TASK) took them straight back in, so clear it and lock up
function V.order_out(s: Stop)
    call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", s.driver)
    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", s.driver, false, false)
    V.keep_driver(s.driver, true)
    call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.vehicle, 2)
    s.driver_out = true
end

-- a menu to open on the next tick (one menu closes before the next opens)
V.menu_next = nil

local function open_talk_menu()
    local s = stop
    if s == nil or s.stage ~= "stopped" or talk_open then
        return
    end
    if V.use_stop_page and V.open_stop_page(s) then
        return
    end
    local r = s.record
    local rows = {
        "Ask for license and ID",
        "Run the plate",
        "Ask questions",
        "Breathalyzer test",
        { text = "Frisk the driver", enabled = s.driver_out },
        "Search the vehicle",
        { text = "Order out of the vehicle", enabled = not s.driver_out },
        "Issue a citation",
        "Arrest",
        "Let them go",
    }
    local ok, err = GameUI.menu(rows, {
        on_select = function(index: number)
            talk_open = false
            local cur = stop
            if cur == nil or cur ~= s then
                return
            end
            if index == 1 then
                r.checked = true
                hint("DRIVER CHECK", V.id_text(r), 12)
                V.show_license(r)
            elseif index == 2 then
                V.run_plate(r)
            elseif index == 3 then
                V.menu_next = function()
                    V.questions_menu(s)
                end
            elseif index == 4 then
                V.breath_test(r)
            elseif index == 5 then
                V.frisk(r)
            elseif index == 6 then
                r.searched = true
                local c = r.contraband
                if c ~= nil then
                    hint("SEARCH", "You found " .. c.text .. " in the car.", 8)
                else
                    hint("SEARCH", "Nothing illegal in the car.", 6)
                end
            elseif index == 7 then
                V.order_out(s)
                hint("TRAFFIC STOP", r.name .. " steps out of the car.", 5)
            elseif index == 8 then
                V.menu_next = function()
                    V.citation_menu(s)
                end
            elseif index == 9 then
                finish_with_arrest(s)
            elseif index == 10 then
                finish_with_release(s)
            end
        end,
        on_cancel = function()
            talk_open = false
        end,
    })
    if ok then
        talk_open = true
    else
        log("talk menu: " .. tostring(err))
    end
end

-- ---------------------------------------------------------------------------
-- Traffic stop page (UI kit): actions on the left, the driver's record on the
-- right. Fields stay "not checked" until the matching action was used.
-- ---------------------------------------------------------------------------
V.stop_page = nil -- the open page tree (main page), or nil
V.stop_result = nil -- { title, text }: the last answer / finding, shown on the card
V.ui_busy = false -- cached on the tick for the render-thread HUD

C.CARD_RED = { 232, 92, 92, 1 }
C.CARD_AMBER = { 240, 190, 80, 1 }
C.CARD_GREEN = { 140, 210, 140, 1 }

function V.result(title: string, text: string)
    V.stop_result = { title = title, text = text }
    hint(title, text, 8) -- also in the log and as a notice once the page closes
end

-- label, value, colour for each line of the record card
function V.card_lines(r: Record): { { any } }
    local grey = V.UI.look.colors.footer
    local function unknown(label: string): { any }
        return { label, "not checked", grey }
    end
    local lines = {}
    if r.checked then
        table.insert(lines, { "License", string.upper(r.license), if r.license == "Valid" then C.CARD_GREEN else C.CARD_RED })
        table.insert(lines, { "Warrant", if r.warrant then "ACTIVE" else "none", if r.warrant then C.CARD_RED else nil })
        table.insert(lines, { "Priors", if #r.priors > 0 then tostring(#r.priors) .. " on file" else "none",
            if #r.priors > 0 then C.CARD_AMBER else nil })
    else
        table.insert(lines, unknown("License"))
        table.insert(lines, unknown("Warrant"))
        table.insert(lines, unknown("Priors"))
    end
    if r.plate_run then
        table.insert(lines, { "Registration", string.upper(r.registration), if r.registration == "Valid" then nil else C.CARD_AMBER })
        table.insert(lines, { "Insurance", if r.insurance == "Valid" then "VALID" else "NONE", if r.insurance == "Valid" then nil else C.CARD_AMBER })
        table.insert(lines, { "Vehicle", if r.stolen then "REPORTED STOLEN" else "not stolen", if r.stolen then C.CARD_RED else nil })
    else
        table.insert(lines, unknown("Registration"))
        table.insert(lines, unknown("Insurance"))
        table.insert(lines, unknown("Vehicle"))
    end
    if r.breath_tested then
        table.insert(lines, { "BAC", string.format("%.2f %%", r.bac), if r.dui then C.CARD_RED else C.CARD_GREEN })
    else
        table.insert(lines, { "BAC", "not tested", grey })
    end
    if r.frisked then
        table.insert(lines, { "Frisk", if r.carry ~= nil then "FOUND ITEM" else "nothing", if r.carry ~= nil then C.CARD_RED else nil })
    else
        table.insert(lines, { "Frisk", "not done", grey })
    end
    if r.searched then
        table.insert(lines, { "Car search", if r.contraband ~= nil then "FOUND ITEM" else "nothing",
            if r.contraband ~= nil then C.CARD_RED else nil })
    else
        table.insert(lines, { "Car search", "not done", grey })
    end
    return lines
end

-- draws the record card on the right of the screen (inside the kit's frame)
function V.draw_card(s: Stop)
    local UI = V.UI
    local Draw, Look, Parts = UI.draw, UI.look, UI.parts
    local r = s.record
    local P = Look.pause
    local w = 600
    local x = Draw.width() - w - 70
    local y = 120
    local pad = 28
    local pitch = 40
    local lines = V.card_lines(r)
    local res = V.stop_result
    local body_size = Draw.cap_size(P.text_cap * 0.85, "plain")
    local res_h = 0
    if res ~= nil then
        local _, th = Draw.text(res.text, 0, 0, { size = body_size, wrap = w - pad * 2, measure = true })
        res_h = 70 + th
    end
    local h = pad + 74 + #lines * pitch + 16 + res_h + pad
    Draw.rect(x, y, w, h, Look.colors.panel)
    Draw.rect(x, y, w, 4, Look.colors.pink)
    local cy = y + pad
    Parts.heading(r.name, x + pad, cy, P.text_cap * 1.3)
    Draw.text(string.format("%d  ·  %s  ·  TAG %s", r.age, string.upper(r.address), r.plate), x + pad, cy + 40,
        { size = body_size, color = Look.colors.footer, capline = true })
    cy += 74
    local row_size = Draw.cap_size(P.text_cap, "plain")
    for _, ln in lines do
        Draw.rect(x + pad, cy + pitch - 8, w - pad * 2, 1.5, Look.colors.divider)
        Draw.text(ln[1], x + pad, cy + 8, { size = row_size, color = Look.colors.footer, capline = true })
        Draw.text(ln[2], x + w - pad, cy + 8, { size = row_size, color = ln[3] or Look.colors.text, capline = true,
            align = "right", face = if ln[3] ~= nil then "bold" else "plain" })
        cy += pitch
    end
    if res ~= nil then
        cy += 24
        Parts.heading(res.title, x + pad, cy, P.text_cap)
        Draw.text(res.text, x + pad, cy + 38, { size = body_size, color = Look.colors.text, wrap = w - pad * 2 })
    end
end

-- a kit page that also draws the card
function V.with_card(page: any, s: Stop): any
    local base = page.draw
    page.draw = function(self_: any, on_top: boolean?)
        base(self_, on_top)
        if stop == s then
            local ok, err = pcall(V.draw_card, s)
            if not ok and not V.card_failed then
                V.card_failed = true
                log("stop card: " .. tostring(err))
            end
        end
    end
    return page
end

function V.close_stop_page()
    if V.stop_page ~= nil and V.UI ~= nil then
        V.UI.close_all()
    end
    V.stop_page = nil
    talk_open = false
end

-- the rows of the main page (rebuilt after every action: badges, locks)
function V.stop_rows(s: Stop, questions: any, tickets: any): { any }
    local UI = V.UI
    local r = s.record
    local function act(label: string, fn: () -> (), opts: { [string]: any }?): { [string]: any }
        return UI.action(label, function()
            if stop ~= s then
                V.close_stop_page()
                return
            end
            fn()
            if V.stop_page ~= nil and stop == s then
                V.stop_page:set_rows(V.stop_rows(s, questions, tickets))
            end
        end, opts)
    end
    local function done(flag: boolean): { [string]: any }?
        return if flag then { badge = "Done" } else nil
    end
    return {
        act("Ask for license and ID", function()
            r.checked = true
            V.result("DRIVER CHECK", V.id_text(r))
        end, done(r.checked)),
        act("Run the plate", function()
            r.plate_run = true
            V.result("PLATE CHECK", V.plate_text(r))
        end, done(r.plate_run)),
        UI.submenu("Ask questions", questions),
        act("Breathalyzer test", function()
            V.breath_test(r)
        end, done(r.breath_tested)),
        act("Frisk the driver", function()
            V.frisk(r)
        end, { disabled = not s.driver_out, badge = if r.frisked then "Done" elseif not s.driver_out then "Order out first" else nil }),
        act("Search the vehicle", function()
            r.searched = true
            local c = r.contraband
            V.result("SEARCH", if c ~= nil then "You found " .. c.text .. " in the car." else "Nothing illegal in the car.")
        end, done(r.searched)),
        act("Order out of the vehicle", function()
            V.order_out(s)
            V.result("TRAFFIC STOP", r.name .. " steps out of the car.")
        end, { disabled = s.driver_out, badge = if s.driver_out then "Done" else nil }),
        UI.submenu("Issue a citation", tickets),
        UI.action("Arrest", function()
            V.close_stop_page()
            if stop == s then
                finish_with_arrest(s)
            end
        end),
        UI.action("Let them go", function()
            V.close_stop_page()
            if stop == s then
                finish_with_release(s)
            end
        end),
    }
end

-- opens the stop page (kit); false when the kit is missing or failed
function V.open_stop_page(s: Stop): boolean
    local UI = V.UI
    if UI == nil then
        return false
    end
    local r = s.record
    local ok, err = pcall(function()
        local qrows = {}
        for i, q in C.QUESTIONS do
            table.insert(qrows, UI.action(q, function()
                if stop == s then
                    V.result(string.upper(r.name), V.answer(r, s.kind, i))
                end
            end))
        end
        local questions = V.with_card(UI.menu("Questions", qrows), s)
        local trows = {}
        for _, o in C.OFFENSES do
            table.insert(trows, UI.action(o.text, function()
                V.close_stop_page()
                if stop == s then
                    finish_with_citation(s, o)
                end
            end, { badge = string.format("$%d", o.fine) }))
        end
        local tickets = V.with_card(UI.menu("Citation", trows), s)
        local area = V.voice_place_name()
        local page = UI.menu("Traffic stop", {}, {
            footer = string.upper(area) .. "  ·  TAG " .. r.plate,
            on_close = function()
                -- B on the main page: the whole page closes
                if V.stop_page ~= nil and not UI.is_open(V.stop_page) then
                    V.stop_page = nil
                    talk_open = false
                end
            end,
        })
        page:set_rows(V.stop_rows(s, questions, tickets))
        V.with_card(page, s)
        V.stop_page = page
        V.stop_result = nil
        page:open()
    end)
    if not ok then
        log("stop page failed, plain menu instead: " .. tostring(err))
        V.UI = nil
        V.stop_page = nil
        return false
    end
    talk_open = true
    return true
end

-- ---------------------------------------------------------------------------
-- Patrol HUD, layout A (user pick 2026-12-11): no boxes, the game's own
-- condensed capitals over a soft dark blur. Top left: duty block; bottom
-- centre: the newest message. Drawn by the UI kit on the tick (V.kit_hud),
-- in the game's font. Our own overlay fonts (vise.ui.load_font) are NOT used:
-- in game they drew as blue/white blocks (2026-12-11).
-- ---------------------------------------------------------------------------
C.HUD_BLUE = { 84, 136, 255, 1 }
C.HUD_RED = { 255, 110, 110, 1 }
C.HUD_GREY = { 200, 206, 218, 1 }
V.hud_failed = false
V.kit_hud_on = false

function V.draw_hud_a()
    local UI = V.UI
    local Draw = UI.draw
    local white = UI.look.colors.text
    local function cond(cap: number): number
        return Draw.cap_size(cap, "condensed")
    end
    local h = V.hud
    local compact = V.card ~= nil -- the card needs the sprites: short block during a stop
    if h ~= nil and show_hud then
        local z = 0.75 -- the block's scale (user: a bit too big at 1.0)
        local x, y = 56, 180
        local bh = (if compact then 150 else 230 + (if h.call ~= nil then 30 else 0) + (if h.prisoners > 0 then 30 else 0)) * z
        Draw.shape("soft", x - 120, y - 56, 720, bh + 112, { 0, 0, 0, 0.55 })
        Draw.rect(x, y, 5, 58 * z, if h.alert then C.HUD_RED else C.HUD_BLUE)
        local tx = x + 18
        UI.text("ON DUTY", tx, y, { size = cond(34 * z), face = "condensed", capline = true, tracking = 1.2 })
        UI.text(string.upper(h.rank) .. "  ·  " .. (h.area or "LEONIDA"), tx, y + 46 * z,
            { size = cond(13 * z), face = "condensed", capline = true, tracking = 1.6, color = C.HUD_GREY })
        local ly = y + 82 * z
        if not compact then
            local frac = if h.next_xp ~= nil and h.next_xp > 0 then math.clamp(h.xp / h.next_xp, 0, 1) else 1
            Draw.rect(tx, ly, 320 * z, 4, { 255, 255, 255, 0.22 })
            Draw.rect(tx, ly, 320 * z * frac, 4, white)
            UI.text(if h.next_xp ~= nil then string.format("%d / %d XP", h.xp, h.next_xp) else string.format("%d XP", h.xp),
                tx + 336 * z, ly - 3, { size = cond(12 * z), face = "condensed", capline = true, tracking = 1.2, color = C.HUD_GREY })
            local sx = tx
            local sy = ly + 26 * z
            for _, st in { { h.arrests, "ARRESTS" }, { h.citations, "CITATIONS" }, { h.pursuits, "PURSUITS" } } do
                local num = tostring(st[1])
                UI.text(num, sx, sy, { size = cond(24 * z), face = "condensed", capline = true })
                local nw = Draw.measure(num, cond(24 * z), "condensed")
                UI.text(st[2], sx + nw + 7, sy + 11 * z, { size = cond(12 * z), face = "condensed", capline = true, tracking = 1.4, color = C.HUD_GREY })
                sx += nw + 7 + Draw.measure(st[2], cond(12 * z), "condensed", 1.4) + 22
            end
            ly = sy + 50 * z
        end
        if h.call ~= nil then
            UI.text(h.call, tx, ly, { size = cond(17 * z), face = "condensed", capline = true, tracking = 1.2,
                color = if h.alert then C.HUD_RED else white })
            ly += 30 * z
        end
        UI.text(h.status, tx, ly, { size = Draw.cap_size(14 * z, "plain"), capline = true, max_width = 520 })
        if h.prisoners > 0 and not compact then
            ly += 30 * z
            UI.text(string.format("Prisoners in custody: %d", h.prisoners), tx, ly,
                { size = Draw.cap_size(14 * z, "plain"), capline = true, color = C.HUD_GREY })
        end
    end

    -- newest message, bottom centre
    local t = toasts[1]
    if t ~= nil and t.expires > clock_s then
        local kicker, head = string.match(t.title, "^(%u[%u ]*):%s*(.+)$")
        if kicker == nil then
            kicker, head = "LEONIDA PATROL", t.title
        end
        local red = kicker == "DISPATCH" or kicker == "PURSUIT" or string.find(head, "PURSUIT") ~= nil
        local al = math.clamp((t.expires - clock_s) / 0.4, 0, 1)
        local bsize = Draw.cap_size(15, "plain")
        local wrap_w = 900
        local lines = {}
        local line = ""
        for word in string.gmatch(table.concat(t.lines, " "), "%S+") do
            local try = if line == "" then word else line .. " " .. word
            if line ~= "" and Draw.measure(try, bsize, "plain") > wrap_w then
                table.insert(lines, line)
                line = word
            else
                line = try
            end
        end
        if line ~= "" then
            table.insert(lines, line)
        end
        local cx = Draw.width() / 2
        local step = 30
        local top = Draw.height() - 200 - #lines * step
        Draw.set_alpha(al)
        Draw.shape("soft", cx - 760, top - 70, 1520, 190 + #lines * step, { 0, 0, 0, 0.6 })
        UI.text(kicker, cx, top, { size = cond(13), face = "condensed", capline = true, tracking = 2.6, align = "center",
            color = if red then C.HUD_RED else C.HUD_BLUE })
        UI.text(string.upper(head), cx, top + 26, { size = cond(32), face = "condensed", capline = true, tracking = 1,
            align = "center" })
        for i, ln in lines do
            UI.text(ln, cx, top + 76 + (i - 1) * step, { size = bsize, capline = true, align = "center", color = C.HUD_GREY })
        end
        Draw.set_alpha(1)
    end
end

-- runs inside V.UI.tick (registered once); nothing on loading screens / fades
function V.kit_hud(_dt: number)
    if V.UI == nil or V.hud_failed or V.UI.busy() or V.screen_shown == false then
        return
    end
    local ok, err = pcall(function()
        V.draw_doc()
        V.draw_hud_a()
    end)
    if not ok then
        V.UI.draw.set_alpha(1)
        V.hud_failed = true
        log("game-look HUD failed, old boxes from now on: " .. tostring(err))
    end
end

-- back to the main talk menu after a sub menu
function V.back_to_talk()
    V.menu_next = function()
        open_talk_menu()
    end
end

function V.questions_menu(s: Stop)
    if stop ~= s or talk_open then
        return
    end
    local rows: { any } = table.clone(C.QUESTIONS)
    table.insert(rows, "Back")
    local ok, err = GameUI.menu(rows, {
        on_select = function(index: number)
            talk_open = false
            if stop ~= s then
                return
            end
            if index <= #C.QUESTIONS then
                hint(string.upper(s.record.name), V.answer(s.record, s.kind, index), 7)
                V.menu_next = function()
                    V.questions_menu(s)
                end
            else
                V.back_to_talk()
            end
        end,
        on_cancel = function()
            talk_open = false
            V.back_to_talk()
        end,
    })
    if ok then
        talk_open = true
    else
        log("questions menu: " .. tostring(err))
    end
end

function V.citation_menu(s: Stop)
    if stop ~= s or talk_open then
        return
    end
    local rows: { any } = {}
    for _, o in C.OFFENSES do
        table.insert(rows, string.format("%s  ($%d)", o.text, o.fine))
    end
    table.insert(rows, "Back")
    local ok, err = GameUI.menu(rows, {
        on_select = function(index: number)
            talk_open = false
            if stop ~= s then
                return
            end
            local o = C.OFFENSES[index]
            if o ~= nil then
                finish_with_citation(s, o)
            else
                V.back_to_talk()
            end
        end,
        on_cancel = function()
            talk_open = false
            V.back_to_talk()
        end,
    })
    if ok then
        talk_open = true
    else
        log("citation menu: " .. tostring(err))
    end
end

-- ---------------------------------------------------------------------------
-- Starting stops and pursuits
-- ---------------------------------------------------------------------------

C.SELF_STOP = { id = "self", title = "Traffic stop", flee = 0.1, warrant = 0.08, contraband = 0.2 }

local function begin_stop(kind: any, veh: string, drv: string, stage: string)
    local blip = follow_blip(veh, C.COLOR_RED)
    stop = {
        kind = kind, stage = stage, vehicle = veh, driver = drv,
        record = make_record(kind), blip = blip, prompt = nil,
        timer = 0, lost_timer = 0, boxed_timer = 0, driver_out = false,
        ai_ok = false, ai_timer = 0, held = false,
    }
end

local function start_pursuit(s: Stop, me: string)
    s.stage = "pursuit"
    s.record.evaded = true
    s.timer = 0
    s.ai_timer = 0
    s.ai_ok = V.flee(s.vehicle, s.driver, me)
    if not s.kind.start_pursuit then -- a stop that turned into a chase: Jason calls it
        V.say({ "j_pursuit", "j_place_" .. V.area_of(me), "j_end", "pursuit" })
    end
    hint("PURSUIT", "The suspect is fleeing! Ram the car until it is disabled, or box it in.", 8)
end

local function try_pull_over(me: string)
    local s = stop
    log("pull over pressed; stage " .. (if s ~= nil then s.stage else "none"))
    if s == nil then
        return
    end
    if s.stage == "pursuit" then
        hint("PURSUIT", "The suspect is fleeing: ram or box in the car to stop it.", 4)
        return
    end
    if s.stage ~= "locate" then
        hint("TRAFFIC STOP", "This car is already stopped. Walk up to the driver.", 4)
        return
    end
    if dist_between(me, s.vehicle) > C.PULLOVER_RANGE_M then
        hint("TRAFFIC STOP", string.format("Get within %d m of the suspect car first.", C.PULLOVER_RANGE_M), 4)
        return
    end
    if rand() < (s.kind.flee or 0) then
        start_pursuit(s, me)
    else
        s.stage = "halting"
        s.timer = 0
        s.ai_ok = V.pull_aside(s.vehicle, s.driver)
        s.held = false
        if not s.ai_ok then
            hold_vehicle(s.vehicle)
            s.held = true
        end
        hint("TRAFFIC STOP", "The driver is pulling over.", 4)
        V.run_plate(s.record)
        V.radio_stop(s.record)
    end
end

local function self_initiated_stop(me: string)
    if stop ~= nil then
        try_pull_over(me)
        return
    end
    if search ~= nil then
        return -- a search is already running
    end
    if not start_search(me, "ahead", C.SELF_STOP) then
        hint("TRAFFIC STOP", "Traffic stops are unavailable right now.", 4)
    end
end

local function accept_offer(me: string)
    local kind = offer
    if kind == nil or search ~= nil then
        return
    end
    offer = nil
    if not start_search(me, "callout", kind) then
        hint("DISPATCH", "Dispatch cannot locate suspects right now.", 5)
        next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
        return
    end
    hint("DISPATCH", "Responding. Dispatch is locating the suspect...", 3)
    V.say({ "j_enroute" })
end

-- called every tick: finishes a running search and starts the stop
local function update_search(me: string)
    if search == nil or not step_search(me) then
        return
    end
    local s = search :: Search
    log(string.format("search %s flags %s: %d hits, %d people, %d in cars, %d drivers, suspect %s",
        s.mode, tflags_text(s.flags), s.hits, s.people, s.in_cars, s.drivers, if s.best_veh ~= nil then "yes" else "no"))
    -- nobody found with these flags: try the next set (until one has worked once)
    if s.best_veh == nil and not V.traffic_flags_known and s.probe < 31 then
        s.probe += 1
        s.flags = mask_flags(s.probe)
        s.index, s.hits, s.people, s.in_cars, s.drivers, s.seen = 1, 0, 0, 0, 0, {}
        return
    end
    search = nil
    if s.best_veh ~= nil and not V.traffic_flags_known then
        V.traffic_flags, V.traffic_flags_known = s.flags, true
        vise.storage.set("traffic_ped_flags", s.flags)
        log("traffic search: using flags " .. tflags_text(s.flags) .. " from now on")
    end
    local veh, drv = s.best_veh, s.best_drv
    if s.mode == "ahead" then
        if veh == nil or drv == nil then
            hint("TRAFFIC STOP", "No car with a driver right in front of you.", 4)
            return
        end
        begin_stop(C.SELF_STOP, veh, drv, "locate")
        try_pull_over(me)
        return
    end
    local kind = s.kind
    if veh == nil or drv == nil then
        hint("DISPATCH", "Dispatch lost track of the suspect. Stand by for the next call.", 6)
        next_callout = rand_int(20, 40)
        return
    end
    begin_stop(kind, veh, drv, "locate")
    V.say({ V.voice_pick("accept") }, true) -- "suspect is marked on your map": only now it is
    local st = stop :: Stop
    if kind.start_pursuit then
        start_pursuit(st, me)
    else
        hint(string.upper(kind.title), "Suspect car marked in red on your map. Get close and press " .. ctl("stop") .. " to pull it over.", 9)
    end
end

-- ---------------------------------------------------------------------------
-- Emergency lights and siren (separately)
-- ---------------------------------------------------------------------------

-- The game ties the siren sound to the light bar: SET_VEHICLE_SIREN turns both
-- on, SET_VEHICLE_HAS_MUTED_SIRENS silences the sound and keeps the lights.
-- Signatures as vise-menu 0.3.2 calls them (natives.hpp: Vehicle, bool).
V.siren_sound = false -- the player's choice, kept across cars
V.siren_check_timer = -1.0 -- one more read-back a second later
V.siren_check_veh = nil
V.mute_veh = nil -- car whose siren is kept muted (lights only)
V.mute_timer = 0.0
-- the game turns the light bar off when the player gets out; keep it on
-- (siren muted while nobody is inside, the player's choice back on return)
V.lights_veh = nil -- car whose lights the player switched on
V.lights_left = false -- player is out of that car
V.lights_tries = 0
V.lights_timer = 0.0
C.LIGHTS_KEEP_M = 250

-- every 0.5 s while on duty
function V.keep_lights(me: string)
    local veh = V.lights_veh
    if veh == nil then
        return
    end
    if not valid(veh) or dist_between(me, veh) > C.LIGHTS_KEEP_M then
        V.lights_veh = nil
        return
    end
    if vehicle_of(me) == veh then
        if V.lights_left then
            V.lights_left = false
            local ok, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
            if ok and on == true then
                call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", veh, not V.siren_sound)
                V.mute_veh = if V.siren_sound then nil else veh
            else
                V.lights_veh = nil -- the player switched them off on the way in
            end
        end
        return
    end
    if not V.lights_left then
        V.lights_left, V.lights_tries = true, 0
    end
    call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", veh, true)
    local ok, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
    if ok and on ~= true then
        if V.lights_tries >= 4 then
            log("lights: game keeps switching them off, giving up")
            V.lights_veh = nil
            return
        end
        V.lights_tries += 1
        call("VEHICLE::SET_VEHICLE_SIREN", "h,b->", veh, true) -- toggle: back on
        log("lights: back on after the player got out")
    end
end

-- L3 in a car: once = lights only (or all off when on), twice = lights + siren
-- (or siren off when it is on). On foot L3 stays the game's.
C.DOUBLE_TAP_S = 0.35
V.l3_taps = 0
V.l3_timer = 0.0

-- `taps` (L3) sets a state; else lights_key / siren_key toggle
local function toggle_emergency(me: string, lights_key: boolean, siren_key: boolean, taps: number?)
    local veh = vehicle_of(me)
    if veh == nil then
        hint("PATROL", "Get in a police car first.", 3)
        return
    end
    local ok, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
    local lights_on = ok and on == true
    -- L3 in a police car is the game's own light bar button: each press has
    -- already flipped the lights by now. Undo that in our view of "before".
    if taps ~= nil and taps % 2 == 1 then
        lights_on = not lights_on
    end
    local now_on = ok and on == true -- what the car shows right now
    if taps == 1 then
        if lights_on then
            lights_on, V.siren_sound = false, false
        else
            lights_on, V.siren_sound = true, false
        end
    elseif taps ~= nil and taps >= 2 then
        if lights_on and V.siren_sound then
            V.siren_sound = false -- siren off, lights stay
        else
            lights_on, V.siren_sound = true, true
        end
    end
    if lights_key then
        lights_on = not lights_on
    end
    if siren_key then
        V.siren_sound = not V.siren_sound
        if V.siren_sound then
            lights_on = true -- a siren without lights is not a thing
        end
    end
    -- vise-menu's toggle (only SET_VEHICLE_SIREN, unmuted) works in game; muting
    -- first left the car dark. So: unmute, switch, and mute only afterwards.
    local function says(): string
        local ok_l, now_l = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
        local ok_a, now_a = call("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON", "h->b", veh)
        return string.format("lights=%s sound=%s", if ok_l then tostring(now_l) else "?", if ok_a then tostring(now_a) else "?")
    end
    -- mute first when only the lights are wanted (and again after the switch)
    call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", veh, lights_on and not V.siren_sound)
    -- In game 2026-12-11 SET_VEHICLE_SIREN turned out to be a TOGGLE: every call
    -- flips the light bar whatever bool it gets (once per frame; a second call in
    -- the same frame does nothing). IS_VEHICLE_SIREN_ON matches the screen. So
    -- call it only when the car is not already in the wanted state.
    local after_switch = "unchanged"
    if now_on ~= lights_on then
        call("VEHICLE::SET_VEHICLE_SIREN", "h,b->", veh, lights_on)
        after_switch = says()
    end
    local after_mute = "-"
    if lights_on and not V.siren_sound then
        call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", veh, true)
        after_mute = says()
    end
    log(string.format("siren: asked lights=%s sound=%s; after switch %s; after mute %s",
        tostring(lights_on), tostring(V.siren_sound), after_switch, after_mute))
    V.siren_check_timer = 1.0
    V.siren_check_veh = veh
    V.mute_veh = if lights_on and not V.siren_sound then veh else nil
    V.mute_timer = 1.0
    V.lights_veh = if lights_on then veh else nil
    V.lights_left, V.lights_tries = false, 0
    if lights_on then
        V.learn_car(veh) -- a car with a light bar is a police car
    end
    local text = if not lights_on then "Lights off." elseif V.siren_sound then "Lights and siren on." else "Lights on, siren off."
    hint("PATROL", text, 2)
end

-- ---------------------------------------------------------------------------
-- EXPERIMENTAL: become an officer standing at the station
-- ---------------------------------------------------------------------------

-- On going on duty the player takes over the nearest police officer on foot
-- (PLAYER::_CHANGE_PLAYER_TO_PED, the call VISE's protagonist_switcher example
-- makes: "i32,h,b,b,b->b", 0, ped, false, false, false). Jason is made a
-- mission entity so the game keeps him, and on going off duty (or when the
-- script unloads) the player switches back to him.
-- Not verified for 1.0.2.1: PED::GET_CLOSEST_PED's arguments (research note
-- "v3,f32,b,b,u64,b,b,b,b->b"; the u64 is taken as the out-pointer for the
-- ped) and PED::_IS_PED_A_COP ("h->b"). Off by default; F4 menu toggle.
V.morph_enabled = vise.storage.get("morph_on_duty") == true
V.morph_broken = false -- set once a call errors; the feature then stays off
V.story_ped = nil -- the character the player was before the morph
V.post_morph_timer = -1.0 -- seconds until the new body gets the duty kit
V.closest_buf = buffer.create(16)

-- GET_CLOSEST_PED's last argument is most likely the ped type filter (as in
-- earlier games: -1 any, 6 cop), not a bool; passing false (0) asked for player
-- types only. We try the cop type, then any type, and log what each returns.
C.PED_TYPE_VARIANTS = { 6, -1 }
C.COP_GROUP = vise.joaat("COP")

-- GET_CLOSEST_PED's five bool flags are not documented. The first set found
-- walking officers but not officers busy in a scenario (phone, notepad), so a
-- failed search tries every combination once and remembers the one that finds
-- an officer (storage "closest_ped_flags").
type PedFlags = { boolean }
C.DEFAULT_PED_FLAGS = { true, false, false, false, true } -- "10001": found 7 people in game; "11010" found only the player
V.saved_flags = vise.storage.get("closest_ped_flags")
V.ped_flags = C.DEFAULT_PED_FLAGS
if type(V.saved_flags) == "table" and #V.saved_flags == 5 then
    V.ped_flags = V.saved_flags :: any
end

local function flags_text(f: PedFlags): string
    local t = {}
    for _, v in f do
        table.insert(t, if v then "1" else "0")
    end
    return table.concat(t)
end

local function closest_ped_at(x: number, y: number, z: number, radius: number, ped_type: number, flags: PedFlags?): string?
    local f = flags or V.ped_flags
    buffer.fill(V.closest_buf, 0, 0)
    local ok, found = pcall(vise.native.call, "PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,i32->b",
        x, y, z, radius, f[1], f[2], V.closest_buf, f[3], f[4], f[5], ped_type)
    if not ok then
        V.morph_broken = true
        log("morph: GET_CLOSEST_PED failed, morph off for this session: " .. tostring(found))
        return nil
    end
    if found ~= true then
        return nil
    end
    local h = buffer.readstring(V.closest_buf, 0, 16)
    return if valid(h) then h else nil
end

-- is this ped police? asks the game two ways and logs both
local function is_cop(ped: string): boolean
    local ok_c, cop = pcall(vise.native.call, "PED::_IS_PED_A_COP", "h->b", ped)
    local ok_g, group = pcall(vise.native.call, "PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32", ped)
    local ok_m, model = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
    local group_u32 = if ok_g and type(group) == "number" then group % 0x100000000 else -1
    log(string.format("morph: ped model %s, is_cop %s, group 0x%08X (COP is 0x%08X)",
        if ok_m then tostring(model) else "?", if ok_c then tostring(cop) else "error",
        group_u32, C.COP_GROUP % 0x100000000))
    return (ok_c and cop == true) or group_u32 == C.COP_GROUP % 0x100000000
end

-- the nearest officer on foot within about 50 m
local function officer_spots(rings: { number }): { { number } }
    -- GET_CLOSEST_PED gives one ped per query, and near the player that ped is
    -- the player. So every query circle sits on a ring around the player and is
    -- smaller than the ring: the player is never inside it.
    local spots = {}
    for _, ring in rings do
        local rr = math.max(1.5, ring * 0.45)
        local n = math.max(6, math.ceil(2 * math.pi * ring / (1.6 * rr)))
        for i = 0, n - 1 do
            local a = (i + 0.5 * (ring % 2)) / n * math.pi * 2
            table.insert(spots, { math.cos(a) * ring, math.sin(a) * ring, rr })
        end
    end
    return spots
end

-- one pass over the spots; returns the nearest officer, people seen, hits
local function scan_officers(me: string, px: number, py: number, pz: number, spots: { { number } },
    ped_type: number, flags: PedFlags, seen: { [string]: boolean }, quiet: boolean): (string?, number, number)
    local best, best_d = nil, math.huge
    local people, hits = 0, 0
    for _, spot in spots do
        local ped = closest_ped_at(px + spot[1], py + spot[2], pz, spot[3], ped_type, flags)
        if V.morph_broken then
            return nil, people, hits
        end
        if ped ~= nil then
            hits += 1
        end
        if ped ~= nil and ped ~= me and dist_between(me, ped) > 1.0 then
            if not seen[ped] then
                seen[ped] = true
                people += 1
                if not is_dead(ped) and vehicle_of(ped) == nil and (if quiet then is_cop_quiet(ped) else is_cop(ped))
                    and (V.officer_filter == nil or V.officer_filter(ped)) then
                    local d = dist_between(me, ped)
                    if d < best_d then
                        best, best_d = ped, d
                    end
                end
            end
        end
    end
    return best, people, hits
end

-- the nearest officer on foot within about 50 m
local function find_officer(me: string): string?
    local px, py, pz = pos(me)
    if px == nil then
        return nil
    end
    local x, y, z = px :: number, py :: number, pz :: number
    local spots = officer_spots({ 3.5, 7, 11, 16, 22, 30, 40, 50 })
    local seen: { [string]: boolean } = {}
    for _, ped_type in C.PED_TYPE_VARIANTS do
        local best, people, hits = scan_officers(me, x, y, z, spots, ped_type, V.ped_flags, seen, false)
        log(string.format("morph: flags %s type %d -> %d hits, %d people", flags_text(V.ped_flags), ped_type, hits, people))
        if best ~= nil then
            return best
        end
        if V.morph_broken then
            return nil
        end
    end
    if V.officer_filter ~= nil then
        return nil -- the uniform search retries later; skip the costly flag probe
    end
    -- nothing: try every flag combination close by and keep the one that works
    local near = officer_spots({ 3.5, 7, 11 })
    for mask = 0, 31 do
        local f: PedFlags = {}
        for bit = 0, 4 do
            table.insert(f, (mask // (2 ^ bit)) % 2 == 1)
        end
        local best, people, hits = scan_officers(me, x, y, z, near, -1, f, {}, true)
        if V.morph_broken then
            return nil
        end
        if hits > 0 then
            log(string.format("morph: flags %s -> %d hits, %d people, officer %s", flags_text(f), hits, people,
                if best ~= nil then "yes" else "no"))
        end
        if best ~= nil then
            V.ped_flags = f
            vise.storage.set("closest_ped_flags", f)
            log("morph: using flags " .. flags_text(f) .. " from now on")
            return best
        end
    end
    log("morph: no flag combination found an officer")
    return nil
end

local function switch_player_to(ped: string): boolean
    local ok, swapped = pcall(vise.native.call, "PLAYER::_CHANGE_PLAYER_TO_PED", "i32,h,b,b,b->b", 0, ped, false, false, false)
    log("morph: switch " .. (if ok then tostring(swapped) else "error " .. tostring(swapped)))
    if not ok then
        V.morph_broken = true
    end
    return ok and swapped == true
end

-- returns true when the player is now the officer
local function become_officer(me: string): boolean
    if not V.morph_enabled or V.morph_broken or V.story_ped ~= nil or V.resuming then
        return false
    end
    local cop = find_officer(me)
    if cop == nil then
        hint("PATROL", "No officer on foot within 50 m to take over. You stay yourself.", 5)
        return false
    end
    -- keep both bodies: the game must not clean up Jason while we are the officer
    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", me, true, true)
    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", cop, true, true)
    if not switch_player_to(cop) then
        hint("PATROL", "The game refused the switch. You stay yourself.", 5)
        return false
    end
    V.story_ped = me
    V.post_morph_timer = 0.5 -- do not touch the new body on the switch tick
    hint("PATROL", "You are now the officer. Do not save the game until you go off duty.", 8)
    return true
end

-- While the player is the officer the game parks the left-behind story
-- character in a safehouse (the motel). So before switching back we bring him
-- to the officer's spot, wait a few ticks (as vise-menu does: 3), then switch.
V.return_ped = nil
V.return_ticks = 0

local function bring_story_character(back: string, me: string)
    local x, y, z = pos(me)
    if x == nil then
        return
    end
    local ok_h, hdg = call("ENTITY::GET_ENTITY_HEADING", "h->f32", me)
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", back, false)
    call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", back, true, true, false)
    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", back, false, false)
    call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", back, x, y, (z :: number) + 0.05, false, false, false, 0.0)
    if ok_h and type(hdg) == "number" then
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", back, hdg)
    end
    log(string.format("morph: brought the story character to (%.1f, %.1f)", x :: number, y :: number))
end

-- back to the story character. `now` = this tick (script unload), else in 3 ticks
local function become_story_character(now: boolean?)
    local back = V.story_ped
    if back == nil then
        return
    end
    V.story_ped = nil
    V.post_morph_timer = -1
    if not valid(back) then
        log("morph: the story character is gone; staying as the officer")
        hint("PATROL", "Could not find your character to switch back to. Reload your last save.", 10)
        return
    end
    local me = player_ped()
    if me ~= nil then
        bring_story_character(back, me)
    end
    if now then
        if not switch_player_to(back) then
            hint("PATROL", "Switching back failed. Reload your last save before saving.", 10)
        end
        return
    end
    V.return_ped = back
    V.return_ticks = 3
end

-- runs every tick: finishes a delayed switch back
local function update_return()
    if V.return_ped == nil then
        return
    end
    V.return_ticks -= 1
    if V.return_ticks > 0 then
        return
    end
    local back = V.return_ped :: string
    V.return_ped = nil
    if not valid(back) or not switch_player_to(back) then
        hint("PATROL", "Switching back failed. Reload your last save before saving.", 10)
        return
    end
    -- the story character was flagged on the way in; off duty he is a normal target again
    if not on_duty then
        call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", back, false)
    end
end

-- ---------------------------------------------------------------------------
-- Duty
-- ---------------------------------------------------------------------------

-- The duty kit: full health, body armour on all 6 zones, a full magazine.
-- Luau cannot hand out weapons (vise-menu does); the uniform is below (0.4.0).
C.ARMOUR_PER_ZONE = 100.0

local function issue_duty_kit(me: string)
    local ok_max, max_hp = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", me)
    if ok_max and type(max_hp) == "number" and max_hp > 0 then
        call("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", me, max_hp,
            "0x0000000000000000", "0x0000000000000000", false, false)
    end
    for zone = 0, 5 do
        call("PED::_FORCE_SET_PED_ARMOUR_ON_BODY_PART", "h,f32,i32,b->", me, C.ARMOUR_PER_ZONE, zone, false)
    end
    call("WEAPON::_REFILL_AMMO_IN_CURRENT_PED_WEAPON", "h->b", me)
end

-- ---------------------------------------------------------------------------
-- Uniform (VISE 0.4.0: VISE::_LOAD_OUTFIT_COLLECTION, luau-cookbook
-- "Dressing a Ped From an Outfit Collection", tested in game by VISE)
-- ---------------------------------------------------------------------------
-- On duty: keep a copy of the player's own clothes, copy the outfit of the
-- nearest officer on foot (same sex as the player) and put it on the player.
-- Off duty: put the own copy back on. The officer copy is kept for the session.
-- Collection ids survive a script reload (storage), so a hot reload in uniform
-- can still give the own clothes back later.
V.uniform_enabled = vise.storage.get("uniform_on_duty") ~= false
V.uniform_off = false -- an outfit native failed: off until the game restarts
V.own_coll = vise.storage.get("uniform_own_coll") -- number?: the player's own clothes
V.cop_coll = vise.storage.get("uniform_cop_coll") -- number?: an officer's outfit
V.uniform_worn = vise.storage.get("uniform_worn") == true

-- called on the first tick of a new game (or after a crash): the save loaded
-- the player's own clothes and old collection ids mean nothing any more
function V.forget_uniform()
    V.own_coll, V.cop_coll, V.uniform_worn = nil, nil, false
    vise.storage.remove("uniform_own_coll")
    vise.storage.remove("uniform_cop_coll")
    vise.storage.set("uniform_worn", false)
end
-- the two are exclusive; when both are on (older save) the uniform wins
if V.uniform_enabled and V.morph_enabled then
    V.morph_enabled = false
    vise.storage.set("morph_on_duty", false)
    log("uniform on duty is on: 'become a station officer' switched off")
end
V.dress = nil -- the outfit being loaded: { coll, req, waited, what }
V.uniform_retry = -1.0 -- seconds until the next look for an officer (-1: not looking)
V.uniform_tries = 0
C.UNIFORM_RETRY_S = 15
C.UNIFORM_MAX_TRIES = 8
C.OUTFIT_LOAD_GIVE_UP_S = 6

function V.store_outfit_state()
    -- (a table literal drops nil values, so each key is handled on its own)
    if V.own_coll ~= nil then
        vise.storage.set("uniform_own_coll", V.own_coll)
    else
        vise.storage.remove("uniform_own_coll")
    end
    if V.cop_coll ~= nil then
        vise.storage.set("uniform_cop_coll", V.cop_coll)
    else
        vise.storage.remove("uniform_cop_coll")
    end
    vise.storage.set("uniform_worn", V.uniform_worn)
end

function V.outfit_release(coll: number?)
    if coll ~= nil then
        pcall(vise.native.call, "MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", coll)
    end
end

-- a new collection holding what `ped` wears, or nil
function V.outfit_copy(ped: string): number?
    local ok, coll = pcall(vise.native.call, "MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if not ok or type(coll) ~= "number" then
        V.uniform_off = true
        log("uniform: no outfit collection, uniform off: " .. tostring(coll))
        return nil
    end
    local ok_c, copied = pcall(vise.native.call, "MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, coll)
    if ok_c and copied == true then
        return coll
    end
    log("uniform: outfit copy failed: " .. tostring(copied))
    V.outfit_release(coll)
    if not ok_c then
        V.uniform_off = true
    end
    return nil
end

-- starts loading a collection onto the player; what = "uniform" | "own"
function V.outfit_put_on(coll: number, what: string): boolean
    local ok, taken = pcall(vise.native.call, "VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", coll)
    if ok and taken == true then
        V.dress = { coll = coll, req = nil, waited = 0, what = what }
        return true
    end
    log("uniform: loading the " .. what .. " outfit refused: " .. (if ok then "not a live collection" else tostring(taken)))
    if not ok then
        V.uniform_off = true -- no loader on this VISE (0.3.2) or it faulted
    end
    return false
end

-- Keeping the player's own head (hair, beard) was tried on 2026-12-11 with
-- MISC::_GET_ELEMENTS_OF_OUTFIT: the item hashes did not match the wardrobe
-- catalog and vise-luau faulted right after. Do not call it; the officer's
-- head comes with the uniform.

function V.same_sex(a: string, b: string): boolean
    local ok_a, ma = call("PED::IS_PED_MALE", "h->b", a)
    local ok_b, mb = call("PED::IS_PED_MALE", "h->b", b)
    local same = not (ok_a and ok_b) or ma == mb
    log(string.format("uniform: officer male %s, player male %s -> %s",
        if ok_b then tostring(mb) else "?", if ok_a then tostring(ma) else "?", if same then "take" else "skip"))
    return same
end

function V.wear_uniform(me: string)
    if not V.uniform_enabled or V.uniform_off or V.uniform_worn or V.story_ped ~= nil or V.dress ~= nil then
        return
    end
    if V.own_coll == nil then
        V.own_coll = V.outfit_copy(me)
        V.store_outfit_state()
    end
    if V.cop_coll ~= nil and V.outfit_put_on(V.cop_coll :: number, "uniform") then
        V.uniform_retry = -1
        return
    end
    V.cop_coll = nil
    V.store_outfit_state()
    if V.uniform_off or V.morph_broken then
        return
    end
    -- the nearest officer on foot of the player's sex: first from the game's
    -- list of people nearby, else from the circle scan the morph uses
    local cop: string? = nil
    local best_d = 60.0
    local peds = V.nearby_peds(me)
    local officers = 0
    for _, p in peds do
        if not is_dead(p) and vehicle_of(p) == nil and is_cop_quiet(p) then
            officers += 1
            local d = dist_between(me, p)
            if d < best_d and V.same_sex(me, p) then
                cop, best_d = p, d
            end
        end
    end
    log(string.format("uniform: nearby list %d people, %d officers on foot, picked %s", #peds, officers,
        if cop ~= nil then string.format("one %.1f m away", best_d) else "none"))
    if cop == nil then
        V.officer_filter = function(ped: string): boolean
            return V.same_sex(me, ped)
        end
        cop = find_officer(me)
        V.officer_filter = nil
    end
    if cop ~= nil then
        V.cop_coll = V.outfit_copy(cop)
        V.store_outfit_state()
        if V.cop_coll ~= nil and V.outfit_put_on(V.cop_coll :: number, "uniform") then
            V.uniform_retry = -1
            return
        end
    end
    V.uniform_tries += 1
    if V.uniform_tries < C.UNIFORM_MAX_TRIES and not V.uniform_off then
        V.uniform_retry = C.UNIFORM_RETRY_S
        if V.uniform_tries == 1 then
            hint("UNIFORM", "No officer on foot nearby to take the uniform from. It goes on as soon as one is within 50 m.", 6)
        end
    else
        V.uniform_retry = -1
    end
end

function V.take_off_uniform()
    V.uniform_retry = -1
    V.uniform_tries = 0
    if V.dress ~= nil and V.dress.what == "uniform" then
        V.dress = nil -- still loading: never mind
    end
    if not V.uniform_worn then
        V.outfit_release(V.own_coll) -- never needed
        V.own_coll = nil
        V.store_outfit_state()
        return
    end
    if V.own_coll ~= nil and not V.uniform_off and V.outfit_put_on(V.own_coll :: number, "own") then
        return
    end
    V.uniform_worn = false
    V.own_coll = nil
    V.store_outfit_state()
    hint("UNIFORM", "Could not put your own clothes back on. Change at a wardrobe or clothes store.", 6)
end

-- every tick: finishes a load, retries finding an officer while on duty
function V.update_uniform(me: string, dt: number)
    if V.uniform_retry >= 0 then
        V.uniform_retry -= dt
        if V.uniform_retry < 0 then
            if on_duty then
                V.wear_uniform(me)
            end
        end
    end
    local d = V.dress
    if d == nil then
        return
    end
    d.waited += dt
    -- polled under pcall: an error in on_tick would turn the whole mod off
    local ok, done = pcall(function(): boolean
        local req = d.req or vise.native.call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", d.coll)
        d.req = req
        if not vise.native.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", req) then
            return false
        end
        vise.native.call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", me, req, false)
        return true
    end)
    if ok and not done and d.waited <= C.OUTFIT_LOAD_GIVE_UP_S then
        return
    end
    V.dress = nil
    if ok and done then
        log(string.format("uniform: %s outfit on after %.1f s", d.what, d.waited))
        if d.what == "uniform" then
            V.uniform_worn = true
            hint("UNIFORM", "Uniform on.", 3)
        else
            V.uniform_worn = false
            V.outfit_release(V.own_coll) -- only after the ped is dressed
            V.own_coll = nil
        end
        V.store_outfit_state()
        return
    end
    log("uniform: the " .. d.what .. " outfit did not go on: " .. (if ok then "load timed out" else tostring(done)))
    if not ok then
        V.uniform_off = true
    end
    if d.what == "uniform" then
        V.cop_coll = nil -- copy again from the next officer
        V.uniform_retry = if V.uniform_off then -1 else C.UNIFORM_RETRY_S
    else
        V.uniform_worn = false
        V.own_coll = nil
        hint("UNIFORM", "Could not put your own clothes back on. Change at a wardrobe or clothes store.", 6)
    end
    V.store_outfit_state()
end

local function set_duty(me: string, on: boolean)
    if on == on_duty then
        return
    end
    on_duty = on
    vise.storage.set("on_duty_saved", on)
    V.stamp_session()
    if on then
        if become_officer(me) then
            -- the rest of the kit goes onto the new body a few ticks later
            call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", 0)
        end
    else
        become_story_character()
        local now = player_ped()
        if now ~= nil then
            me = now
        end
    end
    call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", me, on)
    if on then
        local ok_max, max_level = call("PLAYER::GET_MAX_WANTED_LEVEL", "->i32")
        if ok_max and type(max_level) == "number" and max_level > 0 then
            saved_max_wanted = max_level
        end
        call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", 0)
    else
        call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", saved_max_wanted)
    end
    if on then
        call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", me)
        issue_duty_kit(me)
        V.uniform_tries = 0
        V.wear_uniform(me)
        next_callout = rand_int(15, 35)
        local rank = rank_of(xp)
        if V.resuming then
            hint("PATROL", "Mod updated: you are still on duty.", 4)
            return
        end
        banner("ON DUTY", rank .. ", you are on patrol. Health, armour and ammo restocked.", 3)
        V.say({ "j_on_duty", "on_duty" })
    else
        V.take_off_uniform()
        clear_stop(true)
        for _, p in prisoners do
            free_prisoner(p)
        end
        prisoners = {}
        offer = nil
        search = nil
        V.say({ "j_off_duty", "off_duty" })
        banner("OFF DUTY", "Shift over. Good work out there.", 2)
    end
end

-- the closest station to the player: its index and distance
local function nearest_station(me: string): (number?, number)
    local x, y, z = pos(me)
    if x == nil then
        return nil, math.huge
    end
    local best, best_d = nil, math.huge
    for i, s in stations do
        local d = dist(x :: number, y :: number, z :: number, s.x, s.y, s.z)
        if d < best_d then
            best, best_d = i, d
        end
    end
    return best, best_d
end

local function near_station(me: string): boolean
    if #stations == 0 then
        return true -- no station chosen yet: duty works anywhere
    end
    local _, d = nearest_station(me)
    return d <= C.STATION_RADIUS_M
end

local function toggle_duty(me: string)
    if not on_duty and not near_station(me) then
        hint("PATROL", "Go to a police station or sheriff's department (marked on your map) to start your shift.", 6)
        return
    end
    set_duty(me, not on_duty)
end

local function add_station(me: string, kind: string)
    local x, y, z = pos(me)
    if x == nil then
        return
    end
    local i, d = nearest_station(me)
    if i ~= nil and d < C.SAME_SPOT_M then
        hint("PATROL", "There is already a station marked here. Remove it first to change it.", 5)
        return
    end
    if #stations >= C.MAX_STATIONS then
        hint("PATROL", string.format("You can mark up to %d stations.", C.MAX_STATIONS), 5)
        return
    end
    local s = { x = x :: number, y = y :: number, z = z :: number, kind = kind }
    table.insert(stations, s)
    save_stations()
    set_station_labels()
    refresh_station_blips()
    hint("PATROL", station_name(s) .. " added. Start shifts and book prisoners here.", 6)
end

local function remove_nearest_station(me: string)
    local i, d = nearest_station(me)
    if i == nil or d > 60 then
        hint("PATROL", "No station within 60 m to remove.", 4)
        return
    end
    local s = table.remove(stations, i) :: Station
    if s.builtin ~= nil then
        hidden_builtins[s.builtin :: string] = true
    end
    save_stations()
    set_station_labels()
    refresh_station_blips()
    hint("PATROL", station_name(s) .. " removed.", 4)
end

-- ---------------------------------------------------------------------------
-- Menu (F4 -> Extensions & Custom Menus)
-- ---------------------------------------------------------------------------

local bridge = MenuBridge.new()
local page = bridge:add_menu("leonida_patrol", "Leonida Patrol", "Play as a police officer: duty, callouts, stops, arrests.")
page:add_toggle("on_duty", "On duty", "Start or end your shift at any station you marked.", false, function(_on: boolean)
    want_duty = true
end)
page:add_action("add_police", "Add police station here", "Marks a city police station: blue shield icon.", function()
    want_add_station = "police"
end)
page:add_action("add_sheriff", "Add sheriff's department here", "Marks a county sheriff's station: gold star badge icon.", function()
    want_add_station = "sheriff"
end)
page:add_action("remove_station", "Remove nearest station", "Removes the station marker within 60 m of you.", function()
    want_remove_station = true
end)
page:add_toggle("icons", "Show station icons", "Shield and star badge over each station on screen.", show_icons, function(on: boolean)
    show_icons = on
    vise.storage.set("show_station_icons", on)
end)
page:add_action("restock", "Restock at the station", "Health, body armour and ammo; on duty, at any of your stations.", function()
    V.want_restock = true
end)
page:add_action("callout_now", "Request a callout now", "Ask dispatch for the next call right away.", function()
    want_callout_now = true
end)
page:add_action("accept", "Accept dispatch call", "Alt+Y, or D-pad Right while a call is waiting.", function()
    want_accept = true
end)
page:add_action("traffic_stop", "Traffic stop / pull over", "Alt+E, or D-pad Left while on duty.", function()
    want_stop = true
end)
page:add_action("end_callout", "End current callout", "Alt+X or LB + D-pad Left.", function()
    want_end = true
end)
page:add_action("transport", "Call prisoner transport", "Alt+T or RB + D-pad Right.", function()
    want_transport = true
end)
page:add_toggle("callouts", "Dispatch callouts", "Receive random calls while on duty.", callouts_enabled, function(on: boolean)
    callouts_enabled = on
    vise.storage.set("callouts_enabled", on)
end)
page:add_toggle("hud", "Show patrol HUD", "Same as Alt+H.", show_hud, function(on: boolean)
    show_hud = on
    vise.storage.set("show_hud", on)
end)
page:add_toggle("uniform", "Uniform on duty", "On duty you put on the uniform of the nearest officer on foot; off duty your own clothes come back. Needs VISE 0.4.0. Turns 'Become a station officer' off.", V.uniform_enabled, function(on: boolean)
    V.uniform_enabled = on
    vise.storage.set("uniform_on_duty", on)
    if on and V.morph_enabled then
        V.morph_enabled = false
        vise.storage.set("morph_on_duty", false)
        page:set_toggle("morph", false)
    end
end)
page:add_toggle("voice", "Dispatch voice", "Dispatch reads new calls over the radio (where, what) and answers when you respond.", V.voice_enabled, function(on: boolean)
    V.voice_enabled = on
    vise.storage.set("dispatch_voice", on)
    if not on then
        V.voice_queue = {}
    end
end)
page:add_toggle("morph", "Become a station officer (EXPERIMENTAL)", "On duty you take over the nearest officer on foot; off duty you switch back. Can crash the game. Do not save while you are the officer. Turns 'Uniform on duty' off.", V.morph_enabled, function(on: boolean)
    V.morph_enabled = on
    vise.storage.set("morph_on_duty", on)
    if on and V.uniform_enabled then
        V.uniform_enabled = false
        vise.storage.set("uniform_on_duty", false)
        page:set_toggle("uniform", false)
    end
end)
page:add_action("screen", "Icon screen size: " .. screen_preset_name(), "Set this to your game resolution if station icons sit in the wrong place.", function()
    V.screen_preset = V.screen_preset % #C.SCREEN_PRESETS + 1
    vise.storage.set("icon_screen_preset", V.screen_preset)
    page:set_label("screen", "Icon screen size: " .. screen_preset_name())
    V.want_screen_read = true
end)
bridge:sync(true)
local sync_accum = 0.0

local key_duty = MenuBridge.bind_key("P", { alt = true })
local key_accept = MenuBridge.bind_key("Y", { alt = true })
local key_stop = MenuBridge.bind_key("E", { alt = true })
local key_end = MenuBridge.bind_key("X", { alt = true })
local key_transport = MenuBridge.bind_key("T", { alt = true })
local key_hud = MenuBridge.bind_key("H", { alt = true })
local key_lights = MenuBridge.bind_key("L", { alt = true })
local key_siren = MenuBridge.bind_key("K", { alt = true })

local function pad_chord(button: string): boolean
    return vise.input.pad_is_down("LB") and vise.input.pad_just_pressed(button)
end

-- second layer on RB (RB + D-pad Left stays free: it opens VISE's F4 menu)
local function pad_chord_rb(button: string): boolean
    return vise.input.pad_is_down("RB") and not vise.input.pad_is_down("LB") and vise.input.pad_just_pressed(button)
end

-- ---------------------------------------------------------------------------
-- Per-tick updates
-- ---------------------------------------------------------------------------

-- the GO ON DUTY / GO OFF DUTY prompt at every station within 60 m
local function update_station_prompts(me: string)
    local x, y, z = pos(me)
    if x == nil then
        return
    end
    local text = if on_duty then "GO OFF DUTY" else "GO ON DUTY"
    for i, s in stations do
        local p = station_prompts[i]
        local d = dist(x :: number, y :: number, z :: number, s.x, s.y, s.z)
        if d < 60 then
            if type(p) ~= "table" or not p:exists() then
                remove_prompt(p)
                station_prompts[i] = GameUI.prompt_at(s.x, s.y, s.z, text, function()
                    want_duty = true
                end)
            else
                pcall(function()
                    p:set_text(text)
                end)
            end
        elseif p ~= nil then
            remove_prompt(p)
            station_prompts[i] = nil
        end
    end
end

C.ICON_MAX_M = 100 -- icons show up to this far away (only near the station)
C.ICON_MIN_M = 6 -- and hide when you stand at the station (the prompt is there)
local ICON_NEAR_PX, ICON_FAR_PX = 56, 26
local proj_x, proj_y = buffer.create(8), buffer.create(8)

local function read_screen_size()
    local bw, bh = buffer.create(8), buffer.create(8)
    local ok, err = pcall(vise.native.call, "GRAPHICS::GET_ACTUAL_SCREEN_RESOLUTION", "buf,buf->", bw, bh)
    local w, h = buffer.readi32(bw, 0), buffer.readi32(bh, 0)
    local preset = C.SCREEN_PRESETS[V.screen_preset]
    if preset.w > 0 then
        screen_w, screen_h = preset.w, preset.h
    elseif ok and w >= 320 and h >= 200 and w <= 16384 and h <= 16384 then
        screen_w, screen_h = w, h
    end
    log(string.format("screen size: game says %s, icons use %dx%d",
        if ok then string.format("%dx%d", w, h) else "error " .. tostring(err), screen_w, screen_h))
end

V.icon_log_accum = 0.0

-- where each station's icon goes on screen this frame
-- every 0.25 s: map markers follow the suspect and prisoners; the on-screen
-- suspect marker is placed every tick
-- On duty, police cars near you are unlocked, so you get in instead of
-- breaking a window. No police model list exists for 1.0.2.1, so the mod
-- learns models: any car a cop is driving is a police model (storage
-- "police_models"), and empty cars parked at one of your stations count too.
V.saved_models = vise.storage.get("police_models")
V.police_models = {}
if type(V.saved_models) == "table" then
    for _, m in V.saved_models do
        if type(m) == "string" then
            V.police_models[m] = true
        end
    end
end
V.unlock_accum = 0.0
V.unlocked = {}
C.STATION_LOT_M = 70

local function learn_police_model(model: string)
    if V.police_models[model] then
        return
    end
    V.police_models[model] = true
    local list = {}
    for m in V.police_models do
        table.insert(list, m)
    end
    table.sort(list)
    vise.storage.set("police_models", list)
    log("learned police car model " .. model)
end

-- police car? (a learned police model, or its light bar is on right now)
function V.is_police_car(veh: string): boolean
    local ok_m, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    if ok_m and type(model) == "string" and V.police_models[model] then
        return true
    end
    local ok, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
    return ok and on == true
end

function V.learn_car(veh: string)
    local ok_m, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    if ok_m and type(model) == "string" then
        learn_police_model(model)
    end
end

local function update_police_cars(me: string, dt: number)
    V.unlock_accum += dt
    if not on_duty or V.unlock_accum < 1.0 or vehicle_of(me) ~= nil then
        return
    end
    V.unlock_accum = 0
    local _, station_d = nearest_station(me)
    for _, veh in nearby_vehicles(me) do
        local ok_m, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
        if ok_m and type(model) == "string" then
            local drv = driver_of(veh)
            if drv ~= nil then
                local ok_c, cop = pcall(vise.native.call, "PED::_IS_PED_A_COP", "h->b", drv)
                if ok_c and cop == true then
                    learn_police_model(model)
                end
            elseif not V.unlocked[veh] then
                local at_station = station_d <= C.STATION_LOT_M and dist_between(me, veh) <= C.STATION_LOT_M
                if V.police_models[model] or at_station then
                    local ok_l, lock = call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", veh)
                    if not ok_l or lock ~= 1 then
                        call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", veh, 1)
                        log(string.format("unlocked police car %s (lock was %s)", model, if ok_l then tostring(lock) else "?"))
                    end
                    V.unlocked[veh] = true -- station lots also hold civilian cars: unlock, do not learn
                end
            end
        end
    end
end

local function update_targets(me: string, dt: number)
    V.follow_accum += dt
    if V.follow_accum >= 0.25 then
        V.follow_accum = 0
        local st = stop
        if st ~= nil then
            move_blip(st.blip, if st.driver_out then st.driver else st.vehicle)
        end
        for _, p in prisoners do
            move_blip(p.blip, p.ped)
        end
    end
    local st = stop
    if st == nil or not valid(st.vehicle) then
        V.suspect_draw = nil
        return
    end
    local target = if st.driver_out and valid(st.driver) then st.driver else st.vehicle
    local tx, ty, tz = pos(target)
    local px, py, pz = pos(me)
    if tx == nil or px == nil then
        V.suspect_draw = nil
        return
    end
    local d = dist(px :: number, py :: number, pz :: number, tx :: number, ty :: number, tz :: number)
    local ok, on = pcall(vise.native.call, "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b",
        tx, ty, (tz :: number) + 2.2, proj_x, proj_y)
    if ok and on == true then
        local sx, sy = buffer.readf32(proj_x, 0), buffer.readf32(proj_y, 0)
        if sx >= 0 and sx <= 1 and sy >= 0 and sy <= 1 then
            V.suspect_draw = { x = sx * screen_w, y = sy * screen_h, label = string.format("SUSPECT  %d m", math.floor(d)) }
            return
        end
    end
    V.suspect_draw = nil
end

local function update_station_icons(me: string, dt: number)
    V.icon_log_accum += dt
    if not show_icons or #stations == 0 then
        icon_draws = {}
        return
    end
    local x, y, z = pos(me)
    if x == nil then
        icon_draws = {}
        return
    end
    local draws: { IconDraw } = {}
    for _, s in stations do
        local d = dist(x :: number, y :: number, z :: number, s.x, s.y, s.z)
        if d >= C.ICON_MIN_M and d <= C.ICON_MAX_M then
            local ok, on = pcall(vise.native.call, "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b",
                s.x, s.y, s.z + 4.0, proj_x, proj_y)
            if ok and on == true then
                local sx, sy = buffer.readf32(proj_x, 0), buffer.readf32(proj_y, 0)
                if V.icon_log_accum > 3 then -- diagnostics for the icon position, every 3 s
                    V.icon_log_accum = 0
                    log(string.format("icon: %.0f m away, projected (%.3f, %.3f) -> pixel (%.0f, %.0f)",
                        d, sx, sy, sx * screen_w, sy * screen_h))
                end
                if sx >= 0 and sx <= 1 and sy >= 0 and sy <= 1 then
                    local t = math.clamp((d - 20) / 80, 0, 1)
                    local label = if d < 1000 then string.format("%d m", math.floor(d)) else string.format("%.1f km", d / 1000)
                    table.insert(draws, {
                        x = sx * screen_w,
                        y = sy * screen_h,
                        size = ICON_NEAR_PX + (ICON_FAR_PX - ICON_NEAR_PX) * t,
                        image = if s.kind == "sheriff" then "leonida_patrol/sheriff_station.png" else "leonida_patrol/police_station.png",
                        label = label,
                    })
                end
            end
        end
    end
    icon_draws = draws
end

local function update_stop(me: string, dt: number)
    local s = stop
    if s == nil then
        return
    end
    s.timer += dt

    if not valid(s.driver) or not valid(s.vehicle) then
        log(string.format("stop closed after %.1f s: driver valid %s, vehicle valid %s",
            s.timer, tostring(valid(s.driver)), tostring(valid(s.vehicle))))
        hint("DISPATCH", "The suspect is gone. Callout closed.", 5)
        clear_stop(false)
        return
    end
    if is_dead(s.driver) then
        add_xp(-25, "the suspect did not survive")
        clear_stop(false)
        return
    end

    local d = dist_between(me, s.vehicle)

    if s.stage == "locate" then
        if s.timer > 240 then
            hint("DISPATCH", "Too slow, another unit took the call.", 5)
            clear_stop(true)
        end
    elseif s.stage == "pursuit" then
        -- keep the suspect car moving fast while it is healthy
        local ok_h, eng = call("VEHICLE::GET_VEHICLE_ENGINE_HEALTH", "h->f32", s.vehicle)
        local ok_d, drivable = call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", s.vehicle, false, false)
        local disabled = (ok_h and type(eng) == "number" and eng < 0.3) or (ok_d and drivable == false)
        local still_driving = vehicle_of(s.driver) == s.vehicle
        local v = speed(s.vehicle)
        s.ai_timer += dt
        if not disabled and still_driving then
            if s.ai_ok then
                -- the flee task drives; re-issue it if the car sits still away from us
                if s.ai_timer > 4 and v < 3 and d > 20 then
                    s.ai_timer = 0
                    s.ai_ok = V.flee(s.vehicle, s.driver, me)
                end
            elseif s.ai_timer > 0.5 and v > 5 and v < C.PURSUIT_SPEED * 0.7 then
                -- no flee task: a gentle push twice a second, only with all
                -- four wheels on the road (the old +6 m/s every frame flung cars around)
                s.ai_timer = 0
                local ok_w, grounded = call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS", "h->b", s.vehicle)
                if ok_w and grounded == true then
                    call("VEHICLE::SET_VEHICLE_FORWARD_SPEED", "h,f32,b->", s.vehicle, v + 1.5, false)
                end
            end
        end
        if d < 15 and v < 3 then
            s.boxed_timer += dt
        else
            s.boxed_timer = 0
        end
        if d > C.PURSUIT_LOST_M then
            s.lost_timer += dt
        else
            s.lost_timer = 0
        end
        if disabled or s.boxed_timer > 3 or not still_driving then
            pursuits_won += 1
            vise.storage.set("pursuits_won", pursuits_won)
            add_xp(50, "pursuit ended")
            s.stage = "halting"
            s.timer = 0
            s.ai_ok = false
            s.held = true
            hold_vehicle(s.vehicle)
            hint("PURSUIT", "Suspect stopped! Walk up and talk to the driver, then arrest them.", 7)
        elseif s.lost_timer > C.PURSUIT_LOST_S then
            hint("PURSUIT", "You lost the suspect. Callout failed.", 6)
            clear_stop(true)
        end
    elseif s.stage == "halting" then
        local v = speed(s.vehicle)
        local parked = false
        if s.ai_ok and s.timer < 15 then
            -- the pull-aside task is steering to the kerb; done once it stands still
            parked = s.timer > 2.5 and v < 1.0
        else
            if not s.held then
                hold_vehicle(s.vehicle) -- task took too long: stop where it is
                s.held = true
            end
            parked = v < 1.0 or s.timer > 27
        end
        if parked then
            lock_vehicle(s.vehicle)
            s.stage = "stopped"
            s.timer = 0
        end
    elseif s.stage == "stopped" then
        -- keep the engine off so the AI driver does not drive away
        -- and (re)make the TALK prompt; checked every 1.5 s, not every frame
        if s.timer > 1.5 or s.prompt == nil then
            s.timer = 0
            lock_vehicle(s.vehicle)
            if s.driver_out and valid(s.driver) and vehicle_of(s.driver) == s.vehicle then
                log("order out: driver got back in, out again")
                V.order_out(s)
            end
            local p = s.prompt
            if type(p) ~= "table" or not p:exists() then
                remove_prompt(p)
                s.prompt = GameUI.prompt_on(s.driver, "TALK", { x = 0, y = 0, z = 1 }, function()
                    open_talk_menu()
                end) or false -- false: failed, try again on the next 1.5 s check
            end
        end
    end
end

local function seat_free(veh: string, seat: number): boolean
    local ok, free = call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", veh, seat)
    return ok and free == true
end

C.SEATS = { 1, 2, 0 }

local function update_prisoners(me: string, dt: number)
    local my_car = vehicle_of(me)
    local keep: { Prisoner } = {}
    for _, p in prisoners do
        local alive = valid(p.ped) and not is_dead(p.ped)
        local done = false
        if not alive then
            remove_blip(p.blip)
            done = true
        else
            p.timer += dt
            if p.stage == "cuffed" and not V.tasks_broken then
                -- walk after the officer; get in once the officer sits in a car nearby
                local d = dist_between(me, p.ped)
                p.task_timer = (p.task_timer or 0) + dt
                if my_car ~= nil and d < 30 then
                    while p.seat_try <= #C.SEATS and not seat_free(my_car, C.SEATS[p.seat_try]) do
                        p.seat_try += 1
                    end
                    if p.seat_try <= #C.SEATS then
                        task_call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->",
                            p.ped, my_car, 15000, C.SEATS[p.seat_try], 2.0, 1)
                        p.stage = "boarding"
                        p.timer = 0
                        hint("PRISONER", p.name .. " is getting into your car.", 3)
                    end
                elseif (p.task_timer :: number) > 2.5 and d < 60 then
                    p.task_timer = 0
                    prisoner_follow(p, me)
                end
            elseif p.stage == "boarding" then
                local ok_in, inside = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", p.ped, false, false, false)
                if ok_in and inside then
                    p.stage = "loading"
                    p.timer = 2 -- the loading stage confirms it at once
                elseif my_car == nil then
                    p.stage = "cuffed" -- the officer got out again: follow
                    p.task_timer = 99
                elseif p.timer > 15 then
                    -- walking in did not work: seat them directly
                    call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p.ped, my_car, C.SEATS[p.seat_try])
                    p.stage = "loading"
                    p.timer = 0
                    log("prisoner seated directly after 15 s")
                end
            elseif p.stage == "cuffed" then
                if my_car ~= nil and dist_between(me, p.ped) < C.LOAD_IN_CAR_M then
                    -- find a free seat and put the prisoner in it
                    while p.seat_try <= #C.SEATS and not seat_free(my_car, C.SEATS[p.seat_try]) do
                        p.seat_try += 1
                    end
                    if p.seat_try <= #C.SEATS then
                        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p.ped, false)
                        call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p.ped, my_car, C.SEATS[p.seat_try])
                        p.stage = "loading"
                        p.timer = 0
                    end
                end
            elseif p.stage == "loading" then
                if p.timer > 1.0 then
                    local ok_in, inside = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", p.ped, false, false, false)
                    if ok_in and inside then
                        p.stage = "in_car"
                        if #stations > 0 then
                            hint("PRISONER", p.name .. " is in your car. Drive to any of your stations.", 6)
                        else
                            hint("PRISONER", p.name .. " is in your car. No station set: call transport (" .. ctl("transport") .. ").", 6)
                        end
                    else
                        p.seat_try += 1 -- that seat did not work, try the next one
                        if V.tasks_broken then
                            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p.ped, true)
                        end
                        p.stage = "cuffed"
                        if p.seat_try > #C.SEATS then
                            p.seat_try = 1
                            hint("PRISONER", "Could not seat the prisoner. Call transport (" .. ctl("transport") .. ").", 5)
                        end
                    end
                end
            elseif p.stage == "in_car" then
                local ok_in, inside = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", p.ped, false, false, false)
                if ok_in and not inside then
                    if V.tasks_broken then
                        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p.ped, true)
                    end
                    p.stage = "cuffed"
                    p.seat_try = 1
                    p.task_timer = 99
                elseif #stations > 0 and not near_station(me) then
                    -- still driving
                elseif #stations > 0 then
                    book_prisoner(p, false)
                    done = true
                end
            elseif p.stage == "transport" then
                if p.timer > C.TRANSPORT_WAIT_S then
                    book_prisoner(p, true)
                    done = true
                end
            end
        end
        if not done then
            table.insert(keep, p)
        end
    end
    prisoners = keep
end

local function call_transport()
    for _, p in prisoners do
        if p.stage == "cuffed" or p.stage == "in_car" then
            p.stage = "transport"
            p.timer = 0
            hint("DISPATCH", "Prisoner transport is on the way for " .. p.name .. ".", 5)
            return
        end
    end
    hint("DISPATCH", "You have no prisoner waiting for transport.", 4)
end

-- ---------------------------------------------------------------------------
-- Dispatch voice: radio clips (Piper voice en_US-lessac-high + ffmpeg radio
-- effect, made by tools/make_dispatch_voice.py) in leonida_patrol/voice/.
-- vise.audio.play plays one sound at a time (a new call cuts the old one), so
-- the clips of a message are queued and started one after another by length.
-- ---------------------------------------------------------------------------
C.VOICE_DIR = "leonida_patrol/voice/"
C.VOICE_GAP_S = 0.06
C.VOICE_PLACE_M = 2500 -- farther than this from every place: "near your position"
C.VOICE_LEN = {
    intro_1 = 1.75,
    intro_2 = 1.50,
    kind_traffic = 1.72,
    kind_stolen = 2.27,
    kind_dui = 2.31,
    kind_fugitive = 2.51,
    kind_pursuit = 3.75,
    place_none = 0.93,
    ask_1 = 1.93,
    ask_2 = 1.99,
    accept_1 = 4.60,
    accept_2 = 4.48,
    gone_1 = 3.84,
    gone_2 = 3.42,
    copy_1 = 1.41,
    copy_2 = 1.26,
    on_duty = 2.37,
    off_duty = 3.05,
    plate_clear = 2.24,
    plate_issue = 3.08,
    plate_stolen = 4.95,
    pursuit = 4.88,
    custody = 2.48,
    j_on_duty = 2.45,
    j_off_duty = 3.76,
    j_enroute = 3.26,
    j_stop = 2.78,
    j_tag = 0.21,
    j_end = 0.62,
    j_pursuit = 4.16,
    j_custody = 4.55,
    j_clear = 3.09,
    j_place_none = 0.89,
    j_a = 0.26,
    j_b = 0.44,
    j_c = 0.47,
    j_d = 0.57,
    j_e = 0.40,
    j_f = 0.65,
    j_g = 0.50,
    j_h = 0.44,
    j_j = 0.45,
    j_k = 0.43,
    j_l = 0.26,
    j_m = 0.39,
    j_n = 0.57,
    j_p = 0.30,
    j_r = 0.52,
    j_s = 0.37,
    j_t = 0.48,
    j_u = 0.66,
    j_v = 0.38,
    j_w = 0.37,
    j_x = 0.55,
    j_y = 0.46,
    j_z = 0.36,
    j_0 = 0.52,
    j_1 = 0.28,
    j_2 = 0.18,
    j_3 = 0.35,
    j_4 = 0.32,
    j_5 = 0.24,
    j_6 = 0.30,
    j_7 = 0.43,
    j_8 = 0.19,
    j_9 = 0.43,
    place_ambrosia = 0.96,
    j_place_ambrosia = 0.98,
    place_balsero = 0.96,
    j_place_balsero = 0.87,
    place_big_pine = 1.04,
    j_place_big_pine = 1.04,
    place_buckskin = 1.13,
    j_place_buckskin = 1.24,
    place_capri = 0.87,
    j_place_capri = 0.91,
    place_civic = 1.39,
    j_place_civic = 1.48,
    place_dalton = 1.09,
    j_place_dalton = 1.32,
    place_downtown = 1.18,
    j_place_downtown = 1.01,
    place_draper = 1.12,
    j_place_draper = 1.29,
    place_gloriana = 1.35,
    j_place_gloriana = 1.13,
    place_grayson = 0.79,
    j_place_grayson = 0.95,
    place_hamlet = 0.86,
    j_place_hamlet = 0.81,
    place_key_lento = 0.94,
    j_place_key_lento = 0.90,
    place_la_perle = 0.92,
    j_place_la_perle = 0.91,
    place_millport = 0.93,
    j_place_millport = 0.92,
    place_mountainside = 1.03,
    j_place_mountainside = 1.05,
    place_ocean_beach = 0.98,
    j_place_ocean_beach = 1.18,
    place_port_gellhorn = 1.11,
    j_place_port_gellhorn = 1.26,
    place_ranchers = 0.83,
    j_place_ranchers = 0.83,
    place_salton = 0.71,
    j_place_salton = 0.88,
    place_vice_beach = 1.00,
    j_place_vice_beach = 1.02,
    place_airport = 1.30,
    j_place_airport = 1.39,
    place_waning_sands = 1.02,
    j_place_waning_sands = 1.17,
    place_vice_city = 0.89,
    j_place_vice_city = 1.19,
    place_vice_dale = 1.06,
    j_place_vice_dale = 1.00,
    place_leonard = 1.11,
    j_place_leonard = 1.30,}
-- area names with points (districts from vise-menu's world POI catalog plus the
-- impound places); the nearest point names the area
C.VOICE_PLACES = {
    { "ambrosia", -2677.4, 3248.9 }, { "ambrosia", -2888.3, 4299.7 },
    { "balsero", -2863.7, 780.9 }, { "big_pine", -4700.0, -2460.5 },
    { "buckskin", -4225.3, 923.3 }, { "capri", -4377.8, -1893.2 },
    { "capri", -6477.0, 489.9 }, { "capri", -7095.4, 248.7 },
    { "civic", -1585.4, -167.4 }, { "civic", -2146.2, -776.7 },
    { "dalton", 1771.8, -887.5 }, { "downtown", 36.3, 134.9 },
    { "draper", -7412.7, 5068.4 }, { "gloriana", 672.5, -1838.8 },
    { "grayson", -5766.7, 6596.1 }, { "grayson", -7309.1, 4865.8 },
    { "hamlet", -2237.9, -3328.7 }, { "hamlet", -2678.0, -3583.6 },
    { "key_lento", -2779.9, -6201.7 }, { "la_perle", -637.0, 1944.5 },
    { "millport", -735.4, 6163.7 }, { "mountainside", -3137.5, 6953.7 },
    { "ocean_beach", 1419.7, 1321.0 }, { "port_gellhorn", -1540.5, 1195.4 },
    { "port_gellhorn", -5613.1, 5045.0 }, { "port_gellhorn", -6246.4, 3168.4 },
    { "ranchers", -1448.5, 6525.1 }, { "salton", -1327.8, -423.7 },
    { "vice_beach", 1352.7, 2245.7 }, { "vice_beach", 1344.9, 2573.6 },
    { "vice_beach", 1464.0, 381.6 }, { "airport", -2208.1, 149.9 },
    { "waning_sands", -293.0, 3651.2 }, { "vice_city", -1253.7, -1382.9 },
    { "vice_dale", -743.0, 719.2 }, { "leonard", 146.1, 4096.9 },
}
V.voice_enabled = vise.storage.get("dispatch_voice") ~= false
V.voice_queue = {} :: { string }
V.voice_wait = 0.0
V.voice_broken = false

-- clip id for the area around a world point
function V.voice_place(x: number, y: number): string
    local best, best_d = "none", C.VOICE_PLACE_M
    for _, pl in C.VOICE_PLACES do
        local d = math.sqrt((pl[2] - x) ^ 2 + (pl[3] - y) ^ 2)
        if d < best_d then
            best, best_d = pl[1], d
        end
    end
    return "place_" .. best
end

-- one of id_1 / id_2
function V.voice_pick(stem: string): string
    return stem .. "_" .. tostring(math.random(1, 2))
end

-- replace whatever is being said with these clips (append = after it)
function V.say(ids: { string }, append: boolean?)
    if not V.voice_enabled or V.voice_broken or type(vise.audio) ~= "table" then
        return
    end
    if append and #V.voice_queue > 0 then
        for _, id in ids do
            table.insert(V.voice_queue, id)
        end
        return
    end
    if append and V.voice_wait > 0 then
        V.voice_queue = table.clone(ids) -- starts once the current clip is done
        return
    end
    V.voice_queue = table.clone(ids)
    V.voice_wait = 0
end

C.PLACE_NAMES = {
    ambrosia = "Ambrosia", balsero = "Balsero", big_pine = "Big Pine", buckskin = "Buckskin Swamp",
    capri = "Capri", civic = "Vice Civic Center", dalton = "Dalton Island", downtown = "Downtown",
    draper = "Draper Island", gloriana = "Gloriana Key", grayson = "Grayson", hamlet = "Hamlet",
    key_lento = "Key Lento", la_perle = "La Perle", millport = "Millport", mountainside = "Mountainside",
    ocean_beach = "Ocean Beach", port_gellhorn = "Port Gellhorn", ranchers = "Ranchers", salton = "Salton",
    vice_beach = "Vice Beach", airport = "Vice City Airport", waning_sands = "Waning Sands",
    vice_city = "Vice City", vice_dale = "Vice-Dale", leonard = "Leonard County",
}

-- the area's name around the player, for text
function V.voice_place_name(): string
    return C.PLACE_NAMES[V.area_of(player_ped())] or "Leonida"
end

-- the area id around the player ("none" when far from every named place)
function V.area_of(me: string?): string
    if me == nil then
        return "none"
    end
    local x, y = pos(me)
    if x == nil or y == nil then
        return "none"
    end
    return string.sub(V.voice_place(x :: number, y :: number), 7) -- strip "place_"
end

-- Jason calls the stop in (10-50, area, tag), dispatch answers with the plate
function V.radio_stop(r: Record)
    local ids = { "j_stop", "j_place_" .. V.area_of(player_ped()), "j_tag" }
    for k = 1, #r.plate do
        local ch = string.lower(string.sub(r.plate, k, k))
        if ch ~= " " then
            table.insert(ids, "j_" .. ch)
        end
    end
    table.insert(ids, "j_end")
    table.insert(ids, V.voice_pick("copy"))
    if r.stolen then
        table.insert(ids, "plate_stolen")
    elseif r.registration ~= "Valid" or r.insurance ~= "Valid" then
        table.insert(ids, "plate_issue")
    else
        table.insert(ids, "plate_clear")
    end
    V.say(ids)
end

-- every tick
function V.update_voice(dt: number)
    if #V.voice_queue == 0 then
        return
    end
    V.voice_wait -= dt
    if V.voice_wait > 0 then
        return
    end
    local id = table.remove(V.voice_queue, 1)
    local ok, played = pcall(vise.audio.play, C.VOICE_DIR .. id .. ".opus")
    if not ok or played ~= true then
        log("dispatch voice: could not play " .. id .. " (" .. tostring(played) .. "), voice off until reload")
        V.voice_broken = true
        V.voice_queue = {}
        return
    end
    V.voice_wait = (C.VOICE_LEN[id] or 1.5) + C.VOICE_GAP_S
end

local function update_dispatch(dt: number)
    if offer ~= nil then
        offer_timer -= dt
        if offer_timer <= 0 then
            offer = nil
            next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
            hint("DISPATCH", "Call reassigned to another unit.", 4)
            V.say({ V.voice_pick("gone") })
        end
        return
    end
    if stop ~= nil or search ~= nil or not callouts_enabled then
        return
    end
    next_callout -= dt
    if next_callout <= 0 then
        offer = pick(C.CALLOUTS)
        offer_timer = C.CALLOUT_ACCEPT_S
        hint("DISPATCH: " .. string.upper(offer.title), offer.brief .. " Respond with " .. ctl("accept") .. ".", C.CALLOUT_ACCEPT_S)
        V.say({ V.voice_pick("intro"), "kind_" .. offer.id, "place_" .. V.area_of(player_ped()), V.voice_pick("ask") })
    end
end

C.STAGE_TEXT = {
    locate = "Find the red marker and pull the car over",
    pursuit = "PURSUIT: ram or box in the suspect",
    halting = "The driver is pulling over",
    stopped = "Walk up and TALK to the driver",
}

local function update_hud(me: string)
    -- the patrol box only shows during a shift
    if not on_duty then
        hud_lines = {}
        V.hud = nil
        return
    end
    local lines = {}
    local rank, next_xp = rank_of(xp)
    local h: { [string]: any } = {
        rank = rank, xp = xp, next_xp = next_xp, arrests = arrests, citations = citations,
        pursuits = pursuits_won, prisoners = #prisoners, status = "", alert = false,
    }
    V.hud = h
    table.insert(lines, "LEONIDA PATROL  -  ON DUTY")
    if next_xp ~= nil then
        table.insert(lines, string.format("%s   %d / %d XP", rank, xp, next_xp))
    else
        table.insert(lines, string.format("%s   %d XP", rank, xp))
    end
    table.insert(lines, string.format("Arrests %d   Citations %d   Pursuits %d", arrests, citations, pursuits_won))
    if on_duty then
        local s = stop
        if s ~= nil then
            table.insert(lines, string.format("%s  (%.0f m)", s.kind.title, dist_between(me, s.vehicle)))
            table.insert(lines, C.STAGE_TEXT[s.stage] or s.stage)
            h.call = string.format("%s  ·  %.0f m", string.upper(s.kind.title), dist_between(me, s.vehicle))
            h.status = C.STAGE_TEXT[s.stage] or s.stage
            h.alert = s.stage == "pursuit"
        elseif offer ~= nil then
            table.insert(lines, string.format("DISPATCH: %s  - %s to respond (%ds)", offer.title, ctl("accept"), math.ceil(offer_timer)))
            h.call = "DISPATCH  ·  " .. string.upper(offer.title)
            h.status = string.format("%s to respond  (%ds)", ctl("accept"), math.ceil(offer_timer))
            h.alert = true
        else
            table.insert(lines, "Patrolling. " .. ctl("stop") .. " stops the car in front of you.")
            h.status = "Patrolling.  " .. ctl("stop") .. " stops the car in front of you."
        end
        if #prisoners > 0 then
            table.insert(lines, string.format("Prisoners in custody: %d", #prisoners))
        end
    end
    if #stations == 0 then
        table.insert(lines, "No station set: F4 > Extensions > Leonida Patrol")
    end
    h.area = string.upper(V.voice_place_name())
    hud_lines = lines
end

-- ---------------------------------------------------------------------------
-- Main tick
-- ---------------------------------------------------------------------------

local started = false
local hud_accum = 0.0
local blip_check_accum = 0.0
local slow_accum = 0.0

vise.on_tick(function(dt: number)
    local step = if dt > 0 and dt < 0.5 then dt else (1 / 60)
    clock_s += step
    -- the HUD draws nothing on loading screens / fades (the overlay's fonts are
    -- not ready there and showed as blocks)
    V.hud_frames = 0
    V.screen_check = (V.screen_check or 0) - step
    if V.screen_check <= 0 then
        V.screen_check = 0.25
        local ok_fade, faded_in = call("CAMERA::IS_SCREEN_FADED_IN", "->b")
        V.screen_shown = not ok_fade or faded_in == true
    end
    -- frame times differ every run, so they make a good random seed
    rng_state = (rng_state + math.floor(step * 1e6)) % 2147483646 + 1

    bridge:poll()
    sync_accum += step
    if bridge:is_dirty() and sync_accum >= 0.25 then
        sync_accum = 0
        bridge:sync(false)
    end

    -- keys work even before natives are ready; they only queue work
    if key_duty() or pad_chord("DPAD_DOWN") then want_duty = true end
    -- a pending dispatch call is taken with a single D-pad Right press
    -- (only while one is waiting, so the game keeps D-pad Right otherwise)
    local plain_right = offer ~= nil and not vise.input.pad_is_down("LB") and not vise.input.pad_is_down("RB")
        and vise.input.pad_just_pressed("DPAD_RIGHT")
    if key_accept() or pad_chord("DPAD_RIGHT") or plain_right then want_accept = true end
    -- pull over: a single D-pad Left tap while on duty (LB + D-pad Up still works)
    local plain_left = on_duty and not vise.input.pad_is_down("LB") and not vise.input.pad_is_down("RB")
        and vise.input.pad_just_pressed("DPAD_LEFT")
    if key_stop() or pad_chord("DPAD_UP") or plain_left then want_stop = true end
    if key_end() or pad_chord("DPAD_LEFT") then want_end = true end
    if key_transport() or pad_chord_rb("DPAD_RIGHT") then want_transport = true end
    if key_lights() or pad_chord_rb("DPAD_UP") then V.want_lights = true end
    if key_siren() or pad_chord_rb("DPAD_DOWN") then V.want_siren = true end
    if vise.input.pad_just_pressed("L3") then
        V.l3_taps += 1
        V.l3_timer = C.DOUBLE_TAP_S
    end
    if key_hud() then
        show_hud = not show_hud
        vise.storage.set("show_hud", show_hud)
        page:set_toggle("hud", show_hud)
    end

    if not vise.native.available() then
        return
    end

    GameUI.update()

    local me = player_ped()
    if me == nil then
        return
    end

    if V.UI ~= nil then
        local ok_ui, err_ui = pcall(V.UI.tick, step)
        if not ok_ui then
            log("ui kit tick failed, plain menus from now on: " .. tostring(err_ui))
            V.UI = nil
            V.stop_page = nil
            talk_open = false
        end
    end
    V.ui_busy = V.UI ~= nil and V.UI.busy()
    if V.UI ~= nil and not V.kit_hud_on then
        V.kit_hud_on = pcall(V.UI.hud, V.kit_hud)
    end
    if V.card_error ~= nil then
        log("document card failed: " .. V.card_error)
        V.card_error = nil
    end
    if V.card ~= nil and (stop == nil or stop.record ~= V.card.rec) then
        V.card = nil
    end
    if V.stop_page ~= nil and not V.ui_busy then
        V.stop_page = nil -- closed by the kit (B on the main page)
        talk_open = false
    end

    if V.menu_next ~= nil and not GameUI.is_menu_open() then
        local open_next = V.menu_next
        V.menu_next = nil
        open_next()
    end

    if not started then
        started = true
        read_screen_size()
        set_station_labels()
        refresh_station_blips()
        log(string.format("loaded; %d station(s)", #stations))
        if V.same_session() then
            V.resume_duty = V.saved_on_duty
        else
            V.forget_uniform()
            vise.storage.set("on_duty_saved", false)
        end
        V.stamp_session()
        if V.resume_duty then
            V.resume_duty = false
            V.resuming = true
            set_duty(me, true)
            V.resuming = false
            log("back on duty after the script reload")
        end
    end

    if V.want_screen_read then
        V.want_screen_read = false
        read_screen_size()
    end
    update_return()
    V.stamp_timer += step
    if V.stamp_timer >= C.STAMP_EVERY_S then
        V.stamp_timer = 0
        V.stamp_session()
        if V.save_loaded then
            V.save_loaded = false
            V.dress = nil
            V.forget_uniform()
            if on_duty then
                V.uniform_tries = 0
                V.wear_uniform(me)
            end
        end
    end
    V.update_uniform(me, step)
    if V.post_morph_timer >= 0 then
        V.post_morph_timer -= step
        if V.post_morph_timer < 0 and on_duty then
            call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", me, true)
            call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", me)
            issue_duty_kit(me)
        end
    end
    V.lights_timer -= step
    if V.lights_timer <= 0 then
        V.lights_timer = 0.5
        if on_duty then
            V.keep_lights(me)
        else
            V.lights_veh = nil
        end
    end
    -- lights only: keep the siren muted (re-applied each second)
    if V.mute_veh ~= nil then
        V.mute_timer -= step
        if V.mute_timer <= 0 then
            V.mute_timer = 1.0
            if valid(V.mute_veh) then
                call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", V.mute_veh, true)
            else
                V.mute_veh = nil
            end
        end
    end
    if V.siren_check_timer >= 0 then
        V.siren_check_timer -= step
        if V.siren_check_timer < 0 and V.siren_check_veh ~= nil and valid(V.siren_check_veh) then
            local ok_l, now_l = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", V.siren_check_veh)
            local ok_a, now_a = call("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON", "h->b", V.siren_check_veh)
            log(string.format("siren: 1 s later the car says lights=%s sound=%s",
                if ok_l then tostring(now_l) else "?", if ok_a then tostring(now_a) else "?"))
        end
    end
    if V.want_lights or V.want_siren then
        local lights, siren = V.want_lights, V.want_siren
        V.want_lights, V.want_siren = false, false
        toggle_emergency(me, lights, siren)
    end
    if V.l3_taps > 0 then
        V.l3_timer -= step
        -- wait out the window even after two presses: the game flips the
        -- lights on each press, and those flips must be done before we read
        if V.l3_timer <= 0 then
            local taps = V.l3_taps
            V.l3_taps = 0
            local car = vehicle_of(me)
            if car ~= nil and V.is_police_car(car) then
                toggle_emergency(me, false, false, taps)
            end
        end
    end
    -- adding / removing a station needs the same menu row twice within 5 s, so
    -- a stray press while navigating the menu with a pad changes nothing
    local kind = want_add_station
    if kind ~= nil then
        want_add_station = nil
        if confirm("add_" .. kind) then
            add_station(me, kind)
        else
            hint("PATROL", "Select \"Add " .. (if kind == "sheriff" then "sheriff's department" else "police station") .. " here\" again within 5 s to confirm.", 5)
        end
    end
    if want_remove_station then
        want_remove_station = false
        if confirm("remove") then
            remove_nearest_station(me)
        else
            hint("PATROL", "Select \"Remove nearest station\" again within 5 s to confirm.", 5)
        end
    end
    if V.want_restock then
        V.want_restock = false
        if not on_duty then
            hint("PATROL", "Go on duty first (" .. ctl("duty") .. ").", 4)
        elseif not near_station(me) then
            hint("PATROL", "Restock at one of your stations.", 4)
        else
            issue_duty_kit(me)
            hint("PATROL", "Health, armour and ammo restocked.", 4)
        end
    end
    if want_duty then
        want_duty = false
        toggle_duty(me)
        page:set_toggle("on_duty", on_duty)
    end

    if on_duty then
        if want_callout_now then
            want_callout_now = false
            if stop == nil and offer == nil then
                next_callout = 0
            end
        end
        if want_accept then
            want_accept = false
            accept_offer(me)
        end
        if want_stop then
            want_stop = false
            self_initiated_stop(me)
        end
        if want_end then
            want_end = false
            if stop ~= nil then
                clear_stop(true)
                hint("DISPATCH", "Callout ended.", 4)
            end
        end
        if want_transport then
            want_transport = false
            call_transport()
        end

        -- the game puts the wanted level back sometimes; keep it clear on duty
        slow_accum += step
        if slow_accum > 2 then
            slow_accum = 0
            call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", me)
        end

        update_search(me)
        update_dispatch(step)
        update_stop(me, step)
        update_prisoners(me, step)
    else
        if want_accept or want_stop or want_end or want_transport or want_callout_now then
            hint("PATROL", "You are off duty. Go on duty first (" .. ctl("duty") .. ").", 4)
        end
        want_accept, want_stop, want_end, want_transport, want_callout_now = false, false, false, false, false
    end

    V.update_voice(step)
    V.update_drive_on(step)

    hud_accum += step
    if hud_accum > 0.25 then
        hud_accum = 0
        update_station_prompts(me)
        update_hud(me)
    end
    blip_check_accum += step
    if blip_check_accum > 10 then
        blip_check_accum = 0
        check_station_blips()
    end
    -- every tick, so the icons stay pinned to the stations while the camera turns
    update_station_icons(me, step)
    update_targets(me, step)
    update_police_cars(me, step)
end)

-- ---------------------------------------------------------------------------
-- HUD (render thread: reads text only, never calls natives)
-- ---------------------------------------------------------------------------

vise.ui.on_hud(function()
    -- nothing on a loading screen: the tick stops there, or the screen is faded
    V.hud_frames = (V.hud_frames or 0) + 1
    if V.screen_shown == false or V.hud_frames > 20 then
        return
    end
    if V.ui_busy then
        return -- the stop page covers the screen; its card shows the results
    end
    for _, icon in icon_draws do
        local half = icon.size / 2
        vise.ui.draw_image(icon.image, icon.x - half, icon.y - icon.size, icon.size, icon.size, 1, 1, 1, 0.95)
        local text_w = #icon.label * 7
        vise.ui.draw_rect(icon.x - text_w / 2 - 5, icon.y + 2, text_w + 10, 18, 0.03, 0.06, 0.16, 0.7, 4.0)
        vise.ui.draw_text(icon.x - text_w / 2, icon.y + 3, icon.label, 1, 1, 1, 1)
    end

    local sd = V.suspect_draw
    if sd ~= nil then
        -- red diamond (two rotated-looking bars) with a label under it
        vise.ui.draw_rect(sd.x - 9, sd.y - 22, 18, 18, 0.9, 0.12, 0.12, 0.95, 4.0)
        vise.ui.draw_rect(sd.x - 4, sd.y - 17, 8, 8, 1, 1, 1, 0.95, 2.0)
        local w = #sd.label * 7
        vise.ui.draw_rect(sd.x - w / 2 - 5, sd.y + 2, w + 10, 18, 0.35, 0.03, 0.03, 0.8, 4.0)
        vise.ui.draw_text(sd.x - w / 2, sd.y + 3, sd.label, 1, 1, 1, 1)
    end

    if V.kit_hud_on and not V.hud_failed and V.UI ~= nil then
        return -- the kit draws the patrol HUD, the messages and the card
    end
    -- messages, stacked under the patrol box (or where it would be)
    local ty = 260 + (if show_hud and #hud_lines > 0 then 24 + #hud_lines * 20 else 0)
    for _, t in toasts do
        if t.expires > clock_s then
            local th = 34 + #t.lines * 18
            vise.ui.draw_rect(24, ty, 420, th, 0.03, 0.06, 0.16, 0.85, 6.0)
            vise.ui.draw_rect(24, ty, 4, th, 0.95, 0.75, 0.25, 1.0, 2.0)
            vise.ui.draw_text(38, ty + 7, t.title, 0.98, 0.8, 0.35, 1.0)
            for i, line in t.lines do
                vise.ui.draw_text(38, ty + 9 + i * 18, line, 0.92, 0.94, 1.0, 1.0)
            end
            ty += th + 8
        end
    end

    if not show_hud or #hud_lines == 0 then
        return
    end
    local x, y = 24, 260
    local w = 380
    local h = 14 + #hud_lines * 20
    vise.ui.draw_rect(x, y, w, h, 0.03, 0.06, 0.16, 0.82, 6.0)
    vise.ui.draw_rect(x, y, 4, h, if on_duty then 0.2 else 0.5, if on_duty then 0.45 else 0.5, if on_duty then 1.0 else 0.5, 1.0, 2.0)
    for i, line in hud_lines do
        local r, g, b = 0.9, 0.93, 1.0
        if i == 1 then
            r, g, b = 0.45, 0.68, 1.0
        elseif string.sub(line, 1, 8) == "PURSUIT:" or string.sub(line, 1, 9) == "DISPATCH:" then
            r, g, b = 1.0, 0.45, 0.4
        end
        vise.ui.draw_text(x + 14, y + 7 + (i - 1) * 20, line, r, g, b, 1.0)
    end
end)

-- ---------------------------------------------------------------------------
-- Cleanup
-- ---------------------------------------------------------------------------

local function cleanup()
    clear_stop(true)
    for _, p in prisoners do
        free_prisoner(p)
    end
    prisoners = {}
    clear_station_markers()
    clear_station_labels()
    icon_draws = {}
    if V.return_ped ~= nil then
        V.story_ped, V.return_ped = V.return_ped, nil
    end
    become_story_character(true)
    local me = player_ped()
    if me ~= nil and on_duty then
        call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", me, false)
        call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", saved_max_wanted)
    end
    on_duty = false
end

vise.on_unload(function(reason: string)
    if reason == "shutdown" then
        return -- natives are not available while the game closes
    end
    -- (storage writes here are lost in VISE 0.4.0; the tick keeps the state)
    cleanup()
end)

vise.events.on("vise.mods.restore_all", function()
    want_end = true
end)
