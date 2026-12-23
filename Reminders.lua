-- CoA Cooldown Manager: icons for missing buffs. Out of combat they are secure
-- buttons (click = cast / use); in combat (option) a plain copy is shown, since
-- secure frames cannot change there.
local _, ns = ...

local UnitAura, UnitExists = UnitAura, UnitExists
local floor, min = math.floor, math.min
local MAX = 8

local clickBar, combatBar
local dirty = true
local dead = false

--------------------------------------------------------------------------------
--  What a unit has
--------------------------------------------------------------------------------
local function HasAny(unit, names)
    for i = 1, 60 do
        local n = UnitAura(unit, i, "HELPFUL")
        if not n then return false end
        if names[n] then return true, n end
    end
    return false
end

-- Names of a family, with the Greater (group) versions, cached on the line.
local function FamilyNames(line)
    if not line.names then
        local t = {}
        for i = 1, #line do t[line[i][1]] = true; t["Greater " .. line[i][1]] = true end
        line.names = t
    end
    return line.names
end

-- The spell to suggest: the user's pick, then the one cast last, then what the
-- logs show for the spec, then the first one known. Greater version in a group.
local function Suggest(line, inGroup)
    local known = ns.known
    local function Best(base)
        if not base then return nil end
        local g = "Greater " .. base
        if inGroup and known[g] then return g end
        if known[base] then return base end
        if known[g] then return g end
    end
    local key = (ns.specKey or 0) .. ":" .. line.key
    local s = Best(ns.char.pick[key])
    if s then return s end
    for _, n in ipairs(ns.SpecPick[ns.class .. ":" .. (ns.spec or "")] or {}) do
        for i = 1, #line do
            if line[i][1] == n then
                s = Best(n)
                if s then return s end
            end
        end
    end
    for i = 1, #line do
        s = Best(line[i][1])
        if s then return s end
    end
end
ns.SuggestBuff = Suggest

-- Whether a family is reminded: the user's tick (per spec), else its default.
function ns.ReminderOn(line)
    local v = ns.char.remind[(ns.specKey or 0) .. ":" .. line.key]
    if v ~= nil then return v end
    if line.threat then
        local d = ns.SpecData()
        return ns.db.reminders.threat and d and d.role == "tank" or false
    end
    return line.on and true or false
end
function ns.SetReminder(line, on)
    ns.char.remind[(ns.specKey or 0) .. ":" .. line.key] = on and true or false
    dirty = true
end
function ns.SetPick(line, base)
    ns.char.pick[(ns.specKey or 0) .. ":" .. line.key] = base
    dirty = true
end
function ns.ClassLines() return ns.LongBuffs[ns.class] or {} end

--------------------------------------------------------------------------------
--  Group and consumables
--------------------------------------------------------------------------------
local units = {}
local function GroupUnits()
    wipe(units)
    local raid = GetNumRaidMembers() or 0
    if raid > 0 then
        for i = 1, raid do units[i] = "raid" .. i end
    else
        for i = 1, GetNumPartyMembers() or 0 do units[i] = "party" .. i end
    end
    return units
end
local function MissingInGroup(names)
    local n = 0
    for _, u in ipairs(units) do
        if UnitExists(u) and UnitIsConnected(u) and not UnitIsDeadOrGhost(u) and UnitIsVisible(u)
            and not UnitIsUnit(u, "player") and not HasAny(u, names) then
            n = n + 1
        end
    end
    return n
end

