-- Registration presentation only. The host supplies an initialized adapter,
-- renders snapshots and forwards events, timer ticks and explicit clicks.
local UI = {}
UI.__index = UI

local refreshAdvice = "If a name changed, try Refresh name on the Main with a linked Navigator. " ..
    "Only remove a link if you can't refresh it and you've confirmed it's obsolete."
local guidance = {
    ["party-size"]="To register, form a two-person party. Raid groups aren't supported.",
    combat="Registration is unavailable during combat.",
    offline="Both characters must be online.",
    ["identity-unavailable"]="Unable to verify the characters. Check the party and full names.",
    ["database-unavailable"]="Registration data unavailable. Check your saved data before continuing.",
    ["database-changed"]="Registration data changed. Stop and check your saved data before continuing.",
    ["counter-changed"]="Registration paused because the saved session changed.",
    ["invalid-clock"]="Registration paused because the timer is unavailable.",
    ["session-unavailable"]="Registration paused. Check your saved data before continuing.",
    ["not-ready"]="Registration is unavailable. Wait for the world to load or check your settings.",
    ["prefix-unavailable"]="Registration messages unavailable. Check both addon versions.",
    ["transport-failed"]="Could not send the request. Check both clients and try again.",
    throttled="Too many messages. Wait before trying again.",
    ["registration-interrupted"]="Registration interrupted. Check the party and start again.",
    timeout="Request expired. The Main can send a new request.",
    ["duo-changed"]="The party changed or could not be verified. Start again.",
    ["registration-declined"]="Registration declined.",
    ["registration-cancelled"]="Request cancelled.",
    ["review-required"]="Check both characters' registrations in /fnav settings before trying again.",
    ["refresh-required"]="Check both registrations. "..refreshAdvice,
    ["refresh-on-registered-navigator"]="Refresh the Main's name with an existing Navigator first.",
    ["unpair-first"]="Already linked to another Main. Review the existing registration before switching.",
    ["role-conflict"]="Review existing links before changing roles.",
    ["link-changed"]="The registration changed. Review it again before continuing.",
    unregistered="Check both registrations. If names match, register again. "..refreshAdvice,
    ["completion-uncertain"]="No confirmation received. Check both registrations. If one is missing, send a new request.",
}

local function explain(code, reason)
    if code == "completion-uncertain" then return guidance[code] end
    return guidance[reason] or guidance[code] or guidance["review-required"]
end

function UI.new(adapter, render, modalRemoval, continuous, directory)
    return setmetatable({adapter=adapter, render=render, modalRemoval=modalRemoval, directory=directory,
        warnings={}, open=false, offset=0, continuous=continuous}, UI)
end

-- Uncertainty belongs to the original pair and operation, even when a new
-- request arrives during the same event. Keep unrelated warnings dismissible.
function UI:resolve(handle)
    if not handle then return end
    for i=#self.warnings,1,-1 do
        local w = self.warnings[i]
        if w.id == handle.id and w.peer == handle.peer and w.operation == handle.operation
            and w.role == handle.role then
            table.remove(self.warnings,i)
        end
    end
end

function UI:warn(handle, text)
    if not handle then return end
    self:resolve(handle)
    local operation = handle.operation == "REFRESH" and "Name refresh" or "Registration"
    table.insert(self.warnings,1,{id=handle.id, peer=handle.peer, address=handle.address,
        operation=handle.operation, role=handle.role,
        text=operation .. " with " .. handle.address .. " - " .. text})
end

-- Each event gets a distinct identity, even when two attempts produce
-- identical text. Repainting an existing view must not restart its timer.
function UI:feedback(message,kind,title,detail)
    self.message = message
    self.notice = message and {kind=kind or "error",title=title,detail=detail} or nil
end

