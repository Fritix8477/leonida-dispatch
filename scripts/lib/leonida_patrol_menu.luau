-- Leonida Patrol: the F4 menu (Extensions & Custom Menus), rebuilt 2026-12-12.
-- The mission picker is available alongside the duty and settings pages. The diagnostic pages are optional.
-- The bridge knows no sub-pages: every page is one line in vise-menu's list.
-- Nothing is built at load: one stage per tick, because every entry costs VM steps (20000 per handler and tick).
-- Callbacks only set flags (menu_bridge swallows their errors); the work happens in the main tick.
-- Part of leonida_patrol.luau; the main script calls the returned function once.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, want = M.log, M.want
    local MenuBridge = M.MenuBridge

    local bridge: any = nil
    local raw_seen: any = nil
    local duty: any, settings: any, places: any = nil, nil, nil
    local tests: any, tools: any, missions: any = nil, nil, nil
    local stages: { () -> () } = {}
    local sync_t = 0.0
    V.menu_ready = false
    V.dev_menus = vise.storage.get("dev_menus") == true

    -- vise-menu keeps the state of a toggle by its id and ignores what the script says afterwards ("On duty" read OFF
    -- on duty, 2026-12-12). So a toggle gets a new id whenever the script changes it, and once per script start.
    local gen = (tonumber(vise.storage.get("menu_gen")) or 0) % 100000
    local function fresh_id(page: any, item: any, key: string)
        gen += 1
        item.id = key .. ".g" .. tostring(gen)
        page._items_by_id[item.id] = item
    end
    local function switch(page: any, key: string, label: string, about: string, value: boolean, fn: (boolean) -> ())
        page:add_toggle(key, label, about, value, fn)
        fresh_id(page, page._items_by_id[key], key)
    end
    local function set_switch(page: any, key: string, value: boolean)
        local item = page ~= nil and page._items_by_id[key] or nil
        if item ~= nil and item.value ~= value then
            item.value = value
            fresh_id(page, item, key)
            bridge._dirty = true
        end
    end

    -- "Alt+P or LB + D-pad Down", with the player's own key bindings
    local function both(name: string): string
        local controls = C.CONTROLS and C.CONTROLS[name]
        return if controls ~= nil then controls[1] .. " ou " .. controls[2] else ""
    end

    local function build_duty()
        duty = bridge:add_menu("leonida_patrol", "Leonida Patrol", "Votre service : service, appels, secours, radio.")
        duty:add_action("duty", "Prendre son service", both("duty") .. ", dans un commissariat.", function()
            want("duty")
        end)
        duty:add_action("clear_suspension", "Lever la suspension", "Autorise la reprise du service au commissariat.", function()
            V.want_clear_suspension = true
        end)
        duty:add_action("callout_now", "Demander une intervention au central", "Le central vous appelle aussitot.", function()
            want("callout")
        end)
        duty:add_action("accept", "Accepter l'appel en attente", both("accept") .. " pendant qu'un appel est en attente.", function()
            want("accept")
        end)
        duty:add_action("traffic_stop", "Faire ranger le vehicule devant vous", both("stop") .. ".", function()
            want("stop")
        end)
        duty:add_action("end_callout", "Terminer l'intervention ou le controle", both("finish") .. ".", function()
            want("end")
        end)
        duty:add_action("backup", "Demander des renforts", C.CONTROLS.backup[1] .. ". Choisissez un renfort de police, une ambulance ou une depanneuse.", function()
            V.want_backup = true
        end)
        duty:add_action("transport", "Demander un transport de detenus", both("transport") .. ".", function()
            want("transport")
        end)
        duty:add_action("dismiss_partner", "Renvoyer mon collegue", "Parlez a un agent a pied pour l'inviter en patrouille.", function()
            V.want_dismiss = true
        end)
        duty:add_action("restock", "Ouvrir le vestiaire", "Protection, munitions, reparations et vehicule. En service, au poste.", function()
            V.want_restock = true
        end)
    end

    local function build_radio()
        for _, t in {
            { "r_code4", "Radio: scene is safe", "Code 4. Backup can clear.", "code4" },
            { "r_status", "Radio: ask for my status", "Dispatch tells you what you are working on.", "status" },
            { "r_inservice", "Radio: back in service", "10-8. You are free for the next call.", "inservice" },
            { "r_copy", "Radio: understood", "10-4.", "copy" },
        } do
            local code = t[4]
            duty:add_action(t[1], t[2], t[3], function()
                V.radio_want = code
            end)
        end
    end

    local function build_help()
        duty:add_action("controls", "Afficher les commandes", "Fermez ce menu pour les lire.", function()
            V.controls_want = true
        end)
        duty:add_action("intro", "Introduction : demarrer ou arreter", "Cinq etapes pour apprendre le metier.", function()
            V.intro_want = "toggle"
        end)
    end

    local function build_settings()
        settings = bridge:add_menu("leonida_patrol_settings", "Leonida Patrol : Parametres", "Appels, voix, HUD, uniforme.")
        local function keep(key: string, flag: string): (boolean) -> ()
            return function(on: boolean)
                V[flag] = on
                vise.storage.set(key, on)
            end
        end
        switch(settings, "callouts", "Appels du central", "Des appels aleatoires arrivent pendant que vous etes en service.", M.get("callouts"), function(on: boolean)
            want("set_callouts", on)
        end)
        switch(settings, "voice", "Voix du central", "Le central vous parle a la radio.", V.voice_enabled, function(on: boolean)
            V.voice_enabled = on
            vise.storage.set("dispatch_voice", on)
            if not on then
                V.voice_queue = {}
            end
        end)
        switch(settings, "r_chatter", "Trafic radio des autres unites", "De courts textes d'autres unites de temps en temps.", V.radio_chatter,
            keep("radio_chatter", "radio_chatter"))
        switch(settings, "hud", "HUD de patrouille", C.CONTROLS.hud[1] .. ".", M.get("hud"), function(on: boolean)
            want("set_hud", on)
        end)
        switch(settings, "own_suspects", "Generer les suspects des appels", "La voiture ou la personne suspecte d'un appel est creee pour l'appel. Eteint : une voiture ou une personne au hasard a proximite, comme auparavant.", C.SUSPECT_OWN == true, function(on: boolean)
            C.SUSPECT_OWN = on
            vise.storage.set("own_suspects", on)
        end)
        switch(settings, "icons", "Icones des commissariats", "Bouclier ou etoile sur chaque station.", M.get("icons"), function(on: boolean)
            want("set_icons", on)
        end)
        switch(settings, "animals", "Pas d'animaux en service", "Bloque l'apparition de nouveaux animaux pendant le service (filtre d'apparition VISE 0.5.0). Les animaux deja presents restent.", V.animal_filter == true,
            keep("animal_filter", "animal_filter"))
        settings:add_action("screen", "Taille de l'ecran de l'icone : " .. M.screen_name(), "Changez-le si les icones de la station se trouvent au mauvais endroit.", function()
            V.screen_preset = V.screen_preset % #C.SCREEN_PRESETS + 1
            vise.storage.set("icon_screen_preset", V.screen_preset)
            settings:set_label("screen", "Taille de l'ecran de l'icone : " .. M.screen_name())
            V.want_screen_read = true
        end)
    end

    local function build_uniform()
        switch(settings, "uniform", "Mettre l'uniforme automatiquement", "On : partir en service vous habille immediatement. Off : vous conservez vos propres vetements jusqu'a ce que vous utilisiez la boutique d'uniformes dans les vestiaires.", V.uniform_enabled, function(on: boolean)
            V.uniform_enabled = on
            vise.storage.set("uniform_on_duty", on)
            if on and V.morph_enabled then
                V.morph_enabled = false
                vise.storage.set("morph_on_duty", false)
            end
        end)
        settings:add_action("save_look", "Uniforme : utilisez ce que je porte maintenant", "Vous obtenez exactement ce look en service, jusqu'a ce que le jeu redemarre.", function()
            V.save_look_want = true
        end)
        settings:add_action("forget_look", "Uniforme : retour au standard", "Oublie le look que vous avez enregistre.", function()
            V.forget_look_want = true
        end)
        switch(settings, "morph", "Jouez en tant qu'officier (experimental)", "Vous prenez le relais d'un officier de service a proximite. Peut planter le jeu ; n'economisez pas pendant que vous etes l'officier.", V.morph_enabled, function(on: boolean)
            V.morph_enabled = on
            vise.storage.set("morph_on_duty", on)
            if on and V.uniform_enabled then
                V.uniform_enabled = false
                vise.storage.set("uniform_on_duty", false)
            end
        end)
        switch(settings, "dev", "Afficher les menus de tests", "Affiche les cas forces et outils de diagnostic.", V.dev_menus, function(on: boolean)
            V.dev_menus = on
            vise.storage.set("dev_menus", on)
        end)
    end

    local function build_places()
        places = bridge:add_menu("leonida_patrol_places", "Leonida Patrol : Lieux", "Vos positions, garage automobile, gares, teleportation.")
        places:add_action("save_pos", "Sauvegarder ma position", "Ecrit ou vous vous situez et dans quelle direction vous regardez.", function()
            V.place_want = "save"
        end)
        places:add_action("drop_pos", "Supprimer la derniere position enregistree", "", function()
            V.place_want = "drop"
        end)
        places:add_action("shop_spot", "Placer le garage ici", "Les vehicules apparaissent ici, dans la direction de votre regard.", function()
            V.shop_set_want = true
        end)
        places:add_action("add_police", "Ajouter un commissariat de police ici", "Appuyez deux fois pour confirmer.", function()
            want("station", "police")
        end)
        places:add_action("add_sheriff", "Ajouter le service du sherif ici", "Appuyez deux fois pour confirmer.", function()
            want("station", "sheriff")
        end)
        places:add_action("remove_station", "Retirer le commissariat le plus proche", "Dans un rayon de 60 m. Appuyez deux fois pour confirmer.", function()
            want("remove_station")
        end)
        V.places_page = places -- the teleport module adds one entry per station
    end

    local function build_cheats()
        local cheats = bridge:add_menu("leonida_patrol_cheats", "Leonida Patrol : XP et argent", "Donnez ou prenez de l'XP et des taxes.")
        for _, t in {
            { "c_xp_p100", "Give 100 XP", "xp", 100 }, { "c_xp_p1000", "Give 1000 XP", "xp", 1000 },
            { "c_xp_m100", "Take 100 XP", "xp", -100 }, { "c_xp_m1000", "Take 1000 XP", "xp", -1000 },
            { "c_xp_reset", "Reset XP to 0", "xp", nil },
            { "c_pay_p100", "Give $100", "pay", 100 }, { "c_pay_p1000", "Give $1000", "pay", 1000 },
            { "c_pay_m100", "Take $100", "pay", -100 }, { "c_pay_m1000", "Take $1000", "pay", -1000 },
            { "c_pay_reset", "Reset duty pay to $0", "pay", nil },
        } do
            local e = t
            cheats:add_action(e[1], e[2], "", function()
                V.cheat_want = e
            end)
        end
    end

    -- ---------------------------------------------------------------------
    -- Test pages (Settings -> "Afficher les menus de tests")
    -- ---------------------------------------------------------------------
    local function build_tests()
        tests = bridge:add_menu("leonida_patrol_test", "Leonida Patrol : appels de test", "Demarrez un appel immediatement (en service).")
        for _, t in {
            { "t_flee", "Driver: runs at once", "Flees at the pull-over or when it sees your lights.", "traffic", "flee_early" },
            { "t_late", "Driver: stops, then runs", "Drives off when you walk up.", "traffic", "flee_late" },
            { "t_stall", "Driver: ignores you", "Keeps driving until the siren is on.", "traffic", "stall" },
            { "t_comply", "Driver: cooperative", "Pulls over and waits.", "traffic", "comply" },
            { "t_ty_coward", "Type: coward", "Runs at once; gives up when you fire.", "traffic", "coward" },
            { "t_ty_hothead", "Type: hothead", "Rams you, gets out and insults you.", "traffic", "hothead" },
            { "t_ty_gambler", "Type: gambler", "Never brakes, never gives up while the car runs.", "traffic", "gambler" },
            { "t_ty_pro", "Type: cold pro", "Walk up, then walk away: runs on foot.", "traffic", "pro" },
            { "t_ty_drunk", "Type: drunk", "Weaves and brakes for no reason.", "traffic", "drunk" },
            { "t_ty_loudmouth", "Type: loudmouth", "Runs, rolls slowly beside your car, then floors it.", "traffic", "loudmouth" },
            { "t_ty_runaway", "Type: runaway", "Stops, leaves the car and runs.", "traffic", "runaway" },
            { "t_ty_stubborn", "Type: stubborn", "Stays in the car until it is damaged.", "traffic", "stubborn" },
            { "t_ty_maniac", "Type: maniac", "Random directions.", "traffic", "maniac" },
            { "t_ty_clever", "Type: clever", "Feints turns.", "traffic", "clever" },
            { "t_armed", "Driver: armed", "Pulls over, then attacks or runs.", "robbery", "comply", true },
            { "t_shoplift", "On foot: cooperative", "Walk up and talk.", "shoplift", "comply" },
            { "t_foot_flee", "On foot: runs away", "Bolts when you get within 11 m.", "shoplift", "flee_early" },
            { "t_drunk", "On foot: refuses the first talk", "", "drunk", "stall" },
            { "t_far", "Far away: stolen car", "300 m to 1.5 km away.", "stolen", "far" },
            { "t_foot_far", "Far away: disturbance on foot", "At a bar, shop or gas station.", "disturbance", "far" },
        } do
            local e = t
            tests:add_action(e[1], e[2], e[3], function()
                V.test = { kind = e[4], mood = e[5], label = e[2], armed = e[6] }
                log("test menu: clicked '" .. e[2] .. "'")
            end)
        end
        -- test person right in front of you (to remove: this loop and "if t.ahead" in V.run_test)
        for _, t in {
            { "t_ahead_comply", "In front of me: cooperative", "Shoplifter, does not run.", "shoplift", "comply" },
            { "t_ahead_flee", "In front of me: runs at once", "Shoplifter, bolts right away.", "shoplift", "flee_early" },
            { "t_ahead_stall", "In front of me: refuses first talk", "Disturbance.", "disturbance", "stall" },
        } do
            local e = t
            tests:add_action(e[1], e[2], e[3], function()
                V.test = { kind = e[4], mood = e[5], label = e[2], ahead = true }
                log("test menu: clicked '" .. e[2] .. "'")
            end)
        end
    end
    local function build_missions()
        missions = bridge:add_menu("leonida_patrol_missions", "Leonida Patrol : Tester une mission",
            "Choisissez une intervention puis fermez F4. En service SWAT, appels a haut risque uniquement.")
    end

    -- One entry per call type, with the normal dispatch path.
    local function build_calls(from: number, to: number)
        for i = from, math.min(to, #C.CALLOUTS) do
            local k = C.CALLOUTS[i]
            local kind_id, title = k.id, k.title
            missions:add_action("ta_" .. kind_id, title, k.brief, function()
                V.test = { kind = kind_id, label = title, dispatch = true }
            end)
        end
    end

    local function build_tools()
        tools = bridge:add_menu("leonida_patrol_tools", "Leonida Patrol : Outils de tests", "Pieces automobiles et experiences. Peut mal se comporter.")
        for i, part in C.POLICE_PARTS do
            local at = i
            tools:add_action("ppart_" .. tostring(at), "Piece de voiture eteinte/allumee : " .. part.name, "", function()
                V.part_want = at
            end)
        end
        for _, t in {
            { "modcmp", "Car parts: compare with a normal car", "Stand next to a patrol car. Press again to stop.", "compare" },
            { "modtest_next", "Car parts: take off one by one", "6 s each. Press again to stop.", "auto" },
            { "modtest_restore", "Car parts: put all back", "", "restore" },
        } do
            local what = t[4]
            tools:add_action(t[1], t[2], t[3], function()
                V.modtest_want = what
            end)
        end
        tools:add_action("wpn_part", "Test d'arme : fixer une piece (pistolet)", "Tenez le pistolet. Non verifie : peut planter.", function()
            V.weapon_test_want = "part"
        end)
        tools:add_action("wpn_anim", "Test d'arme : inspecter l'animation", "Nom du clip suivant a chaque pression.", function()
            V.weapon_test_want = "anim"
        end)
        tools:add_action("modscan", "Pieces detachees automobiles : ecrire la liste dans le journal", "", function()
            V.modscan_want = true
        end)
    end
    local function build_experiments()
        tools:add_action("native_ping", "Plugin natif : ping", "Repondez dans le journal.", function()
            V.native_ping_want = true
        end)
        tools:add_action("native_give_test", "Une personne armee m'attaque (5 s)", "Personne la plus proche a moins de 25 m, photos reelles.", function()
            V.native_fight_want = true
        end)
        tools:add_action("native_ped_fight", "Une personne armee en attaque une autre (5 s)", "Tous deux a moins de 25 m, aucun agent.", function()
            V.native_fight_want = "ped"
        end)
        tools:add_action("group_test", "L'officier rejoint mon groupe / part", "Officier le plus proche a pied a moins de 25 m.", function()
            V.group_want = true
        end)
        tools:add_action("combat_test", "Le collegue attaque le suspect (5 s)", "A besoin d'un collegue et d'un appel. Peut planter le jeu.", function()
            V.want_combat_test = true
        end)
    end

    -- the test pages come and go with the switch
    local dev_built, dev_listed = false, false
    local function update_dev()
        if V.dev_menus and not dev_built then
            dev_built, dev_listed = true, true
            table.insert(stages, build_tests)
            table.insert(stages, build_tools)
            table.insert(stages, build_experiments)
        elseif dev_built and #stages == 0 and V.dev_menus ~= dev_listed then
            dev_listed = V.dev_menus
            for _, p in { tests, tools } do
                if p ~= nil then
                    local at = table.find(bridge._shared, p)
                    if dev_listed and at == nil then
                        table.insert(bridge._shared, p)
                    elseif not dev_listed and at ~= nil then
                        table.remove(bridge._shared, at)
                    end
                end
            end
            bridge._dirty = true
        end
    end

    -- Every tick. True while a stage was built: the main tick does nothing else then (step budget).
    function V.menu_build(): boolean
        if bridge == nil then
            bridge = MenuBridge.new()
            -- The last click stays in the command file: without this a new script version would run it again. Compare the
            -- text, not the number: vise-menu counts from 1 again every game start (2026-12-12).
            pcall(function()
                raw_seen = vise.menu.poll_cmd()
            end)
            for _, f in { build_duty, build_radio, build_help, build_settings, build_uniform, build_places, build_cheats, build_missions } do
                table.insert(stages, f)
            end
            for from = 1, #C.CALLOUTS, 10 do
                local at = from
                table.insert(stages, function()
                    build_calls(at, at + 9)
                end)
            end
        end
        if #stages == 0 then
            if not V.menu_ready then
                V.menu_ready = true
                vise.storage.set("menu_gen", gen + 50) -- room for the switches changed while playing
            end
            update_dev()
        end
        local f = table.remove(stages, 1)
        if f == nil then
            return false
        end
        local ok, err = pcall(f)
        if not ok then
            log("menu: a page could not be built: " .. tostring(err))
        end
        return true
    end

    -- every tick once the pages exist: clicks in, changes out
    function V.menu_tick(dt: number)
        local ok, raw = pcall(vise.menu.poll_cmd)
        if ok and type(raw) == "string" and #raw > 0 and raw ~= raw_seen then
            raw_seen = raw
            bridge._last_seq = 0 -- accept the click whatever its number is
            bridge:dispatch_command_json(raw)
        end
        sync_t += dt
        if sync_t < 0.25 then
            return
        end
        sync_t = 0.0
        if duty ~= nil then
            duty:set_label("duty", if M.get("duty") then "Terminer le service" else "Prendre son service")
        end
        set_switch(settings, "hud", M.get("hud"))
        set_switch(settings, "uniform", V.uniform_enabled == true)
        set_switch(settings, "morph", V.morph_enabled == true)
        if bridge:is_dirty() then
            bridge:sync(false)
        end
    end
end
