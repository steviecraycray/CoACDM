-- CoA Cooldown Manager: the bars. Each bar of the profile shows cooldowns
-- (spells, trinkets, items) or auras of one unit, as icons or as timer bars.
local _, ns = ...

local GetTime, UnitAura, GetSpellCooldown = GetTime, UnitAura, GetSpellCooldown
local IsUsableSpell, IsSpellInRange, UnitExists = IsUsableSpell, IsSpellInRange, UnitExists
local floor, format, min, max, ceil, abs = math.floor, string.format, math.min, math.max, math.ceil, math.abs
local sin = math.sin
local NONE = {}

local bars = {}      -- bars of the current profile
local frames = {}    -- every bar frame ever made, by id
ns.bars = bars
local dirtyCD, dirtyAura, dirtyKeys, dirtyLayout = true, true, true, true
local glowing = {}   -- spell name -> true while the client highlights it
local anyGlow
local inCombat = false
local Snap = ns.Snap
local stage          -- the picture being drawn instead of the real bars
local unsettled = true -- a bar changed its size or place

-- Preview: bars show all their entries while unlocked or open in the options.
local function Preview(bar) return not ns.db.locked or ns.previewBar == bar.key end

--------------------------------------------------------------------------------
--  Icons
--------------------------------------------------------------------------------
local function CreateIcon(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.edge = {}
    f.cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    f.cd:SetAllPoints(f.tex)
    f.cd.noCooldownCount = true -- OmniCC and friends: the text is drawn here
    f.cd:Hide()
    local o = CreateFrame("Frame", nil, f)
    o:SetAllPoints()
    f.over = o
    for i = 1, 4 do f.edge[i] = o:CreateTexture(nil, "BORDER") end
    f.glow = o:CreateTexture(nil, "OVERLAY")
    f.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    f.glow:SetBlendMode("ADD")
    f.glow:SetPoint("CENTER")
    f.glow:Hide()
    f.text = o:CreateFontString(nil, "OVERLAY")
    f.count = o:CreateFontString(nil, "OVERLAY")
    f.key = o:CreateFontString(nil, "OVERLAY")
    f.key:SetTextColor(0.85, 0.85, 0.85)
    return f
end
function ns.EntryTooltip(entry, tip)
    local GameTooltip = tip or GameTooltip
    local name, _, kind, id = ns.EntryInfo(entry)
    if kind == "slot" and GetInventoryItemLink("player", id) then
        GameTooltip:SetInventoryItem("player", id)
    elseif kind == "spell" and id then
        GameTooltip:SetHyperlink("spell:" .. id)
    else
        GameTooltip:SetText(name)
    end
end

local function SetBorder(f, r, g, b)
    if f.br == r and f.bg2 == g and f.bb == b then return end
    f.br, f.bg2, f.bb = r, g, b
    -- With a coloured shadow the line stays dark.
    local k = f.frame and f.frame.on and 0 or 1
    for i = 1, 4 do f.edge[i]:SetTexture(r * k, g * k, b * k, 1) end
    if f.frame then f.frame:SetBackdropBorderColor(r, g, b, 1) end
end
-- Draws the border of a bar's settings c (its own, or the shared one) around f.
-- Returns how far the picture has to step in.
local function StyleBorder(f, c, off)
    local def, size, color, o, out = ns.FrameOf(c)
    if off then def = nil end
    f.borderColor = color
    local pixel = def and (not def[1] or def[4])
    local w = pixel and (def[1] and ns.px or size) or 0
    local e = f.edge
    for i = 1, 4 do
        if pixel then e[i]:Show() else e[i]:Hide() end
        e[i]:ClearAllPoints()
    end
    e[1]:SetPoint("TOPLEFT", f, "TOPLEFT", -o, o); e[1]:SetPoint("TOPRIGHT", f, "TOPRIGHT", o, o)
    e[2]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", -o, -o); e[2]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", o, -o)
    e[3]:SetPoint("TOPLEFT", f, "TOPLEFT", -o, o); e[3]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", -o, -o)
    e[4]:SetPoint("TOPRIGHT", f, "TOPRIGHT", o, o); e[4]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", o, -o)
    e[1]:SetHeight(max(w, 0.1)); e[2]:SetHeight(max(w, 0.1))
    e[3]:SetWidth(max(w, 0.1)); e[4]:SetWidth(max(w, 0.1))
    if def and def[1] then
        local b = f.frame
        if not b then b = CreateFrame("Frame", nil, f); f.frame = b end
        local tile = def[2] * size
        if b.file ~= def[1] or b.tile ~= tile then
            b.file, b.tile = def[1], tile
            b:SetBackdrop({ edgeFile = def[1], edgeSize = tile })
        end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPLEFT", -out, out)
        b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", out, -out)
        b:SetFrameLevel(f:GetFrameLevel() + 2)
        b.on = true
        b:Show()
    elseif f.frame then
        f.frame.on = nil
        f.frame:Hide()
    end
    f.br = nil
    SetBorder(f, ns.Color(color))
    return w > 0 and o == 0 and w or 0
end
-- A sheen or a shade over the picture.
-- The shadow around row i of a bar, for a block: it lies below all icons, so it
-- never darkens the neighbours. x, y from the upper left corner of the bar.
local function Shade(bar, i, x, y, w, h)
    local file, tile, color = ns.ShadeOf(bar.cfg)
    if not file then return false end
    local list = bar.shades
    if not list then list = {}; bar.shades = list end
    local s = list[i]
    if not s then s = CreateFrame("Frame", nil, bar); list[i] = s end
    if s.tile ~= tile then
        s.tile = tile
        s:SetBackdrop({ edgeFile = file, edgeSize = tile })
    end
    local r, g, b = ns.Color(color)
    s:SetBackdropBorderColor(r, g, b, 1)
    s:SetFrameLevel(bar:GetFrameLevel())
    s:ClearAllPoints()
    s:SetPoint("TOPLEFT", bar, "TOPLEFT", x - tile, tile - y)
    s:SetWidth(w + 2 * tile)
    s:SetHeight(h + 2 * tile)
    s:Show()
    return true
end
local function HideShades(bar, from)
    if bar.shades then for i = from, #bar.shades do bar.shades[i]:Hide() end end
end
local function StyleFinish(f, c, region)
    if c.finish == "none" or ns.artMissing then
        if f.finish then f.finish:Hide() end
        return
    end
    if not f.finish then f.finish = f.over:CreateTexture(nil, "BACKGROUND") end
    f.finish:SetTexture(ns.ART .. c.finish)
    f.finish:ClearAllPoints()
    f.finish:SetAllPoints(region)
    f.finish:Show()
end
-- Colour of a status bar, running into a second one.
local function FillColor(sb, r, g, b, second)
    sb:SetStatusBarColor(r, g, b)
    local t = sb:GetStatusBarTexture()
    if not t then return end -- a file the client does not find
    if second then
        t:SetGradient("HORIZONTAL", r, g, b, ns.Color(second))
        sb.graded = true
    elseif sb.graded then
        t:SetGradient("HORIZONTAL", r, g, b, r, g, b)
        sb.graded = nil
    end
end
local function SetActive(f, on)
    f.active = on
    local c = on and ns.db.activeColor or f.borderColor
    SetBorder(f, ns.Color(c))
end

local INSET = { TOPLEFT = { 1, -2 }, TOPRIGHT = { -1, -2 }, BOTTOMLEFT = { 1, 1 }, BOTTOMRIGHT = { -1, 1 }, CENTER = { 0, 0 },
    TOP = { 0, -1 }, BOTTOM = { 0, 1 } }
local function PlaceText(fs, region, pos, x, y)
    fs:ClearAllPoints()
    if pos == "BELOW" then fs:SetPoint("TOP", region, "BOTTOM", x, y - 1)
    elseif pos == "ABOVE" then fs:SetPoint("BOTTOM", region, "TOP", x, y + 1)
    else
        local i = INSET[pos] or INSET.CENTER
        fs:SetPoint(INSET[pos] and pos or "CENTER", region, INSET[pos] and pos or "CENTER", i[1] + x, i[2] + y)
    end
end

local function CreateStatusBar(f)
    local sb = CreateFrame("StatusBar", nil, f)
    sb:SetMinMaxValues(0, 1)
    sb.name = f.over:CreateFontString(nil, "OVERLAY")
    sb.name:SetJustifyH("LEFT")
    sb.spark = f.over:CreateTexture(nil, "ARTWORK")
    sb.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    sb.spark:SetBlendMode("ADD")
    sb.spark:Hide()
    f.sb = sb
end

local FitWidth, Stretch
-- Length of a timer bar.
local function TimerWidth(bar) return max(20, FitWidth(bar, bar.cfg.wide)) end
local function TimerHeight(c) return Snap(c.size) + 2 * ns.Ring(c) end
-- "pet:Name" -> "Name", false for any other entry.
local petName = setmetatable({}, { __index = function(t, entry)
    local n = entry:match("^pet:(.+)$") or false
    t[entry] = n
    return n
end })
local function StyleIcon(bar, f, opts)
    local db, c = ns.db, bar.cfg
    local h = Snap(c.size * (opts.scale or 1))
    local w, base, aspect = h, h, c.aspect
    local isBar = c.style == "bar"
    if isBar then
        w = TimerWidth(bar)
        h = h + 2 * ns.Ring(c)
    else
        h = Snap(w * aspect)
        if bar.stretch and f.col then
            local gap = ns.Inner(c, 0)
            local step = (bar.stretch + gap) / bar.across
            w = Snap((f.col + 1) * step - gap) - Snap(f.col * step)
            aspect = h / w
        end
        base = min(h, w)
    end
    f.w, f.h, f.isBar = w, h, isBar
    f:SetWidth(w)
    f:SetHeight(h)
    local b = StyleBorder(f, c)
    if isBar then
        local cr, cg, cb = ns.Color(c.barBgColor)
        f.bg:SetTexture(cr, cg, cb, c.barBg)
    else
        f.bg:SetTexture(0, 0, 0, 1)
    end
    -- picture
    local z, dx, dy = db.zoom, 0, 0
    if not isBar and aspect < 1 then dy = (0.5 - z) * (1 - aspect)
    elseif not isBar and aspect > 1 then dx = (0.5 - z) * (1 - 1 / aspect) end
    f.tex:SetTexCoord(z + dx, 1 - z - dx, z + dy, 1 - z - dy)
    f.tex:ClearAllPoints()
    local right = isBar and c.barSide == "RIGHT"
    if right then f.tex:SetPoint("TOPRIGHT", -b, -b) else f.tex:SetPoint("TOPLEFT", b, -b) end
    if isBar then
        f.tex:SetWidth(c.barIcon and max(1, h - 2 * b) or 0.1)
        f.tex:SetHeight(max(1, h - 2 * b))
        if c.barIcon then f.tex:Show() else f.tex:Hide() end
    else
        f.tex:SetPoint("BOTTOMRIGHT", -b, b)
        f.tex:Show()
    end
    f.cd:SetFrameLevel(f:GetFrameLevel() + 1)
    f.cd:SetAlpha((isBar and not c.barIcon) and 0 or db.swipe)
    f.over:SetFrameLevel(f:GetFrameLevel() + 3)
    StyleFinish(f, c, isBar and f or f.tex)
    -- texts
    ns.Font(f.text, max(6, floor(base * (isBar and 0.5 or 0.42) * c.timerScale + 0.5)))
    ns.Font(f.count, max(6, floor(base * 0.34 * c.stackScale + 0.5)))
    ns.Font(f.key, max(6, floor(base * 0.27 * c.keyScale + 0.5)))
    if isBar then
        if not f.sb then CreateStatusBar(f) end
        local sb = f.sb
        sb:SetFrameLevel(f:GetFrameLevel() + 1)
        sb:ClearAllPoints()
        local pic = c.barIcon and h - b or b
        sb:SetPoint("TOPLEFT", f, "TOPLEFT", right and b or pic, -b)
        sb:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", right and -pic or -b, b)
        sb.w = max(1, w - pic - b)
        sb.spark:SetWidth(max(8, h * 0.5))
        sb.spark:SetHeight(h * 1.9)
        sb.spark:Hide()
        sb:SetStatusBarTexture(ns.Media("statusbar", c.texture))
        local br, bg, bb = ns.Color(opts.barColor or c.barColor)
        FillColor(sb, br, bg, bb, c.gradient and c.barColor2)
        ns.Font(sb.name, max(6, floor(base * 0.42 * c.nameScale + 0.5)))
        sb.name:SetTextColor(ns.Color(c.nameColor))
        sb.name:ClearAllPoints()
        sb.name:SetPoint("LEFT", sb, "LEFT", 4, 0)
        sb.name:SetPoint("RIGHT", sb, "RIGHT", -h * 1.3, 0)
        sb.name:SetHeight(h)
        if c.barName then sb.name:Show() else sb.name:Hide() end
        sb:Show()
        f.text:ClearAllPoints()
        f.text:SetPoint("RIGHT", sb, "RIGHT", c.timerX - 4 - ns.Ring(c), c.timerY)
    else
        if f.sb then f.sb:Hide(); f.sb.name:Hide(); f.sb.spark:Hide() end
        PlaceText(f.text, f, c.timerPos, c.timerX, c.timerY)
    end
    if isBar and not c.barIcon then
        f.count:ClearAllPoints()
        f.count:SetPoint("RIGHT", f.sb, "RIGHT", c.stackX - h * 1.6, c.stackY)
    else
        PlaceText(f.count, f.tex, c.stackPos, c.stackX, c.stackY)
    end
    PlaceText(f.key, f.tex, c.keyPos, c.keyX, c.keyY)
    f.count:SetTextColor(ns.Color(db.stackColor))
    f.key:SetTextColor(ns.Color(db.keyColor))
    if c.timer then f.text:Show() else f.text:Hide() end
    -- The same buff on you and on the pet has one picture: the word tells them apart.
    if c.keys or (f.entry and not isBar and petName[f.entry]) then f.key:Show() else f.key:Hide() end
    f.desat, f.textColor = nil, nil
    SetActive(f, false)
end

