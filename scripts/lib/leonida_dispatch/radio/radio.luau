-- Leonida Dispatch: a single handheld police radio using VISE's own UI kit.
-- The UI handler only records a selection. The gameplay tick verifies and executes it once.
return function(M: any)
    local C, V = M.C, M.V
    local UI = function() return V.UI end
    local palette = {
        left = { 47, 124, 255, 1 }, right = { 232, 52, 62, 1 }, rim = { 43, 55, 68, 1 },
        screen = { 12, 27, 38, 1 }, header = { 23, 44, 58, 1 },
        row = { 27, 42, 54, 1 }, focus = { 38, 109, 144, 1 },
        white = { 244, 249, 253, 1 }, muted = { 162, 187, 200, 1 },
        dim = { 111, 130, 142, 1 }, cyan = { 126, 223, 236, 1 },
        green = { 126, 219, 164, 1 }, amber = { 255, 202, 111, 1 },
    }
    local police = palette
    local military = { -- olive case, amber focus
        left = { 122, 142, 58, 1 }, right = { 255, 190, 84, 1 }, rim = { 66, 74, 46, 1 }, screen = { 17, 24, 13, 1 }, header = { 40, 50, 28, 1 },
        row = { 35, 44, 25, 1 }, focus = { 110, 128, 48, 1 }, white = { 248, 250, 240, 1 }, muted = { 188, 198, 160, 1 },
        dim = { 128, 138, 104, 1 }, cyan = { 255, 190, 84, 1 }, green = { 172, 214, 98, 1 }, amber = { 255, 190, 84, 1 },
    }
    local categories = {
        central = "CENTRAL ET MISSIONS", citizen = "INTERACTION CITOYEN",
        support = "RENFORTS ET SECOURS", duty = "SERVICE ET EQUIPEMENT",
        vehicle = "VEHICULE", settings = "PARAMETRES", bindings = "RACCOURCIS CLAVIER", pads = "RACCOURCI MANETTE", display = "AFFICHAGE",
        missions = "CHOISIR UNE MISSION", codes = "CODES RADIO", orders = "ORDRES AU SUSPECT", languages = "LANGUES", voices = "LANGUE DES VOIX", transmissions = "TRANSMISSIONS RADIO",
    }
    local parents = { languages = "settings", voices = "settings", bindings = "settings", pads = "settings", display = "settings", missions = "central", codes = "central", orders = "citizen", transmissions = "central" }
    for id, title in V.central_titles or {} do categories[id] = title end
    for id, title in V.mil_titles or {} do categories[id] = title end
    for id, parent in V.central_parents or {} do parents[id] = parent end
    for id, parent in V.mil_parents or {} do parents[id] = parent end
    local transition_allowed = false
    local expected_dialog = false
    local processing_dialog = false
    local active: any = nil
    local pending: any = nil
    local transmissions = {}

    local binding_rows = {
        { "radio", "Ouvrir la radio" }, { "duty", "Prendre / quitter le service" },
        { "accept", "Accepter un appel" }, { "decline", "Refuser un appel" }, { "stop", "Faire ranger / interagir" },
        { "finish", "Terminer une intervention" }, { "command", "Donner un ordre" },
        { "backup", "Renforts" }, { "transport", "Transport de detenus" },
        { "lights", "Gyrophares" }, { "siren", "Sirene" }, { "pattern", "Mode lumineux" }, { "hud", "Afficher le HUD" },
        { "back", "Retour" },
    }

    local function row(label: string, id: string, description: string, enabled: boolean?, value: any?, badge: string?): any
        return { label = label, id = id, description = description, enabled = enabled ~= false, value = value, badge = badge }
    end

    local function own_rows(category: string, s: any): { any }?
        if category == "root" and not s.duty then
            local military = row("Service militaire", "page", "Avion de chasse, helicoptere et missions aeriennes.", true, "military", if s.mil then "ON" else nil)
            local settings = row("Parametres", "page", "Reglages et raccourcis modifiables.", true, "settings")
            if s.mil then return { military, settings } end -- a pilot has no use for the police pages
            return {
                row("Central et missions", "page", "Appels, statut de l'unite et codes radio.", false, "central"),
                row("Interaction citoyen", "page", "Controles, suspects, agents et scenes.", false, "citizen"),
                row("Renforts et secours", "page", "Police, poursuite, secours et depannage.", false, "support"),
                row("Service et equipement", "page", "Prise de service, vestiaire et garage.", true, "duty"),
                row("Vehicule", "page", "Gyrophares, sirene, modes lumineux et reparation.", false, "vehicle"),
                settings, military,
            }
        elseif category == "root" then
            return {
                row("Central et missions", "page", "Appels, statut de l'unite et codes radio.", s.duty, "central", if s.offer then "APPEL" else nil),
                row("Interaction citoyen", "page", "Controles, suspects, agents et scenes.", s.duty, "citizen"),
                row("Renforts et secours", "page", "Police, poursuite, secours et depannage.", s.duty, "support"),
                row("Service et equipement", "page", "Prise de service, vestiaire et garage.", true, "duty"),
                row("Vehicule", "page", "Gyrophares, sirene, modes lumineux et reparation.", s.duty, "vehicle"),
                row("Parametres", "page", "Reglages et raccourcis modifiables.", true, "settings"),
            }
        elseif category == "central" then
            return {
                row("Accepter l'appel", "accept", s.offer_title or "Aucun appel en attente.", s.duty and s.offer),
                row("Refuser l'appel", "decline", "Confier l'appel a une autre unite.", s.duty and s.offer),
                row("Demander une intervention", "callout", "Demander un nouvel appel au central.", s.duty and not s.busy and not s.offer),
                row("Choisir une mission", "page", "Catalogue des interventions de votre service.", s.duty and not s.busy and not s.offer, "missions"),
                row("Terminer l'intervention", "end", "Cloturer ou abandonner l'intervention en cours.", s.duty and s.busy),
                row("Codes radio", "page", "Statut, code 4, disponible, bien recu.", s.duty, "codes"),
                row(if V.radio_hold_dispatch then "Se declarer disponible" else "Se declarer occupe", "availability", "Suspendre ou reprendre les nouveaux appels automatiques.", s.duty and not s.busy and not s.offer),
                row("Historique radio", "page", "Relire les dernieres transmissions du central et des unites.", s.duty, "transmissions"),
            }
        elseif category == "transmissions" then
            local list = {}
            for _,t in transmissions do table.insert(list,row(t.body,"read_transmission",t.body,true,t.body)) end
            if #list==0 then table.insert(list,row("Aucune transmission", "read_transmission", "Les messages recents apparaitront ici.", false)) end
            return list
        elseif category == "missions" then
            local list = {}
            for _, k in C.CALLOUTS do
                if V.call_allowed_on_duty(k) then
                    local open = V.rep_weight(k) > 0
                    table.insert(list, row(k.title, "mission", if open then k.brief else "Il faut 50 de reputation pour cette mission.",
                        s.duty and not s.busy and not s.offer and open, k.id))
                end
            end
            return list
        elseif category == "codes" then
            return {
                row("Code 4 - scene securisee", "code", "Liberer les unites de renfort.", s.duty, "code4"),
                row("Demander mon statut", "code", "Interroger le central.", s.duty, "status"),
                row("10-8 - retour en service", "code", "Signaler que l'unite est disponible.", s.duty, "inservice"),
                row("10-4 - bien recu", "code", "Accuser reception.", s.duty, "copy"),
            }
        elseif category == "citizen" then
            return {
                row(s.interaction or "Interagir avec le citoyen", "stop", s.interaction_info or "Approchez-vous d'une personne ou faites ranger un vehicule.", s.duty),
                row("Donner un ordre", "page", "Visez d'abord un suspect pour choisir un ordre.", s.duty and s.threat, "orders"),
                row("Transport de detenus", "transport", "Demander la prise en charge d'un detenu.", s.duty and s.prisoners > 0),
                row("Parler a mon partenaire", "partner", "Gerer le collegue qui vous accompagne.", s.duty and s.partner),
                row("Renvoyer le partenaire", "dismiss", "Mettre fin a la patrouille en binome.", s.duty and s.partner),
            }
        elseif category == "orders" then
            local list = {}
            for i, command in C.COMMANDS or {} do
                table.insert(list, row(command.label, "command", "Donner cet ordre au suspect vise.", s.duty and s.threat and (not command.car or s.threat_car), i))
            end
            return list
        elseif category == "support" then
            return {
                row("Renfort de police", "unit", "Une unite vient vous assister.", s.duty, "assist"),
                row("Unites de poursuite (2)", "unit", "Mobiliser deux vehicules en poursuite.", s.duty and s.pursuit, "chase"),
                row("Securiser la voie", "unit", "Proteger un controle sur la route.", s.duty and s.secure, "lane"),
                row("Ambulance", "service", "Demander une assistance medicale.", s.duty, "ems"),
                row("Depanneuse", "service", "Faire enlever un vehicule.", s.duty, "tow"),
                row("Transport de detenus", "transport", "Demander un vehicule de transport.", s.duty and s.prisoners > 0),
                row("Renfort SWAT", "unit", "Une unite tactique NOOSE vient en renfort.", s.duty, "swat"),
                row("Soutien aerien", "air", "Demander un helicoptere pour suivre le suspect.", s.duty and s.pursuit),
                row("Barrage avec herses", "roadblock", "Installer un barrage sur la route du suspect.", s.duty and s.pursuit and V.roadblock==nil, "auto"),
                row("Poser une herse", "roadblock", "Deployer une herse devant vous, a pied.", s.duty and not s.in_car and V.roadblock==nil, "manual"),
                row("Retirer le barrage", "roadblock_clear", "Retirer les herses et les equipements du barrage.", s.duty and V.roadblock~=nil),
                row("Liberer les renforts", "dismiss_units", "Renvoyer les unites de police et le soutien aerien.", s.duty),
            }
        elseif category == "duty" then
            return {
                row(if s.duty then "Quitter le service" else "Prendre son service", "duty",
                    if s.duty then "Terminer la patrouille et consulter le bilan." else "Choisir patrouille classique ou SWAT au poste.",
                    s.duty or (s.station and not s.mil)),
                row("Vestiaire", "locker", "Uniformes, protection, munitions et soins.", s.duty and s.station),
                row("Armurerie", "armory", "Equiper et personnaliser les armes de service.", s.duty and s.station and not s.in_car),
                row("Garage de police", "garage", "Choisir un vehicule ou rejoindre le garage.", s.duty and not s.in_car),
                row("Lever une suspension", "suspension", "Autoriser la reprise de service au poste.", s.suspended),
            }
        elseif category == "vehicle" then
            return {
                row("Gyrophares", "lights", "Allumer ou eteindre les gyrophares.", s.duty and s.in_car),
                row("Sirene", "siren", "Activer ou couper la sirene.", s.duty and s.in_car),
                row("Mode lumineux", "pattern", "Changer le motif des gyrophares.", s.duty and s.in_car),
                row("Reparation rapide", "repair", "Reparer votre vehicule sur place pour $100.", s.duty),
                row("Garage de police", "garage", "Rejoindre le garage ou choisir un vehicule.", s.duty and not s.in_car),
            }
        elseif category == "settings" then
            return {
                row("Raccourcis clavier", "page", "Modifier les touches directement en jeu.", true, "bindings"),
                row("Raccourci manette", "page", "Choisir les boutons qui ouvrent la radio.", true, "pads"),
                row("Langue", "page", "Choisir la langue du mod.", true, "languages"),
                row("Langue des voix", "page", "Choisir la langue des voix.", true, "voices"),
                row("HUD et reperes", "page", "Visibilite, taille et place a l'ecran.", true, "display"),
                row("Clavier AZERTY", "preset", "Gyrophares A, mode lumineux Shift+A.", true, "azerty"),
                row("Clavier QWERTY", "preset", "Gyrophares Q, mode lumineux Shift+Q.", true, "qwerty"),
                row("Appels automatiques", "toggle", "Activer les appels du central.", true, "callouts", if s.callouts then "ON" else "OFF"),
                row("Voix du central", "toggle", "Activer les voix de la radio.", true, "voice", if V.voice_enabled then "ON" else "OFF"),
                row("Trafic radio", "toggle", "Ecouter les autres unites.", true, "chatter", if V.radio_chatter then "ON" else "OFF"),
                row("Sirene avec les feux", "toggle", "Les gyrophares allument aussi la sirene.", true, "siren_lights", if V.siren_with_lights then "ON" else "OFF"),
                row("Priorite de passage", "toggle", "Les vehicules font place aux gyrophares.", true, "yield", if C.YIELD_ON then "ON" else "OFF"),
                row("Uniforme de service", "toggle", "Equiper automatiquement l'uniforme au debut du service.", true, "uniform", if V.uniform_enabled then "ON" else "OFF"),
                row("Generer les suspects", "toggle", "Creer des suspects pour les interventions.", true, "suspects", if C.SUSPECT_OWN then "ON" else "OFF"),
                row("Evenements de patrouille", "toggle", "Rencontres et incidents au hasard dans la rue, sans repere.", true, "world", if V.world_on then "ON" else "OFF"),
                row("Filtrer les animaux", "toggle", "Empecher leur nouvelle apparition en service.", true, "animals", if V.animal_filter then "ON" else "OFF"),
                row("Mode petit PC", "toggle", "Moins de suspects et de renforts, jeu plus fluide.", true, "light", if V.light_mode then "ON" else "OFF"),
                row("Diagnostic performances", "toggle", "Activer le journal facultatif au prochain lancement.", true, "performance", if s.performance then "ON" else "OFF"),
                row("Aide et commandes", "help", "Consulter toutes les commandes du mod.", true),
            }
        elseif category == "display" then
            return {
                row("Interface de patrouille", "toggle", "Afficher le HUD.", true, "hud", if s.hud then "ON" else "OFF"),
                row("Taille du HUD", "hud_size", "Validez pour changer la taille.", true, nil, string.format("%d %%", V.hud_size * 100 + 0.5)),
                row("Place du HUD", "hud_place", "Validez pour changer de coin.", true, nil, C.HUD_PLACES[V.hud_place]),
                row("Reperes des suspects", "toggle", "Le triangle rouge a l'ecran. La carte ne change pas.", true, "suspect_marks",
                    if V.suspect_marks then "ON" else "OFF"),
                row("Icones des commissariats", "toggle", "Afficher les reperes des postes.", true, "icons", if s.icons then "ON" else "OFF"),
            }
        elseif category == "languages" then
            local list = {}
            if V.locale ~= nil then
                for _, language in V.locale.languages do
                    table.insert(list, row(language.name, "language", "Choisissez votre langue.", true, language.id,
                        if V.locale.current() == language.id then "ON" else nil))
                end
            end
            return list
        elseif category == "voices" then
            local on = V.voice_language
            local list = { row("Comme les textes", "voice_language", "Choisir la langue des voix.", true, "auto", if on == "auto" then "ON" else nil) }
            for _, language in V.voice_languages or {} do
                table.insert(list, row(language.name, "voice_language", "Choisir la langue des voix.", true, language.id,
                    if on == language.id then "ON" else nil))
            end
            return list
        elseif category == "pads" then
            local list = {}
            for _, p in C.RADIO_PADS do
                table.insert(list, row(p.label, "radio_pad", "Choisir les boutons qui ouvrent la radio.", true, p.id, if V.radio_pad == p then "ON" else nil))
            end
            return list
        elseif category == "bindings" then
            local list = {}
            for _, b in binding_rows do
                local text = V.binding_text(b[1])
                table.insert(list, row(b[2], "bind", "Validez puis appuyez sur la nouvelle touche, avec les modificateurs souhaites.", true, b[1], text))
            end
            table.insert(list, row("Reinitialiser les touches", "reset", "Restaurer les raccourcis par defaut.", true))
            return list
        end
        return nil
    end

    -- the pages above, with the services of radio/central.luau at their end (the advice on top of the first page)
    local function rows_for(category: string, s: any): { any }
        local list = own_rows(category, s)
        if list == nil and V.mil_rows ~= nil then
            local mine = V.mil_rows(category, s, row)
            if mine ~= nil then return mine end
        end
        if V.central_rows == nil then return list or {} end
        if list == nil then return V.central_rows(category, s, row) or {} end
        V.central_rows(category, s, row, list)
        return list
    end

    local function ready(): boolean
        return UI() ~= nil and V.ui_ready == true and not V.panel_off and not V.hud_failed
    end

    local function can_open(): boolean
        return ready() and V.show == nil and V.bk == nil and V.panel == nil
            and not UI().busy() and not M.GameUI.is_menu_open()
    end

    local function select_index(p: any, n: number)
        if #p.rows == 0 then return end
        p.sel = math.clamp(n, 1, #p.rows)
    end

    local function refresh(p: any, state: any)
        p.state = state
        if p.dialog == nil then
            p.rows = rows_for(p.category, state)
            select_index(p, p.sel)
        end
    end

    -- the cursor starts on "Central et missions" on duty (the advice is one step up), on "Service" off duty
    local function first_row(state: any): number
        if state.mil then return 1 end
        if not state.duty then return 4 end
        return if V.central_rows ~= nil then 2 else 1
    end

    local function change_page(p: any, category: string)
        if p.category == "root" then p.root_page = category end
        p.category = category
        M.log("radio: page " .. category)
        p.sel, p.notice, p.capture = if category == "root" then first_row(p.state) else 1, nil, nil
        refresh(p, p.state)
        if category == "root" then -- back on the page we come from: its place changes with the service
            for i, r in p.rows do
                if r.id == "page" and r.value == p.root_page then p.sel = i end
            end
        end
    end

    local function press(p: any, dt: number): boolean
        p.t += dt
        p.unseen = (p.unseen or 0) + dt
        if p.invalid or p.closing then return false end
        local I = UI().input
        if p.waiting then return true end
        if p.capture then
            if I.pressed("back") or vise.input.just_pressed("ESCAPE") then
                p.capture, p.notice = nil, "Modification annulee."
            else
                local captured = V.capture_binding()
                if captured ~= nil then
                    local ok, why = V.set_binding(p.capture, captured)
                    p.notice = why
                    if ok then
                        M.log("radio: binding saved " .. tostring(p.capture))
                        p.capture = nil
                        refresh(p, p.state)
                    end
                end
            end
            return true
        end
        local close = p.t > 0.10 and (V.bind_hit("radio") or V.radio_pad_hit())
        if close then
            return false
        elseif I.pressed("back") or vise.input.just_pressed("ESCAPE") then
            if p.dialog ~= nil then
                pending = { panel = p, cancel = true }
                p.waiting = true
                return true
            elseif p.category ~= "root" then
                change_page(p, parents[p.category] or "root")
                return true
            end
            return false
        elseif I.pressed("up") then
            if #p.rows > 0 then p.sel = (p.sel - 2) % #p.rows + 1 end
            p.notice = nil
        elseif I.pressed("down") then
            if #p.rows > 0 then p.sel = p.sel % #p.rows + 1 end
            p.notice = nil
        elseif I.pressed("accept") then
            local r = p.rows[p.sel]
            if r == nil then return true end
            if not r.enabled then
                p.notice = "Indisponible dans cette situation."
            elseif r.id == "page" then
                change_page(p, r.value)
            elseif r.id == "bind" then
                M.log("radio: remap " .. tostring(r.value))
                p.capture, p.notice = r.value, "Appuyez sur une nouvelle touche. Echap pour annuler."
            else
                local handoff = r.id == "locker" or r.id == "armory" or r.id == "garage"
                    or r.id == "help" or (r.id == "duty" and p.state.duty)
                pending = { panel = p, row = r, index = p.sel, handoff = handoff }
                p.waiting, p.notice = true, nil
                if handoff then
                    p.closing = true
                    return false
                end
            end
        end
        return true
    end

    -- The radio uses a compact layout. Latin text is drawn as complete text
    -- runs in the overlay, avoiding the expensive per-glyph image path.
    local function translated(value: string): string
        return if V.locale ~= nil then V.locale.text(value) else value
    end

    local function short(value: string, limit: number): string
        if V.locale == nil then
            return if #value > limit then string.sub(value, 1, limit - 3) .. "..." else value
        end
        local chars = V.locale.characters(value)
        local width = 0
        for _, ch in chars do width += ch[3] end
        if width <= limit then return value end
        local result = {}
        width = 0
        for _, ch in chars do
            if width + ch[3] > limit - 3 then break end
            width += ch[3]
            table.insert(result, ch[1])
        end
        return table.concat(result) .. "..."
    end

    local function layout(p: any): any
        local language = if V.locale ~= nil then V.locale.current() else "fr"
        local old = p.display
        if old ~= nil and old.rows == p.rows and old.sel == p.sel and old.notice == p.notice
            and old.language == language and old.capture == p.capture and old.offer == p.state.offer then
            return old
        end
        local count = #p.rows
        local first = math.clamp(p.sel - 4, 1, math.max(1, count - 4))
        local visible = {}
        for index = first, math.min(count, first + 4) do
            local item = p.rows[index]
            local badge = item.badge or (if item.id == "page" then ">" elseif not item.enabled then "-" else "")
            table.insert(visible, {
                label = short(translated(item.label), if badge ~= "" then 27 else 33),
                badge = short(translated(badge), 9),
                enabled = item.enabled, selected = index == p.sel,
            })
        end
        local chosen = p.rows[p.sel]
        local detail = p.notice or (if chosen ~= nil then chosen.description else "Aucune action disponible.")
        if p.capture then detail = "Appuyez sur une nouvelle touche. Echap pour annuler." end
        local detail_lines = if V.locale ~= nil then V.locale.wrap(translated(detail), 42) else { translated(detail) }
        p.display = {
            rows = p.rows, sel = p.sel, notice = p.notice, language = language, capture = p.capture, offer = p.state.offer,
            entries = visible, first = first, detail = detail_lines,
            title = short(translated(p.title or categories[p.category] or "RADIO DE SERVICE"), 33),
            status = translated(if p.state.mil then "SERVICE MILITAIRE" elseif p.state.duty then (if p.state.swat then "NOOSE / SWAT" else "EN SERVICE") else "HORS SERVICE"),
            page = string.format("%02d / %02d", p.sel, count),
        }
        return p.display
    end

    -- The hand-held radio is one picture (tools/build-radio.py); only what is on its screen is drawn here.
    -- W, H = the picture; SX, SY = the top left corner of its screen (362 x 520).
    local W, H, SX, SY = 500, 920, 69, 288
    local function render(p: any, box: any, text: any, image: any, native: boolean)
        local data = layout(p)
        local mil = p.state.mil
        palette = if mil then military else police
        image(if mil then "leonida_dispatch/radio/radio_mil.png" else "leonida_dispatch/radio/radio.png", 0, 0, W, H)
        local function fill(x, y, w, h, color) box(SX + x, SY + y, w, h, color) end
        local function put(value, x, y, size, color, max) text(value, SX + x, SY + y, size, color, max) end
        fill(5, 5, 352, 508, palette.screen)
        fill(5, 5, 352, 36, palette.header)
        fill(5, 41, 176, 3, palette.left)
        fill(181, 41, 176, 3, palette.right)
        put("LEONIDA DISPATCH", 18, 16, 16, palette.white)
        put(if mil then "FAUCON" else "FRITIX", 284, 18, 12, palette.muted, 62)
        local on = if p.state.duty or mil then palette.green else palette.dim
        fill(18, 57, 8, 8, on)
        put(data.status, 33, 55, 13, on, if p.state.offer then 220 else 300)
        if p.state.offer then
            fill(270, 51, 74, 20, palette.amber)
            put(translated("APPEL"), 278, 55, 13, palette.screen, 60)
        end
        put(data.title, 18, 82, 18, palette.white, 250)
        put(data.page, 290, 85, 12, palette.muted, 54)
        for i, item in data.entries do
            local ry = 110 + (i - 1) * 50
            fill(18, ry, 326, 45, if item.selected then palette.focus else palette.row)
            if item.selected then fill(18, ry, 4, 45, palette.cyan) end
            put(item.label, 32, ry + 15, 15, if item.enabled then palette.white else palette.dim, if item.badge ~= "" then 232 else 302)
            if item.badge ~= "" then
                put(item.badge, if item.badge == ">" then 326 else 276, ry + 16, 12, if item.selected then palette.white else palette.muted, 60)
            end
        end
        local count = #p.rows
        if count > 5 then -- where you are in a long page
            fill(349, 110, 3, 245, palette.row)
            fill(349, 110 + 245 * (data.first - 1) / count, 3, 245 * 5 / count, palette.cyan)
        end
        fill(18, 366, 326, 1, palette.rim)
        for i = 1, math.min(#data.detail, if native then 1 else 3) do
            put(data.detail[i], 20, 378 + (i - 1) * 20, 13, if p.notice ~= nil then palette.amber else palette.muted, 322)
        end
        fill(18, 456, 158, 44, palette.row)
        fill(186, 456, 158, 44, palette.row)
        put(translated(if V.pad then "B  RETOUR" else "ECHAP / RETOUR"), 28, 471, 14, palette.muted, 138)
        put(translated(if V.pad then "A  VALIDER" else "ENTREE  VALIDER"), 196, 471, 14, palette.white, 138)
    end

    local function native_radio(): boolean
        -- The game's text atlas is required for the alphabets VISE's
        -- inexpensive Latin text overlay does not have.
        return V.locale ~= nil and V.locale.needs_images()
    end

    local function paint_radio(p: any, detailed: boolean)
        local d = UI().draw
        do
            local scale = 0.8 * math.min(d.height() / 1080, d.width() / 900, 1) -- 736 px high out of 1080
            local x, y = d.width() - (W + 14) * scale, d.height() - (H + 20) * scale
            local function box(rx, ry, rw, rh, color) d.rect(x + rx * scale, y + ry * scale, rw * scale, rh * scale, color) end
            local function text(value, rx, ry, size, color, max_width)
                if d.count == nil or d.count() < 334 then
                    V.put(value, x + rx * scale, y + ry * scale, size * scale * 1.13, "condensed", color, nil, if max_width then max_width * scale else nil)
                end
            end
            local function image(path, rx, ry, rw, rh)
                V.picture(path, x + rx * scale, y + ry * scale, rw * scale, rh * scale, { 255, 255, 255, 1 })
            end
            render(p, box, text, image, not detailed)
        end
    end

    -- VISE's overlay does not run in every setup (frame generation, some runners). With a controller the open radio takes
    -- the stick and the buttons from the game, so an invisible one looks like a frozen character: the game draws it instead.
    C.RADIO_UNSEEN_S = 0.4
    local function paint(p: any, is_top: boolean)
        if not is_top then return end
        local d = UI().draw
        -- Notifications and documents continue to use their existing game HUD.
        if V.draw_radio_toast ~= nil then V.draw_radio_toast(p.toast) end
        if V.own_ui_ready ~= nil and V.own_ui_ready() then
            V.record(paint_radio, p, true)
        elseif native_radio() or p.unseen > C.RADIO_UNSEEN_S then
            paint_radio(p, false)
        end
        -- Keep the original document card separate from the radio. A long result
        -- has priority; the card can appear as soon as the sprite budget permits.
        if p.dialog ~= nil and V.card ~= nil and V.draw_doc ~= nil and (d.count == nil or d.count() < 120) then
            V.draw_doc(30, 120)
        end
    end

    local function store_response(p: any, t: any)
        p.response = { title = t.title, text = t.body or table.concat(t.lines, " "), lines = t.lines }
        p.toast = t
    end

    function V.radio_message(t: any)
        if t.body~=nil and (t.title=="RADIO" or t.title=="DISPATCH" or t.title=="CENTRAL" or t.title=="PURSUIT") then
            table.insert(transmissions,1,{title=t.title,body=t.body})
            if #transmissions>15 then table.remove(transmissions) end
        end
        if active ~= nil and V.panel == active and (processing_dialog or active.dialog == nil) then
            if t.prompt == nil then store_response(active, t) end
        end
    end

    function V.radio_draw_panel(w: number, h: number): boolean
        local p = active
        if p == nil or V.panel ~= p then return false end
        if native_radio() or (V.own_ui_ready ~= nil and V.own_ui_ready()) then return true end
        local shown = p.unseen <= C.RADIO_UNSEEN_S
        p.unseen = 0
        if not shown then return true end -- the game has drawn it for this frame
        -- a little larger than the usual one: the letters of this overlay have a fixed size
        local scale = math.min(math.clamp(0.88 * math.min(h / 1080, w / 1500), 0.8, 1), h / (H + 20))
        local x, y = w - (W + 14) * scale, h - (H + 20) * scale
        local ui = M.overlay or vise.ui
        local function box(rx, ry, rw, rh, c)
            ui.draw_rect(x + rx * scale, y + ry * scale, rw * scale, rh * scale, c[1] / 255, c[2] / 255, c[3] / 255, c[4], 3)
        end
        local function text(value, rx, ry, _size, c, _max_width)
            -- VISE's default Latin font renders one text run, not one image per character.
            ui.draw_text(x + rx * scale, y + ry * scale, value, c[1] / 255, c[2] / 255, c[3] / 255, c[4])
        end
        local function image(path, rx, ry, rw, rh)
            (ui.draw_image or vise.ui.draw_image)(path, x + rx * scale, y + ry * scale, rw * scale, rh * scale, 1, 1, 1, 1)
        end
        render(p, box, text, image, false)
        return true
    end

    local function open(p: any, state: any): boolean
        p.id, p.state, p.sel, p.step, p.paint, p.unseen = "radio", state, p.sel or 1, press, paint, 0
        if p.rows == nil then refresh(p, state) end
        if V.panel_open(p) then
            active = p
            return true
        end
        return false
    end

    function V.open_radio(category: string?): boolean
        if active ~= nil and V.panel == active then
            if category ~= nil and active.dialog == nil then change_page(active, category) end
            return true
        end
        if not can_open() then return false end
        local state = M.context()
        local page = category or "root"
        local sel = if page == "root" then first_row(state) else 1
        return open({ category = page, sel = sel }, state)
    end

    function V.radio_may_open_dialog(): boolean
        return active ~= nil and V.panel == active and (transition_allowed or expected_dialog)
    end

    function V.radio_dialog(title: string, entries: { any }, opts: any): (boolean, string?)
        local reuse = V.radio_may_open_dialog()
        if not reuse and not can_open() then
            if active ~= nil or V.panel ~= nil or (UI() ~= nil and UI().busy()) then return false, "radio occupee" end
            return M.GameUI.menu(entries, opts)
        end
        local list = {}
        for i, entry in entries do
            local label = if type(entry) == "table" then entry.text else entry
            local enabled = type(entry) ~= "table" or entry.enabled ~= false
            local info = if type(entry) == "table" then entry.description else nil
            if info == nil and #tostring(label) > 30 then info = label end -- too long for its line: whole text below
            table.insert(list, row(tostring(label), "dialog", info or (if enabled then "Selectionnez pour executer cette action." else "Action momentanement indisponible."),
                enabled, i, if type(entry) == "table" then entry.badge else nil))
        end
        if reuse then
            local p = active
            p.dialog_selections = p.dialog_selections or {}
            if p.title ~= nil then p.dialog_selections[p.title] = p.sel end
            p.category, p.title, p.rows, p.dialog = opts.return_to or "citizen", title, list, opts
            p.sel, p.notice = math.clamp(p.dialog_selections[title] or 1, 1, math.max(1, #list)), nil
            M.log("radio: dialogue " .. title)
            return true, nil
        end
        local p = { category = opts.return_to or "citizen", title = title, rows = list, dialog = opts,
            dialog_selections = {}, sel = 1 }
        if open(p, M.context()) then return true, nil end
        return M.GameUI.menu(entries, opts)
    end

    function V.radio_active(): boolean
        return active ~= nil or pending ~= nil
    end

    -- Y is a contextual shortcut to the same action as the Citizen page.
    -- Outside a nearby interaction it leaves the game's Y input untouched, and so it does next to the player's own car.
    function V.talk_in_reach(me: string, stopped: any, scene_near: any, cop_near: any): boolean
        if M.vehicle_of(me) ~= nil then return false end
        local function car_first(d: number): boolean -- Y opens the car door then
            return V.car_first ~= nil and V.car_first(me, d)
        end
        if stopped ~= nil and stopped.stage == "stopped" then
            local driver_distance = if M.valid(stopped.driver) then M.distance(me, stopped.driver) else 999
            local car_distance = if M.valid(stopped.vehicle) then M.distance(me, stopped.vehicle) else 999
            local d = math.min(driver_distance, car_distance)
            return d <= C.TALK_KEY_M and not car_first(d)
        end
        return scene_near ~= nil or (cop_near ~= nil and M.valid(cop_near) and not car_first(M.distance(me, cop_near)))
    end

    function V.radio_quick_talk(me: string, stopped: any, scene_near: any, cop_near: any): boolean
        if V.talk_open or V.cop_menu_open then return false end
        if V.talk_in_reach(me, stopped, scene_near, cop_near) then
            M.action("stop", nil, me)
            return true
        end
        return false
    end

    function V.radio_shortcuts(): boolean
        return active ~= nil and V.panel == active and not active.capture and not active.waiting and not active.closing
    end

    function V.radio_holds_target(): boolean
        return active ~= nil and active.t < 14 and (active.category == "root" or active.category == "citizen" or active.category == "orders")
    end

    local function return_from_dialog(p: any)
        local category = p.dialog.return_to or "citizen"
        p.dialog, p.title, p.dialog_selections = nil, nil, {}
        V.talk_open, V.cop_menu_open, V.duty_menu_open = false, false, false
        change_page(p, category)
    end

    function V.close_radio_dialog()
        if active ~= nil and active.dialog ~= nil then
            if pending ~= nil and pending.panel == active then pending = nil end
            return_from_dialog(active)
        end
    end

    local function valid_dialog(opts: any): boolean
        return opts.valid == nil or opts.valid()
    end

    local function run_dialog(p: any, job: any)
        local opts = p.dialog
        if not valid_dialog(opts) then
            return_from_dialog(p)
            return
        end
        local before = if M.latest_message ~= nil then M.latest_message() else nil
        processing_dialog = true
        local callback = if job.cancel then opts.on_cancel else opts.on_select
        local ok, err = true, nil
        if callback ~= nil then ok, err = pcall(callback, job.index) end
        processing_dialog = false
        local after = if M.latest_message ~= nil then M.latest_message() else nil
        if after ~= nil and after ~= before then store_response(p, after) end
        local next_menu = V.menu_next
        V.menu_next = nil
        if not ok then
            M.log("radio interaction: " .. tostring(err))
            if p.dialog ~= nil then return_from_dialog(p) end
            p.notice = "Interaction impossible."
            return
        end
        if p.dialog ~= opts then return end
        if not valid_dialog(opts) then return_from_dialog(p); return end
        if not job.cancel and next_menu == nil then next_menu = opts.reopen end
        if next_menu ~= nil then
            transition_allowed = true
            local reopened, why = pcall(next_menu)
            transition_allowed = false
            if not reopened then M.log("radio dialogue: " .. tostring(why)) end
            if p.dialog ~= opts then return end
        end
        return_from_dialog(p)
    end

    -- Execute the queued action once, on the gameplay tick rather than the UI callback.
    function V.radio_tick(me: string, dt: number)
        expected_dialog = false
        local p = active
        if p == nil then return end
        local job = pending
        pending = nil
        if not M.available(me) then
            if V.panel == p and UI() ~= nil then pcall(UI().unfocus, p) end
            if p.dialog ~= nil then return_from_dialog(p) end
            active = nil
            return
        end
        if V.panel ~= p and (job == nil or not job.handoff) then
            if p.dialog ~= nil then return_from_dialog(p) end
            active = nil
            return
        end
        if job ~= nil and job.panel == p then
            p.waiting = false
            if p.dialog ~= nil then
                run_dialog(p, job)
            elseif job.row ~= nil then
                local r, state = job.row, M.context()
                local valid_row = false
                for _, candidate in rows_for(p.category, state) do
                    if candidate.id == r.id and candidate.value == r.value and candidate.enabled then
                        valid_row = true
                        break
                    end
                end
                if job.handoff then active = nil end
                if valid_row then
                    expected_dialog = r.id == "stop" or r.id == "partner" or (r.id == "duty" and not state.duty)
                    if expected_dialog then
                        p.response, p.toast, p.dialog_selections = nil, nil, {}
                    end
                    local ok, note = pcall(M.action, r.id, r.value, me)
                    if not ok then M.log("radio action: " .. tostring(note)) end
                    if V.panel == p then
                        p.notice = if ok then note else "Operation impossible."
                        refresh(p, M.context())
                    end
                elseif V.panel == p then
                    p.notice = "Indisponible dans cette situation."
                    refresh(p, state)
                end
            end
        elseif p.dialog ~= nil and not valid_dialog(p.dialog) then
            return_from_dialog(p)
        end
        if active == p then
            p.refresh_t = (p.refresh_t or 0) + dt
            if p.refresh_t >= 0.5 then
                p.refresh_t = 0
                refresh(p, M.context())
            end
        end
    end
end
