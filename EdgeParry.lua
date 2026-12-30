-- Edge Parry 1.3.1 | Resident Evil 4 (2023), REFramework Lua
-- Single-player only. Never synthesize OS input, change save data, or bypass damage checks.
if reframework:get_game_name() ~= "re4" then return end

local TITLE, OUT = "Edge Parry", "EdgeParry_status.json"
local status, detail, active = "unsupported", "Checking RE4 bindings", false
local frame, pressed, flash, dirty, flushed = 0, false, 0, true, -1000
local strict, requests, positives, signs, windows = true, 0, 0, 0, 0
local lastSeen, owner, issued, lastRequest = -100, nil, false, -100
local ranged, shotSignals, shotRequests, shotReplies = true, 0, 0, 0
local shotJust, shotAct, shotReady, shotTarget, lastWasShot = 0,0,0,0,false
local pending, latestMelee, shots, types = nil, nil, {}, {}
local lastDriver, lastSource = nil, nil
local busy, note = false, "Waiting for a parry window"
local bind = {}
-- Data specific to the main campaign's mutated Saddler. Never retain game
-- objects, only scalar identities and short-lived, player-local timing data.
local boss={on=true, signals=0, tries=0, replies=0, prompts=0, just=0,
            rearmed=0, skipped=0, cache={}, last="None"}
local waiting, ambiguous, late, upgrades = {},0,0,0
local meleeSource, dodge
local sentThisFrame={}
local knife={on=true,signals=0,tries=0,replies=0,just=0,regular=0,windows=0,
             special=0,blocked=0,manual=0,noKnife=0,rush=0,cache={},last="None"}
local config="EdgeParry_settings.json"
local loaded,prefs=pcall(json.load_file,config)
if loaded and type(prefs)=="table" then
    if type(prefs.krauser)=="boolean" then knife.on=prefs.krauser end
    if type(prefs.strict)=="boolean" then strict=prefs.strict end
    if type(prefs.ranged)=="boolean" then ranged=prefs.ranged end
    if type(prefs.saddler)=="boolean" then boss.on=prefs.saddler end
end
prefs=nil
local function saveSettings()
    local ok,v=pcall(json.dump_file,config,{strict=strict,ranged=ranged,saddler=boss.on,krauser=knife.on})
    if not ok or v==false then log.warn("[EdgeParry] Cannot save settings") end
end
local function reset_boss()
    boss.gate,boss.cue,boss.block,boss.tag=nil,nil,nil,nil
    boss.cache={}
end

local function reset_gate()
    lastSeen, owner, issued, lastRequest = -100, nil, false, -100
    pending, latestMelee, shots, types = nil, nil, {}, {}
    lastDriver, lastSource, lastWasShot = nil, nil, false
    waiting,meleeSource,dodge={},nil,nil
    knife.window,knife.cue,knife.tag,knife.stop,knife.cache=nil,nil,nil,nil,{}
    reset_boss()
end
local function report()
    local data = {
        state=status, detail=detail, attempts=requests, perfect=-1, confirmed=positives,
        version="1.3.1", enabled=active, strict=strict, windows=windows, signs=signs,
        saddler=boss.on, saddlerSignals=boss.signals, saddlerAttempts=boss.tries,
        saddlerResponses=boss.replies, saddlerPromptAttempts=boss.prompts,
        saddlerJustAttempts=boss.just, saddlerRearmed=boss.rearmed,
        saddlerExcluded=boss.skipped, saddlerLast=boss.last,
        ranged=ranged, projectileSignals=shotSignals, projectileAttempts=shotRequests,
        projectileResponses=shotReplies, projectileJustSignals=shotJust,
        projectileActSignals=shotAct, projectileWindowAttempts=shotReady,
        projectileTargetAttempts=shotTarget, projectileUpgrades=upgrades,
        ambiguousResponses=ambiguous, lateResponses=late,
        krauser=knife.on, krauserSignals=knife.signals, krauserSpecialSignals=knife.special,
        krauserAttempts=knife.tries, krauserResponses=knife.replies, krauserWindows=knife.windows,
        krauserJustAttempts=knife.just, krauserRegularAttempts=knife.regular, krauserLast=knife.last,
        krauserBlocked=knife.blocked, krauserExistingInput=knife.manual, krauserNoKnife=knife.noKnife,
        krauserRushSignals=knife.rush,
        last=note, bindings=bind
    }
    local ok, v = pcall(json.dump_file, OUT, data)
    if not ok or v == false then
        log.warn("[EdgeParry] Could not write session report")
    end
    dirty, flushed = false, frame
