-- Leonida Dispatch, service militaire : la base, les appareils, les grades, les lieux et la liste des missions.
-- Des donnees seulement. Coordonnees : catalogue des lieux de VISE (build 1.0.2.1) ; x = est, y = nord.
local K: any = {}

K.BASE = { name = "Mile Zero Air Station", x = -7170, y = -6800, z = 4.1, r = 1000 }
K.DUTY = { x = -6974.585, y = -6601.077, z = 3.103, h = 3.358287 } -- prise de service et arrivee de la navette
K.GARAGE = { x = -6972.772, y = -6628.762, z = 3.101, h = 3.483454 } -- choix de l'appareil, qui apparait devant
K.AIRPORT = { name = "H J Edwards Airport", x = -5918.5, y = -2384.3, z = 2.7 }

-- kind : "jet" = avion de chasse, "heli" = helicoptere. lift : hauteur de creation au-dessus du sol
-- armed : le pilote a des armes dans le jeu. Sinon, pas de mission de combat (sauf si on le voit tirer).
-- guns : le jeu cree ces helicopteres sans armes, ce sont des pieces a monter. Celles de ses propres versions armees,
--   qui tirent bien en jeu (Save Garage, ticket 195). unless : emplacement deja pris par d'autres supports lateraux.
K.CRAFT = {
    { id = "lazer", name = "P-996 LAZER", kind = "jet", brief = "Avion de chasse arme : missiles, canon et leurres.",
        model = "0x6C0088BE0B1440A1", lift = 2.2, r = 9, armed = true, flares = 8 }, -- vise-validate: model-hash
    { id = "buzzard", name = "Buzzard", kind = "heli", brief = "Helicoptere d'attaque leger, rapide et maniable.",
        model = "0x964E35F77D2E6F77", lift = 1.4, r = 6, armed = true, flares = 6, -- vise-validate: model-hash
        guns = { { slot = 0xF77D2A3E, item = 0x52122FC6 }, { slot = 0x9A9019BC, item = 0xD0675FD2 } } },
    { id = "annihilator", name = "Annihilator", kind = "heli", brief = "Helicoptere arme avec places pour les soldats.",
        model = "0x1D2791CEE56C976B", lift = 1.8, r = 8, armed = true, flares = 8 }, -- vise-validate: model-hash
    { id = "valkyrie", name = "Valkyrie", kind = "heli", brief = "Transport de troupes, ideal pour les extractions.",
        model = "0x8BE72B3190F3264E", lift = 1.8, r = 8, armed = true, flares = 8, -- vise-validate: model-hash
        guns = { { slot = 0x9A9019BC, item = 0x42DEF39B }, -- canon de nez
            { slot = 0x87C4912B, item = 0xDC7E0002, unless = 0xC057654A }, -- portes ouvertes, pour les mitrailleuses
            { slot = 0xAE14C0C5, item = 0xF41B5611, unless = 0xC057654A } } },
    { id = "cargobob", name = "Cargobob", kind = "heli", brief = "Helicoptere lourd pour le transport et le sauvetage.",
        model = "0x27169B29EB40B641", lift = 2.6, r = 11, armed = false, flares = 10 }, -- vise-validate: model-hash
}

K.RANKS = {
    { xp = 0, name = "Aviateur" }, { xp = 250, name = "Lieutenant" }, { xp = 700, name = "Capitaine" },
    { xp = 1500, name = "Commandant" }, { xp = 2800, name = "Colonel" }, { xp = 5000, name = "General" },
}

-- Modeles
K.MODEL = {
    airliner = "0x719E595BD68E4625", -- vise-validate: model-hash ; Bottcher 020
    airliner2 = "0xC4B9356855245200", -- vise-validate: model-hash ; Bottcher 015A
    liner_small = "0xA10BB1F7EDA7D841", -- vise-validate: model-hash ; Streamer 216-C
    bizjet = "0xE083106878133705", -- vise-validate: model-hash ; Nimbus
    shamal = "0xA12D0ADFB58E0BC1", -- vise-validate: model-hash
    mallard = "0xF9C61F0E90752BED", -- vise-validate: model-hash
    mammatus = "0x67A1CBFE0ADDFD54", -- vise-validate: model-hash
    dodo = "0xAFBE251620DAF34D", -- vise-validate: model-hash
    lazer = "0x6C0088BE0B1440A1", -- vise-validate: model-hash
    buzzard = "0x964E35F77D2E6F77", -- vise-validate: model-hash
    valkyrie = "0x8BE72B3190F3264E", -- vise-validate: model-hash
    tank = "0x833F7939ECB6A4E3", -- vise-validate: model-hash ; Rhino
    apc = "0x3E44C05A19E2EBBD", -- vise-validate: model-hash
    ridgway = "0x4F0A932DE35A0E73", -- vise-validate: model-hash
    truck = "0xB1AABBE379E6C06B", -- vise-validate: model-hash ; Benson
    packer = "0xD9DFB2A33DCC6CD0", -- vise-validate: model-hash
    mesa = "0xBFB1B6CF400D352A", -- vise-validate: model-hash
    dinghy = "0xCA0D7CD291657C2A", -- vise-validate: model-hash
    jetmax = "0x71C465A140565342", -- vise-validate: model-hash
    squalo = "0x1894B0C683E7E218", -- vise-validate: model-hash
}
K.PED = {
    pilot = "0x6CDD53B4F85A54FC", -- vise-validate: model-hash ; Navy Pilot
    soldier = "0x3FDCA8BFD9F800AE", -- vise-validate: model-hash ; Navy Combat Soldier
    officer = "0x4A7B7AF98F05BE42", -- vise-validate: model-hash ; Navy Officer
    airline = "0x4C7734F50820B5A9", -- vise-validate: model-hash ; pilote de ligne
    gang = "0x3A978560BD62CDE3", -- vise-validate: model-hash
}
-- les militaires que le service garde calmes autour du joueur
K.GUARDS = { [string.upper(K.PED.pilot)] = true, [string.upper(K.PED.soldier)] = true, [string.upper(K.PED.officer)] = true }

