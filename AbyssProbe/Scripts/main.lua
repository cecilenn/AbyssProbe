-- AbyssProbe 1.3.0 for ABYSSAL LAPIDARY 1.0.6 / UE4SS 4.0.0.
local ITEM = {
    data = "Data_17_B034672D4F65A1A6CEF7DFB95097F2B0",
    num = "Num_18_9A541F8F48D46343BB1898BF747E488D",
    guid = "GUID_44_CF0465C64EEA089B43C7A499DA43F817",
    sockets = "SocketItems_50_AD0CA00F4EB6DA0473F400BC44BAF154",
}
local TOOL = "/Game/AGCMC/OreAndGem/Workbench/Tool/BP_Tool.BP_Tool_C"
local SPRAYER = "/Game/AGCMC/OreAndGem/Workbench/Tool/LiquidSpray/BP_Tool_Sprayer.BP_Tool_Sprayer_C"
local COUNTER = "/Game/AGCMC/WorkPawns/ReceptionTable/BP_ReceptionTable.BP_ReceptionTable_C"
local BENCH = "/Game/AGCMC/OreAndGem/Workbench/BP_Workbench.BP_Workbench_C"
local TEXT = "/Game/AGCMC/UIMisc/TextStyles/WBP_GCMCText.WBP_GCMCText_C"
local BUTTON = "/Game/AGCMC/UIMisc/WBPs/WBP_GCMCButton.WBP_GCMCButton_C"
local CLICK = "BndEvt__WBP_Button_Button_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"
local PRESS = "BndEvt__WBP_GCMCButton_Button_K2Node_ComponentBoundEvent_3_OnButtonPressedEvent__DelegateSignature"
local RECIPE_DIR = "/Game/AGCMC/CharacterAndItem/ItemSystem/Items/Misc/ToolBlueprint/"
local state = { seen = {}, queue = {} }
local hooks = {}
local reported = {}

local function log(message)
    print("[AbyssProbe] " .. tostring(message) .. "\n")
end

local function guarded(callback)
    local ok, errorMessage = pcall(callback)
    if not ok and not reported[errorMessage] then
        reported[errorMessage] = true
        log(errorMessage)
    end
end

local function valid(object)
    return object ~= nil and object:IsValid()
end

local function address(object)
    return valid(object) and object:GetAddress() or nil
end

local function first(class)
    for _, object in ipairs(FindAllOf(class) or {}) do
        if valid(object) then return object end
    end
end

local function itemGuid(item)
    local guid = item[ITEM.guid]
    if guid.A == 0 and guid.B == 0 and guid.C == 0 and guid.D == 0 then return nil end
    return string.format("%d/%d/%d/%d", guid.A, guid.B, guid.C, guid.D)
end

local function displayName(pda)
    return pda.Name:ToString()
end

local function reception(b)
    return valid(b) and b:GetClass():GetFName():ToString()=="BP_ReceptionTable_C"
end

local function activeBench()
    local controller = first("BP_GCMCPlayerController_C")
    if not controller then return nil end
    local bench = controller:GetViewTarget()
    if reception(bench) and valid(bench.ToolHandling) then return bench,controller end
    local benchClass = StaticFindObject(BENCH)
    if not (valid(bench) and valid(benchClass) and bench:IsA(benchClass)) then return nil end
    local widget = bench.WBP_Workbench
    if bench.Leaving or not (valid(widget) and widget:IsInViewport() and widget:IsVisible()) then
        return nil
    end
    return bench, controller
end

local function getDurability(tool)
    local result = {}
    tool:GetDurability(result, result, result)
    if result.HasDurabilityDetail and result.MaxDurability > 0 then
        return result.Durability, result.MaxDurability
    end
end

local function socketItem(item)
    local sockets = item[ITEM.sockets]
    return #sockets > 0 and sockets[1] or nil
end

local function recipeFor(consumable)
    if not valid(consumable) then return nil end
    local suffix = consumable:GetFullName():match("%.Consumable_([%w_]+)$")
    if not suffix then return end
    local aliases={CorruptionSeedCan="CorruptionSeed"}
    if suffix:match("^RepairCan_") then suffix="RepairCan" end
    suffix=aliases[suffix] or suffix
    local name = "Misc_ConsumableBlueprint_" .. suffix
    local recipe = StaticFindObject(RECIPE_DIR .. name .. "." .. name)
    if valid(recipe) and (address(recipe.CraftTool)==address(consumable) or (suffix=="RepairCan" and valid(recipe.OreRecipe))) then return recipe end
end

local waiting={}
local resource={SprayCan="Volume",FuelCan="Volume",RepairGreaseCan="Volume",
    CorruptionSeedCan="Volume",ProbeCore="Uses"}
local function details(item)
    local t={}
    item["Details_16_08FF735E42DE547762A391ADC75E158A"]:ForEach(function(k,v)
        t[k:get():ToString()]=v:get():ToString()
    end)
    return t
end

local function snapshot(tool, bench)
    if not valid(tool) or tool.IsPhantom then return end
    local counter=reception(bench)
    if counter then
        if tool.StationId:ToString()~="Reception" and address(bench.ToolHandling.HeldTool)~=address(tool) then return end
    elseif address(tool.BPWorkbench)~=address(bench) then return end
    local item = tool["Item Data"]
    local pda = item[ITEM.data]
    local guid = itemGuid(item)
    if not valid(pda) or not guid then return nil end
    local kind=tool.QuickConsumableType:ToString()
    local field=resource[kind]
    if counter and kind~="ProbeCore" then return end
    local remaining
    if field then
        local d=details(item)
        remaining=tonumber(d[field] or d["Max"..field])
    else
        remaining=getDurability(tool)
    end
    return {
        tool = tool, guid = guid, pda = pda, socket = socketItem(item),
        remaining=remaining, field=field, bench=bench, isSprayer=field~=nil,
    }
end

-- The game owns inventory transactions. Never synthesize a cartridge or
-- change its details. An unopened stack may only store the maximum.
local function usable(item,request)
    if address(item[ITEM.data])~=address(request.target) or item[ITEM.num]<=0 then return false end
    local d=details(item)
    return (tonumber(d[request.field] or d["Max"..request.field]) or 0)>0
end

local function reload(request)
    local now=snapshot(request.tool,request.bench)
    if not now or now.guid~=request.key or now.field~=request.field
        or address(now.pda)~=address(request.pda) or not valid(request.target) then return false end
    if valid(now.socket) and (address(now.socket)~=address(request.target)
        or not now.remaining or now.remaining>0) then return false end
    local character=first("BP_CharacterSubsystem_C")
    if not character then return false end
    local candidates={}
    character:GetItemListSnapshot(1,candidates)
    for _,entry in ipairs(candidates) do
        local item=entry:get()
        if usable(item,request) then
            request.tool:SelectConsumableCandidate(item)
            log("selected "..request.name)
            return true
        end
    end
    return false
end