end

-- Only store identities for a few frames, never live engine object references.
local function id(o)
    if o then return sdk.to_int64(sdk.to_ptr(o)) end
end
local function enum(t,name,fallback)
    local ok,value=pcall(function()
        local f=t:get_field(name)
        if f and f:is_static() then return f:get_data(nil) end
    end)
    -- Neither ThrowingParry nor Throw is the zero (Normal) member.
    return ok and type(value)=="number" and value>0 and value or fallback
end
local function fail(message)
    status, active, detail, dirty = "error", false, tostring(message):sub(1,400), true
    flash = frame + 200
    log.error("[EdgeParry] " .. detail)
end
local function toggle(value)
    active = status == "ready" and value
    reset_gate()
    flash, dirty, flushed = frame+100, true, -1000
    note = active and "Waiting for a parry window" or "Paused"
end

-- Resolve public fields and C# auto-properties on this particular TDB.  Read
-- through REFramework descriptors only. Keep no game objects between callbacks.
local function lookup(t, member, method)
    for level=1,8 do
        if not t then break end
        local item
        if method then item = t:get_method(member) else item = t:get_field(member) end
        if item then return item end
        t = t:get_parent_type()
    end
end
local function need_method(t,name,nargs,ret)
    local m = lookup(t,name,true)
    assert(m and not m:is_static() and m:get_num_params()==nargs, name.." signature mismatch")
    if ret then assert(m:get_return_type():get_full_name()==ret, name.." return type mismatch") end
    return m
end
local function prop(t,name,tag,expected,optional)
    local f = lookup(t,name,false) or lookup(t,"<"..name..">k__BackingField",false)
    if f and not f:is_static() then
        local ty=f:get_type()
        if optional and expected and ty:get_full_name()~=expected then return nil end
        if expected then assert(ty:get_full_name()==expected,name.." field type mismatch") end
        bind[tag]=f:get_name()
        return function(o) return f:get_data(o) end,ty,f:get_name()
    end
    local m = lookup(t,"get_"..name,true)
    if m and not m:is_static() and m:get_num_params()==0 then
        local ty=m:get_return_type()
        if optional and expected and ty:get_full_name()~=expected then return nil end
        if expected then assert(ty:get_full_name()==expected,name.." property type mismatch") end
        bind[tag]="get_"..name
        return function(o) return m:call(o) end,ty
    end
    if not optional then error("No "..t:get_full_name().."."..name) end
end

