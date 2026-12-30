-- Mock REFramework. Validates Lua behavior, not real game signatures or animation timing.
local passed=0
local function expect(label,ok)
    assert(ok,"FAIL "..label)
    passed=passed+1
    print("ok "..label)
end
local function fresh(opt)
    opt=opt or {}
    local x={hooks={},calls=0, writes=0,frame=0,checks={},warns=0}
    local function typ(name,value)
        local t={methods={},fields={}}
        function t:get_full_name() return name end
        function t:is_value_type() return value end
        function t:get_method(n) return self.methods[n] end
        function t:get_field(n) return self.fields[n] end
        function t:get_parent_type() return self.parent end
        return t
    end
    local driver=typ("chainsaw.PlayerHeadActionSign")
    local info=typ("chainsaw.PlayerHeadActionSign.ParryInfo",opt.badInfo)
    local hit=typ("chainsaw.ActionSignHitInfo",opt.value)
    local head=typ("chainsaw.PlayerHeadUpdater")
    local boolean=typ("System.Boolean",true)
    local num=typ("System.Int32",true)
    local go=typ(opt.badSource and "Unexpected.Source" or "via.GameObject")
    local parryKind=typ("chainsaw.PlayerHeadActionSign.Parry.ParryType",true)
    local function enumEntry(t,k,v)
        t.fields[k]={is_static=function() return true end,
            get_data=function(_,o) assert(not o);return v end}
    end
    if not opt.noEnum then
        enumEntry(num,"Ch1b7z0NormalParry",opt.normal or 1)
        enumEntry(num,"Ch1b7z0SpecialParry",opt.special or 2)
        enumEntry(num,"ThrowingParry",opt.throw or 3)
        enumEntry(parryKind,"Throw",opt.kind or 1)
    end
    local void=typ("System.Void",true)
    local function method(t,n,r,a,fn)
        t.methods[n]={ name=n,is_static=function() return false end,
        get_num_params=function() return a and 1 or 0 end,
        get_return_type=function() return r end,
        get_param_types=function() return {a} end,
        call=function(_,o,...) return fn(o,...) end }
    end
    local function field(t,n,ty)
        if opt.missing == n then return end
        if opt.getter then
            method(t,"get_"..n,ty,nil,function(o) return o[n] end)
        else
            local id=opt.backing and ("<"..n..">k__BackingField") or n
            t.fields[id]={get_name=function() return id end,get_type=function() return ty end,
              is_static=function() return false end,get_data=function(_,o) return o[n] end}
        end
    end
    field(driver,"ParryInfo",info)
    for _,n in ipairs({"JustTiming","InputTrigger","IsEnable","RequestReserve","RequestAction","RequestEnable"}) do field(info,n,boolean) end
    field(hit,"JustTiming",boolean)
    field(hit,"ActTiming",boolean)
    field(hit,"ButtonType",num)
    field(hit,"SignType",num)
    field(hit,"OwnerGameObject",go)
    field(info,"ActionTarget",go)
    field(info,"CurrentParryType",parryKind)
    field(info,"IsOpenGui",boolean)
    field(info,"Accepting",boolean)
    local knifeHead=typ("chainsaw.Ch1b7z0HeadUpdater")
    if opt.knifeHook then
        method(knifeHead,"onPlHitActionSign",void,hit)
        knifeHead.methods.onPlHitActionSign.get_declaring_type=function()
            return opt.sharedHook and typ("chainsaw.EnemyHeadUpdater") or knifeHead
        end
    end
    local bossBase=typ("chainsaw.Ch1f8z0HeadUpdaterBase")
    if opt.bossHook then
        method(bossBase,"onPlHitActionSign",void,hit)
        bossBase.methods.onPlHitActionSign.get_declaring_type=function()
            return opt.sharedHook and typ("chainsaw.EnemyHeadUpdater") or bossBase
        end
    end
    if opt.getter then method(info,"set_InputTrigger",void,boolean,function(o,v) o:set_field("InputTrigger",v) end) end
    method(driver,"requestReserveParry",void,nil,function(o)
        x.calls=x.calls+1
        if opt.crash then error("mock failure") end
        if opt.reserveEdge then o.ParryInfo.InputTrigger=true end
        if opt.reenter then x:update("updateParry",x.other) end
    end)
    method(driver,"updateParry",void)
    method(driver,"updateParryRequest",void)
    method(driver,"onHitActionSign",void,hit)
    method(driver,"onHitParry",opt.wrongType and void or boolean,hit)
    method(driver,"get_Head",head,nil,function(o) return o.head end)
    method(head,"hasParryWeapon",boolean,nil,function(o) return o.armed end)
    local function actor(id)
        local p={IsEnable=true,JustTiming=true}
        function p:set_field(k,v)
            assert(k==(opt.backing and "<InputTrigger>k__BackingField" or "InputTrigger") and v==true)
            x.writes=x.writes+1
            self.InputTrigger=v
        end
        return {id=id,ParryInfo=p,head={armed=true}}
    end
    x.d=actor(1)
    x.other=actor(2)
    x.p=x.d.ParryInfo
    local env=setmetatable({
        sdk={
            typeof=function(n)
                if opt.noTypes then error("typeof not supported") end
                return n
            end,
            find_type_definition=function(n)
                if n==driver:get_full_name() then return driver end
                if opt.knifeHook and n==knifeHead:get_full_name() then return knifeHead end
                if opt.bossHook and n==bossBase:get_full_name() then return bossBase end
            end,
            get_tdb_version=function() return 71 end,
            hook=function(m,pre,post) x.hooks[m.name]={pre,post} end,
            to_int64=function(v) return v end,to_ptr=function(o) return o.id end,to_managed_object=function(o) return o end
        },
        reframework={get_game_name=function() return opt.game or "re4" end,
            is_key_down=function(_,vk) assert(vk==0x77);return x.down end},
        re={on_frame=function(fn) x.tick=fn end,on_draw_ui=function(fn) x.ui=fn end,on_script_reset=function(fn) x.flush=fn end},
        json={load_file=function(fn) assert(fn=="EdgeParry_settings.json");return opt.prefs end,
            dump_file=function(fn,data)
            if fn=="EdgeParry_settings.json" then x.saved=data;return true end
            assert(fn=="EdgeParry_status.json"); x.report=data
            if opt.ioError then error("write error") end
        end},
        log={info=function() end,error=function(s) x.error=s end,warn=function() x.warns=x.warns+1 end},
        imgui={tree_node=function() return true end,tree_pop=function() end,text=function() end,
               checkbox=function(k,v) if x.checks[k]~=nil then return true,x.checks[k] end return false,v end},
        draw={text=function(s) x.draw=s end}
    },{__index=_G})
    function x:update(name,d,s)
        local f=self.hooks[name or "updateParry"]
        local ret=f[1]({[2]=d or self.d,[3]=s})
        assert(ret==nil and f[2](123)==123,"must preserve original")
    end
    function x:sign(kind,button,just,act,source)
        self:update("onHitActionSign",nil,{SignType=kind,ButtonType=button,JustTiming=just,ActTiming=act,OwnerGameObject=source})
    end
    function x:reply(v) assert(self.hooks.onHitParry[2](v)==v) end
    function x:step(n,key) self.down=key or false;for i=1,n do self.tick() end end
    function x:option(k,v) self.checks[k]=v;self.ui();self.checks={} end
    mod(env)
    return x
