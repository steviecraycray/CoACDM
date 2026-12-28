-- CoA Cooldown Manager: the setup guide (/ccdm setup). One step for each of the
-- big choices, with pictures drawn by the code of the real bars. Every choice is
-- on the screen at once; "Undo all" brings back what was there before.
local _, ns = ...

local floor, max, min = math.floor, math.max, math.min
local UI = ns.UI
local W = 690                -- width of the contents, as on the pages of the options
local VIEW_H = 190           -- height of the large picture
local CELL, COLS = 38, 18

local guide                  -- the window
local at = 1                 -- the step shown
local state                  -- { profile, base, lists, met, preset, style, over = { [item] = value } }
local STEPS

--------------------------------------------------------------------------------
--  What can be chosen. The profile is put together anew after each choice: the
--  settings from the start, then the layout, the style and the single items in
--  this order. An item of a group goes when a new layout or style is chosen.
--------------------------------------------------------------------------------
local ITEMS, ITEM = {}, {}
local function Item(key, group, get, set)
    ITEM[key] = { key = key, group = group, get = get, set = set }
    ITEMS[#ITEMS + 1] = ITEM[key]
end
local function Each(p, fn) for id, b in pairs(p.bars) do fn(b, id) end end

Item("glue", "layout", function(p) return p.glue end, function(p, v) if p.glue ~= v then ns.SetGlue(p, v) end end)
Item("buffs", "layout", function(p) return p.bars.buffs.style end, function(p, v) ns.SetBarStyle(p.bars.buffs, v) end)
Item("scale", "layout", function() return 100 end, function(p, v)
    Each(p, function(b)
        b.size, b.barWidth = max(3, floor(b.size * v / 100 + 0.5)), floor(b.barWidth * v / 100 + 0.5)
    end)
end)
Item("keys", "layout", function(p) return p.bars.essential.keys end, function(p, v)
    Each(p, function(b) if b.kind == "cooldown" then b.keys = v end end)
end)
Item("vis", nil, function(p) return p.bars.essential.vis end, function(p, v) Each(p, function(b) b.vis = v end) end)
Item("font", nil, function(p) return p.font end, function(p, v) p.font = v end)
Item("frame", "style", function(p) return p.borderColor end, function(p, v)
    p.borderColor = ns.Copy(v)
    Each(p, function(b) if b.borderStyle ~= "" then b.borderColor = ns.Copy(v) end end)
end)
Item("fill", "style", function(p) return p.bars.buffs.barColor end, function(p, v)
    Each(p, function(b) if b.kind ~= "power" then b.barColor, b.gradient = ns.Copy(v), false end end)
end)
Item("numbers", "style", function(p) return p.timerColor end, function(p, v) p.timerColor = ns.Copy(v) end)
Item("ui", nil, function(p) return p.uiColor end, function(p, v) p.uiColor = ns.Copy(v) end)
Item("autoAdd", nil, function(p) return p.autoAdd end, function(p, v) p.autoAdd = v end)
Item("hideClient", nil, function(p) return p.hideClient end, function(p, v) p.hideClient = v end)
for _, id in ipairs({ "buffs", "debuffs", "power", "class", "spec", "guardians" }) do
    Item("show" .. id, nil, function(p) return p.bars[id].enabled end, function(p, v) p.bars[id].enabled = v end)
end
for _, k in ipairs({ "enabled", "group", "single", "weapon", "food", "flask", "pet", "combat" }) do
    Item("rem" .. k, nil, function(p) return p.reminders[k] end, function(p, v) p.reminders[k] = v end)
end

-- preset, style: as chosen, or others for a picture of what they would do.
local function Compose(preset, style)
    local p = ns.Copy(state.base)
    if preset then p = ns.PresetResult(preset.data, p) end
    if style then p = ns.StyledProfile(style, p) end
    for _, it in ipairs(ITEMS) do
        local v = state.over[it.key]
        if v ~= nil and not (it.group == "layout" and preset ~= state.preset) and not (it.group == "style" and style ~= state.style) then it.set(p, v) end
    end
    return p
end
local function Apply()
    CoACDMDB.profiles[state.profile] = Compose(state.preset, state.style)
    ns.ApplyProfile(true)
end
local function Drop(group)
    for _, it in ipairs(ITEMS) do if it.group == group then state.over[it.key] = nil end end
end

-- Whether the character knows too little for a picture of its bars.
local function Sample()
    local n, all = 0, 0
    for _, bar in ipairs({ "essential", "utility" }) do
        for _, e in ipairs((ns.GetList(bar))) do all = all + 1; if ns.EntryUsable(e) then n = n + 1 end end
    end
    return n < min(4, all)
end

--------------------------------------------------------------------------------
--  Pictures, one per frame
--------------------------------------------------------------------------------
local waiting, painter, dirty = {}, nil, false
local function Queue(fn) waiting[#waiting + 1] = fn; painter:Show() end
local function Paint()
    if dirty then dirty = false; Apply() return end
    local fn = table.remove(waiting, 1)
    if fn then fn() else painter:Hide() end
end
local function Set(key, v)
    state.over[key] = v
    dirty = true
    painter:Show()
end
local function Get(key)
    return function()
        local v = state.over[key]
        if v == nil then v = ITEM[key].get(ns.db) end
        return v
    end
end
local function Put(key) return function(v) Set(key, v) end end

local LIMIT = { all = 8, buffs = 4, debuffs = 3, guardians = 2 }
local function Figure(root)
    if root.figure then return end
    root.figure = root:CreateTexture(nil, "BACKGROUND")
    root.figure:SetTexture(1, 1, 1, 0.07)
    root.figure:SetWidth(30); root.figure:SetHeight(100)
    root.figure:SetPoint("CENTER")
end
-- The reminders as they would stand on the screen.
local function DrawReminders()
    local v, r, list = guide.view, ns.db.reminders, {}
    local function Add(icon, text) list[#list + 1] = { icon, text } end
    if r.enabled then
        local group, single
        for _, line in ipairs(ns.ClassLines()) do
            local e = line[1][1]
            local icon = select(2, ns.SpellInfo(line[1][2])) or "Interface\\Icons\\INV_Misc_QuestionMark"
            if line.on and #list < 2 then Add(icon, e) end
            if line.group then group = group or icon; single = single or icon end
        end
        if r.group and group then Add(group, "3 missing") end
        if r.group and r.single and single then
            Add(single, "2 missing:\n" .. (UnitName("player") or "") .. "\n" .. (UnitName("party1") or "Somebody else"))
        end
        if r.pet and ns.PetSpell() then Add("Interface\\Icons\\Ability_Hunter_BeastCall", "Pet") end
        if r.food then Add("Interface\\Icons\\INV_Misc_Food_15", "Food") end
        if r.flask then Add("Interface\\Icons\\INV_Alchemy_EndlessFlask_06", "Flask") end
    end
    v.rem = v.rem or {}
    for i = 1, max(#list, #v.rem) do
        local c, d = v.rem[i], list[i]
        if d and not c then
            c = CreateFrame("Frame", nil, v)
            c:SetWidth(40); c:SetHeight(40)
            c.bg = UI.Fill(c, 0, 0, 0, 1)
            c.bg:SetAllPoints()
            c.tex = c:CreateTexture(nil, "ARTWORK")
            c.tex:SetPoint("TOPLEFT", 1, -1)
            c.tex:SetPoint("BOTTOMRIGHT", -1, 1)
            c.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            c.text = c:CreateFontString(nil, "OVERLAY")
            c.text:SetPoint("TOP", c, "BOTTOM", 0, -3)
            c.text:SetWidth(92)
            v.rem[i] = c
        end
        if d then
            ns.Font(c.text, 10)
            c.tex:SetTexture(d[1])
            c.text:SetText(r.labels and d[2] or "")
            c:ClearAllPoints()
            c:SetPoint("CENTER", (i - (#list + 1) / 2) * 96, 18)
            c:Show()
        elseif c then c:Hide() end
    end
    v.none:SetText(#list == 0 and "No reminders." or "")
end
local function DrawView()
    local v, step = guide.view, STEPS[at]
    for _, c in ipairs(v.rem or {}) do c:Hide() end
    v.none:SetText("")
    if v.stage then v.stage:Hide() end
    if step.view == "reminders" then DrawReminders() return end
    local root = ns.DrawStage(v, ns.Copy(ns.db), { w = W, h = VIEW_H, figure = true, limit = step.key == "spells" and { all = 14, buffs = 3, debuffs = 3, guardians = 2 } or LIMIT, sample = Sample() })
    Figure(root)
    root:Show()
    if not ns.SpecData() and #ns.GetList("essential") + #ns.GetList("utility") == 0 then v.none:SetText("The pictures fill up once your spec is known. You can name it in the first step.") end
end

--------------------------------------------------------------------------------
--  Cards: a picture, a name, a click
--------------------------------------------------------------------------------
-- list(): { name, chosen, click, draw(view, w, h) } each. Cards are made once and
-- filled anew.
local function Cards(p, cols, ph, list)
    local box, cards = CreateFrame("Frame", nil, p.frame), {}
    local gap = 10
    local w, h = floor((W - (cols - 1) * gap) / cols), ph + 27
    box:SetWidth(W)
    box:SetHeight(10)
    p:Full(box, function() return math.ceil(#list() / cols) * (h + gap) end)
    p:Add(box, function()
        local l = list()
        for i, d in ipairs(l) do
            local c = cards[i]
            if not c then
                c = CreateFrame("Button", nil, box)
                c:SetWidth(w); c:SetHeight(h)
                c:SetPoint("TOPLEFT", (i - 1) % cols * (w + gap), -floor((i - 1) / cols) * (h + gap))
                c.view = CreateFrame("Frame", nil, c)
                c.view:SetPoint("TOPLEFT", 1, -1)
                c.view:SetWidth(w - 2); c.view:SetHeight(ph)
                UI.Fade(c.view, "BACKGROUND", "VERTICAL", 0.22, 0.25, 0.27, 1, 0.55):SetAllPoints()
                c.name = UI.Text(c, "")
                c.name:SetPoint("BOTTOMLEFT", 9, 7)
                c.name:SetWidth(w - 30); c.name:SetHeight(13)
                c.sign = UI.Glyph(c, "check", 12)
                c.sign:SetPoint("BOTTOMRIGHT", -8, 7)
                UI.Hover(c)
                c.Rim = function(_, over)
                    local a = UI.accent
                    if c.d.chosen or over then UI.Box(c, 0.1, 0.105, 0.12, 0.9, a[1], a[2], a[3], c.d.chosen and 1 or 0.6)
                    else UI.Box(c, 0.1, 0.105, 0.12, 0.9, 1, 1, 1, 0.12) end
                end
                c:SetScript("OnEnter", function() c:Rim(true); if c.d.text then UI.ShowHint(c, c.d.name, c.d.text) end end)
                c:SetScript("OnLeave", function() c:Rim(); UI.HideHint() end)
                c:SetScript("OnClick", function() c.d.click(); dirty = true; painter:Show() end)
                cards[i] = c
            end
            c.d = d
            c.name:SetText(d.name)
            c.name:SetTextColor(d.chosen and 1 or 0.78, d.chosen and 1 or 0.78, d.chosen and 1 or 0.8)
            c.sign:SetVertexColor(UI.accent[1], UI.accent[2], UI.accent[3])
            if d.chosen then c.sign:Show() else c.sign:Hide() end
            c:Rim()
            c:Show()
            Queue(function() d.draw(c.view, w - 2, ph) end)
        end
        for i = #l + 1, #cards do cards[i]:Hide() end
    end)
    p.cards = cards
end

--------------------------------------------------------------------------------
--  Spells to switch on and off
--------------------------------------------------------------------------------
local function On(bar, e) return ns.IndexOf((ns.GetList(bar)), e) end
-- What is recommended for a bar and what else is on it, in a steady order.
local function Offer(bar, other)
    local out, has = {}, {}
    local function Take(e)
        if not has[e] and not (other and On(other, e)) then has[e] = true; out[#out + 1] = e end
    end
    for _, e in ipairs(ns.Recommended(bar)) do Take(e) end
    for _, e in ipairs((ns.GetList(bar))) do Take(e) end
    return out
end
-- Right behind the one that stands before it here.
local function Place(bar, offer, i)
    for k = i - 1, 1, -1 do
        local n = On(bar, offer[k])
        if n then return n + 1 end
    end
    return 1
end
local function Toggle(bar, offer, i)
    local e = offer[i]
    if On(bar, e) then ns.RemoveEntry(bar, e) else ns.AddEntry(bar, e, Place(bar, offer, i)) end
end
-- offer(): entries. click(entry, i, offer, button).
local function Grid(p, offer, isOn, click, hint)
    local box, cells = CreateFrame("Frame", nil, p.frame), {}
    box:SetWidth(W)
    box:SetHeight(10)
    box.none = UI.Text(box, "Nothing here for this spec.", "GameFontDisableSmall")
    box.none:SetPoint("TOPLEFT", 2, -6)
    p:Full(box, function() return max(1, math.ceil(box.n / COLS)) * CELL + 2 end)
    p:Add(box, function()
        local l = offer()
        box.n = #l
        if #l == 0 then box.none:Show() else box.none:Hide() end
        for i, e in ipairs(l) do
            local c = cells[i]
            if not c then
                c = CreateFrame("Button", nil, box)
                c:SetWidth(34); c:SetHeight(34)
                c:SetPoint("TOPLEFT", 3 + (i - 1) % COLS * CELL, -3 - floor((i - 1) / COLS) * CELL)
                c.rim = UI.Fill(c, 0, 0, 0, 1)
                c.rim:SetPoint("TOPLEFT", -2, 2)
                c.rim:SetPoint("BOTTOMRIGHT", 2, -2)
                c.tex = c:CreateTexture(nil, "ARTWORK")
                c.tex:SetAllPoints()
                c.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                c:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square")
                c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                c:SetScript("OnClick", function(_, btn) GameTooltip:Hide(); click(c.e, c.i, c.l, btn) end)
                c:SetScript("OnEnter", function()
                    local a = UI.accent
                    GameTooltip:SetOwner(c, "ANCHOR_RIGHT")
                    ns.EntryTooltip(c.e)
                    if c.later then GameTooltip:AddLine("You do not know it yet. It appears on the bar once you do.", 1, 0.6, 0.3, true) end
                    for _, t in ipairs(hint(c.on)) do GameTooltip:AddLine(t, a[1], a[2], a[3]) end
                    GameTooltip:Show()
                end)
                c:SetScript("OnLeave", function() GameTooltip:Hide() end)
                cells[i] = c
            end
            c.e, c.i, c.l, c.on = e, i, l, isOn(e) and true or false
            c.later = p.later and not ns.EntryUsable(e)
            c.tex:SetTexture((select(2, ns.EntryInfo(e))))
            c.tex:SetDesaturated((c.later or not c.on) and 1 or nil)
            c.tex:SetAlpha(c.on and (c.later and 0.6 or 1) or 0.25)
            local a = UI.accent
            if c.on then c.rim:SetTexture(a[1], a[2], a[3], c.later and 0.45 or 1) else c.rim:SetTexture(0, 0, 0, 1) end
            c:Show()
        end
        for i = #l + 1, #cells do cells[i]:Hide() end
    end)
    return cells
end

--------------------------------------------------------------------------------
--  Steps
--------------------------------------------------------------------------------
local FRESH, NOW = "\1fresh", "\1now"
local function Restart(v)
    local p = v == FRESH and ns.PresetProfile({}) or v == NOW and state.first or CoACDMDB.profiles[v]
    if not p then return end
    state.from, state.base, state.preset, state.style, state.over = v, ns.Copy(p), nil, nil, {}
    dirty = true
    painter:Show()
end
local function BuildStart(p)
    p:Note("Your bars change while you choose, and the picture above shows them. Nothing is final: every setting stays open under /ccdm, and \"Undo all\" brings back what you have now.", 44)
    p:Header("This character")
    p:Drop("Your spec", function()
        local l = { { "", "as detected" .. (ns.spec and " (" .. ns.spec .. ")" or "") } }
        local names = {}
        for n in pairs(ns.Specs[ns.class] or {}) do names[#names + 1] = n end
        table.sort(names)
        for _, n in ipairs(names) do l[#l + 1] = { n, n } end
        return l
    end, function() return ns.char.specOverride[ns.specKey or 0] or "" end, ns.SetSpec)
    p:Drop("Start with", function()
        local l = { { NOW, "the settings in use" }, { FRESH, "a clean start" } }
        for _, n in ipairs(ns.ProfileNames()) do if n ~= state.profile then l[#l + 1] = { n, "a copy of " .. n } end end
        return l
    end, function() return state.from end, Restart)
    p:Note("Every character keeps its own settings. To begin like another one of yours, take a copy of it: later changes stay apart.", 30)
end

local function Same(a, b) return a and b and a.data == b.data end
local function BuildLayout(p)
    Cards(p, 5, 92, function()
        local l = { { name = "Keep as it is", chosen = not state.preset, text = "Sizes and places stay as they are.", data = nil } }
        local own = {}
        for n in pairs(CoACDMDB.presets) do own[#own + 1] = n end
        table.sort(own)
        for _, d in ipairs(ns.PRESETS) do l[#l + 1] = { name = d.name, text = d.text, preset = d } end
        for _, n in ipairs(own) do l[#l + 1] = { name = n, text = "Your own. " .. ns.Summary(CoACDMDB.presets[n]), preset = { data = CoACDMDB.presets[n] } } end
        for _, c in ipairs(l) do
            local pr = c.preset
            if pr then c.chosen = Same(state.preset, pr) end
            c.click = function() state.preset, state.style = pr, nil; Drop("layout"); Drop("style") end
            c.draw = function(v, w, h)
                -- the chosen one as it is, the others as they would be
                local prof = c.chosen and ns.Copy(ns.db) or Compose(pr, nil)
                Figure(ns.DrawStage(v, prof, { w = w, h = h, figure = true, limit = LIMIT, sample = Sample() }))
            end
        end
        return l
    end)
end
local function BuildStyle(p)
    Cards(p, 5, 92, function()
        local l = { { name = "From the layout", text = "The look the layout came with." } }
        for _, s in ipairs(ns.STYLES) do l[#l + 1] = { name = s.name, text = s.text, style = s } end
        for _, c in ipairs(l) do
            local s = c.style
            c.chosen = state.style == s
            c.click = function() state.style = s; Drop("style") end
            c.draw = function(v, w, h)
                local prof, o = UI.StyleSample(c.chosen and ns.Copy(ns.db) or Compose(state.preset, s), w, h)
                o.sample = Sample()
                ns.DrawStage(v, prof, o)
            end
        end
        return l
    end)
end
local function BuildDetails(p)
    p:Header("Layout")
    p:Check("One solid block", Get("glue"), Put("glue"), "Bars on top of each other share the least gap, their width and one shadow. Off: each bar stands for itself.")
    p:Slider("Size of all bars (%)", 60, 160, 5, Get("scale"), Put("scale"))
    p:Drop("Buffs as", { { "bar", "timer bars" }, { "icon", "icons" } }, Get("buffs"), Put("buffs"))
    p:Drop("Show the bars", { { "always", "always" }, { "combat", "only in combat" }, { "target", "in combat or with a target" } }, Get("vis"), Put("vis"))
    p:Header("Colours: your own, or the one of your class")
    p:Color("Frames", Get("frame"), Put("frame"))
    p:Color("Timer bars and resources", Get("fill"), Put("fill"))
    p:Color("Countdown", Get("numbers"), Put("numbers"))
    p:Color("This window and /ccdm", Get("ui"), Put("ui"))
    p:Header("Texts")
    p:Drop("Font", function()
        local l = {}
        for _, n in ipairs(ns.MediaList("font")) do l[#l + 1] = { n, n } end
        return l
    end, Get("font"), Put("font"), "font")
    p:Check("Key bindings on the icons", Get("keys"), Put("keys"))
end

local function BuildSpells(p)
    p.later = true
    local function Row(bar, other, title)
        p:Header(title)
        Grid(p, function() return Offer(bar, other) end, function(e) return On(bar, e) end, function(e, i, l, btn)
            if btn == "RightButton" then ns.AddEntry(other, e) else Toggle(bar, l, i) end
        end, function(on) return { on and "Click: take it off" or "Click: put it on", "Right-click: move it to " .. ns.db.bars[other].name } end)
    end
    p:Note("Recommended for your spec: what its players press in the public boss logs of coac-logs.org, and the other cooldowns of its talent tree. Bright = on the bar, dimmed = left out.", 34)
    Row("essential", "utility", "Essential: short cooldowns")
    Row("utility", "essential", "Utility: long cooldowns")
    p:Header("New spells")
    p:Check("Add new spells of my spec automatically", Get("autoAdd"), function(v) state.over.autoAdd = v; ns.SetAutoAdd(v) end,
        "Recommended spells go on their bar as soon as you learn them. One you took off stays off.")
    p:Header("Also possible: spells of the whole class, racials, trinkets")
    Grid(p, function()
        local out = {}
        for _, s in ipairs({ "slot:13", "slot:14" }) do if ns.EntryUsable(s) then out[#out + 1] = s end end
        local has = {}
        for _, bar in ipairs({ "essential", "utility" }) do for _, e in ipairs(ns.Recommended(bar)) do has[e] = true end end
        for _, id in ipairs(ns.db.order) do
            if ns.db.bars[id].kind == "cooldown" then for _, e in ipairs((ns.GetList(id))) do has[e] = true end end
        end
        for i = #out, 1, -1 do if has[out[i]] then table.remove(out, i) end end
        for _, e in ipairs(ns.knownOrder) do
            if not has[e] and #out < 3 * COLS and ns.BaseCooldown(e) >= 3 then out[#out + 1] = e end
        end
        return out
    end, function() return false end, function(e, _, _, btn) ns.AddEntry(btn == "RightButton" and "essential" or "utility", e) end,
        function() return { "Click: put it on " .. ns.db.bars.utility.name, "Right-click: put it on " .. ns.db.bars.essential.name } end)
end
local function BuildBuffs(p)
    local function Row(bar, title)
        p:Header(title)
        p:Check("Show this bar", Get("show" .. bar), Put("show" .. bar))
        p:Line()
        Grid(p, function() return Offer(bar) end, function(e) return On(bar, e) end, function(_, i, l) Toggle(bar, l, i) end,
            function(on) return { on and "Click: take it off" or "Click: put it on" } end)
    end
    Row("buffs", "Buffs and procs")
    Row("debuffs", "Your effects on the target")
    p:Header("Resources and summons")
    p:Check("Power (mana, energy, rage)", Get("showpower"), Put("showpower"))
    p:Check("Class resource", Get("showclass"), Put("showclass"), "Stacks your class builds and spends.", function() return ns.TrackFor("class") end)
    p:Check("Spec tracker", Get("showspec"), Put("showspec"), "Stacks of your spec.", function() return ns.TrackFor("spec") end)
    p:Check("Summons", Get("showguardians"), Put("showguardians"), "Everything that fights for you, and how long.")
    p:Check("Hide the game's own class resource", Get("hideClient"), Put("hideClient"), "While one of the bars shows the same.")
end
local function BuildReminders(p)
    local function C(text, k, tip, when) p:Check(text, Get("rem" .. k), Put("rem" .. k), tip, when) end
    local function Any() return Get("remenabled")() end
    local function Group() return Any() and Get("remgroup")() end
    p:Header("Remind me of")
    C("Missing buffs at all", "enabled", "Icons to click, outside of combat.")
    C("Group members without my buff", "group", nil, Any)
    C("Also buffs for one player at a time", "single", "With the names. Each click buffs the next one.", Group)
    C("Weapon enchant spells", "weapon", nil, Any)
    C("Food buff in raids", "food", nil, Any)
    C("Flask / elixir in raids", "flask", nil, Any)
    C("Missing pet", "pet", nil, function() return Any() and ns.PetSpell() end)
    C("Also in combat", "combat", "Shown but not clickable: the client forbids that in combat.", Any)
end
local function BuildDone(p)
    p:Note("Your bars are ready. They stand on the screen the way the picture shows them.", 30)
    p:Header("What next")
    p:Button("Move the bars", 160, function() guide:Hide(); ns.SetLocked(false) end)
    p:Button("Open all options", 160, function() guide:Hide(); ns.OpenOptions() end)
    p:Header("Good to know")
    p:Note("/ccdm opens the options, a right-click on the minimap button moves the bars.\n"
        .. "/ccdm setup opens this guide again.\n"
        .. "Under Styles and presets you can save this look and use it on your other characters.\n"
        .. "Under Profiles you can copy the settings of another character or share yours.", 76)
end

STEPS = {
    { key = "start", nav = "Start", icon = "logo", title = "Welcome", about = "Set up your bars in a few steps. Skip whatever you like.", build = BuildStart },
    { key = "layout", nav = "Layout", icon = "presets", title = "Layout", about = "Where everything stands, and how large.", build = BuildLayout },
    { key = "style", nav = "Style", icon = "appearance", title = "Style", about = "The look of icons and bars.", build = BuildStyle },
    { key = "details", nav = "Details", icon = "general", title = "Details", about = "Block, sizes, colours and texts.", build = BuildDetails },
    { key = "spells", nav = "Spells", icon = "cooldown", title = "Spells", about = "What stands on Essential and Utility.", build = BuildSpells },
    { key = "buffs", nav = "Buffs and resources", icon = "buff", title = "Buffs and resources", about = "What else is tracked.", build = BuildBuffs },
    { key = "reminders", nav = "Reminders", icon = "reminders", title = "Reminders", about = "What to tell you before the pull.", build = BuildReminders, view = "reminders" },
    { key = "done", nav = "Done", icon = "check", title = "Done", about = "Have fun.", build = BuildDone },
}

--------------------------------------------------------------------------------
--  Window
--------------------------------------------------------------------------------
local function Refresh()
    if not guide or not guide:IsShown() then return end
    local step, a = STEPS[at], UI.accent
    wipe(waiting)
    for i, r in ipairs(guide.rows) do
        r.on = i == at
        if r.on then r.bg:SetGradientAlpha("HORIZONTAL", a[1], a[2], a[3], 0.32, a[1], a[2], a[3], 0) else r.bg:SetGradientAlpha("HORIZONTAL", 1, 1, 1, 0, 1, 1, 1, 0) end
        r.mark:SetTexture(a[1], a[2], a[3], r.on and 1 or 0)
        local v = r.on and 1 or 0.66
        r.text:SetTextColor(v, v, v)
        if r.on or i < at then r.icon:SetVertexColor(a[1], a[2], a[3], r.on and 1 or 0.6) else r.icon:SetVertexColor(v, v, v, 1) end
    end
    guide.title:SetText(step.title)
    guide.about:SetText(step.about)
    guide.SetIcon(step.icon)
    guide.back:SetAlpha(at > 1 and 1 or 0.35)
    guide.next:SetLabel(at < #STEPS and "Next" or "Finish")
    guide.count:SetText(at .. " / " .. #STEPS)
    for i, s in ipairs(STEPS) do if s.page and i ~= at then s.page.root:Hide() end end
    if not step.page then
        local p = UI.NewPage(guide.body)
        p.key, p.onChange, step.page = "guide " .. step.key, Refresh, p
        local ok, err = pcall(step.build, p)
        if not ok then ns.Fail("the guide, " .. step.key, err) end
    end
    step.page.root:Show()
    Queue(DrawView)
    step.page:Sync()
end
local function Go(i)
    UI.Unfocus()
    UI.HideHint()
    at = max(1, min(#STEPS, i))
    Refresh()
end
local function Begin()
    local key = ns.specKey or 0
    state = { profile = ns.profile, base = ns.Copy(ns.db), first = ns.Copy(ns.db), key = key, lists = ns.Copy(ns.char.lists[key]) or false,
        met = ns.Copy(ns.char.met[key]) or false, spec = ns.char.specOverride[key] or false, from = NOW, over = {} }
end
local function UndoAll()
    local s = state
    dirty = false
    ns.char.lists[s.key], ns.char.met[s.key], ns.char.specOverride[s.key] = s.lists or nil, s.met or nil, s.spec or nil
    CoACDMDB.profiles[s.profile] = ns.Copy(s.first)
    ns.UpdateSpec()
    ns.ApplyProfile(true)
    ns.Refresh(true)
    Begin()
    Go(1)
end

local function Build()
    guide = UI.NewWindow("CoACDMGuide", 690)
    ns.guide = guide
    guide:SetPoint("CENTER", 0, 30)
    local N = UI.NAV_W
    guide.rule:SetPoint("TOPLEFT", N + 1, -76)
    guide.rule:SetPoint("TOPRIGHT", -1, -76)
    guide.SetIcon = function(name) UI.SetGlyph(guide.icon, name) end
    painter = CreateFrame("Frame", nil, guide)
    painter:Hide()
    painter:SetScript("OnUpdate", Paint)
    local head = UI.Text(guide.nav, "SETUP GUIDE", "Section")
    head:SetPoint("TOPLEFT", 16, -79)
    guide.rows = {}
    for i, s in ipairs(STEPS) do
        local r = CreateFrame("Button", nil, guide.nav)
        r:SetWidth(N); r:SetHeight(32)
        r:SetPoint("TOPLEFT", 0, -98 - (i - 1) * 32)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        r.bg:SetAllPoints()
        r.mark = UI.Fill(r, 1, 1, 1, 1, "ARTWORK")
        r.mark:SetWidth(3)
        r.mark:SetPoint("TOPLEFT")
        r.mark:SetPoint("BOTTOMLEFT")
        r.icon = UI.Glyph(r, s.icon, 16)
        r.icon:SetPoint("LEFT", 17, 0)
        r.text = UI.Text(r, s.nav, "GameFontNormal")
        r.text:SetPoint("LEFT", 42, 0)
        UI.Hover(r, 0.04)
        r:SetScript("OnClick", function() Go(i) end)
        guide.rows[i] = r
    end
    guide.undo = UI.ConfirmButton(guide.nav, "Undo all", N - 32, UndoAll)
    guide.undo:SetPoint("BOTTOM", 0, 14)
    UI.Tip(guide.undo, "Undo all", "Back to what you had before you opened the guide.")
    guide.view = CreateFrame("Frame", nil, guide)
    guide.view:SetPoint("TOPLEFT", N + 21, -88)
    guide.view:SetWidth(W); guide.view:SetHeight(VIEW_H)
    UI.Fade(guide.view, "BACKGROUND", "VERTICAL", 0.22, 0.25, 0.27, 1, 0.55):SetAllPoints()
    guide.view.none = UI.Text(guide.view, "", "GameFontDisableSmall")
    guide.view.none:SetPoint("BOTTOM", 0, 8)
    guide.body = CreateFrame("Frame", nil, guide)
    guide.body:SetPoint("TOPLEFT", N + 1, -88 - VIEW_H)
    guide.body:SetPoint("BOTTOMRIGHT", -4, 50)
    local line = UI.Fill(guide, 1, 1, 1, 0.08, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", N + 1, 48)
    line:SetPoint("BOTTOMRIGHT", -1, 48)
    guide.next = UI.Button(guide, "Next", 110, function() if at < #STEPS then Go(at + 1) else guide:Hide() end end)
    guide.next:SetPoint("BOTTOMRIGHT", -21, 12)
    guide.next:SetOn(true)
    guide.back = UI.Button(guide, "Back", 80, function() Go(at - 1) end)
    guide.back:SetPoint("RIGHT", guide.next, "LEFT", -8, 0)
    guide.count = UI.Text(guide, "", "GameFontDisableSmall")
    guide.count:SetPoint("BOTTOMLEFT", N + 22, 18)
    guide:SetScript("OnHide", function()
        UI.HideHint()
        if UI.CloseMenu then UI.CloseMenu() end
        GameTooltip:Hide()
        if not state then return end
        if dirty then dirty = false; Apply() end
        -- "Undo last change" under Styles and presets takes the guide back.
        ns.undo = { profile = state.profile, data = state.first }
        if not ns.char.guided then
            ns.char.guided = true
            ns.Print("/ccdm opens the options, /ccdm setup this guide again.")
        end
        state = nil
        wipe(waiting)
    end)
end

function ns.OpenGuide()
    if not guide then Build() end
    if guide:IsShown() then return end
    if ns.window then ns.window:Hide() end
    if not ns.db.locked then ns.SetLocked(true) end
    guide:SetScale(tonumber(ns.global.scale) or 1)
    Begin()
    guide:Show()
    Go(1)
end
-- Another profile came into use (a change of spec, say): begin anew with that.
ns.On("PROFILE", function()
    if state and guide:IsShown() and ns.profile ~= state.profile then dirty = false; Begin() end
    Refresh()
end)
ns.On("LISTS", function() Refresh() end)

-- A new character meets the guide once: when its spec is known or does not come,
-- out of combat, and with no other window of the addon open.
ns.On("READY", function()
    if ns.char.guided then return end
    local wait, t = CreateFrame("Frame"), 0
    wait:SetScript("OnUpdate", function(self, el)
        t = t + el
        if ns.char.guided then self:Hide() return end
        if t < 4 or InCombatLockdown() or not ns.SpecData() and t < 15 or ns.window and ns.window:IsShown() then return end
        self:Hide()
        ns.OpenGuide()
    end)
end)