local function setup()
    local driver = assert(sdk.find_type_definition("chainsaw.PlayerHeadActionSign"),"No PlayerHeadActionSign")
    local info,pt = prop(driver,"ParryInfo","info")
    assert(pt:get_full_name():find("PlayerHeadActionSign",1,true) and not pt:is_value_type(),"Unexpected ParryInfo")
    local bool = "System.Boolean"
    local just = prop(pt,"JustTiming","just",bool)
    local enabled = prop(pt,"IsEnable","enabled",bool)
    local enabling = prop(pt,"RequestEnable","enabling",bool,true)
    local triggered,_,inputField = prop(pt,"InputTrigger","input",bool)
    local queued = prop(pt,"RequestReserve","queued",bool,true)
    local action = prop(pt,"RequestAction","action",bool,true)
    local reserve = need_method(driver,"requestReserveParry",0,"System.Void")
    local update = need_method(driver,"updateParry",0,"System.Void")
    local consume = need_method(driver,"updateParryRequest",0,"System.Void")
    local incoming = need_method(driver,"onHitActionSign",1,"System.Void")
    local hit = need_method(driver,"onHitParry",1,bool)
    local head = need_method(driver,"get_Head",0,"chainsaw.PlayerHeadUpdater")
    local armed = need_method(head:get_return_type(),"hasParryWeapon",0,bool)
    local signalType = incoming:get_param_types()[1]
    assert(signalType:get_full_name()=="chainsaw.ActionSignHitInfo","Unrecognized action sign")
    local readSignal = not signalType:is_value_type()
    local isJust = prop(signalType,"JustTiming","timing",bool)
    local signType,signEnum = prop(signalType,"SignType","sign")
    local buttonType = prop(signalType,"ButtonType","button")
    local isAction = prop(signalType,"ActTiming","act",bool,true)
    local source = prop(signalType,"OwnerGameObject","source","via.GameObject",true)
    local target = prop(pt,"ActionTarget","target","via.GameObject",true)
    local knifePrompt = prop(pt,"IsOpenGui","parryGui",bool,true)
    local accepting = prop(pt,"Accepting","accepting",bool,true)
    local currentKind,parryEnum = prop(pt,"CurrentParryType","kind",nil,true)
    local throwSign = enum(signEnum,"ThrowingParry",3)
    local normalKnife=enum(signEnum,"Ch1b7z0NormalParry",1)
    local specialKnife=enum(signEnum,"Ch1b7z0SpecialParry",2)
    bind.krauserNormal,bind.krauserSpecial=normalKnife,specialKnife
    local throwKind = parryEnum and enum(parryEnum,"Throw",nil)
    bind.throwSign,bind.throwKind=throwSign,throwKind
    -- Some projectiles can arrive with a normal action sign. Only identify
    -- those by the component on the actual source/target of a parryable hit.
    local shellTypes = {}
    if sdk.typeof then
        for _,suffix in ipairs({"ThrowingExtra","Throwing","CrossbowExplosiveBolt"}) do
            local ok,t=pcall(sdk.typeof,"chainsaw.EmShellCh1c0z0"..suffix)
            if ok and t then shellTypes[#shellTypes+1]=t end
        end
    end
    bind.shellTypes=#shellTypes
    local function isShell(o,k)
        if not k or #shellTypes==0 then return false end
        local prior=types[k]
        if prior and frame-prior.at<=10 then return prior.yes end
        local found=false
        for _,t in ipairs(shellTypes) do
            local ok,c=pcall(function() return o:call("getComponent(System.Type)",t) end)
            if ok and c then found=true; break end
        end
        types[k]={at=frame,yes=found}
        return found
    end
    local bossTypes={}
    if sdk.typeof then
        for _,name in ipairs({"Ch1f8z0BodyUpdater","Ch1f8z0HeadUpdater","NeedleShellCh1f8z0"}) do
            local ok,t=pcall(sdk.typeof,"chainsaw."..name)
            if ok and t then bossTypes[#bossTypes+1]=t end
        end
    end
    bind.saddlerTypes=#bossTypes
    local function safeCall(obj,method,...)
        if not obj then return end
        local ok,result=pcall(function(o,m,...) return o:call(m,...) end,obj,method,...)
        if ok then return result end
    end
    -- Some attacks report a child hitbox rather than the main body. Resolve
    -- only this hit's source or current parry target, never the whole scene.
    local function isBoss(obj,k)
        if not boss.on or not obj or not k then return false end
        local t=boss.tag
        if t and t.source==k and frame-t.at<=1 then return true end
        local c=boss.cache[k]
        if c and frame-c.at<=8 then return c.yes end
        local yes=false
        for depth=0,3 do
            if not obj then break end
            for _,ty in ipairs(bossTypes) do
                if safeCall(obj,"getComponent(System.Type)",ty) then yes=true; break end
            end
            if yes then break end
            local name=safeCall(obj,"get_Name")
            if type(name)=="string" and name:lower():match("^ch1f8z0%f[^%w]") then yes=true;break end
            local tr=safeCall(obj,"get_Transform")
            local parent=safeCall(tr,"get_Parent")
            obj=safeCall(parent,"get_GameObject")
        end
        boss.cache[k]={at=frame,yes=yes}
        return yes
    end
    -- Fallback for Normal signs and a target-only knife prompt. No scene scans.
    local knifeTypes={}
    for _,name in ipairs({"Ch1b7z0HeadUpdater","Ch1b7z0BodyUpdater"}) do
        local ok,t=pcall(sdk.typeof,"chainsaw."..name)
        if ok and t then knifeTypes[#knifeTypes+1]=t end
    end
    local function knifeTarget(obj,k)
        if not knife.on or not k or not obj then return false end
        local c=knife.cache[k]
        if c and frame-c.at<=6 then return c.yes end
        local yes=false
        for depth=0,2 do
            if not obj then break end
            for _,ty in ipairs(knifeTypes) do
                if safeCall(obj,"getComponent(System.Type)",ty) then yes=true;break end
            end
            if yes then break end
            obj=safeCall(safeCall(safeCall(obj,"get_Transform"),"get_Parent"),"get_GameObject")
        end
        knife.cache[k]={at=frame,yes=yes}
        return yes
    end
    local inputSetter = not inputField and lookup(pt,"set_InputTrigger",true)
    local function issue(d,p,shot,reason,attackGate,perfect,sourceKey)
        local who = id(d)
        local gate
        if attackGate then
            gate=attackGate
            if gate.done or sentThisFrame[who] then return end
        elseif shot then
            gate=shots[shot]
            if not gate or gate.who~=who or frame-gate.seen>2 then
                gate={who=who,done=false}
                shots[shot]=gate
                windows,dirty=windows+1,true
            end
            gate.seen=frame
            if sentThisFrame[who] then return end
            if gate.done then
                -- Only a named, unacknowledged regular attempt can be upgraded.
                if not perfect or (reason=="window" and sourceKey~=shot) or shot=="unnamed" or not gate.sent or frame<=gate.sent
                  or gate.perfect or gate.confirmed or gate.uncertain or gate.used then return end
                gate.used=true
                if triggered(p) or (queued and queued(p)) or (action and action(p))
                  or (accepting and accepting(p)) then return end
            end
        else
            if frame-lastSeen>1 or who~=owner or
              (sourceKey and meleeSource and sourceKey~=meleeSource and frame>lastSeen) then
                meleeSource=sourceKey
                issued,owner,windows,dirty=false,who,windows+1,true
            end
            meleeSource=meleeSource or sourceKey
            lastSeen=frame
            if issued or sentThisFrame[who] then return end
        end
        -- Yield to an existing manual input. No repeated requests for a sustained sign.
        if triggered(p) or (queued and queued(p)) or (action and action(p)) then
            if gate then gate.done=true else issued=true end
            if gate and gate.knife then knife.manual=knife.manual+1;knife.last="Existing input" end
            note,dirty = "Existing parry input", true
            return
        end
        local h = head:call(d)
        if not h or not armed:call(h) then
            if gate and gate.knife and not gate.noKnife then
                gate.noKnife=true
                knife.noKnife,knife.last,dirty=knife.noKnife+1,"No usable knife",true
            end
            note = "No usable parry weapon"
            return
        end
        if gate then gate.done=true else issued=true end
        sentThisFrame[who]=true
        reserve:call(d)
        -- A reservation and a rising input edge are separate values on TDB 71.
        -- Use the transient, parry-only input flag. Its lifetime is owned by the game.
        if not triggered(p) then
            if inputField then p:set_field(inputField,true)
            elseif inputSetter then inputSetter:call(p,true) end
        end
        lastDriver,lastSource,lastWasShot=who,shot,shot~=nil
        -- Keep only scalar identities and Lua gates. A retry belongs to the same attack.
        local entry=gate or {}
        entry.sent,entry.category=frame,entry.knife and "krauser" or attackGate and "boss" or shot and "shot" or "melee"
        waiting[entry]=true
        lastRequest,requests,dirty,note=frame,requests+1,true,"Parry requested"
        if entry.knife then
            knife.tries=knife.tries+1
            entry.mode=reason
            if reason=="perfect" then knife.just=knife.just+1 else knife.regular=knife.regular+1 end
            knife.last,note=reason,"Krauser / "..reason
        elseif attackGate then
            gate.sent,gate.mode=frame,reason
            boss.tries,boss.last=boss.tries+1,reason
            if reason=="perfect" then boss.just=boss.just+1 else boss.prompts=boss.prompts+1 end
            note="Saddler / "..reason
        elseif shot then
            gate.perfect=perfect
            if gate.used then upgrades=upgrades+1 end
            shotRequests=shotRequests+1
            if reason=="window" then shotReady=shotReady+1 end
            if reason=="target" then shotTarget=shotTarget+1 end
            note="Projectile request / "..reason
        end
    end
    local function prompt(p)
        if not knifePrompt then return false end
        local ok,open=pcall(knifePrompt,p)
        return ok and open==true
    end
    -- Keep player updates and incoming signs on the same gate. A sustained
    -- signal, repeated hooks or an unchanged prompt do not imply five strikes.
    local function knifeWindow(d,p,who,kind,perfect,ordinary,tag)
        local g=knife.window
        local sign=kind~=nil
        local gui=prompt(p)
        local opened=perfect or ordinary or gui
        local rush=tag and tag.rush
        local act=tag and tag.action
        local fresh=not g or g.who~=who or frame-g.seen>1
        if not fresh and g.done and frame>g.start then
            if sign then
                fresh=(kind~=0 and g.kind and g.kind~=kind)
                    or (ordinary and g.act==false) or (perfect and g.just==false and g.wasPerfect)
                    or (rush and g.rush==false and opened)
                    or (act and g.action and act~=g.action and opened)
            end
            if gui and g.gui==false and g.hadGui then fresh=true end
            if g.closed and opened then fresh=true end
        end
        if not sign and g and g.done and frame>g.start and perfect and g.playerJust==false and g.hadPlayerJust then
            fresh=true
        end
        if fresh then
            g={who=who,knife=true,start=frame}
            -- A generic player update can precede identification by the incoming
            -- knife sign. Adopt an already consumed melee edge on this frame.
            if who==owner and issued and lastSeen==frame then
                g.done=true
                issued=false
                lastSeen=-100
            end
            knife.window=g
        end
        g.seen=frame
        if sign then
            if kind~=0 then g.kind=kind end
            g.act,g.just=ordinary==true,perfect==true
            if tag then g.action,g.rush=act,rush end
        else
            g.playerJust=perfect==true
            g.hadPlayerJust=g.hadPlayerJust or perfect
        end
        g.gui=gui
        g.hadGui=g.hadGui or gui
        if not opened then return end
        if not g.open then
            g.open,g.start=true,frame
            knife.windows,windows,dirty=knife.windows+1,windows+1,true
        end
        if perfect then
            g.wasPerfect=true
            if g.done and g.sent and g.mode~="perfect" and not g.confirmed and not g.uncertain
              and frame>g.sent and not (accepting and accepting(p)) then g.done=false end
        end
        issue(d,p,nil,perfect and "perfect" or ordinary and "action" or "knife prompt",g)
    end
    local function bossWindow(d,p,key,perfect,reason,sign)
        local who=id(d)
        local g=boss.gate
        local tag=boss.tag
        local actionId=tag and tag.source==key and frame-tag.at<=1 and tag.action or nil
        -- The boss can alternate left and right attacks on the same driver.
        -- New source, action, or a newly opened window after a close rearms it.
        local fresh=not g or g.who~=who or frame-g.seen>1 or
            (sign and key and g.source and g.source~=key and frame>g.start) or
            (actionId and g.action and actionId~=g.action and frame>g.start) or
            g.closed
        if fresh then
            if g and g.who==who and frame-g.seen<=2 then boss.rearmed=boss.rearmed+1 end
            g={who=who,source=key,action=actionId,done=false,start=frame}
            boss.gate=g
            windows,dirty=windows+1,true
        end
        g.seen=frame
        if not sign or enabled(p) or (enabling and enabling(p)) or prompt(p) then
            g.opened=true
        end
        if key and not g.source then g.source=key end
        if actionId then g.action=actionId end
        if perfect and g.done and g.sent and g.mode~="perfect" and not g.confirmed and not g.uncertain
          and frame>g.sent and not triggered(p) and not (queued and queued(p))
          and not (action and action(p)) and not (accepting and accepting(p)) then
            -- A regular attempt may have expired before the real perfect edge.
            -- Permit just one upgrade, never a stream of repeated inputs.
            g.done=false
        end
        issue(d,p,nil,perfect and "perfect" or reason,g)
    end
    local function blocked(who)
        local b=boss.block
        return b and who==b.who and frame-b.at<=1
    end
    local function signal(args)
        if not readSignal then return end
        local s = sdk.to_managed_object(args[3])
        if not s then return end
        local kind = signType(s)
        local obj=source and source(s)
        local k=id(obj)
        local d=sdk.to_managed_object(args[2])
        if not d then return end
        local who=id(d)
        local specific=kind==normalKnife or kind==specialKnife
        local tag=knife.on and knife.tag
        if tag and (tag.at~=frame or not tag.info or tag.info~=id(s)) then tag=nil end
        -- Normal, both Krauser signs, projectiles, special knife and Garrador.
        if buttonType(s)~=0 or not (kind and (specific or kind==throwSign or (kind>=0 and kind<5) or kind==13)) then
            if knife.on and (specific or tag or knifeTarget(obj,k) or
                (knife.cue and knife.cue.who==who and frame-knife.cue.at<=1)) then
                knife.stop,knife.cue={who=who,at=frame},nil
                knife.blocked,dirty=knife.blocked+1,true
            end
            -- Sidestep and backflip are not requests to raise the knife.
            if kind==11 or kind==23 then dodge={who=who,at=frame} end
            if boss.on and (kind==11 or kind==23 or isBoss(obj,k)) then
                boss.cue,boss.block=nil,{who=who,at=frame}
                boss.skipped,dirty=boss.skipped+1,true
            end
            return
        end
        signs=signs+1
        local p=d and info(d)
        if not p then return end
        local perfect=isJust(s)
        local ordinary=isAction and isAction(s)
        if knife.on and kind~=throwSign and (specific or (kind==0 and (tag or knifeTarget(obj,k)))) then
            latestMelee={at=frame,who=who,source=k,knife=true}
            knife.signals,dirty=knife.signals+1,true
            if kind==specialKnife then knife.special=knife.special+1 end
            if tag and tag.rush then knife.rush=knife.rush+1 end
            knife.cue,knife.stop=latestMelee,nil
            knifeWindow(d,p,who,kind,perfect,ordinary,tag)
            return
        end
        knife.cue=nil
        if kind==throwSign or isShell(obj,k) then
            shotSignals,dirty=shotSignals+1,true
            if perfect then shotJust=shotJust+1 end
            if ordinary then shotAct=shotAct+1 end
            -- A cue is not necessarily an open parry window. Keep it only
            -- until the next player update; never queue a delayed key press.
            local key=k or "unnamed"
            pending={at=frame,who=who,key=key,source=k}
            if perfect or (ordinary and (ranged or not strict)) then
                issue(d,p,key,perfect and "just" or "action",nil,perfect)
            end
        else
            latestMelee={at=frame,who=who,source=k}
            local tag=boss.tag
            if boss.on and (isBoss(obj,k) or (tag and tag.info==id(s) and tag.info and tag.at==frame)) then
                boss.signals,dirty=boss.signals+1,true
                boss.cue,boss.block={who=who,at=frame,source=k},nil
                latestMelee.boss=true
                if perfect or ordinary or prompt(p) then
                    bossWindow(d,p,k,perfect,ordinary and "action" or "knife prompt",true)
                end
                return
            end
            if k then boss.cue=nil end
            if perfect or (not strict and ordinary) then issue(d,p,nil,nil,nil,nil,k) end
        end
    end
    local function check(args)
        local d=sdk.to_managed_object(args[2])
        local p=d and info(d)
        if not p then return end
        local available=enabled(p) or (enabling and enabling(p))
        local who=id(d)
        if not available and not ((boss.on or knife.on) and prompt(p)) then
            local g=knife.window
            if g and g.who==who and g.playerOpen then g.closed=true end
            if boss.gate and boss.gate.opened and boss.gate.who==id(d) then boss.gate.closed=true end
            return
        end
        local perfect=just(p)
        local recent=pending and pending.who==who and frame-pending.at<=1
        local melee=latestMelee and latestMelee.who==who and frame-latestMelee.at<=1
        local obj=target and target(p)
        local k=id(obj)
        if not k and dodge and dodge.who==who and frame-dodge.at<=1 then return end
        if knife.on then
            local cue=knife.cue
            local g=knife.window
            local continuing=g and g.who==who and g.playerOpen and not g.closed and frame-g.seen<=1
            local linked=cue and cue.who==who and (frame-cue.at<=1 or continuing)
                and (not k or not cue.source or cue.source==k)
            local live=linked or (not recent and knifeTarget(obj,k))
            if knife.stop and knife.stop.who==who and frame-knife.stop.at<=1 and (live or not k) then return end
            if live then
                knifeWindow(d,p,who,nil,perfect,linked and available,nil)
                knife.window.playerOpen=true
                return
            end
        end
        local tagged=boss.on and boss.cue and boss.cue.who==who and frame-boss.cue.at<=1
        local fromBoss=boss.on and (isBoss(obj,k) or (tagged and (not k or k==boss.cue.source)))
        if fromBoss and not (recent and (not k or k==pending.source) and not melee) then
            if not blocked(who) and not (melee and not latestMelee.boss and latestMelee.source and not tagged) then
                local gui=prompt(p)
                if perfect or gui or (available and (tagged or not knifePrompt)) then
                    bossWindow(d,p,(tagged and boss.cue.source) or k,perfect,gui and "knife prompt" or "window",false)
                end
            end
            return
        end
        if not available then return end
        local matches = recent and (not k or not pending.source or k==pending.source)
        if matches and (not melee or (k and k==pending.source and k~=latestMelee.source)) then
            if perfect or ranged or not strict then issue(d,p,pending.key,"window",nil,perfect,k) end
            return
        end
        -- Require a live target and an enabled window. A stale Throw enum by
        -- itself must not relax the next melee attack.
        if k and (not melee or (latestMelee.source and k~=latestMelee.source)) then
            local shell=isShell(obj,k)
            local marked=not melee and throwKind and currentKind and currentKind(p)==throwKind
            if shell or marked then
                if perfect or ranged or not strict then issue(d,p,k,"target",nil,perfect) end
                return
            end
        end
        -- Avoid counting the same projectile again as a melee attack if its
        -- target disappears before the second update in this frame.
        if not melee and lastWasShot and lastDriver==who and frame-lastRequest<=2
           and (not k or k==lastSource or lastSource=="unnamed") then return end
        if boss.on and boss.gate and boss.gate.who==who and frame-boss.gate.seen<=1 and not k
           and (not melee or latestMelee.boss) then return end
        if perfect or not strict then issue(d,p,nil,nil,nil,nil,k or (melee and latestMelee.source or nil)) end
    end
    local function guarded(fn)
        return function(args)
            if active and not busy then
                busy=true
                local ok,err=pcall(fn,args)
                busy=false
                if not ok then fail(err) end
            end
        end
    end
    local function original(ret) return ret end
    -- Optional source confirmation when the owner is an anonymous hitbox.
    -- Never hook the inherited generic EnemyHeadUpdater implementation.
    local okTag,installed=pcall(function()
        local name="chainsaw.Ch1f8z0HeadUpdaterBase"
        local t=sdk.find_type_definition(name)
        local m=t and t:get_method("onPlHitActionSign")
        if not m or m:is_static() or m:get_declaring_type():get_full_name()~=name
           or m:get_num_params()~=1 or m:get_param_types()[1]:get_full_name()~="chainsaw.ActionSignHitInfo"
           or m:get_return_type():get_full_name()~="System.Void" or not readSignal then return false end
        local function record(args)
            local enemy=sdk.to_managed_object(args[2])
            -- The late scripted form shares this base class. Match the combat
            -- form on the live object, not just the declaring class.
            if not enemy or enemy:get_type_definition():get_full_name()~="chainsaw.Ch1f8z0HeadUpdater" then return end
            local s=sdk.to_managed_object(args[3])
            if not s or buttonType(s)~=0 then return end
            local obj=source and source(s)
            local act=safeCall(enemy,"get_CurrentAction")
            boss.tag={source=id(obj),info=id(s),at=frame,action=type(act)=="number" and act~=0 and act or nil}
        end
        sdk.hook(m,function(args) if active and boss.on and not busy then pcall(record,args) end end,original)
        return true
    end)
    bind.saddlerObserver=okTag and installed==true
    -- Optional, read-only observer for anonymous hitboxes. Never hook a base
    -- implementation shared by the rest of the enemy roster.
    local okKnife,attached=pcall(function()
        local name="chainsaw.Ch1b7z0HeadUpdater"
        local t=sdk.find_type_definition(name)
        local m=t and t:get_method("onPlHitActionSign")
        if not m or not readSignal or m:is_static() or m:get_declaring_type():get_full_name()~=name
          or m:get_num_params()~=1 or m:get_param_types()[1]:get_full_name()~="chainsaw.ActionSignHitInfo"
          or m:get_return_type():get_full_name()~="System.Void" then return false end
        local function capture(args)
            local enemy=sdk.to_managed_object(args[2])
            local s=sdk.to_managed_object(args[3])
            if not enemy or not s or enemy:get_type_definition():get_full_name()~=name then return end
            local act=safeCall(enemy,"get_CurrentAction")
            knife.tag={at=frame,info=id(s),action=type(act)=="number" and act~=0 and act or nil,
                rush=safeCall(enemy,"get__EnableRushParry")}
        end
        sdk.hook(m,function(args) if active and knife.on and not busy then pcall(capture,args) end end,original)
        return true
    end)
    bind.krauserObserver=okKnife and attached==true
    -- Keep the original methods, damage, animation and durability rules intact.
    if readSignal then sdk.hook(incoming,guarded(signal),original) end
    sdk.hook(update,guarded(check),original)
    sdk.hook(consume,guarded(check),original)
    sdk.hook(hit,function() end,function(ret)
        if active and next(waiting) then
            local ok,v=pcall(sdk.to_int64,ret)
            if ok and v and (v & 1)==1 then
                local count,candidate=0,nil
                for e in pairs(waiting) do
                    if frame-e.sent<=30 then count,candidate=count+1,e end
                end
                -- The callback has no verified attack ID. Never guess the newest source.
                if count>1 then
                    ambiguous=ambiguous+1
                    for e in pairs(waiting) do e.uncertain=true end
                elseif candidate and frame-candidate.sent<=8 then
                    candidate.confirmed=true
                    positives=positives+1
                    if candidate.category=="krauser" then knife.replies=knife.replies+1
                    elseif candidate.category=="boss" then boss.replies=boss.replies+1
                    elseif candidate.category=="shot" then shotReplies=shotReplies+1 end
                elseif candidate then
                    late=late+1
                    candidate.uncertain=true
                end
                waiting={}
                dirty=true
            end
        end
        return ret
    end)
    bind.events=(readSignal and 4 or 3)+(bind.saddlerObserver and 1 or 0)+(bind.krauserObserver and 1 or 0)
    status,active,detail="ready",true,"RE4 / Edge 1.3.1 / TDB "..sdk.get_tdb_version().." / "..bind.events.." callbacks"
    log.info("[EdgeParry] "..detail)
end

local ok,err=pcall(setup)
if not ok then
    active,detail=false,tostring(err):sub(1,400)
    log.error("[EdgeParry] "..detail)
end
report()
re.on_frame(function()
    frame=frame+1
    if next(sentThisFrame) then sentThisFrame={} end
    if frame%30==0 then
        for e in pairs(waiting) do if frame-e.sent>30 then waiting[e]=nil end end
        for k,c in pairs(types) do if frame-c.at>10 then types[k]=nil end end
        for k,g in pairs(shots) do if frame-g.seen>2 then shots[k]=nil end end
        for k,c in pairs(knife.cache) do if frame-c.at>6 then knife.cache[k]=nil end end
        for k,c in pairs(boss.cache) do if frame-c.at>8 then boss.cache[k]=nil end end
    end
    local down=reframework:is_key_down(0x77)
    if down and not pressed then toggle(not active) end
    pressed=down
    if dirty and frame-flushed>=45 then report() end
    if frame<flash then
        local msg=status~="ready" and "CHECK SCRIPT" or (active and "ON" or "OFF")
        draw.text("Edge Parry    "..msg,34,54,0xFFFFFFFF)
    end
end)
re.on_draw_ui(function()
    if not imgui.tree_node(TITLE) then return end
    if status=="ready" then
        local changed,value=imgui.checkbox("Auto parry   [F8]",active)
        if changed then toggle(value) end
        changed,value=imgui.checkbox("Perfect timing only",strict)
        if changed then strict=value; reset_gate(); saveSettings(); dirty=true end
        changed,value=imgui.checkbox("Projectiles: allow regular timing",ranged)
        if changed then ranged=value; reset_gate(); saveSettings(); dirty=true end
        changed,value=imgui.checkbox("Saddler: knife prompt assist",boss.on)
        if changed then boss.on=value; reset_gate(); saveSettings(); dirty=true end
        changed,value=imgui.checkbox("Krauser: knife combo assist",knife.on)
        if changed then knife.on=value; reset_gate(); saveSettings(); dirty=true end
        imgui.text("Krauser  "..knife.tries.."    Responses  "..knife.replies.."    Signals  "..knife.signals)
        imgui.text("Requests  "..requests.."    Positive responses  "..positives)
        imgui.text("Projectiles  "..shotRequests.."    Positive responses  "..shotReplies)
        imgui.text("Saddler  "..boss.tries.."    Positive responses  "..boss.replies)
        imgui.text("Positive responses do not verify perfect timing.")
        imgui.text("Projectile upgrades  "..upgrades.."    Ambiguous  "..ambiguous.."    Late  "..late)
        imgui.text(note)
    end
    imgui.text(detail)
    imgui.tree_pop()
end)
re.on_script_reset(function() if dirty then report() end end)
