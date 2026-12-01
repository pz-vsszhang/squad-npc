require "NPCSquadControl"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISComboBox"
require "ISUI/ISLabel"
require "ISUI/ISScrollingListBox"

local Panel = ISCollapsableWindow:derive("NPCSquadPanel")
local font = UIFont.Small
local lineHeight = getTextManager():getFontHeight(font)
local padding = 8
local orderText = {
    stay = "ContextMenu_NPCSquad_Stay",
    follow = "ContextMenu_NPCSquad_Follow",
}
local failureText = {
    invalid_profession = "UI_NPCSquad_InvalidProfession",
    no_square = "UI_NPCSquad_NoSquare",
}

local function drawMember(list, y, item)
    if y + list:getYScroll() + item.height < 0 or y + list:getYScroll() >= list:getHeight() then
        return y + item.height
    end
    local record = item.item
    local statusKey = "UI_NPCSquad_Dead"
    local status = record.state == "alive"
    if status then
        statusKey = NPCSquad.isCompanionLoaded(item.id) and "UI_NPCSquad_Alive" or "UI_NPCSquad_Unloaded"
    end
    local text = getText(statusKey)
    if status and orderText[record.order] then
        text = text .. "  ·  " .. getText(orderText[record.order])
    end
    list:drawRectBorder(0, y, list:getWidth(), item.height, 0.4, 0.35, 0.35, 0.35)
    list:drawText(item.text, padding, y + 3, 1, 1, 1, 1, font)
    list:drawText(item.occupation, padding, y + 3 + lineHeight, 0.8, 0.8, 0.8, 1, font)
    list:drawText(text, padding, y + 3 + lineHeight * 2, 0.8, 0.8, 0.8, 1, font)
    return y + item.height
end

function Panel:refresh()
    local records = NPCSquad.getCompanions()
    if records ~= self.records then
        self.records, self.seen = records, {}
        self.roster:clear()
        self.feedback:setName("")
    end
    if records then
        local newIds = {}
        for id in pairs(records) do
            if not self.seen[id] then table.insert(newIds, id) end
        end
        table.sort(newIds)
        for _, id in ipairs(newIds) do
            local record = records[id]
            local name = record.name or id
            local occupation = self.professionNames[record.professionId] or getText("UI_NPCSquad_UnknownProfession")
            local item = self.roster:addItem(name, record, name .. "  ·  " .. occupation)
            item.id, item.occupation = id, occupation
            self.seen[id] = true
        end
    end
    self.empty:setVisible(self.roster:size() == 0)
    self.recruitButton:setEnable(NPCSquad.canRecruit(getSpecificPlayer(0)) and self.professions:getOptionCount() > 0)
end

function Panel:recruit()
    local id = self.professions:getOptionData(self.professions.selected)
    local record, reason = NPCSquad.recruitNearby(getSpecificPlayer(0), id)
    self:refresh()
    self.feedback:setName(getText(record and "UI_NPCSquad_Recruited"
        or failureText[reason] or "UI_NPCSquad_SpawnFailed"))
end

function Panel:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.closeButton:setVisible(false)
    local width = self:getWidth() - padding * 2
    local y = self:titleBarHeight() + padding
    local rowHeight = lineHeight * 3 + 6
    self.roster = ISScrollingListBox:new(padding, y, width, rowHeight * 3)
    self.roster:initialise()
    self.roster.itemheight = rowHeight
    self.roster.drawBorder = true
    self.roster.doDrawItem = drawMember
    self:addChild(self.roster)

    self.empty = ISLabel:new(padding * 2, y + padding, lineHeight,
        getText("UI_NPCSquad_Empty"), 0.8, 0.8, 0.8, 1, font, true)
    self:addChild(self.empty)

    y = self.roster:getBottom() + padding
    local controlHeight = lineHeight + 8
    self.professions = ISComboBox:new(padding, y, width, controlHeight)
    self.professions:initialise()
    self.professions.tooltip = { defaultTooltip = getText("UI_characreation_occupation") }
    self.professionNames = {}
    local professions = CharacterProfessionDefinition.getProfessions()
    for i = 0, professions:size() - 1 do
        local definition = professions:get(i)
        local id, name = tostring(definition:getType()), definition:getUIName()
        self.professionNames[id] = name
        self.professions:addOptionWithData(name, id)
    end
    self:addChild(self.professions)

    y = self.professions:getBottom() + padding
    self.recruitButton = ISButton:new(padding, y, width, controlHeight, getText("UI_NPCSquad_Recruit"), self, self.recruit)
    self.recruitButton:initialise()
    self:addChild(self.recruitButton)
    self.feedback = ISLabel:new(padding, self.recruitButton:getBottom() + padding,
        lineHeight, "", 1, 1, 1, 1, font, true)
    self:addChild(self.feedback)
    self:setHeight(self.feedback:getBottom() + padding)
end

local function removePanel()
    if NPCSquad.panel then
        NPCSquad.panel:removeFromUIManager()
        NPCSquad.panel = nil
    end
end

Events.OnGameStart.Add(function()
    if not NPCSquad.getCompanions() then return end
    removePanel()
    local panel = Panel:new(50, 150, 300, 240)
    panel.resizable = false
    panel:setTitle(getText("UI_NPCSquad_Panel"))
    panel:initialise()
    panel:addToUIManager()
    NPCSquad.panel = panel
    panel:refresh()
end)

local ticks = 0
Events.OnTick.Add(function()
    if not NPCSquad.panel then return end
    ticks = ticks + 1
    if ticks % 10 == 0 then NPCSquad.panel:refresh() end
end)

Events.OnMainMenuEnter.Add(removePanel)
