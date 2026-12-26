-- The legacy pilot is exercised only by the offline archive replay.
local f=...
local logs,calls={},0
function print(msg) logs[#logs+1]=msg end
local function trap() calls=calls+1 end
for _,minor in ipairs({0,18,99}) do
    ShortestPathForever=minor>0 and {API={version=2,minor=minor,NavVersion=trap,
        EstimateWalks=trap,WalkPath=trap,PlanRoute=trap}} or nil
    for _,cmd in ipairs({"walks","walks fresh"}) do
        logs={}
        f.cmd(cmd)
        f.advance(1)
        assert(#logs==1 and logs[1]:find("Ground routes unavailable",1,true))
        assert(logs[1]:find("/ley closest",1,true) and calls==0)
        f.cmd("walks stop")
        assert(#logs==1)
    end
end