end
local a=fresh()
expect("initial report",a.report.state=="ready" and a.report.enabled and a.report.strict and a.report.bindings.events==4)
a.p.JustTiming=false;a:update();a:sign(0,0,false,true)
expect("wait for just timing", a.calls==0)
a.p.JustTiming=true;a.p.IsEnable=false;a:update()
expect("ignore inactive window",a.calls==0)
a.p.RequestEnable=true;a:update("updateParryRequest")
expect("pending enable and just timing",a.calls==1 and a.writes==1)
a.p.InputTrigger=false
for i=1,6 do a:step(1);a:update();a:update("updateParryRequest");a:sign(2,0,true) end
expect("sustained window and cross-event dedup",a.calls==1)
a:reply(0);a:reply(1);a:reply(1);a:step(45)
expect("reply counted once not assumed perfect",a.report.confirmed==1 and a.report.attempts==1 and a.report.perfect==-1)
a:update();a:step(31);a:reply(1);a.flush()
expect("new window and expired reply",a.calls==2 and a.report.confirmed==1)
for _,k in ipairs({"InputTrigger","RequestReserve","RequestAction"}) do
    local t=fresh();t.p[k]=true;t:update();t.p[k]=false;t:step(1);t:update()
    expect("respect manual "..k,t.calls==0 and t.writes==0)
