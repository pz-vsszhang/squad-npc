require "OptionScreens/CharacterCreationProfession"

local Profile = {}
local vanilla = CharacterCreationProfession

function Profile.findProfession(id)
    local definitions = CharacterProfessionDefinition.getProfessions()
    for i = 0, definitions:size() - 1 do
        local definition = definitions:get(i)
        if tostring(definition:getType()) == id then return definition end
    end
end

-- A valid draft can have a negative balance until the player confirms it.
function Profile.resolve(professionId, traitIds)
    local profession = Profile.findProfession(professionId)
    if not profession then return nil, "invalid_profession" end
    if type(traitIds) ~= "table" then return nil, "invalid_trait" end
    for index in pairs(traitIds) do
        if type(index) ~= "number" or index < 1 or index > #traitIds or index % 1 ~= 0 then
            return nil, "invalid_trait"
        end
    end

    local definitions = CharacterTraitDefinition.getTraits()
    local byId, selected = {}, {}
    for i = 0, definitions:size() - 1 do
        local trait = definitions:get(i)
        byId[tostring(trait:getType())] = trait
    end
    local profile = { profession = profession, traits = {}, traitIds = {} }
    local cost = 0

    local function add(trait, granted)
        if not trait then return "invalid_trait" end
        local kind = trait:getType()
        if selected[kind] then
            if granted and selected[kind].granted then return end
            return "duplicate_trait", trait:getLabel()
        end
        for _, item in ipairs(profile.traits) do
            if trait:isMutuallyExclusive(item.item) or item.item:isMutuallyExclusive(trait) then
                return "trait_conflict", trait:getLabel(), item.item:getLabel()
            end
        end
        local item = { item = trait, granted = granted }
        table.insert(profile.traits, item)
        selected[kind] = item
    end

    for i = 0, profession:getGrantedTraits():size() - 1 do
        local kind = profession:getGrantedTraits():get(i)
        local reason, label, other = add(byId[tostring(kind)], true)
        if reason then return nil, reason, label, other end
    end
    for i = 1, #traitIds do
        local id = traitIds[i]
        local trait = byId[id]
        if not trait or trait:isFree() or trait:getCost() == 0 or not vanilla.isTraitEnabled(vanilla, trait) then
            return nil, "invalid_trait", trait and trait:getLabel()
        end
        local reason, label, other = add(trait, false)
        if reason then return nil, reason, label, other end
        for j = 0, trait:getGrantedTraits():size() - 1 do
            local kind = trait:getGrantedTraits():get(j)
            reason, label, other = add(byId[tostring(kind)], true)
            if reason then return nil, reason, label, other end
        end
        cost = cost - trait:getCost()
        profile.traitIds[i] = id
    end

    profile.points = vanilla.PointToSpend({
        cost = profession:getCost(), pointToSpend = cost,
        listboxTraitSelected = { items = profile.traits },
        negativeTraitOffset = vanilla.negativeTraitOffset,
    })
    return profile
end

function Profile.initialize(actor, profile)
    local traits = ArrayList.new()
    for _, item in ipairs(profile.traits) do traits:add(item.item:getType()) end
    actor:applyTraits(traits)
    actor:applyProfessionRecipes()
    actor:applyCharacterTraitsRecipes()
    getScriptManager():checkAutoLearn(actor)
    getScriptManager():checkMetaRecipes(actor)
end

return Profile
