-- Persistent keyboard bindings, shared with the Windows launcher through VISE storage.
return function(M: any)
    local C, V = M.C, M.V
    C.KEYBIND_DEFAULTS = {
        radio = "F6", duty = "Alt+P", accept = "Alt+Y", decline = "Alt+N", stop = "Alt+R", finish = "Alt+X",
        backup = "Alt+B", transport = "Alt+T", command = "Alt+G", hud = "Alt+H", lights = "A", pattern = "Shift+A",
        siren = "G", -- the game's own siren key: the mod only reads another one
        back = "BACKSPACE",
    }

    -- `A` is a free key on AZERTY and "steer left" on QWERTY: there the light bar went on and off in the bends. The
    -- launcher writes keyboard_layout; without it the language decides.
    local layout = vise.storage.get("keyboard_layout")
    if layout ~= "azerty" and layout ~= "qwerty" then
        layout = if (vise.storage.get("language") or "fr") == "fr" then "azerty" else "qwerty"
    end
    if layout == "qwerty" then
        C.KEYBIND_DEFAULTS.lights, C.KEYBIND_DEFAULTS.pattern = "Q", "Shift+Q"
        -- once: the old default saved with the other keys. A later choice of A is kept.
        local old = vise.storage.get("keybinds")
        if vise.storage.get("layout_checked") ~= true then
            vise.storage.set("layout_checked", true)
            if type(old) == "table" and old.lights == "A" then
                local free = true
                for name, text in old do
                    if text == "Q" or (text == "Shift+Q" and name ~= "pattern") then free = false end
                end
                if free then
                    local new = table.clone(old)
                    new.lights = "Q"
                    if new.pattern == "Shift+A" then new.pattern = "Shift+Q" end
                    vise.storage.set("keybinds", new)
                end
            end
        end
    end

    C.CHORD_KEYS = { "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T", "U",
        "V", "W", "X", "Y", "Z", "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "F1", "F2", "F3", "F4", "F5", "F6", "F7",
        "F8", "F9", "F10", "F11", "F12" }
    for i = 0, 9 do table.insert(C.CHORD_KEYS, "NUMPAD" .. tostring(i)) end
    local supported = {}
    for _, key in C.CHORD_KEYS do supported[key] = true end
    supported.F4 = nil -- VISE owns F4
    supported.BACKSPACE = true

    function V.parse_bind(text: any): any
        if type(text) ~= "string" then return nil end
        local b = { key = "", alt = false, ctrl = false, shift = false }
        for part in string.gmatch(text, "[^+]+") do
            local u = string.upper(part)
            if u == "ALT" then b.alt = true
            elseif u == "CTRL" then b.ctrl = true
            elseif u == "SHIFT" then b.shift = true
            elseif b.key == "" and supported[u] then b.key = u
            else return nil end
        end
        return if b.key ~= "" then b else nil
    end

    local function format(b: any): string
        return (if b.ctrl then "Ctrl+" else "") .. (if b.shift then "Shift+" else "") .. (if b.alt then "Alt+" else "") .. b.key
    end

    local texts: any = {}
    V.binds = {}
    local function install(name: string, text: string)
        local b = V.parse_bind(text)
        if b == nil then b = V.parse_bind(C.KEYBIND_DEFAULTS[name]) end
        if name == "back" then b.alt, b.ctrl, b.shift = false, false, false end -- the menus of the kit read one key
        texts[name], V.binds[name] = format(b), b
        if C.CONTROLS[name] ~= nil then C.CONTROLS[name][1] = texts[name] end
        if name == "stop" and C.CONTROLS.talk ~= nil then C.CONTROLS.talk[1] = texts[name] end
        if name == "back" then
            for _, prompt in { "ui_back", "shop_back" } do
                if C.CONTROLS[prompt] ~= nil then C.CONTROLS[prompt][1] = if b.key == "BACKSPACE" then "Backspace" else b.key end
            end
        end
    end
    local saved = vise.storage.get("keybinds")
    for name, def in C.KEYBIND_DEFAULTS do
        if name ~= "decline" then
            install(name, if type(saved) == "table" and type(saved[name]) == "string" then saved[name] else def)
        end
    end
    local decline = if type(saved) == "table" and type(saved.decline) == "string" then saved.decline else C.KEYBIND_DEFAULTS.decline
    if type(saved) ~= "table" or saved.decline == nil then
        for _, candidate in { decline, "Alt+U", "Ctrl+Alt+N", "Ctrl+Shift+Alt+N" } do
            local taken = false
            for _, text in texts do
                if text == candidate then taken = true; break end
            end
            if not taken then decline = candidate; break end
        end
    end
    install("decline", decline)

    function V.binding_text(name: string): string
        return texts[name] or ""
    end

    local function apply(changes: any): (boolean, string)
        local candidate = table.clone(texts)
        for name, text in changes do
            if C.KEYBIND_DEFAULTS[name] == nil then return false, "Commande inconnue." end
            local b = V.parse_bind(text)
            if b == nil then return false, "Touche indisponible (F4 est reserve a VISE)." end
            candidate[name] = if name == "back" then b.key else format(b)
        end
        for name in changes do
            for other, text in candidate do
                if other ~= name and text == candidate[name] then
                    return false, "Cette combinaison est deja utilisee : " .. text
                end
            end
        end
        -- Preserve any data written by a more recent launcher.
        local old = vise.storage.get("keybinds")
        local data = if type(old) == "table" then table.clone(old) else {}
        for name, text in candidate do data[name] = text end
        vise.storage.set("keybinds", data)
        for name, text in candidate do install(name, text) end
        return true, "Commandes enregistrees."
    end

    function V.set_binding(name: string, text: string): (boolean, string)
        return apply({ [name] = text })
    end

    function V.binding_layout(layout: string): string
        local key = if layout == "azerty" then "A" else "Q"
        local _, message = apply({ lights = key, pattern = "Shift+" .. key })
        return message
    end

    function V.reset_bindings(): string
        local _, message = apply(C.KEYBIND_DEFAULTS)
        return message
    end

    -- the controller buttons of the radio: LB held, then one of these
    C.RADIO_PADS = {
        { id = "down", label = "LB + D-pad Down", button = "DPAD_DOWN" },
        { id = "r3", label = "LB + R3", button = "R3" },
        { id = "view", label = "LB + View", button = "VIEW" },
    }
    V.radio_pad = C.RADIO_PADS[1]
    function V.set_radio_pad(id: any): string
        for _, p in C.RADIO_PADS do
            if p.id == id then
                V.radio_pad = p
                vise.storage.set("radio_pad", id)
            end
        end
        for _, name in { "radio", "duty", "backup", "hud" } do -- all of them go through the radio
            if C.CONTROLS[name] ~= nil then C.CONTROLS[name][2] = V.radio_pad.label end
        end
        return "Commandes enregistrees."
    end
    if vise.storage.get("radio_pad") ~= nil then V.set_radio_pad(vise.storage.get("radio_pad")) end

    function V.radio_pad_hit(): boolean
        return vise.input.pad_is_down("LB") and vise.input.pad_just_pressed(V.radio_pad.button)
    end

    function V.capture_binding(): string?
        local input = vise.input
        for _, key in C.CHORD_KEYS do
            if input.just_pressed(key) then
                return format({ key = key, alt = input.is_down("ALT"), ctrl = input.is_down("CTRL"), shift = input.is_down("SHIFT") })
            end
        end
        return nil
    end

    -- "back" outside the kit's menus. Backspace always works: a badly chosen key must not lock a menu.
    function V.back_hit(): boolean
        local input = vise.input
        return input.pad_just_pressed("B") or input.just_pressed("BACKSPACE") or input.just_pressed(V.binds.back.key)
    end
    function V.siren_hit(): boolean
        return V.binds.siren.key ~= "G" and V.bind_hit("siren")
    end

    -- Exact modifiers preserve the familiar shortcuts. The Shift release grace is retained for mapped keys.
    function V.bind_hit(name: string): boolean
        local b = V.binds[name]
        if b == nil or not vise.input.just_pressed(b.key) then return false end
        -- on AZERTY the right Alt is AltGr: Windows reports Ctrl with it. Ctrl+Alt+key keeps it unless Alt+key is taken too
        local ctrl = vise.input.is_down("CTRL")
        if ctrl and vise.input.is_down("RALT") then
            ctrl = b.ctrl
            for _, o in V.binds do
                if b.ctrl and o.key == b.key and o.alt and not o.ctrl and o.shift == b.shift then return false end
            end
        end
        if b.alt ~= vise.input.is_down("ALT") or b.ctrl ~= ctrl then return false end
        local shift = vise.input.is_down("SHIFT") or M.now_s() - (V.shift_t or -10) < 0.3
        return b.shift == shift
    end
end
