--[[
Keybinds Library V2 - OpenStarbound `input` port.

Original: Keybinds (https://github.com/Silverfeelin/Starbound-Keybinds)
Licensed under MIT (https://github.com/Silverfeelin/Starbound-Keybinds/blob/master/LICENSE)

V1 was built for the tech system, where the engine passed `args` (with
`args.moves.*`) into `update`, and it read `tech`/`mcontroller` for aim and
movement state. Under OpenStarbound generic script contexts there is no `args`
and no `mcontroller`/`tech`; instead the `input` API exposes held/pressed state
directly (input.mouse, input.key, input.mousePosition, ...).

This V2 keeps the public API identical - Bind.create / change / rebind / unbind
/ toggle / swap and the space-separated string bind syntax - but sources all
state from `input`. Mouse tokens now use the engine's button names, e.g.
Bind.create("MouseLeft") and Bind.create("MouseLeft=false").

Supported input tokens (space separated, `token` = true, `token=value` = value):
  MouseLeft / MouseRight / MouseMiddle - mouse buttons held (boolean)
  shift / ctrl / alt                   - modifier keys held (boolean, L or R)
  key=<KeyName>                        - keyboard key held, engine name e.g. key=E
  mousePosition=x,y                    - cursor world position within `offset`
Edge tokens (true only on the frame the event fires, sourced from input.events):
  keydown=<KeyName> / keyup=<KeyName>  - keyboard key pressed / released
  mousedown=<Btn> / mouseup=<Btn>      - mouse button pressed / released, e.g. mousedown=MouseLeft
  wheel=1 / wheel=-1                   - mouse wheel scrolled up / down this frame
Flags:
  only        - unlisted holdable tokens are required to be false
  all         - every listed token must match (argCount == matches)
  time=<sec>  - tokens must stay matched for this many seconds before firing
  offset=x,y  - tolerance (in blocks) for mousePosition matching
]]

keybinds = {
    binds = {},
    initialized = false,
    version = "2.0.0",
    debug = false
}

--- Util

-- {"a"} = {"a" = true}. {"a"} = {f("a") = true}.
local set = function(values, f) local v = {};  for _,value in pairs(values) do v[f and f(value) or value] = true end return v; end
-- http://lua-users.org/wiki/SplitJoin
function string:split(sep) local sep, fields = sep or ":", {}; local pattern = string.format("([^%s]+)", sep); self:gsub(pattern, function(c) fields[#fields+1] = c end); return fields; end
-- Sets the tostring of a table to "vec2"
function keybinds.setVec2(point) setmetatable(point, { __tostring = function() return "vec2" end }) end

-- Normalizes an input.* query to a plain boolean (guards against nil).
local function bool(v) return v == true end

-- Documentation only: the set of tokens V2 understands.
keybinds.inputs = set({
    "mouseleft", "mouseright", "mousemiddle",
    "shift", "ctrl", "alt",
    "key", "keydown", "keyup",
    "mousedown", "mouseup", "wheel",
    "mouseposition",
    -- Flags
    "offset", "aimoffset", "time", "only", "all"
})

-- Holdable tokens. Used by flag 'only' to force unlisted ones to false.
keybinds.keys = set({
    "mouseleft", "mouseright", "mousemiddle",
    "shift", "ctrl", "alt",
})

-- Default values, do not touch.
keybinds.input = {
    mouseleft = false, mouseright = false, mousemiddle = false,
    shift = false, ctrl = false, alt = false,
    wheel = 0,
    mouseposition = {0, 0}, mousescreen = {0, 0},
    aimoffset = {2, 2},
}

keybinds.pressed = {}        -- keyboard keys pressed this frame
keybinds.released = {}       -- keyboard keys released this frame
keybinds.mousePressed = {}   -- mouse buttons pressed this frame
keybinds.mouseReleased = {}  -- mouse buttons released this frame

keybinds.dynamic = {
    key      = function(v) return bool(input.key(tostring(v))) end,       -- held
    keydown  = function(v) return keybinds.pressed[tostring(v)] == true end,
    keyup    = function(v) return keybinds.released[tostring(v)] == true end,
    mousedown = function(v) return keybinds.mousePressed[tostring(v)] == true end,
    mouseup  = function(v) return keybinds.mouseReleased[tostring(v)] == true end,
}

local uid = 1

local timeActive = {}

function keybinds.init()
    if keybinds.initialized then return end
    keybinds.initialized = true
    local og = update
    update = function(...)
        keybinds.update()
        if og then og(...) end
    end
    sb.logInfo("Keybinds v%s (input) initialized.", keybinds.version)
end

-- Updates Keybinds
function keybinds.update()
    keybinds.updateInput()

    if keybinds.debug then
        local i = keybinds.input
        sb.setLogMap("keybinds_input", string.format("LMB:%s RMB:%s Shift:%s Ctrl:%s",
            tostring(i.mouseleft), tostring(i.mouseright), tostring(i.shift), tostring(i.ctrl)))
    end

    for _,bind in pairs(keybinds.binds) do
        local isMatch, matches, noMatches = bind:matches(keybinds.input)

        -- Run function if the current input matches the arguments of the bind.
        -- Disables consecutive calls unless the bind is repeatable.
        if isMatch and (bind.repeatable or not bind.executed) and (not bind.options.all or bind.argCount == matches) then
            bind.f(bind)
            bind.executed = true
        elseif not isMatch and bind.executed and (not bind.options.all or bind.argCount == noMatches) then
            bind.executed = false
        end
    end
end

--[[ Updates all values that can be used by keybinds, sourced from `input`. ]]
function keybinds.updateInput()
    local i = keybinds.input

    -- Held (level) state.
    i.mouseleft   = bool(input.mouse("MouseLeft"))
    i.mouseright  = bool(input.mouse("MouseRight"))
    i.mousemiddle = bool(input.mouse("MouseMiddle"))

    i.shift = bool(input.key("LShift")) or bool(input.key("RShift"))
    i.ctrl  = bool(input.key("LCtrl"))  or bool(input.key("RCtrl"))
    i.alt   = bool(input.key("LAlt"))   or bool(input.key("RAlt"))

    local pressed, released = {}, {}
    local mousePressed, mouseReleased = {}, {}
    local wheel = 0
    for _, ev in ipairs(input.events() or {}) do
        local t, d = ev.type, ev.data
        if d then
            if t == "KeyDown" then
                pressed[d.key] = true
            elseif t == "KeyUp" then
                released[d.key] = true
            elseif t == "MouseButtonDown" then
                mousePressed[d.mouseButton] = true
            elseif t == "MouseButtonUp" then
                mouseReleased[d.mouseButton] = true
            elseif t == "MouseWheel" then
                wheel = wheel + (d.mouseWheel or 0)
            end
        end
    end
    keybinds.pressed = pressed
    keybinds.released = released
    keybinds.mousePressed = mousePressed
    keybinds.mouseReleased = mouseReleased
    i.wheel = wheel

    local screen = input.mousePosition()
    i.mousescreen = screen
    i.mouseposition = camera.screenToWorld(screen)
end

function keybinds.stringToKeybind(s)
    local args = {}

    for _,v in pairs(s:split(" ")) do
        local separator = v:find("=")
        local key = v:sub(0, separator and separator - 1 or nil):lower()
        local valueString =  separator and v:sub(separator + 1) or ""

        local value = true
        if valueString == "false" then
            value = false
        elseif valueString == "true" then
            value = true
        elseif valueString ~= "" and valueString == valueString:match("%-?%f[%.%d]%d*%.?%d*%f[^%.%d]") then
            value = tonumber(valueString)
        elseif valueString ~= "" and valueString == valueString:match("%-?%f[%.%d]%d*%.?%d*%f[^%.%d],%-?%f[%.%d]%d*%.?%d*%f[^%.%d]") then
            local x = tonumber(valueString:sub(0,valueString:find(",") - 1))
            local y = tonumber(valueString:sub(valueString:find(",") + 1))
            value = {x,y}

            keybinds.setVec2(value)
        elseif valueString ~= "" then
            value = valueString
        end

        args[key] = value
    end

    return args
end

Bind = {}
Bind.__index = Bind

function Bind.create(args, f, repeatable, disable)
    keybinds.init()

    local bind = {}
    setmetatable(bind, Bind)

    bind.id = uid
    uid = uid + 1
    bind.options = {}

    bind:change(args, f, repeatable)

    bind.active = not disable
    if bind.active then
        keybinds.binds[bind.id] = bind
    end

    return bind
end

function Bind:change(args, f, repeatable)
    if type(f) == "function" then self.f = f end
    if type(repeatable) ~= "nil" then self.repeatable = repeatable end

    self.args = type(args) == "string" and keybinds.stringToKeybind(args) or args or self.args
    if self.args.all then self.options.all = true; self.args.all = nil end
    if self.args.offset then self.options.aimOffset = self.args.offset; self.args.offset = nil; end
    if self.args.aimoffset then self.options.aimOffset = self.args.aimoffset; self.args.aimoffset = nil; end
    if self.args.only then self.options.only = true; self.args.only = nil end
    if self.args.time then self.options.time = self.args.time; self.args.time = nil end

    self.argCount = 0;
    for _ in pairs(self.args) do self.argCount = self.argCount + 1 end

    self.executed = false

    -- Set the tostring of valid tables to vec2.
    for _,v in pairs(self.args) do
        if type(v) == "table" and #v == 2 and type(v[1]) == "number" and type(v[2]) == "number" then keybinds.setVec2(v) end
    end

    -- If "only" is set, set missing holdable keys to false.
    if self.options.only then
        for k in pairs(keybinds.keys) do
            if self.args[k] == nil then self.args[k] = false end
        end
    end
end

function Bind:swap(target)
    self.f, target.f = target.f, self.f
end

function Bind:rebind()
    self.active = true
    keybinds.binds[self.id] = self
end

function Bind:unbind()
    self.active = false
    keybinds.binds[self.id] = nil
end

function Bind:toggle(active)
    if active == nil then active = not self.active end
    if active then self:rebind() else self:unbind() end
end

function Bind:isActive() return self.active end

function Bind:matches(input)
    local matches, noMatches = 0, 0

    for k,v in pairs(self.args) do
        local resolver = keybinds.dynamic[k]
        if resolver then
            if resolver(v) then
                matches = matches + 1
            else
                noMatches = noMatches + 1
            end
        elseif input[k] == v then
            matches = matches + 1
        else

            if tostring(v) == "vec2" and type(input[k]) == "table" then
                local dx = math.abs(v[1] - input[k][1])
                local dy = math.abs(v[2] - input[k][2])

                local offset = self.options.aimOffset or keybinds.input.aimoffset

                if dx > offset[1] or dy > offset[2] then
                    noMatches = noMatches + 1
                else
                    matches = matches + 1
                end
            else
                noMatches = noMatches + 1
            end
        end
    end

    local timeMatch = true
    if self.options.time then
        local clock = os.clock()
        if (self.options.all and matches ~= self.argCount) or noMatches > 0 then
            timeActive[self.id] = nil
        elseif not timeActive[self.id] then
            timeActive[self.id] = clock + self.options.time
            timeMatch = false
        elseif timeActive[self.id] > clock then
            timeMatch = false
        end

    end

    local isMatch = timeMatch and noMatches == 0
    return isMatch, matches, noMatches
end
