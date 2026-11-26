-- Offline check, no game needed: luajit tests/offline.lua AddonPresets.lua
-- Stubs the WoW API, loads the addon twice (two sessions), asserts the set logic and runs
-- the window code through no-op frames. Not listed in the TOC, so WoW never loads it.
local path = assert(arg[1], "usage: luajit tests/offline.lua AddonPresets.lua")

-- A frame stand-in: any Method/Child is a callable stub, sizes are numbers, and SetScript keeps
-- the handler so the test can fire it.
local stub
local NUM = { GetWidth = 700, GetHeight = 600, GetStringWidth = 90 }
local function field(k)
    if k:find("^%l") then return nil end -- unset data fields (cb.tip ...) are nil, as on real frames
    if NUM[k] then return function() return NUM[k] end end
    if k == "SetScript" then return function(self, name, fn) rawset(self, "__" .. name, fn) end end
    return stub()
end
stub = function()
    return setmetatable({}, { __index = function(_, k) return field(k) end, __call = function() return stub() end })
end

local addons, reloads, frames, launcher, iconPos = nil, 0, {}, nil, nil
local function find(name)
    for _, a in ipairs(addons) do if a.name == name then return a end end
end

local function session(savedDB)
    UnitGUID = function() return "Player-1" end
    UnitName = function() return "Tester" end
    strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
    tinsert = table.insert
    UISpecialFrames, StaticPopupDialogs, SlashCmdList = {}, {}, {}
    DELETE, CANCEL = "Delete", "Cancel"
    UIParent = stub()
    GameTooltip = setmetatable({ -- the bug BugSack caught: a function passed as tooltip text
        SetText = function(_, t) assert(type(t) == "string", "tooltip text must be a string") end,
    }, { __index = function() return function() end end })
    GameTooltip_Hide = function() end
    HideUIPanel = function() end
    CreateFrame = function() local f = stub(); frames[#frames + 1] = f; return f end
    Settings = { RegisterCanvasLayoutCategory = function() return {} end, RegisterAddOnCategory = function() end }
    LibStub = function(name)
        if name == "LibDataBroker-1.1" then return { NewDataObject = function(_, _, o) launcher = o; return o end } end
        return { Register = function(_, _, _, pos) iconPos = pos end }
    end
    ReloadUI = function() reloads = reloads + 1 end
    C_AddOns = {
        GetNumAddOns = function() return #addons end,
        GetAddOnInfo = function(i) return addons[i].name end,
        GetAddOnDependencies = function(name) return unpack(find(name).deps or {}) end,
        GetAddOnEnableState = function(name) return find(name).on and 2 or 0 end,
        EnableAddOn = function(name) find(name).on = true end,
        DisableAddOn = function(name) find(name).on = false end,
        DoesAddOnExist = function(name) return name:find("^Blizzard_") ~= nil or find(name) ~= nil end,
        SaveAddOns = function() end,
        GetAddOnMetadata = function() return "Addon Presets" end,
    }
    AddonPresetsDB = savedDB
    assert(loadfile(path))("AddonPresets")
    AddonPresets.init()
    return AddonPresets, AddonPresetsDB
end

addons = {
    { name = "AddonPresets", on = true },
    { name = "Baganator", on = false },
    { name = "EllesmereUI", on = true },
    { name = "EllesmereUIBags", deps = { "EllesmereUI" }, on = true },
    { name = "EllesmereUIOptions", deps = { "ellesmereui" }, on = true }, -- TOC case differs
    { name = "Ghosty", deps = { "GhostLib" }, on = true },
    { name = "Odd", deps = { "Blizzard_EditMode" }, on = true },
}
local EUI = { "EllesmereUI", "EllesmereUIBags", "EllesmereUIOptions" }

-- First open: one "Default" set = what is on now, and it is current.
local A, db = session(nil)
assert(#db.sets == 1 and db.sets[1].name == "Default", "one default preset")
local default = db.sets[1]
assert(default.on.EllesmereUIBags and not default.on.Baganator and not default.on.AddonPresets)
assert(A.activeSet() == default)
assert(#A.kids.EllesmereUI == 2 and #A.tops == 5, "EllesmereUI* folds under EllesmereUI")

-- Dependencies: Blizzard ones count as present, a missing one blocks.
assert(A.blocker(default, "EllesmereUIBags") == nil)
assert(A.blocker(default, "Odd") == nil)
local dep, why = A.blocker(default, "Ghosty")
assert(dep == "GhostLib" and why == "missing")

-- Editing another set never touches the game; its modules lose their dependency there.
local bare = A.newSet("Bare", default.on)
A.toggle(bare, { "EllesmereUI" })
assert(not bare.on.EllesmereUI and find("EllesmereUI").on)
dep, why = A.blocker(bare, "EllesmereUIOptions")
assert(dep == "EllesmereUI" and why == "off")

-- Family box: some on -> all on, all on -> all off.
A.toggle(bare, EUI)
assert(bare.on.EllesmereUI and bare.on.EllesmereUIBags)
A.toggle(bare, EUI)
assert(not bare.on.EllesmereUI and not bare.on.EllesmereUIBags and not bare.on.EllesmereUIOptions)

-- Editing the current set goes to the game right away.
A.toggle(default, { "Baganator" })
assert(default.on.Baganator and find("Baganator").on)

-- Only differences: Baganator and the EllesmereUI family differ; Ghosty, Odd and this addon don't.
db.diffOnly = true
local shown = {}
for _, e in ipairs(A.entries()) do
    shown[#shown + 1] = e.name
    assert(e.diff, e.name .. " is listed, so it differs")
end
assert(table.concat(shown, ",") == "Baganator,EllesmereUI", table.concat(shown, ","))
db.diffOnly = nil

-- Reorder: Bare moves left of Default, and no further.
A.moveSet(bare, -1)
assert(db.sets[1] == bare and db.sets[2] == default)
A.moveSet(bare, -1)
assert(db.sets[1] == bare and #db.sets == 2)
A.moveSet(bare, 1)
assert(db.sets[1] == default and db.sets[2] == bare)

-- Window code runs (collapsed family = one row).
local kinds = {}
for _, e in ipairs(A.entries()) do kinds[e.kind] = (kinds[e.kind] or 0) + 1 end
assert(kinds.group == 1 and kinds.self == 1 and kinds.addon == 3)
A.open()
for _, f in ipairs(frames) do -- hover everything that has a tooltip
    local onEnter = rawget(f, "__OnEnter")
    if onEnter then onEnter(f) end
end
for _, f in ipairs(frames) do -- the Options page takes the grid, then the window gets it back
    local onShow = rawget(f, "__OnShow")
    if onShow then onShow(f) end
end
db.diffOnly = true -- the window again, with Only differences ticked
A.open()
db.diffOnly = nil

-- Minimap button registered with its saved position; its tooltip runs.
assert(launcher and iconPos == db.minimap)
launcher.OnTooltipShow(stub())

-- Switching: checked on, unchecked off, this addon untouched, reload.
A.switchTo(bare)
assert(reloads == 1 and A.activeSet() == bare)
assert(not find("EllesmereUIBags").on and not find("Baganator").on and find("Ghosty").on and find("AddonPresets").on)

-- Next session: a newly installed addon lands in the current set only.
addons[#addons + 1] = { name = "NewThing", on = true }
A, db = session(db)
assert(A.activeSet().name == "Bare" and A.activeSet().on.NewThing)
assert(not default.on.NewThing)

print("ok")