local function SetSwipe(f, start, dur, reverse)
    if f.sStart == start and f.sDur == dur and f.sRev == reverse then return end
    f.sStart, f.sDur, f.sRev = start, dur, reverse
    if dur and dur > 0 then
        if f.cd.SetReverse then f.cd:SetReverse(reverse and true or false) end
        f.cd:Show()
        f.cd:SetCooldown(start, dur)
    else
        f.cd:Hide()
    end
end
local function SetDesat(f, on)
    on = on and true or false
    if f.desat == on then return end
    f.desat = on
    f.tex:SetDesaturated(on)
end
local function SetTint(f, r, g, b)
    if f.tr == r and f.tg == g and f.tb == b then return end
    f.tr, f.tg, f.tb = r, g, b
    f.tex:SetVertexColor(r, g, b)
end
local function SetString(fs, s)
    if fs.cur == s then return end
    fs.cur = s
    fs:SetText(s)
end
-- expires / dur of the countdown; dur also scales the timer bar.
local function SetTimer(f, expires, dur)
    f.expires, f.dur = expires, dur
end

local function TimeText(f, now)
    local e = f.expires
    if not e then SetString(f.text, "") return end
    local left = e - now
    if left <= 0 then
        f.expires = nil
        SetString(f.text, "")
        return true
    end
    local s
    if left >= 3600 then s = ceil(left / 3600) .. "h"
    elseif left >= 60 then s = ceil(left / 60) .. "m"
    elseif left >= ns.db.decimals then s = tostring(ceil(left))
    else s = format("%.1f", left) end
    SetString(f.text, s)
    local db = ns.db
    local c = not db.colorTimer and "timerColor" or left < db.urgentAt and "urgentColor" or left < db.soonAt and "soonColor" or "timerColor"
    if f.textColor ~= c then
        f.textColor = c
        f.text:SetTextColor(ns.Color(db[c]))
    end
end

--------------------------------------------------------------------------------
--  Glow: "pulse" (soft border), "pixel" (running dots), "flash" (whole icon)
--------------------------------------------------------------------------------
local DOTS = 8
local function StartGlow(f, color)
    local r, g, b = ns.Color(color)
    local kind = f.isBar and "pixel" or ns.db.glowType
    if f.glowOn == kind and f.gr == r and f.gg == g and f.gb == b then return end
    if f.glowOn then ns.StopGlow(f) end
    f.glowOn, f.gr, f.gg, f.gb = kind, r, g, b
    if kind == "pulse" then
        f.glow:SetWidth(f.w * 1.75)
        f.glow:SetHeight(f.h * 1.75)
        f.glow:SetVertexColor(r, g, b)
        f.glow:Show()
    elseif kind == "flash" then
        if not f.flash then
            f.flash = f.over:CreateTexture(nil, "ARTWORK")
            f.flash:SetAllPoints()
            f.flash:SetBlendMode("ADD")
        end
        f.flash:SetTexture(r, g, b, 1)
        f.flash:Show()
    else
        if not f.dots then
            f.dots = {}
            for i = 1, DOTS do f.dots[i] = f.over:CreateTexture(nil, "OVERLAY") end
        end
        for i = 1, DOTS do
            f.dots[i]:SetTexture(r, g, b, 1)
            f.dots[i]:Show()
        end
    end
end
function ns.StopGlow(f)
    if not f.glowOn then return end
    f.glowOn = nil
    f.glow:Hide()
    if f.flash then f.flash:Hide() end
    if f.dots then for i = 1, DOTS do f.dots[i]:Hide() end end
end
local function AnimateGlow(f, now)
    local kind = f.glowOn
    if kind == "pulse" then f.glow:SetAlpha(0.65 + 0.35 * sin(now * 7))
    elseif kind == "flash" then f.flash:SetAlpha(0.25 + 0.25 * sin(now * 8))
    elseif kind == "pixel" then
        local w, h = f.w, f.h
        local round = 2 * (w + h)
        local size = max(2, floor(min(w, h) * 0.08))
        for i = 1, DOTS do
            local d = f.dots[i]
            local p = (now * 0.25 + i / DOTS) % 1 * round
            local x, y, long
            if p < w then x, y, long = p, 0, true
            elseif p < w + h then x, y = w, p - w
            elseif p < 2 * w + h then x, y, long = w - (p - w - h), h, true
            else x, y = 0, h - (p - 2 * w - h) end
            d:SetWidth(long and size * 3 or size)
            d:SetHeight(long and size or size * 3)
            d:SetPoint("CENTER", f, "TOPLEFT", x, -y)
        end
    end
end

--------------------------------------------------------------------------------
--  Ready flash: a large icon in the middle of the screen
--------------------------------------------------------------------------------
local flash
local flashQueue = {}
local function StylePulse()
    if not flash then return end
    local c = ns.db.pulse
    flash:SetWidth(c.size)
    flash:SetHeight(c.size)
    ns.ApplyPosition(flash, c, "CENTER")
end
local function CreatePulse()
    flash = CreateFrame("Frame", "CoACDM_ReadyFlash", UIParent)
    flash.enabled = true
    flash:SetFrameStrata("MEDIUM")
    flash.tex = flash:CreateTexture(nil, "ARTWORK")
    flash.tex:SetPoint("CENTER")
    flash.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    flash.tex:SetAlpha(0)
    flash:Hide()
    flash:SetScript("OnUpdate", function(self, el)
        if not self.t then
            local icon = table.remove(flashQueue, 1)
            if not icon then self:Hide() return end
            self.t = 0
            self.tex:SetTexture(icon)
        end
        self.t = self.t + el / 0.8
        local t, c = self.t, ns.db.pulse
        if t >= 1 then self.t = nil; self.tex:SetAlpha(0) return end
        self.tex:SetAlpha(c.alpha * (t < 0.25 and t * 4 or (1 - t) / 0.75))
        local s = c.size * (0.8 + 0.3 * t)
        self.tex:SetWidth(s)
        self.tex:SetHeight(s)
    end)
    StylePulse()
end
function ns.Flash(icon)
    if not flash or #flashQueue > 3 then return end
    flashQueue[#flashQueue + 1] = icon
    flash:Show()
end

-- bar.last[entry]: what the entry was at the last look; nil = not seen yet (no
-- alert then).
local function Alert(bar, entry, opts, new, icon, dur)
    local old = bar.last[entry]
    if old == new then return end
    bar.last[entry] = new
    if old == nil or Preview(bar) then return end
    local on = opts.soundOn or (bar.isCD and "ready" or "gain")
    if opts.sound and on == new then ns.PlayAlert(opts.sound) end
    if new == "ready" or new == "gain" then
        local p = ns.db.pulse
        if p.enabled and (opts.pulse or (opts.pulse == nil and p.all and new == "ready" and (dur or 0) >= p.min)) then
            ns.Flash(icon)
        end
    end
end

--------------------------------------------------------------------------------
--  Auras
--------------------------------------------------------------------------------
-- stores["player|HELPFUL"] = { [name] = record, list = { names in order } }
local stores = {}
local function Store(unit, filter)
    local k = unit .. "|" .. filter
    local s = stores[k]
    if not s then
        s = { unit = unit, filter = filter, gen = 0, n = 0, list = {}, rec = {}, ids = {}, dirty = true }
        stores[k] = s
    end
    return s
end
local playerAuras, targetAuras = Store("player", "HELPFUL"), Store("target", "HARMFUL")

-- Auras the resource bars follow: by ID in s.ids; by name for other ranks of
-- what the spec tracks (the character then counts as having had it).
local watch, trackByName = {}, {}
local function Scan(s)
    if s.scan then return s.scan(s) end
    local gen = s.gen + 1
    s.gen, s.n, s.dirty = gen, 0, false
    if not UnitExists(s.unit) then return end
    local ids, rec = ns.AuraIDs, s.rec
    local seen = s.filter == "HELPFUL" and ns.char.seen or ns.char.seenDebuffs
    for i = 1, 60 do
        local name, _, icon, count, _, dur, exp, caster, _, _, id = UnitAura(s.unit, i, s.filter)
        if not name then break end
        local mine = caster == "player" or caster == "pet" or caster == "vehicle"
        local r = rec[name]
        if not r then r = {}; rec[name] = r end
        local new = r.gen ~= gen
        if new then s.n = s.n + 1; s.list[s.n] = name end
        -- Same name twice: the player's own one wins.
        if new or (mine and not r.mine) then
            r.icon, r.count, r.dur, r.exp, r.mine, r.gen = icon, count or 0, dur or 0, exp or 0, mine, gen
        end
        local tid = (mine or s.unit == "player") and (ns.Tracker[id] and id or trackByName[name])
        if tid and not ns.char.had[tid] then
            ns.char.had[tid] = true
            dirtyLayout = true
        end
        if watch[id] then
            local w = s.ids[id]
            if not w then w = {}; s.ids[id] = w end
            if w.gen ~= gen or mine then
                w.name, w.icon, w.count, w.dur, w.exp, w.mine, w.gen = name, icon, count or 0, dur or 0, exp or 0, mine, gen
            end
        end
        if (mine or s.unit == "player") and dur and dur > 0 and dur <= 120 and id and not ids[name] and not seen[name] and not ns.Useless(name) then
            seen[name] = id
        end
    end
end
local function Aura(s, name, mine)
    local r = s.rec[name]
    if r and r.gen == s.gen and (r.mine or not mine) then return r end
end

-- Buffs of the player on their pets, entries "pet:Name". The client shows those
-- of the pet itself; other summons are known from the combat log only. The pet
-- counts first, then the summon that keeps the buff longest.
local petBuffs, petTime = {}, {}     -- guid -> name -> record; name -> seconds
local petStore = Store("pets", "HELPFUL")
local function PetRecord(s, name, icon, count, dur, exp, id)
    local r = s.rec[name]
    if not r then r = {}; s.rec[name] = r end
    if r.gen ~= s.gen then s.n = s.n + 1; s.list[s.n] = name end
    r.gen, r.mine, r.icon, r.count, r.dur, r.exp = s.gen, true, icon, count or 0, dur or 0, exp or 0
    return r
end
petStore.scan = function(s)
    s.gen, s.n, s.dirty = s.gen + 1, 0, false
    local own = UnitExists("pet") and UnitGUID("pet")
    if own then
        for i = 1, 60 do
            local name, _, icon, count, _, dur, exp, caster, _, _, id = UnitAura("pet", i, "HELPFUL")
            if not name then break end
            if caster == "player" or caster == "pet" then
                PetRecord(s, name, icon, count, dur, exp, id).own = true
                if dur and dur > 0 and dur <= 120 then
                    petTime[name] = dur
                    if id and not ns.Useless(name) then ns.char.seenPet[name] = id end
                end
            end
        end
    end
    local now = GetTime()
    for guid, l in pairs(petBuffs) do
        if guid ~= own then
            for name, a in pairs(l) do
                local r = s.rec[name]
                if a.exp > 0 and a.exp <= now then l[name] = nil
                elseif not r or r.gen ~= s.gen or (not r.own and a.exp > r.exp) then
                    PetRecord(s, name, a.icon, a.count, a.dur, a.exp).own = nil
                end
            end
        end
        if not next(l) then petBuffs[guid] = nil end
    end
end
-- From the combat log: a buff of the player on one of their summons.
local function PetBuff(sub, guid, id, name, count)
    local l = petBuffs[guid]
    if sub == "SPELL_AURA_REMOVED" then
        if not l or not l[name] then return end
        l[name] = nil
    else
        if not l then l = {}; petBuffs[guid] = l end
        local a = l[name]
        if not a then a = { count = 1 }; l[name] = a end
        local dur = petTime[name] or ns.PetAuraTime[name] or 0
        if sub ~= "SPELL_AURA_REMOVED_DOSE" then a.dur, a.exp = dur, dur > 0 and GetTime() + dur or 0 end
        a.icon, a.count = select(2, ns.SpellInfo(id)), count or (sub == "SPELL_AURA_APPLIED" and 1) or a.count
    end
    petStore.dirty, dirtyAura = true, true
end

--------------------------------------------------------------------------------
--  Keybind text
--------------------------------------------------------------------------------
local keyOf = {}
local function Short(k)
    k = k:gsub("SHIFT%-", "s"):gsub("CTRL%-", "c"):gsub("ALT%-", "a")
    k = k:gsub("MOUSEWHEELUP", "WU"):gsub("MOUSEWHEELDOWN", "WD"):gsub("BUTTON", "M")
    k = k:gsub("NUMPAD", "N"):gsub("SPACE", "Sp"):gsub("PAGEUP", "PU"):gsub("PAGEDOWN", "PD")
    return k
end
local function SlotBinding(slot)
    local n = (slot - 1) % 12 + 1
    local page = ceil(slot / 12)
    if page == 6 then return "MULTIACTIONBAR1BUTTON" .. n
    elseif page == 5 then return "MULTIACTIONBAR2BUTTON" .. n
    elseif page == 3 then return "MULTIACTIONBAR3BUTTON" .. n
    elseif page == 4 then return "MULTIACTIONBAR4BUTTON" .. n end
    return "ACTIONBUTTON" .. n
end
local function SlotSpell(slot)
    local kind, id, _, global = GetActionInfo(slot)
    if kind == "macro" then return id and GetMacroSpell and (GetMacroSpell(id)) or nil end
    if kind ~= "spell" then return nil end
    local name = global and ns.SpellInfo(global)
    if name and ns.known[name] then return name end
    -- Stock 3.3.5 gives the spellbook index here, not the spell ID.
    if id and id > 0 then
        name = ns.Tell(GetSpellName, id, "spell")
        if name and ns.known[name] then return name end
        name = ns.SpellInfo(id)
        if name and ns.known[name] then return name end
    end
end
local function ReadKeys()
    wipe(keyOf)
    for pass = 1, 2 do
        for slot = 1, 120 do
            -- The multi bars and page 1 first, other pages of the main bar after.
            local first = slot <= 12 or (slot > 24 and slot <= 72)
            if (pass == 1) == first and HasAction(slot) then
                local key = GetBindingKey(SlotBinding(slot))
                if key then
                    local name = SlotSpell(slot)
                    if name and not keyOf[name] then keyOf[name] = Short(key) end
                end
            end
        end
    end
end


--------------------------------------------------------------------------------
--  Layout
--------------------------------------------------------------------------------
local function Icon(bar, i)
    local f = bar.icons[i]
    if not f then
        f = CreateIcon(bar)
        bar.icons[i] = f
    end
    return f
end

-- The point of a bar that stays where it is while the bar grows.
local function Edge(c)
    if c.grow == "UP" or c.grow == "DOWN" then
        return (c.grow == "UP" and "BOTTOM" or "TOP") .. (c.align == "START" and "LEFT" or c.align == "END" and "RIGHT" or "")
    end
    return (c.align == "START" and "TOP" or c.align == "END" and "BOTTOM" or "") .. (c.grow == "LEFT" and "RIGHT" or "LEFT")
end

-- Places the shown icons in rows (UP / DOWN) or columns (LEFT / RIGHT) away
-- from the anchored edge.
local shown = {}
local function Panel(bar, on)
    local c = bar.cfg
    if c.panel and on then
        if not bar.panel then bar.panel = bar:CreateTexture(nil, "BACKGROUND") end
        local cr, cg, cb = ns.Color(c.panelColor)
        bar.panel:SetTexture(cr, cg, cb, c.panelAlpha)
        bar.panel:ClearAllPoints()
        local pad = Snap(c.panelPad)
        bar.panel:SetPoint("TOPLEFT", bar, "TOPLEFT", -pad, pad)
        bar.panel:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", pad, -pad)
        bar.panel:Show()
    elseif bar.panel then
        bar.panel:Hide()
    end
end
local function Size(bar, w, h)
    if bar.w == w and bar.h == h then return end
    bar.w, bar.h, unsettled = w, h, true
    bar:SetWidth(w)
    bar:SetHeight(h)
end
local function Place(bar)
    local c, n = bar.cfg, 0
    for i = 1, bar.n do
        local f = bar.icons[i]
        if f.hid and c.compact then
            f:Hide()
        else
            n = n + 1
            shown[n] = f
        end
    end
    for i = bar.n + 1, #bar.icons do bar.icons[i]:Hide() end
    bar.relayout = nil
    local rows = c.grow == "UP" or c.grow == "DOWN"
    local per, gap, rowGap = c.perRow, ns.Inner(c, c.spacing), ns.Inner(c, c.rowSpacing)
    -- length of the longest line, thickness of all lines
    local longest, depth = 0, 0
    for first = 1, n, per do
        local len, thick = -gap, 0
        for i = first, min(n, first + per - 1) do
            local f = shown[i]
            len = len + (rows and f.w or f.h) + gap
            thick = max(thick, rows and f.h or f.w)
        end
        longest, depth = max(longest, len), depth + thick + rowGap
    end
    local unitW = c.style == "bar" and TimerWidth(bar) or Snap(c.size)
    local unitH = c.style == "bar" and TimerHeight(c) or Snap(unitW * c.aspect)
    if n == 0 then longest, depth = rows and unitW or unitH, (rows and unitH or unitW) + rowGap end
    depth = depth - rowGap
    bar.filled = n > 0
    Size(bar, rows and longest or depth, rows and depth or longest)
    Panel(bar, n > 0)
    local at, line = 0, 0
    for first = 1, n, per do
        local last = min(n, first + per - 1)
        local len, thick = -gap, 0
        for i = first, last do
            local f = shown[i]
            len = len + (rows and f.w or f.h) + gap
            thick = max(thick, rows and f.h or f.w)
        end
        local pos = c.align == "START" and 0 or c.align == "END" and longest - len or Snap((longest - len) / 2)
        local pos0 = pos
        for i = first, last do
            local f = shown[i]
            f:ClearAllPoints()
            if c.grow == "DOWN" then f:SetPoint("TOPLEFT", bar, "TOPLEFT", pos, -at)
            elseif c.grow == "UP" then f:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", pos, at)
            elseif c.grow == "RIGHT" then f:SetPoint("TOPLEFT", bar, "TOPLEFT", at, -pos)
            else f:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -at, -pos) end
            f:Show()
            pos = pos + (rows and f.w or f.h) + gap
        end
        line = line + 1
        local wide = pos - gap - pos0
        if rows then Shade(bar, line, pos0, c.grow == "DOWN" and at or bar.h - at - thick, wide, thick)
        else Shade(bar, line, c.grow == "RIGHT" and at or bar.w - at - thick, pos0, thick, wide) end
        at = at + thick + rowGap
    end
    HideShades(bar, ns.ShadeOf(c) and line + 1 or 1)
