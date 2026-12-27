-- Ready To Turn In: which quests in the log are complete, and where each one is turned in.
-- The quest log itself comes from C_QuestLog (Forever lists quests under collapsed headers too).
-- Turn-in NPCs/objects and their spawns come from Questie's database when Questie is loaded.
local _, ns = ...

local Data = {}
ns.Data = Data

local UNKNOWN_KEY = "?"

---------------------------------------------------------------------------------------------------
-- Questie access (all optional, every call guarded)
---------------------------------------------------------------------------------------------------

local function QuestieModules()
    local loader = rawget(_G, "QuestieLoader")
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
        return nil
    end
    local ok, db = pcall(loader.ImportModule, loader, "QuestieDB")
    if not ok or type(db) ~= "table" or type(db.QueryQuestSingle) ~= "function" then
        return nil
    end
    local okZone, zoneDB = pcall(loader.ImportModule, loader, "ZoneDB")
    if not okZone or type(zoneDB) ~= "table" or type(zoneDB.GetUiMapIdByAreaId) ~= "function" then
        zoneDB = nil
    end
    return db, zoneDB
end
Data.QuestieModules = QuestieModules

local function Query(fn, id, key)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn, id, key)
    if ok then
        return value
    end
end

-- "A", "H", "AH" or nil (nil = hostile to both, e.g. many objects): only drop the other faction's NPCs.
local function FriendlyToPlayer(friendly)
    if type(friendly) ~= "string" or friendly == "" then
        return true
    end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if faction == "Horde" then
        return friendly:find("H", 1, true) ~= nil
    elseif faction == "Alliance" then
        return friendly:find("A", 1, true) ~= nil
    end
    return true
end

local function UiMapForArea(zoneDB, areaId)
    if not zoneDB then
        return nil
    end
    local ok, map = pcall(zoneDB.GetUiMapIdByAreaId, zoneDB, areaId)
    if ok and type(map) == "number" and map > 0 then
        return map
    end
end

---------------------------------------------------------------------------------------------------
-- Map helpers
---------------------------------------------------------------------------------------------------

local function MapInfo(uiMapID)
    if not uiMapID or not (C_Map and C_Map.GetMapInfo) then
        return nil
    end
    local ok, info = pcall(C_Map.GetMapInfo, uiMapID)
    return ok and info or nil
end

-- Climb from a dungeon/micro/orphan map to the zone it belongs to, so a city's sub-map and
-- the zone around it count as one place.
local function ZoneMap(uiMapID)
    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    local id, guard = uiMapID, 0
    while id and guard < 8 do
        local info = MapInfo(id)
        if not info or not info.mapType or info.mapType <= zoneType then
            return id
        end
        if not info.parentMapID or info.parentMapID == 0 then
            return id
        end
        id = info.parentMapID
        guard = guard + 1
    end
    return id
end
Data.ZoneMap = ZoneMap

local function ZoneName(uiMapID, areaId)
    local info = MapInfo(uiMapID)
    if info and type(info.name) == "string" and info.name ~= "" then
        return info.name
    end
    if areaId and C_Map and C_Map.GetAreaInfo then
        local ok, name = pcall(C_Map.GetAreaInfo, areaId)
        if ok and type(name) == "string" and name ~= "" then
            return name
        end
    end
end

-- Continent (instance) id and world yards for a 0-1 point on a map.
local function WorldPos(uiMapID, x, y)
    if not (uiMapID and x and y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then
        return nil
    end
    local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(x, y))
    if not ok or not continent or not pos then
        return nil
    end
    local wx, wy = pos:GetXY()
    return continent, wx, wy
end

-- The player's zone map and world position (any part may be nil, e.g. inside an instance).
function Data.PlayerPlace()
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not map then
        return nil
    end
    local place = { map = map, zone = ZoneMap(map) }
    local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if pos then
        local x, y = pos:GetXY()
        place.continent, place.x, place.y = WorldPos(map, x, y)
    end
    return place
end

---------------------------------------------------------------------------------------------------
-- Quest log
---------------------------------------------------------------------------------------------------

local function IsReady(questID)
    if C_QuestLog.IsFailed and C_QuestLog.IsFailed(questID) then
        return false
    end
    return C_QuestLog.IsComplete(questID) == true
end

-- Every complete quest in the log, in log order.
function Data.ReadyQuests()
    local list = {}
    local entries = C_QuestLog.GetNumQuestLogEntries() or 0
    local header
    for index = 1, entries do
        local info = C_QuestLog.GetInfo(index)
        if info then
            if info.isHeader then
                header = info.title
            elseif not info.isHidden and type(info.questID) == "number" and info.questID > 0 and IsReady(info.questID) then
                list[#list + 1] = {
                    questID = info.questID,
                    title = info.title or ("Quest " .. info.questID),
                    level = info.level,
                    difficulty = info.difficultyLevel,
                    logHeader = header,
                }
            end
        end
    end
    return list
end

function Data.Count()
    return #Data.ReadyQuests()
end

---------------------------------------------------------------------------------------------------
-- Turn-in places
---------------------------------------------------------------------------------------------------

