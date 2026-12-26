local db, protocol = ...
local function expect(want, status, value)
    assert(status == want, "expected " .. want .. ", got " .. tostring(status) .. " / " .. tostring(value))
    return value
end
local function reject(want, status, reason)
    assert(not status and reason == want, "expected rejection " .. want .. ", got " .. tostring(status or reason))
end

local function client(id, peer, name, address)
    local c = {time=0, store=db.open(nil), session=0}
    c.r = {id=id, peer=peer, name=name, address=address,
        size=2, online=true, raid=false, combat=false}
    function c:reload()
        self.session = self.session+1
        self.p = protocol.new(self.store, function() return self.r end,
            function() return self.time end, id .. self.session)
    end
    function c:receive(m)
        assert(m.prefix == "FlowNav2" and m.channel == "PARTY")
        return self.p:receive(m.prefix, m.channel, self.r.peer, m.body)
    end
    function c:link()
        return db.address(self.store, self.r.id, self.r.peer)
    end
    c:reload()
    return c
end

local main, nav, left, right, offer, accept, confirm, ack
local function reset()
    main = client("M", "N", "Example Mage-Realm", "Arbitrary Traveler-Realm")
    nav = client("N", "M", main.r.address, main.r.name)
end
local function start(op)
    left = expect("prompt", main.p:preview(op or "REGISTER"))
    offer = expect("wait-accept", main.p:decide(left, true))
    right = expect("prompt", nav:receive(offer))
end
local function agree()
    accept = expect("wait-confirm", nav.p:decide(right, true))
    confirm = expect("wait-ack", main:receive(accept))
end
local function save()
    ack = expect("saved-local", nav:receive(confirm))
    expect("complete", main:receive(ack))
    assert(nav:link() == main.r.name and main:link() == nav.r.name)
end

-- Tenth Navigator. No names on the wire, no writes before consent.
reset()
for i=1,9 do assert(db.register(main.store,"M","main","Alt-"..i,"Other "..i)) end
start()
assert(offer.body == "REGISTER OFFER M1-1 - M N")
assert(left.address == nav.r.name and right.address == main.r.name)
reject("busy", main.p:preview("REGISTER"))
reject("duplicate", nav:receive(offer))
reject("invalid-decision", nav.p:decide(right, 1))
reject("unexpected-verb", nav.p:receive("FlowNav2","PARTY","M","REGISTER CONFIRM M1-1 N1-1 M N"))
agree()
reject("unexpected-verb", main:receive(accept))
reject("stale-click", nav.p:decide(right,true))
assert(not main:link() and not nav:link())
save()
reject("idle", nav:receive(confirm))
reject("idle", main:receive(ack))
reject("duplicate", nav:receive(offer))
assert(db.address(main.store,"M","Alt-9") == "Other 9")

-- Rename both peers, then retry with no changes. Refresh cannot enroll a new GUID.
main.r.name, nav.r.address = "New Mage-Realm", "New Mage-Realm"
nav.r.name, main.r.address = "New Traveler-Realm", "New Traveler-Realm"
reject("refresh-required", main.p:preview("REGISTER"))
start("REFRESH")
assert(left.previous == "Arbitrary Traveler-Realm" and right.previous == "Example Mage-Realm")
assert(left.address == nav.r.name and right.address == main.r.name)
agree()
reject("unmatched", nav.p:receive("FlowNav2","PARTY","M",confirm.body:gsub("REFRESH","REGISTER")))
save()
start("REFRESH")
agree()
save()
main.r.peer, nav.r.id = "Replacement", "Replacement"
reject("unregistered", main.p:preview("REFRESH"))
assert(not main:link() and not nav:link())
start()
agree()
save()
assert(db.address(main.store,"M","N") == nav.r.name)
reject("ambiguous", db.candidate(main.store,"M",nav.r.name))

-- Transport metadata is separate from the six fields. Bad traffic grants no rights.
reset()
local function inbound(body, sender, prefix, channel)
    return nav.p:receive(prefix or "FlowNav2",channel or "PARTY",sender,body)
