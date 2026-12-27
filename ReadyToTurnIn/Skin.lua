-- Ready To Turn In: the EllesmereUI look.
--  * With EllesmereUI, the panel takes the look EUI gives WoW Forever's own quest log: Blizzard's parchment
--    and border art faded so EUI's window shows through, flat zone headers (5% white plate and hover, zone
--    name in the Quest Tracker's zone color and font, its -/+ after the name), quest rows in the tracker's
--    font and Completed color, EUI's thin scrollbar, and the tracker's quest card on hover in place of the
--    game tooltip. Our tab gets the treatment EUI gives the quest log's own side tabs (icon on a flat dark
--    box with a border, 10% hover, no stock art).
--  * Everything goes through EUI's public skinning API (EllesmereUI\SKINNING_API.md) and touches only our
--    own frames. The Quest Tracker's font/colors/card are read the way EUI's own quest log skin reads them
--    (EllesmereUI._ModuleNS.EllesmereUIQuestTracker.EQT); every call is guarded, so a changed or disabled
--    tracker falls back to the house font, white/grey and the normal tooltip.
--  * Without EllesmereUI (or with its third-party skinning off for this addon) the Blizzard look stays.
local ADDON, ns = ...

local Skin = { queue = {} }
ns.Skin = Skin

local HAS_EUI = type(EllesmereUI) == "table" and type(EllesmereUI.RegisterSkin) == "function"
local OBJECTIVE = { 0.8, 0.8, 0.8 }
local DIM = { 0.55, 0.55, 0.55 }

---------------------------------------------------------------------------------------------------
-- EllesmereUI Quest Tracker access (optional)
---------------------------------------------------------------------------------------------------

local function EQT()
    local registry = type(EllesmereUI) == "table" and rawget(EllesmereUI, "_ModuleNS")
    local module = type(registry) == "table" and rawget(registry, "EllesmereUIQuestTracker")
    local eqt = type(module) == "table" and module.EQT
    return type(eqt) == "table" and eqt or nil
end

local function Call(name, ...)
    local eqt = EQT()
    local fn = eqt and eqt[name]
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then
        return a, b, c, d
    end
end

local function TrackerFont()
    local path = Call("GetFont")
    if type(path) == "string" and path ~= "" then
        return path
    end
end

local function CompletedRGB()
    local r, g, b = Call("GetCompletedRGB")
    if type(r) == "number" then
        return r, g, b
    end
    return 0.251, 1, 0.349
end

local function ZoneRGB()
    local r, g, b = Call("CustomZoneRGB")
    if type(r) ~= "number" then
        r, g, b = Call("GetHeaderRGB")
    end
    if type(r) == "number" then
        return r, g, b
    end
    return 1, 1, 1
end

---------------------------------------------------------------------------------------------------
-- Dispatch: calls made before EUI hands out its skinner wait in a queue
---------------------------------------------------------------------------------------------------

local K = {}
local reported = {}

local function Run(kind, obj, ...)
    local fn = K[kind]
    if not fn then
        return
    end
    local ok, err = pcall(fn, Skin.S, obj, ...)
    if not ok and not reported[kind] then
        reported[kind] = true
        DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Ready To Turn In|r: look (" .. kind .. ") failed: " .. tostring(err))
    end
end

