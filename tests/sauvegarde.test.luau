-- La sauvegarde du mod part une valeur a la fois : chaque ecriture fait attendre l'image.
local T = require("vise_test")
local store = require("leonida_dispatch/technique/store")

local FRAME = 1 / 40
local KEYS = { "xp", "duty_pay", "reputation", "shift", "misconduct", "duty_mode", "on_duty_saved", "our_blips" }

-- `n` images, en rendant la main au simulateur de temps en temps (budget d'execution par image)
local function frames_pass(n: number, fn: ((number) -> ())?)
    for i = 1, n do
        if fn ~= nil then
            fn(i)
        end
        store.tick(FRAME)
        if i % 100 == 0 then
            T.wait(16)
        end
    end
end

local function on_disk(): number
    local n = 0
    for _, key in KEYS do
        if vise.storage.get(key) ~= nil then
            n += 1
        end
    end
    return n
end

T.test("sauvegarde: au chargement, tout part directement", function()
    store.set("avant", 1)
    T.equal(vise.storage.get("avant"), 1)
    store.remove("avant")
    T.equal(vise.storage.get("avant"), nil)
end)

T.test("sauvegarde: huit valeurs d'un coup, jamais deux ecritures dans une image", function()
    store.tick(FRAME)
    for i, key in KEYS do
        store.set(key, i)
    end
    T.equal(on_disk(), 0, "rien pendant l'image de l'action")
    T.equal(store.get("reputation"), 3, "la lecture rend deja la nouvelle valeur")
    local before, frames = 0, 0
    while on_disk() < #KEYS and frames < 2400 do
        store.tick(FRAME)
        frames += 1
        local now = on_disk()
        T.truthy(now - before <= 1, "ecritures dans l'image " .. frames .. " : " .. (now - before))
        before = now
        if frames % 100 == 0 then
            T.wait(16)
        end
    end
    T.equal(on_disk(), #KEYS)
end)

T.test("sauvegarde: derniere valeur, copie, suppression", function()
    local list = { 1, 2 }
    store.set("liste", list)
    table.insert(list, 3) -- modifiee apres coup sans etre enregistree
    store.set("xp", 50)
    store.set("xp", 75)
    store.remove("duty_pay")
    T.equal(store.get("duty_pay"), nil)
    T.equal(#store.get("liste"), 2)
    frames_pass(800)
    T.equal(vise.storage.get("xp"), 75)
    T.equal(#vise.storage.get("liste"), 2)
    T.equal(vise.storage.get("duty_pay"), nil)
end)

T.test("sauvegarde: la fermeture du jeu ecrit tout ce qui attend", function()
    store.set("xp", 1234)
    store.set("shift", { arrests = 2 })
    store.remove("misconduct")
    store.flush()
    T.equal(vise.storage.get("xp"), 1234)
    T.equal(vise.storage.get("shift").arrests, 2)
    T.equal(vise.storage.get("misconduct"), nil)
end)

T.test("sauvegarde: les reperes qui changent sans arret font une seule ecriture par minute", function()
    local writes, last = 0, nil
    for i = 1, 2400 do -- 60 s, un repere cree ou retire quatre fois par seconde
        if i % 10 == 0 then
            store.set("our_blips", { i })
        end
        frames_pass(1)
        if i % 100 == 0 then
            T.wait(16)
        end
        local now = vise.storage.get("our_blips")
        now = if type(now) == "table" then now[1] else nil
        if now ~= last then
            writes, last = writes + 1, now
        end
    end
    T.truthy(writes >= 1 and writes <= 2, "ecritures : " .. writes)
    store.flush()
    T.equal(vise.storage.get("our_blips")[1], 2400)
end)

T.test("sauvegarde: rien pendant un combat, tout de suite apres", function()
    store.busy = true
    store.set("xp", 4321)
    frames_pass(1200) -- 30 s
    T.truthy(vise.storage.get("xp") ~= 4321)
    T.equal(store.get("xp"), 4321)
    store.busy = false
    for _ = 1, 4 do
        store.tick(FRAME)
    end
    T.equal(vise.storage.get("xp"), 4321)
end)

-- VISE refuse une sauvegarde de plus de 64 Ko : le meme refus qu'un disque plein
T.test("sauvegarde: une ecriture refusee est gardee puis refaite", function()
    store.flush()
    local big, n = string.rep("x", 1000), 0
    while n < 100 and vise.storage.set("plein" .. n, big) ~= false do
        n += 1
    end
    T.truthy(n < 100, "la sauvegarde doit etre pleine")
    store.set("mission", { texte = big })
    frames_pass(200)
    T.equal(vise.storage.get("mission"), nil, "le disque refuse")
    T.equal(#store.get("mission").texte, 1000, "la valeur n'est pas perdue")
    store.flush() -- ne tourne pas sans fin
    for i = 0, n do
        vise.storage.remove("plein" .. i)
    end
    frames_pass(1400) -- 35 s
    T.truthy(vise.storage.get("mission") ~= nil, "refaite quand la place revient")
end)

T.test("sauvegarde: la voiture achetee est sur le disque avant l'argent debite", function()
    store.busy = false
    frames_pass(400)
    vise.storage.remove("owned_models")
    store.set("duty_pay", 77)
    store.set("owned_models", { "voiture" })
    local frames = 0
    while vise.storage.get("duty_pay") ~= 77 and frames < 800 do
        frames_pass(1)
        frames += 1
    end
    T.truthy(frames < 800, "argent jamais ecrit")
    T.truthy(vise.storage.get("owned_models") ~= nil, "un plantage ici ferait perdre la voiture")
end)
