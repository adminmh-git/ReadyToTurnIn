-- Ready To Turn In: the quest log tab and its panel.
-- The tab lives in ForeverCore's shared quest log tab column (the same column as ShortestPathForever's
-- "Nearby services" tab). Nothing of Blizzard's quest list is changed. Frames under the world map set no
-- OnShow/OnHide scripts (ForeverCore: such scripts run in the map's close path and spread taint); the tab
-- module reports visibility through the `shown` callback instead.
local _, ns = ...
local Data = ns.Data
local Skin = ns.Skin

local TAB_KEY = "readyToTurnIn"
local OWNER = "Ready To Turn In"
local TOP_BAR = 29
local HEADER_HEIGHT = 26
local ROW_HEIGHT = 36
local GROUP_GAP = 6
local TAB_ICON = 26
local TURNIN_ATLAS = "QuestTurnin"
local TURNIN_FILE = [[Interface\GossipFrame\ActiveQuestIcon]]

local L = {
    title = "Ready to turn in",
    empty = "No quests are ready to turn in.",
    unknown = "Turn-in location unknown",
    here = "current zone",
    quests = "%d |4quest:quests;",
    noQuestie = "Questie is not loaded, so turn-in NPCs are unknown.",
    routeHint = "Left-click: route there",
    logHint = "Right-click: show in quest log",
    linkHint = "Shift-click: link in chat",
    hint = "Left-click: route  ·  Right-click: quest log  ·  Shift-click: link",
    turnInAt = "Turn in: %s",
    places = "%d places to turn in it, the nearest is shown",
    logZone = "Quest log: %s",
    noCoords = "No coordinates (inside an instance or not in the database)",
    needCore = "needs ForeverCore for its quest log tab (it comes with ShortestPathForever and SkillUpForever).",
    routed = "Map pin set: %s.",
    noRoute = "No coordinates for this turn-in.",
    combat = "Not available in combat.",
}
ns.L = L

local core
local panel, tab, badge, list, emptyText, countText, noteText, hintText, scrollContent
local visible = false
local headers, rows = {}, {}
local collapsed = {}
local pending = false

local function Print(message)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Ready To Turn In|r: " .. message)
end

local function Font(name, fallback)
    return rawget(_G, name) and name or fallback
end

local hasTurnInAtlas
local function SetTurnInIcon(texture, size)
    if hasTurnInAtlas == nil then
        hasTurnInAtlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(TURNIN_ATLAS) ~= nil or false
    end
    if hasTurnInAtlas then
        texture:SetAtlas(TURNIN_ATLAS)
    else
        texture:SetTexture(TURNIN_FILE)
    end
    texture:SetSize(size, size)
end

local function Coords(turnIn)
    if turnIn and turnIn.x and turnIn.y then
        return ("%.1f, %.1f"):format(turnIn.x * 100, turnIn.y * 100)
    end
end

local function DistanceText(yards)
    if not yards then
        return ""
    elseif yards < 1000 then
        return ("%d yd"):format(yards)
    end
    return ("%.1fk yd"):format(yards / 1000)
end

local function DifficultyColor(quest)
    local level = quest.difficulty or quest.level
    if level and GetQuestDifficultyColor then
        local color = GetQuestDifficultyColor(level)
        if color then
            return color.r, color.g, color.b
        end
    end
    return 1, 0.82, 0
end

---------------------------------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------------------------------

local function Label(quest)
    local turnIn = quest.turnIn
    if turnIn and turnIn.name then
        return ("%s (%s)"):format(turnIn.name, quest.title)
    end
    return quest.title
end

-- A route with ShortestPathForever when it is there, else the game's own map pin.
local function Route(quest)
    local turnIn = quest.turnIn
    if not (turnIn and turnIn.uiMapID and turnIn.x) then
        Print(L.noRoute)
        return false
    end
    local spf = rawget(_G, "ShortestPathForever")
    local api = type(spf) == "table" and spf.API or nil
    if type(api) == "table" and type(api.Navigate) == "function" then
        local ok, accepted = pcall(api.Navigate, OWNER, turnIn.uiMapID, turnIn.x, turnIn.y, Label(quest), "turnin")
        if ok and accepted then
            return true
        end
    end
    if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        local allowed = not C_Map.CanSetUserWaypointOnMap or C_Map.CanSetUserWaypointOnMap(turnIn.uiMapID)
        if allowed then
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(turnIn.uiMapID, turnIn.x, turnIn.y))
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                C_SuperTrack.SetSuperTrackedUserWaypoint(true)
            end
            Print(L.routed:format(Label(quest)))
            return true
        end
    end
    Print(L.noRoute)
    return false