function Skin.Apply(kind, obj, ...)
    if not obj then
        return
    end
    if Skin.S then
        Run(kind, obj, ...)
    elseif HAS_EUI then
        Skin.queue[#Skin.queue + 1] = { kind, obj, select("#", ...), ... }
    end
end

function Skin.IsEUI()
    return Skin.S ~= nil
end

-- Panel.lua sets this: re-render once the look arrives or changes.
Skin.onChange = nil

local function Changed()
    if Skin.onChange then
        pcall(Skin.onChange)
    end
end

if HAS_EUI then
    EllesmereUI.RegisterSkin(ADDON, function(S)
        Skin.S = S
        if S.OnLooksChanged then
            S.OnLooksChanged(Changed)
        end
        local queue = Skin.queue
        Skin.queue = {}
        for _, e in ipairs(queue) do
            Run(e[1], e[2], unpack(e, 4, 3 + e[3]))
        end
        Changed()
    end)
end

---------------------------------------------------------------------------------------------------
-- Fonts
---------------------------------------------------------------------------------------------------

-- The house font through S.Font (it primes EUI's shadow), then the tracker's face at the string's size,
-- as EUI's quest log does. Re-applied each paint: a no-op when the face is already right.
local function Face(S, fs, r, g, b)
    if not fs then
        return
    end
    local path = TrackerFont()
    local current, size, flags = fs:GetFont()
    if not size then
        S.Font(fs, r, g, b)
        return
    end
    if current ~= path then
        S.Font(fs)
        if path then
            local _, flag = S.GetFont()
            fs:SetFont(path, size, flag or flags or "")
        end
    end
    if r then
        fs:SetTextColor(r, g, b)
    end
end

---------------------------------------------------------------------------------------------------
-- Kinds (run once per object)
---------------------------------------------------------------------------------------------------

-- parts: background, border, title, count, empty, note, hint, scrollBar, icon
function K.Panel(S, parts)
    if parts.background then
        parts.background:SetAlpha(0)
    end
    if parts.border then
        parts.border:SetAlpha(0)
    end
    S.Font(parts.title, 1, 1, 1)
    S.Font(parts.count, 0.7, 0.7, 0.7)
    for _, fs in ipairs({ parts.empty, parts.note, parts.hint }) do
        S.Font(fs, DIM[1], DIM[2], DIM[3])
    end
    if parts.scrollBar then
        S.ScrollBar(parts.scrollBar)
    end
end

-- Our side tab, as EUI draws the quest log's own side tabs: the icon on a flat dark bordered box,
-- 10% white hover, the stock tab art faded.
function K.Tab(S, tab, badge)
    local icon = tab.Icon
    for _, region in ipairs({ tab:GetRegions() }) do
        if region ~= icon and region ~= badge and region.GetObjectType and region:GetObjectType() == "Texture" then
            region:SetAlpha(0)
        end
    end
    for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetCheckedTexture", "GetHighlightTexture" }) do
        local fn = tab[getter]
        local texture = fn and fn(tab)
        if texture then
            texture:SetAlpha(0)
        end
    end
    if icon then
        local box = CreateFrame("Frame", nil, tab)
        box:SetPoint("TOPLEFT", icon, "TOPLEFT", -5, 5)
        box:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 5, -5)
        box:SetFrameLevel(math.max(0, tab:GetFrameLevel() - 2))
        S.Panel(box)
        local hover = tab:CreateTexture(nil, "HIGHLIGHT")
        hover:SetColorTexture(1, 1, 1, 0.1)
        hover:SetPoint("TOPLEFT", box, "TOPLEFT")
        hover:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT")
        tab.rtiBox = box
    end
    if badge then
        S.Font(badge, CompletedRGB())
    end
end

-- A zone header: band art gone, 5% white plate and hover, Blizzard's +/- replaced by a sign after the name.
function K.Header(S, header)
    for _, art in ipairs({ header.Band, header.BandHighlight }) do
        if art then
            art:SetAlpha(0)
        end
    end
    local plate = header:CreateTexture(nil, "BACKGROUND")
    plate:SetColorTexture(1, 1, 1, 0.05)
    plate:SetAllPoints()
    local hover = header:CreateTexture(nil, "HIGHLIGHT")
    hover:SetColorTexture(1, 1, 1, 0.05)
    hover:SetAllPoints()
    if header.Collapse then
        header.Collapse:SetAlpha(0)
    end
    header.Sign = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header.Sign:SetJustifyH("LEFT")
    header.rtiSkinned = true
end

function K.Row(S, row)
    if row.Highlight then
        row.Highlight:SetColorTexture(1, 1, 1, 0.05)
    end
    row.rtiSkinned = true
end

---------------------------------------------------------------------------------------------------
-- Paint (every render, only with EUI): colors and fonts that follow the tracker's settings
---------------------------------------------------------------------------------------------------

function Skin.PaintHeader(header, collapsed)
    local S = Skin.S
    if not (S and header.rtiSkinned) then
        return false
    end
    local r, g, b = ZoneRGB()
    Face(S, header.Name, r, g, b)
    Face(S, header.Count, 0.7, 0.7, 0.7)
    Face(S, header.Sign, r, g, b)
    header.Sign:SetText(collapsed and "+" or "-")
    header.Sign:ClearAllPoints()
    local width = header.Name:GetStringWidth() or 0
    header.Sign:SetPoint("LEFT", header.Name, "LEFT", math.ceil(width) + 5, 0)
    header.Sign:Show()
    return true
end

function Skin.PaintRow(row)
    local S = Skin.S
    if not (S and row.rtiSkinned) then
        return false
    end
    Face(S, row.Title, CompletedRGB())
    Face(S, row.Sub, OBJECTIVE[1], OBJECTIVE[2], OBJECTIVE[3])
    Face(S, row.Distance, DIM[1], DIM[2], DIM[3])
    return true
end

---------------------------------------------------------------------------------------------------
-- The tracker's quest card beside the log, in place of the game tooltip
---------------------------------------------------------------------------------------------------

function Skin.ShowCard(row, questID)
    if not Skin.S or not questID then
        return false
    end
    local eqt = EQT()
    if not (eqt and type(eqt.ShowQuestCard) == "function") then
        return false
    end
    if GameTooltip:IsOwned(row) then
        GameTooltip:Hide()
    end
    local ok = pcall(eqt.ShowQuestCard, row, questID, QuestMapFrame)
    return ok
end

-- Hide the card when it is up for one of `owners` (a row hidden under the cursor sends no leave).
-- stale = true: only when that row is hidden now or shows another quest than the card (pooled rows
-- are reused by the next render).
function Skin.HideCard(owners, stale)
    local owner, questID = Call("QuestCardOwner")
    if not owner then
        return
    end
    for _, candidate in ipairs(owners) do
        if candidate == owner then
            local current = candidate.quest and candidate.quest.questID
            if not stale or not candidate:IsShown() or current ~= questID then
                Call("HideQuestCard")
            end
            return
        end
    end
end
