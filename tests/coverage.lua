local book=makeBook()
local coverage=book.coverage
local grade=coverage.grade
for _,n in ipairs({-1,0/0,math.huge,"0"}) do assert(grade(n)=="Unknown") end
assert(grade(nil)=="Unknown" and grade(0)=="Excellent" and grade(500)=="Excellent")
assert(grade(500.01)=="Good" and grade(1000)=="Good")
assert(grade(1000.01)=="Fair" and grade(2000)=="Fair" and grade(2000.01)=="Distant")

local db,id=FlowNavTravelDB,"Player-Aster"
local function snapshot(o,side) return coverage.snapshot(db,id,side or "Alliance",o) end
local s=snapshot()
assert(s.current.total==42 and s.links==8 and s.best.covered>=s.current.covered)
assert(s.missing>0 and s.current.counts.Unknown>0)
local strat=snapshot({query="Stratholme"}).rows[1]
assert(strat.comparable==5 and strat.nearest.peer=="Player-A")
assert(strat.nearest.place=="Inn" and strat.nearest.map==2548 and strat.nearest.seconds==100)
assert(strat.grade=="Excellent" and strat.bestYards<=strat.yards)
assert(snapshot({query="strat",maxAge=10}).rows[1].nearest.peer=="Player-G")
assert(not snapshot({maxAge=-1}) and not snapshot({maxAge=0/0}))
local none=snapshot({query="strat",maxAge=0})
assert(none.current.score==nil and none.current.counts.Unknown==1 and none.best.covered==1)
local empty=snapshot({query="unmatched!"})
assert(empty.current.total==0 and not empty.current.percent and not empty.best.score)
local unknown=snapshot(nil,"Neutral")
assert(not unknown.best and unknown.unavailable=="faction" and unknown.current.score==s.current.score)
local barrow=book.search("barrow")[1].destination
local opt={query="barrow",approaches={}}
assert(snapshot(opt).rows[1].reason=="ambiguous")
opt.approaches[barrow.key]="invalid"
assert(snapshot(opt).rows[1].reason=="selection")
opt.approaches[barrow.key]=barrow.approaches[1].key
local chosen=snapshot(opt)
assert(chosen.current.total==1 and chosen.rows[1].nearest.peer=="Player-D")

-- A separate synthetic grid isolates sites by map. Only one known link.
local oldMap,oldPlaces=C_Map,FlowNavTravelPlaces
local records=FlowNavTravelDirectory.mains[id]
local link=records["Player-Lyra"]
local oldPoint=link.point
link.point={map=2548,x=.125,y=.25,time=1699999999,place="Inn"}
C_Map={
    GetMapInfo=function(m) return {mapID=m,mapType=m==2548 and 3 or 4} end,
    GetWorldPosFromMapPos=function(m,p)
        local x,y=p:GetXY()
        return 0,CreateVector2D(x*8000,y*8000)
    end,
    GetMapPosFromWorldPos=function(c,p,m)
        local x,y=p:GetXY()
        return m,CreateVector2D(x/8000,y/8000)
    end
}
local places={version=1,nextID=6,rows={}}
for i,x in ipairs({.125,.21875,.3125,.5,.75}) do
    places.rows[i]={map=i==5 and 2482 or 2548,x=x,y=.25,name="Test "..i,icon="Pin",
        note="",category="General",favourite=i==1}
end
FlowNavTravelPlaces=places
book=makeBook()
coverage=book.coverage
local o={kind="personal",maxAge=1}
local grid=snapshot(o)
assert(grid.current.total==5 and grid.current.covered==2 and grid.current.percent==40)
assert(grid.current.score==39 and grid.best.covered==2)
for _,n in pairs(grid.current.counts) do assert(n==1) end
assert(grid.rows[1].yards==0 and grid.rows[1].bestYards==0)
assert(grid.rows[5].reason=="approach")
assert(snapshot({kind="personal",favourites=true}).current.total==1)
-- A local-only resting point can improve potential, never current coverage.
link.restSite={version=1,map=2548,x=.5,y=.25,time=1699999999,faction="Alliance",travel=true}
local learned=snapshot(o)
assert(learned.current.score==39 and learned.best.covered==3 and learned.rows[4].bestYards==0)
local plan=book.planning.rank(learned)
local p=plan.ranked[1]
assert(p.site.confidence=="travel" and p.site.site=="local")
assert(p.newlyCovered==1 and p.projected.covered==3 and p.projected.score==59 and p.scoreGain==20)
assert(plan.byDestination["personal/4"].change.closer==3000 and not plan.byDestination["personal/5"])
assert(learned.current.score==39 and learned.rows[4].grade=="Distant")
assert(snapshot(o,"Horde").best.covered==2)
link.restSite.time=1699999900
assert(snapshot(o).best.covered==2)
assert(not book.planning.rank(snapshot(o)).byDestination["personal/4"])
link.restSite=nil
places.rows[4].x,places.rows[4].y=.646,.841
book=makeBook()
coverage=book.coverage
assert(snapshot(o).best.covered==3 and snapshot(o,"Horde").best.covered==2)
local function fourth(side)
    return book.planning.rank(snapshot(o,side)).byDestination["personal/4"]
end
assert(fourth().placement.site.key=="farholde")
local horde=fourth("Horde")
assert(horde and horde.placement.site.key=="powderfuse" and not horde.change.newlyCovered)
link.restSite={version=1,map=2548,x=.647,y=.841,time=1699999999,faction="Alliance",travel=false}
local matched=book.planning.rank(snapshot(o))
assert(matched.byDestination["personal/4"].placement.site.confidence=="rest")
local count=0
for _,item in ipairs(matched.ranked) do if item.site.key=="farholde" then count=count+1 end end
assert(count==1)
link.restSite=nil
link.point=oldPoint
C_Map,FlowNavTravelPlaces=oldMap,oldPlaces
