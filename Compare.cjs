// A/B replay of synthetic game events. Nothing is launched or installed.
const { LuaFactory } = require('wasmoon');
const fs = require('fs');
const path = require('path');
const assert = require('assert').strict;
const read = name => fs.readFileSync(path.join(__dirname,name),'utf8').replace(/^\uFEFF/,'');
const hooks = read('mock.lua').split('local a=fresh()')[0];
const replay = `
local function shot(i) return {id=i,call=function(_,n,c)
    if c=="chainsaw.EmShellCh1c0z0ThrowingExtra" then return {id=i} end
end} end
local function play(fn)
   local t=fresh({backing=true})
   assert(t.report.state=="ready")
   t.p.IsEnable=false;t.p.JustTiming=false
   fn(t)
   return t.calls
end
local function claw(i)
    return {id=i,call=function(_,n,c)
        if n=="getComponent(System.Type)" and c=="chainsaw.Ch1f8z0BodyUpdater" then return {id=i} end
    end}
end
-- Five synthetic strikes, never a recording or a claim about game success.
local function combo(t,mode)
    local k={id=171,call=function() end}
    for i=1,5 do
        t.p.InputTrigger=false
        if mode=="switch" then
            t:sign(i%2+1,0,true,true,k)
        else
            t:sign(2,0,false,true,k)
            if mode=="pulse" then t:step(1);t:sign(2,0,false,false,k) end
        end
        t:step(1)
    end
end
local tests={
   play(function(t) t:sign(0,0,false,true) end),
   play(function(t) t:sign(0,0,true,true) end),
   play(function(t) t:sign(3,0,false,true,shot(1)) end),
   play(function(t) t:sign(0,0,false,true,shot(2)) end),
   play(function(t) t:sign(3,0,false,false,shot(3)); t:step(1); t.p.IsEnable=true; t:update() end),
   play(function(t) t:sign(3,0,true,true,shot(4)); t.p.InputTrigger=false;t:step(1);t:sign(3,0,true,true,shot(5)) end),
   play(function(t) t:sign(3,1,true,true,shot(6)) end),
   play(function(t) t.p.ActionTarget=claw(7);t.p.IsOpenGui=true;t:update() end),
   play(function(t) t:sign(0,0,true,true,claw(8)); t.p.InputTrigger=false;t:step(1);t:sign(0,0,true,true,claw(9)) end),
   play(function(t) t:sign(23,1,true,true,claw(10)) end),
   play(function(t) t:sign(0,0,false,true,claw(11)) end),
   play(function(t) combo(t,"pulse") end),
   play(function(t) combo(t,"switch") end),
   play(function(t) combo(t,"hold") end)
}
return table.concat(tests,",")
`;
(async()=>{
  for (const [name,expected] of [
    ['v1/EdgeParry.lua','0,1,0,0,0,1,0,0,1,0,0'],
    ['package-1.1/EdgeParry.lua','0,1,1,1,1,2,0,0,1,0,0'],
    ['package-1.2/EdgeParry.lua','0,1,1,1,1,2,0,1,2,0,1'],
    ['package-1.3/EdgeParry.lua','0,1,1,1,1,2,0,1,2,0,1'],
    ['EdgeParry.lua','0,1,1,1,1,2,0,1,2,0,1']
  ]){
    const l=await new LuaFactory().createEngine();
    try {
      const result=await l.doString('local function mod(_ENV)\n'+read(name)+'\nend\n'+hooks+replay);
      console.log(name,result);
      assert.equal(result,expected+(name==='EdgeParry.lua'?',5,5,1':',0,1,0'));
    } finally { l.global.close(); }
  }
})().catch(err=>{console.error(err);process.exitCode=1});
