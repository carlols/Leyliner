-- One vote per exact world approach. Hold the reference set fixed when
-- projecting new positions so successive additions never move the goal.
local coverage=...
local engine={}
local best,near,improve,large,unknown="Best known","Near best","Improvement available",
    "Significant improvement","Unknown"

local function valid(n)
    return type(n)=="number" and n>=0 and n<math.huge
end

function engine.quality(yards,reference)
    if not valid(reference) then return unknown,nil,nil,"reference" end
    if not valid(yards) then return unknown,0,nil,"positions" end
    local excess=math.max(0,yards-reference-math.max(100,reference*.05))
    local label=excess==0 and best or excess<=300 and near or excess<=1500 and improve or large
    return label,100*math.max(0,1-excess/3000),excess
end

local function totals()
    return {groups={},byDestination={},counts={[best]=0,[near]=0,[improve]=0,[large]=0,[unknown]=0},
        assessed=0,total=0,points=0,unresolved=0,noReference=0,improved=0,firstKnown=0}
end

local function add(t,g)
    t.groups[#t.groups+1]=g
    for _,key in ipairs(g.keys) do t.byDestination[key]=g end
    local label,points,excess,reason=engine.quality(g.yards,g.referenceYards)
    g.quality,g.points,g.excess,g.reason=label,points,excess,reason
    t.counts[label]=t.counts[label]+1
    if reason=="reference" then
        t.noReference=t.noReference+1
    else
        t.total=t.total+1
        t.points=t.points+points
        if not reason then t.assessed=t.assessed+1 end
    end
end

local function finish(t)
    if t.assessed>0 then t.score=t.points/t.total end
    return t
end

function engine.build(snapshot)
    local t,index,ordered=totals(),{},{}
    for _,row in ipairs(snapshot.rows) do
        local w=row.target
        if not w then
            t.unresolved=t.unresolved+1
        else
            -- Numeric keys avoid merging neighbours via coordinate rounding.
            index[w.c]=index[w.c] or {}
            local column=index[w.c]
            column[w.x]=column[w.x] or {}
            local g=column[w.x][w.y]
            if not g then
                g={target=w,keys={},yards=row.yards,referenceYards=row.referenceYards,
                    catalogueYards=row.catalogueYards}
                column[w.x][w.y]=g
                ordered[#ordered+1]=g
            elseif g.target.map~=w.map then
                -- A shared point labelled by different maps cannot prove
                -- city-only access. Keep the decision independent of order.
                g.target={c=w.c,x=w.x,y=w.y}
            end
            g.keys[#g.keys+1]=row.key
            if row.favourite then g.favourite=true end
        end
    end
    for _,g in ipairs(ordered) do add(t,g) end
    return finish(t)
end

-- Only the added point changes. Share immutable coordinates and member
-- keys, never scores or distances. The result can feed another projection.
function engine.project(current,site)
    local t=totals()
    t.unresolved=current.unresolved
    for _,g in ipairs(current.groups) do
        local d=coverage.distance(site,g.target)
        local yards=g.yards
        if d and (not yards or d<yards) then yards=d end
        local nextGroup={target=g.target,keys=g.keys,favourite=g.favourite,
            referenceYards=g.referenceYards,catalogueYards=g.catalogueYards,yards=yards}
        add(t,nextGroup)
        if nextGroup.points and nextGroup.points>g.points then t.improved=t.improved+1 end
        if g.reason=="positions" and yards then t.firstKnown=t.firstKnown+1 end
    end
    finish(t)
    if current.score then t.gain=t.score-current.score end
    return t
end

local function score(t)
    return t.score and ("%.1f/100"):format(t.score) or "unavailable"
end
function engine.summary(t,filtered)
    return ("%s optimisation: %s / locations assessed: %d of %d with references")
        :format(filtered and "Selection" or "Network",score(t),t.assessed,t.total)
end
function engine.describe(db,id,side,query,report)
    local s=coverage.snapshot(db,id,side,{query=query})
    if not s or not s.collecting then return report("Optimisation requires Remember Navigator positions.") end
    if not s.sites then return report("Optimisation unavailable: "..s.unavailable) end
    if #s.rows==0 then return report("No matching destination.") end
    local t=s.optimisation
    report(engine.summary(t,query~=""))
    local c=t.counts
    report(("Best known: %d / Near best: %d / Improvement available: %d / Significant improvement: %d")
        :format(c[best],c[near],c[improve],c[large]))
    report(("Destinations: %d / distinct locations: %d / unresolved: %d / without reference: %d / without positions: %d")
        :format(#s.rows,#t.groups,t.unresolved,t.noReference,t.total-t.assessed))
    if s.missing>0 then report(("Partial catalogue: %d unavailable projections."):format(s.missing)) end
    if query=="" then return end
    for i=1,math.min(4,#s.rows) do
        local row=s.rows[i]
        local g=t.byDestination[row.key]
        if g and g.excess then
            local extra=g.catalogueYards and g.yards<g.catalogueYards and " / closer than catalogue" or ""
            report(("%s: %s / %s / %.1f points / %.0f yd vs %.0f yd reference / %.0f yd avoidable%s")
                :format(row.name,row.grade,g.quality,g.points,g.yards,g.referenceYards,g.excess,extra))
        else
            local reason=g and (g.reason=="reference" and "no reference" or "no comparable position")
                or (row.reason=="ambiguous" and "choose an approach" or "map unavailable")
            report(row.name..": Unknown / "..reason)
        end
    end
    if #s.rows>4 then report("Showing the first four matches. Narrow your search for details.") end
end
return engine