function UI:consume(out)
    local prior = out.interruption
    local code = out.code
    if prior and self.handle == prior.handle and
        (code == "confirmation-required" or code == "review-required") then
        self.handle = nil
        self:warn(prior.handle,explain(prior.uncertain and "completion-uncertain" or
            "registration-interrupted",prior.reason))
    end
    if code == "confirmation-required" then
        self.hidden = false
        self.selection, self.handle = nil, out.prompt
        if not prior then self:feedback(nil) end
    elseif code == "registration-complete" or code == "registration-saved-local" then
        self:resolve(self.handle)
        local refresh = self.handle and self.handle.operation == "REFRESH"
        local peer = self.handle and self.handle.address or "Partner"
        local action = refresh and "Name refreshed" or "Registration complete"
        if code == "registration-saved-local" then
            action = refresh and "Name updated locally" or "Registration saved locally"
        end
        local detail = "Linked with "..peer.."."
        if refresh then
            detail = "Current name: "..peer.."."
        elseif self.handle and self.handle.name then
            local main = self.handle.role=="main"
            detail = (main and peer or self.handle.name).." is linked to "..(main and self.handle.name or peer).."."
        end
        self:feedback(action .. " for " .. peer .. ".","success",action,detail)
        self.handle = nil
    elseif code == "completion-uncertain" then
        self:warn(self.handle or (prior and prior.handle),out.localSaved and
            "Saved locally. The Main may have missed the confirmation. Check both registrations."
            or guidance[code])
        self.handle = nil
    elseif code == "registration-interrupted" or code == "registration-declined"
        or code == "registration-cancelled" or code == "review-required"
        or code == "transport-failed" then
        local refresh = self.handle and self.handle.operation == "REFRESH"
        local retry = self.handle and self.handle.role=="main" and self.handle.previous and not refresh
        self.handle = nil
        local kind = code=="registration-cancelled" and "info" or code=="registration-declined" and "warning" or "error"
        local title,detail
        if out.reason=="timeout" then
            title = "Request expired"
            detail = retry and "On your Main, choose Manage, then Retry registration to send another request."
                or "The Main can send a new request."
        elseif code=="registration-cancelled" then
            title,detail = "Request cancelled","Your saved links are unchanged."
        elseif code=="registration-declined" then
            title,detail = "Request declined","Your saved links are unchanged."
        elseif code=="transport-failed" then
            title = "Request not sent"
        elseif code=="review-required" then
            title = "Review registration"
        end
        self:feedback(explain(code,out.reason),kind,title,detail)
        if code == "review-required" and refresh and not out.reason then
            self.message = self.message .. " "..refreshAdvice
        end
        if out.transport ~= "none" and out.transport ~= "sent" and code ~= "transport-failed" then
            self.notice.kind = "error"
            local suffix = " The other player may not have been notified."
            self.message = self.message .. suffix
            if detail then self.notice.detail = detail .. suffix end
        end
    end
end

local details = {
    current="Current party member",
    other="Other character with this name",
    ambiguous="Same name. Group with this character to verify.",
}

function UI:start(row, operation)
    self.selection = nil
    self:feedback(nil)
    local out = self.adapter:preview(operation)
    if out.prompt and (out.prompt.id ~= row.id or out.prompt.peer ~= row.peer or out.prompt.name ~= row.owner
        or out.prompt.previous ~= row.previous or out.prompt.address ~= row.address) then
        self.adapter:cancel(out.prompt)
        self:feedback(guidance["duo-changed"])
    else
        self:consume(out)
        if not out.prompt then self:feedback(explain(out.code,out.reason)) end
    end
end

local pageSize = 6
local roles = {main="Main", navigator="Navigator", unregistered="Unregistered"}
local waiting = {
    ["wait-accept"]="Waiting for the Navigator to accept.",
    ["wait-confirm"]="Waiting for the Main to confirm.",
    ["wait-ack"]="Waiting for final confirmation from your Navigator.",
}

-- A settings poll still validates ownership and deadlines. Leave the existing
-- controls mounted when the snapshot (including hidden link revisions) matches.
local function unchanged(a,b)
    if not a or a.code ~= b.code or a.reason ~= b.reason or a.id ~= b.id or a.name ~= b.name
        or a.peer ~= b.peer or a.address ~= b.address or a.blocked ~= b.blocked
        or a.canView ~= b.canView or a.canRemove ~= b.canRemove or a.role ~= b.role
        or a.stage ~= b.stage or math.ceil(a.remaining or 0) ~= math.ceil(b.remaining or 0)
        or #(a.rows or {}) ~= #(b.rows or {}) then return false end
    for i, row in ipairs(b.rows or {}) do
        local old = a.rows[i]
        if old.revision ~= row.revision or old.shared ~= row.shared or old.epoch ~= row.epoch
            or old.peer ~= row.peer or old.name ~= row.name then return false end
    end
    return true
end

