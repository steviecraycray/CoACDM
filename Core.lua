-- CoA Cooldown Manager: saved variables, spec detection, spellbook, spell lists.
local ADDON, ns = ...

local BOOK = BOOKTYPE_SPELL or "spell"
local floor, max, min = math.floor, math.max, math.min
local tinsert, tremove = table.insert, table.remove

-- Bar kinds: "cooldown" (spells, trinkets, items), "buff" (helpful auras on a
-- unit), "debuff" (harmful auras on a unit), "power" (mana, energy, ...),
-- "resource" (stacks of a class or spec), "guardian" (summoned helpers).
local BUILTIN = { "essential", "utility", "buffs", "debuffs", "power", "class", "spec", "guardians" }
ns.BUILTIN = BUILTIN

-- What every bar has; the built-in bars override some of it.
local BAR = {
    enabled = true, kind = "cooldown",
    -- layout
    size = 36, aspect = 1, perRow = 10, spacing = 3, rowSpacing = 3, x = 0, y = 0, grow = "DOWN", align = "CENTER",
    anchor = "", side = "BOTTOM", ax = 0, ay = -4, compact = true,
    -- look
    style = "icon", barWidth = 180, wide = false, texture = "Blizzard", barColor = { 0.2, 0.6, 0.9 }, barName = true, barIcon = true, barBg = 0.5,
    barBgColor = { 0, 0, 0 }, barSide = "LEFT", barFill = "drain", spark = true, nameScale = 1, nameColor = { 1, 1, 1 },
    timer = true, timerScale = 1, timerPos = "CENTER", stackScale = 1, stackPos = "BOTTOMRIGHT",
    keys = true, keyScale = 1, keyPos = "TOPRIGHT",
    timerX = 0, timerY = 0, stackX = 0, stackY = 0, keyX = 0, keyY = 0,
    missingAlpha = 0.45, cdAlpha = 1,
    panel = false, panelColor = { 0, 0, 0 }, panelAlpha = 0.5, panelPad = 4,
    -- visibility
    vis = "always", where = "any", alpha = 1, alphaCombat = 1, hideMounted = false, mouseover = false,
    -- contents
    state = "always", showMissing = false, unit = "player", mine = true, auto = false, autoMax = 60, sort = "list", group = true,
    -- style: border "" = the shared one of the profile
    borderStyle = "", borderSize = 1, borderColor = { 0, 0, 0 }, borderOffset = 0,
    finish = "none", gradient = false, barColor2 = { 0.1, 0.25, 0.6 },
    -- resources (size = height, barWidth = width, spacing = gap between cells)
    track = "", power = "auto", cells = 0, fit = true, powerColor = true, fullColor = { 1, 0.82, 0.2 }, useFull = true, fullGlow = true,
    resText = "auto", resPos = "CENTER", resColor = { 1, 1, 1 }, ticks = 0, lowAt = 0, lowColor = { 1, 0.25, 0.2 }, borderAround = false, strip = true, legend = true, mark = 0, hideEmpty = false, smooth = true,
}
-- Kinds drawn as one bar or a row of cells instead of icons.
function ns.IsRes(b) return b.kind == "power" or b.kind == "resource" end
local BARS = {
    essential = { name = "Essential", size = 42, perRow = 8, y = -150 },
    utility   = { name = "Utility", size = 30, y = -245, anchor = "essential", side = "BOTTOM", ay = -3 },
    buffs     = { name = "Buffs", kind = "buff", mine = false, y = -140, grow = "UP", keys = false,
        style = "bar", size = 22, perRow = 1, anchor = "spec", side = "TOP", ay = 4 },
    debuffs   = { name = "Target debuffs", kind = "debuff", size = 30, x = 280, y = -170, grow = "UP", unit = "target", keys = false },
    -- The resources stand on Essential, one on the other.
    power     = { name = "Power", kind = "power", size = 14, barWidth = 240, y = -147, grow = "UP", anchor = "essential", side = "TOP", ay = 3, keys = false,
        barName = false, barIcon = false, useFull = false, fullGlow = false, barColor = { 0.25, 0.5, 1 } },
    class     = { name = "Class resource", kind = "resource", track = "class", size = 14, barWidth = 240, y = -130, grow = "UP", spacing = 2,
        anchor = "power", side = "TOP", ay = 3, keys = false, barName = false, barIcon = false, barColor = { 0.2, 0.6, 0.9, class = true } },
    spec      = { name = "Spec tracker", kind = "resource", track = "spec", size = 12, barWidth = 240, y = -110, grow = "UP", spacing = 2,
        anchor = "class", side = "TOP", ay = 3, keys = false, barName = false, barIcon = false, barColor = { 0.35, 0.75, 0.9 } },
    guardians = { name = "Summons", kind = "guardian", size = 32, x = -280, y = -170, grow = "UP", auto = true, autoMax = 600, keys = false },
}
-- Colours of the cells an Oath gives; by the end of the aura's name.
ns.PARTS = { "Righteous Lunge", "Condemn", "Retribution", "Holy Cleave", "Vindication", "Quickpalm" }
local DEFAULTS = {
    -- the least free space between bars, icons and cells, frames included
    gap = 1, apart = true, borderInside = false,
    -- one block: bars on top of each other share the least gap, their width and
    -- one shadow; loose = where bars stood before they were joined to it
    glue = true, loose = {},
    -- the client's own display of a class resource goes while a bar shows the same
    hideClient = true,
    powerColors = { MANA = { 0.25, 0.5, 1 }, RAGE = { 0.9, 0.2, 0.2 }, FOCUS = { 1, 0.6, 0.3 }, ENERGY = { 1, 0.88, 0.3 }, RUNIC_POWER = { 0.2, 0.8, 1 } },
    partColors = { ["Righteous Lunge"] = { 1, 0.78, 0.2 }, Condemn = { 0.92, 0.28, 0.22 }, Retribution = { 0.3, 0.6, 1 },
        ["Holy Cleave"] = { 0.3, 0.82, 0.42 }, Vindication = { 0.72, 0.42, 0.95 }, Quickpalm = { 0.35, 0.85, 0.85 } },
    locked = true,
    -- look shared by all bars
    font = "Expressway", outline = "OUTLINE", border = 1, borderStyle = "Pixel", borderOffset = 0, borderColor = { 0, 0, 0 }, zoom = 0.08,
    swipe = 0.8, desaturate = true, decimals = 3, colorTimer = true, activeColor = { 1, 0.82, 0.2 },
    timerColor = { 1, 1, 1 }, soonColor = { 1, 0.85, 0.2 }, urgentColor = { 1, 0.3, 0.25 }, soonAt = 10, urgentAt = 3,
    stackColor = { 1, 1, 1 }, keyColor = { 0.85, 0.85, 0.85 },
    glowType = "pulse", glowColor = { 1, 0.85, 0.3 },
    -- behaviour
    showGCD = true, showActive = true, showDebuff = false, rangeColor = true, procGlow = true, tooltips = false,
    snap = true, grid = true,
    -- recommended spells go on the bars as the character learns them
    autoAdd = true,
    -- the accent of the options window
    uiColor = { 1, 1, 1, class = true },
    pulse = { enabled = true, all = false, min = 20, size = 90, alpha = 0.8, x = 0, y = 60 },
    order = {},
    bars = {},
    reminders = {
        enabled = true, size = 40, spacing = 6, x = 0, y = 170, labels = true, glow = true,
        combat = false, resting = true, mounted = false,
        group = true, threat = true, weapon = true, pet = false,
        single = false, names = "single", nameMax = 8, nameClass = true, nameColor = { 1, 1, 1 },
        food = true, flask = true, consumables = "raid",
    },
}

local function Copy(t)
    if type(t) ~= "table" then return t end
    local o = {}
    for k, v in pairs(t) do o[k] = Copy(v) end
    return o
end
ns.Copy = Copy
-- Fills the gaps of dst from src; a value of another type counts as a gap
-- (imported or damaged settings).
local function Merge(dst, src)
    for k, v in pairs(src) do
        if type(dst[k]) ~= type(v) then
            dst[k] = Copy(v)
        elseif type(v) == "table" then
            -- A colour is one value: one without the class flag is meant so.
            if type(v[1]) == "number" and #v == 3 then
                for i = 1, 3 do if type(dst[k][i]) ~= "number" then dst[k][i] = v[i] end end
            else
                Merge(dst[k], v)
            end
        end
    end
end

function ns.BarDefaults(id)
    local d = Copy(BAR)
    for k, v in pairs(BARS[id] or {}) do d[k] = v end
    return d
end
-- A colour is { r, g, b }, with class = true the class colour of the character
-- (the three numbers then wait for the day it is switched off).
function ns.ClassColor(class) -- of another player: class = their class token
    class = class or ns.class
    if not class then return 1, 1, 1 end
    local c = (CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[class]) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class])
    if type(c) == "table" and type(c.r) == "number" then return c.r, c.g, c.b end
    return 0.2, 0.84, 0.65
end
function ns.Color(c)
    if c.class then return ns.ClassColor() end
    return c[1], c[2], c[3]
end
local CHOICES = {
    kind = { cooldown = 1, buff = 1, debuff = 1, power = 1, resource = 1, guardian = 1 },
    grow = { UP = 1, DOWN = 1, LEFT = 1, RIGHT = 1 },
    align = { CENTER = 1, START = 1, END = 1 },
    side = { TOP = 1, BOTTOM = 1, LEFT = 1, RIGHT = 1 },
    style = { icon = 1, bar = 1 }, barSide = { LEFT = 1, RIGHT = 1 },
    resPos = { LEFT = 1, CENTER = 1, RIGHT = 1 }, finish = { none = 1, gloss = 1, shade = 1 },
}
local LIMITS = { borderSize = { 0, 8 }, borderOffset = { -10, 20 }, lowAt = { 0, 100 }, ticks = { 0, 20 }, cells = { 0, 40 }, mark = { 0, 100 }, size = { 3, 200 }, aspect = { 0.3, 2 }, perRow = { 1, 40 }, spacing = { -10, 100 }, rowSpacing = { -10, 100 }, nameScale = { 0.2, 4 }, panelPad = { 0, 100 },
    barWidth = { 20, 600 }, timerScale = { 0.2, 4 }, stackScale = { 0.2, 4 }, keyScale = { 0.2, 4 } }