end

function ns.ApplyPosition(frame, cfg, edge)
    frame:ClearAllPoints()
    frame:SetPoint(edge, UIParent, "CENTER", cfg.x, cfg.y)
end

-- What a bar hangs on: another bar, a frame by name, or nil for the screen.
function ns.AnchorFrame(key)
    local a = ns.db.bars[key].anchor
    if a == "" then return nil end
    local named = a:match("^frame:(.+)")
    if named and stage then return nil end
    if named then
        local f = _G[named]
        return type(f) == "table" and f.GetObjectType and f.GetLeft and f or nil
    end
    -- never in a circle
    local id, hops = a, 0
    while id and id ~= "" and hops < 40 do
        if id == key then return nil end
        id, hops = ns.db.bars[id] and ns.db.bars[id].anchor, hops + 1
    end
    -- A resource bar with nothing to show gives its place to the next one.
    local to = bars[a]
    while to and to.collapsed and to.cfg.side == ns.db.bars[key].side and bars[to.cfg.anchor] do to = bars[to.cfg.anchor] end
    return to
end
local OPPOSITE = { TOP = "BOTTOM", BOTTOM = "TOP", LEFT = "RIGHT", RIGHT = "LEFT" }
-- Where a frame of someone else is, seen from the middle of the screen.
local function Foreign(f)
    local l, b, k = f:GetLeft(), f:GetBottom(), f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if not l or not b then return end
    return l * k - UIParent:GetWidth() / 2, b * k - UIParent:GetHeight() / 2, f:GetWidth() * k, f:GetHeight() * k
end
-- Works out the place of a bar whose anchor has its own: bar.l, bar.b is its
-- lower left corner seen from the middle; point, rel, ox, oy the way it is
-- attached. The distance of the settings is the free space between the frames.
local function Locate(bar)
    local c, to, w, h = bar.cfg, bar.to, bar.w, bar.h
    local l, b, ox, oy
    if to then
        local side, own = c.side, to.cfg
        local reach = ns.Reach(c) + (own and ns.Reach(own) or 0)
        local tl, tb, tw, th
        if own then tl, tb, tw, th = to.l, to.b, to.w, to.h else tl, tb, tw, th = Foreign(to) end
        local mine, theirs = OPPOSITE[side], side
        ox, oy = Snap(c.ax), Snap(c.ay)
        bar.rx, bar.ry = 0, 0
        if side == "TOP" or side == "BOTTOM" then
            if side == "TOP" then bar.ry = reach; oy = reach + ns.Gap(oy) else bar.ry = -reach; oy = -reach - ns.Gap(-oy) end
            if c.align ~= "CENTER" then
                local s = c.align == "START" and "LEFT" or "RIGHT"
                mine, theirs = mine .. s, theirs .. s
            end
            if tl then
                l = tl + ox + (c.align == "START" and 0 or c.align == "END" and tw - w or (tw - w) / 2)
                b = oy + (side == "TOP" and tb + th or tb - h)
            end
        else
            if side == "RIGHT" then bar.rx = reach; ox = reach + ns.Gap(ox, true) else bar.rx = -reach; ox = -reach - ns.Gap(-ox, true) end
            if tl then l, b = ox + (side == "RIGHT" and tl + tw or tl - w), tb + (th - h) / 2 + oy end
        end
        bar.point, bar.rel = mine, theirs
    else
        local e = Edge(c)
        ox, oy, bar.rx, bar.ry = Snap(c.x), Snap(c.y), 0, 0
        l = ox - (e:find("LEFT") and 0 or e:find("RIGHT") and w or w / 2)
        b = oy - (e:find("BOTTOM") and 0 or e:find("TOP") and h or h / 2)
        bar.point, bar.rel = e, "CENTER"
    end
    if l then
        local sl, sb = Snap(l), Snap(b)
        ox, oy, l, b = ox + sl - l, oy + sb - b, sl, sb
    end
    bar.l, bar.b, bar.ox, bar.oy = l, b, ox, oy
end
local placed = {}
local function Solid(bar) return bar.l and bar.cfg.enabled and not bar.collapsed end
-- Pushes the bars placed[first..n], which hang together, away from the ones in
-- placed[from..first - 1], frames and all: the shortest way, but never back, or
-- a bar between two others would go to and fro.
local FAR = 1e9
local function KeepApart(from, first, n)
    local root = placed[first]
    local noUp, noDown, noLeft, noRight
    for _ = 1, 12 do
        local worst, dx, dy = 0, 0, 0
        for i = first, n do
            local m = placed[i]
            for k = from, Solid(m) and first - 1 or 0 do
                local o = placed[k]
                if Solid(o) then
                    local need = ns.Reach(m.cfg) + ns.Reach(o.cfg) + ns.Gap()
                    local up, down = o.b + o.h + need - m.b, m.b + m.h + need - o.b
                    local right, left = o.l + o.w + need - m.l, m.l + m.w + need - o.l
                    if min(up, down, right, left) > 0.01 then
                        if noUp then up = FAR end
                        if noDown then down = FAR end
                        if noRight then right = FAR end
                        if noLeft then left = FAR end
                        local d = min(up, down, right, left)
                        if d > worst and d < FAR then
                            worst = d
                            dx = d == right and right or d == left and -left or 0
                            dy = dx ~= 0 and 0 or d == up and up or -down
                        end
                    end
                end
            end
        end
        if worst == 0 then return end
        if dy > 0 then noDown = true elseif dy < 0 then noUp = true elseif dx > 0 then noLeft = true else noRight = true end
        for i = first, n do
            local m = placed[i]
            if m.l then m.l, m.b = m.l + dx, m.b + dy end
        end
        root.ox, root.oy = root.ox + dx, root.oy + dy
    end
end
-- Places all bars. Runs after a bar changed its size, too.
local function Settle()
    unsettled = false
    local order, apart, n = ns.db.order, ns.db.apart, 0
    for i = 1, #order do
        local bar = bars[order[i]]
        if bar then bar.to, bar.done = ns.AnchorFrame(bar.key), nil end
    end
    for i = 1, #order do
        local root = bars[order[i]]
        if root and not (root.to and root.to.cfg) then
            local first = n + 1
            n = first
            placed[n], root.done = root, true
            Locate(root)
            -- what hangs on it, step by step
            local more = true
            while more do
                more = false
                for k = 1, #order do
                    local b = bars[order[k]]
                    if b and not b.done and b.to and b.to.done and b.to.cfg then
                        n, more = n + 1, true
                        placed[n], b.done = b, true
                        Locate(b)
                        if apart then KeepApart(first, n, n) end
                    end
                end
            end
            if apart and first > 1 then KeepApart(1, first, n) end
        end
    end
    for i = n + 1, #placed do placed[i] = nil end
    for i = 1, n do
        local b = placed[i]
        local to = b.to or stage or UIParent
        if b.sTo ~= to or b.sPoint ~= b.point or b.sRel ~= b.rel or b.sx ~= b.ox or b.sy ~= b.oy then
            b.sTo, b.sPoint, b.sRel, b.sx, b.sy = to, b.point, b.rel, b.ox, b.oy
            b:ClearAllPoints()
            -- A foreign frame can hang on this very bar.
            if not pcall(b.SetPoint, b, b.point, to, b.rel, b.ox, b.oy) then ns.ApplyPosition(b, b.cfg, Edge(b.cfg)) end
        end
    end
end
ns.Settle = Settle
-- The settings that stand for where a bar really is.
local function TakePlace(bar)
    local c = bar.cfg
    if bar.to then c.ax, c.ay = floor(bar.ox - bar.rx + 0.5), floor(bar.oy - bar.ry + 0.5)
    else c.x, c.y = floor(bar.ox + 0.5), floor(bar.oy + 0.5) end
end
-- Stores where the bar is now as its own position (after a change of growth,
-- alignment or anchor, so that it does not jump).
function ns.KeepPosition(key, change)
    local bar = bars[key]
    local l, b, w, h = bar.l, bar.b, bar.w, bar.h
    change(bar.cfg)
    if not l then return end
    local e = Edge(bar.cfg)
    bar.cfg.x = floor(l + (e:find("LEFT") and 0 or e:find("RIGHT") and w or w / 2) + 0.5)
    bar.cfg.y = floor(b + (e:find("BOTTOM") and 0 or e:find("TOP") and h or h / 2) + 0.5)
end

--------------------------------------------------------------------------------
--  Contents
--------------------------------------------------------------------------------
local function SetEntry(bar, f, entry, isAura)
    if f.entry == entry then return end
    f.entry = entry
    f.opts = ns.IconOpts(bar.key, entry) or NONE
    StyleIcon(bar, f, f.opts)
    local name, icon, kind, id = ns.EntryInfo(entry)
    f.kind, f.id = isAura and "aura" or kind, id
    f.tex:SetTexture(icon)
    f.curIcon = icon
    f.expires, f.sStart, f.sDur = nil, nil, nil
    f.cd:Hide()
    f.hid = nil
    f:SetAlpha(1)
    ns.StopGlow(f)
    SetString(f.count, "")
    SetString(f.key, isAura and (petName[entry] and "Pet" or "") or keyOf[entry] or "")
    if f.sb then SetString(f.sb.name, f.opts.label or name) end
    SetTint(f, 1, 1, 1)
    bar.relayout = true
end