end
local b=fresh();b.d.head.armed=false;b:update();b:sign(0,0,true)
expect("no usable knife",b.calls==0 and b.writes==0)
b.d.head.armed=true;b:update()
expect("knife recovered",b.calls==1)
local c=fresh({reenter=true});c:update()
expect("block nested callback",c.calls==1 and c.writes==1)
c:update(nil,c.other);expect("distinct owner",c.calls==2)
local d=fresh();d:step(4,true);d:update();d:sign(0,0,true)
expect("F8 press and hold",d.report.enabled==false and d.calls==0 and d.draw:find("OFF"))
d:step(1);d:step(1,true);d:update()
expect("F8 resume",d.calls==1 and d.report.enabled)
d:option("Auto parry   [F8]",false);d:step(2);d:update(nil,d.other)
expect("UI pause",d.calls==1)
local e=fresh()
for _,kind in ipairs({-1,5,6,8,9,10,11,12,14}) do e:sign(kind,0,true) end
e:sign(0,1,true);e:sign(13,2,true)
expect("reject other attacks and buttons",e.calls==0)
for _,kind in ipairs({0,1,2,3,4,13}) do e:sign(kind,0,true);e.p.InputTrigger=false;e:step(2) end
expect("accepted sign types",e.calls==6)
local f=fresh();f:option("Perfect timing only",false);f:sign(13,0,false,false)
expect("fallback sign requires action timing",f.calls==0)
f:sign(13,0,false,true);expect("fallback action timing",f.calls==1)
f:step(2);f.p.InputTrigger=false;f.p.JustTiming=false;f:update()
expect("fallback enabled window",f.calls==2)
for _,key in ipairs({"value","getter","backing","reserveEdge"}) do
    local t=fresh({[key]=true}); t:update();t.flush()
    expect("alternate "..key,t.report.state=="ready" and t.calls==1 and t.writes==(key=="reserveEdge" and 0 or 1)
       and t.report.bindings.events==(key=="value" and 3 or 4))
end
local g=fresh({missing="RequestEnable"});g:update()
expect("optional field absent",g.calls==1)
for _,opt in ipairs({{missing="JustTiming"},{wrongType=true},{badInfo=true}}) do
    local t=fresh(opt);t:step(1,true)
    expect("incompatible interface disabled",t.report.state=="unsupported" and not t.report.enabled and t.calls==0)
end
local h=fresh({crash=true});h:update();h:step(1,true);h:update();h.flush()
expect("runtime exception disables automation",h.calls==1 and h.report.state=="error" and not h.report.enabled)
local i=fresh({ioError=true});i:update()
expect("diagnostic I/O failure",i.warns>0 and i.calls==1)
local j=fresh({game="re2"})
expect("wrong game ignored",j.tick==nil and not j.report)

-- Projectile regression fixtures. ActTiming alone was discarded under the 1.0 defaults.
local function projectile(k,component)
    return {id=k,call=function(_,name,t)
        assert(name=="getComponent(System.Type)")
        if component=="error" then error("component lookup unavailable") end
        if t=="chainsaw.EmShellCh1c0z0"..component then return {id=k} end
    end}
end
local axe=projectile(80,"ThrowingExtra")
local bolt=projectile(81,"ThrowingExtra")
local sickle=projectile(82,"Throwing")
local explosive=projectile(83,"CrossbowExplosiveBolt")
local enemy=projectile(84,"Other")
local function ranged(opt)
    local t=fresh(opt)
    t.p.JustTiming=false;t.p.IsEnable=false
    return t
end
local option="Projectiles: allow regular timing"
local aa=ranged()
expect("1.3.1 strict melee and both assists on by default",aa.report.version=="1.3.1" and aa.report.ranged and aa.report.strict and aa.report.saddler)
aa:sign(0,0,false,true,enemy)
expect("melee unaffected by projectile window",aa.calls==0)
aa:sign(3,0,false,true,axe);aa:reply(1);aa.flush()
expect("throwing sign acts without JustTiming",aa.calls==1 and aa.report.projectileAttempts==1 and aa.report.projectileResponses==1)
aa.p.InputTrigger=false;aa.p.IsEnable=true;aa.p.ActionTarget=axe
for row=1,9 do aa:step(1);aa:sign(3,0,false,true,axe);aa:update();aa:update("updateParryRequest") end
expect("one axe spanning multiple frames deduplicated",aa.calls==1)
aa:step(1);aa:sign(3,0,false,true,bolt);aa:reply(0);aa.flush()
expect("second projectile on next frame gets a new window",aa.calls==2 and aa.report.projectileResponses==1)
aa.p.InputTrigger=false;aa:sign(3,0,false,true,axe);aa:sign(3,0,false,true,sickle)
expect("one action per player in same frame",aa.calls==2)
aa:step(1);aa:sign(3,0,false,true,sickle);aa:reply(1);aa:reply(1);aa.flush()
expect("second same-frame projectile still eligible while visible next frame",aa.calls==3 and aa.report.projectileResponses==1 and aa.report.ambiguousResponses==1)
for _,o in ipairs({axe,bolt,sickle,explosive}) do
    local t=ranged(); t:sign(0,0,false,true,o);t.flush()
    expect("shell on ordinary sign "..o.id,t.calls==1 and t.report.projectileAttempts==1 and t.report.projectileActSignals==1)