end
ns.Route = Route

local function LinkInChat(quest)
    local link = GetQuestLink and GetQuestLink(quest.questID)
    if not link then
        return
    end
    if ChatEdit_InsertLink then
        ChatEdit_InsertLink(link)
    elseif ChatFrameUtil and ChatFrameUtil.InsertLink then
        ChatFrameUtil.InsertLink(link)
    end
end

local function ShowInLog(quest)
    if QuestMapFrame_OpenToQuestDetails then
        QuestMapFrame_OpenToQuestDetails(quest.questID)
    end
end

---------------------------------------------------------------------------------------------------
-- Rows and headers
---------------------------------------------------------------------------------------------------

local Render

local function RowClick(row, button)
    local quest = row.quest
    if not quest then
        return
    end
    if IsModifiedClick and IsModifiedClick("CHATLINK") then
        LinkInChat(quest)
    elseif button == "RightButton" then
        ShowInLog(quest)
    else
        Route(quest)
    end
end

local function RowEnter(row)
    local quest = row.quest
    if not quest then
        return
    end
    -- With EllesmereUI: the Quest Tracker's quest card beside the log, as EUI's own quest log shows it.
    if Skin.ShowCard(row, quest.questID) then
        return
    end
    local turnIn = quest.turnIn
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(quest.title, DifficultyColor(quest))
    if turnIn then
        GameTooltip:AddLine(L.turnInAt:format(turnIn.name or "?"), 1, 1, 1)
        local where = turnIn.zoneName
        local coords = Coords(turnIn)
        if where and coords then
            GameTooltip:AddLine(("%s  %s"):format(where, coords), 0.8, 0.8, 0.8)
        elseif where then
            GameTooltip:AddLine(where, 0.8, 0.8, 0.8)
        end
        if not coords then
            GameTooltip:AddLine(L.noCoords, 0.6, 0.6, 0.6, true)
        end
        if (turnIn.places or 0) > 1 then
            GameTooltip:AddLine(L.places:format(turnIn.places), 0.6, 0.6, 0.6, true)
        end
    else
        GameTooltip:AddLine(L.unknown, 0.6, 0.6, 0.6)
    end
    if quest.logHeader and quest.logHeader ~= (turnIn and turnIn.zoneName) then
        GameTooltip:AddLine(L.logZone:format(quest.logHeader), 0.6, 0.6, 0.6)
    end
    GameTooltip:AddLine(" ")
    if turnIn and turnIn.x then
        GameTooltip:AddLine(L.routeHint, 0.25, 1, 0.35)
    end
    GameTooltip:AddLine(L.logHint, 0.25, 1, 0.35)
    GameTooltip:AddLine(L.linkHint, 0.25, 1, 0.35)
    GameTooltip:Show()
end

local function RowLeave(row)
    if GameTooltip:IsOwned(row) then
        GameTooltip:Hide()
    end
    Skin.HideCard({ row })
end

local function CreateRow()
    local row = CreateFrame("Button", nil, list)
    row:SetHeight(ROW_HEIGHT)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.08)
    row.Highlight = highlight
    row.Icon = row:CreateTexture(nil, "ARTWORK")
    SetTurnInIcon(row.Icon, 16)
    row.Icon:SetPoint("LEFT", 8, 0)
    row.Distance = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    row.Distance:SetPoint("TOPRIGHT", -6, -6)
    row.Distance:SetJustifyH("RIGHT")
    row.Title = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    row.Title:SetPoint("TOPLEFT", 30, -4)
    row.Title:SetPoint("RIGHT", row.Distance, "LEFT", -4, 0)
    row.Title:SetJustifyH("LEFT")
    row.Title:SetWordWrap(false)
    row.Sub = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.Sub:SetPoint("TOPLEFT", row.Title, "BOTTOMLEFT", 0, -3)
    row.Sub:SetPoint("RIGHT", -6, 0)
    row.Sub:SetJustifyH("LEFT")
    row.Sub:SetWordWrap(false)
    row.Sub:SetTextColor(0.72, 0.72, 0.72)
    row:SetScript("OnClick", RowClick)
    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", RowLeave)
    Skin.Apply("Row", row)
    return row