local function enqueue(before)
    local recipe
    if before.field or (valid(before.socket) and before.socket:GetFName():ToString():match("^Consumable_SawBlade")) then
        recipe=recipeFor(before.socket)
    end
    if before.field then
        if not valid(before.socket) then return end
    elseif not recipe and (valid(before.socket) or not before.pda.CanRepair) then return end

    local key = before.guid
    if (state.panel and state.panel.request.key == key and not state.panel.closing) then return end
    for _, pending in ipairs(state.queue) do
        if pending.key == key then return end
    end
    local target = before.field and before.socket or (recipe and recipe.CraftTool or before.pda)
    local held = not before.field and before.bench["Current Tool"]
    state.queue[#state.queue + 1] = {
        bench=before.bench, field=before.field, key = key, tool = before.tool, pda = before.pda, recipe = recipe, target = target,
        name = displayName(target), heldRepair = not recipe and address(held) == address(before.tool),
    }
    log("depleted " .. state.queue[#state.queue].name)
end

local function stillDepleted(request, bench)
    -- A repair started in hand belongs to that pickup. Consumables may be
    -- ejected by the game and should still be offered after ejection.
    if not request.recipe and valid(request.tool) then
        local held = address(bench["Current Tool"]) == address(request.tool)
        if request.heldRepair and not held then return nil end
        if held then request.heldRepair = true end
    end
    local current = snapshot(request.tool, bench)
    if not current or current.guid ~= request.key or address(current.pda) ~= address(request.pda) then
        return nil
    end
    if request.recipe then
        if not valid(current.socket) then return current end
        if address(current.socket) ~= address(request.target) then return nil end
        return (current.remaining == nil or current.remaining <= 0) and current or nil
    end
    return current.remaining == 0 and current or nil
end

local function itemCount(character, pda)
    local result = {}
    character:GetNumOfItem(pda, result)
    return assert(math.tointeger(result.Num), "GetNumOfItem did not return a count")
end

local function materialInfo(materials, character)
    local names, sufficient = {}, true
    for i = 1, #materials do
        local material = materials[i]
        local pda, count = material[ITEM.data], material[ITEM.num]
        if valid(pda) and count > 0 then
            local owned = itemCount(character, pda)
            names[#names + 1] = string.format("%s  %d / %d", displayName(pda), owned, count)
            if owned < count then sufficient = false end
        end
    end
    return names, sufficient
end

local function repairIndex(station, request)
    local actors = {}
    -- The Blueprint uses this actor list for repair. The UI list also includes inventory items.
    station:GetValidWorldTools_Repair(actors)
    for i, entry in ipairs(actors) do
        local candidate = entry:get()
        if address(candidate) == address(request.tool) then
            local item = candidate["Item Data"]
            if itemGuid(item) == request.key and address(item[ITEM.data]) == address(request.pda) then
                return i - 1
            end
            return nil
        end
    end
end

local function quote(request, bench)
    local current = stillDepleted(request, bench)
    if not current then return nil end
    local station = first("BP_ToolStation_C")
    local character = first("BP_CharacterSubsystem_C")
    local time = first("BP_TimeSubsystem_C")
    if not (station and character and time) then return nil end
    local pda, recipe = request.pda, request.recipe
    local price, minutes, currency, materials
    if recipe then
        price, minutes, currency = recipe.CraftCurrencyCost, recipe.CraftTimeNeed, recipe.CraftCurrencyType
        materials = recipe.CraftMaterialNeeds
    else
        -- At zero durability, the game's repair multiplier is 1 for both price and duration.
        price, minutes, currency = pda.RepairCurrencyCost, pda.MaxRepairTime, pda.RepairCurrencyType
        materials = pda.RepairMaterialNeeds
    end
    local names, enoughMaterials = materialInfo(materials, character)
    local result = {
        station = station, character = character, time = time, price = price, minutes = minutes,
        materials = names,
    }
    if request.field and recipe and valid(recipe.OreRecipe) then
        result.reason = "工具台选矿制作，返回自动装同款"
    elseif recipe and (recipe.CraftOutputCount ~= 1 or recipe.ConsumeBlueprintOnCraft or valid(recipe.OreRecipe)) then
        result.reason = "此配方需要到工具台制作"
    elseif recipe and itemCount(character, recipe) < 1 then
        result.reason = "尚未获得对应蓝图"
    elseif recipe and (station.BatchBusy or station.BatchOpen or #station.BatchPaidMaterials > 0) then
        result.reason = "工具台正在处理其他制作"
    elseif not enoughMaterials then
        result.reason = "材料不足"
    elseif price > 0 and (not valid(currency) or not character:IsCurrencyEnough(currency, price)) then
        result.reason = "货币不足"
    elseif not time:IsAddTimeValid(minutes) then
        result.reason = "剩余工作时间不足"
    elseif recipe then
        local allowed = {}
        station:CanCraftBatch(recipe, 1, allowed)
        if not allowed.Allowed then result.reason = "当前无法制作" end
    else
        result.index = repairIndex(station, request)
        if result.index == nil then result.reason = "工具当前无法维修" end
    end
    if valid(currency) then
        local ok, currencyName = pcall(function() return currency.Name:ToString() end)
        if ok then result.currency = currencyName end
    end
    return result
end

local function outputCount(character,request)
    if not request.field then return itemCount(character,request.target) end
    local items,total={},0
    character:GetItemListSnapshot(1,items)
    for _,entry in ipairs(items) do
        local item=entry:get()
        if usable(item,request) then total=total+item[ITEM.num] end
    end
    return total
end

local function perform(request, offer)
    local station, recipe = offer.station, request.recipe
    if not recipe then
        station.CurrentItemData = request.tool["Item Data"]
        station["Item Index"] = offer.index
        if station:GetRapairTime(request.pda) ~= offer.minutes or not station:IsRepairCurrencyEnough(request.pda) then
            return nil, "维修条件已变化", true
        end
        station:RepairTool()
        local durability, maximum = getDurability(request.tool)
        if durability and durability >= maximum then return true end
        return nil, "未能确认维修结果"
    end

    local before = outputCount(offer.character,request)
    local oldCount, oldRecipe, oldPayment = station.BatchCount, station.BatchRecipe, station.BatchPaymentOK
    station.BatchCount = 1
    station.BatchRecipe = recipe
    local ok, errorMessage = pcall(function() station:CommitBatchCraft() end)
    local paid = station.BatchPaymentOK
    station.BatchCount, station.BatchRecipe, station.BatchPaymentOK = oldCount, oldRecipe, oldPayment
    -- CommitBatchCraft rolls back debited materials on a declined payment.
    if ok then station.BatchPaidMaterials:Empty() end
    if not ok then log(errorMessage) end
    if ok and paid and outputCount(offer.character,request) == before + 1 then return true end
    return nil, "未能确认制作结果"
end

-- SetUseBlocked stops wear, but placement checks bToolUIHovered separately.
-- Leave hover set by other widgets alone.
local function blockTool(panel, over)
    local handler = panel.blockedHandler
    if over then
        if not valid(handler) then
            local bench = panel.request.bench
            if not valid(bench) or address(bench) ~= state.bench or not valid(bench.ToolHandling) then return end
            handler = bench.ToolHandling
            handler:SetUseBlocked(FName("AbyssProbePanel"), true)
            panel.blockedHandler = handler
        end
        if not handler.bToolUIHovered then
            handler:SetToolUIHovered(true)
            panel.ownsHover = true
        end
    elseif handler then
        if valid(handler) then
            handler:SetUseBlocked(FName("AbyssProbePanel"), false)
            if panel.ownsHover then handler:SetToolUIHovered(false) end
        end
        panel.blockedHandler, panel.ownsHover = nil, nil
    end
end

local function removePanel()
    local panel = state.panel
    state.panel = nil
    if panel then blockTool(panel, false) end
    if panel and valid(panel.root) then panel.root:RemoveFromParent() end
end

local function closePanel(panel)
    panel.closing = true
    panel.pressed = nil
    blockTool(panel, false)
    if valid(panel.root) then panel.root:SetIsEnabled(false) end
end

local function addText(list, library, controller, class, value)
    local widget = library:Create(controller, class, controller)
    assert(valid(widget), "Could not create a panel text widget")
    widget.Text = FText(value)
    list:AddChild(widget)
    return widget
end

local function addButton(list, library, controller, class, label)
    local size = StaticConstructObject(StaticFindObject("/Script/UMG.SizeBox"), list)
    local button = library:Create(controller, class, controller)
    assert(valid(size) and valid(button), "Could not create a panel button")
    button.Text = FText(label)
    size:SetWidthOverride(240)
    size:SetHeightOverride(44)
    size:SetContent(button)
    list:AddChild(size)
    return button
end

local function setOffer(panel, offer)
    local cost = string.format("费用  %d", offer.price)
    if offer.currency and offer.price > 0 then cost = cost .. " " .. offer.currency end
    local lines = { cost, string.format("用时  %.4g 分钟", offer.minutes) }
    if #offer.materials > 0 then
        lines[#lines + 1] = "材料（持有 / 需要）"
        for _, name in ipairs(offer.materials) do lines[#lines + 1] = "  " .. name end
    end
    if offer.reason then lines[#lines + 1] = offer.reason end
    local summary = table.concat(lines, "\n")
    panel.confirm:SetIsEnabled(not offer.reason and not panel.busy)
    if summary ~= panel.summary then
        panel.info.Text = FText(summary)
        if panel.summary then panel.info:Refresh() end
        panel.summary = summary
    end
end

local function showPanel(request, offer, controller)
    local resident = first("UI_Resident_C")
    if not resident then return false end
    local tree = resident.WidgetTree
    local canvas = tree and tree.RootWidget
    local canvasClass = StaticFindObject("/Script/UMG.CanvasPanel")
    if not (valid(canvas) and canvas:IsA(canvasClass)) then return false end
    local library = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local textClass, buttonClass = StaticFindObject(TEXT), StaticFindObject(BUTTON)
    if not (valid(library) and valid(textClass) and valid(buttonClass)) then return false end

    local root = StaticConstructObject(StaticFindObject("/Script/UMG.Border"), canvas)
    assert(valid(root), "Could not create the panel border")
    local list = StaticConstructObject(StaticFindObject("/Script/UMG.VerticalBox"), root)
    root:SetPadding({ Left = 16, Top = 12, Right = 16, Bottom = 12 })
    root:SetBrushColor({ R = 0.055, G = 0.05, B = 0.045, A = 0.93 })
    local body = StaticConstructObject(StaticFindObject("/Script/UMG.SizeBox"), root)
    body:SetMinDesiredWidth(220)
    body:SetContent(list)
    root:SetContent(body)

    local panel = { request = request, root = root, opacity = 0, closing = false }
    addText(list, library, controller, textClass, request.name .. (request.recipe and "已用完" or "耐久耗尽"))
    panel.info = addText(list, library, controller, textClass, "")
    panel.confirm = addButton(list, library, controller, buttonClass, request.recipe and "制作 1 个" or "维修")
    panel.dismiss = addButton(list, library, controller, buttonClass, "关闭")
    setOffer(panel, offer)
    root:SetVisibility(0)
    root:SetRenderOpacity(0)
    local slot = canvas:AddChildToCanvas(root)
    slot:SetAnchors({ Minimum = { X = 1, Y = 0.5 }, Maximum = { X = 1, Y = 0.5 } })
    slot:SetAlignment({ X = 1, Y = 0.5 })
    slot:SetPosition({ X = -110, Y = 0 })
    slot:SetAutoSize(true)
    slot:SetZOrder(90)
    state.panel = panel
    log("panel " .. request.name .. " price=" .. offer.price .. " minutes=" .. offer.minutes
        .. (offer.reason and (" blocked=" .. offer.reason) or ""))
    return true
end

local finderClick
-- AbyssProbe Workbench UI 1.3.0 BEGIN
-- Inserted inside main.lua. Keep the original panel as a fallback for incompatible builds.
do
    local classicShow, classicOffer = showPanel, setOffer
    local disabled = false
    local W = 368
    local rightMargin = 110
    local function color(r,g,b,a) return {R=r,G=g,B=b,A=a or 1} end
    -- Slate uses linear RGB. Native text also carries the game's own tint.
    local ink = color(.002,.0016,.0014,.93)
    local slate = color(.047,.045,.044,.98)
    local gold = color(.56,.382,.235,.92)
    local edge = color(.395,.277,.183,.76)
    local fine = color(.34,.253,.18,.55)
    local ivory = color(1,.965,.89)
    local muted = color(.79,.76,.704)
    local value = color(1,.922,.74)
    local shortage = color(1,.42,.31)
    local black = color(.002,.002,.002)
    local function new(kind, parent)
        local class = StaticFindObject("/Script/UMG." .. kind)
        assert(valid(class), "missing UMG." .. kind)
        local widget = StaticConstructObject(class, parent)
        assert(valid(widget), "cannot build " .. kind)
        return widget
    end

    local function place(p, w, x,y,width,height)
        local slot = p.sheet:AddChildToCanvas(w)
        slot:SetPosition({X=x,Y=y})
        slot:SetSize({X=width,Y=height})
        return w
    end

    -- Store the same logical bounds used by the canvas. The viewport can be
    -- resized while a panel is open and the row count changes its height.
    local function hitTest(p, x, y, width, height, scale)
        if not scale or scale <= 0 then return end
        local u = (x-width)/scale + rightMargin + W
        local v = (y-height/2)/scale + p.height/2
        for name, box in pairs(p.bounds) do
            if u >= box.left and u < box.right and v >= box.top and v < box.bottom then
                return p[name], true
            end
        end
        return nil, u >= 0 and u < W and v >= 14 and v < p.height
    end

    local function rect(p,x,y,w,h,c,angle)
        local image = new("Image",p.sheet)
        image:SetColorAndOpacity(c)
        image:SetVisibility(3) -- HitTestInvisible
        if angle then image:SetRenderTransformAngle(angle) end
        return place(p,image,x,y,w,h)
    end

    local function stroke(p,x,y,x2,y2,c,t)
        local dx,dy = x2-x,y2-y
        local len = math.sqrt(dx*dx+dy*dy)
        rect(p,(x+x2-len)/2,(y+y2-t)/2,len,t,c,math.deg(math.atan(dy,dx)))
    end

    local function path(p,points,c,t)
        for i=3,#points,2 do
            stroke(p,points[i-2],points[i-1],points[i],points[i+1],c,t)
        end
    end

    local function diamond(p,x,y,size,c)
        rect(p,x-size/2,y-size/2,size,size,c,45)
    end

    local function rule(p,y,inset,bright)
        local w = W - 2*inset
        rect(p,inset,y,w,1,bright and edge or fine)
        rect(p,inset+w*.19,y,w*.62,1,bright and gold or fine)
    end

    local function create(p,class,text)
        local w = p.lib:Create(p.controller,class,p.controller)
        assert(valid(w),"missing native widget")
        w.Text = FText(text)
        return w
    end

    local function label(p,x,y,w,h,text,c,align)
        local box = new("ScaleBox",p.sheet)
        box:SetStretch(2) -- ScaleToFit
        box:SetVisibility(3)
        local widget = create(p,p.text,text)
        widget:SetColorAndOpacity(c)
        local slot = box:SetContent(widget)
        slot:SetHorizontalAlignment(align or 1)
        slot:SetVerticalAlignment(2)
        place(p,box,x,y,w,h)
        return {widget=widget,last=text,tint=c,owner=p}
    end

    local function change(entry,text,c)
        if entry.last ~= text then
            entry.widget.Text = FText(text)
            if entry.owner.ready then entry.widget:Refresh() end
            entry.last = text
        end
        if entry.tint ~= c then
            entry.widget:SetColorAndOpacity(c)
            entry.tint = c
        end
    end

    local function emblem(p)
        rect(p,20,29,56,56,edge)
        rect(p,21,30,54,54,black)
        -- Prefer an already loaded item texture. No asset lookup or synchronous loading.
        local ok,icon = pcall(function()
            local texture = p.request.target.Icon
            if valid(texture) and texture:IsA(StaticFindObject("/Script/Engine.Texture2D")) then
                local image = new("Image",p.sheet)
                image:SetBrushFromTexture(texture,false)
                image:SetVisibility(3)
                return image
            end
        end)
        if ok and icon then
            place(p,icon,25,34,46,46)
        else
            -- Cut stone, drawn entirely with Slate primitives.
            path(p,{29,53,38,43,58,43,67,53,48,72,29,53,67,53},gold,1.65)
            path(p,{38,43,41,53,48,72,55,53,58,43},gold,1.3)
            path(p,{41,53,48,43,55,53},gold,1.3)
        end
    end

    local function costs(p)
        path(p,{26,124,31,118,39,118,44,124,44,130,39,136,31,136,26,130,26,124},muted,1.4)
        diamond(p,35,127,6,gold)
        path(p,{27,153,43,153,41,159,29,168,27,174,43,174,41,168,29,159,27,153},muted,1.5)
        rect(p,31,170,8,1.5,gold)
        label(p,59,114,104,26,"费用",muted)
        label(p,59,151,104,26,"用时",muted)
        p.cost = label(p,155,113,188,28,"",value,3)
        p.time = label(p,155,150,188,28,"",value,3)
    end

    local function action(p, name, class, caption, left, top, width)
        -- Keep the native button for input, draw a solid unscaled frame so
        -- the two different widths have the same margins and corners.
        local primary = name == "confirm"
        local border = rect(p,left,top,width,44,primary and gold or edge)
        local base = primary and color(.054,.031,.016) or color(.026,.024,.022)
        local fill = rect(p,left+1,top+1,width-2,42,base)
        local text = label(p,left+6,top+8,width-12,28,caption,ivory,2)
        local button = create(p,class,caption)
        local slot = p.sheet:AddChildToCanvas(button)
        slot:SetPosition({X=left,Y=top})
        slot:SetSize({X=width,Y=44})
        slot:SetZOrder(10)
        button:SetVisibility(0)
        button:SetRenderOpacity(0)
        p[name] = button
        p.bounds[name] = {left=left, right=left+width, top=top, bottom=top+44,
            border=border, fill=fill, base=base, text=text.widget}
    end

    local function paint(p, target, down)
        for name, box in pairs(p.bounds) do
            local btn = p[name]
            local mode = not btn:GetIsEnabled() and "disabled"
                or btn ~= target and "normal" or down and "pressed" or "hover"
            if mode ~= box.mode then
                box.mode = mode
                box.fill:SetColorAndOpacity(mode == "hover" and color(.096,.058,.026)
                    or mode == "pressed" and black or box.base)
                box.border:SetColorAndOpacity(mode == "hover" and ivory or name == "confirm" and gold or edge)
                box.text:SetRenderOpacity(mode == "disabled" and .42 or 1)
                box.border:SetRenderOpacity(mode == "disabled" and .42 or 1)
            end
        end
    end

    local function material(line)
        local name,have,need = line:match("^(.-)%s+(%d+)%s*/%s*(%d+)%s*$")
        if not name then return line,"",false end
        return name,have.." / "..need,tonumber(have)<tonumber(need)
    end

    local function update(p,offer)
        p.confirm:SetIsEnabled(not offer.reason and not p.busy)
        local currency = offer.price > 0 and offer.currency or ""
        local amount = string.format("%d",offer.price)
        if currency and currency ~= "" then amount = amount.." "..currency end
        change(p.cost,amount,value)
        change(p.time,string.format("%.4g 分钟",offer.minutes),value)
        assert(#p.rows == #offer.materials,"material list changed")
        for i,line in ipairs(offer.materials) do
            local name,numbers,missing = material(line)
            change(p.rows[i].name,name,ivory)
            change(p.rows[i].count,numbers,missing and shortage or value)
        end
        change(p.note,offer.reason or p.hint,offer.reason and shortage or muted)
    end

    local function build(p,offer)
        local r = p.request
        local tree = first("UI_Resident_C").WidgetTree
        local canvas = tree.RootWidget
        assert(valid(canvas) and canvas:IsA(StaticFindObject("/Script/UMG.CanvasPanel")),"no resident canvas")
        p.lib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        p.text = StaticFindObject(TEXT)
        local button = StaticFindObject(BUTTON)
        assert(valid(p.lib) and valid(p.text) and valid(button),"native interface unavailable")
        local count = #offer.materials
        local rowH = count>6 and 26 or 32
        local footer = 194 + (count>0 and (51+rowH*count) or 0)
        local height = footer+120
        p.height, p.bounds, p.hitTest, p.paint = height, {}, hitTest, paint
        p.root = new("SizeBox",canvas)
        p.root:SetWidthOverride(W)
        p.root:SetHeightOverride(height)
        p.sheet = new("CanvasPanel",p.root)
        p.root:SetContent(p.sheet)
        p.root:SetVisibility(4)
        p.sheet:SetVisibility(4)
        p.root:SetRenderOpacity(0)
        local bg = rect(p,0,14,W,height-14,ink)
        bg:SetVisibility(0)
        rect(p,0,14,W,86,slate)
        rule(p,14,0,true)
        diamond(p,W/2,11,13,gold)
        diamond(p,W/2,11,10,black)
        diamond(p,W/2,11,3,gold)
        emblem(p)
        label(p,94,25,W-112,36,r.name,ivory)
        label(p,95,63,W-113,22,r.recipe and "耗材用尽" or "耐久耗尽",muted)
        rule(p,99,0,false)
        costs(p)
        rule(p,194,20,false)
        p.rows = {}
        if count>0 then
            label(p,25,205,152,22,"所需材料",muted)
            label(p,182,205,161,22,"持有 / 需要",muted,3)
            for i=1,count do
                local y = 235 + (i-1)*rowH
                p.rows[i] = {
                    name = label(p,25,y,200,rowH-6,"",ivory),
                    count = label(p,233,y,110,rowH-6,"",value,3)
                }
            end
            rule(p,footer,20,false)
        end
        p.hint = "维修后恢复全部耐久"
        if r.recipe then
            p.hint = r.field and "制作后自动装填同种耗材" or "成品放入背包，需手动装配"
        else
            local ok,_,maximum = pcall(getDurability,r.tool)
            if ok and maximum and maximum>0 then
                p.hint = string.format("维修后耐久恢复至 %g",maximum)
            end
        end
        diamond(p,32,footer+25,6,gold)
        p.note = label(p,49,footer+13,W-72,24,"",muted)
        rule(p,footer+49,0,true)
        rect(p,0,footer+50,W,69,color(.009,.008,.007))
        rule(p,height-1,0,true)
        action(p,"dismiss",button,"关闭",14,footer+63,110)
        action(p,"confirm",button,r.recipe and "制作 1 个" or "维修",136,footer+63,218)
        update(p,offer)
        paint(p,nil,false)
        local slot = canvas:AddChildToCanvas(p.root)
        slot:SetAnchors({Minimum={X=1,Y=.5},Maximum={X=1,Y=.5}})
        slot:SetAlignment({X=1,Y=.5})
        slot:SetPosition({X=-rightMargin,Y=0})
        slot:SetAutoSize(true)
        slot:SetZOrder(90)
        p.ready = true
        state.panel = p
    end

    showPanel = function(request,offer,controller)
        if not disabled then
            local p = {request=request,controller=controller,opacity=0,closing=false,styled=true}
            local ok,err = pcall(build,p,offer)
            if ok then
                log("UI 1.3.0 panel " .. request.name)
                return true
            end
            if valid(p.root) then p.root:RemoveFromParent() end
            disabled = true
            log("UI fallback: "..tostring(err))
        end
        return classicShow(request,offer,controller)
    end

    setOffer = function(p,offer)
        if not p.styled then return classicOffer(p,offer) end
        local ok,err = pcall(update,p,offer)
        if ok then return end
        disabled = true
        log("UI update fallback: "..tostring(err))
        -- Never rerun a transaction during a view change.
        local busy = p.busy
        removePanel()
        if classicShow(p.request,offer,p.controller) and busy then
            state.panel.busy = true
            state.panel.confirm:SetIsEnabled(false)
        end
    end
    -- Gem finder. Only paint decorations; never change the native storage
    -- material, item visibility, selection or the order of either list.
    local finder
    local rose=color(1,.34,.32)
    -- Glow for matched items: soft red spill, hot red body, white-hot core.
    local glow1=color(1,.02,.04,.12)
    local glow2=color(1,.04,.06,.30)
    local glow3=color(1,.09,.10,.86)
    local glow4=color(1,.42,.36,1)
    local glow5=color(1,.96,.90,1)
    local detailsKey="Details_16_08FF735E42DE547762A391ADC75E158A"
    local DEBUG=false
    local function dlog(msg)
        if not DEBUG then return end
        local f=io.open("AbyssProbe_FinderDebug.txt","a")
        if f then f:write(os.date("%H:%M:%S")," ",tostring(msg),"\n") f:close() end
    end
    local TYPE_NAMES={
        Material_Rock="岩石", Material_Crystal="晶体", Material_NobleCrystal="高贵晶体",
        Material_BaseMetal="贱金属", Material_NobleMetal="贵金属", Material_Corundum="刚玉",
        Material_Diamond="钻石", Material_JadeLike="玉石", Material_Organic="有机物",
        Material_Vasternity="维斯特尼", Material_Waste="废料", Material_CorruptedRock="腐化岩",
    }
    local function percent(v)
        if v and v>=0 and v<=1 then return math.floor(v*100+.5) end
    end
    local function textOf(v)
        if v==nil then return end
        if type(v)=="string" then return v end
        local ok,s=pcall(function() return v:ToString() end)
        if ok and s~=nil then return tostring(s) end
    end
    local function fnameToText(v)
        if v==nil then return end
        if type(v)=="string" then return v end
        local ok,s=pcall(function() return v:ToString() end)
        if ok and s~=nil then return tostring(s) end
        local ok2,s2=pcall(function() return v:GetPlainNameString() end)
        if ok2 and s2~=nil then return tostring(s2) end
        local ok3,s3=pcall(function() return tostring(v) end)
        if ok3 and s3 and s3~="" and not s3:find("^FName") then return s3 end
    end
    -- LinearColor from a struct out-parameter table.
    local function readLinear(c)
        if c==nil then return end
        local ok,r,g,b=pcall(function() return c.R,c.G,c.B end)
        if ok and type(r)=="number" and type(g)=="number" and type(b)=="number" then
            return color(r,g,b,1)
        end
    end
    -- Gem button colours: the mineral's own colour as fill; the label takes the
    -- complementary colour, adjusted so it stays readable on that fill.
    local function gemTint(c)
        if not c then return end
        local r,g,b=c.R,c.G,c.B
        local lum=.2126*r+.7152*g+.0722*b
        local ir,ig,ib=1-r,1-g,1-b
        if lum>.45 then ir,ig,ib=ir*.22+.01,ig*.22+.01,ib*.22+.01
        else ir,ig,ib=ir*.75+.25,ig*.75+.25,ib*.75+.25 end
        local br,bg,bb=r,g,b
        if lum<.045 then br,bg,bb=r+.09,g+.09,b+.09 end
        return {bg=color(br,bg,bb,1),text=color(ir,ig,ib,1),
            hoverBg=color(math.min(1,br*.62+.30),math.min(1,bg*.62+.30),math.min(1,bb*.62+.30),1),
            border=color(math.min(1,br*.55+.28),math.min(1,bg*.55+.28),math.min(1,bb*.55+.28),1),
            hoverBorder=color(1,.965,.89,1)}
    end
    local function isObject(v)
        if v==nil then return false end
        local ok,ok2=pcall(function() return v:IsValid() end)
        return ok and ok2==true
    end
    local function materialInfo(p,mat)
        if type(mat)~="table" then return end
        local name=textOf(mat.MineralName)
        if not name or name=="" then return end
        local info={name=name,rank=mat.GemRank}
        info.color=readLinear(mat.Color)
        if isObject(mat.Texture) then
            local ok,ok2=pcall(function() return mat.Texture:IsA(StaticFindObject("/Script/Engine.Texture2D")) end)
            if ok and ok2 then info.texture=mat.Texture end
        end
        local asset=mat.OreAsMaterial
        if isObject(asset) then
            local ok,n=pcall(function() return asset.Name:ToString() end)
            if ok and n and tostring(n)~="" then info.type=tostring(n) end
            if not info.type then
                local ok2,an=pcall(function() return asset:GetName() end)
                if ok2 and an then info.type=TYPE_NAMES[tostring(an)] or tostring(an) end
            end
        end
        return info
    end
    local function tableRowNames()
        local dt=StaticFindObject("/Game/AGCMC/OreAndGem/DT_MineralMaterial.DT_MineralMaterial")
        local lib=StaticFindObject("/Script/Engine.Default__DataTableFunctionLibrary")
        if not (isObject(dt) and isObject(lib)) then return end
        local out={}
        local ok=pcall(function() lib:GetDataTableRowNames(dt,out) end)
        if ok and type(out)=="table" then return out end
    end
    local function buildCatalog(p)
        local cat={byName={},byRow={},list={}}
        local rows=tableRowNames()
        local total=rows and #rows or 0
        dlog("catalog rows="..tostring(total))
        for i=0,total-1 do
            local outName,mat={},{}
            local ok=pcall(function() p.names:GetMineralMaterialByIndex(i,p.controller,outName,mat) end)
            if ok then
                local info=materialInfo(p,mat)
                if info then
                    local row=fnameToText(outName and outName.Name)
                    if not row and rows then row=fnameToText(rows[i+1]) end
                    if row then cat.byRow[row]=info end
                    cat.byName[info.name]=info
                    cat.list[#cat.list+1]=info
                end
                if i==0 then
                    local keys={}
                    if type(mat)=="table" then for k in pairs(mat) do keys[#keys+1]=tostring(k) end end
                    dlog("row0 outName="..tostring(outName and outName.Name).." matkeys="..table.concat(keys,","))
                end
            elseif i==0 then
                dlog("row0 call failed")
            end
        end
        dlog("catalog built="..#cat.list)
        return cat
    end
    local function findByText(p,text)
        local cat=p.catalog
        if not cat or not text or text=="" then return end
        local hit=cat.byName[text] or cat.byRow[text]
        if hit then return hit end
        for _,info in ipairs(cat.list) do
            if info.name and (text:find(info.name,1,true) or info.name:find(text,1,true)) then return info end
        end
    end
    local function materialByRow(p,row)
        if not row or row=="" then return end
        p.mats=p.mats or {}
        local cached=p.mats[row]
        if cached~=nil then return cached or nil end
        local result
        local out={}
        local ok=pcall(function() p.names:GetIndexFromMaterialName(FName(row),p.controller,out) end)
        local idx=ok and (out["Material Index"] or out.MaterialIndex or out.Material_Index or out[1]) or nil
        if idx then
            local outName,mat={},{}
            local ok2=pcall(function() p.names:GetMineralMaterialByIndex(idx,p.controller,outName,mat) end)
            if ok2 then result=materialInfo(p,mat) end
        end
        p.mats[row]=result or false
        return result
    end
    local function readStone(p,z)
        local name,index,material,dmg,quality={},{},{},{},{}
        z:GetMajorMineral(name,index,material)
        -- A stored gem can have a valid main material but no identification
        -- entry yet. Use the same main material for the menu and the frames.
        local display=textOf(material.MineralName)
        if not display then return end
        local info=findByText(p,display) or materialInfo(p,material)
        z:GetDamagedRatio(dmg)
        z:GetMajorMaterialDominantMineralQuality(quality)
        return {name=display,rank=material.GemRank,
            damage=percent(dmg.Value),raw=dmg.Value,
            quality=quality.MineralQuality,ore=z,
            kindColor=info and info.color,kindTexture=info and info.texture,mtype=info and info.type}
    end
    local function readGem(p,item)
        local t={}
        item[detailsKey]:ForEach(function(k,v)
            t[k:get():ToString()]=v:get():ToString()
        end)
        local r={}
        p.names:GetSimpleGemNameFromItemData(item,p.controller,r)
        local raw=tonumber(t.DamageRatio)
        local name=r.Name and r.Name:ToString() or t.MineralRowName or ""
        local info=findByText(p,name)
            or (t.MineralRowName and findByText(p,t.MineralRowName))
            or (t.MineralRowName and materialByRow(p,t.MineralRowName))
        return {name=name,damage=percent(raw),raw=raw,
            quality=tonumber(t.MineralQuality),score=tonumber(t.FacetScore),
            kindColor=info and info.color,kindTexture=info and info.texture,mtype=info and info.type}
    end
    local function matches(f,a)
        if f.kind and a.name~=f.kind then return false end
        if f.type and a.mtype~=f.type then return false end
        if f.damage and (not a.damage or a.damage>f.damage or (f.exact and a.raw~=0)) then return false end
        if f.min and (not a.damage or a.damage<f.min) then return false end
        if f.qmin and (not a.quality or a.quality<f.qmin) then return false end
        if f.qmax and (not a.quality or a.quality>f.qmax) then return false end
        if f.rankMin and (not a.rank or a.rank<f.rankMin) then return false end
        if f.rankMax and (not a.rank or a.rank>f.rankMax) then return false end
        if f.score and (not a.score or a.score<f.score) then return false end
        return true
    end

    local function stretch(slot,l,t,r,b)
        slot:SetAnchors({Minimum={X=0,Y=0},Maximum={X=1,Y=1}})
        slot:SetOffsets({Left=l,Top=t,Right=r,Bottom=b})
    end
    -- Stretch each edge relative to its parent. A separate red inset leaves
    -- space for the merchant/quest rim around the outside of the same cell.
    local function outline(parent,list)
        local panel=new("CanvasPanel",parent)
        panel:SetVisibility(3)
        local slot
        if list then
            slot=parent:AddChildToOverlay(panel)
            slot:SetHorizontalAlignment(0)
            slot:SetVerticalAlignment(0)
        else
            slot=parent:AddChildToCanvas(panel)
        end
        local function edgeLine(ax,ay,bx,by,l,t,r,b,c)
            local img=new("Image",panel)
            img:SetVisibility(3)
            img:SetColorAndOpacity(c)
            local s=panel:AddChildToCanvas(img)
            s:SetAnchors({Minimum={X=ax,Y=ay},Maximum={X=bx,Y=by}})
            s:SetOffsets({Left=l,Top=t,Right=r,Bottom=b})
        end
        local function ring(d,w,c)
            edgeLine(0,0,1,0,d,d,d,w,c)
            edgeLine(0,1,1,1,d,-d-w,d,w,c)
            edgeLine(0,0,0,1,d,d+w,w,d+w,c)
            edgeLine(1,0,1,1,-d-w,d+w,w,d+w,c)
        end
        ring(1.5,10,glow1)
        ring(2.5,6,glow2)
        ring(3.5,4,glow3)
        ring(4.5,2.4,glow4)
        ring(5.2,1.2,glow5)
        return {widget=panel,slot=slot}
    end
    local function detach(w)
        if valid(w) and valid(w:GetParent()) then w:RemoveFromParent() end
    end
    local function clearMarks(p)
        for _,frame in pairs(p.rowsById) do detach(frame.widget) end
        p.rowsById={}
        if valid(p.layer) then p.layer:SetVisibility(1) end
        p.lastView=nil
    end
    local function dispose()
        local p=finder
        finder=nil
        if p then
            clearMarks(p)
            detach(p.layer)
            detach(p.bar)
        end
    end
    local function put(p,x,y,w,h,caption,fn,opts)
        -- Match the workbench: never stretch the native decorative skin.
        opts=opts or {}
        local borderColor=opts.border or edge
        local border=rect(p,x,y,w,h,borderColor)
        local base=opts.bg or color(.026,.021,.017)
        local fill=rect(p,x+1,y+1,w-2,h-2,base)
        local icon
        if opts.icon then
            local ok,image=pcall(function()
                local img=new("Image",p.sheet)
                img:SetBrushFromTexture(opts.icon,false)
                img:SetVisibility(3)
                img:SetColorAndOpacity(color(1,1,1,1))
                return img
            end)
            if ok and image then
                icon=image
                place(p,icon,x+8,y+(h-26)/2,26,26)
            end
        end
        local left=icon and 38 or 8
        local pad=opts.padRight or 0
        local title=label(p,x+left,y+(h-26)/2,icon and (w-46-pad) or (w-16-pad),26,caption,opts.text or ivory,2)
        local b=create(p,StaticFindObject(BUTTON),caption)
        b:SetVisibility(0)
        b:SetRenderOpacity(0)
        place(p,b,x,y,w,h)
        local id=address(b)
        p.actions[id]=fn
        p.skins[id]={button=b,title=title,border=border,fill=fill,base=base,
            borderColor=borderColor,hoverBorder=opts.hoverBorder or ivory,
            hoverFill=opts.hoverBg or color(.096,.058,.026),text=opts.text or ivory}
        return b
    end
    local function closeMenu(p)
        if not p.menu then return end
        for _,id in ipairs(p.menu.ids) do p.actions[id]=nil;p.skins[id]=nil end
        detach(p.menu.widget)
        p.menu=nil
    end

    local function describe(p,key,v)
        if v==nil then return "全部" end
        if key=="qmin" or key=="qmax" or key=="quality" then
            return p.names:GetText_MineralQuality(v,p.controller):ToString()
        end
        if key=="rank" then return "R"..v end
        return tostring(v)
    end
    local function showMenu(p,key,page)
        closeMenu(p)
        if not p.list then p.owner:HideHoverInfo() end
        local field=p.fields[key]
        local grid=key=="kind"
        local quality=key=="qmin" or key=="qmax"
        local cols=grid and 5 or quality and 1 or 3
        local perPage=grid and 50 or 18
        local options=field.values
        local pages=math.max(1,math.ceil((#options+1)/perPage))
        page=math.min(pages,math.max(1,page or 1))
        local first=(page-1)*perPage
        local n=math.min(perPage,#options+1-first)
        local cell=grid and 158 or quality and 366 or 122
        local width=cols*cell+16
        local header=grid and 60 or 10
        local height=header+math.ceil(n/cols)*46+10
        local left=grid and -width-10 or 0
        local top=grid and 56 or 56+field.y+46
        local old=p.sheet
        p.sheet=p.bar
        local panel=place(p,new("CanvasPanel",p.bar),left,top,width,height)
        panel.Slot:SetZOrder(10)
        p.sheet=panel
        local menu={widget=panel,key=key,ids={}}
        p.menu=menu
        rect(p,0,0,width,height,black):SetVisibility(0)
        rect(p,0,0,width,1,gold)
        rect(p,0,height-1,width,1,gold)
        local function option(x,y,w,text,fn,opts)
            local b=put(p,x,y,w,42,text,fn,opts)
            menu.ids[#menu.ids+1]=address(b)
            return b
        end
        if grid then
            label(p,14,15,236,28,"宝石种类  ·  "..#options.." 种",ivory)
            if pages>1 then
                option(280,9,105,"上一页",function()showMenu(p,key,(page-2)%pages+1)end)
                label(p,391,15,80,28,page.." / "..pages,muted,2)
                option(477,9,105,"下一页",function()showMenu(p,key,page%pages+1)end)
            end
            option(width-116,9,106,"关闭",function()closeMenu(p)end)
            rect(p,12,55,width-24,1,fine)
        end
        for i=0,n-1 do
            local v=options[first+i] -- index zero clears this condition
            local x=11+(i%cols)*cell
            local y=header+math.floor(i/cols)*46
            local text=describe(p,key,v)
            local opts
            if grid and v~=nil then
                local tint=p.kindTint and p.kindTint[text]
                if tint then
                    opts={bg=tint.bg,text=tint.text,hoverBg=tint.hoverBg,
                        border=tint.border,hoverBorder=tint.hoverBorder,icon=tint.icon}
                end
            end
            option(x,y,cell-6,text,function()
                p.filter[key]=v
                p.dirty=true
                closeMenu(p)
            end,opts)
            if p.filter[key]==v then
                if grid then
                    rect(p,x,y,cell-6,2,ivory)
                    rect(p,x,y+40,cell-6,2,ivory)
                else
                    rect(p,x+6,y+10,3,22,rose)
                end
            end
        end
        p.sheet=old
    end

    local function picker(p,key,caption,options,y)
        local field={values=options,y=y}
        p.fields[key]=field
        label(p,16,y+7,108,27,caption,muted)
        field.button=put(p,126,y,240,42,"全部",function()
            if p.menu and p.menu.key==key then closeMenu(p) else showMenu(p,key) end
        end)
        path(p,{336,y+18,343,y+25,350,y+18},gold,2)
    end

    local function numberBox(p,x,y,hint,suffix)
        local box=new("EditableTextBox",p.sheet)
        local style=box.WidgetStyle
        style.BackgroundColor.SpecifiedColor=color(.045,.034,.03)
        style.BackgroundColor.ColorUseRule=0
        style.TextStyle.Font.Size=16
        box:SetHintText(FText(hint))
        place(p,box,x,y,75,38)
        if suffix then label(p,x+76,y+5,25,28,suffix,muted,2) end
        return box
    end
    local function readRange(p)
        local f=p.filter
        local low,high=p.low:GetText():ToString(),p.high:GetText():ToString()
        local rlow,rhigh="",""
        if p.rankLow then rlow,rhigh=p.rankLow:GetText():ToString(),p.rankHigh:GetText():ToString() end
        if low==f.lowText and high==f.highText and rlow==f.rankLowText and rhigh==f.rankHighText then return end
        local damageChanged=low~=f.lowText or high~=f.highText
        f.lowText,f.highText,f.rankLowText,f.rankHighText=low,high,rlow,rhigh
        if damageChanged then f.exact=nil end
        local function parse(s,maxValue)
            if s=="" then return nil end
            if not s:match("^%d+$") or tonumber(s)>maxValue then return false end
            return tonumber(s)
        end
        f.min,f.damage=parse(low,100),parse(high,100)
        f.rankMin,f.rankMax=parse(rlow,10),parse(rhigh,10)
        f.rangeError=nil
        if f.min==false or f.damage==false then f.rangeError="请输入 0 到 100 的整数"
        elseif f.min and f.damage and f.min>f.damage then f.rangeError="破损下限不能高于上限" end
        f.rankError=nil
        if f.rankMin==false or f.rankMax==false then f.rankError="宝石等级请输入 0 到 10 的整数"
        elseif f.rankMin and f.rankMax and f.rankMin>f.rankMax then f.rankError="宝石等级下限不能高于上限" end
        p.dirty=true
    end
    local function setRange(p,a,b)
        p.low:SetText(FText(a or ""))
        p.high:SetText(FText(b or ""))
        readRange(p)
    end
    local function reset(p)
        closeMenu(p)
        p.filter={}
        p.low:SetText(FText(""))
        p.high:SetText(FText(""))
        if p.rankLow then
            p.rankLow:SetText(FText(""))
            p.rankHigh:SetText(FText(""))
        end
        readRange(p)
        p.dirty=true
    end
    local function toggle(p)
        closeMenu(p)
        readRange(p)
        p.open=not p.open
        p.started=true
        p.drawer:SetVisibility(p.open and 4 or 1)
        p.dirty=true
    end
    local function buildFinder(p)
        local parent=p.parent
        p.skins={}
        p.actions,p.fields,p.frames,p.rowsById,p.data={},{},{},{},{}
        p.text=StaticFindObject(TEXT)
        p.lib=StaticFindObject('/Script/UMG.Default__WidgetBlueprintLibrary')
        p.names=StaticFindObject('/Game/AGCMC/Misc/FunctionLibraryGCMC.Default__FunctionLibraryGCMC_C')
        p.bar=new("CanvasPanel",parent)
        p.bar:SetVisibility(4)
        local slot=parent:AddChildToCanvas(p.bar)
        slot:SetAnchors({Minimum={X=1,Y=0},Maximum={X=1,Y=0}})
        slot:SetSize({X=382,Y=428})
        slot:SetPosition({X=p.list and -410 or -424,Y=p.list and 18 or 24})
        slot:SetZOrder(96)
        if not p.list then
            p.layer=new("CanvasPanel",parent)
            p.layer:SetVisibility(3)
            local layerSlot=parent:AddChildToCanvas(p.layer)
            stretch(layerSlot,0,0,0,0)
            layerSlot:SetZOrder(1)
        end
        p.sheet=p.bar
        rect(p,0,0,382,52,black):SetVisibility(0)
        rect(p,0,0,3,52,rose)
        p.count=label(p,12,12,166,28,"",rose,2)
        p.toggle=put(p,184,4,192,44,"宝石筛选",function()toggle(p)end)
        p.drawer=place(p,new("CanvasPanel",p.bar),0,56,382,360)
        p.sheet=p.drawer
        rect(p,0,0,382,360,black):SetVisibility(0)
        rect(p,0,0,382,1,gold)
        rect(p,0,359,382,1,gold)
        picker(p,"kind","宝石种类",{},12)
        picker(p,"type","矿物类型",{},62)
        if p.list then
            picker(p,"score","最低切割分",{50,60,70,80,90,100,110,120,130,140,150},112)
        else
            label(p,16,118,108,27,"宝石等级",muted)
            p.rankLow=numberBox(p,126,112,"0")
            label(p,228,118,36,27,"至",muted,2)
            p.rankHigh=numberBox(p,266,112,"10")
        end
        label(p,16,169,82,27,"品质范围",muted)
        p.fields.qmin={values={1,2,3,4,5,6},y=162}
        p.fields.qmax={values={1,2,3,4,5,6},y=162}
        p.fields.qmin.button=put(p,126,162,100,42,"全部",function()
            if p.menu and p.menu.key=="qmin" then closeMenu(p) else showMenu(p,"qmin") end
        end,{padRight=26})
        path(p,{196,180,203,187,210,180},gold,2)
        label(p,228,169,36,27,"至",muted,2)
        p.fields.qmax.button=put(p,266,162,100,42,"全部",function()
            if p.menu and p.menu.key=="qmax" then closeMenu(p) else showMenu(p,"qmax") end
        end,{padRight=26})
        path(p,{336,180,343,187,350,180},gold,2)
        label(p,16,218,108,27,"破损范围",muted)
        p.low=numberBox(p,126,212,"0","%")
        label(p,228,218,36,27,"至",muted,2)
        p.high=numberBox(p,266,212,"100","%")
        rect(p,16,261,350,1,fine)
        p.note=label(p,12,270,358,26,"",rose,2)
        put(p,16,304,110,44,"重置",function()reset(p)end)
        put(p,134,304,114,44,"仅无损",function()
            closeMenu(p);setRange(p,"0","0");p.filter.exact=true;p.dirty=true
        end)
        put(p,256,304,110,44,"收起",function()toggle(p)end)
        p.drawer:SetVisibility(1)
        p.ready=true
        reset(p)
        p.size=0
    end

    -- Same-size swaps and auto-arrange do not necessarily change the item count.
    local function arrangement(manager)
        local items=manager.PlacedItems
        local key={}
        for i=1,#items do
            local it=items[i]
            local pt=it.position
            key[i]=table.concat({it.Guid.A,it.Guid.B,it.Guid.C,it.Guid.D,pt.X,pt.Y,it.RotationSteps},":")
        end
        return table.concat(key,";")
    end
    local function collect(p)
        if not p.catalog then p.catalog=buildCatalog(p) end
        local data,kinds,types={},{},{}
        local function add(record,id)
            if not record then return end
            record.id=id
            data[#data+1]=record
            if record.name~="" then kinds[record.name]=true end
            if record.mtype and record.mtype~="" then types[record.mtype]=true end
        end
        if p.list then
            local items=p.owner.SortedItemArray
            local order={}
            for i=1,#items do
                local item=items[i]
                local id=itemGuid(item)
                order[i]=id or "-"
                if id then
                    local a=p.memo[id]
                    if not a then a=readGem(p,item);p.memo[id]=a end
                    add(a,id)
                end
            end
            local signature=table.concat(order,",")
            if p.loaded and signature==p.order then return end
            p.order=signature
            p.size=#items
        else
            local wrapped={}
            p.owner:GatherViewedOres(false,wrapped)
            for _,entry in ipairs(wrapped) do
                local z=entry:get()
                if valid(z) and z.InStorage and address(z.CurrentStorageMgr)==p.room then
                    add(readStone(p,z),address(z))
                end
            end
            p.size=#p.manager.PlacedItems
            p.order=arrangement(p.manager)
            p.settle=p.ticks+9
            p.retry=#data<p.size and (p.ticks+(p.ticks<30 and 5 or 30)) or nil
        end
        local options,typeOptions={},{}
        for name in pairs(kinds) do options[#options+1]=name end
        for name in pairs(types) do typeOptions[#typeOptions+1]=name end
        table.sort(options)
        table.sort(typeOptions)
        local tints={}
        for _,record in ipairs(data) do
            if record.name~="" and record.kindColor and not tints[record.name] then
                local t=gemTint(record.kindColor)
                if t then t.icon=record.kindTexture tints[record.name]=t end
            end
        end
        if p.menu and p.menu.key=="kind" and table.concat(options,"/")~=table.concat(p.fields.kind.values,"/") then
            closeMenu(p)
        end
        if p.menu and p.menu.key=="type" and table.concat(typeOptions,"/")~=table.concat(p.fields.type.values,"/") then
            closeMenu(p)
        end
        p.fields.kind.values=options
        p.fields.type.values=typeOptions
        p.kindTint=tints
        p.data,p.loaded,p.dirty=data,true,true
        if DEBUG and not p.debugged then
            p.debugged=true
            local lines={"catalog="..#(p.catalog and p.catalog.list or {}).." data="..#data
                .." kinds="..#options.." types="..#typeOptions}
            for i=1,math.min(#(p.catalog and p.catalog.list or {}),5) do
                local inf=p.catalog.list[i]
                lines[#lines+1]=string.format("  mat %s type=%s col=%s tex=%s",
                    tostring(inf.name),tostring(inf.type),
                    tostring(inf.color and inf.color.R),tostring(inf.texture))
            end
            for i=1,math.min(#data,5) do
                local d=data[i]
                lines[#lines+1]=string.format("  rec %s mtype=%s col=%s tex=%s rank=%s",
                    tostring(d.name),tostring(d.mtype),
                    tostring(d.kindColor and d.kindColor.R),tostring(d.kindTexture),tostring(d.rank))
            end
            dlog(table.concat(lines,"\n"))
        end
    end
    local function apply(p)
        local f=p.filter
        local qerr=(f.qmin and f.qmax and f.qmin>f.qmax) and "品质下限不能高于上限" or nil
        f.error=f.rangeError or f.rankError or qerr
        local active=not f.error and (f.kind or f.type or f.min or f.damage or
            f.qmin or f.qmax or f.rankMin or f.rankMax or f.score)
        p.hits,p.byId={},{}
        p.active=active
        if active then
            for _,record in ipairs(p.data) do
                if matches(f,record) then
                    p.hits[#p.hits+1]=record
                    p.byId[record.id]=true
                end
            end
        end
        for key,field in pairs(p.fields) do
            local desc=describe(p,key,f[key])
            if field.caption~=desc then
                field.button.Text=FText(desc)
                local skin=p.skins[address(field.button)]
                local tint=ivory
                if key=="kind" and skin then
                    local gem=f.kind and p.kindTint and p.kindTint[f.kind]
                    local bg=gem and gem.bg or color(.026,.021,.017)
                    local hover=gem and gem.hoverBg or color(.096,.058,.026)
                    local border=gem and gem.border or edge
                    skin.base,skin.hoverFill,skin.borderColor=bg,hover,border
                    skin.text=gem and gem.text or ivory
                    skin.fill:SetColorAndOpacity(skin.hover and hover or bg)
                    skin.border:SetColorAndOpacity(skin.hover and ivory or border)
                    tint=skin.text
                end
                if skin then change(skin.title,desc,tint) end
                field.caption=desc
            end
        end
        local count=#p.hits
        local hint=f.error or (not active and "选择条件后，仅标记匹配项" or
            ((f.exact and "无损 " or "命中 ")..count.."  /  当前"..(p.list and "列表 " or "仓库 ")..p.size))
        change(p.note,hint,(active or f.error) and rose or muted)
        change(p.count,f.error and "范围有误" or active and (count.." / "..p.size) or "未筛选",active and rose or muted)
        p.dirty,p.lastView=false,nil
        if count==0 then clearMarks(p) end
    end
    local function rows(p)
        -- ListView recycles entry widgets on scroll. Key by row, then
        -- validate its current item GUID, not the original visible index.
        local seen={}
        for _,entry in ipairs(p.owner.ListView_Inventory_0:GetDisplayedEntryWidgets()) do
            local row=entry:get()
            if valid(row) and p.byId[itemGuid(row.ItemData)] then
                local parent=row.WBP_Button:GetParent()
                local id=address(parent)
                if id then
                    seen[id]=true
                    local old=p.rowsById[id]
                    if not old or not valid(old.widget) then p.rowsById[id]=outline(parent,true) end
                end
            end
        end
        for id,frame in pairs(p.rowsById) do
            if not seen[id] then detach(frame.widget);p.rowsById[id]=nil end
        end
    end
    local function paintStones(p)
        local pc,st=p.controller,p.owner
        local size=p.layout:GetViewportSize(pc)
        local scale=p.layout:GetViewportScale(pc)
        if size.X<=0 or scale<=0 then return end
        local base={}
        pc:ProjectWorldLocationToScreen(st.Position_BottomLeft,base,false)
        if not base.X then return end
        local zoom=st.Camera.OrthoWidth
        if zoom<=0 then return end
        local key=table.concat({zoom,size.X,size.Y,scale},":")
        if key==p.lastView and p.ticks~=p.settle and (not p.repaint or p.ticks<p.repaint) then
            -- Orthographic pan is a uniform translation for every cell.
            local dx,dy=(base.X-p.baseX)/scale,(base.Y-p.baseY)/scale
            if dx~=p.dx or dy~=p.dy then
                p.layer:SetRenderTranslation({X=dx,Y=dy})
                p.dx,p.dy=dx,dy
            end
            return
        end
        p.baseX,p.baseY,p.dx,p.dy=base.X,base.Y,0,0
        p.layer:SetRenderTranslation({X=0,Y=0})
        local units=size.X/zoom/scale
        local used=0
        for _,rec in ipairs(p.hits) do
            local z=rec.ore
            if valid(z) and address(z.CurrentStorageMgr)==p.room and valid(z.StoragePlane) then
                local plane=z.StoragePlane
                local center={}
                if plane:IsVisible() and pc:ProjectWorldLocationToScreen(plane:K2_GetComponentLocation(),center,false) then
                    local factor=plane:K2_GetComponentScale()
                    local w,h=math.abs(factor.X)*100*units,math.abs(factor.Y)*100*units
                    local x,y=center.X/scale-w/2,center.Y/scale-h/2
                    if w>0 and h>0 then
                        used=used+1
                        local frame=p.frames[used] or outline(p.layer,false)
                        p.frames[used]=frame
                        frame.slot:SetPosition({X=x,Y=y})
                        frame.slot:SetSize({X=w,Y=h})
                        frame.widget:SetVisibility(3)
                    end
                end
            end
        end
        for i=used+1,#p.frames do p.frames[i].widget:SetVisibility(1) end
        p.layer:SetVisibility(3)
        -- Native storage can finish moving planes after the room already switched.
        p.repaint=used<#p.hits and p.ticks+3 or nil
        p.lastView=key
    end
    local function context(pc)
        if valid(pc.WBP_CharacterWindow) and pc.WBP_CharacterWindow:IsInViewport() then
            local page=pc.WBP_CharacterWindow.Page_Inventory
            if valid(page) and page.CurrentItemType==3 and page:IsVisible() and valid(page:GetParent()) then
                local host=page:GetParent()
                local switch=host:GetParent()
                if valid(switch) and address(switch:GetActiveWidget())==address(host) then
                    return page,page.WidgetTree.RootWidget
                end
            end
            return
        end
        local st=pc:GetViewTarget()
        local cls=StaticFindObject("/Game/AGCMC/OreAndGem/OreStorage/BP_OreStorage.BP_OreStorage_C")
        if valid(st) and valid(cls) and st:IsA(cls) and valid(st.StorageMgr) then
            local room=st.StorageMgr:GetViewedStorage()
            if not valid(room) then return end
            local ui=st.WBP_Storage
            if valid(ui) and ui:IsInViewport() and ui:IsVisible() and ui.InShowState
                and valid(ui.CanvasPanel_Main) and valid(ui.WidgetSwitcher_0)
                and address(ui.WidgetSwitcher_0:GetActiveWidget())==address(ui.CanvasPanel_Main) then
                return st,ui.CanvasPanel_Main,room
            end
            local resident=first("UI_Resident_C")
            if valid(resident) then return st,resident.WidgetTree.RootWidget,room end
        end
    end
    -- Hide old markers synchronously, before the native page changes. The
    -- polling check below also handles changes that bypass SwitchRoom.
    local function hookRooms()
        if hooks.rooms then return end
        local path="/Script/GCMC.OreStoragePages:SwitchRoom"
        if not valid(StaticFindObject(path)) then return end
        local ok,id=pcall(RegisterHook,path,function()
            local p=finder
            if p and not p.list and p.started then
                p.switching=true
                guarded(function()
                    clearMarks(p)
                    closeMenu(p)
                    change(p.count,"…",muted)
                    change(p.note,"正在切换仓库",muted)
                end)
            end
        end,function()
            local p=finder
            if p and not p.list then p.switching,p.changed=false,true end
        end)
        if ok then hooks.rooms=id end
    end
    local function updateFinder()
        local pc=first("BP_GCMCPlayerController_C")
        if not pc then dispose();return end
        local owner,parent,room=context(pc)
        if not valid(parent) then dispose();return end
        local p=finder
        if not p or address(p.parent)~=address(parent) or not valid(p.bar) or address(p.owner)~=address(owner) then
            local restore=p and address(p.owner)==address(owner) and p.started and p.filter
            local open=restore and p.open
            dispose()
            p={controller=pc,owner=owner,parent=parent,list=room==nil,room=address(room),manager=room,
                memo={},ticks=0,layout=StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")}
            finder=p
            buildFinder(p)
            if restore then
                p.filter,p.started=restore,true
                if p.rankLow then
                    p.rankLow:SetText(FText(restore.rankLowText or ""))
                    p.rankHigh:SetText(FText(restore.rankHighText or ""))
                end
                setRange(p,restore.lowText,restore.highText)
                if open then toggle(p) end
            end
        end
        for _,skin in pairs(p.skins) do
            local hover=skin.button:IsHovered()
            if hover~=skin.hover then
                skin.hover=hover
                skin.border:SetColorAndOpacity(hover and (skin.hoverBorder or ivory) or (skin.borderColor or edge))
                skin.fill:SetColorAndOpacity(hover and (skin.hoverFill or color(.096,.058,.026)) or skin.base)
            end
        end
        if p.switching then return end
        if p.changed or p.room~=address(room) then
            closeMenu(p)
            clearMarks(p)
            p.changed,p.retry,p.repaint=nil,nil,nil
            p.room,p.manager,p.loaded,p.hits,p.data=address(room),room,false,{},{}
            p.ticks=0
        end
        if not p.list then hookRooms() end
        if not p.started then
            if p.dirty then apply(p) end
            return
        end
        if p.open then
            readRange(p)
            if p.menu and not p.list and #owner.HoverInforms>0 then owner:HideHoverInfo() end
        end
        if not p.open and not p.dirty and p.loaded and not p.active then return end
        p.ticks=p.ticks+1
        local n=p.list and #owner.SortedItemArray or #room.PlacedItems
        if not p.list and (room.bIsDragging or owner.InDrag) then
            p.layer:SetVisibility(1)
            p.lastView,p.moved=nil,true
            return
        end
        if not p.loaded or n~=p.size or p.moved or (p.retry and p.ticks>=p.retry) or
            (p.ticks%10==0 and (p.list or p.order~=arrangement(room))) then
            p.moved=false
            collect(p)
        end
        if p.dirty then apply(p) end
        if #p.hits==0 then return end
        if p.list then rows(p) else
            paintStones(p)
        end
    end
    finderClick=function(button)
        local p=finder
        local fn=p and valid(p.bar) and p.actions[address(button)]
        if fn then fn();return true end
    end
    LoopInGameThreadWithDelay(65,function()
        guarded(updateFinder)
        return false
    end)

    log("Workbench UI 1.3.0 loaded")
end
-- AbyssProbe Workbench UI 1.3.0 END

local function click(button, route)
    if finderClick and valid(button) and finderClick(button) then return end
    local panel = state.panel
    if not panel or panel.closing or panel.opacity < 0.5 or not valid(button) then return end
    local dismiss = address(button) == address(panel.dismiss)
    if not dismiss and address(button) ~= address(panel.confirm) then return end
    panel.pressed, panel.pendingClick, panel.benchPress = nil, nil, nil
    if not button:GetIsEnabled() or (not dismiss and panel.busy) then return end
    log((route or "native") .. (dismiss and " dismiss " or " confirm ") .. panel.request.name)
    if dismiss then
        closePanel(panel)
        return
    end

    local bench = activeBench()
    if address(bench) ~= state.bench then
        closePanel(panel)
        return
    end
    local offer = quote(panel.request, bench)
    if not offer then
        closePanel(panel)
        return
    end
    if offer.reason then
        setOffer(panel, offer)
        return
    end
    panel.busy = true
    panel.confirm:SetIsEnabled(false)
    local ok, success, message, retryable = pcall(perform, panel.request, offer)
    if ok and success then
        log((panel.request.recipe and "crafted " or "repaired ") .. panel.request.name)
        closePanel(panel)
        if panel.request.field then
            waiting[panel.request.key]=nil
            reload(panel.request)
        end
        if not panel.request.recipe and address(bench["Current Tool"]) == address(panel.request.tool) then
            bench.WBP_Workbench:UpdateToolDurability(panel.request.tool["Item Data"])
        end
    else
        if not ok then log(success) end
        -- Only unlock retries if we know the native transaction never started.
        panel.busy = not retryable
        offer.reason = message or "请关闭并核对背包和耐久"
        setOffer(panel, offer)
    end
end

-- A tool can own the mouse capture. Track press/release independently of
-- OnClicked, but never start a transaction on mouse-down or on drag-in.
local function arm(panel, button)
    if not button or not button:GetIsEnabled() then return end
    if panel.busy and button == panel.confirm then return end
    panel.pressed = button
end

local function onPress(button)
    local p = state.panel
    if not p or not p.styled or p.closing or p.opacity < 0.5 then return end
    local id = address(button)
    if id and id == address(p.dismiss) then arm(p, p.dismiss)
    elseif id and id == address(p.confirm) then arm(p, p.confirm) end
end

local function pointerTarget(p, pc)
    if p.dismiss.Button:IsHovered() then return p.dismiss, true end
    if p.confirm.Button:IsHovered() then return p.confirm, true end
    -- In tool capture mode Slate may report no hover at all. Use the same
    -- bounds for input blocking and button selection, including the footer.
    if not p.root:IsHovered() then
        local bench = pc:GetViewTarget()
        if not valid(bench) or address(bench) ~= state.bench or not bench:IsToolInputActive() then return end
    end
    local x, y = {}, {}
    if not pc:GetMousePosition(x, y) then return end
    local layout = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    local size = layout:GetViewportSize(pc)
    return p:hitTest(x.LocationX, y.LocationY, size.X, size.Y, layout:GetViewportScale(pc))
end

-- The controller dispatches Released BEFORE Clicked. Claim the workbench
-- here even for a click shorter than a polling interval. Don't close the
-- panel or release the hover flag until the subsequent Clicked has passed.
local function workbenchPointer(bench, down)
    local p = state.panel
    if not p or not p.styled or p.closing or address(bench) ~= state.bench
        or not valid(p.root) or not valid(p.controller) or not valid(p.request.tool) then return end
    local target, over = pointerTarget(p, p.controller)
    if over or p.benchPress then blockTool(p, true) end
    if down then
        p.benchPress = over
        p.pressed = nil
        if p.opacity >= 0.5 then arm(p, target) end
    else
        if target and target == p.pressed then p.pendingClick = target end
        p.benchPress, p.pressed = nil, nil
    end
end

local function pollPointer(p)
    local pc = p.controller
    if not valid(pc) or not valid(p.request.tool) then
        p.pressed = nil
        blockTool(p, false)
        return
    end
    local target, over = pointerTarget(p, pc)
    p.mouseKey = p.mouseKey or {KeyName=FName("LeftMouseButton")}
    local down = p.dismiss.Button:IsPressed() or p.confirm.Button:IsPressed()
        or pc:IsInputKeyDown(p.mouseKey)
    blockTool(p, over or (p.benchPress and (down or pc.LMBPressed)))
    p:paint(target, down)
    local previous = p.down
    p.down = down
    if p.pendingClick then
        local button = p.pendingClick
        p.pendingClick = nil
        click(button, "workbench")
        return
    end
    if p.benchPress and pc.LMBPressed then return end
    p.benchPress = nil
    if p.opacity < 0.5 then p.pressed = nil; return end
    if down then
        if previous == false and not p.pressed then arm(p, target) end
    elseif p.pressed then
        local button = p.pressed
        p.pressed = nil
        if target == button then click(button, "release") end
    end
end

local function installHook(key, path, callback)
    if hooks[key] or not valid(StaticFindObject(path)) then return end
    local ok, id = pcall(RegisterHook, path, function(context)
        guarded(function() callback(context:get()) end)
    end)
    if ok then hooks[key] = id end
end

local function onConsumption(tool)
    if not state.bench then return end
    local bench = activeBench()
    if address(bench) ~= state.bench then return end
    local id = address(tool)
    local before = id and state.seen[id]
    if not id then return end
    local current = snapshot(tool, bench)
    if current and before and before.remaining and before.remaining > 0 and current.guid == before.guid then
        -- The sprayer can eject the cartridge before its stored Volume reaches zero.
        local ejected = valid(before.socket) and not valid(current.socket)
        if ejected or (current.remaining and current.remaining <= 0) then enqueue(before) end
    end
    state.seen[id] = current
end

-- Remember depleted tools during this game session. Ore-based refills
-- require player selection at the crafting station. Never choose their ore.
local function retryStock(current)
    local req=waiting[current.guid]
    if not req then return end
    if not valid(req.target) or address(req.pda)~=address(current.pda)
        or current.field~=req.field or (valid(current.socket) and
        (address(current.socket)~=address(req.target) or (current.remaining or 0)>0)) then
        waiting[current.guid]=nil
        return
    end
    req.wait=(req.wait or 0)-1
    if req.wait>0 and address(req.bench)==address(current.bench) then return end
    req.tool,req.bench,req.wait=current.tool,current.bench,7
    if reload(req) then waiting[current.guid]=nil end
end

local function scan()
    installHook("click", BUTTON .. ":" .. CLICK, click)
    installHook("press", BUTTON .. ":" .. PRESS, onPress)
    installHook("benchDown", BENCH .. ":OnLMBPressed_Event", function(b) workbenchPointer(b, true) end)
    installHook("benchUp", BENCH .. ":OnLMBReleased_Event", function(b) workbenchPointer(b, false) end)
    installHook("counterDown", COUNTER .. ":OnLMBPressed_Event", function(b) workbenchPointer(b,true) end)
    installHook("counterUp", COUNTER .. ":OnLMBReleased_Event", function(b) workbenchPointer(b,false) end)
    installHook("wear", TOOL .. ":ModifyDurability", onConsumption)
    installHook("volume", SPRAYER .. ":ModifyVolume", onConsumption)
    local bench, controller = activeBench()
    local benchAddress = address(bench)
    if benchAddress ~= state.bench then
        state.seen, state.queue, state.bench, state.held = {}, {}, benchAddress, nil
        if state.panel then closePanel(state.panel) end
    end
    if not bench then
        if next(waiting) and not first("BP_GCMCPlayerController_C") then waiting={} end
        return
    end

    local seen = {}
    for _, tool in ipairs(FindAllOf("BP_Tool_C") or {}) do
        local current = snapshot(tool, bench)
        if current then
            local id = address(tool)
            seen[id] = current
            if current.field and waiting[current.guid] and not (state.panel and state.panel.busy) then retryStock(current) end
            local before = state.seen[id]
            if before and before.guid == current.guid and before.remaining and before.remaining > 0
                and ((current.remaining and current.remaining<=0 and address(before.socket)==address(current.socket))
                    or (before.field and valid(before.socket) and not valid(current.socket))) then
                enqueue(before)
            end
        end
    end
    state.seen = seen
    -- A tool can already be broken when picked up. Remember the selection
    -- even after dismissal so it only prompts again on the next pickup.
    local held = not reception(bench) and seen[address(bench["Current Tool"])]
    if not held then
        state.held = nil
    elseif held.remaining ~= nil and held.guid ~= state.held then
        state.held = held.guid
        if held.remaining == 0 and not held.isSprayer and not valid(held.socket) and held.pda.CanRepair then
            enqueue(held)
        end
    end
    local panel = state.panel
    if panel and not panel.closing then
        panel.ticks = (panel.ticks or 0) + 1
        if not stillDepleted(panel.request, bench) then
            closePanel(panel)
        elseif not panel.busy and panel.ticks >= 5 then
            panel.ticks = 0
            local offer = quote(panel.request, bench)
            if offer then setOffer(panel, offer) else closePanel(panel) end
        end
    end
    if state.panel then return end

    while #state.queue > 0 do
        local request = state.queue[1]
        if request.field and not request.searched then
            request.searched=true
            if reload(request) then table.remove(state.queue,1);return end
            waiting[request.key]=request
            request.wait=7
        end
        local offer
        if not request.field or request.recipe then offer=quote(request,bench) end
        if offer and not showPanel(request, offer, controller) then return end
        table.remove(state.queue, 1)
        if offer then return end
    end
end

LoopInGameThreadWithDelay(150, function()
    guarded(scan)
    return false
end)

LoopInGameThreadWithDelay(25, function()
    guarded(function()
        local panel = state.panel
        if not panel then return end
        if not valid(panel.root) then
            removePanel()
            return
        end
        if panel.styled and not panel.closing then guarded(function() pollPointer(panel) end) end
        local target = panel.closing and 0 or 1
        if target == panel.opacity then
            if panel.closing then removePanel() end
            return
        end
        panel.opacity = panel.closing and math.max(0, panel.opacity - 0.18)
            or math.min(1, panel.opacity + 0.18)
        panel.root:SetRenderOpacity(panel.opacity)
        if panel.closing and panel.opacity == 0 then removePanel() end
    end)
    return false
end)

log("workbench repair and consumables loaded")
