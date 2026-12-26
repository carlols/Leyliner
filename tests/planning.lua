-- Known yard geometry, deliberately separated candidate clusters.
local book=makeBook()
local rank,grade=book.planning.rank,book.coverage.grade
local function site(key,x)
    return {key=key,confidence="catalogued",world={c=0,x=x,y=0}}
end
local function row(key,x,old,star,reference)
    local label,points=grade(old)
    return {key=key,target={c=0,x=x,y=0},yards=old,grade=label,points=points,favourite=star,
        referenceYards=reference or 0}
end
local a,b,c=site("a",0),site("b",10000),site("c",20000)
local s={collecting=true,sites={c,b,a},current={covered=1,score=31.25},rows={
    row("one",0,2400),row("two",10750,1500,false,750),row("three",10800,1250,false,800),row("four",20000,900,true)
}}
local balanced=rank(s)
assert(balanced.ranked[1].site==a and balanced.ranked[1].newlyCovered==1)
assert(rank(s,"gaps").ranked[1].site==b and rank(s,"gaps").ranked[1].newlyCovered==2)
local fav=rank(s,"favourites").ranked[1]
assert(fav.site==c and fav.newlyCovered==0 and fav.projected.score==40)
assert(balanced.byDestination.two.placement.site==b and balanced.byDestination.four.placement.site==c)
assert(s.sites[1]==c and s.rows[1].yards==2400 and not rank(s,"bad"))
assert(fav.value==3*balanced.byDestination.four.placement.value)
-- A favourite shared by several wings applies its weight once.
s.rows[5]=row("alias",20000,900,true)
local shared=rank(s,"favourites")
assert(shared.ranked[1].value==fav.value and shared.ranked[1].locations==1)
assert(shared.ranked[1].improved==2 and shared.ranked[1].favourites==1)
assert(shared.byDestination.alias and shared.byDestination.four)
s.rows[5]=nil

local port={name="City",learned=true,ready=false,landing=site("landing",50)}
local caps={ports={port}}
local advisory=rank(s,nil,caps)
assert(advisory.ranked[1].site==a and advisory.ranked[1].warning.port==port)
local trial=rank(s,nil,caps,true)
assert(not trial.byDestination.one and trial.ranked[1].site==b and trial.excluded[1].site==a)
port.verified=true
local live=rank(s,nil,caps)
assert(not live.byDestination.one and live.ranked[1].site==b)
assert(live.ranked[1].optimisation.score==balanced.byDestination.two.placement.optimisation.score)
port.cityOnly,port.map,port.c=true,1457,0
assert(rank(s,nil,caps).byDestination.one and rank(s,nil,caps,true).byDestination.one)
s.rows[1].target.map=1438
assert(rank(s,nil,caps,true).byDestination.one)
s.rows[1].target.map=1457
assert(not rank(s,nil,caps).byDestination.one)
s.rows[5]=row("same",0,2400)
assert(rank(s,nil,caps).byDestination.one and s.rows[1].target.map==1457)
s.rows[5]=nil
s.rows[1].target.map,port.cityOnly=nil,nil
port.ready=true
assert(not rank(s,nil,caps).byDestination.one)
port.learned=false
assert(rank(s,nil,caps).ranked[1].site==a)
port.learned=nil
assert(rank(s,nil,caps).ports.unknown==1 and rank(s,nil,caps).ranked[1].site==a)
port.learned=true
port.landing.world.c=1
assert(rank(s,nil,caps).ranked[1].site==a)
port.landing=nil
assert(rank(s,nil,caps).ports.unmapped==1 and rank(s,nil,caps).ranked[1].site==a)
port.landing=site("landing",650)
local reduced=rank(s,nil,caps).byDestination.one
assert(reduced.change.teleport==port and reduced.change.baseline==650 and reduced.change.before==2400)
assert(reduced.placement.gaps==0 and reduced.placement.newlyCovered==1)
assert(reduced.placement.value<balanced.ranked[1].value)
local mixed={sites={a},collecting=true,current={covered=0,score=0},
    rows={row("overlap",650,3000,false,650),row("useful",-500,3000,false,500)}}
local multi=rank(mixed,nil,caps)
assert(#multi.ranked==1 and multi.ranked[1].overlaps==1 and multi.ranked[1].locations==1)
assert(multi.byDestination.useful and not multi.byDestination.overlap)
assert(multi.ranked[1].newlyCovered==2 and multi.ranked[1].gaps==1)
caps.ports[2]={name="Closer",learned=true,verified=true,landing=site("near",10)}
assert(not rank(s,nil,caps).byDestination.one)

s.sites={a}
s.current={covered=0,score=0}
s.rows={row("edge",999,1001),row("similar",2004,2075)}
assert(#rank(s).ranked==0)
s.rows={row("far",2300,8400)}
local far=rank(s).ranked[1]
assert(far.scoreGain==0 and far.closer==6100 and far.newlyCovered==0)
s.rows={row("long",5000,10000)}
assert(rank(s).ranked[1].example.reason=="shortens long approach")
s.rows={row("tiny",5000,5350)}
assert(#rank(s).ranked==0)
s.rows={row("ten",1500,1800)}
assert(rank(s).ranked[1].example.reason=="improves placement")
s.rows={row("isolated",2300,nil,false,2300)}
assert(rank(s).ranked[1].firstKnown==1)
s.rows={row("weak",2300,nil,false,1000)}
assert(#rank(s).ranked==0)
s.rows={row("absent",400,nil)}
s.current.score=nil
local start=rank(s).ranked[1]
assert(start.firstKnown==1 and not start.scoreGain and not start.changes[1].closer)
assert(start.projected.score==100 and start.newlyCovered==1)
s.rows[1].target.c=1
assert(#rank(s).ranked==0)
s.rows[1].target=nil
assert(#rank(s).ranked==0)
s.rows={row("tie",0,nil)}
local d=site("d",0)
s.sites={d,a}
assert(rank(s).ranked[1].site==a)
d.site,d.confidence,d.time="local","travel",123
a.site,a.confidence,a.time="local","rest",456
assert(#rank(s).ranked==1 and rank(s).ranked[1].site==d)
s.sites,s.unavailable=nil,"faction"
assert(select(2,rank(s))=="faction")
s.collecting=false
assert(select(2,rank(s))=="disabled")

-- Explore compares one approach without changing the saved ranking.
local explore=book.planning.explore
local selected={target={c=0,x=0,y=0,map=123},ranked={{yards=11850}}}
local inn=site("Chapel",2249)
local spell={name="City",learned=true,verified=true,landing=site("City",8377)}
local spells={ports={spell}}
local view=explore(selected,{inn},spells)
assert(view.mode=="add" and view.closer==9601 and view.port==spell and view.distance==8377)
assert(view.evidence=="Catalogued" and view.quality=="Significant improvement")
spell.landing=site("City",209)
local nearby=site("Nearby",78)
assert(explore(selected,{nearby},spells).mode=="limited")
spell.verified=false
assert(explore(selected,{nearby},spells).mode=="add")
spell.cityOnly,spell.map,spell.c=true,1457,0
selected.ranked[1].yards=2250
view=explore(selected,{inn},spells)
assert(view.grade=="Distant" and view.mode=="keep" and not view.site)
assert(view.restricted=="City" and not view.port)
selected.ranked={}
view=explore(selected,{inn},spells)
assert(view.mode=="first" and not view.closer and view.site==inn)
selected.target.c=1
assert(not explore(selected,{inn},spells).mode)