end

local function FillRow(row, quest)
    row.quest = quest
    local title = quest.level and quest.level > 0 and ("[%d] %s"):format(quest.level, quest.title) or quest.title
    row.Title:SetText(title)
    row.Title:SetTextColor(DifficultyColor(quest))
    local turnIn = quest.turnIn
    if turnIn then
        local coords = Coords(turnIn)
        row.Sub:SetText(coords and ("%s  |cff9d9d9d%s|r"):format(turnIn.name or "?", coords) or (turnIn.name or "?"))
        row.Distance:SetText(DistanceText(turnIn.distance))
    else
        row.Sub:SetText(quest.logHeader and L.logZone:format(quest.logHeader) or L.unknown)
        row.Distance:SetText("")
    end
    Skin.PaintRow(row)
end

local function CreateHeader()
    local header = CreateFrame("Button", nil, list)
    header:SetHeight(HEADER_HEIGHT)
    for _, layer in ipairs({ "BACKGROUND", "HIGHLIGHT" }) do
        local art = header:CreateTexture(nil, layer)
        art:SetAtlas("common-button-list-collapseExpand")
        art:SetAllPoints()
        if layer == "HIGHLIGHT" then
            art:SetBlendMode("ADD")
            art:SetAlpha(0.4)
            header.BandHighlight = art
        else
            header.Band = art
        end
    end
    header.Collapse = CreateFrame("Button", nil, header, "CollapseButtonTemplate")
    header.Collapse:SetPoint("RIGHT", -6, 0)
    local font = Font("Game15Font_Shadow", "GameFontNormal")
    header.Count = header:CreateFontString(nil, "ARTWORK", font)
    header.Count:SetPoint("RIGHT", -28, 0)
    header.Count:SetJustifyH("RIGHT")
    header.Name = header:CreateFontString(nil, "ARTWORK", font)
    header.Name:SetPoint("LEFT", 8, 0)
    header.Name:SetPoint("RIGHT", header.Count, "LEFT", -4, 0)
    header.Name:SetJustifyH("LEFT")
    header.Name:SetWordWrap(false)
    for _, text in ipairs({ header.Name, header.Count }) do
        text:SetTextColor(1, 0.82, 0)
    end
    local function Toggle()
        if header.key then
            collapsed[header.key] = not collapsed[header.key] or nil
            Render()
        end
    end
    header:SetScript("OnClick", Toggle)
    header.Collapse:SetScript("OnClick", Toggle)
    Skin.Apply("Header", header)
    return header
end

---------------------------------------------------------------------------------------------------
-- Badge and render
---------------------------------------------------------------------------------------------------

local function UpdateBadge(count)
    if not badge then
        return
    end
    badge:SetText(count > 0 and tostring(count) or "")
    badge:SetShown(count > 0)
end