local function PlayerHasPrefix(...)
    for i = 1, 60 do
        local n = UnitAura("player", i, "HELPFUL")
        if not n then return false end
        for k = 1, select("#", ...) do
            local p = select(k, ...)
            if n:sub(1, #p) == p then return true end
        end
    end
    return false
end

local function BagItem(test)
    for bag = 0, 4 do
        for slot = 1, GetContainerNumSlots(bag) or 0 do
            local id = GetContainerItemID and GetContainerItemID(bag, slot)
            if id then
                local name, _, _, _, _, class, sub, _, _, icon = GetItemInfo(id)
                if name and test(name, class, sub, id) then return name, icon, id end
            end
        end
    end
end
local function IsFlask(name) return name:find("^Flask") or name:find("^Elixir") end

-- Weapon enchant spells: Runemaster engravings, Guardian reinforcements.
local function IsWeaponSpell(n)
    return n:find("^Weapon Engraving") or n:find(" Reinforcement$")
end
local function WeaponSpell()
    local pick = ns.char.pick[(ns.specKey or 0) .. ":weapon"]
    if pick and ns.known[pick] then return pick end
    for _, n in ipairs(ns.knownOrder) do
        if IsWeaponSpell(n) then return n end
    end
end

--------------------------------------------------------------------------------
--  Collect
--------------------------------------------------------------------------------
local list = {}
local function Push(icon, label, spell, item)
    local n = #list + 1
    if n > MAX then return end
    list[n] = { icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark", label = label, spell = spell, item = item }
end

local function Collect()
    wipe(list)
    local cfg = ns.db.reminders
    if not cfg.enabled or dead or not ns.specKey then return end
    if IsResting() and not cfg.resting then return end
    if IsMounted() and not cfg.mounted then return end
    if UnitInVehicle and UnitInVehicle("player") then return end
    GroupUnits()
    local inGroup = #units > 0
    for _, line in ipairs(ns.ClassLines()) do
        if ns.ReminderOn(line) then
            local spell = Suggest(line, inGroup and line.group)
            if spell then
                local names = FamilyNames(line)
                local _, icon = ns.EntryInfo(spell)
                if not HasAny("player", names) then
                    Push(icon, spell, spell)
                elseif line.group and inGroup and cfg.group then
                    local n = MissingInGroup(names)
                    if n > 0 then Push(icon, n .. " missing", spell) end
                end
            end
        end
    end
    local main, _, _, off = GetWeaponEnchantInfo()
    if cfg.weapon and GetInventoryItemLink("player", 16) and not main and not off then
        local s = WeaponSpell()
        if s then
            local _, icon = ns.EntryInfo(s)
            Push(icon, "Weapon", s)
        end
    end
    if cfg.pet and not UnitExists("pet") then
        local can, spell = ns.PetSpell()
        if can then
            Push(spell and select(2, ns.EntryInfo(spell)) or "Interface\\Icons\\Ability_Hunter_BeastCall", "Pet", spell)
        end
    end
    local _, kind = IsInInstance()
    if kind == "raid" or (kind == "party" and cfg.consumables == "party") then
        if cfg.food and not PlayerHasPrefix("Well Fed") then
            Push("Interface\\Icons\\INV_Misc_Food_15", "Food")
        end
        if cfg.flask and not PlayerHasPrefix("Flask of", "Elixir of", "Greater Arcane Elixir") then
            local name, icon = BagItem(IsFlask)
            Push(icon or "Interface\\Icons\\INV_Alchemy_EndlessFlask_06", "Flask", nil, name)
        end
    end
end

--------------------------------------------------------------------------------
--  Display
--------------------------------------------------------------------------------
local function CreateButton(parent, secure)
    local b = CreateFrame(secure and "Button" or "Frame", nil, parent, secure and "SecureActionButtonTemplate" or nil)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetTexture(0, 0, 0, 1)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetPoint("TOPLEFT", 1, -1)
    b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.glow = b:CreateTexture(nil, "OVERLAY")
    b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.glow:SetBlendMode("ADD")
    b.glow:SetVertexColor(1, 0.8, 0.25)
    b.glow:SetPoint("CENTER")
    b.label = b:CreateFontString(nil, "OVERLAY")
    b.label:SetPoint("TOP", b, "BOTTOM", 0, -2)
    if secure then
        b:RegisterForClicks("AnyUp")
        b:SetScript("OnEnter", function(self)
            if not self.data then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local e = self.data.spell and ns.known[self.data.spell]
            if e then GameTooltip:SetHyperlink("spell:" .. e.spellID)
            else GameTooltip:SetText(self.data.item or self.data.label) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    b:Hide()
    return b
end

local function Fill(bar, secure)
    local cfg = ns.db.reminders
    local n = #list
    local step = cfg.size + cfg.spacing + (cfg.labels and 14 or 0)
    for i = 1, MAX do
        local b, d = bar.buttons[i], list[i]
        b.data = d
        if d then
            b:SetWidth(cfg.size)
            b:SetHeight(cfg.size)
            b.glow:SetWidth(cfg.size * 1.75)
            b.glow:SetHeight(cfg.size * 1.75)
            ns.Font(b.label, 10)
            b.label:SetWidth(step + 4)
            b.label:SetText(cfg.labels and d.label or "")
            b.tex:SetTexture(d.icon)
            b.glow:SetVertexColor(ns.Color(ns.db.glowColor))
            if cfg.glow then b.glow:Show() else b.glow:Hide() end
            b:ClearAllPoints()
            b:SetPoint("CENTER", bar, "CENTER", (i - (n + 1) / 2) * step, 0)
            if secure then
                b:SetAttribute("type", d.spell and "spell" or d.item and "item" or nil)
                b:SetAttribute("spell", d.spell)
                b:SetAttribute("item", d.item)
                b:SetAttribute("unit", d.spell and "player" or nil)
            end
            b:Show()
        else
            b:Hide()
        end
    end
end

local function Update()
    local combat = InCombatLockdown()
    if combat then
        if ns.db.reminders.combat then
            Collect()
            Fill(combatBar)
            combatBar:Show()
        else
            combatBar:Hide()
        end
        return
    end
    combatBar:Hide()
    Collect()
    Fill(clickBar, true)
end

local function Style()
    local cfg = ns.db.reminders
    if not InCombatLockdown() then
        clickBar:SetWidth(cfg.size * 3)
        clickBar:SetHeight(cfg.size)
        ns.ApplyPosition(clickBar, cfg, "CENTER")
    end
    combatBar:SetWidth(cfg.size * 3)
    combatBar:SetHeight(cfg.size)
    ns.ApplyPosition(combatBar, cfg, "CENTER")
    dirty = true
end

local driver = CreateFrame("Frame")
driver:Hide()
local t, slow, groupDirty = 0, 0, false
driver:SetScript("OnUpdate", function(_, el)
    t, slow = t + el, slow + el
    -- At most twice a second when something changed; every 3 s regardless
    -- (weapon enchants and range have no event).
    if t < 0.5 then return end
    if dirty or slow >= 3 or (groupDirty and slow >= 1.5) then
        t, slow, dirty, groupDirty = 0, 0, false, false
        Update()
    end
end)
driver:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "UNIT_AURA" then
        if arg1 ~= "player" then
            if arg1 and (arg1:find("^party") or arg1:find("^raid")) then groupDirty = true end
            return
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- Remember which buff of a family the player uses.
        if arg1 ~= "player" or not arg2 then return end
        local base = arg2:gsub("^Greater ", "")
        for _, line in ipairs(ns.ClassLines()) do
            for i = 1, #line do
                if line[i][1] == base then ns.SetPick(line, base) end
            end
        end
        if IsWeaponSpell(arg2) then ns.char.pick[(ns.specKey or 0) .. ":weapon"] = arg2 end
        return
    elseif event == "UNIT_PET" then
        if arg1 == "player" and UnitExists("pet") then ns.char.hadPet = true end
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        t = 0.5
        if event == "PLAYER_REGEN_DISABLED" and not ns.db.locked then ns.SetLocked(true) end
    end
    dead = UnitIsDeadOrGhost("player") and true or false
    dirty = true
end)

ns.On("READY", function()
    clickBar = CreateFrame("Frame", "CoACDM_Reminders", UIParent, "SecureHandlerStateTemplate")
    clickBar:SetFrameStrata("MEDIUM")
    combatBar = CreateFrame("Frame", nil, UIParent)
    combatBar:SetFrameStrata("MEDIUM")
    combatBar:Hide()
    clickBar.buttons, combatBar.buttons = {}, {}
    for i = 1, MAX do
        clickBar.buttons[i] = CreateButton(clickBar, true)
        combatBar.buttons[i] = CreateButton(combatBar, false)
    end
    Style()
    RegisterStateDriver(clickBar, "visibility", "[combat] hide; show")
    ns.AddMover("reminders", clickBar, function() return "Buff reminders" end, function() return ns.db.reminders end, function() return "CENTER" end, Style)
    dead = UnitIsDeadOrGhost("player") and true or false
    for _, e in ipairs({ "UNIT_AURA", "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
        "PLAYER_ENTERING_WORLD", "PLAYER_UPDATE_RESTING", "PARTY_MEMBERS_CHANGED", "RAID_ROSTER_UPDATE",
        "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "UNIT_PET", "BAG_UPDATE", "ZONE_CHANGED_NEW_AREA" }) do
        pcall(driver.RegisterEvent, driver, e)
    end
    driver:Show()
end)
ns.On("LISTS", function() dirty = true end)
ns.On("STYLE", function() if clickBar then Style() end end)
ns.On("PROFILE", function() if clickBar then Style() end end)