local usable = {}
local sampling -- a picture for a character that hardly knows a spell yet
local function BuildCooldownBar(bar)
    local n = 0
    bar.scaled = nil
    for _, entry in ipairs((ns.GetList(bar.key))) do
        if (sampling or ns.EntryUsable(entry)) and n < (bar.limit or 1e9) then
            n = n + 1
            usable[n] = entry
            local o = ns.IconOpts(bar.key, entry)
            if o and (o.scale or 1) ~= 1 then bar.scaled = true end
        end
    end
    bar.n, bar.relayout = n, true
    bar.stretch, bar.across = Stretch(bar)
    for i = 1, n do
        local f = Icon(bar, i)
        f.col = bar.across and (i - 1) % bar.across
        f.entry = nil -- trinkets change their icon under the same entry
        SetEntry(bar, f, usable[i])
    end
end

local function SetHidden(bar, f, hid)
    hid = hid and true or nil
    if f.hid == hid then return end
    f.hid = hid
    f:SetAlpha(hid and 0 or 1)
    bar.relayout = true
end

local hasCharges = type(GetSpellCharges) == "function"
local function Charges(name, id)
    if not hasCharges then return end
    local ok, cur, mx, start, dur = pcall(GetSpellCharges, id or name)
    if ok and type(cur) == "number" and type(mx) == "number" and mx > 0 then
        return cur, mx, tonumber(start) or 0, tonumber(dur) or 0
    end
end

local function RunningAura(name, opts)
    if opts.noActive then return end
    local db = ns.db
    if db.showActive or opts.aura then
        local a = Aura(playerAuras, opts.aura or name, true)
        if a and a.dur > 0 and a.dur <= 120 then return a end
    end
    if db.showDebuff or opts.aura then
        local a = Aura(targetAuras, opts.aura or name, true)
        if a and a.dur > 0 then return a end
    end
end

local askAgain     -- the client did not know a spell just now
local cdEnd = {}   -- entry -> end of its real cooldown
local function UpdateCooldownIcon(bar, f, now)
    local kind, entry, opts, db = f.kind, f.entry, f.opts, ns.db
    local start, dur, enabled, count
    local charge
    if kind == "spell" then
        local ok
        ok, start, dur, enabled = ns.Ask(GetSpellCooldown, entry)
        -- No answer is not "ready": the icon stays as it is until there is one.
        if not ok or not start then askAgain = true return end
        -- With charges the time is that of the next one, as on the action bars of
        -- the game. Without any left the spell is on cooldown until then.
        local cur, most, cs, cd = Charges(entry, f.id)
        if cur then
            if most > 1 then count = cur end
            if cur < most and cs > 0 and cd > 0 then charge, start, dur, enabled = cur > 0, cs, cd, 1 end
        end
    elseif kind == "slot" then
        start, dur, enabled = GetInventoryItemCooldown("player", f.id)
    else
        start, dur, enabled = GetItemCooldown(f.id)
        count = GetItemCount(f.id) or 0
    end
    start, dur = start or 0, dur or 0
    if enabled == 0 then start, dur = 0, 0 end
    local running = start > 0 and dur > 1.5 and start + dur > now
    local ends = running and start + dur or nil
    if not running and start > 0 and dur > 0 and cdEnd[entry] and cdEnd[entry] > now + 0.05 and start + dur >= cdEnd[entry] - 0.05 then
        -- The last second of a cooldown under the global one: the client
        -- reports only the longer of the two.
        running, ends = true, cdEnd[entry]
        start, dur = f.realStart or start, f.realDur or dur
    elseif running then
        f.realStart, f.realDur = start, dur
    end
    if not charge then cdEnd[entry] = ends end
    local onCD = running and not charge
    Alert(bar, entry, opts, onCD and "cd" or "ready", f.curIcon, f.realDur)
    f.ready, f.missing, f.stacks = not onCD, nil, count or 0

    local a = kind == "spell" and RunningAura(entry, opts) or (opts.aura and RunningAura(entry, opts))
    if a then
        SetSwipe(f, a.exp - a.dur, a.dur, true)
        SetTimer(f, a.exp, a.dur)
        SetDesat(f, false)
        if not f.active then SetActive(f, true) end
        f.stacks = a.count > 0 and a.count or f.stacks
        SetString(f.count, a.count > 1 and tostring(a.count) or "")
    else
        if f.active ~= false then SetActive(f, false) end
        SetString(f.count, count and (kind == "spell" or count > 1) and tostring(count) or "")
        if running then
            SetSwipe(f, start, dur, false)
            SetTimer(f, ends, dur)
            SetDesat(f, onCD and db.desaturate)
        else
            SetDesat(f, false)
            SetTimer(f, nil)
            if start > 0 and dur > 0 and db.showGCD then
                SetSwipe(f, start, dur, false)
            else
                SetSwipe(f, 0, 0, false)
            end
        end
    end
    local show = opts.show or bar.cfg.state
    SetHidden(bar, f, show ~= "always" and not a and not Preview(bar) and (show == "ready") == onCD)
    if not f.hid then f:SetAlpha(onCD and not a and bar.cfg.cdAlpha or 1) end
end

local fake = { mine = true }
local items, recs = {}, {}
local function UpdateAuraBar(bar, now)
    local c, store, preview = bar.cfg, bar.store, Preview(bar)
    local canMiss = c.unit == "player" or UnitExists(c.unit)
    local n = 0
    for _, entry in ipairs(bar.list) do
        local opts = ns.IconOpts(bar.key, entry) or NONE
        local pet = c.kind == "buff" and petName[entry]
        local a = Aura(pet and petStore or store, pet or entry, c.mine)
        Alert(bar, entry, opts, a and "gain" or "lost", a and a.icon or nil)
        local miss = opts.missing or (c.showMissing and "show") or "hide"
        if a and miss ~= "only" then
            n = n + 1
            items[n], recs[n] = entry, a
        elseif not a and (preview or (canMiss and (miss ~= "hide" or not c.compact))) then
            n = n + 1
            items[n], recs[n] = entry, false
        end
    end
    if c.auto then
        for i = 1, store.n do
            local name = store.list[i]
            if not bar.has[name] then
                local a = store.rec[name]
                if (a.dur > 0 or a.pet) and a.dur <= c.autoMax and not a.quiet and (a.mine or (c.kind == "debuff" and not c.mine)) then
                    local o = ns.IconOpts(bar.key, name)
                    if not (o and o.never) then
                        n = n + 1
                        items[n], recs[n] = name, a
                    end
                end
            end
        end
    end
    if preview and n == 0 and c.kind == "guardian" then
        for name in pairs(ns.char.summons) do
            if n < 3 then n = n + 1; items[n], recs[n] = name, false end
        end
        if n == 0 then n = 1; items[1], recs[1] = "Summons", false end
    end
    if c.sort == "time" then
        -- soonest to run out first; permanent and missing ones last
        for i = 2, n do
            local e, r = items[i], recs[i]
            local v = r and r.dur > 0 and r.exp or 1e9
            local k = i - 1
            while k >= 1 and (recs[k] and recs[k].dur > 0 and recs[k].exp or 1e9) > v do
                items[k + 1], recs[k + 1] = items[k], recs[k]
                k = k - 1
            end
            items[k + 1], recs[k + 1] = e, r
        end
    end
    if bar.n ~= n then bar.n, bar.relayout = n, true end
    for i = 1, n do
        local f, a = Icon(bar, i), recs[i]
        SetEntry(bar, f, items[i], true)
        if f.active ~= false then SetActive(f, false) end
        local missing = not a
        if missing and preview then
            local d = 9 + i * 3
            fake.dur, fake.exp, fake.count, fake.icon = d, now - now % d + d, i % 3 == 0 and 3 or 0, nil
            a = fake
        end
        f.missing, f.ready, f.stacks = missing, not missing, a and a.count or 0
        if a then
            if a.icon and f.curIcon ~= a.icon then
                f.curIcon = a.icon
                f.tex:SetTexture(a.icon)
            end
            SetDesat(f, false)
            if a.dur > 0 then
                SetSwipe(f, a.exp - a.dur, a.dur, true)
                SetTimer(f, a.exp, a.dur)
            else
                SetSwipe(f, 0, 0, true)
                SetTimer(f, nil)
            end
            SetString(f.count, a.count > 1 and tostring(a.count) or "")
            SetHidden(bar, f, false)
            f:SetAlpha(1)
        else
            SetSwipe(f, 0, 0, true)
            SetTimer(f, nil)
            SetString(f.count, "")
            SetDesat(f, true)
            local ph = (f.opts.missing or (c.showMissing and "show") or "hide") == "hide"
            f:SetAlpha(ph and 0 or f.opts.missing == "only" and 1 or c.missingAlpha)
        end
    end
    if bar.relayout then Place(bar) end
end

local function UpdateGlow(f, now)
    local o, want = f.opts, nil
    local g = o.glow
    if g == "ready" then want = f.ready and not f.missing
    elseif g == "active" then want = f.active or (f.kind == "aura" and not f.missing)
    elseif g == "missing" then want = f.missing
    elseif g == "low" then want = f.expires and (f.active or f.kind == "aura") and f.expires - now <= (o.glowN or 5)
    elseif g == "stacks" then want = f.stacks >= (o.glowN or 3) end
    if not want and g ~= "never" and ns.db.procGlow and f.kind == "spell" and glowing[f.entry] then want = true end
    if want and not f.hid then
        StartGlow(f, o.glowColor or ns.db.glowColor)
        anyGlow = true
    elseif f.glowOn then
        ns.StopGlow(f)
    end
end

local function UpdateUsable(f, hasTarget)
    if f.kind ~= "spell" then return end
    local ok, usable, noMana = ns.Ask(IsUsableSpell, f.entry)
    if not ok then return end
    local near, inRange
    if hasTarget then near, inRange = ns.Ask(IsSpellInRange, f.entry, "target") end
    if near and inRange == 0 then
        SetTint(f, 0.9, 0.25, 0.25)
    elseif usable then SetTint(f, 1, 1, 1)
    elseif noMana then SetTint(f, 0.45, 0.5, 1)
    else SetTint(f, 0.5, 0.5, 0.5) end
end

--------------------------------------------------------------------------------
--  Resources: power (mana, energy, ...) and stacks of an aura, as one bar or a
--  row of cells. bar.box holds everything drawn.
--------------------------------------------------------------------------------
local ShowMovers
local MAX_CELLS = 15
local TOKEN = { [0] = "MANA", [1] = "RAGE", [2] = "FOCUS", [3] = "ENERGY", [6] = "RUNIC_POWER" }
local PART_COLOR = { ["Frost Glyph"] = { 0.35, 0.75, 1 }, ["Flame Glyph"] = { 1, 0.45, 0.15 }, ["Arcane Glyph"] = { 0.8, 0.45, 1 },
    { 0.4, 0.8, 0.4 }, { 0.9, 0.6, 0.2 }, { 0.6, 0.5, 0.95 }, { 0.3, 0.75, 0.8 }, { 0.9, 0.4, 0.5 }, { 0.8, 0.8, 0.4 } }
local DANGER = { 1, 0.2, 0.15 }
local buffs, harms = playerAuras, Store("player", "HARMFUL")

local function MarkAuras()
    buffs.dirty, harms.dirty, targetAuras.dirty, dirtyAura = true, true, true, true
end
-- The record of a tracker: where it belongs first, by ID before by name.
local function Find(id, name, onTarget)
    for pass = 1, 2 do
        for i = 1, 3 do
            local s
            if onTarget then s = i == 1 and targetAuras or i == 2 and buffs or harms
            else s = i == 1 and buffs or i == 2 and harms or targetAuras end
            local r
            if pass == 1 then r = id and s.ids[id] else r = s.rec[name] end
            if r and r.gen == s.gen and (r.mine or s ~= targetAuras) then return r end
        end
    end
end

-- Which auras the bars and the spec follow.
local function ReadTracks()
    wipe(watch)
    wipe(trackByName)
    for _, l in ipairs({ ns.TrackList("class"), ns.TrackList("spec") }) do
        for _, id in ipairs(l) do
            watch[id] = true
            local d = ns.Tracker[id]
            if not d.parts then trackByName[d.name] = trackByName[d.name] or id end
        end
    end
    for key, bar in pairs(bars) do
        if bar.cfg.kind == "resource" then
            local d, id = ns.TrackFor(key)
            if id then watch[id] = true end
            if d and d.over then watch[d.over] = true end
        end
    end
end

local function Edges(f, parent)
    f.edge = {}
    for i = 1, 4 do f.edge[i] = parent:CreateTexture(nil, "OVERLAY") end
end

local function CreateBox(bar)
    local f = CreateFrame("Frame", nil, bar)
    f:SetAllPoints(bar)
    f.cells, f.legend, f.ticks = {}, {}, {}
    local o = CreateFrame("Frame", nil, f)
    o:SetAllPoints()
    f.over, f.isBar = o, true -- isBar: glows as running dots
    Edges(f, o)
    f.spark = o:CreateTexture(nil, "ARTWORK")
    f.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    f.spark:SetBlendMode("ADD")
    f.spark:Hide()
    f.glow = o:CreateTexture(nil, "OVERLAY")
    f.glow:Hide()
    f.name = o:CreateFontString(nil, "OVERLAY")
    f.value = o:CreateFontString(nil, "OVERLAY")
    f.text = o:CreateFontString(nil, "OVERLAY")
    f.strip = o:CreateTexture(nil, "ARTWORK")
    f.strip:Hide()
    f.mark = o:CreateTexture(nil, "ARTWORK")
    f.icon = o:CreateTexture(nil, "ARTWORK")
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    bar.box = f
    return f
end
local function Cell(f, i)
    local c = f.cells[i]
    if not c then
        c = CreateFrame("StatusBar", nil, f)
        c:SetMinMaxValues(0, 1)
        c.bg = c:CreateTexture(nil, "BACKGROUND")
        c.bg:SetAllPoints()
        Edges(c, c)
        f.cells[i] = c
    end
    return c
end
local function Tick(f)
    local t = f.over:CreateTexture(nil, "BORDER")
    t:SetTexture(0, 0, 0, 0.7)
    t:SetWidth(1)
    return t
