require "NPCSquad"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISComboBox"
require "ISUI/ISInventoryPage"
require "ISUI/ISInventoryPaneContextMenu"
require "ISUI/ISLabel"
require "ISUI/ISScrollingListBox"
require "TimedActions/ISTimedActionQueue"
require "TimedActions/ISInventoryTransferAction"
require "TimedActions/ISWearClothing"

local Window = ISCollapsableWindow:derive("NPCSquadInventory")
local Edit = ISBaseTimedAction:derive("NPCSquadInventoryAction")

local function label(key)
    return getText("ContextMenu_NPCSquad_" .. key)
end

local function equipped(actor)
    local items, marks = {}, {}
    local function add(item, mark)
        if not item or marks[item] then return end
        items[#items + 1], marks[item] = item, mark
    end
    local worn = actor:getWornItems()
    for i = 0, worn:size() - 1 do add(worn:get(i):getItem(), "Worn") end
    local primary, secondary = actor:getPrimaryHandItem(), actor:getSecondaryHandItem()
    add(primary, primary == secondary and "BothHands" or "Primary")
    add(secondary, "Secondary")
    return items, marks
end

local function isCompanionContainer(actor, container)
    if container == actor:getInventory() then return true end
    local item = container and container:getContainingItem()
    if not item or item:getContainer() ~= actor:getInventory() then return false end
    local _, marks = equipped(actor)
    return marks[item] ~= nil
end

local function wearLocation(item)
    if item:IsInventoryContainer() or item:hasTag(ItemTag.WEARABLE) then
        local location = item:canBeEquipped()
        if location and location ~= "" then return location end
    end
    if item:IsClothing() or item:getCategory() == "AlarmClock" then
        local location = item:getBodyLocation()
        if location and location ~= "" then return location end
    end
end

local function playerInventory()
    local page = getPlayerInventory(0)
    if page and page:isReallyVisible() and not page.isCollapsed then return page end
end

local function outfit(actor)
    local worn = actor:getWornItems()
    local state = {
        worn = {}, primary = actor:getPrimaryHandItem(), secondary = actor:getSecondaryHandItem(),
        hair = actor:getHumanVisual():getHairModel(),
    }
    for i = 0, worn:size() - 1 do
        local entry = worn:get(i)
        state.worn[entry:getLocation()] = entry:getItem()
    end
    return state
end

local function restoreOutfit(actor, state)
    local worn = actor:getWornItems()
    for i = worn:size() - 1, 0, -1 do
        local entry = worn:get(i)
        if state.worn[entry:getLocation()] ~= entry:getItem() then
            actor:removeWornItem(entry:getItem(), false)
        end
    end
    for location, item in pairs(state.worn) do
        if actor:getWornItem(location) ~= item then actor:setWornItem(location, item, false) end
    end
    if actor:getPrimaryHandItem() ~= state.primary then actor:setPrimaryHandItem(state.primary) end
    if actor:getSecondaryHandItem() ~= state.secondary then actor:setSecondaryHandItem(state.secondary) end
    actor:getHumanVisual():setHairModel(state.hair)
    actor:resetModel()
end

function Window:target()
    if NPCSquad.inventoryWindow ~= self then return end
    local actor = NPCSquad.getInventoryTarget(self.id, self.player)
    if actor == self.actor then return actor end
end

function Edit:check()
    local actor = self.window:target()
    if not actor then return "ActionFailed" end
    local source, item, destination = self.source, self.item, self.destination
    if item:getContainer() ~= source or not source:contains(item) or item:getIsCraftingConsumed() then
        return "ItemMoved"
    end
    local localEdit = self.kind == "wear" or self.kind == "remove"
    local player = self.character
    local sourceIsPlayer = source:isInCharacterInventory(player)
    if localEdit or self.kind == "dress" then
        if self.kind == "remove" then
            if not self.location or actor:getWornItem(self.location) ~= item then return "CannotWear" end
        elseif not self.location or item:isBroken() or actor:getWornItem(self.location) == item then
            return "CannotWear"
        end
    end
    if localEdit then
        if not isCompanionContainer(actor, source) then return "InvalidTransfer" end
    else
        if self.kind == "dress" and not sourceIsPlayer then return "InvalidTransfer" end
        if sourceIsPlayer then
            if not isCompanionContainer(actor, destination) then return "InvalidTransfer" end
        elseif not isCompanionContainer(actor, source) or not destination:isInCharacterInventory(player) then
            return "InvalidTransfer"
        end
    end
    if source ~= destination then
        if not source:isRemoveItemAllowed(item) or not destination:isItemAllowed(item)
            or ItemContainer.chainContainsContainingItem(destination, item:getID())
            or (sourceIsPlayer and item:isFavorite()) then
            return "InvalidTransfer"
        end
        local receiver = localEdit or sourceIsPlayer
        if not destination:hasRoomFor(receiver and actor or player, item) then return "NoRoom" end
    end
end

function Edit:isValid()
    self.reason = self:check()
    return not self.reason
end

local function detach(actor, item)
    actor:removeWornItem(item, false)
    actor:removeFromHands(item)
    actor:removeAttachedItem(item)
    if item:getAttachedSlot() >= 0 then
        item:setAttachedSlot(-1)
        item:setAttachedSlotType(nil)
        item:setAttachedToModel(nil)
    end
end

function Edit:commit()
    local actor, player = self.window.actor, self.character
    local source, destination, item = self.source, self.destination, self.item
    local owner = source:isInCharacterInventory(player) and player or actor
    local before, ownerBefore = outfit(actor), owner == player and outfit(player) or nil
    local ok, committed = pcall(function()
        if source ~= destination then
            source:DoRemoveItem(item)
            destination:AddItem(item)
            if not destination:contains(item) or source:contains(item) then return false end
        end
        if self.kind == "wear" or self.kind == "dress" then
            local wear = ISWearClothing:new(actor, item)
            if not wear:complete() or actor:getWornItem(self.location) ~= item then return false end
        elseif self.kind == "remove" then
            actor:removeWornItem(item, false)
            if actor:getWornItem(self.location) == item then return false end
        end
        if source ~= destination and (owner ~= actor or self.kind == "transfer") then detach(owner, item) end
        return true
    end)
    if not ok or not committed then
        if source ~= destination and destination:contains(item) then destination:DoRemoveItem(item) end
        if not source:contains(item) then source:AddItem(item) end
        restoreOutfit(actor, before)
        if ownerBefore then restoreOutfit(player, ownerBefore) end
        if not ok then print("[NPC Squad] Inventory action failed (" .. tostring(committed) .. ")") end
        self.reason = "ActionFailed"
    end
    source:setDrawDirty(true)
    destination:setDrawDirty(true)
    ISInventoryPage.renderDirty = true
    local page = getPlayerInventory(0)
    if page then page:refreshBackpacks() end
    triggerEvent("OnClothingUpdated", actor)
    if ownerBefore then triggerEvent("OnClothingUpdated", player) end
end

function Edit:perform()
    if self:isValid() then self:commit() end
    self.window.actions[self] = nil
    self.window:report(self.reason)
    ISBaseTimedAction.perform(self)
end

function Edit:stop()
    self.window.actions[self] = nil
    self.window:report(self.reason)
    -- Only advance this action; closing an NPC window must not clear unrelated player actions.
    ISTimedActionQueue.getTimedActionQueue(self.character):onCompleted(self)
end

function Window:report(reason)
    if NPCSquad.inventoryWindow == self then self.feedback:setName(reason and label(reason) or "") end
end

function Window:queueEdit(kind, item, destination)
    local actor = self:target()
    local source = item and item:getContainer()
    if not actor or not source or not destination then return end
    if (kind == "transfer" or kind == "dress") and not playerInventory() then
        self:report("InventoryClosed")
        return
    end
    local action = ISBaseTimedAction.new(Edit, self.player)
    action.window, action.kind, action.item = self, kind, item
    action.source, action.destination = source, destination
    action.location = kind ~= "transfer" and wearLocation(item) or nil
    action.useProgressBar = true
    if not action:isValid() then self:report(action.reason) return end
    if kind == "transfer" then
        action.maxTime = ISInventoryTransferAction:new(self.player, item, source, destination).maxTime
    else
        action.maxTime = ISWearClothing:new(actor, item):getDuration()
    end
    if ISTimedActionQueue.add(action) then
        self.actions[action] = true
        self:report()
        return action
    end
end

function Window:close()
    if NPCSquad.inventoryWindow ~= self then return end
    NPCSquad.inventoryWindow = nil
    self.dragged = nil
    local current
    for action in pairs(self.actions) do
        local queue = ISTimedActionQueue.queues[action.character]
        if queue and queue.current == action then
            current = action
        elseif queue then
            queue:removeFromQueue(action)
        end
    end
    if current then current:forceStop() end
    self.actions = {}
    self:setVisible(false)
    self:removeFromUIManager()
end

function Window:refresh()
    local actor = self:target()
    if not actor then self:close() return end
    local gear, marks = equipped(actor)
    local root = actor:getInventory()
    local containers = { root, false }
    local names = { label("Inventory"), label("Equipment") }
    local same = self.containers ~= nil
    for _, item in ipairs(gear) do
        if item:IsInventoryContainer() and item:getContainer() == root then
            containers[#containers + 1], names[#names + 1] = item:getInventory(), item:getName()
        end
    end
    if same and #self.containers == #containers then
        for i, container in ipairs(containers) do
            if self.containers[i] ~= container or self.containerNames[i] ~= names[i] then same = false break end
        end
    else
        same = false
    end
    if not same then
        local selected = self.containers and self.containers[self.selector.selected]
        self.selector:clear()
        self.selector.selected = 1
        for i, name in ipairs(names) do
            self.selector:addOption(name)
            if containers[i] == selected then self.selector.selected = i end
        end
        self.containers, self.containerNames = containers, names
    end

    local container = self.containers[self.selector.selected]
    local visible = gear
    if container then
        visible = {}
        local items = container:getItems()
        for i = 0, items:size() - 1 do visible[i + 1] = items:get(i) end
    end
    local unchanged = #self.list.items == #visible
    local rows = {}
    for i, item in ipairs(visible) do
        local mark = marks[item]
        local name = item:getName()
        rows[i] = mark and (name .. "  ·  " .. label(mark)) or name
        local previous = self.list.items[i]
        if not previous or previous.item ~= item or previous.text ~= rows[i] then unchanged = false end
    end
    if not unchanged then
        self.list:clear()
        for i, item in ipairs(visible) do self.list:addItem(rows[i], item) end
    end
end

local function listItem(list, x, y)
    if list:isMouseOverScrollBar() then return end
    local row = list.items[list:rowAt(x, y)]
    return row and row.item
end

function Window:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.collapseButton:setVisible(false)
    local y, width = self:titleBarHeight() + 8, self.width - 16
    local height = getTextManager():getFontHeight(UIFont.Small) + 8
    self.selector = ISComboBox:new(8, y, width, height, self, self.refresh)
    self.selector:initialise()
    self:addChild(self.selector)

    local list = ISScrollingListBox:new(8, y + height + 5, width, self.height - y - height * 2 - 16)
    list:initialise()
    list.itemheight = height
    list.drawBorder = true
    self.list = list
    self:addChild(list)
    list.onMouseDown = function(widget, x, rowY)
        local item = listItem(widget, x, rowY)
        self.dragged = playerInventory() and item or nil
        return ISScrollingListBox.onMouseDown(widget, x, rowY)
    end
    list.onMouseUp = function(widget, x, rowY)
        local page = playerInventory()
        local destination = self.containers[self.selector.selected]
        if page and destination and ISMouseDrag.draggingFocus == page.inventoryPane then
            local items = ISInventoryPane.getActualItems(ISMouseDrag.dragging)
            page.inventoryPane:onMouseUp(0, 0)
            for _, item in ipairs(items) do self:queueEdit("transfer", item, destination) end
            return true
        end
        self.dragged = nil
        return ISScrollingListBox.onMouseUp(widget, x, rowY)
    end
    list.onRightMouseUp = function(widget, x, rowY)
        local actor = self:target()
        local item = listItem(widget, x, rowY)
        local location = item and wearLocation(item)
        if not actor or not location then return end
        local worn = actor:getWornItem(location) == item
        local context = ISContextMenu.get(0, getMouseX(), getMouseY())
        context:addOption(label(worn and "Remove" or "Wear"), self, self.queueEdit,
            worn and "remove" or "wear", item, actor:getInventory())
        return true
    end

    self.feedback = ISLabel:new(8, self.height - height, height, "", 1, 0.8, 0.55, 1, UIFont.Small, true)
    self:addChild(self.feedback)
end

function NPCSquad.openInventory(id, player)
    local actor, record = NPCSquad.getInventoryTarget(id, player)
    if not actor then return end
    if NPCSquad.inventoryWindow then NPCSquad.inventoryWindow:close() end
    local width, height = 340, 294
    local x = math.max(0, getCore():getScreenWidth() - width - 24)
    local y = math.max(0, (getCore():getScreenHeight() - height) / 2)
    local window = Window:new(x, y, width, height)
    window.id, window.actor, window.player, window.actions = id, actor, player, {}
    window.resizable = false
    window:setTitle(label("ViewInventory") .. " · " .. (record.name or id))
    NPCSquad.inventoryWindow = window
    window:initialise()
    window:addToUIManager()
    window:refresh()
end

local function dropOnPlayer(destination)
    local window = NPCSquad.inventoryWindow
    local item = window and window.dragged
    if not item then return false end
    window.dragged = nil
    window:queueEdit("transfer", item, destination)
    return true
end

local paneMouseUp = ISInventoryPane.onMouseUp
function ISInventoryPane:onMouseUp(x, y)
    local page = playerInventory()
    if page and self == page.inventoryPane and dropOnPlayer(self.inventory) then return true end
    return paneMouseUp(self, x, y)
end

local backpackMouseUp = ISInventoryPage.onBackpackMouseUp
function ISInventoryPage:onBackpackMouseUp(x, y)
    if self.parent.parent == playerInventory() and dropOnPlayer(self.inventory) then return true end
    return backpackMouseUp(self, x, y)
end

Events.OnFillInventoryObjectContextMenu.Add(function(playerIndex, context, items)
    local window = NPCSquad.inventoryWindow
    local actor = window and window:target()
    if playerIndex ~= 0 or not actor or not playerInventory() or context.test then return end
    local selected = ISInventoryPane.getActualItems(items)
    if #selected ~= 1 then return end
    local item = selected[1]
    local source = item:getContainer()
    if source and source:isInCharacterInventory(window.player) and wearLocation(item) then
        context:addOption(label("Dress"), window, window.queueEdit, "dress", item, actor:getInventory())
    end
end)

Events.OnTick.Add(function()
    local window = NPCSquad.inventoryWindow
    if not window then return end
    if not isMouseButtonDown(0) then
        window.dragged = nil
    elseif window.dragged then
        local page = playerInventory()
        if page then page.collapseCounter = 0 end
    end
    window:refresh()
end)

Events.OnMainMenuEnter.Add(function()
    if NPCSquad.inventoryWindow then NPCSquad.inventoryWindow:close() end
end)