-- Icons or timer bars. Each keeps its own size and number per row.
function ns.SetBarStyle(b, style)
    local cur = b.style or "icon"
    if cur == style then return end
    local o = type(b.other) == "table" and b.other or {}
    b.other = { size = b.size, perRow = b.perRow }
    b.style = style
    b.size = tonumber(o.size) or (style == "bar" and 22 or 36)
    b.perRow = tonumber(o.perRow) or (style == "bar" and 1 or 10)
end
local RESOURCE = { power = true, class = true, spec = true, guardians = true }
-- Makes a profile complete and safe to draw.
local function Complete(p)
    -- Since revision 3 the Buffs bar shows timer bars.
    if (tonumber(p.rev) or 0) < 3 then
        local b = type(p.bars) == "table" and p.bars.buffs
        if type(b) == "table" then ns.SetBarStyle(b, "bar") end
    end
    -- Revision 4 brought the resources above Essential. Bars from before keep
    -- their place, except those that stood right there: they move on top.
    local before = (tonumber(p.rev) or 0) < 4 and type(p.bars) == "table" and type(p.bars.essential) == "table"
    if before then
        for _, b in pairs(p.bars) do
            if type(b) == "table" and b.anchor == nil then b.anchor = "" end
        end
    end
    local five = (tonumber(p.rev) or 0) < 5
    -- Revision 6 brought the block. What was made before keeps its look.
    if (tonumber(p.rev) or 0) < 6 and type(p.bars) == "table" and p.glue == nil then
        p.glue = false
        local u = p.bars.utility
        if type(u) ~= "table" then p.bars.utility = { anchor = "" } elseif u.anchor == nil then u.anchor = "" end
    end
    p.rev = 6
    Merge(p, DEFAULTS)
    p.gap = math.min(20, max(1, p.gap))
    for _, id in ipairs(BUILTIN) do
        if type(p.bars[id]) ~= "table" then p.bars[id] = {} end
    end
    for id, b in pairs(p.bars) do
        if type(id) ~= "string" or type(b) ~= "table" then
            p.bars[id] = nil
        else
            local d = ns.BarDefaults(id)
            if b.rowSpacing == nil then b.rowSpacing = b.spacing end
            Merge(b, d)
            if type(b.name) ~= "string" then b.name = id end
            for k, set in pairs(CHOICES) do if not set[b[k]] then b[k] = d[k] end end
            for k, l in pairs(LIMITS) do b[k] = math.min(l[2], max(l[1], b[k])) end
            b.perRow = floor(b.perRow)
        end
    end
    if before then
        local e = p.bars.essential
        for id, b in pairs(p.bars) do
            if not RESOURCE[id] and id ~= "essential" then
                local on = b.anchor == "" and b.grow == "UP" and math.abs(b.x - e.x) < 60 and b.y > e.y - 25 and b.y < e.y + 50
                if e.grow == "DOWN" and on then b.anchor, b.side, b.ax, b.ay = "spec", "TOP", 0, 4
                elseif b.anchor == "essential" and b.side == "TOP" then b.anchor = "spec" end
            end
        end
    end
    -- Revision 5: frames no longer reach into each other, so rows with thick
    -- ones are longer. Timer bars set to the length of the row they stand on
    -- follow it from now on.
    if five then
        for _, b in pairs(p.bars) do
            local to, hops = p.bars[b.anchor], 0
            while to and ns.IsRes(to) and hops < 9 do to, hops = p.bars[to.anchor], hops + 1 end
            if to and b.style == "bar" and (b.side == "TOP" or b.side == "BOTTOM") and not ns.IsRes(b)
                and math.abs(to.perRow * (to.size + to.spacing) - to.spacing - b.barWidth) <= 4 then b.wide = true end
        end
    end
    local order, has = {}, {}
    local function Add(id)
        if p.bars[id] and not has[id] then has[id] = true; order[#order + 1] = id end
    end
    for _, id in ipairs(BUILTIN) do Add(id) end
    for _, id in ipairs(p.order) do Add(id) end
    local rest = {}
    for id in pairs(p.bars) do if not has[id] then rest[#rest + 1] = id end end
    table.sort(rest)
    for _, id in ipairs(rest) do Add(id) end
    p.order = order
    return p
end

--------------------------------------------------------------------------------
--  Shared media (LibSharedMedia when another addon brings it)
--------------------------------------------------------------------------------
local ART = "Interface\\AddOns\\CoACDM\\Media\\"
ns.ART = ART
local MEDIA = {
    font = { ["Friz Quadrata"] = "Fonts\\FRIZQT__.TTF", ["Arial Narrow"] = "Fonts\\ARIALN.TTF",
        ["Skurri"] = "Fonts\\SKURRI.TTF", ["Morpheus"] = "Fonts\\MORPHEUS.TTF", ["Expressway"] = false },
    statusbar = { ["Blizzard"] = "Interface\\TargetingFrame\\UI-StatusBar", ["Flat"] = "Interface\\Buttons\\WHITE8X8",
        ["Raid"] = "Interface\\RaidFrame\\Raid-Bar-Hp-Fill",
        ["Smooth"] = ART .. "smooth", ["Glass"] = ART .. "glass", ["Satin"] = ART .. "satin", ["Stripes"] = ART .. "stripes", ["Ridge"] = ART .. "ridge" },
    -- { file, size of a tile at width 1, share of it outside the icon, a line as
    -- well, share of the tile that is seen outside (a shadow counts by half),
    -- share to step in so that the line lies on the edge (else the one before) }
    border = { ["Pixel"] = {}, ["Shadow"] = { ART .. "shadow", 5, 1, nil, 0.4 }, ["Pixel + shadow"] = { ART .. "shadow", 5, 1, true, 0.4 },
        ["Double"] = { ART .. "double", 8, 1, nil, 0.375 }, ["Bevel"] = { ART .. "bevel", 8, 1, nil, 0.5 },
        ["Blizzard"] = { "Interface\\Tooltips\\UI-Tooltip-Border", 8, 0.3, nil, 0.22, 0.11 },
        ["Gold"] = { "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", 10, 0.4, nil, 0.3 } },
    -- client sounds by name
    sound = { ["Raid warning"] = "RaidWarning", ["Boss emote"] = "RaidBossEmoteWarning", ["Ready check"] = "ReadyCheck",
        ["Alarm"] = "AlarmClockWarning3", ["Map ping"] = "MapPing", ["Whisper"] = "TellMessage",
        ["Queue ready"] = "PVPTHROUGHQUEUE", ["Queue joined"] = "PVPENTERQUEUE", ["Invite"] = "igPlayerInvite",
        ["Quest done"] = "igQuestListComplete", ["Coins"] = "LOOTWINDOWCOINSOUND", ["Auction"] = "AuctionWindowOpen" },
}
local function LSM()
    return type(LibStub) == "table" and LibStub("LibSharedMedia-3.0", true) or nil
end
-- Expressway may not be passed on with an addon, so it is looked for: a copy put
-- into the folder Media, or the one another addon brings (switched on or not).
local EXPRESSWAY = { ART .. "Expressway.ttf", "Interface\\AddOns\\DragonUI\\Fonts\\expressway.ttf",
    "Interface\\AddOns\\ElvUI\\Media\\Fonts\\Expressway.ttf", "Fonts\\Expressway.ttf" }
local expressway
local function Expressway()
    if expressway then return expressway end
    local fs = UIParent:CreateFontString(nil, "BACKGROUND")
    fs:Hide()
    for _, file in ipairs(EXPRESSWAY) do
        if fs:SetFont(file, 12, "") then expressway = file return file end
    end
    local lib = LSM()
    local file = lib and lib:Fetch("font", "Expressway", true)
    ns.noExpressway = not file or nil
    expressway = file or MEDIA.font["Arial Narrow"]
    return expressway
end
function ns.Media(kind, name)
    local own = MEDIA[kind][name]
    if own == false then return Expressway() end
    if own and ns.artMissing then
        if kind == "border" and own[1] and own[1]:find(ART, 1, true) then return MEDIA.border.Pixel end
        if kind == "statusbar" and own:find(ART, 1, true) then return MEDIA.statusbar.Blizzard end
    end
    if own then return own end
    local lib = LSM()
    local path = lib and lib:Fetch(kind, name, true)
    if path and kind ~= "border" then return path, true end
    if kind == "border" then return path and { path, 8, 0.3, nil, 0.25 } or nil end
    if kind == "font" then return MEDIA.font["Friz Quadrata"] end
    if kind == "statusbar" then return MEDIA.statusbar.Blizzard end
end
function ns.MediaList(kind)
    local out, has = {}, {}
    for n in pairs(MEDIA[kind]) do out[#out + 1] = n; has[n] = true end
    local lib = LSM()
    if lib then
        for _, n in ipairs(lib:List(kind) or {}) do
            if not has[n] and n ~= "None" then out[#out + 1] = n end
        end
    end
    table.sort(out)
    return out
end
function ns.PlayAlert(name)
    if not name then return end
    local v, isFile = ns.Media("sound", name)
    if not v then return end
    if isFile then PlaySoundFile(v) else PlaySound(v) end
end
function ns.Font(fs, size)
    local flags = ns.db.outline
    if flags == "NONE" then flags = "" end
    if not fs:SetFont(ns.Media("font", ns.db.font), size, flags) then
        fs:SetFont(MEDIA.font["Friz Quadrata"], size, flags)
    end
end

--------------------------------------------------------------------------------
--  Whole pixels, and the room that frames take
--------------------------------------------------------------------------------
-- One pixel of the screen in units of the interface. Sizes and places are
-- multiples of it: lines of the same width look the same everywhere.
ns.px = 1
function ns.UpdatePixel()
    local h = tonumber((tostring(GetCVar and GetCVar("gxResolution") or ""):match("x(%d+)")))
    local s = UIParent:GetEffectiveScale()
    local px = h and h > 0 and s and s > 0 and 768 / h / s or 1
    ns.px = px > 0.2 and px < 3 and px or 1
end
local function Snap(v) return floor(v / ns.px + 0.5) * ns.px end
ns.Snap = Snap

local BLACK, SHADOW = { 0, 0, 0 }, { [ART .. "shadow"] = true }
-- The shadow around a bar of a block: file, tile, colour.
function ns.ShadeOf(c)
    local db = ns.db
    if not db.glue or ns.artMissing then return end
    local style, size, color = c.borderStyle, c.borderSize, c.borderColor
    if style == "" then style, size, color = db.borderStyle, db.border, db.borderColor end
    local def = size > 0 and style ~= "None" and ns.Media("border", style)
    if def and SHADOW[def[1]] then return def[1], def[2] * max(ns.px, Snap(size)), color end
end
-- What a frame turned inwards takes from the top and the bottom of a bar.
function ns.Ring(c)
    if not ns.db.glue then return 0 end
    local def, size = ns.FrameOf(c)
    return def and def[1] and Snap(def[2] * size * def[5]) or 0
end
-- The frame of a bar's settings: picture, width, colour, distance, how far the
-- picture lies outside, and how much of that is seen.
function ns.FrameOf(c)
    local db = ns.db
    local style, size, color, o = c.borderStyle, c.borderSize, c.borderColor, c.borderOffset
    if style == "" then style, size, color, o = db.borderStyle, db.border, db.borderColor, db.borderOffset end
    if size <= 0 or style == "None" then return nil, 0, color, 0, 0, 0 end
    local def = ns.Media("border", style) or MEDIA.border.Pixel
    size = max(ns.px, Snap(size))
    if not def[1] then return def, size, color, Snap(o), 0, max(0, Snap(o)) end
    local tile = def[2] * size
    if db.glue then
        -- A shadow goes around the whole bar (ns.ShadeOf), a thick frame inwards.
        if def[3] == 1 and SHADOW[def[1]] then return MEDIA.border.Pixel, ns.px, def[4] and BLACK or color, 0, 0, 0 end
        o = min(o, 0) - tile * (def[6] or def[5])
        return def, size, color, Snap(o), Snap(tile * def[3] + o), 0
    elseif db.borderInside and not def[4] then o = o - tile * def[5] end
    return def, size, color, Snap(o), Snap(tile * def[3] + o), max(0, math.ceil((tile * def[5] + o) / ns.px - 0.05) * ns.px)
end
-- The least free space, and the space from icon to icon in a bar for the
-- distance v of its settings.
-- In a block the distances of the settings rest, except to the side (free).
function ns.Gap(v, free) return max(ns.px, Snap(max(ns.db.gap, (free or not ns.db.glue) and v or 0))) end
function ns.Inner(c, v)
    local _, _, _, _, _, out = ns.FrameOf(c)
    return 2 * out + ns.Gap(v)
end
-- How far a bar reaches beyond its icons.
function ns.Reach(c)
    local _, _, _, _, _, out = ns.FrameOf(c)
    return c.panel and max(out, Snap(c.panelPad)) or out
end

function ns.Print(...)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33d6a6CoA CDM|r " .. strjoin(" ", tostringall(...)))
end

--------------------------------------------------------------------------------
--  Errors: kept for /ccdm errors, told once each
--------------------------------------------------------------------------------
ns.errors = {}
function ns.Fail(where, err)
    err = where .. ": " .. tostring(err)
    for _, e in ipairs(ns.errors) do if e.text == err then e.n = e.n + 1 return end end
    if #ns.errors >= 20 then return end
    tinsert(ns.errors, { text = err, n = 1 })
    ns.Print("|cffff7070Error|r in", where .. ".", "Type /ccdm errors to see and copy it.")
    if ns.ShowErrorCount then ns.ShowErrorCount() end
end
-- Files that came while the game was running stay unknown to it until it is
-- started again.
local function FindArt()
    local t = UIParent:CreateTexture(nil, "BACKGROUND")
    t:SetTexture(ART .. "dot")
    ns.artMissing = not t:GetTexture() or nil
    t:SetTexture(nil)
    t:SetTexture(ART .. "glyphs")
    ns.glyphsMissing = not t:GetTexture() or nil
    t:SetTexture(nil)
    t:Hide()
    if ns.glyphsMissing then ns.Print("New pictures came with the last update. |cffffd200Close the game completely and start it again|r to see them; until then simple ones take their place.") end
end

--------------------------------------------------------------------------------
--  Callbacks between the files
--------------------------------------------------------------------------------
local listeners = {}
function ns.On(msg, fn)
    listeners[msg] = listeners[msg] or {}
    tinsert(listeners[msg], fn)
end
function ns.Fire(msg, ...)
    local l = listeners[msg]
    if l then for i = 1, #l do l[i](...) end end
end

--------------------------------------------------------------------------------
--  Spellbook
--------------------------------------------------------------------------------
-- ns.known[name] = { name, spellID, index, tab, general }; the highest rank wins
-- (ranks are listed lowest first). general = not from a tab of the class.
-- The 164 teleports named so are of no use on any bar.
function ns.Useless(name) return name:find("^Stone of Retreat") ~= nil end
ns.known, ns.knownOrder = {}, {}
-- While the client loads or changes the spec its book is empty or shorter for a
-- moment. It then raises an error ("Invalid spell slot") for a spell it does not
-- find, where others return nothing. first = whether it answered at all.
function ns.Ask(fn, ...)
    if not fn then return false end
    return pcall(fn, ...)
end
local function Tell(fn, ...)
    local ok, a = ns.Ask(fn, ...)
    return ok and a or nil
end
ns.Tell = Tell
-- Name and icon of a spell, or nothing.
function ns.SpellInfo(s)
    local ok, name, _, icon = ns.Ask(GetSpellInfo, s)
    if ok then return name, icon end
end
local GetBookName = GetSpellName or GetSpellBookItemName
local bookSig

function ns.ReadSpellbook()
    local known, order, sig = {}, {}, {}
    for tab = 1, (GetNumSpellTabs and GetNumSpellTabs() or 0) do
        local tabName, _, offset, num = GetSpellTabInfo(tab)
        local general = tab == 1 or tabName == (GENERAL or "General")
        offset, num = offset or 0, num or 0
        for i = offset + 1, offset + num do
            local name = Tell(GetBookName, i, BOOK)
            if name and not ns.Useless(name) and not Tell(IsPassiveSpell, i, BOOK) then
                local link = Tell(GetSpellLink, i, BOOK)
                local id = type(link) == "string" and tonumber(link:match("spell:(%d+)"))
                if id then
                    local e = known[name]
                    if not e then
                        e = { name = name }
                        known[name] = e
                        order[#order + 1] = name
                    end
                    e.spellID, e.index, e.tab, e.general = id, i, tab, general
                    sig[#sig + 1] = id
                end
            end
        end
    end
    local s = table.concat(sig, ",")
    -- The book is empty for a moment on loading screens: keep the last one.
    if #order == 0 or s == bookSig then return false end
    bookSig = s
    ns.known, ns.knownOrder = known, order
    return true
end

-- Base cooldown in seconds (0 = none known).
function ns.BaseCooldown(name)
    local e = ns.known[name]
    if e and GetSpellBaseCooldown then
        local ok, ms = pcall(GetSpellBaseCooldown, e.spellID)
        ms = ok and tonumber(ms)
        if ms and ms > 0 then return ms / 1000 end
    end
    return 0
end

--------------------------------------------------------------------------------
--  Entries: a spell name, "slot:13" (equipped item) or "item:12345"
--------------------------------------------------------------------------------
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
function ns.EntryInfo(entry)
    local slot = entry:match("^slot:(%d+)$")
    if slot then
        slot = tonumber(slot)
        local name = GetInventoryItemLink("player", slot)
        name = name and name:match("%[(.-)%]")
        return name or (slot == 13 and "Trinket 1" or "Trinket 2"), GetInventoryItemTexture("player", slot) or QUESTION, "slot", slot
    end
    local item = entry:match("^item:(%d+)$")
    if item then
        item = tonumber(item)
        local name, _, _, _, _, _, _, _, _, icon = GetItemInfo(item)
        return name or entry, icon or (GetItemIcon and GetItemIcon(item)) or QUESTION, "item", item
    end
    local pet = entry:match("^pet:(.+)$") -- a buff on the pets of the player
    if pet then
        local name, icon, _, id = ns.EntryInfo(pet)
        return name .. " (pet)", icon, "spell", ns.PetAuras[pet] or ns.char.seenPet[pet] or id
    end
    if entry == "Summons" then return entry, "Interface\\Icons\\Ability_Hunter_BeastCall", "text" end -- the example
    local nth = entry:match("^(.+)#%d+$") -- one of several summons of a name
    if nth then return ns.EntryInfo(nth) end
    local e = ns.known[entry]
    local id = e and e.spellID or ns.char.summons[entry] or ns.AuraIDs[entry] or ns.char.seen[entry] or ns.char.seenDebuffs[entry]
        or (ns.SpellIDs[ns.class] or {})[entry]
    local icon
    if id then icon = select(2, ns.SpellInfo(id)) end
    if not icon then icon = select(2, ns.SpellInfo(entry)) end
    return entry, icon or QUESTION, "spell", id
end

-- Whether this character can have a permanent pet, and its spell if there is
-- only one to choose.
function ns.PetSpell()
    local spell, n = nil, 0
    for name, sure in pairs(ns.PetSpells) do
        if ns.known[name] and (sure == true or ns.char.hadPet) then spell, n = name, n + 1 end
    end
    return n > 0, n == 1 and spell or nil
end

function ns.EntryUsable(entry)
    local slot = entry:match("^slot:(%d+)$")
    if slot then
        local link = GetInventoryItemLink("player", tonumber(slot))
        return link and GetItemSpell(link) and true or false
    end
    local item = entry:match("^item:(%d+)$")
    if item then return (GetItemCount(tonumber(item)) or 0) > 0 end
    return ns.known[entry] ~= nil
end

--------------------------------------------------------------------------------
--  Specialization
--------------------------------------------------------------------------------
local _, CLASS = UnitClass("player")
ns.class = CLASS

-- The spec whose logged spells fit the spellbook best. A spell shared by
-- several specs of the class counts less.
local function GuessSpec()
    local specs = ns.Specs[ns.class]
    if not specs then return nil end
    local shared = {}
    for _, d in pairs(specs) do
        for _, l in ipairs({ "cd", "util" }) do
            for _, n in ipairs(d[l]) do shared[n] = (shared[n] or 0) + 1 end
        end
    end
    local best, bestScore
    for name, d in pairs(specs) do
        local score, total = 0, 0
        for _, l in ipairs({ "cd", "util" }) do
            for _, n in ipairs(d[l]) do
                local w = 1 / (shared[n] * shared[n])
                total = total + w
                if ns.known[n] then score = score + w end
            end
        end
        for _, n in ipairs(d.more) do if ns.known[n] then score = score + 1 end end
        score = score / (total + 2)
        if score > 0 and (not best or score > bestScore or (score == bestScore and name < best)) then
            best, bestScore = name, score
        end
    end
    return best
end

local function SpecNameFromAPI(id)
    local specs = ns.Specs[ns.class]
    if not specs then return nil end
    for _, fn in ipairs({ GetSpecializationInfo or false, GetSpecializationInfoByID or false }) do
        if type(fn) == "function" then
            local r = { pcall(fn, id) }
            if r[1] then
                for i = 2, 8 do
                    if type(r[i]) == "string" and specs[r[i]] then return r[i] end
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
--  Resources and trackers
--------------------------------------------------------------------------------
-- What a resource bar follows: "class" or "spec" (picked by the addon), an aura
-- ID or an aura name. The choice belongs to the character and its spec.
function ns.TrackChoice(bar)
    local t = ns.char.track[ns.specKey or 0]
    return t and t[bar] or ns.db.bars[bar].track
end
function ns.SetTrackChoice(bar, v)
    local k = ns.specKey or 0
    ns.char.track[k] = ns.char.track[k] or {}
    ns.char.track[k][bar] = v ~= ns.db.bars[bar].track and v or nil
    ns.Fire("STYLE")
end
-- The IDs the addon would use, best first.
function ns.TrackList(which)
    local c = ns.SpecTrack[ns.class]
    c = c and ns.spec and c[ns.spec]
    return c and c[which] or {}
end
local own = {}
-- The definition for a bar and whether the character ever had it.
function ns.TrackFor(bar)
    local v = ns.TrackChoice(bar)
    if v == "class" or v == "spec" then
        local l = ns.TrackList(v)
        local first
        for _, id in ipairs(l) do
            local d = ns.Tracker[id]
            if not d.passive then
                if ns.char.had[id] then return d, id, true end
                first = first or id
            end
        end
        return ns.Tracker[first or 0], first, false
    end
    local id = tonumber(v)
    if id and ns.Tracker[id] then return ns.Tracker[id], id, true end
    if v == "" then return nil end
    -- one the user named
    local d = own[v]
    if not d then d = { max = 5, own = true }; own[v] = d end
    d.name = id and ns.SpellInfo(id) or v
    d.target = ns.char.trackTarget[v]
    return d, id, true
end

-- Sets ns.specKey (key of the saved lists) and ns.spec (name in ns.Specs).
-- CoA answers no spec right after login: the character's last one stands in.
function ns.UpdateSpec()
    local char = ns.char
    local id = GetSpecialization and GetSpecialization()
    if type(id) ~= "number" or id < 1 then id = char.lastSpec end
    if id then char.lastSpec = id end
    local key = id or 0
    -- Lists edited before the client ever named a spec move to it.
    if id and char.lists[0] then
        if not char.lists[id] then char.lists[id] = char.lists[0] end
        char.lists[0] = nil
    end
    local name = char.specOverride[key] or (id and SpecNameFromAPI(id)) or GuessSpec()
    local changed = key ~= ns.specKey or name ~= ns.spec
    ns.specKey, ns.spec = key, name
    return changed
end
-- name: whose default spells to use, "" = as detected.
function ns.SetSpec(name)
    ns.char.specOverride[ns.specKey or 0] = name ~= "" and name or nil
    ns.UpdateSpec()
    ns.Refresh(true)
end
function ns.SpecData()
    local c = ns.Specs[ns.class]
    return c and ns.spec and c[ns.spec] or nil
end

--------------------------------------------------------------------------------
--  Spell lists
--------------------------------------------------------------------------------
-- Essential, Utility and Buffs start with what the spec has for itself. What the
-- whole class shares, racials, professions and trinkets are on offer in the
-- options, never on a bar by themselves.
-- Recommended spells the character met while they were added by themselves, or
-- that the user put on a bar or took off one: [name] = true, by spec.
local function Met()
    local key = ns.specKey or 0
    if not ns.char.met[key] then ns.char.met[key] = {} end
    return ns.char.met[key]
end
-- all: also what waits because the user does not want new spells by themselves.
local function DefaultList(bar, all)
    local d, out, has = ns.SpecData(), {}, {}
    local cooldown = bar == "essential" or bar == "utility"
    if cooldown and not all then
        -- What the user put on an edited bar does not come back on this one.
        for id, l in pairs(ns.char.lists[ns.specKey or 0] or {}) do
            if id ~= bar and ns.db.bars[id] and ns.db.bars[id].kind == "cooldown" then
                for _, n in ipairs(l) do has[n] = true end
            end
        end
    end
    local waits = cooldown and not all and not ns.db.autoAdd and Met()
    local function Add(n)
        if not has[n] and not (waits and not waits[n]) then has[n] = true; out[#out + 1] = n end
    end
    local function AddAll(l) for _, n in ipairs(l or {}) do Add(n) end end
    if not d then return out end
    if bar == "buffs" then AddAll(d.buff)
    elseif bar == "debuffs" then AddAll(d.debuff)
    elseif bar == "essential" or bar == "utility" then
        local ess = bar == "essential"
        AddAll(ess and d.cd or d.util)
        -- Not seen in the logs: once the character knows it, by its cooldown.
        for _, n in ipairs(d.more) do
            if ns.known[n] then
                local cd = ns.BaseCooldown(n)
                if cd >= 3 and (cd < 60) == ess then Add(n) end
            end
        end
    end
    return out
end

-- The list of a bar: the user's own once edited, else the spec default, which
-- follows the spellbook as the character learns spells. Unknown spells stay in
-- a saved list (a late spellbook must not lose them); the bars skip them.
function ns.Recommended(bar) return DefaultList(bar, true) end
local defaultCache = {}
function ns.WipeDefaults() wipe(defaultCache) end
function ns.GetList(bar)
    local l = ns.char.lists[ns.specKey or 0]
    if l and l[bar] then return l[bar], true end
    if not defaultCache[bar] then defaultCache[bar] = DefaultList(bar) end
    return defaultCache[bar], false
end
local function EditList(bar)
    local lists = ns.char.lists
    local key = ns.specKey or 0
    lists[key] = lists[key] or {}
    if not lists[key][bar] then
        local copy = {}
        for i, n in ipairs(ns.GetList(bar)) do copy[i] = n end
        lists[key][bar] = copy
    end
    return lists[key][bar]
end
function ns.IndexOf(list, entry)
    for i = 1, #list do if list[i] == entry then return i end end
end
-- Bars that share their contents: a spell sits on one of them only.
local function Family(id)
    local b = ns.db.bars[id]
    if not b then return "?" end
    return b.kind == "cooldown" and "cooldown" or b.kind .. b.unit
end
local function ResBase(b)
    b.size, b.barWidth, b.spacing, b.barName, b.barIcon = 14, 240, 2, false, false
    if b.kind == "power" then b.useFull, b.fullGlow = false, false end
end
-- Any change to a cooldown bar freezes Essential and Utility: their defaults
-- depend on each other.
local function Freeze(bar)
    if Family(bar) == "cooldown" then EditList("essential"); EditList("utility") end
end
function ns.AddEntry(bar, entry, pos)
    Freeze(bar)
    if Family(bar) == "cooldown" then Met()[entry] = true end
    for _, id in ipairs(ns.db.order) do
        if id ~= bar and Family(id) == Family(bar) and ns.IndexOf(ns.GetList(id), entry) then
            local o = EditList(id)
            tremove(o, ns.IndexOf(o, entry))
        end
    end
    local l = EditList(bar)
    local at = ns.IndexOf(l, entry)
    if at then
        tremove(l, at)
        if pos and pos > at then pos = pos - 1 end
    end
    if pos and pos <= #l then tinsert(l, pos, entry) else l[#l + 1] = entry end
    local o = ns.IconOpts(bar, entry)
    if o then o.never = nil end
    ns.WipeDefaults()
    ns.Fire("LISTS")
end
function ns.RemoveEntry(bar, entry)
    Freeze(bar)
    if Family(bar) == "cooldown" then Met()[entry] = true end
    local l = EditList(bar)
    local at = ns.IndexOf(l, entry)
    if at then tremove(l, at) end
    -- Or the bar would add it again on its own.
    if ns.db.bars[bar].auto then ns.IconOpts(bar, entry, true).never = true end
    ns.WipeDefaults()
    ns.Fire("LISTS")
end

-- Options of one spell, kept per character. Cooldowns and auras of the same
-- name have their own; they follow the spell from bar to bar.
function ns.IconOpts(bar, entry, create)
    local b = ns.db.bars[bar]
    if b and b.kind == "guardian" and entry:find("#", 1, true) then entry = entry:gsub("#%d+$", "") end
    local key = (b and b.kind ~= "cooldown" and "a:" or "c:") .. entry
    local o = ns.char.icons[key]
    if not o and create then o = {}; ns.char.icons[key] = o end
    return o
end
function ns.SetIconOpt(bar, entry, key, value)
    local o = ns.IconOpts(bar, entry, true)
    o[key] = value
    if ns.db.bars[bar].kind == "guardian" then entry = entry:gsub("#%d+$", "") end
    if not next(o) then ns.char.icons[(ns.db.bars[bar].kind ~= "cooldown" and "a:" or "c:") .. entry] = nil end
    ns.Fire("STYLE")
end

function ns.ResetList(bar)
    local l = ns.char.lists[ns.specKey or 0]
    if l then l[bar] = nil end
    if bar == "essential" or bar == "utility" then
        for _, n in ipairs(DefaultList(bar, true)) do if ns.known[n] then Met()[n] = true end end
    end
    ns.WipeDefaults()
    ns.Fire("LISTS")
end

-- Puts recommended spells the character has just learned on their bar: on one the
-- user has edited at its end, on others they stand by themselves. Without
-- autoAdd they stay under Available. Returns what is new, by the bar's name.
local older = {} -- specs whose lists are from before this was noted
local function Learn()
    if not ns.SpecData() or not next(ns.known) then return end
    local key = ns.specKey or 0
    local saved = ns.char.lists[key] or {}
    if not ns.char.met[key] and (saved.essential or saved.utility) then older[key] = true end
    local met, news = Met(), {}
    for _, bar in ipairs({ "essential", "utility" }) do
        for _, n in ipairs(DefaultList(bar, true)) do
            if ns.known[n] and not met[n] then
                local on
                for _, id in ipairs(ns.db.order) do
                    if saved[id] and Family(id) == "cooldown" then
                        local at = ns.IndexOf(saved[id], n)
                        if at and not ns.db.autoAdd and not older[key] then tremove(saved[id], at) else on = on or at end
                    end
                end
                if ns.db.autoAdd or older[key] then
                    met[n] = true
                    if saved[bar] and not on and not older[key] then tinsert(saved[bar], n); on = true end
                    if on or not saved[bar] then
                        local name = ns.db.bars[bar].name
                        news[name] = (news[name] and news[name] .. ", " or "") .. n
                    end
                end
            end
        end
    end
    ns.WipeDefaults()
    return news
end
function ns.SetAutoAdd(on)
    if not on then Learn() end -- what is there now stays
    ns.db.autoAdd = on and true or false
    Learn()
    ns.Fire("LISTS")
end

--------------------------------------------------------------------------------
--  Bars of the profile
--------------------------------------------------------------------------------
function ns.NewBar(kind, name)
    local n = 1
    while ns.db.bars["custom" .. n] do n = n + 1 end
    local id = "custom" .. n
    local b = ns.BarDefaults(id)
    b.kind, b.name = kind, name or ("Bar " .. n)
    b.y = 40
    if kind ~= "cooldown" then b.keys = false; b.grow = "UP" end
    if kind == "buff" then b.mine = false end
    if kind == "debuff" then b.unit = "target" end
    if kind == "guardian" then b.auto, b.autoMax = true, 600 end
    if kind == "power" or kind == "resource" then
        ResBase(b)
        if kind == "resource" then b.track = "spec" end
    end
    ns.db.bars[id] = b
    ns.db.order[#ns.db.order + 1] = id
    ns.Fire("PROFILE")
    return id
end
-- Same look beside the first; its spells are chosen anew (a spell sits on one
-- bar only).
function ns.DuplicateBar(from)
    local b = ns.db.bars[from]
    local id = ns.NewBar(b.kind, b.name .. " 2")
    local c = Copy(b)
    c.name, c.anchor, c.x, c.y = b.name .. " 2", "", b.x, b.y + 60
    ns.db.bars[id] = c
    ns.Fire("PROFILE")
    return id
end
function ns.IsCustom(id) return not BARS[id] end
function ns.DeleteBar(id)
    if not ns.IsCustom(id) then return end
    ns.db.bars[id] = nil
    tremove(ns.db.order, ns.IndexOf(ns.db.order, id))
    for _, b in pairs(ns.db.bars) do if b.anchor == id then b.anchor = "" end end
    for _, l in pairs(ns.char.lists) do l[id] = nil end
    ns.WipeDefaults()
    ns.Fire("PROFILE")
end
local LOOK = { "borderStyle", "borderSize", "borderColor", "borderOffset", "finish", "gradient", "barColor2", "style", "barWidth", "texture", "barColor", "barName", "barIcon", "barBg", "timer", "timerScale", "timerPos",
    "stackScale", "stackPos", "keyScale", "keyPos", "aspect", "spacing",
    "rowSpacing", "wide", "barBgColor", "barSide", "barFill", "spark", "nameScale", "nameColor", "timerX", "timerY", "stackX", "stackY",
    "keyX", "keyY", "missingAlpha", "cdAlpha", "panel", "panelColor", "panelAlpha", "panelPad" }
local RESLOOK = { "borderStyle", "borderSize", "borderColor", "borderOffset", "finish", "gradient", "barColor2", "resPos", "resColor", "stackX", "stackY",
    "borderAround", "panel", "panelColor", "panelAlpha", "panelPad", "size", "barWidth", "fit", "texture", "barColor", "barBg", "barBgColor", "spacing", "powerColor", "fullColor", "useFull", "fullGlow",
    "resText", "strip", "legend", "timer", "timerScale", "barName", "barIcon", "smooth", "nameColor" }
function ns.CopyLook(from)
    local f = ns.db.bars[from]
    for id, b in pairs(ns.db.bars) do
        if id ~= from and ns.IsRes(b) == ns.IsRes(f) then
            if not ns.IsRes(b) then ns.SetBarStyle(b, f.style) end
            for _, k in ipairs(ns.IsRes(b) and RESLOOK or LOOK) do b[k] = Copy(f[k]) end
        end
    end
    ns.Fire("STYLE")
end
function ns.ResetBar(id)
    local old = ns.db.bars[id]
    local d = ns.BarDefaults(id)
    if ns.IsCustom(id) then
        d.name, d.kind, d.unit, d.keys, d.mine = old.name, old.kind, old.unit, old.keys, old.mine
        d.auto, d.autoMax, d.track, d.power = old.auto, old.autoMax, old.track, old.power
        if ns.IsRes(d) then ResBase(d) end
    end
    ns.db.bars[id] = d
    ns.Fire("PROFILE")
end

--------------------------------------------------------------------------------
--  Profiles
--------------------------------------------------------------------------------
-- CoACDMDB = { version, profiles = { [name] = settings }, presets = {} }. Each
-- character has a profile of its own, named after it (ns.char.home), and may use
-- another one or one per spec. Spell lists, the options of single spells and the
-- window (ns.char.ui) belong to the character.
function ns.ProfileNames()
    local t = {}
    for n in pairs(CoACDMDB.profiles) do t[#t + 1] = n end
    table.sort(t)
    return t
end
local function Wanted()
    local p = CoACDMDB.profiles
    local bySpec = ns.char.specProfile[ns.specKey or 0]
    if bySpec and p[bySpec] then return bySpec end
    if p[ns.char.profile] then return ns.char.profile end
    return ns.char.home or "Default"
end
-- Once per character: a profile of its own. One that used the shared profile takes
-- a copy along, a new one starts with the defaults and the setup guide.
local fresh
local function Adopt()
    local char, p = ns.char, CoACDMDB.profiles
    if char.home then return end
    local name = UnitName("player")
    if not name or name == "" then return end
    char.home = name .. " - " .. (GetRealmName() or "?")
    local shared = char.profile == "Default"
    if not p[char.home] then p[char.home] = not fresh and shared and Copy(p.Default) or {} end
    if shared then char.profile = char.home end
    for k, v in pairs(char.specProfile) do if v == "Default" then char.specProfile[k] = char.home end end
    if not fresh then
        char.guided = true
        if shared then ns.Print("Each character now has its own settings; this one took the shared ones along. New: a setup guide with previews, /ccdm setup") end
    end
end
-- Makes one block of a profile, or takes it apart again: free bars right above
-- or below Essential are attached to the pile that stands on it.
function ns.SetGlue(p, on)
    p.glue = on and true or false
    if not on then
        for id, was in pairs(p.loose) do
            local b = p.bars[id]
            if b and type(was) == "table" and b.anchor == was.to then b.anchor, b.side, b.ax, b.ay = "", was.side or b.side, was.ax or 0, was.ay or 0 end
        end
        p.loose = {}
        return
    end
    local e = p.bars.essential
    if e.style ~= "icon" or e.grow ~= "DOWN" then return end
    local function Tail(side)
        local id, hops, found = "essential", 0, true
        while found and hops < 40 do
            found = false
            for _, k in ipairs(p.order) do
                local b = p.bars[k]
                if b.anchor == id and b.side == side then id, hops, found = k, hops + 1, true break end
            end
        end
        return id
    end
    for _, id in ipairs(p.order) do
        local b = p.bars[id]
        if id ~= "essential" and b.enabled and b.anchor == "" and math.abs(b.x - e.x) < 60 then
            local below, above = e.y - e.size * e.aspect - b.y, b.y - e.y
            local side = b.grow == "DOWN" and below > -10 and below < 80 and "BOTTOM" or b.grow == "UP" and above > -10 and above < 120 and "TOP"
            if side and p.bars.essential.anchor == "" then
                local to = Tail(side)
                p.loose[id] = { to = to, side = b.side, ax = b.ax, ay = b.ay }
                b.anchor, b.side, b.ax, b.ay = to, side, 0, 0
            end
        end
    end
end
local LOOSE = "Loose bars (old look)"
function ns.ApplyProfile(force)
    local name = Wanted()
    if not CoACDMDB.profiles[name] then CoACDMDB.profiles[name] = {} end
    local p = CoACDMDB.profiles[name]
    if p == ns.db and not force then return end
    local rev = tonumber(p.rev) or 0
    local old = rev < 6 and type(p.bars) == "table" and p.glue == nil and Copy(p)
    ns.db, ns.profile = Complete(p), name
    -- Once: the profiles in use become a block. The look from before stays as a
    -- preset.
    if old then
        if type(CoACDMDB.presets) == "table" and rev >= 3 then CoACDMDB.presets[LOOSE .. (name ~= "Default" and " (" .. name .. ")" or "")] = Complete(old) end
        ns.SetGlue(p, true)
        p.font = "Expressway"
    end
    p.locked = true
    ns.WipeDefaults()
    ns.Fire("PROFILE")
end
function ns.SetProfile(name)
    ns.char.profile = name
    if ns.char.specProfile[ns.specKey or 0] then ns.char.specProfile[ns.specKey or 0] = name end
    ns.ApplyProfile()
end
function ns.SetSpecProfile(on)
    ns.char.specProfile[ns.specKey or 0] = on and ns.profile or nil
    ns.ApplyProfile()
end
function ns.NewProfile(name, from)
    name = strtrim(name or "")
    if name == "" or CoACDMDB.profiles[name] then return false end
    CoACDMDB.profiles[name] = Complete(from and Copy(from) or {})
    ns.SetProfile(name)
    return true
end
function ns.DeleteProfile(name)
    if name == "Default" or name == ns.char.home then return end
    CoACDMDB.profiles[name] = nil
    if ns.char.profile == name then ns.char.profile = ns.char.home or "Default" end
    for k, v in pairs(ns.char.specProfile) do if v == name then ns.char.specProfile[k] = nil end end
    ns.ApplyProfile()
end
-- Takes over the settings of another profile (of another character, say).
function ns.CopyProfile(name)
    local p = CoACDMDB.profiles
    if name == ns.profile or type(p[name]) ~= "table" then return end
    ns.undo = { profile = ns.profile, data = p[ns.profile] }
    p[ns.profile] = Copy(p[name])
    ns.ApplyProfile(true)
end
function ns.ResetProfile()
    CoACDMDB.profiles[ns.profile] = {}
    ns.ApplyProfile(true)
end

--------------------------------------------------------------------------------
--  Presets: a whole look and layout. Bars a preset does not know (own ones of
--  the user) stay as they are.
--------------------------------------------------------------------------------
local CLASS = { 0.2, 0.6, 0.9, class = true }
-- A style is a look without sizes and positions. db: shared settings, bar: all
-- bars, res: resource bars, timer: bars with timers.
local STYLE_DB = { "font", "outline", "border", "borderStyle", "borderOffset", "borderColor", "zoom", "swipe", "activeColor", "timerColor",
    "stackColor", "glowType", "glowColor" }
local STYLE_BAR = { "texture", "finish", "gradient", "barColor2", "barBg", "barBgColor", "borderStyle", "borderSize", "borderColor", "borderOffset",
    "borderAround", "panel", "panelColor", "panelAlpha", "panelPad", "barColor", "nameColor", "spark", "powerColor", "fullColor", "resColor" }
ns.STYLES = {
    { name = "Classic", text = "The look of the client.", db = {}, bar = {} },
    { name = "Flat", text = "Plain colours, thin lines.", db = { zoom = 0.12, glowType = "pixel" },
        bar = { texture = "Flat", barBg = 0.9, barBgColor = { 0.08, 0.08, 0.09 }, spark = false } },
    { name = "Modern", text = "Soft shadows, muted shades.", db = { zoom = 0.1, borderStyle = "Pixel + shadow" },
        bar = { texture = "Smooth", finish = "shade", barBg = 0.8, barBgColor = { 0.05, 0.06, 0.08 } } },
    { name = "Glass", text = "Gloss over silver frames.", db = { borderStyle = "Double", borderColor = { 0.62, 0.68, 0.78 }, swipe = 0.7 },
        bar = { texture = "Glass", finish = "gloss", barBg = 0.6, barBgColor = { 0.08, 0.1, 0.16 } } },
    { name = "Class", text = "Everything in your class colour.", db = { borderStyle = "Pixel + shadow", activeColor = { 1, 1, 1 }, glowColor = CLASS },
        bar = { texture = "Smooth", barColor = CLASS, barBg = 0.85, barBgColor = { 0.05, 0.05, 0.06 }, borderStyle = "Pixel + shadow", borderColor = CLASS } },
    { name = "Neon", text = "Glowing edges, two-colour bars.", db = { zoom = 0.12, borderStyle = "Shadow", border = 2, borderColor = { 0.1, 0.85, 1 },
            activeColor = { 1, 0.25, 0.8 }, glowColor = { 1, 0.25, 0.8 }, glowType = "pixel" },
        bar = { texture = "Flat", gradient = true, barColor = { 0.1, 0.8, 1 }, barColor2 = { 0.95, 0.2, 0.8 }, barBg = 0.9, barBgColor = { 0.04, 0.03, 0.1 },
            powerColor = false, fullColor = { 1, 0.35, 0.85 } } },
    { name = "Gilded", text = "Bevelled gold on dark wood.", db = { borderStyle = "Bevel", borderColor = { 0.95, 0.74, 0.32 }, activeColor = { 1, 1, 0.8 }, zoom = 0.07 },
        bar = { texture = "Satin", finish = "shade", barBg = 0.9, barBgColor = { 0.12, 0.08, 0.04 }, nameColor = { 1, 0.92, 0.72 } } },
    { name = "Adventurer", text = "Rounded frames of the tooltips.", db = { borderStyle = "Blizzard", border = 2, borderColor = { 0.85, 0.85, 0.9 }, zoom = 0.06 },
        bar = { texture = "Blizzard", barBg = 0.7, barBgColor = { 0.05, 0.05, 0.12 } } },
    { name = "Bare", text = "No frames at all.", db = { borderStyle = "None", zoom = 0.1, swipe = 0.6, glowType = "flash" },
        bar = { texture = "Flat", barBg = 0.35, spark = false } },
}
function ns.StyleByName(name)
    for _, s in ipairs(ns.STYLES) do if s.name == name then return s end end
    return ns.STYLES[1]
end
-- Fills what is not set yet from a style.
local function FillStyle(p, s)
    for _, k in ipairs(STYLE_DB) do if p[k] == nil then p[k] = Copy(s.db[k]) end end
    for _, b in pairs(p.bars) do
        for _, k in ipairs(STYLE_BAR) do if b[k] == nil then b[k] = Copy(s.bar[k]) end end
    end
end
local function Restyle(p, s)
    for _, k in ipairs(STYLE_DB) do p[k] = nil end
    for _, b in pairs(p.bars) do for _, k in ipairs(STYLE_BAR) do b[k] = nil end end
    FillStyle(p, s)
end
-- A profile (the one in use) as it would look in a style.
function ns.StyledProfile(s, base)
    local p = Copy(base or ns.db)
    Restyle(p, s)
    return Complete(p)
end
-- Puts a style on the whole profile, or on one bar only.
function ns.ApplyStyle(s, bar)
    local p = ns.db
    ns.undo = { profile = ns.profile, data = Copy(p) }
    if bar then
        local b = p.bars[bar]
        for _, k in ipairs(STYLE_BAR) do b[k] = nil end
        FillStyle({ bars = { b } }, s)
        -- The frame of the style, which the other bars share, as its own.
        if not s.bar.borderStyle then
            b.borderStyle, b.borderSize = s.db.borderStyle or "Pixel", s.db.border or 1
            b.borderColor, b.borderOffset = Copy(s.db.borderColor or { 0, 0, 0 }), 0
        end
    else
        Restyle(p, s)
    end
    ns.ApplyProfile(true)
end
ns.PRESETS = {
    { name = "Classic", text = "Square icons in the middle, buffs as timer bars above.", data = {} },
    { name = "Compact", text = "Flat, tight icons. Every bar hangs on the next one.", data = {
        look = "Flat",
        bars = {
            essential = { size = 38, aspect = 0.8, spacing = 1, rowSpacing = 1, y = -190 },
            utility = { size = 28, aspect = 0.8, spacing = 1, rowSpacing = 1, anchor = "essential", side = "BOTTOM", ay = -1 },
            buffs = { style = "icon", size = 32, aspect = 0.8, perRow = 10, spacing = 1, rowSpacing = 1, anchor = "spec", side = "TOP", ay = 3 },
            power = { size = 8, ay = 1 }, class = { size = 10, ay = 1, spacing = 1 }, spec = { size = 8, ay = 1, spacing = 1 },
            guardians = { size = 28, aspect = 0.8, spacing = 1, rowSpacing = 1, y = -210 },
            debuffs = { size = 26, aspect = 0.8, spacing = 1, rowSpacing = 1, anchor = "buffs", side = "TOP", ay = 3 },
        } } },
    { name = "Class bars", text = "Buffs left, target debuffs right, all in your class colour.", data = {
        look = "Class",
        bars = {
            essential = { y = -170, spacing = 3, rowSpacing = 3 },
            utility = { anchor = "essential", side = "BOTTOM", ay = -4, spacing = 3, rowSpacing = 3 },
            buffs = { style = "bar", size = 20, perRow = 1, barWidth = 170, spacing = 2, rowSpacing = 2,
                anchor = "essential", side = "LEFT", ax = -12, ay = 0 },
            power = { ay = 3, powerColor = true }, class = { ay = 3, spacing = 2 }, spec = { ay = 3, spacing = 2 },
            guardians = { anchor = "spec", side = "TOP", ay = 8 },
            debuffs = { style = "bar", size = 20, perRow = 1, barWidth = 170, spacing = 2, rowSpacing = 2,
                anchor = "essential", side = "RIGHT", ax = 12, ay = 0, barSide = "RIGHT" },
        } } },
    { name = "Columns", text = "A HUD: columns left and right of your character.", data = {
        look = "Modern",
        bars = {
            essential = { size = 40, perRow = 6, grow = "LEFT", x = -170, y = -20 },
            utility = { size = 30, perRow = 8, grow = "RIGHT", anchor = "", x = 170, y = -20 },
            buffs = { style = "icon", size = 34, perRow = 10, y = -190, grow = "DOWN", anchor = "" },
            power = { anchor = "", y = -180, fit = false, barWidth = 220 }, class = { fit = false, barWidth = 220 }, spec = { fit = false, barWidth = 220 },
            guardians = { x = 0, y = -240, grow = "DOWN" },
            debuffs = { size = 30, x = 0, y = 110, grow = "UP" },
        } } },
    { name = "Minimal", text = "Small and quiet: faded out of combat, no key texts.", data = {
        look = "Bare",
        bars = {
            essential = { size = 34, perRow = 10, spacing = 2, rowSpacing = 2, keys = false, alpha = 0.25, y = -200 },
            utility = { size = 24, perRow = 12, spacing = 2, rowSpacing = 2, keys = false, alpha = 0.25, anchor = "essential", side = "BOTTOM", ay = -2 },
            buffs = { style = "icon", size = 28, perRow = 10, spacing = 2, rowSpacing = 2, anchor = "spec", side = "TOP", ay = 4 },
            power = { size = 5, resText = "none", alpha = 0.25, ay = 2 }, class = { size = 7, alpha = 0.25, ay = 2, resText = "none" },
            spec = { size = 5, alpha = 0.25, ay = 2, resText = "none", timer = false },
            guardians = { size = 26, spacing = 2, rowSpacing = 2, y = -210 },
            debuffs = { size = 24, spacing = 2, rowSpacing = 2, anchor = "buffs", side = "TOP", ay = 4 },
        } } },
    { name = "Showcase", text = "Large glass icons, a tall power bar below them.", data = {
        look = "Glass",
        bars = {
            essential = { size = 52, perRow = 6, spacing = 3, rowSpacing = 3, y = -150 },
            power = { size = 20, anchor = "essential", side = "BOTTOM", ay = -4, resText = "valuepercent" },
            class = { size = 16, anchor = "essential", side = "TOP", ay = 4, spacing = 3 }, spec = { size = 12, ay = 4, spacing = 3 },
            utility = { size = 32, spacing = 3, rowSpacing = 3, anchor = "power", side = "BOTTOM", ay = -4 },
            buffs = { size = 22, wide = true, rowSpacing = 3, anchor = "spec", side = "TOP", ay = 5 },
            guardians = { size = 36, spacing = 3, rowSpacing = 3, x = -320 }, debuffs = { size = 36, spacing = 3, rowSpacing = 3, x = 320 },
        } } },
    { name = "Arcade", text = "Neon wide screen: one flat row, bars across.", data = {
        look = "Neon",
        bars = {
            essential = { size = 44, perRow = 12, aspect = 0.75, spacing = 2, rowSpacing = 2, y = -210 },
            power = { size = 10, ay = 3 }, class = { size = 12, ay = 3, spacing = 2 }, spec = { size = 8, ay = 3, spacing = 2 },
            utility = { size = 30, perRow = 14, aspect = 0.75, spacing = 2, rowSpacing = 2, anchor = "essential", side = "BOTTOM", ay = -3 },
            buffs = { style = "icon", size = 34, perRow = 10, aspect = 0.75, spacing = 2, rowSpacing = 2, anchor = "spec", side = "TOP", ay = 4 },
            guardians = { aspect = 0.75, spacing = 2, rowSpacing = 2, x = -340 }, debuffs = { aspect = 0.75, spacing = 2, rowSpacing = 2, x = 340 },
        } } },
    { name = "Throne", text = "Gold frames, resources under your character.", data = {
        look = "Gilded",
        bars = {
            power = { size = 18, anchor = "", y = -96, fit = false, barWidth = 260 },
            class = { size = 16, anchor = "power", side = "BOTTOM", ay = -3, spacing = 2 }, spec = { size = 14, anchor = "class", side = "BOTTOM", ay = -3, spacing = 2 },
            essential = { size = 44, spacing = 2, rowSpacing = 2, y = -185 },
            utility = { spacing = 2, rowSpacing = 2, anchor = "essential", side = "BOTTOM", ay = -4 },
            buffs = { size = 20, barWidth = 190, rowSpacing = 2, anchor = "essential", side = "LEFT", ax = -14, ay = 0 },
            debuffs = { style = "bar", size = 20, perRow = 1, barWidth = 190, rowSpacing = 2, anchor = "essential", side = "RIGHT", ax = 14, ay = 0 },
            guardians = { spacing = 2, rowSpacing = 2, x = -340, y = -120 },
        } } },
}
-- The complete settings a preset stands for.
function ns.PresetProfile(data)
    local p = Copy(data)
    p.rev = p.rev or 6
    if p.look then
        p.bars = p.bars or {}
        for _, id in ipairs(BUILTIN) do p.bars[id] = p.bars[id] or {} end
        FillStyle(p, ns.StyleByName(p.look))
        p.look = nil
    end
    return Complete(p)
end
-- What a profile (the one in use) becomes with a preset.
function ns.PresetResult(data, base)
    local old = base or ns.db
    local p = ns.PresetProfile(data)
    for id, b in pairs(old.bars) do if not p.bars[id] then p.bars[id] = Copy(b) end end
    -- Behaviour is not a matter of looks.
    for _, k in ipairs({ "tooltips", "showGCD", "showDebuff", "rangeColor", "snap", "grid", "autoAdd", "uiColor", "hideClient" }) do
        if data[k] == nil then p[k] = old[k] end
    end
    if not data.reminders then p.reminders = Copy(old.reminders) end
    if not data.pulse then p.pulse = Copy(old.pulse) end
    p.order = Copy(old.order)
    return Complete(p)
end
function ns.ApplyPreset(data)
    local p = ns.PresetResult(data)
    ns.undo = { profile = ns.profile, data = CoACDMDB.profiles[ns.profile] }
    CoACDMDB.profiles[ns.profile] = p
    ns.ApplyProfile(true)
end
function ns.UndoPreset()
    local u = ns.undo
    if not u or u.profile ~= ns.profile then return end
    ns.undo = nil
    CoACDMDB.profiles[ns.profile] = u.data
    ns.ApplyProfile(true)
end
function ns.SavePreset(name)
    name = strtrim(name or "")
    if name == "" then return false end
    CoACDMDB.presets[name] = Copy(ns.db)
    return true
end

function ns.RenamePreset(old, new)
    local p = CoACDMDB.presets
    new = strtrim(new or "")
    if new == old then return true end
    if new == "" or p[new] or not p[old] then return false end
    p[new], p[old] = p[old], nil
    return true
end
-- What a preset is about, in a few words.
function ns.Summary(p)
    local b = type(p.bars) == "table" and p.bars or {}
    local e, u = b.essential or {}, b.buffs or {}
    return format("%s, %d px icons, buffs as %s", p.glue and "One block" or "Loose bars", e.size or 44, u.style == "icon" and "icons" or "bars")
end

--------------------------------------------------------------------------------
--  Export strings: "CCDM1:" + base64 of a plain table notation. Read by the
--  parser below, never run as code.
--------------------------------------------------------------------------------
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function Encode(s)
    local out = {}
    for i = 1, #s, 3 do
        local a, b, c = s:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        for k = 3, 0, -1 do
            local v = floor(n / 64 ^ k) % 64
            out[#out + 1] = ((k == 0 and not c) or (k == 1 and not b)) and "=" or B64:sub(v + 1, v + 1)
        end
    end
    return table.concat(out)
end
local function Decode(s)
    local val, out, n, bits = {}, {}, 0, 0
    for i = 1, 64 do val[B64:sub(i, i)] = i - 1 end
    for ch in s:gmatch("[%w%+/]") do
        n, bits = n * 64 + val[ch], bits + 6
        if bits >= 8 then
            bits = bits - 8
            local p = 2 ^ bits
            out[#out + 1] = string.char(floor(n / p))
            n = n % p
        end
    end
    return table.concat(out)
end
local function Write(v, out)
    local t = type(v)
    if t == "table" then
        out[#out + 1] = "{"
        for k, x in pairs(v) do
            if type(k) == "string" or type(k) == "number" then Write(k, out); Write(x, out) end
        end
        out[#out + 1] = "}"
    elseif t == "string" then out[#out + 1] = "s" .. #v .. ":" .. v
    elseif t == "number" then out[#out + 1] = "n" .. format("%.6g", v) .. ";"
    else out[#out + 1] = v and "t" or "f" end
end
local function Read(s, i, depth)
    local c = s:sub(i, i)
    if c == "t" then return true, i + 1 elseif c == "f" then return false, i + 1 end
    if c == "n" then
        local e = s:find(";", i, true)
        local v = e and tonumber(s:sub(i + 1, e - 1))
        if not v or v ~= v or v > 1e9 or v < -1e9 then error("number") end
        return v, e + 1
    elseif c == "s" then
        local e = s:find(":", i, true)
        local n = e and tonumber(s:sub(i + 1, e - 1))
        if not n or n < 0 or e + n > #s then error("string") end
        return s:sub(e + 1, e + n), e + n + 1
    elseif c == "{" and depth < 8 then
        local t = {}
        i = i + 1
        while s:sub(i, i) ~= "}" do
            local k, v
            k, i = Read(s, i, depth + 1)
            v, i = Read(s, i, depth + 1)
            if type(k) ~= "string" and type(k) ~= "number" then error("key") end
            t[k] = v
        end
        return t, i + 1
    end
    error("format")
end
-- spells: also the spell lists and spell options of the current spec.
function ns.Export(spells)
    -- The name of the character is nobody's business.
    local d = { name = ns.profile == ns.char.home and (ns.spec or "Imported") or ns.profile, profile = ns.db }
    if spells then
        d.class, d.spec, d.lists, d.icons = ns.class, ns.spec, {}, ns.char.icons
        for _, id in ipairs(ns.db.order) do d.lists[id] = ns.GetList(id) end
    end
    local out = {}
    Write(d, out)
    return "CCDM1:" .. Encode(table.concat(out))
end
-- Returns the new profile's name, or nil and the reason.
function ns.Import(str)
    local body = (str or ""):gsub("%s", ""):match("^CCDM1:(.+)$")
    if not body then return nil, "This is not a CoA Cooldown Manager string." end
    local raw = Decode(body)
    local ok, d, stop = pcall(Read, raw, 1, 0)
    if not ok or type(d) ~= "table" or type(d.profile) ~= "table" or stop <= #raw then
        return nil, "The string is damaged or incomplete."
    end
    local base = type(d.name) == "string" and strtrim(d.name) or ""
    base = base ~= "" and base:sub(1, 30) or "Imported"
    local name, n = base, 2
    while CoACDMDB.profiles[name] do name, n = base .. " " .. n, n + 1 end
    local spells
    if d.class == ns.class and d.spec == ns.spec and type(d.lists) == "table" then
        spells = true
        local lists = {}
        for id, l in pairs(d.lists) do
            if type(id) == "string" and type(l) == "table" then
                local c = {}
                for _, e in ipairs(l) do if type(e) == "string" then c[#c + 1] = e; Met()[e] = true end end
                lists[id] = c
            end
        end
        ns.char.lists[ns.specKey or 0] = lists
        for k, o in pairs(type(d.icons) == "table" and d.icons or {}) do
            if type(k) == "string" and type(o) == "table" then ns.char.icons[k] = o end
        end
        ns.CleanIcons()
    end
    ns.NewProfile(name, d.profile)
    return name, spells
end
local ICON_TYPES = { show = "string", glow = "string", glowN = "number", glowColor = "table", sound = "string", soundOn = "string",
    pulse = "boolean", scale = "number", aura = "string", noActive = "boolean", missing = "string", never = "boolean",
    barColor = "table", label = "string" }
function ns.CleanIcons()
    for _, o in pairs(ns.char.icons) do
        for k, v in pairs(o) do
            if type(v) ~= ICON_TYPES[k] then o[k] = nil end
        end
        for _, k in ipairs({ "glowColor", "barColor" }) do
            local c = o[k]
            if c and not (type(c[1]) == "number" and type(c[2]) == "number" and type(c[3]) == "number") then o[k] = nil end
        end
        if o.scale then o.scale = math.min(3, max(0.3, o.scale)) end
    end
end

--------------------------------------------------------------------------------
--  Events
--------------------------------------------------------------------------------
local pending, warm
local function Refresh(force)
    local book = ns.ReadSpellbook()
    local spec = ns.UpdateSpec()
    if spec then ns.ApplyProfile() end
    if book or spec or force then
        ns.WipeDefaults()
        local news = Learn()
        -- After the login, in which the book comes bit by bit.
        if news and not warm and not spec and not force then
            for bar, l in pairs(news) do ns.Print("New on " .. bar .. ": " .. l) end
        end
        ns.Fire("LISTS")
    end
end
ns.Refresh = Refresh
-- Guide.lua replaces this. The client sees new files only after a full start.
function ns.OpenGuide() ns.Print("The setup guide is new: close the game completely and start it again once.") end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
local EVENTS = { "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "PLAYER_TALENT_UPDATE",
    "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_LEVEL_UP" }
-- Bursts of spellbook events become one read. After login the book is read
-- again every 2 s for two minutes: on a cold client start some class spells
-- arrive late and without an event.
f:Hide()
f:SetScript("OnUpdate", function(self, el)
    if pending then
        pending = pending - el
        if pending <= 0 then pending = nil; Refresh() end
    end
    if warm then
        warm.left, warm.next = warm.left - el, warm.next - el
        if warm.next <= 0 then warm.next = 2; Refresh() end
        if warm.left <= 0 then warm = nil; wipe(older) end
    end
    if not pending and not warm then self:Hide() end
end)
f:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        if type(CoACDMDB) ~= "table" then CoACDMDB = {} end
        if type(CoACDMCharDB) ~= "table" then CoACDMCharDB = {} end
        ns.char = CoACDMCharDB
        fresh = type(ns.char.lists) ~= "table"
        Merge(ns.char, { lists = {}, specOverride = {}, seen = {}, seenDebuffs = {}, pick = {}, remind = {},
            icons = {}, specProfile = {}, track = {}, trackTarget = {}, had = {}, summons = {}, seenPet = {}, met = {}, profile = "Default" })
        for _, k in ipairs({ "seen", "seenDebuffs" }) do
            for n in pairs(ns.char[k]) do if ns.Useless(n) then ns.char[k][n] = nil end end
        end
        for _, set in pairs(ns.char.lists) do
            for _, l in pairs(set) do
                for i = #l, 1, -1 do if ns.Useless(l[i]) then tremove(l, i) end end
            end
        end
        -- Version 1 kept one set of settings at the top level.
        if type(CoACDMDB.profiles) ~= "table" then
            local old = {}
            for k, v in pairs(CoACDMDB) do old[k] = v end
            wipe(CoACDMDB)
            CoACDMDB.profiles = { Default = old }
            if old.showKeybinds == false and type(old.bars) == "table" then
                for _, b in pairs(old.bars) do if type(b) == "table" then b.keys = false end end
            end
            old.showKeybinds, old.textFont = nil, nil
        end
        CoACDMDB.version = 2
        for n, p in pairs(CoACDMDB.profiles) do if type(p) ~= "table" then CoACDMDB.profiles[n] = nil end end
        if type(CoACDMDB.global) ~= "table" then CoACDMDB.global = {} end
        -- The window and the minimap button, from when they were shared.
        if type(ns.char.ui) ~= "table" then ns.char.ui = Copy(CoACDMDB.global) end
        ns.global = ns.char.ui
        Merge(ns.global, { minimap = true, minimapAngle = 200, scale = 1 })
        ns.CleanIcons()
        local used = next(CoACDMDB.profiles) ~= nil
        ns.ApplyProfile(true)
        -- Once: what the user had built before there were presets becomes one.
        if type(CoACDMDB.presets) ~= "table" then
            CoACDMDB.presets = {}
            if used then ns.SavePreset("First setup") end
        end
        for n, d in pairs(CoACDMDB.presets) do if type(d) ~= "table" then CoACDMDB.presets[n] = nil end end
        ns.RenamePreset("Before the update", LOOSE)
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        -- UnitClass can be missing while the files load.
        ns.class = select(2, UnitClass("player")) or ns.class
        for _, e in ipairs(EVENTS) do pcall(self.RegisterEvent, self, e) end
        Adopt()
        ns.ApplyProfile()
        ns.UpdatePixel()
        FindArt()
        Refresh(true)
        ns.Fire("READY")
        warm = { left = 120, next = 2 }
        self:Show()
    else
        pending = 0.3
        self:Show()
    end
end)

function ns.ResetPositions()
    for id, b in pairs(ns.db.bars) do
        local d = ns.BarDefaults(id)
        b.x, b.y, b.anchor, b.ax, b.ay = d.x, d.y, d.anchor, d.ax, d.ay
    end
    for _, k in ipairs({ "reminders", "pulse" }) do ns.db[k].x, ns.db[k].y = DEFAULTS[k].x, DEFAULTS[k].y end
    ns.Fire("STYLE")
    ns.Print("Positions reset.")
end

SLASH_COACDM1 = "/ccdm"
SLASH_COACDM2 = "/coacdm"
SlashCmdList.COACDM = function(msg)
    msg = strlower(strtrim(msg or ""))
    if msg == "unlock" or msg == "move" or msg == "lock" then
        ns.SetLocked(msg == "lock" or not ns.db.locked)
    elseif msg == "status" then
        ns.Print("class", ns.class, "spec id", ns.specKey, "spec", ns.spec or "?", "known spells", #ns.knownOrder)
        ns.Print("profile", ns.profile)
        for _, bar in ipairs(ns.db.order) do
            local l, own = ns.GetList(bar)
            ns.Print(" ", ns.db.bars[bar].name, #l, own and "(edited)" or "(default)")
        end
    elseif msg == "errors" then
        ns.ShowErrors()
    elseif msg == "setup" or msg == "guide" then
        ns.OpenGuide()
    elseif msg == "reset" then
        ns.ResetPositions()
    else
        ns.ToggleOptions()
    end
end
