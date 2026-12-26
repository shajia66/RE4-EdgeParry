-- Edge Parry 1.0 | Resident Evil 4 (2023), REFramework Lua
-- Single-player only. Never synthesize OS input, change save data, or bypass damage checks.
if reframework:get_game_name() ~= "re4" then return end

local TITLE, OUT = "Edge Parry", "EdgeParry_status.json"
local status, detail, active = "unsupported", "Checking RE4 bindings", false
local frame, pressed, flash, dirty, flushed = 0, false, 0, true, -1000
local strict, requests, positives, signs, windows = true, 0, 0, 0, 0
local lastSeen, owner, issued, lastRequest, lastReply = -100, nil, false, -100, -100
local busy, note = false, "Waiting for a parry window"
local bind = {}

local function reset_gate()
    lastSeen, owner, issued, lastRequest = -100, nil, false, -100
end
local function report()
    local data = {
        state=status, detail=detail, attempts=requests, perfect=-1, confirmed=positives,
        version="1.0", enabled=active, strict=strict, windows=windows, signs=signs,
        last=note, bindings=bind
    }
    local ok, v = pcall(json.dump_file, OUT, data)
    if not ok or v == false then
        log.warn("[EdgeParry] Could not write session report")
    end
    dirty, flushed = false, frame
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
        if expected then assert(ty:get_full_name()==expected,name.." field type mismatch") end
        bind[tag]=f:get_name()
        return function(o) return f:get_data(o) end,ty,f:get_name()
    end
    local m = lookup(t,"get_"..name,true)
    if m and not m:is_static() and m:get_num_params()==0 then
        local ty=m:get_return_type()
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
    local signType = prop(signalType,"SignType","sign")
    local buttonType = prop(signalType,"ButtonType","button")
    local isAction = prop(signalType,"ActTiming","act",bool,true)
    local inputSetter = not inputField and lookup(pt,"set_InputTrigger",true)
    local function issue(d,p)
        local id = sdk.to_int64(sdk.to_ptr(d))
        if frame-lastSeen>1 or id~=owner then
            issued,owner,windows,dirty=false,id,windows+1,true
        end
        lastSeen=frame
        if issued then return end
        -- Yield to an existing manual input. No repeated requests for a sustained sign.
        if triggered(p) or (queued and queued(p)) or (action and action(p)) then
            issued, note, dirty = true, "Existing parry input", true
            return
        end
        local h = head:call(d)
        if not h or not armed:call(h) then
            note = "No usable parry weapon"
            return
        end
        issued=true
        reserve:call(d)
        -- A reservation and a rising input edge are separate values on TDB 71.
        -- Use the transient, parry-only input flag. Its lifetime is owned by the game.
        if not triggered(p) then
            if inputField then p:set_field(inputField,true)
            elseif inputSetter then inputSetter:call(p,true) end
        end
        lastRequest,requests,dirty,note=frame,requests+1,true,"Parry requested"
    end
    local function signal(args)
        if not readSignal then return end
        local s = sdk.to_managed_object(args[3])
        if not s or buttonType(s)~=0 then return end
        local kind = signType(s)
        -- Normal, both Krauser signs, projectiles, special knife and Garrador.
        if not (kind and ((kind>=0 and kind<5) or kind==13)) then return end
        signs=signs+1
        if not isJust(s) and (strict or not isAction or not isAction(s)) then return end
        local d=sdk.to_managed_object(args[2])
        local p=d and info(d)
        if p then issue(d,p) end
    end
    local function check(args)
        local d=sdk.to_managed_object(args[2])
        local p=d and info(d)
        if not p or not (enabled(p) or (enabling and enabling(p))) then return end
        if just(p) or not strict then issue(d,p) end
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
    -- Keep the original methods, damage, animation and durability rules intact.
    if readSignal then sdk.hook(incoming,guarded(signal),original) end
    sdk.hook(update,guarded(check),original)
    sdk.hook(consume,guarded(check),original)
    sdk.hook(hit,function() end,function(ret)
        if active and lastRequest>lastReply and frame-lastRequest<=30 then
            local ok,v=pcall(sdk.to_int64,ret)
            if ok and v and (v & 1)==1 then
                lastReply,positives,dirty,note=frame,positives+1,true,"Positive onHitParry response"
            end
        end
        return ret
    end)
    bind.events=readSignal and 4 or 3
    status,active,detail="ready",true,"RE4 / TDB "..sdk.get_tdb_version().." / "..bind.events.." callbacks"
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
        if changed then strict=value; reset_gate(); dirty=true end
        imgui.text("Requests  "..requests.."    Positive responses  "..positives)
        imgui.text("Positive responses do not verify perfect timing.")
        imgui.text(note)
    end
    imgui.text(detail)
    imgui.tree_pop()
end)
re.on_script_reset(function() if dirty then report() end end)