-- Zones de frappe : des lieux isoles, trois objectifs autour du centre
K.ZONES = {
    { name = "Marais de recherche", x = -3956.6, y = -4101.0, z = 3.5 },
    { name = "Hangar abandonne", x = -2749.3, y = -4258.4, z = 2.2 },
    { name = "Abismo Key", x = -4804.9, y = -7302.8, z = 4.0 },
    { name = "Site radar isole", x = -4931.6, y = -2544.3, z = 3.0 },
    { name = "Mine a ciel ouvert", x = -2845.3, y = 7422.1, z = 71.2 },
    { name = "Mont Kalaga", x = -4253.0, y = 6546.0, z = 280.0 },
    { name = "Piste clandestine", x = -4257.0, y = 5549.9, z = 112.0 },
}
-- Pres d'une route : vehicules a intercepter
K.ROADS = {
    { name = "Hornback Farm", x = -5108.7, y = -1791.0, z = 7.9 },
    { name = "Buckskin Swamp", x = -4225.3, y = 923.3, z = 7.1 },
    { name = "Shellard Farm", x = -5115.4, y = 480.5, z = 15.2 },
    { name = "Watson Bay", x = -4450.2, y = -3748.6, z = 10.9 },
    { name = "Swamp Meditation", x = -3803.2, y = 1638.9, z = 2.2 },
    { name = "Walker Farm", x = -4739.3, y = 4143.5, z = 43.8 },
    { name = "Bunch Farms", x = -4003.5, y = 5715.3, z = 90.6 },
    { name = "Wild Hog Airfield", x = -7241.5, y = 3421.1, z = 7.5 },
    { name = "Farm Tour", x = -3898.9, y = 2831.6, z = 33.4 },
}
-- Large de la base : a plus de 700 m de tout lieu connu
K.SEA = {
    { name = "Large de Mile Zero, ouest", x = -8950, y = -5350, z = 0.6 },
    { name = "Large de Mile Zero, sud", x = -8300, y = -7850, z = 0.6 },
    { name = "Detroit de Southwind", x = -6600, y = -7850, z = 0.6 },
    { name = "Baie nord", x = -6500, y = -5250, z = 0.6 },
    { name = "Passe de Maroon Key", x = -5250, y = -5700, z = 0.6 },
}
-- Points de reconnaissance et de patrouille
K.POINTS = {
    { name = "Base de Maroon Key", x = -4473.0, y = -6927.6, z = 3.9 },
    { name = "Aeroport H J Edwards", x = -5918.5, y = -2384.3, z = 2.7 },
    { name = "Station radar", x = -4931.6, y = -2544.3, z = 3.0 },
    { name = "Raffinerie Goliath", x = -4803.5, y = -308.0, z = 3.1 },
    { name = "Prison d'Etat", x = -5212.0, y = 1638.5, z = 22.8 },
    { name = "Garde-cotes nord", x = -7556.7, y = 1984.6, z = 2.9 },
    { name = "Marais de recherche", x = -3956.6, y = -4101.0, z = 3.5 },
    { name = "Hangar abandonne", x = -2749.3, y = -4258.4, z = 2.2 },
    { name = "Barrage de Leonida", x = -3404.8, y = 5108.5, z = 26.0 },
    { name = "Wild Hog Airfield", x = -7241.5, y = 3421.1, z = 7.5 },
}
-- Zones de poser pour les helicopteres : terrains degages
K.LZ = {
    { name = "Abismo Key", x = -4804.9, y = -7302.8, z = 4.0 },
    { name = "Clear Skies", x = -6346.6, y = -6678.3, z = 3.5 },
    { name = "Base de Maroon Key", x = -4473.0, y = -6927.6, z = 3.9 },
    { name = "Aeroport H J Edwards", x = -5918.5, y = -2384.3, z = 2.7 },
    { name = "Marais de recherche", x = -3956.6, y = -4101.0, z = 3.5 },
}
-- Ce que vise un avion detourne quand la negociation echoue
K.STRIKES = {
    { name = "la raffinerie Goliath", x = -4803.5, y = -308.0, z = 60 },
    { name = "le centre de Vice City", x = 36.3, y = 134.9, z = 140 },
    { name = "le barrage de Leonida", x = -3404.8, y = 5108.5, z = 80 },
}