Render = function()
    if not panel then
        return
    end
    local groups, total = Data.Build(L.unknown)
    for _, header in ipairs(headers) do
        header:Hide()
        header.key = nil
    end
    for _, row in ipairs(rows) do
        row:Hide()
        row.quest = nil
    end
    local y, headerIndex, rowIndex = 0, 0, 0
    for _, group in ipairs(groups) do
        headerIndex = headerIndex + 1
        local header = headers[headerIndex] or CreateHeader()
        headers[headerIndex] = header
        header.key = group.key
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
        header:SetPoint("RIGHT", list, "RIGHT", 0, 0)
        header.Name:SetText(group.here and ("%s  |cff9d9d9d(%s)|r"):format(group.name, L.here) or group.name)
        header.Count:SetText(tostring(#group.quests))
        local isCollapsed = collapsed[group.key] == true
        if header.Collapse.UpdateCollapsedState then
            header.Collapse:UpdateCollapsedState(isCollapsed)
        end
        Skin.PaintHeader(header, isCollapsed)
        header:Show()
        y = y + HEADER_HEIGHT + 2
        if not isCollapsed then
            for _, quest in ipairs(group.quests) do
                rowIndex = rowIndex + 1
                local row = rows[rowIndex] or CreateRow()
                rows[rowIndex] = row
                FillRow(row, quest)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
                row:SetPoint("RIGHT", list, "RIGHT", 0, 0)
                row:Show()
                y = y + ROW_HEIGHT
            end
        end
        y = y + GROUP_GAP
    end
    -- A row hidden or reused for another quest under the cursor sends no leave: drop its quest card.
    Skin.HideCard(rows, true)
    emptyText:SetShown(total == 0)
    if total == 0 then
        y = 40
    end
    local hasQuestie = Data.QuestieModules() ~= nil
    noteText:ClearAllPoints()
    noteText:SetPoint("TOPLEFT", list, "TOPLEFT", 8, -(y + 4))
    noteText:SetPoint("RIGHT", list, "RIGHT", -8, 0)
    noteText:SetShown(not hasQuestie)
    if not hasQuestie then
        y = y + 40
    end
    hintText:ClearAllPoints()
    hintText:SetPoint("TOPLEFT", list, "TOPLEFT", 8, -(y + 4))
    hintText:SetPoint("RIGHT", list, "RIGHT", -8, 0)
    hintText:SetShown(total > 0)
    if total > 0 then
        y = y + 24
    end
    countText:SetText(L.quests:format(total))
    list:SetHeight(math.max(y, 1))
    scrollContent:SetHeight(y + 8)
    UpdateBadge(total)
end

local function Queue()
    if pending then
        return
    end
    pending = true
    C_Timer.After(0.3, function()
        pending = false
        if visible then
            Render()
        else
            UpdateBadge(Data.Count())
        end
    end)
end
ns.Queue = Queue

---------------------------------------------------------------------------------------------------
-- Panel and tab
---------------------------------------------------------------------------------------------------

local function Shown(isShown)
    visible = isShown and true or false
    if visible then
        Render()
    else
        Skin.HideCard(rows)
    end
end

Skin.onChange = function()
    if visible then
        Render()
    end
end

-- Errors in our callback land in the error frame but never stop ForeverCore's tab column.
local function SafeCall(_, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        local handler = geterrorhandler and geterrorhandler()
        if handler then
            handler(err)
        end
    end
end

local function BuildPanel()
    local map = QuestMapFrame
    panel = CreateFrame("Frame", "ReadyToTurnInPanel", map)
    panel:SetPoint("TOPLEFT", map.ContentsAnchor)
    panel:SetPoint("BOTTOMRIGHT", map.ContentsAnchor, -22, 0)
    panel:SetFrameLevel(map:GetFrameLevel() + 20)
    panel:EnableMouse(true)
    panel:Hide()

    local background = panel:CreateTexture(nil, "BACKGROUND")
    background:SetPoint("TOPLEFT", 0, -TOP_BAR)
    background:SetPoint("BOTTOMRIGHT")
    background:SetAtlas("QuestLog-main-background")

    local icon = panel:CreateTexture(nil, "ARTWORK")
    SetTurnInIcon(icon, 18)
    icon:SetPoint("TOPLEFT", 8, -6)
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    title:SetText(L.title)
    countText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    countText:SetPoint("RIGHT", panel, "TOPRIGHT", -6, -15)
    countText:SetJustifyH("RIGHT")

    local body = CreateFrame("Frame", nil, panel)
    body:SetPoint("TOPLEFT", 0, -TOP_BAR)
    body:SetPoint("BOTTOMRIGHT")
    local border = CreateFrame("Frame", nil, body, "QuestLogBorderFrameTemplate")
    local scroll = CreateFrame("ScrollFrame", nil, body, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT", 0, 2)
    if scroll.ScrollBar then
        scroll.ScrollBar:ClearAllPoints()
        scroll.ScrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 8, 2)
        scroll.ScrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 8, -4)
    end
    scrollContent = CreateFrame("Frame", nil, scroll)
    scrollContent:SetSize(1, 1)
    scroll:SetScrollChild(scrollContent)
    scroll:SetScript("OnSizeChanged", function(_, width)
        scrollContent:SetWidth(width)
    end)
    list = CreateFrame("Frame", nil, scrollContent)
    list:SetPoint("TOPLEFT", 4, -4)
    list:SetPoint("TOPRIGHT", -2, -4)
    list:SetHeight(1)
    emptyText = list:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    emptyText:SetPoint("TOPLEFT", 8, -10)
    emptyText:SetPoint("RIGHT", -8, 0)
    emptyText:SetJustifyH("LEFT")
    emptyText:SetText(L.empty)
    noteText = list:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    noteText:SetJustifyH("LEFT")
    noteText:SetText(L.noQuestie)
    noteText:Hide()
    hintText = list:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hintText:SetJustifyH("LEFT")
    hintText:SetText(L.hint)
    hintText:Hide()
    Skin.Apply("Panel", {
        background = background, border = border, title = title, count = countText,
        empty = emptyText, note = noteText, hint = hintText, scrollBar = scroll.ScrollBar,
    })
end

local function Attach()
    if panel or not core then
        return
    end
    if not (QuestMapFrame and QuestMapFrame.ContentsAnchor) then
        return
    end
    BuildPanel()
    tab = core.QuestLogTabs.Register(TAB_KEY, {
        name = "ReadyToTurnInTab",
        tooltip = L.title,
        panel = panel,
        order = 30,
        shown = Shown,
        safeCall = SafeCall,
    })
    if tab.Icon then
        SetTurnInIcon(tab.Icon, TAB_ICON)
    end
    badge = tab:CreateFontString(nil, "OVERLAY", Font("NumberFontNormal", "GameFontHighlight"))
    badge:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -7, 8)
    badge:SetTextColor(0.25, 1, 0.35)
    Skin.Apply("Tab", tab, badge)
    UpdateBadge(Data.Count())
end

local function Start(found)
    if core then
        return
    end
    if type(found) ~= "table" or type(found.QuestLogTabs) ~= "table" or type(found.QuestLogTabs.Register) ~= "function" then
        return
    end
    core = found
    if EventUtil and EventUtil.ContinueOnAddOnLoaded then
        EventUtil.ContinueOnAddOnLoaded("Blizzard_WorldMap", Attach)
    else
        Attach()
    end
end

local loader = rawget(_G, "ForeverCoreLoader")
if type(loader) == "table" and type(loader.OnReady) == "function" then
    loader.OnReady(function(found)
        Start(found)
    end)
end

---------------------------------------------------------------------------------------------------
-- Events, slash command, key binding
---------------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
for _, event in ipairs({ "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_ACCEPTED",
    "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "PLAYER_LOGIN" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        -- An older ForeverCore without the loader publishes its table as a global instead.
        C_Timer.After(1, function()
            if not core then
                Start(rawget(_G, "ForeverCore"))
            end
            if not core then
                Print(L.needCore)
            end
        end)
        return
    end
    Queue()
end)

function ReadyToTurnIn_Open()
    if not core then
        Print(L.needCore)
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        Print(L.combat)
        return
    end
    if not (WorldMapFrame and WorldMapFrame:IsShown() and QuestMapFrame and QuestMapFrame:IsShown()) then
        if OpenQuestLog then
            OpenQuestLog()
        elseif ToggleQuestLog then
            ToggleQuestLog()
        end
    end
    C_Timer.After(0, function()
        if panel then
            core.QuestLogTabs.Select(TAB_KEY)
        end
    end)
end

BINDING_HEADER_READYTOTURNIN = "Ready To Turn In"
BINDING_NAME_READYTOTURNIN_OPEN = "Open the Ready to turn in tab"

SLASH_READYTOTURNIN1 = "/turnin"
SLASH_READYTOTURNIN2 = "/rti"
SlashCmdList.READYTOTURNIN = function()
    ReadyToTurnIn_Open()
end
