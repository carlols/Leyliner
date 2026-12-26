-- Each candidate adds one new Navigator. Never reassign an existing link.
local coverage=...
local planning={}
local evidence={catalogued=1,rest=2,travel=3}
local labels={catalogued="Catalogued",rest="Rest confirmed",travel="Travel confirmed"}

local descriptions={catalogued="Known resting location",rest="Resting confirmed",travel="Travel confirmed"}
function planning.evidenceLabel(site)
    return descriptions[site.confidence]
end

-- Use a single observed point for a matched inn, never a mixture of
-- different coordinates chosen separately for each destination.
local function stronger(a,b)
    if a.confidence~=b.confidence then return evidence[a.confidence]>evidence[b.confidence] end
    if a.time~=b.time then return (a.time or 0)>(b.time or 0) end
    if a.key~=b.key then return a.key<b.key end
    if a.x~=b.x then return a.x<b.x end
    return a.y<b.y
end

local function candidates(sites)
    local ordered,unique,seen={},{},{}
    for i,site in ipairs(sites) do ordered[i]=site end
    table.sort(ordered,stronger)
    for _,site in ipairs(ordered) do
        local duplicate=seen[site.key]
        if site.site=="local" then
            for _,other in ipairs(unique) do
                local gap=coverage.distance(site,other.world)
                if gap and gap<=100 then duplicate=true break end
            end
        end
        if not duplicate then
            seen[site.key]=true
            unique[#unique+1]=site
        end
    end
    return unique
end
planning.candidates=candidates

-- Build one baseline per distinct approach. Only long-term knowledge
-- matters here. Cooldowns, current runes and mana affect travel alone.
local function alternatives(opt,caps,trial)
    local result={verified=0,provisional=0,unmapped=0,unknown=0,byGroup={}}
    if not caps then return result end
    for _,port in ipairs(caps.ports) do
        if port.learned==nil then result.unknown=result.unknown+1
        elseif port.learned then
            if not port.landing then result.unmapped=result.unmapped+1
            else
                local eligible=port.verified or trial
                local kind=port.verified and "verified" or "provisional"
                result[kind]=result[kind]+1
                for _,g in ipairs(opt.groups) do
                    local d=planning.teleportDistance(port,g.target)
                    if port.cityOnly and port.c==g.target.c and not d then result.restricted=port.name end
                    if d and (not g.yards or d<g.yards) then
                        local a=result.byGroup[g] or {}
                        result.byGroup[g]=a
                        if eligible and (not a.yards or d<a.yards) then
                            a.port,a.yards=port,d
                        elseif not eligible and (not a.possible or d<a.possible) then
                            a.hint,a.possible=port,d
                        end
                    end
                end
            end
        end
    end
    return result
end

-- Never infer island access from a continent ID or a nearby world point.
function planning.teleportDistance(port,target)
    if port.cityOnly and target.map~=port.map then return end
    return coverage.distance(port.landing,target)
end

local function benefit(g,after,baseline)
    local quality=coverage.optimisation.quality
    local _,beforePoints,beforeExcess=quality(baseline,g.referenceYards)
    local _,afterPoints,excess=quality(after,g.referenceYards)
    if not afterPoints then return end
    local gain=afterPoints-beforePoints
    if not g.yards and after>2000 and excess~=0 then return end
    if not baseline then return gain,"first known" end
    local saved=baseline-after
    if saved<=math.max(100,.05*after) then return end
    if excess==0 and beforeExcess>0 then return gain,"reaches best known" end
    if after<=1000 and baseline>1000 then return math.max(1,gain),"closes gap" end
    -- Compare capped yards to avoid rounding a ten-point gain below 10.
    if math.min(3000,beforeExcess)-excess>=300 then return gain,"improves placement" end
    -- Give a small tie-breaking benefit even if both scores floor at zero.
    if baseline>2000 and after>2000 and saved>=math.max(500,.2*baseline) then
        return math.max(1,gain),"shortens long approach"
    end
end

-- One selected approach, with the same reference set and improvement
-- threshold as planning. No network projections or path requests.
function planning.explore(result,sites,caps)
    local first=result.ranked[1]
    local g={target=result.target,yards=first and first.yards}
    for _,site in ipairs(sites) do
        local d=coverage.distance(site,g.target)
        if d and (not g.referenceYards or d<g.referenceYards) then g.referenceYards=d end
    end
    local ports=alternatives({groups={g}},caps,false)
    local a=ports.byGroup[g]
    local view={restricted=ports.restricted,grade=coverage.grade(g.yards)}
    if a then
        view.port,view.distance=a.port or a.hint,a.yards or a.possible
    end
    if not g.referenceYards then return view end
    local quality,_,excess=coverage.optimisation.quality(g.yards,g.referenceYards)
    view.quality=quality
    if excess==0 then
        view.mode="keep"
        return view
    end
    for _,site in ipairs(candidates(sites)) do
        local d=coverage.distance(site,g.target)
        if d and (not view.yards or d<view.yards) then
            view.site,view.yards,view.evidence=site,d,labels[site.confidence]
        end
    end
    if not view.site then return view end
    local gain=benefit(g,view.yards,a and a.yards or g.yards)
    -- In a single-destination view an already excellent, near-best
    -- teleport needs context even if the inn earns some ranking points.
    local closePort=a and a.yards and coverage.grade(a.yards)=="Excellent"
        and coverage.optimisation.quality(a.yards,g.referenceYards)=="Near best"
    if not gain or closePort then view.mode="limited"
    elseif not first then view.mode="first"
    else
        view.mode="add"
        view.closer=g.yards-view.yards
    end
    return view
end

local function prefer(a,b,mode)
    if not b then return true end
    if mode=="gaps" and a.newlyCovered~=b.newlyCovered then return a.newlyCovered end
    if a.value~=b.value then return a.value>b.value end
    if a.after~=b.after then return a.after<b.after end
    return a.key<b.key
end

local function preview(s,opt,site,ports,mode)
    local p={site=site,evidence=labels[site.confidence],changes={},improved=0,locations=0,firstKnown=0,closer=0,
        value=0,gaps=0,favourites=0,overlaps=0}
    local seen={}
    p.projected=coverage.project(s,site,function(row,yards,grade)
        local g=opt.byDestination[row.key]
        local a=ports.byGroup[g]
        local base=a and a.yards or row.yards
        local gain,reason=benefit(g,yards,base)
        local weight=mode=="favourites" and g.favourite and 3 or 1
        local gap=yards<=1000 and (not base or base>1000)
        local change={key=row.key,name=row.name,approach=row.approach,row=row,
            before=row.yards,after=yards,fromGrade=row.grade,toGrade=grade,
            closer=row.yards and row.yards-yards,newlyCovered=gap,meaningful=gain~=nil,
            gain=gain or 0,value=(gain or 0)*weight,reason=reason,baseline=base,
            teleport=a and a.port,group=g}
        p.changes[#p.changes+1]=change
        if gain then p.improved=p.improved+1 end
        if seen[g] then return end
        seen[g]=true
        if a and a.hint and gain and (not base or a.possible<base) then
            local possible=benefit(g,yards,a.possible) or 0
            local loss=gain-possible
            if loss>0 and (not p.warning or loss>p.warning.loss) then
                p.warning={port=a.hint,key=row.key,approach=row.approach,name=row.name,yards=a.possible,loss=loss,after=yards}
            end
        end
        if a and a.port and not gain and benefit(g,yards,row.yards) then
            p.overlaps=p.overlaps+1
            p.overlap=p.overlap or change
        end
        if not gain then return end
        p.locations=p.locations+1
        p.value=p.value+change.value
        if base then p.closer=p.closer+base-yards end
        if not row.yards then p.firstKnown=p.firstKnown+1 end
        if gap then p.gaps=p.gaps+1 end
        if g.favourite then p.favourites=p.favourites+1 end
        if prefer(change,p.example,mode) then p.example=change end
    end)
    p.newlyCovered=p.projected.covered-s.current.covered
    if s.current.score then p.scoreGain=p.projected.score-s.current.score end
    return p
end

local function better(a,b,mode)
    if mode=="gaps" and a.gaps~=b.gaps then return a.gaps>b.gaps end
    if a.value~=b.value then return a.value>b.value end
    if a.gaps~=b.gaps then return a.gaps>b.gaps end
    if a.locations~=b.locations then return a.locations>b.locations end
    if a.closer~=b.closer then return a.closer>b.closer end
    return stronger(a.site,b.site)
end

function planning.rank(s,mode,caps,trial)
    mode=mode or "balanced"
    if mode~="balanced" and mode~="favourites" and mode~="gaps" then return nil,"priority" end
    if not s.collecting then return nil,"disabled" end
    if not s.sites then return nil,s.unavailable end
    local opt=s.optimisation or coverage.optimisation.build(s)
    local ports=alternatives(opt,caps,trial)
    local ranked,byDestination,excluded={},{},{}
    for _,site in ipairs(candidates(s.sites)) do
        local p=preview(s,opt,site,ports,mode)
        if p.improved>0 then
            p.optimisation=coverage.optimisation.project(opt,site)
            ranked[#ranked+1]=p
            for _,change in ipairs(p.changes) do
                if change.meaningful then
                    local prior=byDestination[change.key]
                    if not prior or change.after<prior.change.after then
                        byDestination[change.key]={placement=p,change=change}
                    end
                end
            end
        elseif p.overlap then
            excluded[#excluded+1]=p
        end
    end
    table.sort(ranked,function(a,b) return better(a,b,mode) end)
    return {snapshot=s,priority=mode,ranked=ranked,byDestination=byDestination,
        ports=ports,excluded=excluded,trial=trial}
end

local function explain(p,mode,report)
    local e=p.example
    local from=e.teleport and ("Teleport to "..e.teleport.name) or "Navigator"
    local route=e.baseline and ("%s %.0f to %.0f yd"):format(from,e.baseline,e.after)
        or ("first position at %.0f yd"):format(e.after)
    local why=mode=="gaps" and (" / gaps closed: "..p.gaps)
        or mode=="favourites" and (" / favourites x3: "..p.favourites) or ""
    report(("  Ranking points: %.1f%s / %s / %s / %s"):format(p.value,why,e.name,e.reason,route))
    if p.overlap then
        local c=p.overlap
        report(("  Limited benefit at %s: %s teleport %.0f yd vs proposed %.0f yd")
            :format(c.name,c.teleport.name,c.baseline,c.after))
    elseif p.warning then
        local w=p.warning
        report(("  Possible overlap at %s: %s teleport ~%.0f vs proposed %.0f yd (unverified)")
            :format(w.name,w.port.name,w.yards,w.after))
    end
end

function planning.describe(db,id,side,mode,report,trial)
    local s=coverage.snapshot(db,id,side)
    if not s then return report("Planning unavailable.") end
    local caps=s.collecting and s.sites and newMageTeleports().capabilities(side,true)
    local result,why=planning.rank(s,mode~="" and mode or "balanced",caps,trial)
    if why=="priority" then return report("Try /ley plan, /ley plan favourites or /ley plan gaps.") end
    if why=="disabled" then return report("Planning requires Remember Navigator positions.") end
    if not result then return report("Planning unavailable: "..why) end
    local t=s.current
    report(("Add one new Navigator (%s, straight-line) / current %d of %d / best known %d of %d")
        :format(result.priority,t.covered,t.total,s.best.covered,t.total))
    report(coverage.optimisation.summary(s.optimisation))
    local ports=result.ports
    report(("Learned teleports: %d verified horizontally, %d provisional, %d unmapped / knowledge unknown: %d")
        :format(ports.verified,ports.provisional,ports.unmapped,ports.unknown))
    if ports.restricted then report(ports.restricted.." applies only within the city. Transport excluded.") end
    if trial then report(ports.provisional>0 and "Mage preview only: includes provisional landings. Terrain unchecked."
        or "Mage preview only: no additional provisional landings. Terrain unchecked.")
    elseif ports.provisional>0 then report("Provisional landings are advisory. Try /ley plan mage to compare.") end
    if s.missing>0 then report(("Partial catalogue: %d unavailable projections."):format(s.missing)) end
    if #result.excluded>0 then
        local p=result.excluded[1]
        local c=p.overlap
        report(("Teleport overlap excluded %d %s. Example: %s for %s / %s teleport %.0f vs %.0f yd")
            :format(#result.excluded,#result.excluded==1 and "placement" or "placements",
                p.site.name,c.name,c.teleport.name,c.baseline,c.after))
    end
    if #result.ranked==0 then return report("No meaningful placement found in comparable data.") end
    for i=1,math.min(4,#result.ranked) do
        local p=result.ranked[i]
        local opt=p.optimisation
        local score=opt.score and ("%.1f"):format(opt.score) or "unknown"
        local gain=opt.gain and (" (+%.1f)"):format(opt.gain) or ""
        report(("%d. %s (%s, %s) / %d of %d (+%d) / optimisation %s%s / destinations: %d / locations: %d / first known: %d")
            :format(i,p.site.name,Directory.mapName(p.site.map),labels[p.site.confidence],
                p.projected.covered,t.total,p.newlyCovered,score,gain,p.improved,p.locations,p.firstKnown))
        explain(p,result.priority,report)
    end
    return result
end
return planning