end
local valid = "REGISTER OFFER abc - M N"
reject("wrong-route", inbound("READY M AUTO","M","FlowNav1","WHISPER"))
reject("wrong-route", inbound(valid,"M","FlowNav1"))
reject("wrong-route", inbound(valid,"M",nil,"WHISPER"))
reject("unverified-peer", inbound(valid))
reject("unverified-peer", inbound(valid,"N"))
reject("unverified-peer", inbound(valid,"Other"))
reject("wrong-pair", inbound("REGISTER OFFER abc - N M","M"))
reject("wrong-pair", inbound("REGISTER OFFER abc - M Other","M"))
for _,bad in ipairs({false, 0, "", "READY M AUTO", "STATE M 1 1", valid.." extra", valid.." ",
    "REGISTER  OFFER abc - M N", "REGISTER OFFER abc - M", "REGISTER OFFER a|b - M N",
    "REGISTER ACCEPT abc b M N\n", "OTHER OFFER abc - M N", "REGISTER NEXT abc - M N",
    "REGISTER OFFER "..string.rep("a",37).." - M N",string.rep("x",221)}) do
    reject("malformed", inbound(bad,"M"))
end
local function review(want, status, response, reason)
    assert(status == "review-required" and reason == want)
    return response
end
review("unregistered", inbound("REFRESH OFFER r - M N","M"))
reject("idle", nav.p:tick())

-- Decline, cancel, stale controls and replies cannot advance a new attempt.
start()
local oldLeft, oldRight = left, right
local decline = expect("declined", nav.p:decide(right,false))
expect("declined", main:receive(decline))
reject("duplicate", nav:receive(offer))
start()
reject("stale-click", main.p:cancel(oldLeft))
reject("stale-click", nav.p:decide(oldRight,true))
reject("unmatched", main:receive(decline))
expect("cancelled", nav:receive(expect("cancelled", main.p:cancel(left))))
start()
agree()
expect("uncertain", main:receive(expect("cancelled", nav.p:cancel(right))))
reject("idle", nav:receive(confirm))
assert(not main:link() and not nav:link())

-- A deadline is absolute, including when a timer callback is late.
start()
main.time, nav.time = 29, 29
agree()
main.time, nav.time = 30, 30
reject("timeout", nav:receive(confirm))
reject("timeout", main.p:tick())
assert(not main:link() and not nav:link())
start()
agree()
local lost = expect("saved-local", nav:receive(confirm))
assert(nav:link() and not main:link())
main.time = 60
reject("timeout", main:receive(lost))
main:reload()
start()
agree()
reject("unmatched", main:receive(lost))
save()
assert(next(nav.store.characters,"N") == nil)

-- Every action samples the roster again, even without an intervening tick.
for key,value in pairs({combat=true, raid=true, online=false, size=3, id="Other",
                        peer="Other", name="Different", address="Example Mage-Other"}) do
    reset()
    start()
    nav.r[key] = value
    reject("duo-changed", nav.p:decide(right,true))
    assert(not nav:link())
end
reset()
left = expect("prompt", main.p:preview("REGISTER"))
main.r.peer = "Other"
reject("duo-changed", main.p:decide(left,true))
reset()
start()
agree()
nav.p:invalidate() -- transient group replacement, even if the same duo returns
reject("idle", nav:receive(confirm))
nav:reload()
reject("idle", nav:receive(confirm))
reset()
start()
agree()
ack = expect("saved-local", nav:receive(confirm))
main.r.address = "New Address"
reject("duo-changed", main:receive(ack))
assert(not main:link())
reset()
start()
agree()
save()
start("REFRESH")
agree()
assert(db.remove(nav.store,"N","M"))
reject("link-changed", nav:receive(confirm))
assert(not nav:link())
main.p:invalidate()
assert(db.register(nav.store,"N","navigator","Other","Different Main"))
left = expect("prompt", main.p:preview("REGISTER"))
local conflict = review("unpair-first", nav:receive(expect("wait-accept", main.p:decide(left,true))))
expect("review-required", main:receive(conflict))
reject("role-conflict", nav.p:preview("REGISTER"))
assert(db.address(nav.store,"N","Other") == "Different Main")

-- A well-formed reply still needs the actual peer, exact pair and correct stage.
reset()
start()
accept = expect("wait-confirm", nav.p:decide(right,true))
reject("unverified-peer", main.p:receive("FlowNav2","PARTY",nil,accept.body))
reject("unmatched", main.p:receive("FlowNav2","PARTY","N","REGISTER ACCEPT M1-1 N1-1 M Other"))
reject("unexpected-verb", main.p:receive("FlowNav2","PARTY","N","REGISTER ACK M1-1 N1-1 M N"))
main.r.combat = true
reject("duo-changed", main:receive(accept))
main.r.combat = false
reject("idle", main:receive(accept))
assert(not main:link() and not nav:link())

