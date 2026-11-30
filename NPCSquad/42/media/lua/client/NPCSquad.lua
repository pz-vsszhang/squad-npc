local function initializeWorldData()
    if isClient() or isServer() then
        return
    end

    local worldData = ModData.getOrCreate("NPCSquad")
    if worldData.schemaVersion == nil then
        worldData.schemaVersion = 1
        worldData.companions = worldData.companions or {}
    end

    print("[NPC Squad] World data ready (schema " .. tostring(worldData.schemaVersion) .. ")")
end

Events.OnInitGlobalModData.Add(initializeWorldData)