end
local function LegendIcon(f, i)
    local l = f.legend[i]
    if not l then
        l = { bg = f.over:CreateTexture(nil, "BACKGROUND"), tex = f.over:CreateTexture(nil, "ARTWORK"), text = f.over:CreateFontString(nil, "OVERLAY") }
        l.tex:SetPoint("TOPLEFT", l.bg, "TOPLEFT", 1, -1)
        l.tex:SetPoint("BOTTOMRIGHT", l.bg, "BOTTOMRIGHT", -1, 1)
        l.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        l.text:SetPoint("BOTTOMRIGHT", l.bg, "BOTTOMRIGHT", 2, -2)
        f.legend[i] = l
    end
    return l
end

-- As wide as what it stands on, when that is a row and not tiny.
local function Follow(bar)
    local c = bar.cfg
    local to = (c.side == "TOP" or c.side == "BOTTOM") and ns.AnchorFrame(bar.key)
    if not to or not to.cfg then return end
    if to.isRes then return to.box and to.box.w or to.collapsed and to.w or nil end
    if to.cfg.grow ~= "UP" and to.cfg.grow ~= "DOWN" then return end
    if to.cfg.style == "bar" then return ns.db.glue and to.cfg.perRow == 1 and TimerWidth(to) or nil end
    -- A row of only a few icons is no measure: bars keep their own width then.
    if to.filled and to.w >= min(160, c.barWidth) then return to.w end
end
function FitWidth(bar, fit) return (fit or ns.db.glue) and Follow(bar) or Snap(bar.cfg.barWidth) end
-- In a block a row of cooldowns becomes as wide as what it is attached to, as
-- long as its icons keep a sensible shape. Returns the width and icons per row.
function Stretch(bar)
    local c = bar.cfg
    if not ns.db.glue or bar.scaled or bar.n == 0 or c.style == "bar" or (c.grow ~= "UP" and c.grow ~= "DOWN") then return end
    local w = Follow(bar)
    if not w then return end
    local across, gap = min(c.perRow, bar.n), ns.Inner(c, 0)
    local own, one = Snap(c.size), (w + gap) / across - gap
    local h = Snap(own * c.aspect)
    if one >= own * 0.75 and one >= h * 0.75 and one <= h * 2.1 then return w, across end
end

local function SetCellColor(cell, r, g, b, second)
    if cell.r == r and cell.g == g and cell.b == b and cell.second == second then return end
    cell.r, cell.g, cell.b, cell.second = r, g, b, second
    FillColor(cell, r, g, b, second)
end

-- Whether a bar that follows the width of another one is behind it.
local function Lags(bar)
    if bar.isRes then return (bar.cfg.fit or ns.db.glue) and bar.box and not bar.collapsed and max(20, FitWidth(bar, true)) ~= bar.box.w end
    if bar.isCD and bar.cfg.style ~= "bar" then return Stretch(bar) ~= bar.stretch end
    if bar.cfg.style ~= "bar" or not (bar.cfg.wide or ns.db.glue) then return end
    local f = bar.icons[1]
    return bar.n > 0 and f.isBar and TimerWidth(bar) ~= f.w
end

