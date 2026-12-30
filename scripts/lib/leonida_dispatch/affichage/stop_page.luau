-- The traffic stop: its question and citation menus.
-- Part of leonida_dispatch.luau; the main script calls the returned function once with the helpers it needs.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, finish_with_citation = M.log, M.hint, M.finish_with_citation
    local open_talk_menu = M.open_talk_menu

    V.ui_busy = false -- cached on the tick for the render-thread HUD

    function V.result(title: string, text: string)
        hint(title, text, 8)
    end

    -- back to the main talk menu after a sub menu
    function V.back_to_talk()
        V.menu_next = function()
            open_talk_menu()
        end
    end

    function V.questions_menu(s: any)
        if M.stop() ~= s or V.talk_open then
            return
        end
        local rows: { any } = table.clone(C.QUESTIONS)
        local asks = V.stop_asks(s) -- what fits this moment
        for _, e in asks do table.insert(rows, e[1]) end
        table.insert(rows, "Retour")
        local ok, err = V.radio_dialog("QUESTIONS", rows, {
            valid = function() return M.stop() == s and s.stage == "stopped" end,
            on_select = function(index: number)
                V.talk_open = false
                if M.stop() ~= s then
                    return
                end
                if index <= #C.QUESTIONS + #asks then
                    if index > #C.QUESTIONS then
                        asks[index - #C.QUESTIONS][2]({ s = s, r = s.record })
                    else
                        hint(string.upper(s.record.name), V.answer(s.record, s.kind, index), 7)
                    end
                    V.menu_next = function()
                        V.questions_menu(s)
                    end
                else
                    V.back_to_talk()
                end
            end,
            on_cancel = function()
                V.talk_open = false
                V.back_to_talk()
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("questions menu: " .. tostring(err))
        end
    end

    function V.citation_menu(s: any)
        if M.stop() ~= s or V.talk_open then
            return
        end
        local rows: { any } = {}
        for _, o in C.OFFENSES do
            table.insert(rows, string.format("%s ($%d)", o.text, o.fine))
        end
        table.insert(rows, "Retour")
        local ok, err = V.radio_dialog("CONTRAVENTION", rows, {
            valid = function() return M.stop() == s and s.stage == "stopped" end,
            on_select = function(index: number)
                V.talk_open = false
                if M.stop() ~= s then
                    return
                end
                local o = C.OFFENSES[index]
                if o ~= nil then
                    finish_with_citation(s, o)
                end
                V.back_to_talk()
            end,
            on_cancel = function()
                V.talk_open = false
                V.back_to_talk()
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("citation menu: " .. tostring(err))
        end
    end
end