end
local n=ranged();n:sign(3,0,false,false,axe);n:update()
expect("no active timing or window",n.calls==0)
n:step(1);n.p.RequestEnable=true;n:update("updateParryRequest");n.flush()
expect("one-frame delayed eligible window",n.calls==1 and n.report.projectileWindowAttempts==1)
local m=ranged();m:sign(3,0,false,false,axe);m:step(2);m.p.IsEnable=true;m:update()
expect("stale pending sign expires",m.calls==0)
local stale=ranged();stale:sign(3,0,false,false,axe);stale.p.ActionTarget=enemy;stale.p.IsEnable=true;stale:update()
expect("mismatched live target is not the pending projectile",stale.calls==0)
local normal=ranged({throw=0,kind=0});normal:sign(0,0,false,true,enemy);normal.p.ActionTarget=enemy
normal.p.CurrentParryType=0;normal.p.IsEnable=true;normal:step(2);normal:update()
expect("invalid enum lookup never enables normal melee",normal.calls==0)
local t=ranged();t.p.ActionTarget=bolt;t.p.IsEnable=true;t:update();t.flush()
expect("target-only live shell",t.calls==1 and t.report.projectileTargetAttempts==1)
local q=ranged({kind=23});q.p.CurrentParryType=23;q.p.IsEnable=true;q:update()
expect("stale throw enum without target ignored",q.calls==0)
q.p.ActionTarget=enemy;q:sign(0,0,false,true,enemy);q:update()
expect("normal melee sign supersedes stale throw",q.calls==0)
local w=ranged({kind=23});w.p.CurrentParryType=23;w.p.ActionTarget=projectile(97,"Other");w.p.IsEnable=true;w:update()
expect("throw enum resolved by name with current target",w.calls==1)
local v=ranged({throw=88});v:sign(88,0,false,true)
expect("throw sign number resolved by name",v.calls==1)
for _,k in ipairs({"noTypes","badSource","noEnum","getter","backing"}) do
    local t=ranged({[k]=true});t:sign(3,0,false,true,axe);t.flush()
    expect("projectile compatibility "..k,t.calls==1 and t.report.state=="ready")
end
local r=ranged();r:option(option,false);r:sign(3,0,false,true,axe);r.p.IsEnable=true;r.p.ActionTarget=axe;r:update()
expect("separate ranged toggle restores strict timing",r.calls==0)
r:sign(3,0,true,false,axe);r.flush()
expect("strict projectile still reacts to JustTiming",r.calls==1 and r.report.projectileJustSignals==1)
local y=ranged();y:sign(3,1,true,true,axe);y:sign(8,0,true,true,bolt);y:sign(0,0,false,true,projectile(85,"error"));y.flush()
expect("evade, invalid sign and component failure do not trigger",y.calls==0 and y.report.state=="ready")
y:step(1,true);y:sign(3,0,true,true,bolt);y.p.IsEnable=true;y.p.ActionTarget=bolt;y:update()
expect("F8 blocks ranged input",y.calls==0)
local z=ranged();z.d.head.armed=false;z:sign(3,0,true,true,axe);z.p.IsEnable=true;z:update()
expect("no knife blocks ranged attempt",z.calls==0)
local u=ranged();u.p.InputTrigger=true;u:sign(3,0,false,true,bolt);u.p.InputTrigger=false;u:step(1);u:sign(3,0,false,true,bolt)
expect("manual input prevents duplicate projectile parry",u.calls==0)
local mix=ranged();mix:sign(0,0,true,true,enemy);mix.p.InputTrigger=false;mix:step(1);mix:sign(3,0,false,true,axe)
mix:reply(1);mix:step(1);mix.p.InputTrigger=false;mix:sign(0,0,true,true,enemy);mix:reply(1);mix.flush()
expect("melee projectile melee counted separately",mix.calls==3 and mix.report.projectileAttempts==1 and mix.report.projectileResponses==0 and mix.report.ambiguousResponses==1 and mix.report.confirmed==1)
-- Chapter 16. These are synthetic signals, not a recording of a real fight.
local function part(k,component,name,parent)
    local o={id=k}
    function o:call(n,t)
        if n=="getComponent(System.Type)" and component and t=="chainsaw."..component then return {id=k+1000} end
        if n=="get_Name" then return name end
        if n=="get_Transform" and parent then
            return {call=function(_,p) if p=="get_Parent" then
                return {call=function(_,g) if g=="get_GameObject" then return parent end end}
            end end}
        end
    end
    return o