-- Revocation after CONFIRM must also block the final write on the main.
reset()
start()
agree()
save()
start()
agree()
ack = expect("saved-local", nav:receive(confirm))
assert(db.remove(main.store,"M","N"))
reject("link-changed", main:receive(ack))
assert(not main:link() and nav:link())

-- A stale refresh must not overwrite a newer local decision.
reset()
start()
agree()
save()
main.r.name, nav.r.address = "Renamed", "Renamed"
start("REFRESH")
agree()
assert(db.refresh(nav.store,"N","M",right.previous,"Updated Elsewhere"))
reject("link-changed", nav:receive(confirm))
assert(nav:link() == "Updated Elsewhere")

-- Replaying an entire exchange after revocation still needs a fresh CONFIRM.
for _,mode in ipairs({"reload","eviction"}) do
    reset()
    start()
    agree()
    save()
    assert(db.remove(nav.store,"N","M") and db.remove(main.store,"M","N"))
    if mode == "reload" then
        nav:reload()
    else
        for i=1,64 do
            local h = expect("prompt", inbound("REGISTER OFFER extra-"..i.." - M N","M"))
            expect("declined", nav.p:decide(h,false))
        end
    end
    right = expect("prompt", nav:receive(offer))
    local fresh = expect("wait-confirm", nav.p:decide(right,true))
    assert(fresh.body ~= accept.body)
    reject("idle", main:receive(fresh))
    reject("unmatched", nav:receive(confirm))
    assert(not main:link() and not nav:link())
    expect("cancelled", nav.p:cancel(right))
    start()
    agree()
    save()
end

-- Wrong challenges cannot confirm, acknowledge or cancel a bound exchange.
reset()
start()
agree()
assert(accept.body == "REGISTER ACCEPT M1-1 N1-1 M N")
reject("unmatched", inbound("REGISTER CONFIRM M1-1 wrong M N","M"))
reject("unmatched", inbound("REGISTER CANCEL M1-1 wrong M N","M"))
reject("unmatched", main.p:receive("FlowNav2","PARTY","N","REGISTER ACK M1-1 wrong M N"))
reject("unmatched", main.p:receive("FlowNav2","PARTY","N","REGISTER CANCEL M1-1 - M N"))
assert(not nav:link() and not main:link())
save()
for _,bad in ipairs({"REGISTER OFFER abc M N","REGISTER OFFER abc b M N",
    "REGISTER OFFER - - M N","REGISTER DECLINE abc b M N","REGISTER ACK abc - M N",
    "REGISTER ACCEPT abc - M N","REGISTER CONFIRM abc - M N",
    "REGISTER CONFIRM abc "..string.rep("b",37).." M N"}) do
    reject("malformed", inbound(bad,"M"))
end

-- Drop each leg independently. Fresh consent reconciles both stores.
for _,op in ipairs({"REGISTER","REFRESH"}) do
    for _,drop in ipairs({"OFFER","ACCEPT","CONFIRM","ACK"}) do
        reset()
        if op == "REFRESH" then
            start()
            agree()
            save()
            main.r.name, nav.r.address = "Changed Main","Changed Main"
            nav.r.name, main.r.address = "Changed Navigator","Changed Navigator"
        end
        local beforeM, beforeN = main:link(), nav:link()
        left = expect("prompt", main.p:preview(op))
        offer = expect("wait-accept", main.p:decide(left,true))
        if drop ~= "OFFER" then
            right = expect("prompt", nav:receive(offer))
            accept = expect("wait-confirm", nav.p:decide(right,true))
            if drop ~= "ACCEPT" then
                confirm = expect("wait-ack", main:receive(accept))
                if drop == "ACK" then ack = expect("saved-local", nav:receive(confirm)) end
            end
        end
        main.time, nav.time = 30,30
        reject("timeout", main.p:tick())
        local notice = main.p:takeInterruption()
        assert(notice.handle == left and notice.reason == "timeout")
        assert(notice.uncertain == (drop == "CONFIRM" or drop == "ACK"))
        local idle = drop == "OFFER" or drop == "ACK"
        reject(idle and "idle" or "timeout", nav.p:tick())
        assert(main:link() == beforeM)
        assert(nav:link() == (drop == "ACK" and main.r.name or beforeN))
        start(op)
        agree()
        save()
    end