-- family : deux missions de la meme famille ne se suivent pas volontiers. xp : recompense de base.
K.MISSIONS = {
    { id = "hijack", title = "Avion de ligne detourne", family = "ligne", craft = "jet", weight = 14, xp = 160, icon = "jet",
        brief = "Rejoignez l'avion et negociez par radio. Ne tirez que sur ordre." },
    { id = "silent", title = "Avion de ligne silencieux", family = "ligne", craft = "jet", weight = 11, xp = 130, icon = "jet",
        brief = "Un avion ne repond plus au controle aerien. Etablissez le contact." },
    { id = "unknown", title = "Aeronef non identifie", family = "police", craft = "any", weight = 11, xp = 100, icon = "jet",
        brief = "Identifiez l'appareil entre dans l'espace aerien militaire." },
    { id = "strike", title = "Frappe aerienne", family = "sol", craft = "jet", weight = 13, xp = 140, icon = "bomb",
        brief = "Detruisez les objectifs d'un camp clandestin evacue." },
    { id = "tank", title = "Blindes voles", family = "sol", craft = "any", weight = 12, xp = 130, icon = "tank",
        brief = "Des blindes de la base ont ete voles. Detruisez-les." },
    { id = "heli_theft", title = "Helicoptere vole", family = "air", craft = "any", weight = 9, xp = 120, icon = "heli",
        brief = "Sommez le voleur de se poser, sinon abattez l'appareil." },
    { id = "duel", title = "Chasseur ennemi", family = "air", craft = "jet", weight = 10, xp = 180, icon = "crosshair",
        brief = "Un pilote renegat a pris un LAZER. Combat aerien autorise." },
    { id = "defence", title = "Defense de la base", family = "air", craft = "any", weight = 8, xp = 190, icon = "shield",
        brief = "Des appareils hostiles approchent de la base par vagues." },
    { id = "convoy", title = "Convoi d'armes", family = "sol", craft = "any", weight = 11, xp = 140, icon = "truck",
        brief = "Un convoi transporte des missiles voles. Arretez-le." },
    { id = "boats", title = "Vedettes hostiles", family = "mer", craft = "any", weight = 11, xp = 130, icon = "boat",
        brief = "Des vedettes armees foncent vers la cote." },
    { id = "escort", title = "Escorte presidentielle", family = "escorte", craft = "jet", weight = 9, xp = 170, icon = "shield",
        brief = "Protegez l'avion d'une delegation jusqu'a destination." },
    { id = "recon", title = "Reconnaissance", family = "vol", craft = "any", weight = 9, xp = 90, icon = "camera",
        brief = "Survolez les sites a basse altitude pour les photographier." },
    { id = "patrol", title = "Patrouille aerienne", family = "vol", craft = "any", weight = 7, xp = 70, icon = "flag",
        brief = "Suivez le circuit de surveillance autour de la base." },
    { id = "refuel", title = "Ravitaillement en vol", family = "vol", craft = "jet", weight = 8, xp = 110, icon = "fuel",
        brief = "Placez-vous derriere l'avion ravitailleur et gardez la position." },
    { id = "rescue", title = "Sauvetage en mer", family = "sauvetage", craft = "heli", weight = 13, xp = 130, icon = "parachute",
        brief = "Un pilote ejecte derive en mer. Restez en stationnaire au-dessus." },
    { id = "extract", title = "Extraction de soldats", family = "sauvetage", craft = "heli", weight = 13, xp = 140, icon = "partner",
        brief = "Posez-vous sur la zone, embarquez l'equipe et ramenez-la." },
    { id = "support", title = "Appui aux troupes", family = "sol", craft = "heli", weight = 11, xp = 140, icon = "crosshair",
        brief = "Une equipe au sol est encerclee par des vehicules armes." },
    { id = "coast", title = "Controle maritime", family = "mer", craft = "heli", weight = 10, xp = 100, icon = "boat",
        brief = "Controlez un bateau suspect depuis les airs." },
}

function K.craft(id: any): any
    for _, c in K.CRAFT do
        if c.id == id then return c end
    end
    return nil
end

function K.craft_of_model(model: any): any
    if type(model) ~= "string" then return nil end
    for _, c in K.CRAFT do
        if string.upper(c.model) == string.upper(model) then return c end
    end
    return nil
end

function K.mission(id: any): any
    for _, m in K.MISSIONS do
        if m.id == id then return m end
    end
    return nil
end

function K.rank(xp: number): (string, number?)
    local name, next_xp = K.RANKS[1].name, nil
    for i, r in K.RANKS do
        if xp >= r.xp then
            name, next_xp = r.name, if K.RANKS[i + 1] ~= nil then K.RANKS[i + 1].xp else nil
        end
    end
    return name, next_xp
end

return K
