require "ISUI/ISComboBox"
require "ISUI/ISLabel"
require "ISUI/ISModalDialog"
require "ISUI/ISScrollingListBox"

local Profile = require "NPCSquadProfile"
local Editor = ISModalDialog:derive("NPCSquadTraitEditor")
local font = UIFont.Small
local rowHeight = getTextManager():getFontHeight(font) + 8

local feedback = {
    invalid_profession = "UI_NPCSquad_InvalidProfession",
    invalid_trait = "UI_NPCSquad_InvalidTrait",
    duplicate_trait = "UI_NPCSquad_DuplicateTrait",
    trait_conflict = "UI_NPCSquad_TraitConflict",
    points_short = "UI_NPCSquad_PointsShort",
    no_square = "UI_NPCSquad_NoSquare",
}

function Editor.message(reason, label, other)
    if not reason then return "" end
    return getText(feedback[reason] or "UI_NPCSquad_SpawnFailed", label or "", other or "")
end

function Editor.professionCombo(x, y, width, height, id)
    local combo = ISComboBox:new(x, y, width, height)
    combo:initialise()
    local professions = CharacterProfessionDefinition.getProfessions()
    for i = 0, professions:size() - 1 do
        local definition = professions:get(i)
        local kind = definition:getType()
        combo:addOptionWithData(definition:getUIName(), tostring(kind))
        if (id and id == tostring(kind)) or (not id and kind == CharacterProfession.UNEMPLOYED) then
            combo.selected = i + 1
        end
    end
    combo.tooltip = { defaultTooltip = getText("UI_characreation_occupation") }
    return combo
end

-- Keep each choice that still fits the new profession in the order it was selected.
function Editor.recheck(professionId, traitIds)
    local kept, removed = {}, {}
    for _, id in ipairs(traitIds) do
        kept[#kept + 1] = id
        local profile, _, label = Profile.resolve(professionId, kept)
        if not profile then
            kept[#kept] = nil
            removed[#removed + 1] = label or id
        end
    end
    local message = ""
    if #removed > 0 then
        message = getText("UI_NPCSquad_TraitsRemoved", table.concat(removed, ", "))
    end
    return kept, message
end

function Editor:refresh(message)
    local profile, reason, label, other = Profile.resolve(self.professionId, self.traitIds)
    self.chosen:clear()
    if profile then
        for _, item in ipairs(profile.traits) do
            local title = item.item:getLabel()
            if item.granted then title = getText("UI_NPCSquad_GrantedTrait", title) end
            self.chosen:addItem(title, item, item.item:getDescription())
        end
    end
    self.points:setName(profile and getText("UI_NPCSquad_TraitPoints", tostring(profile.points)) or "")
    if profile and profile.points < 0 then reason = "points_short" end
    self.feedback:setName(message and message ~= "" and message or Editor.message(reason, label, other))
    self.yes:setEnable(profile ~= nil and profile.points >= 0)
end

function Editor:addTrait()
    local id = self.available:getOptionData(self.available.selected)
    if not id then return end
    self.traitIds[#self.traitIds + 1] = id
    local profile, reason, label, other = Profile.resolve(self.professionId, self.traitIds)
    if not profile then self.traitIds[#self.traitIds] = nil end
    self:refresh(Editor.message(reason, label, other))
end

function Editor:removeTrait()
    local selected = self.chosen.items[self.chosen.selected]
    if not selected then return end
    if selected.item.granted then
        self:refresh(getText("UI_NPCSquad_GrantedTraitLocked"))
        return
    end
    local id = tostring(selected.item.item:getType())
    for i, traitId in ipairs(self.traitIds) do
        if id == traitId then
            table.remove(self.traitIds, i)
            break
        end
    end
    self:refresh()
end

function Editor:changeProfession(combo)
    self.professionId = combo:getOptionData(combo.selected)
    local message
    self.traitIds, message = Editor.recheck(self.professionId, self.traitIds)
    self:refresh(message)
end

local function button(dialog, x, y, width, title, action)
    local control = ISButton:new(x, y, width, rowHeight, getText(title), dialog, action)
    control:initialise()
    dialog:addChild(control)
    return control
end

function Editor.open(professionId, traitIds, chooseProfession, onClose)
    local profession = Profile.findProfession(professionId)
    if not profession then return nil end
    local width, height = 520, 130 + rowHeight * 7
    local dialog = Editor:new((getCore():getScreenWidth() - width) / 2,
        (getCore():getScreenHeight() - height) / 2, width, height,
        chooseProfession and getText("UI_NPCSquad_Recruit") or profession:getUIName(),
        true, nil, nil)
    dialog:initialise()
    dialog.onclick = function(_, choice)
        local profile = choice.internal == "YES" and Profile.resolve(dialog.professionId, dialog.traitIds)
        onClose(profile and profile.points >= 0 and profile or nil, dialog.professionId)
    end
    dialog.professionId, dialog.traitIds = professionId, {}
    for i, id in ipairs(traitIds) do dialog.traitIds[i] = id end
    dialog.yes:setTitle(getText("UI_Ok"))
    dialog.no:setTitle(getText("UI_Cancel"))

    local y = 42
    if chooseProfession then
        dialog.professions = Editor.professionCombo(12, y, width - 24, rowHeight, professionId)
        dialog.professions:setOnChange(dialog, Editor.changeProfession)
        dialog:addChild(dialog.professions)
    end
    y = y + rowHeight + 6
    local options = {}
    local traits = CharacterTraitDefinition.getTraits()
    for i = 0, traits:size() - 1 do
        local trait = traits:get(i)
        if not trait:isFree() and trait:getCost() ~= 0 then
            local cost = -trait:getCost()
            table.insert(options, {
                id = tostring(trait:getType()),
                label = trait:getLabel() .. " (" .. (cost > 0 and "+" or "") .. tostring(cost) .. ")",
            })
        end
    end
    table.sort(options, function(a, b) return a.label < b.label end)
    dialog.available = ISComboBox:new(12, y, width - 134, rowHeight)
    dialog.available:initialise()
    for _, item in ipairs(options) do dialog.available:addOptionWithData(item.label, item.id) end
    dialog:addChild(dialog.available)
    dialog.addButton = button(dialog, width - 114, y, 102, "UI_NPCSquad_AddTrait", Editor.addTrait)

    y = y + rowHeight + 6
    dialog.chosen = ISScrollingListBox:new(12, y, width - 134, rowHeight * 4)
    dialog.chosen:initialise()
    dialog.chosen.itemheight = rowHeight
    dialog.chosen.drawBorder = true
    dialog:addChild(dialog.chosen)
    dialog.removeButton = button(dialog, width - 114, y, 102, "UI_NPCSquad_RemoveTrait", Editor.removeTrait)

    y = y + rowHeight * 4 + 6
    dialog.points = ISLabel:new(12, y, rowHeight, "", 1, 1, 1, 1, font, true)
    dialog.feedback = ISLabel:new(12, y + rowHeight, rowHeight, "", 1, 0.75, 0.5, 1, font, true)
    dialog:addChild(dialog.points)
    dialog:addChild(dialog.feedback)
    dialog:refresh()
    dialog:addToUIManager()
    dialog:setAlwaysOnTop(true)
    dialog:setCapture(true)
    return dialog
end

return Editor