local function AddCandidates(out, kind, ids, query, zoneDB)
    if type(ids) ~= "table" then
        return
    end
    for _, id in ipairs(ids) do
        local friendly = kind == "npc" and Query(query, id, "friendlyToFaction") or nil
        if FriendlyToPlayer(friendly) then
            local name = Query(query, id, "name")
            local spawns = Query(query, id, "spawns")
            local placed = false
            if type(spawns) == "table" then
                for areaId, points in pairs(spawns) do
                    local uiMapID = UiMapForArea(zoneDB, areaId)
                    if type(points) == "table" then
                        for _, point in ipairs(points) do
                            local x, y = point[1], point[2]
                            local hasCoords = type(x) == "number" and type(y) == "number" and x >= 0 and y >= 0
                            out[#out + 1] = {
                                kind = kind, id = id, name = name, areaId = areaId, uiMapID = uiMapID,
                                x = hasCoords and x / 100 or nil, y = hasCoords and y / 100 or nil,
                            }
                            placed = true
                        end
                    end
                end
            end
            if not placed and name then
                out[#out + 1] = { kind = kind, id = id, name = name }
            end
        end
    end
end

-- The candidate spawn to send the player to: the nearest one on the player's continent, else the
-- first with coordinates, else the first with a zone, else the first at all.
local function Choose(candidates, place)
    local best, bestDistance
    for _, c in ipairs(candidates) do
        if c.uiMapID and c.x then
            local continent, wx, wy = WorldPos(c.uiMapID, c.x, c.y)
            if continent and place and place.continent == continent and place.x then
                local dx, dy = wx - place.x, wy - place.y
                local distance = math.sqrt(dx * dx + dy * dy)
                if not bestDistance or distance < bestDistance then
                    best, bestDistance = c, distance
                end
            end
        end
    end
    if best then
        return best, bestDistance
    end
    for _, c in ipairs(candidates) do
        if c.uiMapID and c.x then
            return c
        end
    end
    for _, c in ipairs(candidates) do
        if c.areaId then
            return c
        end
    end
    return candidates[1]
end

-- Where questID is turned in: { name, kind, id, areaId, uiMapID, x, y, zone, zoneName, distance, places }
-- or nil when the database has no finisher for it.
function Data.TurnIn(questID, place, db, zoneDB)
    if not db then
        db, zoneDB = QuestieModules()
    end
    if not db then
        return nil
    end
    local finishedBy = Query(db.QueryQuestSingle, questID, "finishedBy")
    if type(finishedBy) ~= "table" then
        return nil
    end
    local candidates = {}
    AddCandidates(candidates, "npc", finishedBy[1], db.QueryNPCSingle, zoneDB)
    AddCandidates(candidates, "object", finishedBy[2], db.QueryObjectSingle, zoneDB)
    if #candidates == 0 then
        return nil
    end
    local chosen, distance = Choose(candidates, place)
    local turnIn = {
        name = chosen.name, kind = chosen.kind, id = chosen.id, areaId = chosen.areaId,
        uiMapID = chosen.uiMapID, x = chosen.x, y = chosen.y, distance = distance, places = #candidates,
    }
    turnIn.zone = chosen.uiMapID and ZoneMap(chosen.uiMapID) or nil
    turnIn.zoneName = ZoneName(turnIn.zone or chosen.uiMapID, chosen.areaId)
    return turnIn
end

---------------------------------------------------------------------------------------------------
-- The panel's model: ready quests grouped by turn-in zone
---------------------------------------------------------------------------------------------------

local function ByDistanceThenTitle(a, b)
    local da = a.turnIn and a.turnIn.distance
    local dbb = b.turnIn and b.turnIn.distance
    if da and dbb and da ~= dbb then
        return da < dbb
    end
    if (da ~= nil) ~= (dbb ~= nil) then
        return da ~= nil
    end
    return (a.title or "") < (b.title or "")
end

local function GroupOrder(a, b)
    if a.here ~= b.here then
        return a.here
    end
    if a.unknown ~= b.unknown then
        return b.unknown
    end
    if a.distance and b.distance and a.distance ~= b.distance then
        return a.distance < b.distance
    end
    if (a.distance ~= nil) ~= (b.distance ~= nil) then
        return a.distance ~= nil
    end
    return (a.name or "") < (b.name or "")
end

-- Returns groups (sorted: current zone, then nearest, then by name, unknown last) and the quest count.
function Data.Build(unknownLabel)
    local quests = Data.ReadyQuests()
    local place = Data.PlayerPlace()
    local db, zoneDB = QuestieModules()
    local groups, byKey = {}, {}
    for _, quest in ipairs(quests) do
        local turnIn = db and Data.TurnIn(quest.questID, place, db, zoneDB) or nil
        quest.turnIn = turnIn
        local key, name, zone
        if turnIn and (turnIn.zone or turnIn.areaId) then
            zone = turnIn.zone
            key = zone and ("m" .. zone) or ("a" .. tostring(turnIn.areaId))
            name = turnIn.zoneName or unknownLabel
        else
            key, name = UNKNOWN_KEY, unknownLabel
        end
        local group = byKey[key]
        if not group then
            group = {
                key = key, name = name, zone = zone, quests = {},
                here = zone ~= nil and place ~= nil and place.zone == zone,
                unknown = key == UNKNOWN_KEY,
            }
            byKey[key] = group
            groups[#groups + 1] = group
        end
        group.quests[#group.quests + 1] = quest
        local distance = turnIn and turnIn.distance
        if distance and (not group.distance or distance < group.distance) then
            group.distance = distance
        end
    end
    for _, group in ipairs(groups) do
        table.sort(group.quests, ByDistanceThenTitle)
    end
    table.sort(groups, GroupOrder)
    return groups, #quests
end