-- Lays out the box for bar.max stacks. No tracker, or one this character never
-- had: the bar folds up.
local function BuildRes(bar)
    local c, was = bar.cfg, bar.collapsed
    local def, id, had
    if c.kind == "power" then def, had = NONE, true else def, id, had = ns.TrackFor(bar.key) end
    if id ~= bar.trackID then bar.seenMax = nil; bar.seq = nil end
    bar.def, bar.trackID = def, id
    bar.collapsed = not def or not c.enabled or not (had or Preview(bar)) or nil
    if bar.collapsed then
        Size(bar, FitWidth(bar, c.fit), 0.1)
        if bar.box then bar.box.w = bar.w; bar.box:Hide() end
        HideShades(bar, 1)
        Panel(bar, false)
    else
        local f = bar.box or CreateBox(bar)
        local base, ring = max(ns.px, Snap(c.size)), ns.Ring(c)
        local w, h = max(20, FitWidth(bar, c.fit)), base + 2 * ring
        Size(bar, w, h)
        f.w, f.h = w, h
        f:Show()
        if not Shade(bar, 1, 0, 0, w, h) then HideShades(bar, 1) end
        local top = c.kind == "power" and 0 or max(def.max, bar.seenMax or 0)
        if c.cells > 0 and c.kind ~= "power" then top = max(1, floor(c.cells)) end
        bar.max = top
        local n = (c.kind ~= "power" and top <= max(MAX_CELLS, c.cells)) and top or 1
        bar.single = c.kind == "power" or top > max(MAX_CELLS, c.cells)
        local left = 0
        if c.barIcon and def.name then
            f.icon:ClearAllPoints()
            f.icon:SetPoint("LEFT", f, "LEFT", 0, 0)
            f.icon:SetWidth(h); f.icon:SetHeight(h)
            f.icon:SetTexture((id and select(2, ns.SpellInfo(id))) or "Interface\\Icons\\INV_Misc_QuestionMark")
            f.icon:Show()
            left = h + ns.Inner(c, c.spacing)
        else f.icon:Hide() end
        f.left = left
        -- Cells have frames of their own while these leave them some room.
        local gap, plain = ns.Inner(c, c.spacing), ns.Gap(c.spacing)
        local around = c.borderAround or n == 1 or (gap > plain or ring > 0) and (w - left + gap) / n - gap < gap - plain + 2 * ring + 6
        if around then gap = plain end
        local step = (w - left + gap) / n
        if step - gap < 2 * ns.px then gap = plain; step = (w - left + gap) / n end
        if step - gap < ns.px then gap = 0; step = (w - left) / n end
        local tex, br, bg, bb = ns.Media("statusbar", c.texture), ns.Color(c.barBgColor)
        StyleBorder(f, c, not around)
        StyleFinish(f, c, f)
        Panel(bar, true)
        for i = 1, n do
            local s = Cell(f, i)
            local x1 = Snap((i - 1) * step)
            local x2 = Snap(Snap(i * step) - gap) -- from the next cell: halves round one way only
            s:ClearAllPoints()
            s:SetPoint("TOPLEFT", f, "TOPLEFT", left + x1, 0)
            s:SetWidth(max(ns.px, x2 - x1))
            s:SetHeight(h)
            s:SetStatusBarTexture(tex)
            s.r = nil
            s.bg:SetTexture(br, bg, bb, c.barBg)
            s:SetFrameLevel(f:GetFrameLevel() + 1)
            StyleBorder(s, c, around)
            s:Show()
        end
        for i = n + 1, #f.cells do f.cells[i]:Hide() end
        f.n = n
        f.over:SetFrameLevel(f:GetFrameLevel() + 4)
        local size = max(8, floor(base * 0.8 * c.timerScale + 0.5))
        ns.Font(f.name, max(7, floor(base * 0.7 * c.nameScale + 0.5)))
        ns.Font(f.value, size)
        ns.Font(f.text, size)
        f.name:SetTextColor(ns.Color(c.nameColor))
        f.name:ClearAllPoints(); f.name:SetPoint("LEFT", f, "LEFT", left + 4, 0)
        local at = c.resPos
        f.value:ClearAllPoints()
        f.value:SetPoint(at, f, at, (at == "LEFT" and left + 4 or at == "RIGHT" and -4 or left / 2) + c.stackX, c.stackY)
        f.value:SetTextColor(ns.Color(c.resColor))
        f.spark:SetWidth(max(8, h * 0.6)); f.spark:SetHeight(h * 1.9)
        f.spark:Hide()
        local parts = bar.single and c.ticks or 0
        for i = 1, max(parts - 1, #f.ticks) do
            local t = f.ticks[i]
            if i < parts then
                if not t then t = Tick(f); f.ticks[i] = t end
                t:SetHeight(h)
                t:ClearAllPoints()
                t:SetPoint("CENTER", f, "LEFT", left + (w - left) * i / parts, 0)
                t:Show()
            elseif t then t:Hide() end
        end
        f.text:ClearAllPoints(); f.text:SetPoint("LEFT", f, "RIGHT", 4 + ns.Reach(c) + c.timerX, c.timerY)
        f.textColor = nil
        SetString(f.name, c.barName and def.name or "")
        if c.timer and c.kind ~= "power" then f.text:Show() else f.text:Hide() end
        f.strip:SetHeight(max(1, floor(base * 0.18 + 0.5)))
        if c.mark > 0 and bar.single then
            f.mark:SetTexture(1, 1, 1, 0.9)
            f.mark:SetWidth(2); f.mark:SetHeight(h)
            f.mark:ClearAllPoints()
            f.mark:SetPoint("CENTER", f, "LEFT", left + (w - left) * c.mark / 100, 0)
            f.mark:Show()
        else f.mark:Hide() end
        f.shownValue, f.powerValue, f.legendSig = nil, nil, nil
        ns.StopGlow(f)
    end
    bar.dirty, dirtyAura = true, true
    if was ~= bar.collapsed then
        unsettled = true
        if not stage then ShowMovers() end
    end
end

local function PartColor(key, i)
    local c = ns.db.partColors[key] or PART_COLOR[key] or PART_COLOR[(i - 1) % #PART_COLOR + 1]
    return ns.Color(c)
end

-- bar.parts: what holds a share of the stacks (key, count, icon). bar.seq: the
-- same one by one, in the order they came.
-- Their icons, for who has not had one yet.
local OATH_ICON = { ["Righteous Lunge"] = 807929, ["Condemn"] = 804922, ["Retribution"] = 804924, ["Holy Cleave"] = 804903 }
local PREVIEW_OATH = { "Righteous Lunge", "Condemn", "Righteous Lunge", "Retribution", "Holy Cleave", "Righteous Lunge", "Condemn" }
local function ReadParts(bar, def, total)
    local parts, seq = bar.parts or {}, bar.seq or {}
    bar.parts, bar.seq = parts, seq
    for _, p in ipairs(parts) do p.old, p.count = p.count, 0 end
    local sum, first, dur = 0, nil, nil
    for i = 1, buffs.n do
        local name = buffs.list[i]
        if name:find(def.parts) then
            local a, key = buffs.rec[name], name:gsub("^%a+: ", "")
            local p
            for _, q in ipairs(parts) do if q.key == key then p = q end end
            if not p then p = { key = key, old = 0 }; parts[#parts + 1] = p end
            p.count, p.icon = max(1, a.count), a.icon
            sum = sum + p.count
            if a.dur > 0 and (not first or a.exp < first) then first, dur = a.exp, a.dur end
        end
    end
    total = total or sum
    if total == 0 then
        wipe(seq)
        for _, p in ipairs(parts) do p.count = 0 end
        return 0
    end
    local lost
    for _, p in ipairs(parts) do if p.count < (p.old or 0) then lost = true end end
    if lost then
        -- Fewer than before: keep the order of what is left.
        for _, p in ipairs(parts) do
            local n = 0
            for i = 1, #seq do
                if seq[i] == p.key then n = n + 1; if n > p.count then seq[i] = false end end
            end
        end
        local n = 0
        for i = 1, #seq do if seq[i] then n = n + 1; seq[n] = seq[i] end end
        for i = #seq, n + 1, -1 do seq[i] = nil end
    end
    for _, p in ipairs(parts) do
        local n = 0
        for i = 1, #seq do if seq[i] == p.key then n = n + 1 end end
        for _ = n + 1, p.count do seq[#seq + 1] = p.key end
    end
    return total, first, dur
end

local function DrawLegend(bar, c)
    local f, n = bar.box, 0
    local size, off
    if c.legend and bar.def.parts then
        size, off = Snap(max(14, c.size * 1.2)), Snap(4) + ns.Reach(c)
        for i, p in ipairs(bar.parts) do
            if p.count > 0 then
                n = n + 1
                local l = LegendIcon(f, n)
                l.bg:SetWidth(size); l.bg:SetHeight(size)
                l.bg:ClearAllPoints()
                l.bg:SetPoint("RIGHT", f, "LEFT", -off - (n - 1) * (size + ns.Gap(2)), 0)
                l.bg:SetTexture(PartColor(p.key, i))
                l.tex:SetTexture(p.icon)
                ns.Font(l.text, max(8, floor(size * 0.55)))
                l.text:SetText(p.count > 1 and p.count or "")
                l.bg:Show(); l.tex:Show(); l.text:Show()
            end
        end
    end
    for i = n + 1, #f.legend do local l = f.legend[i]; l.bg:Hide(); l.tex:Hide(); l.text:Hide() end
    f.legendW = n > 0 and off + n * (size + ns.Gap(2)) or nil -- the room it takes beside the bar
end

local function ValueText(c, single, n, top, isMana)
    local how = c.resText
    if how == "auto" then
        if not single then return "" end
        how = isMana and "percent" or "value"
    end
    if how == "none" then return "" end
    if how == "percent" then return floor(n / max(1, top) * 100 + 0.5) .. "%" end
    local s = n >= 100000 and floor(n / 1000) .. "k" or tostring(n)
    if how == "valuepercent" then return s .. "  (" .. floor(n / max(1, top) * 100 + 0.5) .. "%)" end
    if how == "both" then s = s .. " / " .. (top >= 100000 and floor(top / 1000) .. "k" or top) end
    return s
end

local function UpdateRes(bar, now)
    local c, f, def = bar.cfg, bar.box, bar.def
    if bar.collapsed or c.kind == "power" then return end
    local id, top = bar.trackID, bar.max
    local r = def.name and not def.sum and Find(id, def.name, def.target)
    local n, over = r and max(1, r.count) or 0, nil
    local exp, dur = r and r.dur > 0 and r.exp or nil, r and r.dur or 0
    if def.over then
        over = Find(def.over, ns.Tracker[def.over].name, false)
        if over then
            n, top = max(1, over.count), max(ns.Tracker[def.over].max, over.count)
            exp, dur = over.dur > 0 and over.exp or nil, over.dur
        end
    end
    if def.parts then
        local total, e, d = ReadParts(bar, def, not def.sum and n or nil)
        n = total
        if def.timed then exp, dur = e, d or 0 end
    end
    if n > 0 and not over and n > top and c.cells == 0 then
        -- Talents can raise the limit.
        bar.seenMax = n
        BuildRes(bar)
        top = bar.max
    end
    local preview = n == 0 and Preview(bar)
    if preview then
        n = max(1, ceil(top * 0.7))
        dur = def.dur or 0
        exp = dur > 0 and now - now % dur + dur or nil
        if def.parts == "^Oath: " then
            bar.parts, bar.seq = {}, {}
            for i, k in ipairs(ns.PARTS) do bar.parts[i] = { key = k, count = 0 } end
            for i = 1, min(n, #PREVIEW_OATH) do
                bar.seq[i] = PREVIEW_OATH[i]
                for _, p in ipairs(bar.parts) do
                    if p.key == PREVIEW_OATH[i] then
                        p.count = p.count + 1
                        p.icon = select(2, ns.SpellInfo(OATH_ICON[p.key])) or select(2, ns.EntryInfo("Oath: " .. p.key))
                    end
                end
            end
        end
    end
    bar.value, bar.shownMax = n, top
    if preview or (bar.fake and not preview) then f.legendSig = nil end
    -- colours
    local full = n >= top and top > 1
    local danger = def.warn and n >= def.warn
    local br, bg, bb = ns.Color(danger and DANGER or full and c.useFull and not def.keep and not def.parts and c.fullColor or c.barColor)
    -- A gradient belongs to the plain colour only.
    local second = c.gradient and not danger and not (full and c.useFull and not def.keep) and c.barColor2 or nil
    local r2, g2, b2
    if second then r2, g2, b2 = ns.Color(second) end
    if bar.single then
        SetCellColor(f.cells[1], br, bg, bb, second)
        f.target = n / max(1, top)
        if not c.smooth then f.cells[1]:SetValue(f.target); f.shownValue = f.target end
    else
        -- another aura of another size in the same cells
        local show = over and top ~= bar.max and ceil(n / top * f.n) or n
        for i = 1, f.n do
            local s = f.cells[i]
            local on = i <= show
            s:SetValue(on and 1 or 0)
            if on then
                local key = def.parts and bar.seq[i]
                if key then
                    local at = 1
                    for k, p in ipairs(bar.parts) do if p.key == key then at = k end end
                    SetCellColor(s, PartColor(key, at))
                elseif second then
                    local k = f.n > 1 and (i - 1) / (f.n - 1) or 0
                    SetCellColor(s, br + (r2 - br) * k, bg + (g2 - bg) * k, bb + (b2 - bb) * k)
                else SetCellColor(s, br, bg, bb) end
            end
        end
    end
    SetString(f.value, n > 0 and ValueText(c, bar.single, n, top) or (c.resText ~= "none" and bar.single and "0" or ""))
    if def.parts then DrawLegend(bar, c) else f.legendW = nil; for _, l in ipairs(f.legend) do l.bg:Hide(); l.tex:Hide(); l.text:Hide() end end
    bar.fake = preview or nil
    -- time
    if exp and dur > 0 then SetTimer(f, exp, dur) else SetTimer(f, nil) end
    f.ends = full and def.ends or nil
    if (danger or (full and not def.keep)) and c.fullGlow and not preview then
        StartGlow(f, danger and DANGER or ns.db.glowColor)
    else ns.StopGlow(f) end
    local empty = n == 0 and c.hideEmpty
    f:SetAlpha(empty and 0 or 1)
end

-- Every frame: power, sliding fill, time left.
local function AnimateRes(bar, now, el)
    local c, f = bar.cfg, bar.box
    if bar.collapsed then return end
    local cell = f.cells[1]
    if c.kind == "power" then
        local kind, token
        if c.power == "auto" then kind, token = UnitPowerType("player") else kind = tonumber(c.power) or 0 end
        token = token or TOKEN[kind] or "MANA"
        local n, top = UnitPower("player", kind) or 0, UnitPowerMax("player", kind) or 0
        if stage then n = floor(top * 0.72 + 0.5) end
        if n ~= f.powerValue or top ~= f.powerMax or token ~= f.token then
            f.powerValue, f.powerMax, f.token = n, top, token
            f.target = top > 0 and n / top or 0
            local full = top > 0 and n >= top
            local low = c.lowAt > 0 and top > 0 and n / top * 100 <= c.lowAt
            local special = low and c.lowColor or full and c.useFull and c.fullColor
            local r, g, b = ns.Color(special or c.powerColor and ns.db.powerColors[token] or c.barColor)
            SetCellColor(cell, r, g, b, not special and c.gradient and c.barColor2 or nil)
            SetString(f.value, top > 0 and ValueText(c, true, n, top, token == "MANA") or "")
            if full and c.fullGlow then StartGlow(f, ns.db.glowColor) else ns.StopGlow(f) end
            f:SetAlpha(c.hideEmpty and n == 0 and not Preview(bar) and 0 or 1)
        end
    end
    if bar.single and f.target then
        local v = f.shownValue
        if v ~= f.target then
            local d = v and f.target - v
            if not c.smooth or not v or abs(d) < 0.004 then v = f.target else v = v + d * min(1, el * 14) end
            f.shownValue = v
            cell:SetValue(v)
            if c.spark and v > 0.01 and v < 0.99 then
                f.spark:SetPoint("CENTER", cell, "LEFT", v * (f.w - f.left), 0)
                f.spark:Show()
            else f.spark:Hide() end
        end
    end
    local left = f.expires and f.expires - now
    if left and left > 0 and c.strip and f.dur > 0 then
        local w = (f.w - f.left) * min(1, left / f.dur)
        f.strip:SetWidth(max(1, w))
        local col = f.ends and left < f.ends and DANGER or nil
        local key = col or c
        if f.stripKey ~= key then
            f.stripKey = key
            f.strip:SetTexture(col and col[1] or 1, col and col[2] or 1, col and col[3] or 1, 0.85)
            f.strip:ClearAllPoints()
            f.strip:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", f.left, 0)
        end
        if not f.strip:IsShown() then f.strip:Show() end
    elseif f.strip:IsShown() then f.strip:Hide() end
    -- Full stacks about to run out blink.
    local blink = left and f.ends and left < f.ends or nil
    if blink then
        for i = 1, f.n do f.cells[i]:SetAlpha(0.65 + 0.35 * sin(now * 10)) end
        f.blink = true
    elseif f.blink then
        f.blink = nil
        for i = 1, f.n do f.cells[i]:SetAlpha(1) end
    end
    if f.glowOn then AnimateGlow(f, now) end
end

--------------------------------------------------------------------------------
--  Summoned helpers, from the combat log
--------------------------------------------------------------------------------
local band = bit.band
local MINE, GUARDIAN, PETS = 0x1, 0x2000, 0x3000
local LINGER = 6          -- seconds an unannounced helper stays after its last act
local FORGET = 60         -- and one whose duration nobody knows
local pets = {}           -- guid -> { name, icon, exp, dur, last }
local oldNames = {}       -- guid -> name, of those that outlived their time
local stays = {}          -- summon spell -> seconds
for sec, l in pairs(ns.Summons) do for _, id in ipairs(l) do stays[id] = sec end end

local petOrder = {}
local function ScanHelpers(s, each)
    local gen = s.gen + 1
    s.gen, s.n, s.dirty = gen, 0, false
    local n = 0
    for guid, p in pairs(pets) do
        if p.dur > 0 or guid ~= UnitGUID("pet") then n = n + 1; petOrder[n] = p end
    end
    for i = #petOrder, n + 1, -1 do petOrder[i] = nil end
    table.sort(petOrder, function(a, b) return a.at < b.at end)
    for _, p in ipairs(petOrder) do
        local key = p.name
        if each then
            local k = 1
            while s.rec[key .. (k > 1 and "#" .. k or "")] and s.rec[key .. (k > 1 and "#" .. k or "")].gen == gen do k = k + 1 end
            if k > 1 then key = key .. "#" .. k end
        end
        local r = s.rec[key]
        if not r then r = {}; s.rec[key] = r end
        if r.gen ~= gen then
            s.n = s.n + 1
            s.list[s.n] = key
            r.gen, r.mine, r.pet, r.count, r.icon, r.dur, r.exp, r.quiet = gen, true, true, 1, p.icon, p.dur, p.exp, p.quiet
        else
            r.count = r.count + 1
            -- the time of the one that stays longest: with many of them one is
            -- always about to go
            if p.dur > 0 and (r.dur == 0 or p.exp > r.exp) then r.dur, r.exp = p.dur, p.exp end
        end
    end
end
local helpers, helpersEach = Store("summons", "ALL"), Store("summons", "EACH")
helpers.scan = function(s) ScanHelpers(s) end
helpersEach.scan = function(s) ScanHelpers(s, true) end
local function HelpersChanged()
    helpers.dirty, helpersEach.dirty, dirtyAura = true, true, true
end
local function ForgetHelpers()
    wipe(pets)
    wipe(oldNames)
    wipe(petBuffs)
    petStore.dirty = true
    HelpersChanged()
end
local function Quiet(name)
    for _, q in ipairs(ns.QuietSummons) do if name:find(q) then return true end end
end
local function AddHelper(guid, name, icon, dur, creature)
    local now = GetTime()
    pets[guid] = { name = name, icon = icon, dur = dur, exp = now + dur, at = now, last = now,
        quiet = Quiet(name) or (creature and Quiet(creature)) or nil, once = creature and ns.OneStrike[creature:gsub("s$", "")] or nil }
    HelpersChanged()
end
local function CheckHelpers(now)
    for guid, p in pairs(pets) do
        if (p.dur > 0 and now >= p.exp) or (p.dur == 0 and now - p.last > (p.guess and LINGER or FORGET)) then
            oldNames[guid] = p
            pets[guid] = nil
            HelpersChanged()
        end
    end
end
local DIED = { UNIT_DIED = true, UNIT_DESTROYED = true, UNIT_DISSIPATES = true, PARTY_KILL = true, SPELL_INSTAKILL = true }
local function CombatLog(_, sub, src, srcName, srcFlags, dst, dstName, dstFlags, spell, spellName, _, auraType, count)
    if DIED[sub] then
        if dst and pets[dst] then pets[dst] = nil; HelpersChanged() end
        if dst and petBuffs[dst] then petBuffs[dst] = nil; petStore.dirty, dirtyAura = true, true end
        return
    end
    if not srcFlags or band(srcFlags, MINE) == 0 then return end
    if auraType == "BUFF" and dstFlags and band(dstFlags, MINE) ~= 0 and band(dstFlags, PETS) ~= 0 and sub:find("^SPELL_AURA_") then
        if not sub:find("BROKEN") then PetBuff(sub, dst, spell, spellName, tonumber(count)) end
        return
    end
    if sub == "SPELL_SUMMON" then
        if not dst then return end
        local dur = stays[spell] or 0
        local name = (spellName or dstName or "Summon"):gsub(" X%d+$", "")
        if not Quiet(name) then ns.char.summons[name] = spell end
        AddHelper(dst, name, select(2, ns.SpellInfo(spell)), dur, dstName)
        return
    end
    local p = pets[src]
    if p then
        p.last = GetTime()
        if p.once and sub:find("_DAMAGE$") then pets[src] = nil; HelpersChanged() end
    elseif band(srcFlags, GUARDIAN) ~= 0 and src ~= UnitGUID("pet") and srcName then
        -- One that came unannounced, or that a talent keeps longer.
        local o = oldNames[src]
        if o and o.once then return end
        AddHelper(src, o and o.name or srcName, o and o.icon or "Interface\\Icons\\Ability_Hunter_BeastCall", 0, srcName)
        pets[src].guess = true
    end
end

local function UpdateVisibility()
    local party, raid = GetNumPartyMembers() or 0, GetNumRaidMembers() or 0
    local mounted = IsMounted() and true or false
    local target = UnitExists("target") and true or false
    for _, bar in pairs(bars) do
        local c = bar.cfg
        local show, alpha = c.enabled, 1
        if not Preview(bar) then
            if show then
                if c.vis == "combat" then show = inCombat
                elseif c.vis == "target" then show = inCombat or target end
            end
            if show and c.hideMounted and mounted then show = false end
            if show and c.where ~= "any" then
                if c.where == "solo" then show = party == 0 and raid == 0
                elseif c.where == "group" then show = party > 0 or raid > 0
                elseif c.where == "raid" then show = raid > 0
                elseif c.where == "instance" then show = IsInInstance() and true or false end
            end
            alpha = inCombat and c.alphaCombat or c.alpha
            if show and c.mouseover and not MouseIsOver(bar) then alpha = 0 end
        end
        if show then
            if not bar:IsShown() then
                bar:Show()
                wipe(bar.last)
                bar.dirty, dirtyCD, dirtyAura = true, true, true
            end
            if bar.alpha ~= alpha then bar.alpha = alpha; bar:SetAlpha(alpha) end
        elseif bar:IsShown() then
            bar:Hide()
        end
    end
end

--------------------------------------------------------------------------------
--  The client's own class resource
--------------------------------------------------------------------------------
-- Its three frames, and the auras they show for one class or another. They are
-- only made see-through: the client goes on asking whether they are shown.
-- Life Force of the Necromancer stays, it holds the buttons for the summons.
local CLIENT = {
    CoAResourceBar = { 807389 },
    CoAResourceSegmentBar = { 807533, 500906, 804329, 800058, 500363, 804972, 801816, 704576 },
    CoAResourceOrb = { 500706, 680687, 706613, 500149, 805813, 680441, 802985, 803102, 804455 },
}
local followed, gone = {}, {}
local function HideClient()
    wipe(followed)
    if ns.db.hideClient then
        for _, bar in pairs(bars) do
            if bar.isRes and bar.cfg.enabled and not bar.collapsed and bar.trackID then followed[bar.trackID] = true end
        end
    end
    for name, ids in pairs(CLIENT) do
        local f, hide = _G[name], false
        if type(f) == "table" and f.SetAlpha then
            for i = 1, #ids do if followed[ids[i]] then hide = true end end
            if hide then
                if not gone[name] then gone[name] = { f:GetAlpha(), f:IsMouseEnabled() } end
                if f:GetAlpha() > 0 then f:SetAlpha(0) end
                if f:IsMouseEnabled() then gone[name][2] = true; f:EnableMouse(false) end
            elseif gone[name] then
                f:SetAlpha(gone[name][1])
                f:EnableMouse(gone[name][2] and true or false)
                gone[name] = nil
            end
        end
    end
end

--------------------------------------------------------------------------------
--  Move mode
--------------------------------------------------------------------------------
local movers = {}
local SNAP = 7
local guideX, guideY, gridFrame, toolbar

local function Lines(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer)
    t:SetTexture(r, g, b, a)
    return t
end
local function BuildGrid()
    gridFrame = CreateFrame("Frame", nil, UIParent)
    gridFrame:SetAllPoints(UIParent)
    gridFrame:SetFrameStrata("BACKGROUND")
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    for i = -floor(w / 80), floor(w / 80) do
        local t = Lines(gridFrame, "BACKGROUND", 1, 1, 1, i == 0 and 0.5 or 0.1)
        t:SetWidth(1); t:SetHeight(h)
        t:SetPoint("CENTER", i * 40, 0)
    end
    for i = -floor(h / 80), floor(h / 80) do
        local t = Lines(gridFrame, "BACKGROUND", 1, 1, 1, i == 0 and 0.5 or 0.1)
        t:SetHeight(1); t:SetWidth(w)
        t:SetPoint("CENTER", 0, i * 40)
    end
    local g = CreateFrame("Frame", nil, UIParent)
    g:SetAllPoints(UIParent)
    g:SetFrameStrata("HIGH")
    guideX = Lines(g, "OVERLAY", 1, 0.8, 0.2, 0.9)
    guideX:SetWidth(1); guideX:SetHeight(h); guideX:Hide()
    guideY = Lines(g, "OVERLAY", 1, 0.8, 0.2, 0.9)
    guideY:SetHeight(1); guideY:SetWidth(w); guideY:Hide()
end
local function ToolCheck(text, x, key)
    local c = ns.UI.Switch(toolbar, text, function(on)
        ns.db[key] = on
        ns.UpdateGrid()
    end)
    c:SetPoint("BOTTOMLEFT", x, 15)
    toolbar[key] = c
end
function ns.UpdateGrid()
    if not ns.db.locked and ns.db.grid then
        if not gridFrame then BuildGrid() end
        gridFrame:Show()
    elseif gridFrame then
        gridFrame:Hide()
    end
end
local function BuildToolbar()
    local UI = ns.UI
    local a = UI.accent
    toolbar = CreateFrame("Frame", "CoACDMMoveBar", UIParent)
    toolbar:SetWidth(440); toolbar:SetHeight(96)
    toolbar:SetPoint("TOP", 0, -20)
    toolbar:SetFrameStrata("DIALOG")
    UI.Box(toolbar, 0.05, 0.054, 0.063, 0.97, 1, 1, 1, 0.14)
    local line = UI.Fade(toolbar, "ARTWORK", "HORIZONTAL", a[1], a[2], a[3], 0.9, 0)
    UI.Tinted(function(r, g, b) line:SetGradientAlpha("HORIZONTAL", r, g, b, 0.9, r, g, b, 0) end)
    line:SetHeight(2)
    line:SetPoint("TOPLEFT", 1, -1)
    line:SetPoint("TOPRIGHT", -1, -1)
    local sign = UI.Glyph(toolbar, "move", 20)
    sign:SetPoint("TOPLEFT", 16, -16)
    UI.Tinted(function(r, g, b) sign:SetVertexColor(r, g, b) end)
    local t = UI.Text(toolbar, "Move the bars", "GameFontNormal")
    t:SetPoint("TOPLEFT", 48, -11)
    t = UI.Text(toolbar, "Drag to move, click for the settings. Mouse wheel: one pixel, with Shift sideways.", "Section")
    t:SetPoint("TOPLEFT", 48, -28)
    ToolCheck("Grid", 16, "grid")
    ToolCheck("Snap", 100, "snap")
    local b = UI.Button(toolbar, "Done", 100, function() ns.SetLocked(true) end)
    b:SetOn(true)
    b:SetPoint("BOTTOMRIGHT", -12, 11)
    -- Escape closes it, which ends the move mode.
    toolbar:Hide()
    toolbar:SetScript("OnHide", function() if not ns.db.locked then ns.SetLocked(true) end end)
    tinsert(UISpecialFrames, "CoACDMMoveBar")
end

-- Closest match of the moved edges (a, b, c) with the targets.
local function SnapTo(targets, a, b, c)
    local best, line
    for i = 1, #targets do
        local t = targets[i]
        for k = 1, 3 do
            local d = t - (k == 1 and a or k == 2 and b or c)
            if abs(d) <= SNAP and (not best or abs(d) < abs(best)) then best, line = d, t end
        end
    end
    return best or 0, line
end

-- key: bar id or a name of its own; cfg(): table with x, y; edge(): the fixed
-- point of the frame.
local function BlockOf(key)
    local bar, hops = bars[key], 0
    while ns.db.glue and bar and hops < 40 and (bar.cfg.side == "TOP" or bar.cfg.side == "BOTTOM") do
        local to = ns.AnchorFrame(bar.key)
        if not to or not to.cfg then break end
        bar, hops = to, hops + 1
    end
    return bar and bar.key
end
function ns.AddMover(key, frame, label, cfg, edge, onMoved)
    local m = CreateFrame("Frame", nil, UIParent)
    m.key, m.cfg = key, cfg
    m:SetFrameStrata("HIGH")
    m:SetPoint("TOPLEFT", frame, "TOPLEFT", -4, 4)
    m:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 4, -4)
    m.bg = m:CreateTexture(nil, "BACKGROUND")
    m.bg:SetAllPoints()
    m.label = ns.UI.Text(m, "")
    m.label:SetPoint("BOTTOM", m, "TOP", 0, 3)
    local function Tint(a)
        local c = ns.UI.accent
        m.bg:SetTexture(c[1], c[2], c[3], a)
        ns.UI.Box(m, 0, 0, 0, 0, c[1], c[2], c[3], 0.9)
    end
    m.Update = function()
        -- in a block the names would lie on top of each other; pointing tells them
        local alone = not bars[key] or BlockOf(key) == key
        for id in pairs(bars) do if alone and id ~= key and bars[key] and bars[id].cfg.enabled and BlockOf(id) == key then alone = false end end
        m.label:SetText(alone and label() or "")
        Tint(0.25)
    end
    m:EnableMouse(true)
    m:EnableMouseWheel(true)
    m:RegisterForDrag("LeftButton")
    m:Hide()
    -- What moves: in a block the bar that all others hang on.
    local function Moved()
        local id = bars[key] and BlockOf(key) or key
        if bars[id] then return bars[id].cfg, ns.AnchorFrame(id) and "ax" or "x", ns.AnchorFrame(id) and "ay" or "y", id end
        return cfg(), "x", "y", id
    end
    local function Apply()
        if bars[key] then Settle() else ns.ApplyPosition(frame, cfg(), edge()) end
        if ns.PositionChanged then
            local _, _, _, id = Moved()
            ns.PositionChanged(id)
        end
    end
    local function Cursor()
        local x, y = GetCursorPosition()
        local s = UIParent:GetEffectiveScale()
        return x / s, y / s
    end
    m:SetScript("OnEnter", function(self)
        Tint(0.45)
        local c, kx, ky, id = Moved()
        ns.UI.ShowHint(self, label(), format("x %d, y %d", c[kx], c[ky]) .. (id ~= key
            and "\nPart of the block: all of it moves. To take the bar out, choose \"Attach to: the screen\" under Layout." or kx == "ax" and " (attached)" or ""), true)
    end)
    m:SetScript("OnLeave", function() Tint(0.25); ns.UI.HideHint() end)
    m:SetScript("OnDragStart", function(self)
        local c, kx, ky, id = Moved()
        local cx, cy = Cursor()
        if bars[id] and bars[id].l then TakePlace(bars[id]) end
        local ox, oy = c[kx], c[ky]
        local l, r, t, b = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
        local xs, ys = { UIParent:GetWidth() / 2 }, { UIParent:GetHeight() / 2 }
        for _, o in ipairs(movers) do
            local f = o.frame
            if o.m ~= self and o.m:IsShown() and f:GetLeft() and not (bars[key] and bars[o.m.key] and BlockOf(o.m.key) == id) then
                xs[#xs + 1], xs[#xs + 2], xs[#xs + 3] = f:GetLeft(), f:GetRight(), (f:GetLeft() + f:GetRight()) / 2
                ys[#ys + 1], ys[#ys + 2], ys[#ys + 3] = f:GetTop(), f:GetBottom(), (f:GetTop() + f:GetBottom()) / 2
            end
        end
        self.moved = true
        self:SetScript("OnUpdate", function()
            local x, y = Cursor()
            local dx, dy = x - cx, y - cy
            local lx, ly
            if ns.db.snap and l and not IsAltKeyDown() then
                local sx, sy
                sx, lx = SnapTo(xs, l + dx, (l + r) / 2 + dx, r + dx)
                sy, ly = SnapTo(ys, t + dy, (t + b) / 2 + dy, b + dy)
                dx, dy = dx + sx, dy + sy
            end
            if not gridFrame then BuildGrid(); ns.UpdateGrid() end
            if lx then guideX:ClearAllPoints(); guideX:SetPoint("LEFT", UIParent, "LEFT", lx, 0); guideX:Show() else guideX:Hide() end
            if ly then guideY:ClearAllPoints(); guideY:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, ly); guideY:Show() else guideY:Hide() end
            c[kx], c[ky] = floor(ox + dx + 0.5), floor(oy + dy + 0.5)
            Apply()
        end)
    end)
    m.Stop = function()
        m:SetScript("OnUpdate", nil)
        if guideX then guideX:Hide(); guideY:Hide() end
    end
    m:SetScript("OnDragStop", function(self)
        self.Stop()
        if onMoved then onMoved() end
    end)
    m:SetScript("OnMouseDown", function(self) self.moved = nil end)
    m:SetScript("OnMouseUp", function(self)
        if bars[key] and ns.DropCursor(key) then return end
        if not self.moved then ns.OpenOptions(key) end
    end)
    m:SetScript("OnReceiveDrag", function() if bars[key] then ns.DropCursor(key) end end)
    m:SetScript("OnMouseWheel", function(_, d)
        local c, kx, ky = Moved()
        if IsShiftKeyDown() then c[kx] = c[kx] + d else c[ky] = c[ky] + d end
        Apply()
        if onMoved then onMoved() end
    end)
    movers[#movers + 1] = { m = m, frame = frame }
    return m
end

-- What the cursor carries, as an entry: a spell of the book or an item.
function ns.CursorEntry()
    local kind, a, b, c = GetCursorInfo()
    if kind == "spell" then
        local name = a and ns.Tell(GetSpellName, a, b or "spell")
        if name and ns.known[name] then return name end
        for _, id in ipairs({ c or false, a or false }) do
            name = id and ns.SpellInfo(id)
            if name and ns.known[name] then return name end
        end
    elseif kind == "item" and a then
        return "item:" .. a
    end
end
function ns.DropCursor(key, pos)
    local e = ns.CursorEntry()
    if not e then return false end
    ClearCursor()
    if ns.IsRes(ns.db.bars[key]) then return true end
    if e:find("^item:") and ns.db.bars[key].kind ~= "cooldown" then
        ns.Print("Items go on a cooldown bar.")
        return true
    end
    ns.AddEntry(key, e, pos)
    return true
end

function ShowMovers()
    for _, e in ipairs(movers) do
        local m = e.m
        local gone = not bars[m.key] and frames[m.key]
        if not ns.db.locked and not gone and not (bars[m.key] and bars[m.key].collapsed) and m.cfg() and m.cfg().enabled then m.Update(); m:Show() else m.Stop(); m:Hide() end
    end
end
function ns.SetLocked(locked)
    if InCombatLockdown() and not locked then
        ns.Print("Not in combat.")
        return
    end
    locked = locked and true or false
    if ns.db.locked == locked then return end
    ns.db.locked = locked
    if not toolbar then BuildToolbar() end
    ShowMovers()
    ns.UpdateGrid()
    if locked then toolbar:Hide() else
        toolbar.grid:SetChecked(ns.db.grid)
        toolbar.snap:SetChecked(ns.db.snap)
        toolbar:Show()
    end
    ns.Fire("STYLE")
    ns.Fire("LOCK")
end

--------------------------------------------------------------------------------
--  Driver
--------------------------------------------------------------------------------
local driver = CreateFrame("Frame")
driver:Hide()
local tText, tUse, tSlow = 0, 0, 0
local ready

-- Bar frames for the bars of the profile.
local function SyncBars()
    if not ready then return end
    wipe(bars)
    for _, key in ipairs(ns.db.order) do
        local bar = frames[key]
        if not bar then
            bar = CreateFrame("Frame", "CoACDM_" .. key, UIParent)
            bar.key, bar.icons, bar.n, bar.last, bar.has = key, {}, 0, {}, {}
            bar:SetFrameStrata("LOW")
            Size(bar, 1, 1)
            frames[key] = bar
            ns.AddMover(key, bar, function() return bar.cfg.name end, function() return bar.cfg end, function() return Edge(bar.cfg) end)
        end
        bars[key] = bar
        bar.cfg = ns.db.bars[key]
        wipe(bar.last)
    end
    for key, bar in pairs(frames) do if not bars[key] then bar:Hide() end end
    ShowMovers()
    ns.UpdateGrid()
    if toolbar and ns.db.locked then toolbar:Hide() end
    StylePulse()
    dirtyLayout, dirtyKeys = true, true
end

local function Rebuild()
    ReadTracks()
    for _, key in ipairs(ns.db.order) do
        local bar = bars[key]
        local c = bar.cfg
        bar.isCD, bar.isRes = c.kind == "cooldown", ns.IsRes(c)
        bar.relayout, bar.dirty = true, true
        if bar.isCD then
            BuildCooldownBar(bar)
        elseif bar.isRes then
            bar.n = 0
            BuildRes(bar)
        else
            bar.store = c.kind == "guardian" and (c.group and helpers or helpersEach) or Store(c.unit, c.kind == "buff" and "HELPFUL" or "HARMFUL")
            bar.list = ns.GetList(key)
            wipe(bar.has)
            bar.pets = nil
            for _, e in ipairs(bar.list) do
                bar.has[e] = true
                if petName[e] then bar.pets = true end
            end
            for _, f in ipairs(bar.icons) do f.entry = nil end
            bar.n = 0
        end
    end
    Settle()
    ShowMovers()
    for _, s in pairs(stores) do s.dirty = true end
    dirtyCD, dirtyAura = true, true
    UpdateVisibility()
end

-- The sliding fill of timer bars.
local function AnimateTimers(bar, now)
    local c, preview = bar.cfg, Preview(bar)
    for i = 1, bar.n do
        local f = bar.icons[i]
        if f.sb then
            local v = f.missing and not preview and 0 or 1
            local sb, moving = f.sb, f.expires and f.dur and f.dur > 0
            if moving then
                v = max(0, min(1, (f.expires - now) / f.dur))
                if c.barFill == "fill" then v = 1 - v end
            end
            sb:SetValue(v)
            if moving and c.spark and v > 0.01 and v < 0.99 then
                sb.spark:SetPoint("CENTER", sb, "LEFT", v * sb.w, 0)
                sb.spark:Show()
            elseif sb.spark:IsShown() then
                sb.spark:Hide()
            end
        end
    end
end

-- Tooltips. The bars never take the mouse, or no click on them would reach the
-- world and the camera; this looks where it is instead. The tooltip is our own:
-- the client keeps the usual one for what stands behind the bars.
local tip, hovered
local function UnderMouse()
    if not ns.db.tooltips or not ns.db.locked then return end
    if IsMouselooking and IsMouselooking() then return end
    local over = GetMouseFocus()
    if over and over ~= WorldFrame and over ~= UIParent then return end
    for _, bar in pairs(bars) do
        if bar:IsShown() and (bar.alpha or 1) > 0 and MouseIsOver(bar) then
            if bar.isRes then
                if bar.def and bar.cfg.kind ~= "power" and not bar.collapsed and bar.box:GetAlpha() > 0 then return bar.box, bar end
            else
                for i = 1, bar.n do
                    local f = bar.icons[i]
                    if f.entry and not f.hid and f:IsShown() and MouseIsOver(f) then return f end
                end
            end
        end
    end
end
local function Hover()
    local f, res = UnderMouse()
    if f == hovered then return end
    hovered = f
    if not f then tip:Hide() return end
    if not tip then tip = CreateFrame("GameTooltip", "CoACDMTooltip", UIParent, "GameTooltipTemplate") end
    tip:SetOwner(f, "ANCHOR_RIGHT")
    if not res then ns.EntryTooltip(f.entry, tip)
    elseif res.trackID then tip:SetHyperlink("spell:" .. res.trackID)
    else tip:SetText(res.def.name) end
    tip:Show()
end

local function Drive(el)
    local now = GetTime()
    tText, tUse, tSlow = tText + el, tUse + el, tSlow + el
    if dirtyKeys and tSlow >= 0.5 then
        tSlow, dirtyKeys = 0, false
        ReadKeys()
        dirtyLayout = true
    end
    if dirtyLayout then dirtyLayout = false; Rebuild() end
    if dirtyAura then
        dirtyAura = false
        for _, s in pairs(stores) do
            if s.dirty then
                Scan(s)
                s.fresh = true
            end
        end
        for _, bar in pairs(bars) do
            if bar.isRes then
                if bar.def and bar:IsShown() then UpdateRes(bar, now) end
            elseif not bar.isCD and (bar.store.fresh or bar.dirty or (bar.pets and petStore.fresh)) and bar:IsShown() then
                bar.dirty = nil
                UpdateAuraBar(bar, now)
            end
        end
        for _, s in pairs(stores) do s.fresh = nil end
        dirtyCD = true
    end
    if dirtyCD then
        dirtyCD = false
        for _, bar in pairs(bars) do
            if bar.isCD and bar:IsShown() then
                for i = 1, bar.n do UpdateCooldownIcon(bar, bar.icons[i], now) end
                if bar.relayout then Place(bar) end
            end
        end
    end
    if unsettled then Settle() end
    if tText >= 0.1 then
        tText = 0
        Hover()
        CheckHelpers(now)
        for _, bar in pairs(bars) do
            if bar.isRes and bar:IsShown() and bar.box then
                if TimeText(bar.box, now) then MarkAuras() end
            elseif bar:IsShown() then
                for i = 1, bar.n do
                    if TimeText(bar.icons[i], now) then
                        if bar.isCD then dirtyCD = true
                        else bar.dirty, bar.store.dirty, petStore.dirty, dirtyAura = true, true, true, true end
                    end
                end
            end
        end
    end
    if tUse >= 0.2 then
        tUse, anyGlow = 0, false
        if askAgain then askAgain, dirtyCD = nil, true end
        UpdateVisibility()
        HideClient()
        for _, bar in pairs(bars) do
            if Lags(bar) then
                if bar.isRes then BuildRes(bar) else
                    for i = 1, #bar.icons do bar.icons[i].entry = nil end
                    bar.dirty, dirtyAura, dirtyLayout = true, true, dirtyLayout or bar.isCD
                end
            end
        end
        local hasTarget = ns.db.rangeColor and UnitExists("target")
        for _, bar in pairs(bars) do
            if bar:IsShown() then
                for i = 1, bar.n do
                    local f = bar.icons[i]
                    if bar.isCD then UpdateUsable(f, hasTarget) end
                    UpdateGlow(f, now)
                end
            end
        end
    end
    for _, bar in pairs(bars) do
        if bar.isRes and bar.box and bar:IsShown() then AnimateRes(bar, now, el) end
        if bar:IsShown() then
            if anyGlow then
                for i = 1, bar.n do
                    local f = bar.icons[i]
                    if f.glowOn then AnimateGlow(f, now) end
                end
            end
            if bar.cfg.style == "bar" then AnimateTimers(bar, now) end
        end
    end
end
driver:SetScript("OnUpdate", function(_, el)
    local ok, err = pcall(Drive, el)
    if not ok then ns.Fail("the bars", err) end
end)

local function UnitChanged(unit, forget)
    if unit == "pet" then petStore.dirty, dirtyAura = true, true end
    for _, s in pairs(stores) do
        if s.unit == unit then s.dirty = true; dirtyAura = true end
    end
    if forget then
        -- Another unit: what it lacks or has is no news.
        for _, bar in pairs(bars) do if not bar.isCD and bar.cfg.unit == unit then wipe(bar.last) end end
    end
end
driver:SetScript("OnEvent", function(_, event, arg1, ...)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        CombatLog(arg1, ...)
    elseif event == "UNIT_AURA" then
        UnitChanged(arg1)
    elseif event == "PLAYER_TARGET_CHANGED" then
        UnitChanged("target", true)
        UpdateVisibility()
    elseif event == "PLAYER_FOCUS_CHANGED" then
        UnitChanged("focus", true)
    elseif event == "UNIT_PET" then
        if arg1 == "player" then UnitChanged("pet", true); HelpersChanged() end
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        inCombat = event == "PLAYER_REGEN_DISABLED"
        if inCombat and not ns.db.locked then ns.SetLocked(true) end
        UpdateVisibility()
    elseif event == "PLAYER_ENTERING_WORLD" then
        inCombat = InCombatLockdown() and true or false
        ns.UpdatePixel()
        for _, bar in pairs(bars) do wipe(bar.last) end
        ForgetHelpers()
        dirtyLayout, dirtyKeys = true, true
    elseif event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
        ns.UpdatePixel()
        dirtyLayout = true
    elseif event == "ACTIONBAR_SLOT_CHANGED" or event == "UPDATE_BINDINGS" then
        dirtyKeys = true
    elseif event == "UNIT_INVENTORY_CHANGED" then
        if arg1 == "player" then dirtyLayout = true end
    elseif event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW" or event == "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE" then
        local name = arg1 and ns.SpellInfo(arg1)
        if name then glowing[name] = event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW" or nil end
    else
        dirtyCD = true
    end
end)

--------------------------------------------------------------------------------
--  Pictures of a profile for the options, drawn by the code of the real bars
--------------------------------------------------------------------------------
local EMPTY = { n = 0, gen = 0, list = {}, rec = {} }
local function DrawBar(bar, now, limit)
    local c = bar.cfg
    bar.isCD, bar.isRes = c.kind == "cooldown", ns.IsRes(c)
    bar.relayout, bar.n, bar.limit = true, 0, limit
    if bar.isRes then
        for _, f in ipairs(bar.icons) do f:Hide() end
        BuildRes(bar)
        if bar.collapsed then return end
        UpdateRes(bar, now)
        AnimateRes(bar, now, 1)
        TimeText(bar.box, now)
        ns.StopGlow(bar.box)
        return
    end
    if bar.box then bar.box:Hide() end
    bar.collapsed = nil
    for _, f in ipairs(bar.icons) do f.entry = nil end
    if bar.isCD then
        BuildCooldownBar(bar)
        for i = 1, bar.n do
            local f = bar.icons[i]
            UpdateCooldownIcon(bar, f, now)
            -- one is on cooldown, one is running
            if i == 2 then SetDesat(f, ns.db.desaturate); SetTimer(f, now + 8, 20)
            elseif i == 3 then SetActive(f, true); SetTimer(f, now + 14, 20) end
        end
    else
        bar.store, bar.list = EMPTY, {}
        for i, e in ipairs((ns.GetList(bar.key))) do if i <= limit then bar.list[i] = e end end
        UpdateAuraBar(bar, now)
    end
    Place(bar)
    for i = 1, bar.n do
        local f = bar.icons[i]
        TimeText(f, now)
        f.cd:Hide()
    end
    if c.style == "bar" then AnimateTimers(bar, now) end
end
local function DrawAll(p, o)
    local now, root = GetTime(), stage
    for _, bar in pairs(root.pool) do bar:Hide() end
    wipe(bars)
    for _, key in ipairs(p.order) do
        local c = p.bars[key]
        local limit = o.limit[key] or o.limit.all
        if c.enabled and limit then
            local bar = root.pool[key]
            if not bar then
                bar = CreateFrame("Frame", nil, root)
                bar.key, bar.icons, bar.n, bar.last, bar.has = key, {}, 0, {}, {}
                root.pool[key] = bar
            end
            bar.cfg, bars[key] = c, bar
            Size(bar, 1, 1)
        end
    end
    for _, key in ipairs(p.order) do if bars[key] then DrawBar(bars[key], now, o.limit[key] or o.limit.all) end end
    for _ = 1, 2 do -- bars as wide as one drawn after them
        for _, bar in pairs(bars) do
            if Lags(bar) then DrawBar(bar, now, o.limit[bar.key] or o.limit.all) end
        end
    end
    Settle()
    local l, r, b, t = o.figure and -20 or 1e4, o.figure and 20 or -1e4, o.figure and -56 or 1e4, o.figure and 56 or -1e4
    for _, bar in pairs(bars) do
        if not bar.collapsed then
            bar:Show()
            local out = ns.Reach(bar.cfg)
            l, r = min(l, bar.l - out), max(r, bar.l + bar.w + out)
            local f = bar.isRes and bar.cfg.kind ~= "power" and bar.box
            if f then -- what stands beside a resource
                l = min(l, bar.l - (f.legendW or 0))
                if f.text:IsShown() then r = max(r, bar.l + bar.w + out + 6 + (f.text:GetStringWidth() or 0) + max(0, bar.cfg.timerX)) end
            end
            b, t = min(b, bar.b - out), max(t, bar.b + bar.h + out)
        end
    end
    return l, r, b, t
end
-- Draws profile p into frame f. o: w, h = size of the picture, limit = { [bar]
-- or all = icons at most }, figure = leave room for the character, sample = also
-- spells the character does not know.
function ns.DrawStage(f, p, o)
    local root = f.stage
    if not root then
        root = CreateFrame("Frame", nil, f)
        root:SetWidth(1); root:SetHeight(1)
        root.pool, root.bars, root.k = {}, {}, 1
        f.stage = root
    end
    local db, real, px, d1, d2, d3, un, ask = ns.db, bars, ns.px, dirtyCD, dirtyAura, dirtyLayout, unsettled, askAgain
    sampling = o.sample
    local base = px * UIParent:GetEffectiveScale() / f:GetEffectiveScale()
    p.locked, p.tooltips = false, false
    ns.db, bars, stage = p, root.bars, root
    local ok, err = pcall(function()
        for try = 1, 5 do
            ns.px = base / root.k
            root:SetScale(root.k)
            local l, r, b, t = DrawAll(p, o)
            local k = min(1, (o.w - 12) / max(1, r - l), (o.h - 12) / max(1, t - b))
            root:ClearAllPoints()
            root:SetPoint("CENTER", f, "CENTER", -(l + r) / 2, -(b + t) / 2)
            if abs(k - root.k) < 0.01 or try == 5 then break end -- what is drawn fits its scale
            root.k = k
        end
    end)
    ns.db, bars, stage, ns.px, dirtyCD, dirtyAura, dirtyLayout, unsettled, askAgain, sampling = db, real, nil, px, d1, d2, d3, un, ask, nil
    if not ok then ns.Fail("a preview", err) end
    return root
end

ns.On("READY", function()
    ready = true
    CreatePulse()
    ns.AddMover("pulse", flash, function() return "Ready flash" end, function() return ns.db.pulse end, function() return "CENTER" end)
    SyncBars()
    for _, e in ipairs({ "UNIT_AURA", "COMBAT_LOG_EVENT_UNFILTERED", "UNIT_DISPLAYPOWER", "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "UNIT_PET", "PLAYER_REGEN_DISABLED",
        "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "ACTIONBAR_SLOT_CHANGED", "UPDATE_BINDINGS", "UNIT_INVENTORY_CHANGED",
        "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN", "SPELL_UPDATE_CHARGES", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED",
        "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE" }) do
        pcall(driver.RegisterEvent, driver, e)
    end
    driver:Show()
end)
ns.On("PROFILE", SyncBars)
ns.On("LISTS", function() dirtyLayout, dirtyKeys = true, true end)
ns.On("STYLE", function()
    dirtyLayout = true
    if ready then StylePulse(); ShowMovers() end
end)
