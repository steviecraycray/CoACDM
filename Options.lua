-- CoA Cooldown Manager: the options window (/ccdm) and the minimap button.
local _, ns = ...

local floor, max, min = math.floor, math.max, math.min
local ACCENT = { 0.2, 0.84, 0.65 }   -- becomes ns.db.uiColor: the class colour or one's own
-- What wears the accent, painted anew when it changes.
local tints = {}
local function Tinted(fn)
    tints[#tints + 1] = fn
    fn(ACCENT[1], ACCENT[2], ACCENT[3])
end
local function UpdateAccent()
    local r, g, b = ns.Color(ns.db.uiColor)
    if r == ACCENT[1] and g == ACCENT[2] and b == ACCENT[3] then return end
    ACCENT[1], ACCENT[2], ACCENT[3] = r, g, b
    for _, fn in ipairs(tints) do fn(r, g, b) end
end
local FLAT = "Interface\\Buttons\\WHITE8X8"
local BOX = { bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 }

local win                     -- the window
local cur = "essential"       -- bar shown
local view, sub = "bar", "Spells"
local selected                -- entry whose own settings are open
local preview = true
local Refresh, RefreshSpells

local function Bar() return ns.db.bars[cur] or ns.db.bars.essential end
local function IsCD() return Bar().kind == "cooldown" end
local function IsRes() return ns.IsRes(Bar()) end
local function Style() ns.Fire("STYLE") end

--------------------------------------------------------------------------------
--  Widgets: near-black surfaces, white in low opacity, one accent colour
--------------------------------------------------------------------------------
local ART = ns.ART
local FONT = ns.Media("font", "Expressway")
-- One scale of type: title, name, label, hint, section.
local KINDS = { GameFontHighlightSmall = { 12, 0.86 }, GameFontDisableSmall = { 12, 0.52 }, GameFontNormal = { 13, 1 }, GameFontNormalLarge = { 20, 1 }, Section = { 11, 0.6 } }
local function Fill(f, r, g, b, a, layer)
    local t = f:CreateTexture(nil, layer or "BACKGROUND")
    t:SetTexture(r, g, b, a or 1)
    return t
end
-- A colour running out towards one side.
local function Fade(f, layer, dir, r, g, b, a1, a2)
    local t = f:CreateTexture(nil, layer)
    t:SetTexture(FLAT)
    t:SetGradientAlpha(dir, r, g, b, a1, r, g, b, a2)
    return t
end
-- A picture of the addon. One the client does not know yet: shapes become
-- plain squares, the rest stays empty.
local function SetArt(t, file)
    if not ns.artMissing then t:SetTexture(ART .. file)
    else t:SetTexture((file == "dot" or file == "pill") and FLAT or nil) end
end
local function Art(f, layer, file)
    local t = f:CreateTexture(nil, layer)
    SetArt(t, file)
    return t
end
-- The signs of the window, all from one file and in one weight.
local GLYPHS = {}
for i, n in ipairs({ "logo", "cooldown", "utility", "buff", "debuff", "power", "resource", "spec", "guardian", "plus", "presets", "appearance",
    "alerts", "reminders", "general", "profiles", "close", "down", "right", "warn", "move", "check" }) do GLYPHS[n] = i - 1 end
local INSTEAD = { plus = "Interface\\Buttons\\UI-PlusButton-Up", down = "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up",
    right = "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up", close = "Interface\\Buttons\\UI-StopButton", check = FLAT }
local function SetGlyph(t, name)
    if ns.glyphsMissing then
        t:SetTexture(INSTEAD[name] or "Interface\\Icons\\INV_Misc_PocketWatch_01")
        t:SetTexCoord(0.1, 0.9, 0.1, 0.9)
        return
    end
    local x, y = GLYPHS[name] % 8, floor(GLYPHS[name] / 8)
    t:SetTexture(ART .. "glyphs")
    t:SetTexCoord(x / 8, (x + 1) / 8, y / 4, (y + 1) / 4)
end
local function Glyph(f, name, size, layer)
    local t = f:CreateTexture(nil, layer or "ARTWORK")
    t:SetWidth(size); t:SetHeight(size)
    SetGlyph(t, name)
    return t
end
local function Surface(f, r, g, b, a)
    if not f.surface then
        f.surface = f:CreateTexture(nil, "BACKGROUND")
        f.surface:SetAllPoints()
    end
    f.surface:SetTexture(r, g, b, a or 1)
end
local function Box(f, r, g, b, a, er, eg, eb, ea)
    f:SetBackdrop(BOX)
    f:SetBackdropColor(r, g, b, a)
    f:SetBackdropBorderColor(er or 0, eg or 0, eb or 0, ea or 1)
end
local function Text(parent, text, template)
    local k = KINDS[template or "GameFontHighlightSmall"]
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, k[1], "")
    fs:SetTextColor(k[2], k[2], k[2])
    fs:SetShadowColor(0, 0, 0, 0.8)
    fs:SetShadowOffset(1, -1)
    fs:SetJustifyH("LEFT")
    fs:SetText(text or "")
    return fs
end
-- The hints of the window look like the window. Spells keep the tooltip of the
-- client.
local hint
local function HideHint() if hint then hint:Hide() end end
local function ShowHint(owner, title, body, below)
    if not hint then
        hint = CreateFrame("Frame", nil, UIParent)
        hint:SetFrameStrata("TOOLTIP")
        hint:SetClampedToScreen(true)
        Box(hint, 0.045, 0.048, 0.056, 0.98, 1, 1, 1, 0.2)
        hint.line = Fill(hint, 1, 1, 1, 1, "ARTWORK")
        hint.line:SetWidth(2)
        hint.line:SetPoint("TOPLEFT", 1, -1)
        hint.line:SetPoint("BOTTOMLEFT", 1, 1)
        hint.title = Text(hint, "", "GameFontNormal")
        hint.title:SetPoint("TOPLEFT", 12, -9)
        hint.body = Text(hint, "")
        hint.body:SetPoint("TOPLEFT", 12, -28)
        hint.body:SetTextColor(0.68, 0.69, 0.72)
        hint.body:SetJustifyV("TOP")
    end
    hint.line:SetTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    hint:SetScale((win and win:IsShown() or ns.guide and ns.guide:IsShown()) and tonumber(ns.global.scale) or 1)
    hint.title:SetText(title)
    hint.body:SetWidth(0)
    hint.body:SetText(body or "")
    local w = body and min(260, hint.body:GetStringWidth() + 2) or 0
    if body then hint.body:SetWidth(w); hint.body:Show() else hint.body:Hide() end
    hint:SetWidth(max(hint.title:GetStringWidth(), w) + 24)
    hint:SetHeight(body and 38 + hint.body:GetStringHeight() or 30)
    hint:ClearAllPoints()
    if below then hint:SetPoint("TOP", owner, "BOTTOM", 0, -6) else hint:SetPoint("BOTTOMLEFT", owner, "TOPRIGHT", 4, 2) end
    hint:Show()
end
local function Tip(f, title, body)
    f:SetScript("OnEnter", function(self) ShowHint(self, title, body) end)
    f:SetScript("OnLeave", HideHint)
end
local function Hover(b, a)
    b:SetHighlightTexture(FLAT)
    b:GetHighlightTexture():SetVertexColor(1, 1, 1, a or 0.06)
