local book=makeBook()
local opt=book.coverage.optimisation
local function close(a,b) return math.abs(a-b)<.000001 end
for _,example in ipairs({
    {0,"Best known",100},{100,"Best known",100},{100.01,"Near best",99.999666667},
    {400,"Near best",90},{400.01,"Improvement available",89.999666667},
    {1600,"Improvement available",50},{1600.01,"Significant improvement",49.999666667},
    {3100,"Significant improvement",0},{9000,"Significant improvement",0},
}) do
    local label,points=opt.quality(example[1],0)
    assert(label==example[2] and close(points,example[3]))
end
assert(opt.quality(4200,4000)=="Best known" and opt.quality(4201,4000)=="Near best")
assert(opt.quality(2100,2250)=="Best known")
assert(opt.quality(0,nil)=="Unknown" and select(2,opt.quality(0,nil))==nil)
assert(select(2,opt.quality(nil,0))==0)
for _,bad in ipairs({-1,0/0,math.huge,"1"}) do assert(opt.quality(bad,5)=="Unknown") end

local function row(key,c,x,d,ref,star)
    return {key=key,target={c=c,x=x,y=10},yards=d,referenceYards=ref,favourite=star}
end
local a=row("wing",0,10,2249,2249)
local b=row("wing2",0,10,2249,2249,true)
local far=row("far",1,10,3200,100)
local missing=row("missing",0,9000,nil,0)
local near=row("near",0,10.00001,500,100)
local t=opt.build({rows={a,b,far,missing,near,row("alone",1,0,0,nil),{key="ambiguous"}}})
assert(t.unresolved==1 and t.noReference==1 and #t.groups==5 and t.total==4)
assert(t.byDestination.wing==t.byDestination.wing2 and t.byDestination.wing.favourite)
assert(t.byDestination.wing~=t.byDestination.near and t.byDestination.wing~=t.byDestination.far)
assert(t.assessed==3 and t.score==47.5 and t.counts.Unknown==2)
local first={world=missing.target}
local second={world=far.target}
local plus=opt.project(t,first)
assert(plus.score==72.5 and plus.firstKnown==1 and plus.improved==1 and plus.gain==25)
assert(t.score==47.5 and t.byDestination.missing.yards==nil)
local both=opt.project(plus,second)
assert(both.score==97.5 and both.gain==25 and plus.score==72.5)
assert(opt.project(opt.project(t,second),first).score==both.score)
assert(opt.project(both,second).gain==0)
local blank=opt.build({rows={missing}})
local initial=opt.project(blank,first)
assert(not blank.score and not initial.gain and initial.score==100)
assert(not opt.build({rows={}}).score)
assert(opt.build({rows={far}}).score==0)

local function snapshot(query,age,side)
    return book.coverage.snapshot(FlowNavTravelDB,"Player-Aster",side or "Alliance",
        {query=query,maxAge=age})
end
local sm=snapshot("Scarlet Monastery")
assert(#sm.rows==4 and #sm.optimisation.groups==1 and #sm.optimisation.groups[1].keys==4)
assert(snapshot("barrow").optimisation.unresolved==1)
assert(not snapshot("strat",0).optimisation.score)
assert(not snapshot("strat",nil,"Neutral").optimisation.score)
local s=snapshot("")
for _,mode in ipairs({"balanced","gaps","favourites"}) do
    local list=book.planning.rank(s,mode)
    assert(#list.ranked>0)
    for _,p in ipairs(list.ranked) do
        assert(p.optimisation.score>=s.optimisation.score and p.optimisation.gain>=0)
    end
end