end
local bd=part(100,"Ch1f8z0BodyUpdater")
local hd=part(101,"Ch1f8z0HeadUpdater")
local rhs=part(102,nil,"Arm_R",bd)
local lhs=part(103,nil,"Arm_L",bd)
local otherBoss=part(104,"Ch4fez0BodyUpdater","ch4fez0")
local stage2=part(105,"Ch1fcz0HeadUpdater","ch1fcz0")
local bopt="Saddler: knife prompt assist"
for _,o in ipairs({bd,hd,rhs,lhs,part(106,nil,"Ch1f8z0_body"),part(107,"NeedleShellCh1f8z0")}) do
    local t=ranged()
    t:sign(0,0,false,true,o);t:reply(1);t.flush()
    expect("boss-specific ordinary window "..o.id,t.calls==1 and t.report.saddlerAttempts==1
        and t.report.saddlerResponses==1 and t.report.projectileAttempts==0 and t.report.saddlerSignals==1)
end
for _,o in ipairs({otherBoss,stage2,enemy,part(109,nil,"ch1f8z099"),part(110,"Ch1f8z0HeadUpdaterBase")}) do
    local t=ranged();t.p.ActionTarget=o;t.p.IsEnable=true;t.p.IsOpenGui=true
    t:sign(0,0,false,true,o);t:update()
    expect("no widened window on unrelated target "..o.id,t.calls==0)
end
local sg=ranged()
local signalOnly=ranged()
for tick=1,12 do
    signalOnly:step(1);signalOnly.p.InputTrigger=false
    signalOnly:update();signalOnly:sign(0,0,false,true,hd)
end
expect("repeated action signal with no window transition sends once",signalOnly.calls==1)
sg:sign(0,0,false,false,bd);sg:update()
expect("boss vicinity alone insufficient",sg.calls==0)
sg.p.ActionTarget=bd;sg.p.IsOpenGui=true;sg:update();sg.flush()
expect("knife UI without JustTiming",sg.calls==1 and sg.report.saddlerPromptAttempts==1)
sg.p.InputTrigger=false
for _=1,8 do sg:step(1);sg:sign(0,0,false,false,bd);sg:update();sg:update("updateParryRequest") end
expect("sustained prompt single attempt",sg.calls==1)
sg.p.IsOpenGui=false;sg:step(1);sg:update();sg.p.IsOpenGui=true;sg:update()
expect("closed then reopened prompt",sg.calls==2)
local dual=ranged()
dual:sign(0,0,false,true,rhs);dual:reply(1);dual.p.InputTrigger=false
dual:step(1);dual:sign(0,0,false,true,lhs);dual:reply(1);dual.flush()
expect("right-left pair on consecutive frames",dual.calls==2 and dual.report.saddlerResponses==2 and dual.report.saddlerRearmed==1)
local unresolved=ranged()
unresolved:sign(0,0,false,true,rhs);unresolved.p.InputTrigger=false
unresolved:step(1);unresolved:sign(0,0,true,true,rhs);unresolved.p.InputTrigger=false
unresolved:step(1);unresolved:sign(0,0,true,true,rhs);unresolved.flush()
expect("unconfirmed early request gets one perfect edge",unresolved.calls==2 and unresolved.report.saddlerJustAttempts==1)
for _,key in ipairs({"confirmed","Accepting","InputTrigger","RequestReserve","RequestAction"}) do
    local t=ranged();t:sign(0,0,false,true,hd);t.p.InputTrigger=false
    if key=="confirmed" then t:reply(1) else t.p[key]=true end
    t:step(1);t:sign(0,0,true,true,hd)
    expect("do not double tap "..key,t.calls==1)