end

-- Cancellation before delivery suppresses a late prompt. Crossing ACCEPT
-- must also stop the waiting peer, in either delivery order.
reset()
left = expect("prompt", main.p:preview("REGISTER"))
offer = expect("wait-accept", main.p:decide(left,true))
local cancel = expect("cancelled", main.p:cancel(left))
reject("idle", nav:receive(cancel))
reject("duplicate", nav:receive(offer))
reject("idle", inbound("REFRESH CANCEL M1-2 - M N","M"))
start()
accept = expect("wait-confirm", nav.p:decide(right,true))
expect("cancelled", nav:receive(expect("cancelled", main.p:cancel(left))))
reject("idle", main:receive(accept))
start()
accept = expect("wait-confirm", nav.p:decide(right,true))
expect("cancelled", main:receive(expect("cancelled", nav.p:cancel(right))))
reject("idle", main:receive(accept))
assert(not main:link() and not nav:link())

-- A sent CONFIRM cannot be recalled. Never claim a guaranteed cancellation.
start()
agree()
cancel = expect("uncertain", main.p:cancel(left))
assert(main.p:takeInterruption().uncertain)
ack = expect("saved-local", nav:receive(confirm))
reject("idle", nav:receive(cancel))
reject("idle", main:receive(ack))
assert(nav:link() and not main:link())
start()
agree()
save()

-- Local revocation survives even when an already sent ACK reaches the peer.
reset()
start()
agree()
ack = expect("saved-local", nav:receive(confirm))
assert(db.remove(nav.store,"N","M"))
expect("complete", main:receive(ack))
assert(main:link() and not nav:link())
assert(db.remove(main.store,"M","N"))
assert(not main:link() and not nav:link())

-- An unrelated rejection must not hide an expired or interrupted attempt.
reset()
start()
agree()
main.time = 30
reject("wrong-route", main.p:receive("FlowNav1","PARTY","N","STATE M"))
reject("idle", main.p:tick())
local notice = main.p:takeInterruption()
assert(notice.handle == left and notice.reason == "timeout" and notice.uncertain)
assert(not main.p:takeInterruption())
nav.p:invalidate("disconnect")
notice = nav.p:takeInterruption()
assert(notice.handle == right and notice.reason == "disconnect" and not notice.uncertain)

-- Simultaneous offers cannot replace either pending main's decision.
reset()
left = expect("prompt", main.p:preview("REGISTER"))
right = expect("prompt", nav.p:preview("REGISTER"))
offer = expect("wait-accept", main.p:decide(left,true))
local reverse = expect("wait-accept", nav.p:decide(right,true))
reject("busy", main:receive(reverse))
reject("busy", nav:receive(offer))
expect("cancelled", main.p:cancel(left))
expect("cancelled", nav.p:cancel(right))
assert(not main:link() and not nav:link())
start()
agree()
save()

-- Lost ACK followed by a rename. Resolve only by explicit local decisions.
reset()
start()
agree()
expect("saved-local", nav:receive(confirm))
main.time = 31
reject("timeout", main.p:tick())
main.r.name, nav.r.address = "Renamed Main","Renamed Main"
reject("unregistered", main.p:preview("REFRESH"))
left = expect("prompt", main.p:preview("REGISTER"))
offer = expect("wait-accept", main.p:decide(left,true))
conflict = review("refresh-required", nav:receive(offer))
assert(conflict.body == "REGISTER REVIEW M1-3 - M N")
expect("review-required", main:receive(conflict))
assert(not main:link() and nav:link() == "Example Mage-Realm")
assert(db.remove(nav.store,"N","M"))
start()
reject("unmatched", main:receive(conflict))
agree()
save()

-- Never discard another Navigator's shared address to recover a missing link.
reset()
assert(db.register(nav.store,"Other","navigator","M","Previous Main"))
left = expect("prompt", main.p:preview("REGISTER"))
offer = expect("wait-accept", main.p:decide(left,true))
conflict = review("refresh-on-registered-navigator", nav:receive(offer))
expect("review-required", main:receive(conflict))
assert(db.address(nav.store,"Other","M") == "Previous Main")
assert(not main:link() and not nav:link())
