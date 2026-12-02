require "NPCSquad"
require "OptionScreens/CharacterCreationMain"
require "ISUI/ISTextEntryBox"

local Profile = require "NPCSquadProfile"
local Editor = require "NPCSquadTraitEditor"
local opening

local function isNewSoloWorld()
    local screen = MainScreen.instance
    return screen and screen.createWorld == true and not screen.inGame and not isClient() and not isServer()
end

local function openCompanions(screen)
    if not isNewSoloWorld() or screen.npcSquadDialog then return end

    local rows = {}
    local function refresh(dialog)
        local valid = true
        for _, row in ipairs(rows) do
            local name = row.name:getText():match("^%s*(.-)%s*$")
            local professionId = row.profession:getOptionData(row.profession.selected)
            local profile, reason = Profile.resolve(professionId, row.traitIds)
            if profile and profile.points < 0 then reason = "points_short" end
            if name ~= "" and reason then valid = false end
            row.status:setName(row.message or (profile
                and getText("UI_NPCSquad_TraitPoints", tostring(profile.points))
                    .. (reason and "  ·  " .. Editor.message(reason) or "")
                or Editor.message(reason)))
        end
        dialog.yes:setEnable(valid)
    end

    local function close(_, button)
        screen.npcSquadDialog = nil
        if button.internal ~= "YES" then return end
        local profiles = {}
        for i, row in ipairs(rows) do
            local name = row.name:getText():match("^%s*(.-)%s*$")
            local professionId = row.profession:getOptionData(row.profession.selected)
            if name ~= "" then
                local profile = Profile.resolve(professionId, row.traitIds)
                if not profile or profile.points < 0 then return end
                profiles[i] = { name = name, professionId = professionId, traitIds = profile.traitIds }
            end
        end
        screen.npcSquadProfiles = profiles
    end

    local width = 520
    local rowHeight = getTextManager():getFontHeight(UIFont.Small) + 10
    local height = 96 + rowHeight * 4
    local dialog = ISModalDialog:new((getCore():getScreenWidth() - width) / 2,
        (getCore():getScreenHeight() - height) / 2, width, height,
        getText("UI_NPCSquad_OpeningHint"), true, screen, close)
    dialog:initialise()
    dialog.yes:setTitle(getText("UI_Ok"))
    dialog.no:setTitle(getText("UI_Cancel"))

    for i = 1, 2 do
        local profile = screen.npcSquadProfiles and screen.npcSquadProfiles[i]
        local y = 44 + (i - 1) * (rowHeight * 2 + 4)
        local name = ISTextEntryBox:new(profile and profile.name or "", 12, y, 170, rowHeight)
        name.onTextChangeFunction = function() refresh(dialog) end
        name:initialise()
        name:setPlaceholderText(getText("UI_NPCSquad_CompanionName", i))
        dialog:addChild(name)
        name:setMaxTextLength(40)

        local profession = Editor.professionCombo(194, y, width - 320, rowHeight, profile and profile.professionId)
        dialog:addChild(profession)
        local status = ISLabel:new(12, y + rowHeight, rowHeight, "", 1, 0.75, 0.5, 1, UIFont.Small, true)
        dialog:addChild(status)
        local row = { name = name, profession = profession, status = status, traitIds = profile and profile.traitIds or {} }
        rows[i] = row
        profession:setOnChange(row, function(draft, combo)
            local message
            draft.traitIds, message = Editor.recheck(combo:getOptionData(combo.selected), draft.traitIds)
            draft.message = message ~= "" and message or nil
            refresh(dialog)
        end)

        row.traitsButton = ISButton:new(width - 114, y, 102, rowHeight, getText("UI_NPCSquad_EditTraits"), row, function(draft)
            local professionId = draft.profession:getOptionData(draft.profession.selected)
            dialog.traitDialog = Editor.open(professionId, draft.traitIds, false, function(setup)
                dialog.traitDialog = nil
                if setup then
                    draft.traitIds, draft.message = setup.traitIds, nil
                end
                dialog:setVisible(true)
                dialog:setCapture(true)
                refresh(dialog)
            end)
            if dialog.traitDialog then
                dialog:setCapture(false)
                dialog:setVisible(false)
                dialog.traitDialog:setCapture(true)
            end
        end)
        row.traitsButton:initialise()
        dialog:addChild(row.traitsButton)
    end

    dialog.npcSquadRows = rows
    screen.npcSquadDialog = dialog
    dialog:addToUIManager()
    dialog:setAlwaysOnTop(true)
    dialog:setCapture(true)
    refresh(dialog)
end

local create = CharacterCreationMain.create
function CharacterCreationMain:create()
    create(self)
    local text = getText("UI_NPCSquad_Opening")
    local height = getTextManager():getFontHeight(UIFont.Small) + 6
    local width = getTextManager():MeasureStringX(UIFont.Small, text) + 20
    self.npcSquadButton = ISButton:new(10, 10, width, height, text, self, openCompanions)
    self.npcSquadButton:initialise()
    self:addChild(self.npcSquadButton)
    self.npcSquadButton:setVisible(false)
end

local setVisible = CharacterCreationMain.setVisible
function CharacterCreationMain:setVisible(visible, joypadData)
    setVisible(self, visible, joypadData)
    if self.npcSquadButton then
        self.npcSquadButton:setVisible(visible and isNewSoloWorld() == true)
    end
    if not visible then
        self.npcSquadProfiles = nil
        if self.npcSquadDialog then
            if self.npcSquadDialog.traitDialog then self.npcSquadDialog.traitDialog:destroy() end
            self.npcSquadDialog:destroy()
            self.npcSquadDialog = nil
        end
    end
end

local onOptionMouseDown = CharacterCreationMain.onOptionMouseDown
function CharacterCreationMain:onOptionMouseDown(button, x, y)
    if button.internal == "NEXT" and isNewSoloWorld() then
        local profiles = {}
        for i = 1, 2 do
            if self.npcSquadProfiles and self.npcSquadProfiles[i] then
                table.insert(profiles, self.npcSquadProfiles[i])
            end
        end
        opening = { world = getWorld():getWorld(), profiles = profiles }
    end
    return onOptionMouseDown(self, button, x, y)
end

Events.OnInitGlobalModData.Add(function(isNewGame)
    if isNewGame and opening and opening.world == getWorld():getWorld() and #opening.profiles > 0 then
        NPCSquad.prepareOpening(opening.profiles)
    end
    opening = nil
end)

Events.OnMainMenuEnter.Add(function()
    opening = nil
end)