end
for _,ev in ipairs({{11,0},{23,0},{0,1},{7,0}}) do
    local t=ranged();t.p.ActionTarget=hd;t.p.IsOpenGui=true;t:sign(ev[1],ev[2],true,true,hd);t:update();t.flush()
    expect("exclude dodge/invalid "..ev[1],t.calls==0 and t.report.saddlerExcluded==1)
end
local one=ranged();one.p.ActionTarget=bd;one.p.IsOpenGui=true;one:option(bopt,false);one:update()
one:sign(0,0,false,true,bd)
expect("can disable just boss assist",one.calls==0)
one:sign(0,0,true,true,bd);one.flush()
expect("perfect base timing still active",one.calls==1 and one.report.saddlerAttempts==0)
for _,k in ipairs({"InputTrigger","RequestReserve","RequestAction"}) do
    local t=ranged();t.p[k]=true;t:sign(0,0,false,true,rhs);t.p[k]=false;t:step(1);t:sign(0,0,true,true,rhs)
    expect("boss respects manual "..k,t.calls==0)
end
local broken=ranged();broken.d.head.armed=false;broken:sign(0,0,false,true,rhs)
expect("boss requires usable weapon",broken.calls==0)
local pause=ranged();pause:step(1,true);pause:sign(0,0,false,true,bd);pause.p.IsOpenGui=true;pause.p.ActionTarget=bd;pause:update()
expect("F8 blocks boss assist",pause.calls==0)
local fallback=ranged({noTypes=true});fallback:sign(0,0,true,true,bd);fallback.flush()
expect("missing component types leave base script active",fallback.calls==1 and fallback.report.state=="ready")
local indirect=ranged({bossHook=true})
local function hint(t,o,act,cls)
    local head={call=function() return act end,get_type_definition=function()
        return {get_full_name=function() return cls or "chainsaw.Ch1f8z0HeadUpdater" end}
    end}
    local event={id=999,ButtonType=0,OwnerGameObject=o,SignType=0,ActTiming=true}
    t:update("onPlHitActionSign",head,event)
    t:update("onHitActionSign",nil,event)
end
expect("boss observer available",indirect.report.bindings.saddlerObserver and indirect.report.bindings.events==5)
local anonymous=part(123,nil,"Anonymous")
hint(indirect,anonymous,101);indirect.p.InputTrigger=false;indirect:step(1);hint(indirect,anonymous,102)
expect("same owner distinct boss actions",indirect.calls==2)
local extra=ranged({bossHook=true});hint(extra,anonymous,101,"chainsaw.Ch1fcz0HeadUpdater")
expect("second form does not use shared observer",extra.calls==0)
local shared=ranged({bossHook=true,sharedHook=true})
expect("never attach shared enemy method",not shared.hooks.onPlHitActionSign and shared.report.state=="ready")
local both=ranged();both:sign(0,0,false,true,bd);both:reply(1);both:step(1);both.p.InputTrigger=false;both:sign(3,0,false,true,bolt);both:reply(1);both.flush()
expect("separate ranged and boss statistics",both.calls==2 and both.report.saddlerResponses==1 and both.report.projectileResponses==1)
-- v1.3: overlapping candidates do not imply a match.
for _,key in ipairs({"normal","confirmed","Accepting","InputTrigger","RequestReserve","RequestAction","unarmed"}) do
    local t=ranged()
    t:sign(3,0,false,true,axe);t.p.InputTrigger=false
    if key=="confirmed" then t:reply(1)
    elseif key=="unarmed" then t.d.head.armed=false
    elseif key~="normal" then t.p[key]=true end
    for i=1,4 do t:step(1);t:sign(3,0,true,true,axe);t.p.InputTrigger=false end
    t.flush()
    local n=key=="normal" and 1 or 0
    expect("bounded projectile upgrade "..key,t.calls==1+n and t.report.projectileUpgrades==n)
end
do
    local t=ranged();t:sign(3,0,false,true,axe);t.p.InputTrigger=false;t:step(1)
    t.p.IsEnable=true;t.p.ActionTarget=axe;t.p.JustTiming=true;t:update();t:reply(1);t.flush()
    expect("same attack upgrade keeps a single reply candidate",t.calls==2 and t.report.projectileResponses==1)
    local u=ranged();u:sign(3,0,true,true,axe);u.p.InputTrigger=false;u:step(1);u:sign(3,0,true,true,axe)
    expect("perfect projectile never retried",u.calls==1)
end
for _,kind in ipairs({11,23}) do
    for _,target in ipairs({false,bd,axe}) do
        local t=ranged();t:sign(3,0,false,false,axe);t:step(1);t:sign(kind,0,false,false,bd)
        t.p.IsEnable=true;t.p.ActionTarget=target or nil;t:update()
        expect("dodge cue with target "..(target and target.id or "none").." / "..kind,t.calls==(target==axe and 1 or 0))
    end
