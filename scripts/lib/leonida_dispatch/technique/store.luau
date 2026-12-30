-- Leonida Dispatch : la sauvegarde sans a-coups.
-- vise.storage.set reecrit tout le fichier et fait attendre l'image : 8 ms sur un disque libre, 200 ms et plus quand le
-- jeu sauvegarde en meme temps. Une prise de service ou une faute en faisait une dizaine dans la meme image.
-- Ici les valeurs attendent en memoire, puis partent une par une. La lecture rend toujours la derniere valeur.
-- A garder sur vise.storage : les commandes que les plugins lisent dans le fichier (native.luau, air_support.luau).
-- Un seul exemplaire pour tout le mod : require rend la meme table partout.
local store: any = {}

local HOLD_S = 0.4     -- laisse les changements d'une meme action se regrouper
local GAP_S = 0.5      -- entre deux ecritures
local SLOW_MS = 30     -- au-dela, le disque est occupe...
local SLOW_GAP_S = 5.0 -- ...on le laisse finir
-- Ce qui change sans arret attend plus longtemps : une seule ecriture pour tous les changements d'ici la. Journal du
-- 2026-12-22 : les reperes de carte partaient a chaque creation (jusqu'a 145 ms), les routes toutes les 20 s.
local PATIENT: { [string]: number } = {
    our_blips = 45, road_pts = 60, work = 12, session_ms = 8, dispatch_rotation = 20, shift = 20, shift_orders = 12,
    xp = 4, duty_pay = 4, reputation = 4, misconduct = 4, arrests = 4, citations = 4, pursuits_won = 4,
    career = 4, police_models = 45, traffic_ped_flags = 45,
}
local RETRY_S = 30     -- ecriture refusee (disque plein, fichier pris, sauvegarde de 64 Ko pleine) : nouvel essai apres ce temps
local BUSY_S = 60      -- en plein combat ou en poursuite (store.busy), tout attend jusque-la

store.busy = false

local waiting: any = {}         -- cle -> { value = ... } (value nil = a supprimer)
local order: { string } = {}    -- cles en attente, la plus ancienne d'abord
local live = false              -- avant la premiere image, tout part directement (VISE valide le chargement en bloc)
local wait_s = 0.0
local count, spent, worst, since = 0, 0.0, 0.0, 0.0 -- pour le journal

local vt: any = (vise :: any).time
local clock: any = if vt ~= nil then vt.clock else nil

local function copy(v: any): any
    if type(v) ~= "table" then
        return v
    end
    local out: any = {}
    for k, x in v do
        out[k] = copy(x)
    end
    return out
end

local function same(a: any, b: any): boolean
    if type(a) ~= "table" or type(b) ~= "table" then
        return a == b
    end
    for k, x in a do
        if not same(x, b[k]) then
            return false
        end
    end
    for k in b do
        if a[k] == nil then
            return false
        end
    end
    return true
end

local function put(key: string, value: any)
    if waiting[key] == nil then
        table.insert(order, key)
        waiting[key] = { age = 0.0 }
    end
    waiting[key].value = copy(value) -- l'attente part du premier changement : une valeur qui bouge sans cesse part quand meme
end

function store.get(key: string): any
    local w = waiting[key]
    if w ~= nil then
        return copy(w.value)
    end
    return vise.storage.get(key)
end

function store.set(key: string, value: any): any
    if not live then
        return vise.storage.set(key, value)
    end
    put(key, value)
    return true
end

function store.remove(key: string): any
    if not live then
        return vise.storage.remove(key)
    end
    put(key, nil)
    return true
end

-- la valeur en attente a cette place ; vrai si le disque a servi
local function write_one(at: number): boolean
    local key = table.remove(order, at) :: string
    local value = waiting[key].value
    waiting[key] = nil
    if same(value, vise.storage.get(key)) then
        return false
    end
    local ok, done
    if value == nil then
        ok, done = pcall(vise.storage.remove, key)
    else
        ok, done = pcall(vise.storage.set, key, value)
    end
    if not ok or done == false then
        vise.log("leonida_dispatch: store: '" .. key .. "' not saved, new try later: " .. tostring(done))
        put(key, value)
        waiting[key].retry = RETRY_S
    end
    return true
end

-- la premiere cle dont l'attente est finie
local function due(): number?
    for i, key in order do
        local w = waiting[key]
        if w.age >= (w.retry or (if store.busy then BUSY_S else (PATIENT[key] or HOLD_S))) then
            return i
        end
    end
    return nil
end

-- a chaque image : une ecriture au plus
function store.tick(dt: number)
    live = true
    wait_s = math.max(0, wait_s - dt)
    for _, key in order do
        waiting[key].age += dt
    end
    while wait_s <= 0 do
        local at = due()
        if at == nil then
            break
        end
        local key = order[at]
        local t0 = if clock ~= nil then clock() else 0
        if write_one(at) then
            wait_s = GAP_S
            local ms = if clock ~= nil then (clock() - t0) * 1000 else 0
            count, spent, worst = count + 1, spent + ms, math.max(worst, ms)
            if ms >= SLOW_MS then
                wait_s = SLOW_GAP_S
                vise.log(string.format("leonida_dispatch: store: disk busy, '%s' took %.0f ms", key, ms))
            end
        end
    end
    since += dt
    if since >= 120 then
        if count > 0 then
            vise.log(string.format("leonida_dispatch: store: %d writes in %.0f s, %.0f ms on average, %.0f ms worst", count, since,
                spent / count, worst))
        end
        count, spent, worst, since = 0, 0.0, 0.0, 0.0
    end
end

-- fermeture du jeu : tout part maintenant
function store.flush()
    for _ = 1, #order do -- une fois chacune : une ecriture refusee revient dans la file
        write_one(1)
    end
end

return store
