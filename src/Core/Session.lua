-- Isolated session allocator. The caller supplies one account table and
-- explicitly distinguishes a first installation from a missing saved counter.
local Session = {}
local last = setmetatable({}, {__mode="k"})
local limit = 4294967295
-- One allocator module per client. Retain the last 64 labels even when
-- a restore replaces the account table. Never persist this history.
local recent, order = {}, {}

local function integer(n, low, high)
    return type(n) == "number" and n >= low and n <= high and n % 1 == 0
end

local function generation(slot)
    if type(slot) ~= "table" or not integer(slot.generation,1,limit) then return end
    for key in pairs(slot) do
        if key ~= "generation" then return end
    end
    return slot.generation
end

local function draw(api)
    local value = api.random(0,65535)
    if api.issecretvalue and api.issecretvalue(value) then return end
    if integer(value,0,65535) then return value end
end

-- A randomized starting point avoids publishing a lifetime session tally.
-- Leave at least half the generation range available for future sessions.
-- Separate words ensure clock/random variation cannot undo an increment.
local function encode(api, count)
    local server, precise = api.GetServerTime(), api.GetTimePreciseSec()
    if api.issecretvalue and (api.issecretvalue(server) or api.issecretvalue(precise)) then
        return nil, "invalid-clock"
    end
    if not integer(server,1,limit) or type(precise) ~= "number"
        or not (precise >= 0 and precise < math.huge) then return nil, "invalid-clock" end
    local micros = math.floor((precise % 4096) * 1000000)
    local words = {}
    for _,n in ipairs({server,micros}) do
        for i=1,2 do
            local offset = draw(api)
            if not offset then return nil, "invalid-random" end
            words[#words+1] = string.format("%04x",(n % 65536 + offset) % 65536)
            n = math.floor(n / 65536)
        end
    end
    if count == 0 then
        local high, low = draw(api), draw(api)
        if not high or not low then return nil, "invalid-random" end
        count = (high % 32768)*65536 + low
    end
    local nextCount = count+1
    -- For identical prefixes the offsets are identical, so these two words
    -- remain one-to-one in the generation. This public encoding is reversible.
    local hi, lo = math.floor(nextCount/65536), nextCount%65536
    words[5] = string.format("%04x%04x",(hi+tonumber(words[1],16))%65536,
        (lo+tonumber(words[3],16))%65536)
    return table.concat(words), nil, nextCount
end

local function inspect(store, state)
    if type(store) ~= "table" or (state ~= "new" and state ~= "existing") then
        return nil, "storage-unverified"
    end
    local slot = store.FlowNavigatorSessionDB
    local count = generation(slot)
    if state == "new" then
        if slot ~= nil or last[store] then return nil, "already-initialized" end
        count = 0
    elseif not count then
        return nil, "invalid-counter"
    end
    local prior = last[store]
    if prior and prior.generation ~= count then return nil, "counter-changed" end
    if count == limit then return nil, "counter-exhausted" end
    return count
end

-- A failed prefix registration must not allocate a session. Only allow
-- offline management of a verified store with no other in-memory owner.
function Session.unclaimed(store, state)
    local count = inspect(store,state)
    if count and not last[store] then return count end
end

function Session.issue(store, api, state)
    local count, failure = inspect(store,state)
    if not count then return nil, failure end
    local prior, slot = last[store], store.FlowNavigatorSessionDB
    local ok, token, reason, nextCount = pcall(encode,api,count)
    if not ok then return nil, "session-source-unavailable" end
    if not token then return nil, reason end
    if recent[token] then return nil, "repeated-session" end
    if last[store] ~= prior or store.FlowNavigatorSessionDB ~= slot or (slot and generation(slot) ~= count) then
        return nil, "counter-changed"
    end
    if #order == 64 then recent[table.remove(order,1)] = nil end
    order[#order+1], recent[token] = token, true
    store.FlowNavigatorSessionDB = {generation=nextCount}
    last[store] = {generation=nextCount}
    return token, nil, nextCount
end

function Session.current(store, issued)
    local expected = last[store]
    return expected ~= nil and issued == expected.generation and generation(store.FlowNavigatorSessionDB) == issued
end

return Session
