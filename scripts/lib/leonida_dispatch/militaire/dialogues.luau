-- Leonida Dispatch, service militaire : parler par radio a un equipage.
-- Une conversation = des echanges. L'equipage dit quelque chose, le joueur a trois reponses (croix gauche, haut, droite ou
-- 1, 2, 3 : pas de menu, l'avion reste pilotable), et le score monte ou descend. La mission decide de la suite avec ce score.
-- Un pirate a un caractere : le meme ton ne marche pas avec tous. Ses phrases donnent l'indice.
return function(M: any)
    local D: any = { now = nil }
    local ANSWER_S = 18

    -- calme : rassurer ; ferme : donner un ordre ; ruse : proposer un marche
    local PROFILES = {
        { id = "desespere", calme = 17, ferme = -13, ruse = 3, asks = {
            "N'approchez pas ! Je n'ai plus rien a perdre, vous comprenez ?",
            "Ils m'ont tout pris. Personne ne m'a jamais ecoute.",
            "Ma fille... elle ne sait meme pas que je suis ici.",
            "Je ne voulais blesser personne. Je ne sais plus quoi faire.",
        } },
        { id = "cupide", calme = 2, ferme = -7, ruse = 17, asks = {
            "Dix millions, et l'avion atterrit en douceur. C'est simple.",
            "Le temps, c'est de l'argent. Le votre surtout.",
            "J'ai deux cents passagers. Faites-moi une offre serieuse.",
            "Mon associe trouve que vous etes lents a payer.",
        } },
        { id = "amateur", calme = 6, ferme = 17, ruse = -8, asks = {
            "Euh... on controle cet avion, d'accord ? Reculez !",
            "Attendez, c'est un vrai avion de chasse, ca ?",
            "On n'avait pas prevu l'armee, nous !",
            "Mon pote veut arreter. Moi, je sais pas.",
        } },
        { id = "fanatique", calme = -5, ferme = 9, ruse = -9, asks = {
            "Leonida va se souvenir de ce jour.",
            "Vos menaces ne changent rien. La cible est choisie.",
            "Nous ne voulons pas d'argent. Nous voulons etre vus.",
            "Regardez bien par le hublot, pilote. C'est l'histoire.",
        } },
    }
    local ANSWERS = {
        calme = {
            "Je vous ecoute. Personne ne tirera tant qu'on se parle.",
            "Vous comptez pour quelqu'un. Posons cet avion ensemble.",
            "Respirez. Dites-moi ce qui s'est passe.",
            "Il n'est pas trop tard. Tout le monde peut rentrer.",
        },
        ferme = {
            "Ici l'armee. Suivez-moi et posez-vous immediatement.",
            "Mon missile est verrouille. Changez de cap maintenant.",
            "C'est termine. Virez vers l'aeroport, dernier avis.",
            "Rendez les commandes au pilote. Tout de suite.",
        },
        ruse = {
            "L'argent est pret a l'aeroport. Venez le chercher.",
            "On vous prepare un second avion, plein de carburant.",
            "La presse vous attend au sol. Posez-vous et parlez.",
            "Liberez les enfants et je transmets vos demandes.",
        },
    }
    local GOOD = { "... D'accord. Continuez de parler.", "Peut-etre que vous avez raison.", "On change de cap. Doucement, hein !", "Mon ami baisse son arme." }
    local BAD = { "Ne me prenez pas pour un idiot !", "Vous venez de tout gacher.", "Encore un mot comme ca et je pique !", "On entend des cris dans la cabine." }
    local HINTS = {
        desespere = "Hotesse, a voix basse : il pleure, il parle de sa famille.",
        cupide = "Hotesse, a voix basse : ils ne parlent que d'argent.",
        amateur = "Hotesse, a voix basse : ils tremblent, l'arme a l'air fausse.",
        fanatique = "Hotesse, a voix basse : ils ne cherchent pas a survivre.",
    }

    -- repliques doublees hors negociation ; celles des pirates sont mil_p<lettre du profil><echange>, l'hotesse mil_h<lettre>
    local VOICES = {
        ["Allo ? Je suis passager ! Les deux pilotes sont inconscients !"] = "mil_t1",
        ["Il y a trois molettes : CAP, VIT et ALT. Je touche a quoi ?"] = "mil_t2",
        ["Je vois la piste au loin. Et maintenant ?"] = "mil_t3",
        ["Yes ! J'ai un helico de l'armee ! Trop facile !"] = "mil_t4",
        ["Et si je me pose, je fais combien de prison ?"] = "mil_t5",
        ["Y a rien a voir ici ! Je peche, c'est tout !"] = "mil_t6",
        ["Bonjour l'helico ! On est en panne depuis deux heures."] = "mil_t7",
        ["Euh, bonjour l'armee. Je livre des... des fleurs."] = "mil_t8",
        ["Oh la vache, un avion de chasse ! Cherie, prends une photo !"] = "mil_t9",
    }

    local function shuffle(list: { any }): { any }
        for i = #list, 2, -1 do
            local j = M.rand_int(1, i)
            list[i], list[j] = list[j], list[i]
        end
        return list
    end

    -- les echanges d'une negociation avec des pirates
    function D.hijack(): (any, string)
        local p = M.pick(PROFILES)
        local rounds = {}
        for i = 1, 4 do
            local options = {}
            for _, tone in { "calme", "ferme", "ruse" } do
                local gain = p[tone] + M.rand_int(-3, 3)
                table.insert(options, { text = ANSWERS[tone][i], gain = gain, reply = M.pick(if gain > 0 then GOOD else BAD) })
            end
            table.insert(rounds, { ask = p.asks[i], voice = "mil_p" .. string.sub(p.id, 1, 1) .. i, after_voice = "mil_h" .. string.sub(p.id, 1, 1), options = options, after = if i == 2 then HINTS[p.id] else nil })
        end
        return rounds, p.id
    end

    -- o : who (titre des messages), rounds, score de depart, on_end(score)
    function D.start(o: any)
        for _, r in o.rounds do shuffle(r.options) end
        D.now = { who = o.who, rounds = o.rounds, n = 0, score = o.score or 45, on_end = o.on_end, phase = "next", t = 0.8 }
        M.log("military: radio talk with " .. o.who .. ", " .. #o.rounds .. " exchanges")
    end

    function D.stop()
        D.now = nil
    end

    function D.open(): any -- les reponses possibles en ce moment
        local d = D.now
        return if d ~= nil and d.phase == "answer" then d.rounds[d.n].options else nil
    end

    function D.pick(i: number)
        local d = D.now
        if d == nil or d.phase ~= "answer" then return end
        local o = d.rounds[d.n].options[i]
        if o == nil then return end
        d.score = math.clamp(d.score + o.gain, 0, 100)
        d.reply = o.reply
        d.phase, d.t = "said", 2.2
        M.log("military: answer " .. i .. ", score " .. d.score)
        M.tell("FAUCON 1-1", o.text)
    end

    -- hold : trop loin pour s'entendre
    function D.update(dt: number, hold: boolean)
        local d = D.now
        if d == nil or hold then return end
        d.t -= dt
        if d.t > 0 then return end
        if d.phase == "next" then
            d.n += 1
            local r = d.rounds[d.n]
            if r == nil then
                D.now = nil
                d.on_end(d.score)
                return
            end
            M.tell(d.who, r.ask, r.voice or VOICES[r.ask])
            d.phase, d.t = "asked", 1.4
        elseif d.phase == "asked" then
            d.phase, d.t, d.total = "answer", ANSWER_S, ANSWER_S
        elseif d.phase == "answer" then -- pas de reponse
            d.score = math.max(0, d.score - 12)
            d.reply = nil
            M.tell(d.who, "Vous ne repondez plus ? Tres bien.")
            d.phase, d.t = "reply", 2.5
        elseif d.phase == "said" then
            if d.reply ~= nil then M.tell(d.who, d.reply) end
            d.phase, d.t = "reply", 3.4
        else
            local after = d.rounds[d.n].after
            if after ~= nil then
                M.tell("CABINE", after, d.rounds[d.n].after_voice)
                d.rounds[d.n].after = nil
                d.t = 4
                return
            end
            d.phase, d.t = "next", 0
        end
    end

    return D
end