end
do
    local t=ranged();t.p.IsOpenGui=true;t.p.ActionTarget=bd;t:update()
    t.p.IsOpenGui=false;t:update();t:step(1);t.p.InputTrigger=false;t.p.IsOpenGui=true;t:update();t:update()
    expect("same-frame boss close then reopen",t.calls==2)
    local u=fresh();u.p.ActionTarget=enemy;u:update();u.p.InputTrigger=false;u:step(1)
    u.p.ActionTarget=otherBoss;u:update();u.p.InputTrigger=false;u:step(1);u:update()
    expect("melee switch then same target",u.calls==2)
    local z=ranged();z:sign(0,0,true,true,enemy);z.p.InputTrigger=false;z:sign(0,0,true,true,otherBoss)
    expect("two melee sources same frame",z.calls==1)
end
for _,delay in ipairs({0,8,9,29,30,31}) do
    local t=ranged();t:sign(0,0,false,true,bd);t:step(delay);t:reply(1);t:reply(1);t.flush()
    expect("response age "..delay,t.report.saddlerResponses==(delay<=8 and 1 or 0)
        and t.report.lateResponses==(delay>8 and delay<=30 and 1 or 0))
end
do
    local t=ranged();t:sign(3,0,false,true,axe);t:step(1);t.p.InputTrigger=false;t:sign(0,0,false,true,bd)
    t:reply(1);t:reply(1);t.flush()
    expect("ambiguous boss vs shot",t.report.ambiguousResponses==1 and t.report.confirmed==0
        and t.report.projectileResponses==0 and t.report.saddlerResponses==0)
    local v=ranged();v:option(option,false);v:option(bopt,false)
    local w=ranged({prefs=v.saved})
    expect("settings survive reload",w.report.enabled and not w.report.ranged and not w.report.saddler and w.report.strict)
    local bad=ranged({prefs={strict="no",ranged=1,saddler={}}})
    expect("bad setting types ignored",bad.report.strict and bad.report.ranged and bad.report.saddler)
end
do
    local t=ranged();t:sign(3,0,false,true,axe);t.p.InputTrigger=false;t:step(1)
    t.p.JustTiming=true;t.p.IsEnable=true;t:update()
    expect("no speculative upgrade on missing target",t.calls==1)
    local u=fresh();u:update();u:update(nil,u.other);u.p.InputTrigger=false;u:sign(3,0,true,true,axe)
    expect("per-player limit survives interleaved drivers",u.calls==2)