end
local function Button(parent, text, w, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(w)
    b:SetHeight(24)
    b.text = Text(b, text)
    b.text:SetPoint("CENTER")
    b.SetLabel = function(_, t) b.text:SetText(t) end
    b.SetOn = function(_, on)
        b.on = on
        if on then
            Box(b, ACCENT[1] * 0.42, ACCENT[2] * 0.42, ACCENT[3] * 0.42, 1, ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
            b.text:SetTextColor(1, 1, 1)
        else
            Box(b, 0.1, 0.105, 0.12, 0.95, 1, 1, 1, 0.16)
            b.text:SetTextColor(0.78, 0.78, 0.8)
        end
    end
    b:SetOn(false)
    tints[#tints + 1] = function() if b.on then b:SetOn(true) end end
    Hover(b)
    b:SetScript("OnClick", onClick)
    return b
end
-- Asks by its own label: the second click within 4 s does it.
local function ConfirmButton(parent, text, w, onYes)
    local b
    b = Button(parent, text, w, function()
        if b.ask then b.ask = nil; b:SetLabel(text); b:SetScript("OnUpdate", nil); onYes() return end
        b.ask = 4
        b:SetLabel("|cffff6060Click again|r")
        b:SetScript("OnUpdate", function(_, el)
            b.ask = b.ask - el
            if b.ask <= 0 then b.ask = nil; b:SetLabel(text); b:SetScript("OnUpdate", nil) end
        end)
    end)
    return b
end
-- Leaving a box saves it: done before the page shows something else.
local focus
local function Unfocus()
    if focus then local e = focus; focus = nil; e:ClearFocus() end
end
local function Edit(parent, w)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetAutoFocus(false)
    e:SetFont(FONT, 12, "")
    e:SetTextColor(0.9, 0.9, 0.92)
    e:SetWidth(w)
    e:SetHeight(24)
    e:SetTextInsets(8, 8, 0, 0)
    e.Blur = function() Box(e, 0.02, 0.022, 0.028, 0.8, 1, 1, 1, 0.14) end
    e.Blur()
    e:SetScript("OnEditFocusGained", function(self) focus = self; self:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1) end)
    e:SetScript("OnEditFocusLost", e.Blur)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return e
end
-- The pill with its knob.
local function Pill(parent)
    local c = CreateFrame("Frame", nil, parent)
    c:SetWidth(30)
    c:SetHeight(16)
    c.track = Art(c, "BORDER", "pill")
    c.track:SetAllPoints()
    c.knob = Art(c, "ARTWORK", "dot")
    c.knob:SetWidth(12)
    c.knob:SetHeight(12)
    c.Set = function(_, on)
        c.on = on
        c.knob:ClearAllPoints()
        if on then
            c.track:SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
            -- a dark knob on a bright pill
            local k = ACCENT[1] * 0.3 + ACCENT[2] * 0.59 + ACCENT[3] * 0.11 > 0.8 and 0.1 or 1
            c.knob:SetVertexColor(k, k, k, 1)
            c.knob:SetPoint("RIGHT", -2, 0)
        else
            c.track:SetVertexColor(0.27, 0.27, 0.29, 0.7)
            c.knob:SetVertexColor(1, 1, 1, 0.5)
            c.knob:SetPoint("LEFT", 2, 0)
        end
    end
    tints[#tints + 1] = function() if c.on then c:Set(true) end end
    return c
end
-- An on / off switch with its label behind it.
local function Switch(parent, text, onClick)
    local c = CreateFrame("Button", nil, parent)
    c:SetWidth(30)
    c:SetHeight(16)
    c.pill = Pill(c)
    c.pill:SetPoint("LEFT")
    c.label = Text(c, text)
    c.label:SetPoint("LEFT", c, "RIGHT", 7, 0)
    c:SetHitRectInsets(0, -min(250, c.label:GetStringWidth() + 9), -4, -4)
    c.SetChecked = function(_, on)
        c.checked = on and true or false
        c.pill:Set(c.checked)
    end
    c.GetChecked = function() return c.checked end
    c:SetChecked(false)
    c:SetScript("OnClick", function() c:SetChecked(not c.checked); onClick(c.checked) end)
    return c
end
-- Scrolling area with a slim bar; s.child holds the contents.
local function Scroll(parent)
    local s = CreateFrame("ScrollFrame", nil, parent)
    s.child = CreateFrame("Frame", nil, s)
    s.child:SetWidth(730)
    s.child:SetHeight(10)
    s:SetScrollChild(s.child)
    local bar = CreateFrame("Slider", nil, s)
    bar:SetOrientation("VERTICAL")
    bar:SetPoint("TOPLEFT", s, "TOPRIGHT", 5, 0)
    bar:SetPoint("BOTTOMLEFT", s, "BOTTOMRIGHT", 5, 0)
    bar:SetWidth(5)
    Surface(bar, 1, 1, 1, 0.03)
    bar:SetThumbTexture(FLAT)
    local th = bar:GetThumbTexture()
    th:SetWidth(5)
    th:SetHeight(60)
    th:SetVertexColor(1, 1, 1, 0.27)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetValue(0)
    bar:SetScript("OnValueChanged", function(_, v) s:SetVerticalScroll(v) end)
    s.bar = bar
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(_, d) bar:SetValue(max(0, min(s.range or 0, bar:GetValue() - d * 45))) end)
    s.Fit = function(_, h)
        s.child:SetHeight(max(1, h))
        s.range = max(0, h - s:GetHeight())
        bar:SetMinMaxValues(0, s.range)
        if bar:GetValue() > s.range then bar:SetValue(s.range) end
        if s.range > 1 then bar:Show() else bar:Hide() end
    end
    return s
end

--------------------------------------------------------------------------------
--  Dropdown menu (one for all; the stock one would taint)
--------------------------------------------------------------------------------
local menu
local ROWS = 14
local function MenuUpdate()
    local n = #menu.items
    menu.top = max(0, min(menu.top, n - ROWS))
    for i = 1, ROWS do
        local r, it = menu.rows[i], menu.items[i + menu.top]
        if it then
            r.item = it
            r.text:SetText(it[2])
            r.text:SetFont(FONT, 12, "")
            if menu.media == "font" then r.text:SetFont(ns.Media("font", it[1]), 12) end
            if menu.media == "statusbar" then
                r.tex:SetTexture(ns.Media("statusbar", it[1]))
                r.tex:Show()
            else
                r.tex:Hide()
            end
            if menu.value ~= nil and it[1] == menu.value then r.mark:Show() else r.mark:Hide() end
            r:Show()
        else
            r:Hide()
        end
    end
    menu:SetHeight(min(n, ROWS) * 21 + 8)
    menu.more:SetText(n > ROWS and "mouse wheel for more" or "")
end
local function OpenMenu(owner, items, value, onPick, media)
    if not menu then
        local catch = CreateFrame("Button", nil, UIParent)
        catch:SetAllPoints(UIParent)
        catch:SetFrameStrata("FULLSCREEN_DIALOG")
        catch:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        menu = CreateFrame("Frame", nil, catch)
        Box(menu, 0.075, 0.08, 0.092, 0.98, 1, 1, 1, 0.22)
        menu:SetFrameLevel(catch:GetFrameLevel() + 5)
        menu:EnableMouse(true)
        menu:EnableMouseWheel(true)
        menu:SetScript("OnMouseWheel", function(_, d) menu.top = menu.top - d * 3; MenuUpdate() end)
        menu.catch, menu.rows = catch, {}
        menu.more = Text(menu, "", "GameFontDisableSmall")
        menu.more:SetPoint("TOP", menu, "BOTTOM", 0, -2)
        catch:SetScript("OnClick", function() catch:Hide() end)
        for i = 1, ROWS do
            local r = CreateFrame("Button", nil, menu)
            r:SetHeight(21)
            r:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -4 - (i - 1) * 21)
            r:SetPoint("RIGHT", menu, "RIGHT", -4, 0)
            r.tex = r:CreateTexture(nil, "BACKGROUND")
            r.tex:SetAllPoints()
            r.mark = Fill(r, 1, 1, 1, 1, "ARTWORK")
            Tinted(function(x, y, z) r.tex:SetVertexColor(x * 0.5, y * 0.5, z * 0.5); r.mark:SetTexture(x, y, z, 1) end)
            r.mark:SetWidth(3)
            r.mark:SetPoint("TOPLEFT")
            r.mark:SetPoint("BOTTOMLEFT")
            r.text = Text(r)
            r.text:SetPoint("LEFT", 9, 0)
            Hover(r)
            r:SetScript("OnClick", function()
                catch:Hide()
                menu.pick(r.item[1])
            end)
            menu.rows[i] = r
        end
    end
    menu.items, menu.value, menu.pick, menu.media, menu.top = items, value, onPick, media, 0
    for i, it in ipairs(items) do if it[1] == value and i > ROWS then menu.top = i - 5 end end
    menu.catch:SetScale(tonumber(ns.global.scale) or 1)
    menu:SetWidth(max(170, owner:GetWidth()))
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    menu:SetClampedToScreen(true)
    menu.catch:Show()
    MenuUpdate()
end

--------------------------------------------------------------------------------
--  Pages. Widgets flow in two columns of striped rows under section titles,
--  label left, control right. A widget whose condition is not met leaves the
--  page; a folded section shows its title only.
--------------------------------------------------------------------------------
local COLW = 345
local INNER = COLW - 28
local PAD, ROW = 20, 38
local CTRL = 150          -- width of a control
local folded = {}
local Page = {}
Page.__index = Page

local function NewPage(parent)
    local s = Scroll(parent)
    s:SetPoint("TOPLEFT", 0, -4)
    s:SetPoint("BOTTOMRIGHT", -16, 8)
    return setmetatable({ widgets = {}, items = {}, strips = {}, root = s, frame = s.child }, Page)
end
local function Put(p, item) p.items[#p.items + 1] = item; return item end
function Page:Cell(f, h) return Put(self, { kind = "cell", f = f, h = h or ROW }) end
function Page:Full(f, h) return Put(self, { kind = "full", f = f, h = h }) end
function Page:Line() Put(self, { kind = "break" }) end
function Page:Changed() if self.onChange then self.onChange() else Refresh() end end
function Page:Add(w, sync, when)
    w.Sync = sync
    if when then self.items[#self.items].when = when end
    self.widgets[#self.widgets + 1] = w
    return w
end
function Page:Layout()
    -- which sections have anything to show
    local head
    for _, it in ipairs(self.items) do
        if it.kind == "head" then head = it; it.any = false
        else
            it.on = not it.when or (it.when() and true or false)
            if it.on and it.kind ~= "break" and head then head.any = true end
        end
    end
    local y, col, rowH, open, strips, odd = -6, 0, 0, true, 0, true
    local function EndRow()
        if col == 0 then return end
        strips = strips + 1
        local s = self.strips[strips]
        if not s then
            s = { bg = Fill(self.frame, 1, 1, 1, 0.03), mid = Fill(self.frame, 1, 1, 1, 0.05, "BORDER") }
            s.bg:SetWidth(COLW * 2)
            s.mid:SetWidth(1)
            self.strips[strips] = s
        end
        s.bg:SetTexture(1, 1, 1, odd and 0.045 or 0.02)
        odd = not odd
        s.bg:SetHeight(rowH)
        s.bg:ClearAllPoints()
        s.bg:SetPoint("TOPLEFT", self.frame, "TOPLEFT", PAD, y)
        s.mid:SetHeight(rowH)
        s.mid:ClearAllPoints()
        s.mid:SetPoint("TOPLEFT", self.frame, "TOPLEFT", PAD + COLW, y)
        s.bg:Show(); s.mid:Show()
        y, col, rowH = y - rowH, 0, 0
    end
    for _, it in ipairs(self.items) do
        if it.kind == "head" then
            EndRow()
            odd = true
            open = not (it.fold and folded[it.fold])
            if it.any or it.always then
                y = y - 10
                it.f:ClearAllPoints()
                it.f:SetPoint("TOPLEFT", self.frame, "TOPLEFT", PAD, y)
                it.f:Show()
                if it.arrow then SetGlyph(it.arrow, open and "down" or "right") end
                y = y - 28
            else
                it.f:Hide()
            end
        elseif it.kind == "break" then
            EndRow()
        elseif not (open and it.on) then
            it.f:Hide()
        else
            local h = type(it.h) == "function" and it.h() or it.h
            it.f:ClearAllPoints()
            if it.kind == "full" then
                EndRow()
                it.f:SetPoint("TOPLEFT", self.frame, "TOPLEFT", PAD, y)
                y = y - h
            else
                if col == 2 then EndRow() end
                it.f:SetPoint("TOPLEFT", self.frame, "TOPLEFT", PAD + 14 + col * COLW, y - (it.dy or 0))
                rowH, col = max(rowH, h), col + 1
            end
            it.f:Show()
        end
    end
    EndRow()
    for i = strips + 1, #self.strips do self.strips[i].bg:Hide(); self.strips[i].mid:Hide() end
    self.root:Fit(-y + 14)
end
-- One widget that fails must not take the page with it.
function Page:Sync()
    for _, w in ipairs(self.widgets) do
        local ok, err = pcall(w.Sync)
        if not ok then ns.Fail("the page " .. self.key, err) end
    end
    self:Layout()
end
-- fold: a key makes the section foldable; it starts folded.
function Page:Header(text, fold)
    local f = CreateFrame("Button", nil, self.frame)
    f:SetWidth(COLW * 2)
    f:SetHeight(24)
    local mark = Fill(f, 1, 1, 1, 1, "ARTWORK")
    Tinted(function(r, g, b) mark:SetTexture(r, g, b, 1) end)
    mark:SetWidth(2)
    mark:SetHeight(11)
    mark:SetPoint("LEFT", 1, 0)
    local fs = Text(f, strupper(text), "Section")
    fs:SetPoint("LEFT", 10, 0)
    fs:SetWidth(COLW * 2 - 40)
    fs:SetJustifyH("LEFT")
    f.text = fs
    local it = Put(self, { kind = "head", f = f })
    if fold then
        it.fold, it.arrow = fold, Glyph(f, "right", 12)
        it.arrow:SetPoint("RIGHT", -14, 0)
        Tinted(function(r, g, b) it.arrow:SetVertexColor(r, g, b) end)
        if folded[fold] == nil then folded[fold] = true end
        Hover(f)
        f:SetScript("OnClick", function() folded[fold] = not folded[fold]; self:Layout() end)
    else
        f:EnableMouse(false)
    end
    return fs
end
function Page:Note(text, h)
    local f = CreateFrame("Frame", nil, self.frame)
    f:SetWidth(COLW * 2)
    f:SetHeight(h or 24)
    local fs = Text(f, text, "GameFontDisableSmall")
    fs:SetPoint("TOPLEFT", 0, -5)
    fs:SetWidth(COLW * 2)
    self:Full(f, h or 26)
    return fs
end
-- The frame of a widget with its label; the label takes what the control
-- leaves, in two lines if it must.
local function Row(p, text, tip, ctrl, kind)
    local f = CreateFrame(kind or "Frame", nil, p.frame)
    f:SetWidth(INNER)
    f:SetHeight(ROW)
    local fs = Text(f, text)
    fs:SetPoint("LEFT", 0, 0)
    fs:SetWidth(INNER - ctrl - 8)
    f.label = fs
    if tip then f:EnableMouse(true); Tip(f, text, tip) end
    return f
end
function Page:Check(text, get, set, tip, when)
    local f = Row(self, text, tip, 34, "Button")
    f.pill = Pill(f)
    f.pill:SetPoint("RIGHT")
    f:SetScript("OnClick", function() set(not get() and true or false); self:Changed() end)
    self:Cell(f)
    return self:Add(f, function() f.pill:Set(get() and true or false) end, when)
end
function Page:Slider(text, lo, hi, step, get, set, tip, when)
    local f = Row(self, text, tip, CTRL)
    local e = Edit(f, 44)
    e:SetHeight(20)
    e:SetTextInsets(2, 2, 0, 0)
    e:SetJustifyH("CENTER")
    e:SetPoint("RIGHT")
    local w = CTRL - 54
    local s = CreateFrame("Slider", nil, f)
    s:SetOrientation("HORIZONTAL")
    s:SetWidth(w)
    s:SetHeight(18)
    s:SetPoint("RIGHT", e, "LEFT", -10, 0)
    local line = Fill(s, 1, 1, 1, 0.16)
    line:SetHeight(3)
    line:SetPoint("LEFT")
    line:SetPoint("RIGHT")
    local done = Fill(s, 1, 1, 1, 0.85, "BORDER")
    Tinted(function(r, g, b) done:SetTexture(r, g, b, 0.85) end)
    done:SetHeight(3)
    done:SetPoint("LEFT")
    s:SetThumbTexture(FLAT) -- one that is always there; without it there is no thumb
    local thumb = s:GetThumbTexture()
    SetArt(thumb, "dot")
    thumb:SetWidth(13)
    thumb:SetHeight(13)
    s:SetMinMaxValues(lo, hi)
    s:SetValueStep(step)
    local function Show(v)
        e:SetText(step < 1 and format("%.2f", v) or tostring(floor(v + 0.5)))
        done:SetWidth(max(0.1, w * max(0, min(1, (v - lo) / (hi - lo)))))
    end
    local syncing
    local function Set(v)
        v = floor(max(lo, min(hi, v)) / step + 0.5) * step
        if math.abs(v - get()) > 1e-6 then set(v) end
        return v
    end
    s:SetScript("OnValueChanged", function(_, v)
        if syncing then return end
        Show(Set(v))
    end)
    -- See-through while dragging: the bars are often behind the window.
    s:SetScript("OnMouseDown", function() if not self.onChange then win:SetAlpha(0.3) end end)
    s:SetScript("OnMouseUp", function() if win then win:SetAlpha(1) end end)
    e:SetScript("OnEnterPressed", function(self)
        local v = tonumber((self:GetText():gsub(",", ".")))
        if v then Set(v) end
        self:ClearFocus()
        f.Sync()
    end)
    e:SetScript("OnEditFocusLost", function() e.Blur(); f.Sync() end)
    -- Ctrl + wheel: one step.
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(_, d)
        if IsControlKeyDown() then Set(get() + d * step); f.Sync()
        else self.root:GetScript("OnMouseWheel")(self.root, d) end
    end)
    f.slider = s
    self:Cell(f)
    return self:Add(f, function()
        syncing = true
        s:SetValue(get())
        Show(get())
        syncing = nil
    end, when)
end
-- choices: list of { value, label } or a function returning one.
function Page:Drop(text, choices, get, set, media, when)
    local f = Row(self, text, nil, CTRL)
    local function List() return type(choices) == "function" and choices() or choices end
    local b
    b = Button(f, "", CTRL, function()
        OpenMenu(b, List(), get(), function(v)
            set(v)
            if media == "sound" and v then ns.PlayAlert(v) end
            self:Changed()
        end, media)
    end)
    b:SetPoint("RIGHT")
    b.text:ClearAllPoints()
    b.text:SetPoint("LEFT", 9, 0)
    b.text:SetWidth(CTRL - 32)
    b.text:SetHeight(14)
    if media == "statusbar" then
        b.sample = b:CreateTexture(nil, "BORDER")
        b.sample:SetPoint("TOPLEFT", 1, -1)
        b.sample:SetPoint("BOTTOMRIGHT", -1, 1)
        Tinted(function(x, y, z) b.sample:SetVertexColor(x * 0.5, y * 0.5, z * 0.5) end)
    end
    local arrow = Glyph(b, "down", 11)
    arrow:SetVertexColor(0.7, 0.7, 0.73)
    arrow:SetPoint("RIGHT", -8, 0)
    f.button = b
    self:Cell(f)
    return self:Add(f, function()
        local v = get()
        local label = v ~= nil and tostring(v) or ""
        for _, c in ipairs(List()) do if c[1] == v then label = c[2] end end
        b:SetLabel(label)
        if b.sample then b.sample:SetTexture((ns.Media("statusbar", v))) end
    end, when)
end
-- A swatch for a colour of one's own, and a button for the class colour.
function Page:Color(text, get, set, when)
    local f = Row(self, text, nil, 96)
    local b = CreateFrame("Button", nil, f)
    b:SetWidth(30)
    b:SetHeight(18)
    b:SetPoint("RIGHT")
    Box(b, 1, 1, 1, 1, 1, 1, 1, 0.45)
    b:SetScript("OnClick", function()
        local old = ns.Copy(get())
        local r, g, bl = ns.Color(old)
        local pick = ColorPickerFrame
        pick:Hide()
        pick.hasOpacity = false
        pick.func = nil
        pick:SetColorRGB(r, g, bl)
        local function Take(c) if c.class == nil then c.class = false end set(c); f.Sync() end
        pick.func = function()
            local x, y, z = pick:GetColorRGB()
            Take({ x, y, z })
        end
        pick.cancelFunc = function() Take(old) end
        pick:SetFrameStrata("FULLSCREEN_DIALOG")
        pick:Show()
    end)
    local cls = Button(f, "Class", 48, function()
        local c = ns.Copy(get())
        c.class = not c.class
        set(c)
        f.Sync()
    end)
    cls:SetHeight(18)
    cls:SetPoint("RIGHT", b, "LEFT", -8, 0)
    Tip(cls, "Class colour", "Follows the class of each character. Click again for your own colour.")
    f.class = cls
    self:Cell(f)
    return self:Add(f, function()
        local c = get()
        local r, g, bl = ns.Color(c)
        b:SetBackdropColor(r, g, bl, 1)
        cls:SetOn(c.class)
    end, when)
end
function Page:Button(text, w, onClick, confirm)
    local f = CreateFrame("Frame", nil, self.frame)
    f:SetWidth(INNER)
    f:SetHeight(ROW)
    local b = (confirm and ConfirmButton or Button)(f, text, w, onClick)
    b:SetPoint("LEFT")
    self:Cell(f)
    return b
end
function Page:Edit(text, get, set, tip, when)
    local f = Row(self, text, tip, CTRL)
    local e = Edit(f, CTRL)
    e:SetPoint("RIGHT")
    local function Save()
        local v = strtrim(e:GetText() or "")
        if v ~= get() then set(v) end
    end
    e:SetScript("OnEnterPressed", function(self) Save(); self:ClearFocus() end)
    e:SetScript("OnEditFocusLost", function() e.Blur(); Save() end)
    if tip then Tip(e, text, tip) end
    self:Cell(f)
    return self:Add(f, function() if not e:HasFocus() then e:SetText(get()) end end, when)
end

--------------------------------------------------------------------------------
--  Bar: spells
--------------------------------------------------------------------------------
local COLS, CELL = 18, 38
local spells = { used = {}, pool = {} }
local dragIcon, marker, navRows = nil, nil, {}

local function CellTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    ns.EntryTooltip(self.entry)
    local r, g, b = ACCENT[1], ACCENT[2], ACCENT[3]
    if self.used then
        if self.unknown then GameTooltip:AddLine("This character does not have it: hidden on the bar.", 1, 0.4, 0.4, true) end
        GameTooltip:AddLine("Click: glow, sound and more", r, g, b)
        GameTooltip:AddLine("Drag: move, also onto another bar on the left", r, g, b)
        GameTooltip:AddLine("Right-click or x: remove", r, g, b)
    else
        GameTooltip:AddLine("Click or drag to add", r, g, b)
        if not IsCD() and Bar().auto then GameTooltip:AddLine("Shift-click: never show it automatically", r, g, b) end
    end
    GameTooltip:Show()
end

-- Where a drop would land: "pos", index / "bar", id / "remove"
local function DropTarget(source)
    for _, row in ipairs(navRows) do
        if row.bar and row:IsShown() and MouseIsOver(row) then return "bar", row.bar, row end
    end
    local x = GetCursorPosition()
    for _, o in ipairs(spells.used) do
        if o:IsShown() and MouseIsOver(o) then
            local after = x / o:GetEffectiveScale() > o:GetLeft() + o:GetWidth() / 2
            return "pos", o.pos + (after and 1 or 0), o, after
        end
    end
    if MouseIsOver(spells.drop) then return "pos", nil end
    if source and source.used and spells.below:IsShown() and MouseIsOver(spells.below) then return "remove" end
end
local function Remove(entry)
    if selected == entry then selected = nil end
    ns.RemoveEntry(cur, entry)
end
local function MakeCell(parent, used)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(34)
    b:SetHeight(34)
    b.used = used
    -- Above the drop area: at the same level that one takes the clicks.
    b:SetFrameLevel(parent:GetFrameLevel() + 5)
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetPoint("TOPLEFT", -2, 2)
    b.sel:SetPoint("BOTTOMRIGHT", 2, -2)
    Tinted(function(x, y, z) b.sel:SetTexture(x, y, z, 1) end)
    b.sel:Hide()
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local rim = b:CreateTexture(nil, "BORDER")
    rim:SetPoint("TOPLEFT", -1, 1)
    rim:SetPoint("BOTTOMRIGHT", 1, -1)
    rim:SetTexture(0, 0, 0, 1)
    b.dot = b:CreateTexture(nil, "OVERLAY")
    b.dot:SetWidth(7)
    b.dot:SetHeight(7)
    b.dot:SetPoint("BOTTOMRIGHT", -1, 1)
    b.dot:SetTexture(1, 0.82, 0.2, 1)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnEnter", CellTip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if used then
        -- A small x while the mouse is on the icon.
        local x = CreateFrame("Button", nil, b)
        x:SetWidth(14)
        x:SetHeight(14)
        x:SetPoint("TOPRIGHT", 0, 0)
        x:SetFrameLevel(b:GetFrameLevel() + 3)
        Surface(x, 0.7, 0.1, 0.1, 1)
        local t = Text(x, "x")
        t:SetPoint("CENTER", 0, 1)
        x:Hide()
        local function Leave()
            GameTooltip:Hide()
            if not MouseIsOver(b) then x:Hide() end
        end
        b:SetScript("OnEnter", function(self) x:Show(); CellTip(self) end)
        b:SetScript("OnLeave", Leave)
        Tip(x, "Remove from the bar")
        x:SetScript("OnLeave", Leave)
        x:SetScript("OnClick", function() Remove(b.entry) end)
        b:SetScript("OnHide", function() x:Hide() end)
        b.x = x
    end
    b:SetScript("OnReceiveDrag", function(self) ns.DropCursor(cur, self.used and self.pos or nil) end)
    b:SetScript("OnClick", function(self, btn)
        Unfocus()
        if ns.DropCursor(cur, self.used and self.pos or nil) then return end
        if not used then
            if IsShiftKeyDown() and not IsCD() then
                local o = ns.IconOpts(cur, self.entry)
                ns.SetIconOpt(cur, self.entry, "never", not (o and o.never) and true or nil)
                RefreshSpells()
            else
                ns.AddEntry(cur, self.entry)
            end
        elseif btn == "RightButton" then
            Remove(self.entry)
        else
            selected = selected ~= self.entry and self.entry or nil
            Refresh()
        end
    end)
    b:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        dragIcon.source = self
        dragIcon.tex:SetTexture(self.tex:GetTexture())
        dragIcon:Show()
    end)
    b:SetScript("OnDragStop", function(self)
        if dragIcon.source ~= self then return end
        dragIcon.source = nil
        dragIcon:Hide()
        marker:Hide()
        local kind, at = DropTarget(self)
        if kind == "pos" then ns.AddEntry(cur, self.entry, at)
        elseif kind == "remove" then ns.RemoveEntry(cur, self.entry)
        elseif kind == "bar" and at ~= cur then
            if ns.IsRes(ns.db.bars[at]) or (ns.db.bars[at].kind == "cooldown") ~= IsCD() then
                ns.Print("Cooldowns and buffs need different kinds of bars.")
                return
            end
            if self.used then ns.RemoveEntry(cur, self.entry) end
            ns.AddEntry(at, self.entry)
        end
    end)
    return b
end

-- Everything the bar could take and does not hold, filtered by the search.
local function Pool()
    local out, has = {}, {}
    local find = strlower(strtrim(spells.search:GetText() or ""))
    for _, e in ipairs((ns.GetList(cur))) do has[e] = true end
    local function Add(e)
        if has[e] or ns.Useless(e) then return end
        has[e] = true
        if find == "" or strlower((ns.EntryInfo(e))):find(find, 1, true) then out[#out + 1] = e end
    end
    local function Seen(t)
        local l = {}
        for n in pairs(t) do l[#l + 1] = n end
        table.sort(l)
        for _, n in ipairs(l) do Add(n) end
    end
    if IsCD() then
        for _, n in ipairs(ns.knownOrder) do if not ns.known[n].general then Add(n) end end
        Add("slot:13")
        Add("slot:14")
        for _, n in ipairs(ns.knownOrder) do Add(n) end
    elseif Bar().kind == "guardian" then
        Seen(ns.char.summons)
    else
        local key = Bar().kind == "buff" and "buff" or "debuff"
        local d = ns.SpecData()
        for _, n in ipairs(d and d[key] or {}) do Add(n) end
        Seen(key == "buff" and ns.char.seen or ns.char.seenDebuffs)
        if key == "buff" and Bar().unit == "player" then
            local l = {}
            for n in pairs(ns.char.seenPet) do l[#l + 1] = "pet:" .. n end
            table.sort(l)
            for _, n in ipairs(l) do Add(n) end
        end
        if key == "buff" then for _, n in ipairs(ns.ClassBuffs[ns.class] or {}) do Add(n) end end
        for _, o in pairs(ns.Specs[ns.class] or {}) do for _, n in ipairs(o[key]) do Add(n) end end
        for _, n in ipairs(ns.knownOrder) do if not ns.known[n].general then Add(n) end end
    end
    return out
end

local function FillCells(cells, parent, list, used, x0, y0)
    local cd = IsCD()
    for i, e in ipairs(list) do
        local b = cells[i]
        if not b then b = MakeCell(parent, used); cells[i] = b end
        b.entry, b.pos = e, i
        local _, icon = ns.EntryInfo(e)
        local o = ns.IconOpts(cur, e)
        b.tex:SetTexture(icon)
        b.unknown = used and cd and not ns.EntryUsable(e)
        b.tex:SetDesaturated(b.unknown and true or false)
        if not used and o and o.never then b.tex:SetVertexColor(1, 0.3, 0.3) else b.tex:SetVertexColor(1, 1, 1) end
        b:SetAlpha(b.unknown and 0.45 or 1)
        if used and e == selected then b.sel:Show() else b.sel:Hide() end
        if used and o then b.dot:Show() else b.dot:Hide() end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", x0 + ((i - 1) % COLS) * CELL, y0 - floor((i - 1) / COLS) * CELL)
        b:Show()
    end
    for i = #list + 1, #cells do cells[i]:Hide() end
    return max(1, floor((#list + COLS - 1) / COLS))
end

local function AddTyped(box)
    local s = strtrim(box:GetText() or "")
    if s == "" then return end
    local item = s:match("item:(%d+)")
    local spell = s:match("spell:(%d+)") or s:match("^(%d+)$")
    if item then
        if not IsCD() then ns.Print("Items go on a cooldown bar.") return end
        s = "item:" .. item
    elseif spell then
        local name = ns.SpellInfo(tonumber(spell))
        if not name then ns.Print("No spell with ID", spell) return end
        if not ns.known[name] then
            (Bar().kind == "debuff" and ns.char.seenDebuffs or Bar().kind == "guardian" and ns.char.summons or ns.char.seen)[name] = tonumber(spell)
        end
        s = name
    else
        -- Any upper or lower case, when the name is one we know.
        for _, n in ipairs(ns.knownOrder) do if strlower(n) == strlower(s) then s = n end end
    end
    if IsCD() and not item and not ns.known[s] then
        ns.Print(s .. ": not in your spellbook, it will show once you learn it.")
    end
    box:SetText("")
    box:ClearFocus()
    ns.AddEntry(cur, s)
end

-- Settings of the selected spell, one page for cooldowns, one for auras.
local iconPages = {}
local function IconPage(cd)
    local key = cd and "cd" or "aura"
    if iconPages[key] then return iconPages[key] end
    local p = NewPage(spells.below)
    iconPages[key] = p
    local function Get(k, default)
        return function()
            local o = selected and ns.IconOpts(cur, selected)
            local v = o and o[k]
            if v == nil then return default end
            return v
        end
    end
    local function Set(k, default)
        return function(v)
            if v == default then v = nil end
            ns.SetIconOpt(cur, selected, k, v)
            RefreshSpells()
        end
    end
    p.title = p:Header("")
    if cd then
        p:Drop("Show it", { { "bar", "as the bar says" }, { "always", "always" }, { "ready", "only while ready" }, { "cd", "only on cooldown" } },
            Get("show", "bar"), Set("show", "bar"))
    else
        p:Drop("While the aura is missing", { { "bar", "as the bar says" }, { "show", "show it dimmed" }, { "hide", "hide it" },
            { "only", "show it only then" } }, Get("missing", "bar"), Set("missing", "bar"))
    end
    p:Slider("Size", 0.5, 2, 0.05, Get("scale", 1), Set("scale", 1))
    p:Header("Glow")
    local when = cd and { { "none", "procs only" }, { "never", "never" }, { "ready", "while ready" }, { "active", "while its buff runs" },
            { "low", "when its buff runs out" }, { "stacks", "at a number of stacks / charges" } }
        or { { "none", "never" }, { "active", "while it is up" }, { "low", "when it runs out" }, { "missing", "while it is missing" },
            { "stacks", "at a number of stacks" } }
    p:Drop("When", when, Get("glow", "none"), Set("glow", "none"))
    p:Slider("Stacks, or seconds left", 1, 30, 1, function() return Get("glowN", Get("glow")() == "stacks" and 3 or 5)() end, Set("glowN"), nil,
        function() local g = Get("glow")() return g == "low" or g == "stacks" end)
    p:Color("Glow colour", function() return Get("glowColor")() or ns.db.glowColor end, Set("glowColor"),
        function() return Get("glow")() ~= "never" end)
    p:Line()
    p:Header("Alert")
    p:Drop("Sound", function()
        local l = { { "none", "none" } }
        for _, n in ipairs(ns.MediaList("sound")) do l[#l + 1] = { n, n } end
        return l
    end, Get("sound", "none"), Set("sound", "none"), "sound")
    if cd then
        p:Drop("Icon flash in the middle when ready", { { "bar", "as set under Alerts" }, { true, "yes" }, { false, "no" } },
            Get("pulse", "bar"), Set("pulse", "bar"))
    else
        p:Drop("Play it", { { "gain", "when the aura starts" }, { "lost", "when the aura ends" } }, Get("soundOn", "gain"), Set("soundOn", "gain"),
            nil, function() return Get("sound")() ~= nil end)
        p:Check("Icon flash in the middle when it starts", Get("pulse", false), Set("pulse", false))
    end
    if cd then
        p:Header("Buff on this icon")
        p:Check("Never show a running buff here", Get("noActive", false), Set("noActive", false))
        p:Edit("Buff or debuff with another name", Get("aura", ""), function(v)
            if v:match("^%d+$") then v = ns.SpellInfo(tonumber(v)) or v end
            if selected then Set("aura", "")(v) end
        end, "Name or spell ID of the effect this ability causes. Its duration is shown on the icon while it runs. Empty: the effect named like the ability.")
    end
    p:Header("On a timer bar")
    p:Color("Bar colour", function() return Get("barColor")() or Bar().barColor end, Set("barColor"), function() return Bar().style == "bar" end)
    p:Edit("Name to show", Get("label", ""), function(v) if selected then Set("label", "")(v) end end, nil, function() return Bar().style == "bar" end)
    p:Header("This spell")
    p:Button("Clear its settings", 140, function()
        local o = ns.IconOpts(cur, selected)
        if o then wipe(o); ns.SetIconOpt(cur, selected, "show", nil) end
        Refresh()
    end)
    p:Button("Remove from the bar", 150, function() Remove(selected) end)
    return p
end

RefreshSpells = function()
    if not win or not win:IsShown() or view ~= "bar" or sub ~= "Spells" then return end
    local list, own = ns.GetList(cur)
    if selected and not ns.IndexOf(list, selected) then selected = nil end
    spells.spec:SetText((ns.spec or "Spec unknown") .. (ns.IsCustom(cur) and "" or own and "  |cffffd200edited|r" or "  |cff888888default|r"))
    local rows = FillCells(spells.used, spells.root, list, true, 25, -43)
    if #list == 0 then spells.empty:Show() else spells.empty:Hide() end
    spells.drop:SetHeight(rows * CELL + 6)
    local y = -54 - rows * CELL
    spells.below:ClearAllPoints()
    spells.below:SetPoint("TOPLEFT", 0, y)
    spells.below:SetPoint("BOTTOMRIGHT")
    for _, p in pairs(iconPages) do p.root:Hide() end
    if selected then
        spells.poolBox:Hide()
        local p = IconPage(IsCD())
        p.title:SetText(strupper((ns.EntryInfo(selected))))
        p.root:Show()
        spells.back:Show()
        p:Sync()
    else
        spells.back:Hide()
        spells.poolBox:Show()
        local r = FillCells(spells.pool, spells.child, Pool(), false, 5, -2)
        spells.scroll:Fit(r * CELL + 4)
    end
end

local function BuildSpells(root)
    spells.root = root
    spells.spec = Text(root, "", "GameFontNormal")
    spells.spec:SetPoint("TOPLEFT", 20, -12)
    local b
    b = Button(root, "Change spec", 100, function()
        local l = { { "", "detect automatically" } }
        for n in pairs(ns.Specs[ns.class] or {}) do l[#l + 1] = { n, n } end
        table.sort(l, function(x, y) return x[1] < y[1] end)
        OpenMenu(b, l, ns.char.specOverride[ns.specKey or 0] or "", function(v)
            ns.SetSpec(v)
        end)
    end)
    b:SetPoint("TOPRIGHT", -143, -6)
    Tip(b, "Change spec", "Whose default spells to use, if the wrong spec was detected.")
    b = ConfirmButton(root, "Default spells", 110, function() selected = nil; ns.ResetList(cur) end)
    b:SetPoint("TOPRIGHT", -25, -6)
    spells.drop = CreateFrame("Button", nil, root)
    spells.drop:SetPoint("TOPLEFT", 20, -38)
    spells.drop:SetWidth(COLS * CELL + 6)
    spells.drop:SetFrameLevel(root:GetFrameLevel() + 1)
    Box(spells.drop, 0.02, 0.022, 0.028, 0.7, 1, 1, 1, 0.1)
    spells.drop:SetScript("OnReceiveDrag", function() ns.DropCursor(cur) end)
    spells.drop:SetScript("OnClick", function() ns.DropCursor(cur) end)
    spells.empty = Text(root, "Empty. Click a spell below, or drop one from your spellbook or bags here.", "GameFontDisableSmall")
    spells.empty:SetPoint("TOPLEFT", 32, -54)
    spells.below = CreateFrame("Frame", nil, root)
    local pool = CreateFrame("Frame", nil, spells.below)
    pool:SetAllPoints()
    spells.poolBox = pool
    local l = Text(pool, "Available", "GameFontNormal")
    l:SetPoint("TOPLEFT", 20, -8)
    spells.search = Edit(pool, 150)
    spells.search:SetPoint("TOPRIGHT", -25, -2)
    spells.search:SetScript("OnTextChanged", function() RefreshSpells() end)
    l = Text(pool, "Search")
    l:SetPoint("RIGHT", spells.search, "LEFT", -6, 0)
    spells.scroll = Scroll(pool)
    spells.scroll:SetPoint("TOPLEFT", 20, -34)
    spells.scroll:SetPoint("BOTTOMRIGHT", -16, 44)
    spells.child = spells.scroll.child
    l = Text(pool, "Add by name, spell ID or link")
    l:SetPoint("BOTTOMLEFT", 20, 17)
    local box = Edit(pool, 230)
    box:SetPoint("BOTTOMLEFT", 190, 11)
    box:SetScript("OnEnterPressed", AddTyped)
    b = Button(pool, "Add", 60, function() AddTyped(box) end)
    b:SetPoint("LEFT", box, "RIGHT", 6, 0)
    spells.box = box
    spells.back = Button(root, "Back to all spells", 130, function() selected = nil; Refresh() end)
    spells.back:SetParent(spells.below)
    spells.back:SetPoint("TOPRIGHT", spells.below, "TOPRIGHT", -25, -12)
    spells.back:SetFrameLevel(spells.below:GetFrameLevel() + 10)

    dragIcon = CreateFrame("Frame", nil, UIParent)
    dragIcon:SetFrameStrata("TOOLTIP")
    dragIcon:SetWidth(34)
    dragIcon:SetHeight(34)
    dragIcon.tex = dragIcon:CreateTexture(nil, "OVERLAY")
    dragIcon.tex:SetAllPoints()
    dragIcon:Hide()
    marker = CreateFrame("Frame", nil, root)
    marker:SetFrameLevel(root:GetFrameLevel() + 20)
    marker:SetWidth(3)
    marker:SetHeight(38)
    local mt = marker:CreateTexture(nil, "OVERLAY")
    mt:SetAllPoints()
    mt:SetTexture(1, 0.82, 0.2, 1)
    marker:Hide()
    dragIcon:SetScript("OnUpdate", function(self)
        local x, y = GetCursorPosition()
        local s = UIParent:GetEffectiveScale()
        self:ClearAllPoints()
        self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, y / s)
        local kind, at, o, after = DropTarget(self.source)
        for _, row in ipairs(navRows) do row:SetHot(kind == "bar" and row == o and at ~= cur) end
        if kind == "pos" and o then
            marker:ClearAllPoints()
            marker:SetPoint("CENTER", o, after and "RIGHT" or "LEFT", after and 2 or -2, 0)
            marker:Show()
        else
            marker:Hide()
        end
    end)
    dragIcon:SetScript("OnHide", function() for _, row in ipairs(navRows) do row:SetHot(false) end end)
end

--------------------------------------------------------------------------------
--  Bar: layout, look, visibility
--------------------------------------------------------------------------------
local function BGet(k) return function() return Bar()[k] end end
local function BSet(k) return function(v) Bar()[k] = v; Style() end end
local function IsBarStyle() return Bar().style == "bar" end
local function IsIconStyle() return Bar().style ~= "bar" end

-- Pick a frame on screen: hover it, press Shift; Alt stops.
local picker
local function PickFrame(done)
    if not picker then
        picker = CreateFrame("Frame", nil, UIParent)
        picker:SetFrameStrata("TOOLTIP")
        picker:SetWidth(320)
        picker:SetHeight(48)
        picker:SetPoint("TOP", 0, -100)
        Box(picker, 0.085, 0.09, 0.105, 0.97, ACCENT[1], ACCENT[2], ACCENT[3])
        picker.text = Text(picker)
        picker.text:SetPoint("CENTER")
        picker.text:SetJustifyH("CENTER")
        picker:SetScript("OnUpdate", function(self)
            local f = GetMouseFocus()
            while f and f ~= UIParent and f ~= WorldFrame and not f:GetName() do f = f:GetParent() end
            local name = f and f ~= UIParent and f ~= WorldFrame and f:GetName()
            if name and name:find("^CoACDM") then name = nil end
            self.text:SetText("Hover a frame and press Shift. Alt: cancel.\n" .. (name and "|cffffd200" .. name .. "|r" or "-"))
            if IsAltKeyDown() then self:Hide(); self.done(nil)
            elseif IsShiftKeyDown() and name then self:Hide(); self.done(name) end
        end)
    end
    picker.done = done
    win:Hide()
    picker:Show()
end

local function SetAnchor(v)
    if v == "pick" then
        PickFrame(function(name)
            win:Show()
            if name then SetAnchor("frame:" .. name) end
            Refresh()
        end)
        return
    end
    if v == "" then
        ns.KeepPosition(cur, function(c) c.anchor = "" end)
    else
        local b = Bar()
        b.anchor = v
        if ns.AnchorFrame(cur) == nil and not v:find("^frame:") then
            b.anchor = ""
            ns.Print("Those bars would hang on each other.")
        end
    end
    Style()
end
-- In a block the distances and widths come from the block.
local function Loose() return not ns.db.glue end
local FREE = "Not used while \"One solid block\" is on under Appearance. The free space between the frames, whatever the border. Never less than the smallest gap under Appearance."
local function BuildLayout(p, _, res)
    local function Keep(k) return function(v) ns.KeepPosition(cur, function(c) c[k] = v end); Style() end end
    p:Header("Size")
    if res then
        p:Slider("Height", 3, 60, 1, BGet("size"), BSet("size"))
        p:Slider("Width", 60, 600, 1, BGet("barWidth"), BSet("barWidth"), "Used when the bar does not follow the width of another one.")
        p:Check("As wide as the bar it is attached to", BGet("fit"), BSet("fit"), nil, Loose)
        if res == "resource" then p:Slider("Gap between cells", 1, 20, 1, BGet("spacing"), BSet("spacing"), FREE, Loose) end
    else
    p:Slider("Icon size", 12, 100, 1, BGet("size"), BSet("size"), nil, IsIconStyle)
    p:Slider("Height of icons", 0.5, 1.5, 0.05, BGet("aspect"), BSet("aspect"), "1 is square, less is flat, more is tall.", IsIconStyle)
    p:Slider("Bar height", 8, 60, 1, BGet("size"), BSet("size"), nil, IsBarStyle)
    p:Slider("Bar width", 60, 600, 1, BGet("barWidth"), BSet("barWidth"), nil, IsBarStyle)
    p:Check("As wide as the bar it is attached to", BGet("wide"), BSet("wide"), "For timer bars above or below a bar.", function()
        return Loose() and IsBarStyle() and Bar().anchor ~= "" and (Bar().side == "TOP" or Bar().side == "BOTTOM")
    end)
    p:Header("Arrangement")
    p:Slider("Per row", 1, 24, 1, BGet("perRow"), BSet("perRow"))
    p:Drop("New rows grow", { { "DOWN", "down" }, { "UP", "up" }, { "RIGHT", "right (columns)" }, { "LEFT", "left (columns)" } },
        BGet("grow"), Keep("grow"))
    p:Slider("Spacing in a row", 1, 40, 1, BGet("spacing"), BSet("spacing"), FREE, Loose)
    p:Slider("Spacing between rows", 1, 40, 1, BGet("rowSpacing"), BSet("rowSpacing"), FREE, Loose)
    p:Drop("Align", { { "CENTER", "centred" }, { "START", "left / top" }, { "END", "right / bottom" } }, BGet("align"), Keep("align"))
    p:Check("Close gaps of hidden icons", BGet("compact"), BSet("compact"), "Off: every icon keeps its place, hidden ones leave a hole.")
    end
    p:Header("Position")
    p:Drop("Attach to", function()
        local l = { { "", "the screen" } }
        for _, id in ipairs(ns.db.order) do if id ~= cur then l[#l + 1] = { id, "bar: " .. ns.db.bars[id].name } end end
        local a = Bar().anchor
        if a:find("^frame:") then l[#l + 1] = { a, a:sub(7) } end
        l[#l + 1] = { "pick", "pick a frame on screen..." }
        return l
    end, BGet("anchor"), SetAnchor)
    local function Attached() return Bar().anchor ~= "" end
    p:Drop("On its side", { { "BOTTOM", "below" }, { "TOP", "above" }, { "LEFT", "left" }, { "RIGHT", "right" } }, BGet("side"), function(v)
        local b = Bar()
        b.side = v
        b.ax = v == "LEFT" and -4 or v == "RIGHT" and 4 or 0
        b.ay = v == "BOTTOM" and -4 or v == "TOP" and 4 or 0
        Style()
    end, nil, Attached)
    p:Line()
    local function XY(k) return function() return Bar()[Attached() and "a" .. k or k] end,
        function(v) Bar()[Attached() and "a" .. k or k] = v; Style() end end
    local g, s = XY("x")
    local tip = "Attached: the distance to the other bar, between the frames. Bars keep the smallest gap set under Appearance."
    p:Slider("Horizontal", -1000, 1000, 1, g, s, tip)
    g, s = XY("y")
    p:Slider("Vertical", -700, 700, 1, g, s, tip)
end

local CORNERS = { { "CENTER", "centre" }, { "TOP", "top" }, { "BOTTOM", "bottom" }, { "TOPLEFT", "top left" }, { "TOPRIGHT", "top right" },
    { "BOTTOMLEFT", "bottom left" }, { "BOTTOMRIGHT", "bottom right" }, { "ABOVE", "above the icon" }, { "BELOW", "below the icon" } }
local FINISHES = { { "none", "none" }, { "gloss", "gloss" }, { "shade", "shaded below" } }
local function Borders(own)
    local l = own and { { "", "as under Appearance" }, { "None", "none" } } or { { "None", "none" } }
    for _, n in ipairs(ns.MediaList("border")) do l[#l + 1] = { n, n } end
    return l
end
local function StyleMenu(p)
    p:Header("Style")
    p:Drop("Take over a style", function()
        local l = { { "", "choose..." } }
        for _, s in ipairs(ns.STYLES) do l[#l + 1] = { s.name, s.name } end
        return l
    end, function() return "" end, function(v) if v ~= "" then ns.ApplyStyle(ns.StyleByName(v), cur) end end)
end
local function BorderPart(p, cells)
    local function Own() local s = Bar().borderStyle return s ~= "" and s ~= "None" end
    p:Header("Border and finish")
    p:Drop("Border", function() return Borders(true) end, BGet("borderStyle"), BSet("borderStyle"))
    p:Color("Border colour", BGet("borderColor"), BSet("borderColor"), Own)
    p:Slider("Border size", 1, 8, 1, BGet("borderSize"), BSet("borderSize"), nil, Own)
    p:Slider("Border distance", -10, 20, 1, BGet("borderOffset"), BSet("borderOffset"), "Moves the border away from the picture.", Own)
    p:Drop("Finish", FINISHES, BGet("finish"), BSet("finish"))
    if cells then p:Check("One border around all cells", BGet("borderAround"), BSet("borderAround"), "Thick borders always go around when the cells are too narrow for frames of their own.") end
end
local function PanelPart(p)
    p:Header("Panel behind the bar", "panel")
    p:Check("Show", BGet("panel"), BSet("panel"))
    local function Panel() return Bar().panel end
    p:Color("Panel colour", BGet("panelColor"), BSet("panelColor"), Panel)
    p:Slider("Panel opacity", 0.05, 1, 0.05, BGet("panelAlpha"), BSet("panelAlpha"), nil, Panel)
    p:Slider("Panel margin", 0, 30, 1, BGet("panelPad"), BSet("panelPad"), nil, Panel)
end
local function Textures()
    local l = {}
    for _, n in ipairs(ns.MediaList("statusbar")) do l[#l + 1] = { n, n } end
    return l
end
local function BuildResLook(p, power)
    StyleMenu(p)
    p:Header("Colours")
    if power then
        p:Check("Colour by kind of power", BGet("powerColor"), BSet("powerColor"), "Blue for mana, yellow for energy, and so on. The colours are under Follows.")
    end
    p:Color("Bar colour", BGet("barColor"), BSet("barColor"), function() return not (power and Bar().powerColor) end)
    p:Check("Run into a second colour", BGet("gradient"), BSet("gradient"))
    p:Color("Second colour", BGet("barColor2"), BSet("barColor2"), function() return Bar().gradient end)
    p:Line()
    p:Drop("Texture", Textures, BGet("texture"), BSet("texture"), "statusbar")
    p:Line()
    p:Color("Background", BGet("barBgColor"), BSet("barBgColor"))
    p:Slider("Background opacity", 0, 1, 0.05, BGet("barBg"), BSet("barBg"))
    BorderPart(p, not power)
    p:Header("When it is full")
    p:Check("Other colour", BGet("useFull"), BSet("useFull"))
    p:Color("Full", BGet("fullColor"), BSet("fullColor"), function() return Bar().useFull end)
    p:Check("Glow", BGet("fullGlow"), BSet("fullGlow"), "Not for effects that a normal rotation keeps full.")
    if power then
        p:Header("When it runs low")
        p:Slider("Below percent (0: off)", 0, 100, 1, BGet("lowAt"), BSet("lowAt"))
        p:Color("Low", BGet("lowColor"), BSet("lowColor"), function() return Bar().lowAt > 0 end)
    end
    p:Header("Number")
    p:Drop("Shows", { { "auto", "automatic" }, { "value", "value" }, { "both", "value / maximum" }, { "percent", "percent" },
        { "valuepercent", "value and percent" }, { "none", "nothing" } }, BGet("resText"), BSet("resText"))
    local function On() return Bar().resText ~= "none" end
    p:Drop("Position", { { "LEFT", "left" }, { "CENTER", "centre" }, { "RIGHT", "right" } }, BGet("resPos"), BSet("resPos"), nil, On)
    p:Color("Number colour", BGet("resColor"), BSet("resColor"), On)
    p:Slider("Text size", 0.5, 2.5, 0.05, BGet("timerScale"), BSet("timerScale"))
    p:Slider("Right / left", -100, 100, 1, BGet("stackX"), BSet("stackX"), nil, On)
    p:Slider("Up / down", -40, 40, 1, BGet("stackY"), BSet("stackY"), nil, On)
    if not power then
        p:Header("Name and time")
        p:Check("Name", BGet("barName"), BSet("barName"))
        p:Color("Name colour", BGet("nameColor"), BSet("nameColor"), function() return Bar().barName end)
        p:Check("Seconds beside the bar", BGet("timer"), BSet("timer"))
        p:Check("Thin line for the time left", BGet("strip"), BSet("strip"), "The white line at the lower edge gets shorter as the effect runs out. At its left end the stacks are gone.")
        p:Header("Icons")
        p:Check("Icon of the effect", BGet("barIcon"), BSet("barIcon"))
        p:Check("Where the stacks come from", BGet("legend"), BSet("legend"), "For Oaths, glyphs and ingredients: an icon with its share, left of the bar.")
    end
    p:Header("Marks and motion")
    p:Slider("Divide into parts (0: none)", 0, 20, 1, BGet("ticks"), BSet("ticks"), "Thin lines, for bars in one piece.")
    p:Slider("Mark at percent (0: none)", 0, 100, 1, BGet("mark"), BSet("mark"), "For bars in one piece, not for cells.")
    p:Check("Spark at the end", BGet("spark"), BSet("spark"))
    p:Check("Slide to the new value", BGet("smooth"), BSet("smooth"))
    PanelPart(p)
end
-- First tab of a resource bar: what it follows.
local HIDE = "Fades out the class resource of the game (such as the Felfury charges below the player frame) while one of your bars shows the same. Off: both stay."
local function BuildTrack(p, power)
    if power then
        p:Header("Power")
        p:Drop("Shows", { { "auto", "the current one" }, { "0", "mana" }, { "1", "rage" }, { "3", "energy" }, { "2", "focus" }, { "6", "runic power" } },
            BGet("power"), BSet("power"))
        p:Header("Colours by kind")
        for _, k in ipairs({ { "MANA", "Mana" }, { "ENERGY", "Energy" }, { "RAGE", "Rage" }, { "FOCUS", "Focus" }, { "RUNIC_POWER", "Runic power" } }) do
            p:Color(k[2], function() return ns.db.powerColors[k[1]] end, function(v) ns.db.powerColors[k[1]] = v; Style() end)
        end
        p:Note("Used while \"Colour by kind of power\" is on under Look.")
        return
    end
    p:Header("What it follows")
    local info = Text(p.frame, "", "GameFontHighlightSmall")
    info:SetWidth(COLW * 2)
    info:SetHeight(44)
    info:SetJustifyV("TOP")
    p:Full(info, 50)
    p:Add(info, function()
        local d, id, had = ns.TrackFor(cur)
        local s
        if not d then s = "Off: " .. (ns.spec or "this spec") .. " has nothing here that one plays around. Pick an effect below to show the bar anyway."
        else
            s = "Now: |cffffffff" .. d.name .. "|r" .. (id and " (" .. id .. ")" or "") .. ", up to " .. d.max .. "."
            if d.over then s = s .. " Turns into " .. ns.Tracker[d.over].name .. "." end
            if not d.own and not d.logged then s = s .. " |cffb0a070From the talent texts, not yet seen in a log.|r" end
            if not had then s = s .. "\nThe bar appears once this character has had it for the first time." end
        end
        info:SetText(s)
    end)
    p:Drop("Follow", function()
        local l = { { "class", "the resource of the class" }, { "spec", "the best for the spec" } }
        local has, mine = {}, {}
        for _, which in ipairs({ "class", "spec" }) do
            for _, id in ipairs(ns.TrackList(which)) do
                if not has[id] then has[id] = true; l[#l + 1] = { tostring(id), ns.Tracker[id].name .. (ns.Tracker[id].passive and " (passive)" or "") } end
            end
        end
        for s, d in pairs(ns.SpecTrack[ns.class] or {}) do
            if s ~= ns.spec then
                for _, which in ipairs({ "class", "spec" }) do
                    for _, id in ipairs(d[which]) do
                        if not has[id] then has[id] = true; mine[#mine + 1] = { tostring(id), ns.Tracker[id].name .. " (" .. s .. ")" } end
                    end
                end
            end
        end
        table.sort(mine, function(a, b) return a[2] < b[2] end)
        for _, e in ipairs(mine) do l[#l + 1] = e end
        local v = ns.TrackChoice(cur)
        if v ~= "class" and v ~= "spec" and not has[tonumber(v) or 0] and v ~= "" then l[#l + 1] = { v, (ns.TrackFor(cur)).name } end
        return l
    end, function() return ns.TrackChoice(cur) end, function(v) ns.SetTrackChoice(cur, v) end)
    local function Own() local d = ns.TrackFor(cur); return d and d.own end
    p:Edit("Or another effect: name or spell ID", function() return Own() and ns.TrackChoice(cur) or "" end, function(v)
        v = v:match("spell:(%d+)") or v
        if v ~= "" or Own() then ns.SetTrackChoice(cur, v ~= "" and v or ns.db.bars[cur].track) end
        Refresh()
    end, "Any buff or debuff with stacks.")
    p:Check("It is on my target", function() return ns.char.trackTarget[ns.TrackChoice(cur)] end, function(v)
        ns.char.trackTarget[ns.TrackChoice(cur)] = v or nil
        Style()
    end, nil, Own)
    p:Line()
    p:Slider("Cells (0: by itself)", 0, 40, 1, BGet("cells"), BSet("cells"), "Up to 15 stacks are drawn as cells, more as one bar.")
    p:Check("Hide the game's own display", function() return ns.db.hideClient end, function(v) ns.db.hideClient = v; Style() end, HIDE)
    p:Note("The choice counts for this character and spec.")
    local function Oath() local d = ns.TrackFor(cur); return d and d.parts == "^Oath: " end
    p:Header("Cells by Oath")
    for _, k in ipairs(ns.PARTS) do
        p:Color(k, function() return ns.db.partColors[k] end, function(v) ns.db.partColors[k] = v; Style() end, Oath)
    end
end
local function BuildLook(p, cd, res)
    if res then BuildResLook(p, res == "power") return end
    StyleMenu(p)
    BorderPart(p)
    p:Header("Timer bars")
    p:Color("Bar colour", BGet("barColor"), BSet("barColor"), IsBarStyle)
    p:Check("Run into a second colour", BGet("gradient"), BSet("gradient"), nil, IsBarStyle)
    p:Color("Second colour", BGet("barColor2"), BSet("barColor2"), function() return IsBarStyle() and Bar().gradient end)
    p:Drop("Texture", function()
        local l = {}
        for _, n in ipairs(ns.MediaList("statusbar")) do l[#l + 1] = { n, n } end
        return l
    end, BGet("texture"), BSet("texture"), "statusbar", IsBarStyle)
    p:Color("Background", BGet("barBgColor"), BSet("barBgColor"), IsBarStyle)
    p:Slider("Background opacity", 0, 1, 0.05, BGet("barBg"), BSet("barBg"), nil, IsBarStyle)
    p:Check("Icon", BGet("barIcon"), BSet("barIcon"), nil, IsBarStyle)
    p:Check("Spark", BGet("spark"), BSet("spark"), nil, IsBarStyle)
    p:Drop("Icon side", { { "LEFT", "left" }, { "RIGHT", "right" } }, BGet("barSide"), BSet("barSide"), nil,
        function() return IsBarStyle() and Bar().barIcon end)
    p:Drop("While time runs", { { "drain", "the bar empties" }, { "fill", "the bar fills" } }, BGet("barFill"), BSet("barFill"), nil, IsBarStyle)
    p:Header("Name")
    p:Check("Show", BGet("barName"), BSet("barName"), nil, IsBarStyle)
    p:Color("Name colour", BGet("nameColor"), BSet("nameColor"), function() return IsBarStyle() and Bar().barName end)
    p:Slider("Name size", 0.5, 2.5, 0.05, BGet("nameScale"), BSet("nameScale"), nil, function() return IsBarStyle() and Bar().barName end)

    local function Part(title, on, scale, pos, x, y, posWhen)
        local function On() return not on or Bar()[on] end
        p:Header(title)
        if on then p:Check("Show", BGet(on), BSet(on)); p:Line() end
        p:Slider("Size", 0.5, 2.5, 0.05, BGet(scale), BSet(scale), nil, On)
        p:Drop("Position", CORNERS, BGet(pos), BSet(pos), nil, function() return On() and (not posWhen or posWhen()) end)
        return function()
            p:Slider(title .. ": right / left", -40, 40, 1, BGet(x), BSet(x), nil, On)
            p:Slider(title .. ": up / down", -40, 40, 1, BGet(y), BSet(y), nil, On)
        end
    end
    local fine = {}
    fine[1] = Part("Countdown", "timer", "timerScale", "timerPos", "timerX", "timerY", IsIconStyle)
    fine[2] = Part("Stacks and charges", nil, "stackScale", "stackPos", "stackX", "stackY")
    if cd then fine[3] = Part("Key binding", "keys", "keyScale", "keyPos", "keyX", "keyY") end
    p:Header("Shift the texts", "shift")
    for _, f in ipairs(fine) do f() end
    p:Header("Dimming", "dim")
    if cd then p:Slider("Opacity on cooldown", 0.1, 1, 0.05, BGet("cdAlpha"), BSet("cdAlpha"))
    else p:Slider("Opacity of missing ones", 0.1, 1, 0.05, BGet("missingAlpha"), BSet("missingAlpha")) end
    PanelPart(p)
end

local function BuildShow(p, cd, res)
    p:Header("When the bar shows")
    p:Drop("Show", { { "always", "always" }, { "combat", "only in combat" }, { "target", "in combat or with a target" } }, BGet("vis"), BSet("vis"))
    p:Drop("Where", { { "any", "everywhere" }, { "solo", "only alone" }, { "group", "only in a group or raid" }, { "raid", "only in a raid" },
        { "instance", "only in instances" } }, BGet("where"), BSet("where"))
    p:Slider("Opacity in combat", 0, 1, 0.05, BGet("alphaCombat"), BSet("alphaCombat"))
    p:Slider("Opacity out of combat", 0, 1, 0.05, BGet("alpha"), BSet("alpha"))
    p:Check("Hide while mounted", BGet("hideMounted"), BSet("hideMounted"))
    p:Check("Only under the mouse", BGet("mouseover"), BSet("mouseover"))
    p:Header(res and "While it is empty" or "What it shows")
    if res then
        p:Check("Hide it", BGet("hideEmpty"), BSet("hideEmpty"), "It keeps its place.")
    elseif Bar().kind == "guardian" then
        p:Check("One icon per kind, with their number", BGet("group"), BSet("group"), "The time is that of the one that stays longest. Off: an icon for each one.")
        p:Drop("Order", { { "list", "as listed, then as they came" }, { "time", "soonest to go first" } }, BGet("sort"), BSet("sort"))
        p:Check("Show missing ones dimmed", BGet("showMissing"), BSet("showMissing"))
        p:Check("Add everything I summon", BGet("auto"), BSet("auto"), "Traps, portals and the like only when you put them on the bar yourself.")
    elseif cd then
        p:Drop("Icons", { { "always", "always" }, { "ready", "only while ready" }, { "cd", "only on cooldown" } }, BGet("state"), BSet("state"))
    else
        p:Drop("Auras on", { { "player", "me" }, { "target", "my target" }, { "focus", "my focus" }, { "pet", "my pet" } }, BGet("unit"), BSet("unit"))
        p:Drop("Order", { { "list", "as listed" }, { "time", "soonest to run out first" } }, BGet("sort"), BSet("sort"))
        p:Check("Show missing ones dimmed", BGet("showMissing"), BSet("showMissing"))
        p:Check("Only mine", BGet("mine"), BSet("mine"), "Off: also those cast by others.")
        p:Check("Add other short ones automatically", BGet("auto"), BSet("auto"),
            "Shows every effect of yours up to the length below, listed or not: handy for procs. Remove one from the bar, or shift-click it under Available, to keep it off.")
        p:Line()
        p:Slider("Longest duration to add (seconds)", 5, 300, 5, BGet("autoMax"), BSet("autoMax"), nil, function() return Bar().auto end)
    end
end

--------------------------------------------------------------------------------
--  Presets
--------------------------------------------------------------------------------
-- Every picture is drawn by the code of the real bars (ns.DrawStage), with the
-- spells of the character, from the very settings a click would apply.
local THUMB_W, THUMB_H = COLW - 6, 176
local CARD_H = THUMB_H + 70
local STYLE_W, STYLE_H = 222, 162
local styleCards, cards, waiting = {}, {}, {}
local presetPage

-- One picture per frame; all of them at once would be felt.
local function DrawNext()
    local c = table.remove(waiting, 1)
    if c then c.Draw() else presetPage.painter:Hide() end
end
local function Queue(c)
    waiting[#waiting + 1] = c
    presetPage.painter:Show()
end
-- The middle of the user's own layout, pulled together for a small card.
local function StyleSample(p, w, h)
    local b = p.bars
    local function Stack(id, to)
        local x = b[id]
        x.enabled = true
        if x.anchor ~= to or (x.side ~= "TOP" and x.side ~= "BOTTOM") then x.anchor, x.side, x.ay = to, "TOP", 3 end
        x.ax, x.fit = 0, true
    end
    local e = b.essential
    e.enabled, e.anchor, e.x, e.y, e.grow, e.align, e.perRow = true, "", 0, 0, "DOWN", "CENTER", 6
    Stack("power", "essential")
    Stack("class", "power")
    b.class.legend, b.class.timer = false, false
    e = b.buffs
    e.enabled, e.anchor, e.side, e.ax, e.ay, e.grow, e.align = true, b.power.side == "BOTTOM" and "power" or "essential", "BOTTOM", 0, -3, "DOWN", "CENTER"
    if e.style == "bar" then e.perRow = 1 end
    return p, { w = w, h = h, limit = { essential = 6, power = 1, class = 1, buffs = e.style == "bar" and 2 or 6 } }
end

local function RefreshStyles(box)
    for i, s in ipairs(ns.STYLES) do
        local c = styleCards[i]
        if not c then
            c = CreateFrame("Button", nil, box)
            c:SetWidth(STYLE_W)
            c:SetHeight(STYLE_H - 12)
            c:SetPoint("TOPLEFT", (i - 1) % 3 * (STYLE_W + 12), -floor((i - 1) / 3) * STYLE_H)
            Box(c, 0.1, 0.105, 0.12, 0.9, 1, 1, 1, 0.12)
            c.view = CreateFrame("Frame", nil, c)
            c.view:SetPoint("TOPLEFT", 1, -1)
            c.view:SetWidth(STYLE_W - 2)
            c.view:SetHeight(104)
            Fade(c.view, "BACKGROUND", "VERTICAL", 0.22, 0.25, 0.27, 1, 0.55):SetAllPoints()
            local n = Text(c, s.name, "GameFontNormal")
            n:SetPoint("TOPLEFT", 12, -111)
            local d = Text(c, s.text, "GameFontDisableSmall")
            d:SetPoint("TOPLEFT", 12, -128)
            Hover(c)
            c:SetScript("OnEnter", function() c:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1) end)
            c:SetScript("OnLeave", function() c:SetBackdropBorderColor(1, 1, 1, 0.12) end)
            c:SetScript("OnClick", function()
                ns.ApplyStyle(s)
                ns.Print("Style applied:", s.name)
            end)
            c.Draw = function() ns.DrawStage(c.view, StyleSample(ns.StyledProfile(s), STYLE_W - 2, 104)) end
            styleCards[i] = c
        end
        Queue(c)
    end
end

local function RefreshPresets()
    local list = {}
    local own = {}
    for n in pairs(CoACDMDB.presets) do own[#own + 1] = n end
    table.sort(own)
    for _, n in ipairs(own) do list[#list + 1] = { name = n, text = ns.Summary(CoACDMDB.presets[n]), data = CoACDMDB.presets[n], own = true } end
    for _, b in ipairs(ns.PRESETS) do list[#list + 1] = b end
    for i, d in ipairs(list) do
        local c = cards[i]
        if not c then
            c = CreateFrame("Frame", nil, presetPage.box)
            c:SetWidth(THUMB_W)
            c:SetHeight(CARD_H - 12)
            c:SetPoint("TOPLEFT", (i - 1) % 2 * COLW, -floor((i - 1) / 2) * CARD_H)
            Box(c, 0.1, 0.105, 0.12, 0.9, 1, 1, 1, 0.12)
            c.view = CreateFrame("Frame", nil, c)
            c.view:SetPoint("TOPLEFT", 1, -1)
            c.view:SetWidth(THUMB_W - 2)
            c.view:SetHeight(THUMB_H)
            Fade(c.view, "BACKGROUND", "VERTICAL", 0.22, 0.25, 0.27, 1, 0.55):SetAllPoints()
            c.name = Text(c, "", "GameFontNormal")
            c.name:SetPoint("TOPLEFT", 12, -THUMB_H - 9)
            c.name:SetTextColor(1, 1, 1)
            c.text = Text(c, "", "GameFontDisableSmall")
            c.text:SetPoint("TOPLEFT", 12, -THUMB_H - 26)
            c.text:SetWidth(THUMB_W - 100)
            c.text:SetHeight(26)
            c.text:SetJustifyV("TOP")
            c.apply = Button(c, "Apply", 64, function()
                ns.ApplyPreset(c.d.data)
                ns.Print("Preset applied:", c.d.name)
            end)
            c.apply:SetPoint("BOTTOMRIGHT", -8, 8)
            c.del = ConfirmButton(c, "Delete", 64, function()
                CoACDMDB.presets[c.d.name] = nil
                Refresh()
            end)
            c.del:SetPoint("BOTTOMRIGHT", c.apply, "BOTTOMLEFT", -4, 0)
            c.ren = Button(c, "Rename", 64, function()
                if not c.edit then
                    c.edit = Edit(c, THUMB_W - 16)
                    c.edit:SetPoint("BOTTOMLEFT", 8, 36)
                    c.edit:SetFrameLevel(c:GetFrameLevel() + 20)
                    c.edit:SetMaxLetters(24)
                    c.edit:SetScript("OnEditFocusLost", function(self) self:Hide(); c.name:Show() end)
                    c.edit:SetScript("OnEnterPressed", function(self)
                        local new = self:GetText()
                        self:ClearFocus()
                        if not ns.RenamePreset(c.d.name, new) then ns.Print("That name is empty or taken.") end
                        Refresh()
                    end)
                end
                c.edit:SetText(c.d.name)
                c.edit:Show()
                c.name:Hide()
                c.edit:SetFocus()
                c.edit:HighlightText()
            end)
            c.ren:SetPoint("BOTTOMRIGHT", c.del, "BOTTOMLEFT", -4, 0)
            c.Draw = function()
                local root = ns.DrawStage(c.view, ns.PresetResult(c.d.data),
                    { w = THUMB_W - 2, h = THUMB_H, figure = true, limit = { all = 8, buffs = 5, debuffs = 3, guardians = 2 } })
                ns.UI.Figure(root)
            end
            cards[i] = c
        end
        c.d = d
        c.name:SetText(d.name)
        c.text:SetText(d.text)
        if c.edit then c.edit:Hide(); c.name:Show() end
        c.text:SetWidth(THUMB_W - (d.own and 236 or 100))
        if d.own then c.del:Show(); c.ren:Show() else c.del:Hide(); c.ren:Hide() end
        Queue(c)
        c:Show()
    end
    for i = #list + 1, #cards do cards[i]:Hide() end
    presetPage.count = #list
    presetPage.undo:SetAlpha(ns.undo and ns.undo.profile == ns.profile and 1 or 0.35)
end
-- Where the character stands on the screen, for the pictures.
local function Figure(root, text)
    if not root.figure then
        root.figure = Glyph(root, "profiles", 64, "BACKGROUND")
        root.figure:SetPoint("CENTER")
        root.figure:SetAlpha(0.22)
        root.you = Text(root, "", "GameFontDisableSmall")
        root.you:SetPoint("TOP", root.figure, "BOTTOM", 0, 2)
        root.you:SetAlpha(0.7)
    end
    root.you:SetText(text or "")
end
local function BuildPresets(p)
    presetPage = p
    p.painter = CreateFrame("Frame", nil, p.root)
    p.painter:Hide()
    p.painter:SetScript("OnUpdate", DrawNext)
    p:Header("Styles: your bars in another look, everything stays in place")
    local styles = CreateFrame("Frame", nil, p.frame)
    styles:SetWidth(COLW * 2)
    styles:SetHeight(STYLE_H * math.ceil(#ns.STYLES / 3))
    p:Full(styles, STYLE_H * math.ceil(#ns.STYLES / 3) + 2)
    p:Add(styles, function() wipe(waiting); RefreshStyles(styles) end)
    ns.styleCards = styleCards
    p:Header("Presets: look, sizes and positions")
    p:Note("The pictures show your spells the way they will stand on the screen. Your spells and your own bars stay.")
    local row = CreateFrame("Frame", nil, p.frame)
    row:SetWidth(COLW * 2)
    row:SetHeight(24)
    local name = Edit(row, 180)
    name:SetPoint("LEFT")
    name:SetMaxLetters(24)
    local function Save()
        if ns.SavePreset(name:GetText()) then name:SetText(""); name:ClearFocus(); Refresh() else ns.Print("Enter a name for the preset.") end
    end
    name:SetScript("OnEnterPressed", Save)
    Tip(name, "Name of the preset", "A name you already use replaces that preset.")
    local b = Button(row, "Save current look", 130, Save)
    b:SetPoint("LEFT", name, "RIGHT", 6, 0)
    p.undo = Button(row, "Undo last change", 120, function() ns.UndoPreset() end)
    p.undo:SetPoint("RIGHT", 0, 0)
    p.saveName = name
    p:Full(row, 36)
    p.box = CreateFrame("Frame", nil, p.frame)
    p.box:SetWidth(COLW * 2)
    p.box:SetHeight(10)
    p:Full(p.box, function() return math.ceil((p.count or 0) / 2) * CARD_H end)
    p:Add(p.box, RefreshPresets)
    ns.cards = cards
end

--------------------------------------------------------------------------------
--  Other pages
--------------------------------------------------------------------------------
local function DGet(k) return function() return ns.db[k] end end
local function DSet(k) return function(v) ns.db[k] = v; Style() end end

local lineRows = {}
local reminderPage
local function RefreshReminders()
    local p, n = reminderPage, 0
    if not p then return end
    for _, line in ipairs(ns.ClassLines()) do
        local spell = ns.SuggestBuff(line, false)
        if spell then
            n = n + 1
            local r = lineRows[n]
            if not r then
                r = CreateFrame("Frame", nil, p.lines)
                r:SetWidth(COLW)
                r:SetHeight(24)
                r:SetPoint("TOPLEFT", 14 + (n - 1) % 2 * COLW, -4 - floor((n - 1) / 2) * 30)
                r.check = Switch(r, "", function(v) ns.SetReminder(r.line, v) end)
                r.check:SetPoint("LEFT")
                r.pick = Button(r, "", INNER - 36, function()
                    local l = {}
                    for i = 1, #r.line do
                        local b = r.line[i][1]
                        if ns.known[b] or ns.known["Greater " .. b] then l[#l + 1] = { b, b } end
                    end
                    OpenMenu(r.pick, l, r.cur, function(v) ns.SetPick(r.line, v); RefreshReminders() end)
                end)
                r.pick:SetPoint("LEFT", r.check, "RIGHT", 8, 0)
                lineRows[n] = r
            end
            r.line, r.cur = line, (spell:gsub("^Greater ", ""))
            r.check:SetChecked(ns.ReminderOn(line))
            r.pick:SetLabel(r.cur .. (line.threat and " (threat)" or ""))
            r:Show()
        end
    end
    for i = n + 1, #lineRows do lineRows[i]:Hide() end
    p.none:SetText(n == 0 and "No long buffs known yet." or "")
    p.count = n
end
local function BuildReminders(p)
    reminderPage = p
    local function R(k) return function() return ns.db.reminders[k] end, function(v) ns.db.reminders[k] = v; Style() end end
    local function C(text, k, tip, when) local g, s = R(k); p:Check(text, g, s, tip, when) end
    p:Header("Buffs of this class, and which one")
    p.lines = CreateFrame("Frame", nil, p.frame)
    p.lines:SetWidth(COLW * 2)
    p.lines:SetHeight(10)
    p.none = Text(p.lines, "", "GameFontDisableSmall")
    p.none:SetPoint("TOPLEFT", 0, -6)
    p:Full(p.lines, function() return max(1, math.ceil((p.count or 0) / 2)) * 30 + 6 end)
    p:Add(p.lines, RefreshReminders)
    p:Header("Remind me of")
    C("Missing buffs at all", "enabled")
    C("Group members without my buff", "group", "Grey and not clickable while nobody without it is in range.")
    C("Also buffs for one player at a time", "single", "For buffs whose version for the whole group you do not have. Each click buffs the next one on the list, from top to bottom.",
        function() return ns.db.reminders.group end)
    C("Threat stance (tank specs)", "threat")
    C("Weapon enchant spells", "weapon")
    C("Missing pet", "pet", nil, function() return (ns.PetSpell()) end)
    C("Food buff", "food")
    C("Flask / elixir", "flask")
    p:Line()
    local g, s = R("consumables")
    p:Drop("Food and flask", { { "raid", "in raids" }, { "party", "in raids and dungeons" } }, g, s, nil,
        function() return ns.db.reminders.food or ns.db.reminders.flask end)
    p:Header("Names of the missing players")
    local function Named() local c = ns.db.reminders return c.group and c.labels and c.names ~= "none" end
    g, s = R("names")
    p:Drop("Show them", { { "none", "never" }, { "single", "for buffs on one player" }, { "all", "for all buffs" } }, g, s, nil,
        function() return ns.db.reminders.group and ns.db.reminders.labels end)
    g, s = R("nameMax")
    p:Slider("At most", 1, 25, 1, g, s, nil, Named)
    C("In the colour of their class", "nameClass", nil, Named)
    g, s = R("nameColor")
    p:Color("Name colour", g, s, function() return Named() and not ns.db.reminders.nameClass end)
    p:Header("When")
    C("Also in combat", "combat", "Shown but not clickable: the client forbids that in combat.")
    C("Also in cities and inns", "resting")
    C("Also while mounted", "mounted")
    p:Header("Look")
    C("Names below the icons", "labels")
    C("Glow", "glow")
    g, s = R("size")
    p:Slider("Icon size", 20, 80, 1, g, s)
    g, s = R("spacing")
    p:Slider("Spacing", 0, 40, 1, g, s)
end

local function BuildAppearance(p)
    p:Header("Texts")
    p:Drop("Font", function()
        local l = {}
        for _, n in ipairs(ns.MediaList("font")) do l[#l + 1] = { n, n } end
        return l
    end, DGet("font"), DSet("font"), "font")
    p:Drop("Outline", { { "NONE", "none" }, { "OUTLINE", "thin" }, { "THICKOUTLINE", "thick" }, { "MONOCHROME, OUTLINE", "sharp pixels" } },
        DGet("outline"), DSet("outline"))
    p:Color("Stacks and charges", DGet("stackColor"), DSet("stackColor"))
    p:Color("Key binding", DGet("keyColor"), DSet("keyColor"))
    p:Header("Countdown")
    p:Color("Colour", DGet("timerColor"), DSet("timerColor"))
    p:Check("Change colour near the end", DGet("colorTimer"), DSet("colorTimer"))
    local function Near() return ns.db.colorTimer end
    p:Color("Soon", DGet("soonColor"), DSet("soonColor"), Near)
    p:Color("Very soon", DGet("urgentColor"), DSet("urgentColor"), Near)
    p:Slider("Soon: below seconds", 1, 60, 1, DGet("soonAt"), DSet("soonAt"), nil, Near)
    p:Slider("Very soon: below seconds", 1, 30, 1, DGet("urgentAt"), DSet("urgentAt"), nil, Near)
    p:Slider("Tenths: below seconds", 0, 10, 1, DGet("decimals"), DSet("decimals"))
    p:Header("Border")
    p:Drop("Border", function() return Borders() end, DGet("borderStyle"), DSet("borderStyle"))
    p:Color("Border colour", DGet("borderColor"), DSet("borderColor"))
    p:Slider("Border size", 0, 8, 1, DGet("border"), DSet("border"))
    p:Slider("Border distance", -10, 20, 1, DGet("borderOffset"), DSet("borderOffset"))
    p:Color("While the buff runs", DGet("activeColor"), DSet("activeColor"))
    p:Check("Frames inside the icons", DGet("borderInside"), DSet("borderInside"), "The frame covers the edge of the picture instead of standing around it. The bars become smaller. Always so in a solid block.", function() return not ns.db.glue end)
    p:Note("Each bar can have a border of its own, under Look.")
    p:Header("Room between the bars")
    p:Check("One solid block", DGet("glue"), function(v) ns.SetGlue(ns.db, v); Style() end,
        "Bars above and below each other stand as close as the smallest gap allows, share one width and one shadow, and move together. Off: every bar keeps the distances and widths of its own Layout page.")
    p:Slider("Smallest gap", 1, 20, 1, DGet("gap"), DSet("gap"), "Free space that always stays between bars, icons and cells, frames included.")
    p:Check("Push bars apart that touch", DGet("apart"), DSet("apart"), "A bar that is not attached moves aside when another one grows into it. Its settings stay.")
    p:Header("Icons")
    p:Slider("Zoom", 0, 0.3, 0.01, DGet("zoom"), DSet("zoom"))
    p:Slider("Cooldown shade", 0, 1, 0.05, DGet("swipe"), DSet("swipe"))
    p:Check("Grey on cooldown", DGet("desaturate"), DSet("desaturate"))
    p:Header("Glow")
    p:Color("Glow colour", DGet("glowColor"), DSet("glowColor"))
    p:Drop("Style", { { "pulse", "soft border" }, { "pixel", "running dots" }, { "flash", "whole icon" } }, DGet("glowType"), DSet("glowType"))
end

local function BuildAlerts(p)
    local function R(k) return function() return ns.db.pulse[k] end, function(v) ns.db.pulse[k] = v; Style() end end
    local function On() return ns.db.pulse.enabled end
    p:Note("Sounds and glows are set per spell: open a bar on the left, click a spell.")
    p:Header("Icon flash when a cooldown is ready")
    local g, s = R("enabled")
    p:Check("Enabled", g, s, "Shows the icon large for a moment. Choose single spells by clicking them on a bar.")
    g, s = R("all")
    p:Check("For all long cooldowns", g, s, nil, On)
    g, s = R("min")
    p:Slider("Long means (seconds)", 5, 300, 5, g, s, nil, function() return On() and ns.db.pulse.all end)
    g, s = R("size")
    p:Slider("Size", 30, 200, 5, g, s, nil, On)
    g, s = R("alpha")
    p:Slider("Opacity", 0.1, 1, 0.05, g, s, nil, On)
    p:Line()
    p:Button("Test", 100, function() ns.Flash((select(2, ns.EntryInfo((ns.GetList("essential"))[1] or "slot:13")))) end)
end

local function BuildGeneral(p)
    p:Header("Cooldown icons")
    p:Check("Global cooldown", DGet("showGCD"), DSet("showGCD"))
    p:Check("Running buff on its icon", DGet("showActive"), DSet("showActive"), "The icon counts down the buff first, with a coloured border, then the cooldown.")
    p:Check("My effect on the target on its icon", DGet("showDebuff"), DSet("showDebuff"), "The same for damage over time and other effects on your target.")
    p:Check("Red when out of range", DGet("rangeColor"), DSet("rangeColor"))
    p:Check("Glow on procs", DGet("procGlow"), DSet("procGlow"), "When the client highlights the ability.")
    p:Check("Tooltips", DGet("tooltips"), DSet("tooltips"), "The icons then catch the mouse.")
    p:Header("The game's own interface")
    p:Check("Hide its class resource", DGet("hideClient"), DSet("hideClient"), HIDE)
    p:Header("Spells")
    p:Check("Add new spells of my spec automatically", DGet("autoAdd"), ns.SetAutoAdd,
        "Recommended spells go on Essential or Utility as soon as you learn them. One you took off a bar stays off. Off: they wait under Available.")
    p:Header("Addon")
    p:Color("Colour of this window", DGet("uiColor"), DSet("uiColor"))
    p:Check("Minimap button", function() return ns.global.minimap end, function(v) ns.global.minimap = v; ns.UpdateMinimap() end)
    p:Line()
    p:Drop("Size of this window", { { 0.8, "80 %" }, { 0.9, "90 %" }, { 1, "100 %" }, { 1.15, "115 %" }, { 1.3, "130 %" } },
        function() return ns.global.scale end, function(v) ns.global.scale = v; win:SetScale(v) end)
    p:Line()
    p:Button("Reset all positions", 160, function() ns.ResetPositions() end, true)
    p:Header("Commands")
    p:Note("/ccdm  options     /ccdm setup  guide     /ccdm unlock  move the bars     /ccdm reset  default positions     /ccdm status\n\n"
        .. "The default spells of each spec come from public boss logs (coac-logs.org) and the client's spell data. "
        .. "Buffs and debuffs seen in play are collected under Available on the aura bars.", 70)
end

local function BuildProfiles(p)
    p:Note("Every character has a profile of its own: bars, look and positions. The spells on the bars belong to each character and spec.")
    p:Header("Profile")
    p:Drop("In use", function()
        local l = {}
        for _, n in ipairs(ns.ProfileNames()) do l[#l + 1] = { n, n } end
        return l
    end, function() return ns.profile end, ns.SetProfile)
    p:Check("Own profile for this spec", function() return ns.char.specProfile[ns.specKey or 0] ~= nil end, ns.SetSpecProfile,
        "Changing spec then also changes the profile.")
    local from
    from = p:Button("Copy settings from...", 160, function()
        local l = {}
        for _, n in ipairs(ns.ProfileNames()) do if n ~= ns.profile then l[#l + 1] = { n, n } end end
        if #l == 0 then ns.Print("There is no other profile yet.") return end
        OpenMenu(from, l, nil, function(n)
            ns.CopyProfile(n)
            ns.Print("Copied from", n .. ". \"Undo last change\" under Styles and presets brings the old settings back.")
        end)
    end)
    p:Line()
    local name = Edit(p.frame, INNER)
    p:Cell(name, 34)
    local row = CreateFrame("Frame", nil, p.frame)
    row:SetWidth(COLW)
    row:SetHeight(24)
    local function Make(copy)
        if ns.NewProfile(name:GetText(), copy and ns.db or nil) then name:SetText(""); name:ClearFocus(); Refresh()
        else ns.Print("Enter a name that is not taken yet.") end
    end
    local b = Button(row, "New", 60, function() Make(false) end)
    b:SetPoint("LEFT")
    b = Button(row, "New as copy", 100, function() Make(true) end)
    b:SetPoint("LEFT", 66, 0)
    p:Cell(row, 34)
    p:Button("Reset this profile", 140, function() ns.ResetProfile(); Refresh() end, true)
    p:Button("Delete this profile", 140, function()
        if ns.profile == "Default" or ns.profile == ns.char.home then ns.Print("The profile of the character itself stays. Reset it instead.") return end
        ns.DeleteProfile(ns.profile)
        Refresh()
    end, true)
    p:Header("Share")
    local withSpells = true
    p:Check("With my spells (same class and spec only)", function() return withSpells end, function(v) withSpells = v end)
    p:Line()
    local holder = CreateFrame("Frame", nil, p.frame)
    holder:SetWidth(COLW * 2)
    holder:SetHeight(110)
    Box(holder, 0.02, 0.022, 0.028, 0.8, 1, 1, 1, 0.14)
    local box = Scroll(holder)
    box:SetPoint("TOPLEFT", 4, -4)
    box:SetPoint("BOTTOMRIGHT", -16, 4)
    local e = CreateFrame("EditBox", nil, box)
    e:SetMultiLine(true)
    e:SetAutoFocus(false)
    e:SetFont(FONT, 12, "")
    e:SetWidth(650)
    e:SetHeight(100)
    e:SetMaxLetters(0)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnTextChanged", function(self) box:Fit(self:GetHeight()) end)
    box:SetScrollChild(e)
    box.child:Hide()
    box.child = e
    holder:EnableMouse(true)
    holder:SetScript("OnMouseDown", function() e:SetFocus() end)
    p:Full(holder, 120)
    p:Button("Export", 100, function()
        e:SetText(ns.Export(withSpells))
        e:SetFocus()
        e:HighlightText()
        ns.Print("Press Ctrl+C to copy the string.")
    end)
    p:Button("Import as new profile", 160, function()
        local n, info = ns.Import(e:GetText())
        if not n then ns.Print(info) return end
        e:SetText("")
        e:ClearFocus()
        ns.Print("Imported as profile", n .. (info and ", with its spells." or "."))
        Refresh()
    end)
end

--------------------------------------------------------------------------------
--  Window
--------------------------------------------------------------------------------
local SUBS = { "Spells", "Layout", "Look", "Visibility" }
local GLOBAL = {
    { "presets", "Styles and presets", BuildPresets, "A new look with one click." },
    { "appearance", "Appearance", BuildAppearance, "Fonts, borders and colours shared by all bars." },
    { "alerts", "Alerts", BuildAlerts, "Tells you when something is ready." },
    { "reminders", "Buff reminders", BuildReminders, "Missing buffs, food and flasks before the pull." },
    { "general", "General", BuildGeneral, "Behaviour of the addon." },
    { "profiles", "Profiles", BuildProfiles, "Save, copy and share your settings." } }
local ABOUT = { cooldown = "Cooldowns of spells, trinkets and items.", buff = "Beneficial effects and procs.", debuff = "Your harmful effects.",
    power = "Mana, energy, rage and the like.", resource = "Stacks that your class or spec builds and spends.", guardian = "Everything that fights for you, and how long." }
local function BarIcon(id)
    local b = ns.db.bars[id]
    if b.kind == "resource" then return b.track == "spec" and "spec" or "resource" end
    return id == "utility" and "utility" or b.kind
end
local pages = {}
local NAV_W, NAV_ROW = 196, 28

-- Builds a page. If that fails half way, the rest of the window goes on.
local function BuildPage(key, build)
    local p = NewPage(win.body)
    pages[key], p.key = p, key
    local ok, err = xpcall(function() build(p) end, function(e) return tostring(e) .. "\n" .. (debugstack and debugstack(2, 6, 0) or "") end)
    if not ok then
        p.broken = err
        ns.Fail("the page " .. key, err)
        p:Line()
        p:Note("|cffff7070The rest of this page could not be built.|r Type /ccdm errors to see why and to copy it.", 40)
    end
    return p
end
local function GetPage()
    if view == "bar" then
        local res = IsRes() and Bar().kind
        if sub == "Spells" and not res then
            if not pages.spells then
                pages.spells = { root = CreateFrame("Frame", nil, win.body), Sync = function() RefreshSpells() end }
                pages.spells.root:SetAllPoints()
                BuildSpells(pages.spells.root)
            end
            return pages.spells
        end
        local cd = IsCD()
        local key = sub .. (res or cd and "cd" or Bar().kind == "guardian" and "guardian" or "aura")
        if not pages[key] then
            local build = sub == "Spells" and function(q) BuildTrack(q, res == "power") end or sub == "Layout" and BuildLayout or sub == "Look" and BuildLook or BuildShow
            BuildPage(key, function(p) build(p, cd, res) end)
        end
        return pages[key]
    end
    if not pages[view] then
        for _, g in ipairs(GLOBAL) do if g[1] == view then BuildPage(view, g[3]) end end
    end
    return pages[view]
end

local function NavRow(i)
    local r = navRows[i]
    if r then return r end
    r = CreateFrame("Button", nil, win.navScroll.child)
    r:SetWidth(NAV_W)
    r:SetHeight(NAV_ROW)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetTexture(FLAT)
    r.bg:SetAllPoints()
    r.mark = Fill(r, 1, 1, 1, 1, "ARTWORK")
    Tinted(function(x, y, z) r.mark:SetTexture(x, y, z, 1) end)
    r.mark:SetWidth(3)
    r.mark:SetPoint("TOPLEFT")
    r.mark:SetPoint("BOTTOMLEFT")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetWidth(16); r.icon:SetHeight(16)
    r.icon:SetPoint("LEFT", 17, 0)
    r.text = Text(r, "", "GameFontNormal")
    r.text:SetPoint("LEFT", 42, 0)
    r.text:SetWidth(NAV_W - 50)
    r.text:SetHeight(15)
    Hover(r, 0.04)
    r.SetHot = function(_, hot)
        if hot then r.bg:SetGradientAlpha("HORIZONTAL", 1, 0.7, 0.2, 0.45, 1, 0.7, 0.2, 0.1)
        elseif r.on then r.bg:SetGradientAlpha("HORIZONTAL", ACCENT[1], ACCENT[2], ACCENT[3], 0.32, ACCENT[1], ACCENT[2], ACCENT[3], 0)
        else r.bg:SetGradientAlpha("HORIZONTAL", 1, 1, 1, 0, 1, 1, 1, 0) end
        if r.on then r.mark:Show() else r.mark:Hide() end
        local v = r.on and 1 or r.dim and 0.4 or 0.66
        r.text:SetTextColor(v, v, v)
        if r.on then r.icon:SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3], 1) else r.icon:SetVertexColor(v, v, v, 1) end
    end
    tints[#tints + 1] = function() r:SetHot(false) end
    r:SetScript("OnClick", function() Unfocus(); if r.go then r.go() end end)
    navRows[i] = r
    return r
end
local function RefreshNav()
    local n, y = 0, -4
    local function Head(i, text)
        win.heads[i]:SetText(text)
        win.heads[i]:ClearAllPoints()
        win.heads[i]:SetPoint("TOPLEFT", 16, y - 7)
        y = y - 26
    end
    local function Row(text, on, go, bar, icon, dim)
        n = n + 1
        local r = NavRow(n)
        r.on, r.go, r.bar, r.dim = on, go, bar, dim
        SetGlyph(r.icon, icon)
        r.text:SetText(text)
        r:SetHot(false)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, y)
        r:Show()
        y = y - NAV_ROW
        return r
    end
    Head(1, "BARS")
    for _, id in ipairs(ns.db.order) do
        local b = ns.db.bars[id]
        Row(b.enabled and b.name or b.name .. " (off)", view == "bar" and cur == id, function()
            cur, view, selected = id, "bar", nil
            Refresh()
        end, id, BarIcon(id), not b.enabled or b.kind == "resource" and not ns.TrackFor(id))
    end
    local add
    add = Row("New bar...", false, function()
        OpenMenu(add, { { "cooldown", "Cooldowns, trinkets, items" }, { "buff", "Buffs" }, { "debuff", "Debuffs" },
            { "resource", "Resource or stacks" }, { "guardian", "Summons" }, { "power", "Mana, energy, rage" } }, nil, function(kind)
            cur, view, sub, selected = ns.NewBar(kind), "bar", "Spells", nil
            Refresh()
        end)
    end, nil, "plus")
    y = y - 10
    Head(2, "SETTINGS")
    for _, g in ipairs(GLOBAL) do
        Row(g[2], view == g[1], function() view = g[1]; Refresh() end, nil, g[1])
    end
    win.navScroll:Fit(-y + 6)
    for i = n + 1, #navRows do navRows[i]:Hide(); navRows[i].bar = nil end
end

local function SetPreview()
    local want = win and win:IsShown() and preview and view == "bar" and cur or nil
    if ns.previewBar ~= want then ns.previewBar = want; Style() end
end

Refresh = function()
    if not win or not win:IsShown() then return end
    if not ns.db.bars[cur] then cur, selected = "essential", nil end
    RefreshNav()
    local isBar = view == "bar"
    for _, b in ipairs(win.subs) do
        if isBar then b:Show() else b:Hide() end
        b:SetOn(b.sub == sub)
    end
    if isBar then
        win.head:Show()
        win.title:SetText("")
        SetGlyph(win.icon, BarIcon(cur))
        win.about:SetText(ABOUT[Bar().kind])
        win.rule:SetPoint("TOPLEFT", NAV_W + 1, -114)
        win.rule:SetPoint("TOPRIGHT", -1, -114)
        if not win.name:HasFocus() then win.name:SetText(Bar().name) end
        win.enabled:SetChecked(Bar().enabled)
        win.preview:SetChecked(preview)
        if IsRes() then win.icons:Hide(); win.timers:Hide() else win.icons:Show(); win.timers:Show() end
        for _, b in ipairs(win.subs) do if b.sub == "Spells" then b.text:SetText(IsRes() and "Follows" or "Spells") end end
        win.icons:SetOn(IsIconStyle())
        win.timers:SetOn(IsBarStyle())
        win.body:SetPoint("TOPLEFT", win, "TOPLEFT", NAV_W + 1, -115)
    else
        win.head:Hide()
        for _, g in ipairs(GLOBAL) do if g[1] == view then win.title:SetText(g[2]); SetGlyph(win.icon, g[1]); win.about:SetText(g[4]) end end
        win.rule:SetPoint("TOPLEFT", NAV_W + 1, -76)
        win.rule:SetPoint("TOPRIGHT", -1, -76)
        win.body:SetPoint("TOPLEFT", win, "TOPLEFT", NAV_W + 1, -77)
    end
    local p = GetPage()
    for _, o in pairs(pages) do if o ~= p then o.root:Hide() end end
    p.root:Show()
    local ok, err = pcall(p.Sync, p)
    if not ok then ns.Fail("the page " .. (p.key or "Spells"), err) end
    SetPreview()
end

-- The rarely needed actions of a bar; the destructive ones ask again.
-- What the move mode borrows, so that it looks the same.
ns.UI = { Text = Text, Button = Button, Switch = Switch, Box = Box, Glyph = Glyph, Fade = Fade, ShowHint = ShowHint, HideHint = HideHint, accent = ACCENT,
    Tinted = Tinted, Fill = Fill, Hover = Hover, Tip = Tip, NewPage = NewPage, Unfocus = Unfocus, StyleSample = StyleSample, Figure = Figure, NAV_W = NAV_W,
    SetGlyph = SetGlyph, ConfirmButton = ConfirmButton, CloseMenu = function() if menu then menu.catch:Hide() end end, Menu = function() return menu end }
for _, e in ipairs({ "READY", "STYLE", "PROFILE" }) do ns.On(e, UpdateAccent) end
local function MoreMenu(owner)
    local l = { { "copy", "Copy its look to all bars" }, { "dup", "Duplicate the bar" }, { "reset", "Reset look and position" } }
    if ns.IsCustom(cur) then l[#l + 1] = { "delete", "|cffff7070Delete the bar|r" } end
    OpenMenu(owner, l, nil, function(what)
        if what == "dup" then cur, selected = ns.DuplicateBar(cur), nil; Refresh() return end
        local ask = what == "copy" and "Yes, change all bars" or what == "reset" and "Yes, reset it" or "|cffff7070Yes, delete it|r"
        OpenMenu(owner, { { "yes", ask }, { "no", "Cancel" } }, nil, function(v)
            if v ~= "yes" then return end
            if what == "copy" then ns.CopyLook(cur)
            elseif what == "reset" then ns.ResetBar(cur)
            else ns.DeleteBar(cur); cur = "essential" end
            Refresh()
        end)
    end)
end
local function Tab(text, onClick)
    local b = CreateFrame("Button", nil, win)
    b:SetHeight(30)
    b.text = Text(b, text, "GameFontNormal")
    b.text:SetPoint("CENTER")
    b:SetWidth(max(74, b.text:GetStringWidth() + 30))
    b.glow = Fade(b, "BACKGROUND", "VERTICAL", 1, 1, 1, 0.2, 0)
    b.glow:SetAllPoints()
    b.line = Fill(b, 1, 1, 1, 1, "ARTWORK")
    Tinted(function(x, y, z) b.glow:SetGradientAlpha("VERTICAL", x, y, z, 0.2, x, y, z, 0); b.line:SetTexture(x, y, z, 1) end)
    b.line:SetHeight(2)
    b.line:SetPoint("BOTTOMLEFT")
    b.line:SetPoint("BOTTOMRIGHT")
    Hover(b)
    b.SetOn = function(_, on)
        if on then b.line:Show(); b.glow:Show(); b.text:SetTextColor(1, 1, 1) else b.line:Hide(); b.glow:Hide(); b.text:SetTextColor(0.6, 0.62, 0.66) end
    end
    b:SetScript("OnClick", onClick)
    return b
end
-- What went wrong, to read and copy.
local errs
function ns.ShowErrors()
    if #ns.errors == 0 then ns.Print("No errors.") return end
    if not errs then
        errs = CreateFrame("Frame", "CoACDMErrors", UIParent)
        errs:SetWidth(640); errs:SetHeight(340)
        errs:SetPoint("CENTER")
        errs:SetFrameStrata("FULLSCREEN_DIALOG")
        errs:EnableMouse(true)
        Box(errs, 0.05, 0.054, 0.063, 0.98, 1, 1, 1, 0.2)
        local t = Text(errs, "Errors of the Cooldown Manager", "GameFontNormal")
        t:SetPoint("TOPLEFT", 14, -12)
        t = Text(errs, "Ctrl+C copies the text, Escape closes.", "GameFontDisableSmall")
        t:SetPoint("TOPLEFT", 14, -30)
        errs.scroll = Scroll(errs)
        errs.scroll:SetPoint("TOPLEFT", 14, -52)
        errs.scroll:SetPoint("BOTTOMRIGHT", -20, 44)
        local e = CreateFrame("EditBox", nil, errs.scroll)
        e:SetMultiLine(true)
        e:SetAutoFocus(false)
        e:SetWidth(600)
        e:SetFont(FONT, 12, "")
        e:SetTextColor(0.9, 0.9, 0.9)
        e:SetScript("OnEscapePressed", function() errs:Hide() end)
        e:SetScript("OnTextChanged", function(self) errs.scroll:Fit(self:GetHeight()) end)
        errs.scroll:SetScrollChild(e)
        errs.scroll.child:Hide()
        errs.scroll.child, errs.edit = e, e
        local b = Button(errs, "Close", 80, function() errs:Hide() end)
        b:SetPoint("BOTTOMRIGHT", -12, 10)
        tinsert(UISpecialFrames, "CoACDMErrors")
    end
    local l = { "CoACDM, " .. tostring(ns.class) .. " " .. tostring(ns.spec) .. (ns.artMissing and ", pictures missing" or "") }
    for _, e in ipairs(ns.errors) do l[#l + 1] = (e.n > 1 and "(" .. e.n .. "x) " or "") .. e.text end
    errs:Show()
    errs.edit:SetText(table.concat(l, "\n\n"))
    errs.edit:SetFocus()
    errs.edit:HighlightText()
end
-- A line above the lower button, while there is something to tell.
function ns.ShowErrorCount()
    if not win then return end
    local n = #ns.errors
    if n == 0 and not ns.glyphsMissing then win.notice:Hide() return end
    win.notice.text:SetText(n > 0 and "|cffff7070" .. n .. (n == 1 and " error" or " errors") .. ": show|r" or "|cffffd200Restart the game once|r")
    win.notice:Show()
    win.navScroll:SetPoint("BOTTOMRIGHT", -1, 108)
end

-- An empty window: frame, left column with the logo, title and close button.
local function NewWindow(name, h)
    UpdateAccent()
    local win = CreateFrame("Frame", name, UIParent)
    win:Hide()
    win:SetWidth(936)
    win:SetHeight(h)
    win:SetScale(tonumber(ns.global.scale) or 1)
    win:SetFrameStrata("DIALOG")
    -- Not SetToplevel: each click then lifts the window by all levels inside it,
    -- until everything sits on the highest there is and fills cover their frames.
    win:SetFrameLevel(5)
    win:EnableMouse(true)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if self.Moved then self:Moved() end
    end)
    Box(win, 0.05, 0.054, 0.063, 0.97, 1, 1, 1, 0.1)
    local halo = CreateFrame("Frame", nil, win)
    halo:SetPoint("TOPLEFT", -14, 14)
    halo:SetPoint("BOTTOMRIGHT", 14, -14)
    if not ns.artMissing then
        halo:SetBackdrop({ edgeFile = ART .. "shadow", edgeSize = 14 })
        halo:SetBackdropBorderColor(0, 0, 0, 0.9)
    end
    local glow = Art(win, "BORDER", "glow")
    glow:SetPoint("CENTER", win, "TOPLEFT", NAV_W + 160, 20)
    glow:SetWidth(900); glow:SetHeight(260)
    glow:SetTexCoord(0, 1, 0, 1)
    Tinted(function(r, g, b) glow:SetVertexColor(r, g, b, 0.14) end)
    -- Only the part inside the window: the art is cut off at its top.
    glow:ClearAllPoints()
    glow:SetPoint("TOPLEFT", win, "TOPLEFT", NAV_W, -1)
    glow:SetPoint("TOPRIGHT", win, "TOPRIGHT", -1, -1)
    glow:SetHeight(150)
    glow:SetTexCoord(0, 1, 0.5, 1)
    win.nav = CreateFrame("Frame", nil, win)
    win.nav:SetPoint("TOPLEFT", 1, -1)
    win.nav:SetPoint("BOTTOMLEFT", 1, 1)
    win.nav:SetWidth(NAV_W)
    Surface(win.nav, 0.028, 0.03, 0.036, 0.96)
    local edge = Fill(win.nav, 1, 1, 1, 0.07, "ARTWORK")
    edge:SetWidth(1)
    edge:SetPoint("TOPRIGHT")
    edge:SetPoint("BOTTOMRIGHT")
    local logo = Glyph(win.nav, "logo", 30)
    Tinted(function(r, g, b) logo:SetVertexColor(r, g, b) end)
    logo:SetPoint("TOPLEFT", 16, -18)
    local t = Text(win.nav, "Cooldown Manager", "GameFontNormal")
    t:SetPoint("TOPLEFT", 56, -18)
    t = Text(win.nav, "Conquest of Azeroth", "Section")
    t:SetPoint("TOPLEFT", 56, -35)
    local rule = Fade(win.nav, "ARTWORK", "HORIZONTAL", 1, 1, 1, 0.7, 0)
    Tinted(function(r, g, b) rule:SetGradientAlpha("HORIZONTAL", r, g, b, 0.7, r, g, b, 0) end)
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", 16, -62)
    rule:SetPoint("TOPRIGHT", -1, -62)
    local close = CreateFrame("Button", nil, win)
    close:SetWidth(26); close:SetHeight(26)
    close:SetPoint("TOPRIGHT", -8, -8)
    close.sign = Glyph(close, "close", 14)
    close.sign:SetPoint("CENTER")
    close.sign:SetVertexColor(0.6, 0.6, 0.63)
    close:SetScript("OnEnter", function() close.sign:SetVertexColor(1, 1, 1) end)
    close:SetScript("OnLeave", function() close.sign:SetVertexColor(0.6, 0.6, 0.63) end)
    close:SetScript("OnClick", function() win:Hide() end)
    win.icon = win:CreateTexture(nil, "ARTWORK")
    win.icon:SetWidth(24); win.icon:SetHeight(24)
    win.icon:SetPoint("TOPLEFT", NAV_W + 29, -26)
    local rim = CreateFrame("Frame", nil, win)
    rim:SetPoint("TOPLEFT", win.icon, "TOPLEFT", -8, 8)
    rim:SetPoint("BOTTOMRIGHT", win.icon, "BOTTOMRIGHT", 8, -8)
    rim:SetFrameLevel(max(0, win:GetFrameLevel()))
    Tinted(function(r, g, b) win.icon:SetVertexColor(r, g, b); Box(rim, r, g, b, 0.12, r, g, b, 0.35) end)
    win.title = Text(win, "", "GameFontNormalLarge")
    win.title:SetPoint("TOPLEFT", NAV_W + 74, -19)
    win.about = Text(win, "", "GameFontDisableSmall")
    win.about:SetPoint("TOPLEFT", NAV_W + 74, -45)
    win.rule = Fill(win, 1, 1, 1, 0.08, "ARTWORK")
    win.rule:SetHeight(1)
    win.rule:SetPoint("TOPLEFT", NAV_W + 1, -114)
    win.rule:SetPoint("TOPRIGHT", -1, -114)
    tinsert(UISpecialFrames, name)
    return win
end
ns.UI.NewWindow = NewWindow

local function Build()
    win = NewWindow("CoACDMOptions", 660)
    -- Beside the middle, so that the bars stay in view.
    local at = ns.global.window
    if type(at) == "table" and tonumber(at[1]) and tonumber(at[2]) then
        win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", at[1], at[2])
    else
        win:SetPoint("LEFT", UIParent, "LEFT", 10, 0)
    end
    win.Moved = function(self) ns.global.window = { self:GetLeft(), self:GetTop() } end
    win.navScroll = Scroll(win.nav)
    win.navScroll:SetPoint("TOPLEFT", 0, -68)
    win.navScroll:SetPoint("BOTTOMRIGHT", -1, 78)
    win.navScroll.child:SetWidth(NAV_W)
    win.navScroll.bar:ClearAllPoints()
    win.navScroll.bar:SetPoint("TOPRIGHT", win.navScroll, "TOPRIGHT", -1, 0)
    win.navScroll.bar:SetPoint("BOTTOMRIGHT", win.navScroll, "BOTTOMRIGHT", -1, 0)
    win.navScroll.bar:SetWidth(3)
    win.move = Button(win.nav, "Move the bars", NAV_W - 32, function()
        win:Hide()
        ns.SetLocked(false)
    end)
    win.move:SetHeight(26)
    win.move:SetPoint("BOTTOM", 0, 14)
    win.move:SetOn(true)
    win.notice = Button(win.nav, "", NAV_W - 32, function() if #ns.errors > 0 then ns.ShowErrors() end end)
    win.setup = Button(win.nav, "Setup guide", NAV_W - 32, function() ns.OpenGuide() end)
    win.setup:SetPoint("BOTTOM", win.move, "TOP", 0, 6)
    Tip(win.setup, "Setup guide", "The big choices one after another, with pictures.")
    win.notice:SetPoint("BOTTOM", win.setup, "TOP", 0, 6)
    win.notice:Hide()
    win.notice:SetScript("OnEnter", function(self)
        if #ns.errors > 0 then ShowHint(self, "Something went wrong", "Click to see the text and copy it.")
        else ShowHint(self, "New pictures", "They came with an update while the game was running. Close the game completely and start it again to see them.") end
    end)
    win.notice:SetScript("OnLeave", HideHint)
    win.heads = { Text(win.navScroll.child, "", "Section"), Text(win.navScroll.child, "", "Section") }
    win.head = CreateFrame("Frame", nil, win)
    win.head:SetPoint("TOPLEFT", win, "TOPLEFT", NAV_W + 1, -16)
    win.head:SetPoint("RIGHT", win, "RIGHT", -20, 0)
    win.head:SetHeight(28)
    win.name = Edit(win.head, 200)
    -- Looks like a title until one writes in it.
    win.name.Blur = function() win.name:SetBackdropColor(0, 0, 0, 0); win.name:SetBackdropBorderColor(0, 0, 0, 0) end
    win.name.Blur()
    win.name:SetFont(FONT, 20, "")
    win.name:SetTextColor(1, 1, 1)
    win.name:SetTextInsets(4, 4, 0, 0)
    win.name:SetHeight(27)
    win.name:SetPoint("LEFT", 69, 0)
    win.name:SetMaxLetters(24)
    local function Rename()
        local n = strtrim(win.name:GetText() or "")
        if n ~= "" and n ~= Bar().name then Bar().name = n; RefreshNav(); Style() end
    end
    win.name:SetScript("OnEditFocusLost", function() win.name.Blur() end)
    win.name:SetScript("OnEnterPressed", function(self) Rename(); self:ClearFocus() end)
    win.name:SetScript("OnEscapePressed", function(self) self:SetText(Bar().name); self:ClearFocus() end)
    Tip(win.name, "Name of the bar", "Click to change it, Enter to save.")
    win.enabled = Switch(win.head, "Enabled", function(v) Bar().enabled = v; Style(); Refresh() end)
    win.enabled:SetPoint("TOPRIGHT", -146, -61)
    win.preview = Switch(win.head, "Preview", function(v) preview = v; Refresh() end)
    win.preview:SetPoint("TOPRIGHT", -52, -61)
    Tip(win.preview, "Preview", "Shows all icons of this bar while the window is open.")
    win.icons = Button(win.head, "Icons", 62, function() ns.SetBarStyle(Bar(), "icon"); Style(); Refresh() end)
    win.icons:SetPoint("RIGHT", -194, 0)
    win.timers = Button(win.head, "Timer bars", 78, function() ns.SetBarStyle(Bar(), "bar"); Style(); Refresh() end)
    win.timers:SetPoint("LEFT", win.icons, "RIGHT", -1, 0)
    win.more = Button(win.head, "More", 60, function(self) MoreMenu(self) end)
    win.more:SetPoint("RIGHT", -40, 0)
    win.subs = {}
    local x = NAV_W + 21
    for i, s in ipairs(SUBS) do
        local b = Tab(s, function() Unfocus(); sub = s; selected = nil; Refresh() end)
        b.sub = s
        b:SetPoint("TOPLEFT", win, "TOPLEFT", x, -84)
        x = x + b:GetWidth() + 2
        win.subs[i] = b
    end
    win.body = CreateFrame("Frame", nil, win)
    win.body:SetPoint("TOPLEFT", win, "TOPLEFT", NAV_W + 1, -115)
    win.body:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -4, 4)
    win:SetScript("OnHide", function()
        HideHint()
        win:SetAlpha(1)
        if menu then menu.catch:Hide() end
        if dragIcon then dragIcon:Hide() end
        SetPreview()
    end)
    ns.window, ns.pages, ns.navRows, ns.spellsPage, ns.iconPages, ns.folded = win, pages, navRows, spells, iconPages, folded
end

-- key: a bar, "reminders", "pulse" (the flash's mover) or nothing.
function ns.OpenOptions(key)
    if ns.guide then ns.guide:Hide() end
    if not win then Build() end
    if key == "pulse" then view = "alerts"
    elseif key == "reminders" then view = "reminders"
    elseif key and ns.db.bars[key] then
        view = "bar"
        if cur ~= key then cur, selected = key, nil end
        if not ns.db.locked then sub = "Layout" end
    end
    win:Show()
    ns.ShowErrorCount()
    Refresh()
end
function ns.ToggleOptions()
    if win and win:IsShown() then win:Hide() else ns.OpenOptions() end
end
-- Shows positions changed by dragging.
function ns.PositionChanged(key)
    if win and win:IsShown() and view == "bar" and sub == "Layout" and key == cur then GetPage():Sync() end
end
ns.On("LISTS", function() Refresh() end)
ns.On("PROFILE", function() Refresh() end)

--------------------------------------------------------------------------------
--  Minimap button and the entry in the interface options
--------------------------------------------------------------------------------
local mini
local function PlaceMini()
    local a = math.rad(ns.global.minimapAngle)
    mini:ClearAllPoints()
    mini:SetPoint("CENTER", Minimap, "CENTER", 80 * math.cos(a), 80 * math.sin(a))
end
function ns.UpdateMinimap()
    if not ns.global.minimap then if mini then mini:Hide() end return end
    if not mini then
        mini = CreateFrame("Button", "CoACDMMinimapButton", Minimap)
        mini:SetWidth(31)
        mini:SetHeight(31)
        mini:SetFrameStrata("MEDIUM")
        mini:SetFrameLevel(8)
        mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
        local icon = mini:CreateTexture(nil, "BACKGROUND")
        icon:SetTexture("Interface\\Icons\\INV_Misc_PocketWatch_01")
        icon:SetWidth(20)
        icon:SetHeight(20)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetPoint("TOPLEFT", 7, -5)
        mini.icon = icon
        local ring = mini:CreateTexture(nil, "OVERLAY")
        ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
        ring:SetWidth(53)
        ring:SetHeight(53)
        ring:SetPoint("TOPLEFT")
        mini:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        mini:RegisterForDrag("LeftButton")
        mini:SetScript("OnClick", function(_, btn)
            if btn == "RightButton" then ns.SetLocked(not ns.db.locked) else ns.ToggleOptions() end
        end)
        mini:SetScript("OnDragStart", function(self)
            self:SetScript("OnUpdate", function()
                local x, y = GetCursorPosition()
                local s = Minimap:GetEffectiveScale()
                local mx, my = Minimap:GetCenter()
                ns.global.minimapAngle = math.deg(math.atan2(y / s - my, x / s - mx))
                PlaceMini()
            end)
        end)
        mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
        mini:SetScript("OnEnter", function(self)
            ShowHint(self, "Cooldown Manager", "Click: options\nRight-click: move the bars", true)
        end)
        mini:SetScript("OnLeave", HideHint)
    end
    PlaceMini()
    mini:Show()
end
ns.On("READY", function()
    ns.UpdateMinimap()
    local f = CreateFrame("Frame", nil, UIParent)
    f.name = "CoA Cooldown Manager"
    f:Hide()
    local b = Button(f, "Open the options", 160, function()
        if InterfaceOptionsFrame then InterfaceOptionsFrame:Hide() end
        ns.OpenOptions()
    end)
    b:SetPoint("TOPLEFT", 16, -16)
    if InterfaceOptions_AddCategory then InterfaceOptions_AddCategory(f) end
end)
