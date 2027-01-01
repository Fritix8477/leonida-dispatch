-- Leonida Dispatch: police work with consequences.
-- Part of leonida_dispatch.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.
--
--  * Reputation 0-100 (storage "reputation", start 50): clean work raises it,
--    mistakes lower it. High reputation brings more serious calls, low brings
--    fewer; under C.REP_WARN Internal Affairs warns, under C.REP_SUSPEND the
--    player is suspended and starts again at C.REP_WARN. Citizens and street (storage "career") are two more, also 0-100:
--    how people talk to the officer. The same good deed counts less each time in a shift.
--  * Evidence in court: an arrest becomes a case; at booking every charge needs
--    the check that proves it (breath test for DUI, ID for a warrant, ...).
--    Nothing proven = case dismissed.
--  * Shift report: everything of one shift is counted in V.shift (storage
--    "shift") and summed up when the player goes off duty.
-- Every event comes in through V.note(event, ...).

local store = require("leonida_dispatch/technique/store")

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, add_xp = M.log, M.hint, M.add_xp

    C.REP_START = 50
    C.REP_WARN = 30
    C.REP_SUSPEND = 10
    C.REP_GOOD = 75
    C.REP = {
        arrest_ok = 3, arrest_bad = -8,
        ticket_ok = 2, ticket_weak = 1, ticket_bad = -4,
        release_clean = 2, release_warn = 1, release_bad = -4,
        pursuit = 3,
        case_solid = 2, case_part = 0, case_dismissed = -4,
        force_review = -5, force_bad = -25,
    }

    -- citizens, street
    local PEOPLE = {
        arrest_ok = { 0, 1 }, arrest_bad = { -6, 0 }, ticket_weak = { -1, 0 }, ticket_bad = { -3, 0 },
        release_clean = { 1, 0 }, release_warn = { 2, 0 }, release_bad = { 0, -2 }, pursuit = { 0, 3 },
        case_dismissed = { -1, -1 }, force_review = { -5, 1 }, force_bad = { -20, 2 },
    }
    C.REP_SPECIAL = 50 -- raids and hostage calls only from here on
    C.ESCAPED_MAX = 8

    local saved = store.get("reputation")
    V.rep = if type(saved) == "number" then math.clamp(saved, 0, 100) else C.REP_START

    local career: any = store.get("career")
    career = if type(career) == "table" then career else {}
    for _, key in { "citizens", "street" } do
        career[key] = if type(career[key]) == "number" then math.clamp(career[key], 0, 100) else C.REP_START
    end
    career.escaped = if type(career.escaped) == "table" then career.escaped else {}
    V.career = career

    local function new_shift(): any
        return {
            secs = 0, xp = 0, pay = 0, rep0 = V.rep,
            arrests = 0, citations = 0, warnings = 0, releases = 0, pursuits = 0,
            cases_ok = 0, cases_lost = 0, mistakes = 0, force = 0,
            seen = {}, -- good deeds so far, by who + why
        }
    end
    local s0 = store.get("shift")
    V.shift = if type(s0) == "table" and type(s0.xp) == "number" then s0 else new_shift()

    local function save_shift()
        store.set("shift", V.shift)
    end

    -- on duty, every tick: shift time, saved every 30 s
    V.shift_save_s = 0
    function V.shift_tick(dt: number)
        V.shift.secs = (V.shift.secs or 0) + dt
        V.shift_save_s += dt
        if V.shift_save_s >= 30 then
            V.shift_save_s = 0
            save_shift()
        end
    end

    -- the same good deed again: three times in full, then every second time, from the tenth on every fourth
    local function counts(key: string): boolean
        local seen = V.shift.seen or {}
        V.shift.seen = seen
        local n = (seen[key] or 0) + 1
        seen[key] = n
        return n <= 3 or n % (if n < 10 then 2 else 4) == 0
    end

    -- opt: true = no suspension from this, "citizens" / "street" = that reputation instead of the department's
    function V.change_rep(delta: number, why: string, opt: any?)
        if delta == 0 then
            return
        end
        if opt == "citizens" or opt == "street" then
            if delta < 0 or counts(opt .. " " .. why) then
                career[opt] = math.clamp(career[opt] + delta, 0, 100)
                store.set("career", career)
                log(string.format("%s reputation %d (%s)", opt, career[opt], why))
            end
            return
        end
        local keep_duty = opt == true
        local before = V.rep
        V.rep = math.clamp(V.rep + delta, 0, 100)
        store.set("reputation", V.rep)
        log(string.format("reputation %d -> %d (%s)", before, V.rep, why))
        if not keep_duty and delta < 0 and V.rep < C.REP_SUSPEND then
            hint("AFFAIRES INTERNES", "Trop de plaintes contre vous. Vous etes suspendu. Votre dossier recommence a votre retour.", 10)
            V.rep = C.REP_WARN
            store.set("reputation", V.rep)
            V.want_suspend = true
        elseif V.rep < C.REP_WARN and before >= C.REP_WARN then
            hint("AFFAIRES INTERNES", "Les plaintes s'accumulent. le central vous gardera sur des appels mineurs jusqu'a ce que votre dossier s'ameliore.", 9)
        elseif V.rep >= C.REP_GOOD and before < C.REP_GOOD then
            hint("FELICITATION", "Votre travail propre a ete remarque. le central vous confie desormais des appels serieux.", 8)
        end
    end

    -- one line of C.REP: all three at once
    local function move_rep(id: string, why: string, keep_duty: boolean?)
        V.change_rep(C.REP[id], why, keep_duty)
        local p = PEOPLE[id]
        if p ~= nil then
            V.change_rep(p[1], why, "citizens")
            V.change_rep(p[2], why, "street")
        end
    end

    function V.clear_suspension(clock: number)
        if V.want_suspend or V.suspended_until > clock then
            V.want_suspend = false
            V.suspended_until = 0
            hint("AFFAIRES INTERNES", "Suspension levee. Vous pouvez reprendre votre service au commissariat.", 6)
        else
            hint("AFFAIRES INTERNES", "Aucune suspension en cours.", 4)
        end
    end

    -- Serious calls include armed incidents, likely pursuits and wanted suspects.
    local function serious(k: any): boolean
        return k.shootout ~= nil or (k.flee or 0) >= 0.4 or (k.warrant or 0) >= 0.5 or k.start_pursuit == true
    end

    -- weight factor for V.pick_kind
    function V.rep_weight(k: any): number
        if (k.id == "raid" or k.id == "hostage") and V.rep < C.REP_SPECIAL and V.duty_mode ~= "swat" then
            return 0
        elseif k.id == "fugitive" and #career.escaped > 0 then
            return 2 -- somebody who got away is seen again
        end
        if not serious(k) then
            return 1
        end
        if V.rep < C.REP_WARN then
            return 0.3
        elseif V.rep >= C.REP_GOOD then
            return 1.6
        end
        return 1
    end

    -- ---------------------------------------------------------------------
    -- Evidence: each reason to arrest and the check that proves it
    -- ---------------------------------------------------------------------
    local function charges_of(r: any): { any }
        local list: { any } = {}
        local function add(text: string, proof: string?, how: string?)
            table.insert(list, { text = text, proven = proof == nil or r[proof] == true, how = how })
        end
        if r.warrant then
            add("Outstanding warrant" .. (if r.warrant_for then " (" .. string.lower(r.warrant_for) .. ")" else ""),
                "checked", "ID check")
        end
        if r.stolen then
            add("Vehicle theft", "plate_run", "plate check")
        end
        if r.dui then
            add("Driving under the influence", "breath_tested", "breath test")
        end
        if r.drugs == true then
            add("Under the influence of drugs", "drug_tested", "drug test")
        end
        if r.evaded then
            add("Fleeing a police officer", nil, nil) -- the officer saw it
        end
        if r.lied then
            add("Giving a false name", nil, nil)
        end
        if r.attacked then
            add("Attacking a police officer", nil, nil)
        end
        if r.contraband ~= nil and r.contraband.arrest then
            add("Possession: " .. string.lower(r.contraband.text), "searched", "vehicle search")
        end
        if r.carry ~= nil and r.carry.arrest then
            add("Possession: " .. string.lower(r.carry.text), "frisked", "frisk")
        end
        if r.thrown ~= nil and r.thrown.arrest then
            add("Possession: " .. string.lower(r.thrown.text), "thrown_found", "search where they ran")
        end
        if r.gun_dropped then
            add("Armed with a firearm", "gun_secured", "secured weapon")
        end
        if r.gun_in_car then
            add("Unregistered firearm in the car", "gun_secured", "secured weapon")
        end
        if r.crime_arrest == true and r.crime ~= nil then
            add(if r.crime == "theft" then "Theft" else "Crime reported by a witness: " .. r.crime, nil, nil)
        end
        if r.crime == "drunk" and (r.bac or 0) >= 0.15 then
            add("Public intoxication", "breath_tested", "breath test")
        end
        return list
    end

    -- the case goes with the prisoner; decided at booking
    function V.make_case(r: any): any
        return { name = r.name, charges = charges_of(r) }
    end

    -- something thrown away on the run was picked up: also after the arrest, until the booking
    function V.evidence_found(r: any, how: string?)
        for _, p in M.prisoners() do
            for _, c in if p.case ~= nil and p.case.name == r.name then p.case.charges else {} do
                if c.how == (how or "search where they ran") then
                    c.proven = true
                end
            end
        end
    end

    -- somebody got away: one day they are seen again (a "fugitive" call), with the old name and a warrant
    function V.escaped(r: any)
        if r == nil then
            return
        end
        table.insert(career.escaped, { name = r.true_name or r.name, age = r.age, address = r.address })
        if #career.escaped > C.ESCAPED_MAX then
            table.remove(career.escaped, 1)
        end
        store.set("career", career)
        V.change_rep(-3, "a suspect got away", "street")
        log("career: " .. (r.true_name or r.name) .. " got away")
    end
    function V.comeback(kind: any, rec: any)
        if kind.id ~= "fugitive" or #career.escaped == 0 then
            return
        end
        local e = table.remove(career.escaped, 1) :: any
        store.set("career", career)
        rec.name, rec.age, rec.address, rec.true_name = e.name, e.age, e.address, nil
        rec.warrant, rec.warrant_for = true, "Fleeing the police"
        rec.honest, rec.nervous = false, true
        log("career: " .. e.name .. " is back")
        hint("DISPATCH", "You know this one: " .. e.name .. " got away from you before.", 8)
    end

    local function court(case: any)
        if case == nil or #case.charges == 0 then
            return
        end
        local filed, dropped, missing = {}, {}, {}
        local tr = if V.locale ~= nil then V.locale.text else function(text) return text end -- a joined list cannot be looked up
        local german = V.locale ~= nil and V.locale.current() == "de" -- its nouns keep their capital
        local function charge(text: string): string
            return if german then tr(text) else string.lower(tr(text))
        end
        for _, c in case.charges do
            if c.proven then
                table.insert(filed, charge(c.text))
            else
                table.insert(dropped, charge(c.text))
                local how = if c.how ~= nil then tr(c.how) else nil
                if how ~= nil and not table.find(missing, how) then
                    table.insert(missing, how)
                end
            end
        end
        local sh = V.shift
        if #filed == 0 then
            sh.cases_lost += 1
            sh.mistakes += 1
            add_xp(-40, "plainte contre " .. case.name .. " dismissed")
            hint("COUR", string.format("Affaire contre %s rejetee : aucune preuve. Vous n'avez jamais fait de %s.",
                case.name, table.concat(missing, tr(" ou "))), 9)
            move_rep("case_dismissed", "affaire rejetee")
        elseif #dropped > 0 then
            sh.cases_ok += 1
            hint("COUR", string.format("%s charge de %s. Abandonne faute de preuves : %s (pas de %s).",
                case.name, table.concat(filed, ", "), table.concat(dropped, ", "),
                table.concat(missing, ", ")), 9)
            V.change_rep(C.REP.case_part, "cas en partie prouve")
        else
            sh.cases_ok += 1
            add_xp(20, "des arguments solides contre " .. case.name)
            hint("COUR", string.format("%s charge de %s. Chaque accusation est etayee par des preuves.",
                case.name, table.concat(filed, ", ")), 8)
            V.change_rep(C.REP.case_solid, "boitier solide")
        end
        log(string.format("court: %s filed %d, dropped %d", case.name, #filed, #dropped))
    end

    -- ---------------------------------------------------------------------
    -- Shift report: the card of lib/leonida_dispatch/affichage/screens.luau, a text notice without the UI kit
    -- ---------------------------------------------------------------------
    function V.shift_report()
        local sh = V.shift
        local mins = math.floor((sh.secs or 0) / 60)
        local rep_d = V.rep - (sh.rep0 or V.rep)
        local text = string.format(
            "%d min  ·  %d arrests  ·  %d tickets  ·  %d warnings  ·  %d pursuits  ·  cases %d won / %d lost  ·  %d mistakes  ·  %s%d XP  ·  %s$%d  ·  reputation %d (%s%d)",
            mins, sh.arrests, sh.citations, sh.warnings, sh.pursuits, sh.cases_ok, sh.cases_lost, sh.mistakes,
            if sh.xp >= 0 then "+" else "", sh.xp, if sh.pay >= 0 then "+" else "-", math.abs(sh.pay),
            V.rep, if rep_d >= 0 then "+" else "", rep_d)
        log("shift report: " .. text)
        if V.want_report == nil or not V.want_report(sh) then
            hint("RAPPORT DE SERVICE", text, 14)
        end
    end

    function V.note(event: string, a: any, b: any)
        local sh = V.shift
        if event == "xp" then
            sh.xp += a
            sh.pay += b or 0
        elseif event == "duty" then
            if a then
                if not V.resuming then -- a script reload keeps the shift going
                    V.shift = new_shift()
                end
            else
                V.pay_salary(sh.pay)
                if sh.xp ~= 0 or sh.arrests + sh.citations + sh.releases + sh.pursuits > 0 then
                    V.shift_report()
                end
            end
        elseif event == "arrest" then
            if a then
                move_rep("arrest_ok", "arrestation legale")
            else
                sh.mistakes += 1
                move_rep("arrest_bad", "arrestation injustifiee")
            end
        elseif event == "booked" then
            sh.arrests += 1
            if a ~= nil and V.booked_names ~= nil then
                V.booked_names[a.name] = true
            end
            court(a)
        elseif event == "ticket" then
            if a then
                sh.citations += 1
                move_rep(if b then "ticket_ok" else "ticket_weak", "ticket")
            else
                sh.mistakes += 1
                move_rep("ticket_bad", "billet conteste")
            end
        elseif event == "release" then
            sh.releases += 1
            if a == "bad" then
                sh.mistakes += 1
                move_rep("release_bad", "laisser partir un suspect pouvant etre arrete")
            elseif a == "warn" then
                sh.warnings += 1
                move_rep("release_warn", "avertissement verbal")
            else
                move_rep("release_clean", "arret poli")
            end
        elseif event == "pursuit" then
            sh.pursuits += 1
            move_rep("pursuit", "poursuite terminee")
        elseif event == "force" then
            sh.force += 1
            sh.mistakes += 1
            move_rep(if a == "review" then "force_review" else "force_bad", "recours a la force", true)
        end
        save_shift()
    end
end
