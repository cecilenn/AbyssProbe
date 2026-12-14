-- AbyssProbe 1.1.2 for ABYSSAL LAPIDARY 1.0.5 / UE4SS 4.0.0.
local ITEM = {
    data = "Data_17_B034672D4F65A1A6CEF7DFB95097F2B0",
    num = "Num_18_9A541F8F48D46343BB1898BF747E488D",
    guid = "GUID_44_CF0465C64EEA089B43C7A499DA43F817",
    sockets = "SocketItems_50_AD0CA00F4EB6DA0473F400BC44BAF154",
}
local TOOL = "/Game/AGCMC/OreAndGem/Workbench/Tool/BP_Tool.BP_Tool_C"
local SPRAYER = "/Game/AGCMC/OreAndGem/Workbench/Tool/LiquidSpray/BP_Tool_Sprayer.BP_Tool_Sprayer_C"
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

local function activeBench()
    local controller = first("BP_GCMCPlayerController_C")
    if not controller then return nil end
    local bench = controller:GetViewTarget()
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
    if not suffix or not (suffix == "SawBlade" or suffix:match("^SawBlade_") or suffix:match("^SprayCan_")) then
        return nil
    end
    local name = "Misc_ConsumableBlueprint_" .. suffix
    local recipe = StaticFindObject(RECIPE_DIR .. name .. "." .. name)
    if valid(recipe) and address(recipe.CraftTool) == address(consumable) then return recipe end
end

local function snapshot(tool, bench)
    if not valid(tool) or tool.IsPhantom or address(tool.BPWorkbench) ~= address(bench) then
        return nil
    end
    local item = tool["Item Data"]
    local pda = item[ITEM.data]
    local guid = itemGuid(item)
    if not valid(pda) or not guid then return nil end
    local sprayerClass = StaticFindObject(SPRAYER)
    local isSprayer = valid(sprayerClass) and tool:IsA(sprayerClass)
    local remaining
    if isSprayer then
        local volume = {}
        tool:GetCurrentVolume(volume, volume, volume)
        if volume.MaxVolume > 0 then remaining = volume.Volume end
    else
        remaining = getDurability(tool)
    end
    return {
        tool = tool, guid = guid, pda = pda, socket = socketItem(item),
        remaining = remaining, isSprayer = isSprayer,
    }
end

local function enqueue(before)
    local recipe = recipeFor(before.socket)
    if not recipe and (before.isSprayer or valid(before.socket) or not before.pda.CanRepair) then return end

    local key = before.guid
    if (state.panel and state.panel.request.key == key and not state.panel.closing) then return end
    for _, pending in ipairs(state.queue) do
        if pending.key == key then return end
    end
    local target = recipe and recipe.CraftTool or before.pda
    local held = before.tool.BPWorkbench["Current Tool"]
    state.queue[#state.queue + 1] = {
        key = key, tool = before.tool, pda = before.pda, recipe = recipe, target = target,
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
    if recipe and (recipe.CraftOutputCount ~= 1 or recipe.ConsumeBlueprintOnCraft or valid(recipe.OreRecipe)) then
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

    local before = itemCount(offer.character, request.target)
    local oldCount, oldRecipe, oldPayment = station.BatchCount, station.BatchRecipe, station.BatchPaymentOK
    station.BatchCount = 1
    station.BatchRecipe = recipe
    local ok, errorMessage = pcall(function() station:CommitBatchCraft() end)
    local paid = station.BatchPaymentOK
    station.BatchCount, station.BatchRecipe, station.BatchPaymentOK = oldCount, oldRecipe, oldPayment
    -- CommitBatchCraft rolls back debited materials on a declined payment.
    if ok then station.BatchPaidMaterials:Empty() end
    if not ok then log(errorMessage) end
    if ok and paid and itemCount(offer.character, request.target) == before + 1 then return true end
    return nil, "未能确认制作结果"
end

-- SetUseBlocked stops wear, but placement checks bToolUIHovered separately.
-- Leave hover set by other widgets alone.
local function blockTool(panel, over)
    local handler = panel.blockedHandler
    if over then
        if not valid(handler) then
            local bench = panel.request.tool.BPWorkbench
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

-- AbyssProbe Workbench UI 1.1.2 BEGIN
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
            p.hint = "成品放入背包，需手动装配"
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
                log("UI 1.1.2 panel " .. request.name)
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
    log("Workbench UI 1.1.2 loaded")
end
-- AbyssProbe Workbench UI 1.1.2 END

local function click(button, route)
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

local function scan()
    installHook("click", BUTTON .. ":" .. CLICK, click)
    installHook("press", BUTTON .. ":" .. PRESS, onPress)
    installHook("benchDown", BENCH .. ":OnLMBPressed_Event", function(b) workbenchPointer(b, true) end)
    installHook("benchUp", BENCH .. ":OnLMBReleased_Event", function(b) workbenchPointer(b, false) end)
    installHook("wear", TOOL .. ":ModifyDurability", onConsumption)
    installHook("volume", SPRAYER .. ":ModifyVolume", onConsumption)
    local bench, controller = activeBench()
    local benchAddress = address(bench)
    if benchAddress ~= state.bench then
        state.seen, state.queue, state.bench, state.held = {}, {}, benchAddress, nil
        if state.panel then closePanel(state.panel) end
    end
    if not bench then return end

    local seen = {}
    for _, tool in ipairs(FindAllOf("BP_Tool_C") or {}) do
        local current = snapshot(tool, bench)
        if current then
            local id = address(tool)
            seen[id] = current
            local before = state.seen[id]
            if before and before.guid == current.guid and before.remaining and before.remaining > 0
                and current.remaining and current.remaining <= 0 and address(before.socket) == address(current.socket) then
                enqueue(before)
            end
        end
    end
    state.seen = seen
    -- A tool can already be broken when picked up. Remember the selection
    -- even after dismissal so it only prompts again on the next pickup.
    local held = seen[address(bench["Current Tool"])]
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
        local offer = quote(request, bench)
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

