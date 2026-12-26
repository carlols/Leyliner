-- Read-only straight-line snapshot. No navigation requests, saved scores or UI state.
local book=...
local coverage={}

local function grade(yards)
    if type(yards)~="number" or not (yards>=0 and yards<math.huge) then return "Unknown" end
    if yards<=500 then return "Excellent",100 end
    if yards<=1000 then return "Good",65 end
    if yards<=2000 then return "Fair",30 end
    return "Distant",0
end
coverage.grade=grade

local function totals()
    return {total=0,covered=0,points=0,counts={Excellent=0,Good=0,Fair=0,Distant=0,Unknown=0}}
end

local function add(t,yards)
    local label,points=grade(yards)
    t.total=t.total+1
    t.counts[label]=t.counts[label]+1
    if label=="Excellent" or label=="Good" then t.covered=t.covered+1 end
    t.points=t.points+(points or 0)
    return label,points
end

local function finish(t)
    if t.total>0 then
        t.percent=math.floor(100*t.covered/t.total+.5)
        if t.counts.Unknown<t.total then t.score=t.points/t.total end
    end
end

local function distance(site,target)
    local w=site.world
    if target and w.c==target.c then
        return math.sqrt((w.x-target.x)^2+(w.y-target.y)^2)
    end
end
coverage.distance=distance
coverage.optimisation=newOptimisation(coverage)

-- A preview adds exactly one point to a snapshot. Reuse the same
-- classifications, denominator and rounding as the actual network.
function coverage.project(snapshot,site,changed)
    local t=totals()
    for _,row in ipairs(snapshot.rows) do
        local yards=distance(site,row.target)
        if yards and (not row.yards or yards<row.yards) then
            local label,points=add(t,yards)
            changed(row,yards,label,points)
        else
            add(t,row.yards)
        end
    end
    finish(t)
    return t
end

-- Keep the existing network in the comparison. A position can beat every
-- landmark, including a nearby inn in the same settlement.
function coverage.potential(links,id,side,maxAge)
    local cat=book.rested()
    if not cat then return nil,"catalogue" end
    local sites,skip=cat.candidates(side,side)
    if not sites then return nil,"faction" end
    local missing=#skip.projection
    local cutoff=maxAge and GetServerTime()-maxAge
    for _,p in ipairs(Directory.rest.forRoster(links,id,side,cat)) do
        if p.site and (not cutoff or p.time>=cutoff) then
            if p.site=="local" then
                p.key=("local/%d/%.4f/%.4f"):format(p.map,p.x,p.y)
                p.name=("Local spot (%.1f, %.1f)"):format(p.x*100,p.y*100)
            else
                local reference=cat.get(p.site)
                p.key,p.name=reference.key,reference.name
            end
            sites[#sites+1]=p
        end
    end
    return sites,nil,missing
end

local function evaluate(d,choice,compare,sites)
    local row={key=d.key,name=d.name,kind=d.kind,favourite=d.favourite,comparable=0}
    if not choice and #d.approaches~=1 then
        row.reason="ambiguous"
        return row
    end
    local r,reason=compare(d.key,choice,"coverage")
    if not r then row.reason=reason return row end
    row.approach,row.comparable,row.yards=r.approach,r.comparable,r.yards
    row.target=r.target
    local n=r.nearest
    if n then
        row.nearest={peer=n.peer,name=n.name,namesake=n.namesake,place=n.place,
            map=n.map,x=n.x,y=n.y,time=n.time,age=n.age,seconds=n.seconds}
    else row.reason="positions" end
    if sites then
        local best=r.yards
        for _,site in ipairs(sites) do
            local yards=distance(site,r.target)
            if yards and (not row.referenceYards or yards<row.referenceYards) then row.referenceYards=yards end
            if site.confidence=="catalogued" and yards and (not row.catalogueYards or yards<row.catalogueYards) then
                row.catalogueYards=yards
            end
            if yards and (not best or yards<best) then best=yards end
        end
        row.bestYards=best
    end
    return row
end

function coverage.snapshot(db,id,side,options)
    if Database.identity(db,id)~="main" then return nil,"main" end
    return coverage.forRoster(Database.links(db,id),id,side,options)
end

function coverage.forRoster(links,id,side,options)
    local o=options or {}
    local age=o.maxAge
    if age~=nil and (type(age)~="number" or not (age>=0 and age<math.huge)) then return nil,"age" end
    local compare=book.batch(id,links,age)
    local sites,reason,missing=coverage.potential(links,id,side,age)
    local result={current=totals(),best=sites and totals(),unavailable=reason,missing=missing,
        links=#links,rows={},sites=sites,unknown={},collecting=Directory.isCollecting()}
    for _,hit in ipairs(book.search(o.query or "",o.kind,o.favourites,o.category)) do
        local d=hit.destination
        local choice=o.approaches and o.approaches[d.key]
        if o.matchArea and hit.approach then choice=choice or hit.approach.key end
        local row=evaluate(d,choice,compare,sites)
        row.grade,row.points=add(result.current,row.yards)
        if row.reason then result.unknown[row.reason]=(result.unknown[row.reason] or 0)+1 end
        if result.best then row.bestGrade=add(result.best,row.bestYards) end
        result.rows[#result.rows+1]=row
    end
    finish(result.current)
    if result.best then finish(result.best) end
    result.optimisation=coverage.optimisation.build(result)
    return result
end

function coverage.describe(db,id,side,report)
    local s=coverage.snapshot(db,id,side)
    if not s then return report("Coverage unavailable.") end
    local t,b=s.current,s.best
    local c=t.counts
    report(("Straight-line coverage: %d/%d (%d%%) / score: %s / links: %d"):format(
        t.covered,t.total,t.percent or 0,t.score and ("%.1f/100"):format(t.score) or "unavailable",s.links))
    report(("Excellent: %d / Good: %d / Fair: %d / Distant: %d / Unknown: %d"):format(
        c.Excellent,c.Good,c.Fair,c.Distant,c.Unknown))
    if c.Unknown>0 then
        local u=s.unknown
        report(("Unknown: %d without comparable positions / %d need an approach / %d map unavailable"):format(
            u.positions or 0,u.ambiguous or 0,u.approach or 0))
    end
    if not s.collecting then report("Saved Navigator positions are disabled.") end
    if not b then return report("Best known coverage unavailable: "..s.unavailable) end
    report(("Best known coverage: %d/%d (%d%%) / missing projections: %d"):format(
        b.covered,b.total,b.percent or 0,s.missing))
    if s.collecting then report(coverage.optimisation.summary(s.optimisation)) end
end

return coverage
