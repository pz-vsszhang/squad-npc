require "NPCSquad"
require "OptionScreens/CharacterCreationMain"
require "ISUI/ISComboBox"
require "ISUI/ISModalDialog"
require "ISUI/ISTextEntryBox"

local opening

local function isNewSoloWorld()
    local screen = MainScreen.instance
    return screen and screen.createWorld == true and not screen.inGame and not isClient() and not isServer()
end

local function openCompanions(screen)
    if not isNewSoloWorld() or screen.npcSquadDialog then return end

    local rows = {}
    local function close(_, button)
        screen.npcSquadDialog = nil
        if button.internal ~= "YES" then return end
        local profiles = {}
        for i, row in ipairs(rows) do
            local name = row.name:getText():match("^%s*(.-)%s*$")
            local professionId = row.profession:getOptionData(row.profession.selected)
            if name ~= "" and professionId then
                profiles[i] = { name = name, professionId = professionId }
            end
        end
        screen.npcSquadProfiles = profiles
    end

    local width = 400
    local rowHeight = getTextManager():getFontHeight(UIFont.Small) + 10
    local height = 68 + rowHeight * 4
    local dialog = ISModalDialog:new((getCore():getScreenWidth() - width) / 2,
        (getCore():getScreenHeight() - height) / 2, width, height,
        getText("UI_NPCSquad_OpeningHint"), true, screen, close)
    dialog:initialise()
    dialog.yes:setTitle(getText("UI_Ok"))
    dialog.no:setTitle(getText("UI_Cancel"))

    local professions = CharacterProfessionDefinition.getProfessions()
    for i = 1, 2 do
        local profile = screen.npcSquadProfiles and screen.npcSquadProfiles[i]
        local y = 44 + (i - 1) * (rowHeight + 10)
        local name = ISTextEntryBox:new(profile and profile.name or "", 12, y, 170, rowHeight)
        name:initialise()
        name:setPlaceholderText(getText("UI_NPCSquad_CompanionName", i))
        dialog:addChild(name)
        name:setMaxTextLength(40)

        local profession = ISComboBox:new(194, y, dialog:getWidth() - 206, rowHeight)
        profession:initialise()
        for j = 0, professions:size() - 1 do
            local definition = professions:get(j)
            local kind = definition:getType()
            local id = tostring(kind)
            profession:addOptionWithData(definition:getUIName(), id)
            if (profile and profile.professionId == id) or (not profile and kind == CharacterProfession.UNEMPLOYED) then
                profession.selected = j + 1
            end
        end
        dialog:addChild(profession)
        rows[i] = { name = name, profession = profession }
    end

    dialog.npcSquadRows = rows
    screen.npcSquadDialog = dialog
    dialog:addToUIManager()
    dialog:setAlwaysOnTop(true)
    dialog:setCapture(true)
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