end
-- Human Krauser. Synthetic game events, not time-based key presses.
do
    local knife=part(171,"Ch1b7z0HeadUpdater")
    local blade=part(172,nil,"knife",part(173,"Ch1b7z0BodyUpdater"))
    local optionK="Krauser: knife combo assist"
    for _,opt in ipairs({{}, {getter=true},{backing=true},{noTypes=true},{noEnum=true},{special=41}}) do
        local t=ranged(opt)
        for n=1,5 do
            t:sign(opt.special or 2,0,false,true,enemy)
            t:reply(1);t.p.InputTrigger=false;t:step(1)
            t:sign(opt.special or 2,0,false,true,enemy)
            t:step(1);t:sign(opt.special or 2,0,false,false,enemy);t:step(1)
        end
        t.flush()
        expect("five distinct regular edges "..t.report.bindings.krauserSpecial,t.calls==5 and t.report.krauserWindows==5
          and t.report.krauserResponses==5 and t.report.krauserAttempts==5 and t.report.krauserSpecialSignals==15)
    end
    for _,obj in ipairs({knife,blade}) do
        local t=ranged()
        t.p.ActionTarget=obj;t.p.IsEnable=true
        for n=1,5 do
            t.p.IsOpenGui=true;t:update();t:update("updateParryRequest")
            t:step(1);t.p.InputTrigger=false;t.p.IsOpenGui=false;t:update();t:step(1)
        end
        expect("five GUI edges with live target "..obj.id,t.calls==5)
        local u=ranged();u:sign(0,0,false,true,obj);u.flush()
        expect("generic sign on verified component "..obj.id,u.calls==1 and u.report.krauserAttempts==1)
    end
    local t=ranged()
    t.p.IsEnable=true;t.p.ActionTarget=knife
    for i=1,5 do
        t.p.JustTiming=true;t:update();t.p.InputTrigger=false;t:step(1)
        t.p.JustTiming=false;t:update();t:step(1)
    end
    expect("five player-only perfect edges on held enabled flag",t.calls==5)
    for _,k in ipairs({"InputTrigger","RequestReserve","RequestAction"}) do
        local a=ranged();a.p[k]=true;a:sign(2,0,false,true,knife);a.p[k]=false;a:step(1);a:sign(2,0,true,true,knife)
        a.flush();expect("manual "..k.." wins",a.calls==0 and a.report.krauserExistingInput==1)
    end
    local a=ranged();a.d.head.armed=false;a:sign(2,0,false,true,knife);a.flush()
    expect("no knife",a.calls==0 and a.report.krauserNoKnife==1)
    local b=ranged();b:step(1,true);b:sign(2,0,true,true,knife);expect("F8 blocks knife assist",b.calls==0)
    local c=ranged();c:option(optionK,false);c:sign(1,0,false,true,knife);c:sign(2,0,false,true,knife)
    expect("strict fallback and persist",c.calls==0 and not ranged({prefs=c.saved}).report.krauser)
    c:sign(1,0,true,true,knife);c.flush();expect("disabled keeps base perfect",c.calls==1 and c.report.krauserAttempts==0)
    for _,pair in ipairs({{2,1},{11,0},{23,0},{7,0}}) do
        local m=ranged();m.p.IsOpenGui=true;m.p.ActionTarget=knife;m.p.IsEnable=true;m.p.JustTiming=true
        m:sign(pair[1],pair[2],true,true,knife);m:update()
        expect("exclude evade or invalid "..pair[1],m.calls==0)
    end
    local x=ranged();x:sign(2,0,false,false,enemy);x:update();expect("cue alone is insufficient",x.calls==0)
    local y=ranged();y.p.IsEnable=true;y.p.ActionTarget=enemy;y:sign(2,0,false,false,enemy);y:update()
    expect("named cue plus enabled player window",y.calls==1)
    local z=ranged();z.p.ActionTarget=part(175,"Ch1b7z1HeadUpdater");z.p.IsOpenGui=true;z:update()
    expect("other form not classified by name",z.calls==0)
    for _,reply in ipairs({false,true}) do
        local m=ranged();m:sign(2,0,false,true,knife);if reply then m:reply(1) end
        for n=1,8 do m:step(1);m.p.InputTrigger=false;m:sign(2,0,true,true,knife) end
        expect("bounded upgrade confirmed="..tostring(reply),m.calls==(reply and 1 or 2))
    end
    local q=ranged()
    q:sign(2,0,true,true,enemy);q.p.IsEnable=true;q.p.JustTiming=true;q.p.ActionTarget=enemy
    for i=1,12 do q.p.InputTrigger=false;q:update();q:update("updateParryRequest");q:step(1) end
    expect("held player window stays deduplicated beyond cue lifetime",q.calls==1)
    q.p.IsEnable=false;q:update();q.p.JustTiming=false;q:step(1);q.p.IsEnable=true;q:update()
    expect("closed player window releases generic target",q.calls==1)
    local g=ranged()
    g.p.ActionTarget=knife;g.p.IsEnable=true
    for i=1,5 do
        g:sign(1,0,false,true,knife);g:update();g:reply(1);g.p.InputTrigger=false;g:step(1)
        g.p.JustTiming=true;g:sign(1,0,true,true,knife);g:update();g:step(1)
        g.p.JustTiming=false;g:sign(1,0,false,false,knife);g:update();g:step(1)
    end
    expect("mixed sign and player windows stay at five after replies",g.calls==5)
    local h=ranged({knifeHook=true})
    local actor={get_type_definition=function() return {get_full_name=function() return "chainsaw.Ch1b7z0HeadUpdater" end} end}
    function actor:call(n) if n=="get_CurrentAction" then return self.act end return true end
    for n=1,5 do
        actor.act=100+n
        local ev={id=n,OwnerGameObject=enemy,SignType=0,ButtonType=0,ActTiming=true}
        h:update("onPlHitActionSign",actor,ev);h:update("onHitActionSign",nil,ev)
        h.p.InputTrigger=false;h:step(1)
    end
    h.flush();expect("five verified action transitions",h.calls==5 and h.report.krauserRushSignals==5)
    local j=ranged({knifeHook=true,sharedHook=true});expect("never hook shared parent",not j.hooks.onPlHitActionSign)
end
print("PASS "..passed)