function UI:draw(poll)
    local adapter = self.adapter
    local status = adapter:settings()
    if status.interruption then
        self:consume(status)
        -- Recheck readiness after closing the interrupted attempt. This
        -- exposes a manual retry immediately without sending anything.
        status = adapter:settings()
    elseif poll and unchanged(self.snapshot,status) then
        return
    end
    self.snapshot = status
    local view = {open=self.open, title="Leyliner", tab="Registration", controls={}, rows={}}
    local old = self.view
    self.view = view
    if self.hidden then
        self.render(view)
        return
    end
    local function button(key, label, action)
        local control = {label=label}
        control.click = function()
            if not self.view or self.view.controls[key] ~= control then return end
            action()
            self:draw()
        end
        view.controls[key] = control
    end
    if self.open then
        button("close","Close",function() self:closeWindows(self.handle ~= nil) end)
    end
    if not status.canView then
        self.selection = nil
        view.hint = explain(status.available and "identity-unavailable" or status.code,status.reason)
    else
        view.character = status.name
        if self.directory then view.characterID = status.id end
        local role = status.role
        view.role = roles[role]
        local function annotate(display,row)
            if not self.directory or role~="main" then return end
            display.directory = function(party) return self.directory.read(row.id,row.peer,party) end
            display.peer=row.peer
            if not row.identified or not status.canRemove or not self.directory.writable() then return end
            display.change = function(action,values)
                if self.view~=view then return false end
                local now=adapter:settings()
                local link=now.canRemove and adapter:matches(now,row)
                if link and link.identified and now.role=="main" then
                    return self.directory.update(link.id,link.peer,action,values)
                end
                return false
            end
        end
        view.hint = guidance[status.blocked]
        if not status.available then view.hint = explain(status.code,status.reason) end
        if role == "unregistered" and self.open then
            view.intro = "On the Main, choose Register Navigator. On the Navigator, accept the request."
        end
        if self.handle and status.stage then
            local handle = self.handle
            local main = handle.role == "main"
            local refresh = handle.operation == "REFRESH"
            local prompt = {
                isMain=main,
                title=refresh and "Refresh name" or (main and "Register Navigator" or "Registration request"),
                main=main and handle.name or handle.address,
                navigator=main and handle.address or handle.name,
                previous=refresh and handle.previous ~= handle.address and handle.previous or nil, current=handle.address,
                seconds=math.ceil(status.remaining), deadline=status.deadline, nonBlocking=true,
                text=waiting[status.stage] or (refresh and "Confirm the change to your partner's saved name."
                    or "Link these characters for future travel?"),
            }
            view.prompt = prompt
            if adapter.portraitUnit then
                prompt.portraitUnit = function() return adapter:portraitUnit(handle) end
            end
            if status.stage == "prompt" then
                if refresh and handle.previous == handle.address then
                    prompt.text = "Your partner's name is unchanged here. Help them update their copy of this link?"
                elseif refresh and handle.references and handle.references > 1 then
                    prompt.text = "Update the saved Main name for all " .. handle.references ..
                        " Navigators linked to this Main on this account?"
                elseif main and not handle.previous and status.namesake then
                    prompt.text = "A different character uses this saved name. Register a separate link?"
                end
            end
            -- Timer redraws must not detach a button held down by the player.
            if old and old.prompt and self.renderedHandle == handle and self.renderedStage == status.stage then
                for _, key in ipairs({"approve","decline","cancel"}) do
                    view.controls[key] = old.controls[key]
                end
            elseif status.stage == "prompt" then
                button("approve",main and "Send request" or "Accept",function()
                    self:consume(adapter:decide(handle,true))
                end)
                button("decline",main and "Cancel" or "Decline",function()
                    self:consume(adapter:decide(handle,false))
                end)
            else
                button("cancel",status.stage == "wait-ack" and "Stop waiting" or "Cancel",function()
                    self:consume(adapter:cancel(handle))
                end)
            end
        elseif self.open and not status.stage then
            local rows = status.rows
            view.count = #rows
            if not self.continuous then
                if self.offset >= #rows then self.offset = 0 end
                view.page = self.offset/pageSize+1
                view.pages = math.max(1,math.ceil(#rows/pageSize))
            end
            local selected = self.selection
            if selected and (not adapter:matches(status,selected) or (selected.removing and not status.canRemove)) then
                self.selection, selected = nil, nil
                self:feedback(guidance["review-required"])
            end
            if selected then
                view.manage = {name=selected.name, detail=details[selected.distinction]}
                if not selected.removing then annotate(view.manage,selected) end
                if adapter.portraitUnit then
                    view.manage.portraitUnit = function() return adapter:portraitUnit(selected) end
                end
                button("back","Cancel",function()
                    -- A modal sits over Manage. Inline hosts return directly to the roster.
                    if self.modalRemoval and selected.removing then
                        selected.removing = nil
                    else
                        self.selection = nil
                    end
                end)
                if selected.removing then
                    view.manage.confirm = "Remove this registration from this account?\nThe other account keeps its registration."
                    button("confirmRemove","Remove",function()
                        self.selection = nil
                        local out = adapter:remove(selected)
                        self:consume(out)
                        if out.code=="removed-local" then
                            if self.directory and role=="main" then self.directory.remove(selected.id,selected.peer) end
                            self:feedback("Removed locally. The other account is unchanged.","success",
                                "Registration removed","The other account keeps its registration.")
                        else self:feedback(explain(out.code,out.reason)) end
                    end)
                else
                    if status.canRemove and selected.identified then
                        button("remove","Remove registration",function() selected.removing=true end)
                    end
                    if status.eligible and role == "main" and status.peer == selected.peer then
                        local target = {id=status.id, owner=status.name, peer=status.peer, previous=selected.name, address=status.address}
                        button("refresh","Refresh name",function() self:start(target,"REFRESH") end)
                        if status.address == selected.name then
                            button("retry","Retry registration",function() self:start(target,"REGISTER") end)
                        end
                    elseif status.eligible and role == "navigator" and status.peer == selected.peer then
                        view.hint = "On your Main, choose Manage to refresh a name or retry registration."
                    elseif status.available then
                        view.hint = "To retry or refresh a name, group together and use Manage on the Main."
                    end
                end
            else
                if self.offset > 0 then
                    button("previous","Previous",function() self.offset=self.offset-pageSize end)
                end
                if not self.continuous and self.offset+pageSize < #rows then
                    button("next","Next",function() self.offset=self.offset+pageSize end)
                end
                -- Paged hosts measure all rows but bind only the current page.
                -- A scrolling host keeps each action tied to its snapshot row.
                view.pageSize, view.roster = pageSize, {}
                for i,row in ipairs(rows) do
                    view.roster[i] = {name=row.name, detail=details[row.distinction]}
                end
                local last = self.continuous and #rows or math.min(#rows,self.offset+pageSize)
                for i=self.offset+1,last do
                    local row = rows[i]
                    local key = "manage"..(#view.rows+1)
                    local display = view.roster[i]
                    annotate(display,row)
                    if row.peer == status.peer and adapter.portraitUnit then
                        display.portraitUnit = function() return adapter:portraitUnit(row) end
                    end
                    display.control = key
                    view.rows[#view.rows+1] = display
                    button(key,"Manage",function()
                        self.selection = row
                        self:feedback(nil)
                    end)
                end
                if status.eligible and role ~= "navigator" then
                    if status.linked then
                        view.hint = "Already linked. Choose Manage to retry or refresh a name."
                    else
                        local target = {id=status.id, owner=status.name, peer=status.peer, address=status.address}
                        button("register","Register Navigator",function() self:start(target,"REGISTER") end)
                    end
                end
            end
        end
    end
    -- A new prompt temporarily hides earlier warnings without resolving them.
    local warning = self.warnings[1]
    if warning and not view.prompt then
        view.warning = warning.text
        view.warningEvent = warning
        button("dismiss","Dismiss warning",function() table.remove(self.warnings,1) end)
    elseif self.notice and self.continuous and not view.prompt then
        button("dismissMessage","Dismiss message",function() self:feedback(nil) end)
    end
    self.renderedHandle, self.renderedStage = self.handle, status.stage
    view.message = self.message
    view.notice = self.notice
    view.success = self.notice ~= nil and self.notice.kind=="success"
    self.render(view)
end

-- A window manager close is not evidence of a registration decision.
-- Clear ordinary notices, retain unresolved warnings and let the existing
-- protocol deadline run even when the prompt is temporarily hidden.
function UI:closeWindows(keepPrompt)
    self.open, self.selection = false, nil
    self:feedback(nil)
    self.hidden = not keepPrompt
end

function UI:hideWindows()
    self:closeWindows(false)
    self:draw()
end

function UI:command(text)
    if text ~= "/fnav settings" then return false end
    self.hidden = false
    self.open, self.selection, self.offset = true, nil, 0
    self:draw()
    return true
end

function UI:key(key)
    if key ~= "ESCAPE" or not self.view then return false end
    local buttons = self.view.controls
    local button = buttons.decline or buttons.cancel or buttons.back or buttons.close
    if not button then return false end
    button.click()
    return true
end

function UI:scroll(delta)
    if not self.view or type(delta) ~= "number" or delta == 0 then return end
    local control = self.view.controls[delta > 0 and "previous" or "next"]
    if control then control.click() end
end

function UI:event(event,...)
    local out = self.adapter:event(event,...)
    if event == "CHAT_MSG_ADDON" and not out.interruption and
        (out.code == "ignored" or out.code == "invalid-packet" or
         out.code == "identity-unavailable" or out.code == "rejected") then return out end
    self:consume(out)
    self:draw()
    return out
end

function UI:tick()
    if self.open or self.handle then self:draw(true) end
end

return UI
