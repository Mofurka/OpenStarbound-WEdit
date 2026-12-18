local initBinds, selectBindsCategory = init, selectCategory
local path = "/interface/opensb/bindings/"
local checkbox = "/interface/optionsmenu/checkbox"
local category, session, confirming
local settings = {}

function init()
  category = root.assetJson("/binds/wedit.binds").wedit
  for _, setting in ipairs(category.settings) do
    if setting.key then settings[setting.key] = setting end
  end
  initBinds()
end

local function pendingChanges()
  local pending = root.getConfiguration("weditPending")
  if pending and pending.id == session.id then return pending.values end
  return {}
end

local function change(key, value)
  if session.values[key] == value then return end
  if root.getConfigurationPath("weditSession.id") ~= session.id then return end
  session.values[key] = value
  local changes = pendingChanges()
  changes[key] = value
  root.setConfiguration("weditPending", { id = session.id, values = changes })
end

local function caption(value)
  return (value:gsub("^%l", string.upper))
end

function weditChange(name, key)
  if not session then return end
  local setting = settings[key]
  local field = "binds." .. name
  if setting.type == "checkbox" then
    change(key, widget.getChecked(field))
  elseif setting.type == "number" then
    local value = tonumber((widget.getText(field):gsub(",", ".")))
    if value and value >= setting.min and (not setting.max or value <= setting.max) then
      change(key, value)
    end
  elseif setting.type == "choice" then
    local options = setting.options
    for i, option in ipairs(options) do
      if session.values[key] == option then
        change(key, options[i % #options + 1])
        widget.setText(field, caption(session.values[key]))
        break
      end
    end
  elseif setting.type == "action" then
    if not confirming then
      confirming = true
      widget.setText(field, "^red;Confirm clear")
    else
      change(key, true)
      widget.setText(field, "Requested")
      widget.setButtonEnabled(field, false)
    end
  end
end

function weditFinishNumber(name, key)
  if session then widget.setText("binds." .. name, tostring(session.values[key])) end
end

local function spin(direction, key)
  if not session then return end
  local setting = settings[key]
  local step = direction == "up" and setting.step or -setting.step
  local value = math.max(setting.min, math.min(setting.max, session.values[key] + step))
  change(key, value)
  weditFinishNumber("wedit_" .. key, key)
end

weditSpin = {up = spin, down = spin}

function weditReset(_, key)
  local setting = settings[key]
  change(key, setting.default)
  local field = "binds.wedit_" .. key
  if setting.type == "checkbox" then
    widget.setChecked(field, setting.default)
  elseif setting.type == "number" then
    widget.setText(field, tostring(setting.default))
  else
    widget.setText(field, caption(setting.default))
  end
end

local function addRow(add, row, setting)
  local y = (1 - row) * 14
  local header = setting.type == "header"
  add("bg" .. row, {
    type = "image", position = {-12, y},
    file = path .. (header and "groupname.png" or "bindname.png")
  })
  add("label" .. row, {
    type = "label", position = {header and 108 or 50, y + 6},
    value = setting.name, hAnchor = "mid", vAnchor = "mid", fontSize = 8
  })
  if header then return end

  local key = setting.key
  local value = session.values[key]
  local field = {callback = "weditChange", data = key, position = {112, y + 2}}
  if setting.type == "checkbox" then
    field.type = "button"
    field.position = {155, y + 1}
    field.base = checkbox .. "nocheck.png"
    field.hover = checkbox .. "nocheckhover.png"
    field.baseImageChecked = checkbox .. "check.png"
    field.hoverImageChecked = checkbox .. "checkhover.png"
    field.checkable = true
    field.checked = value
  elseif setting.type == "number" then
    add("input_" .. key, {type = "image", position = {112, y + 2}, file = path .. "bind.png"})
    local inset = setting.step and 12 or 0
    if setting.step then
      add("spin_" .. key, {
        type = "spinner", callback = "weditSpin", position = {114, y + 2}, upOffset = 84
      })
      -- OpenStarbound passes the clicked child button to the callback.
      local spinner = "binds.wedit_spin_" .. key
      widget.setData(spinner .. ".up", key)
      widget.setData(spinner .. ".down", key)
    end
    field.type = "textbox"
    field.position = {115 + inset, y + 2}
    field.value = tostring(value)
    field.textAlign = "center"
    field.maxWidth = 84 - 2 * inset
    field.regex = setting.regex
    field.blur = "weditFinishNumber"
    field.enterKey = "weditFinishNumber"
  else
    field.type = "button"
    field.base = path .. "bind.png"
    field.hover = field.base .. "?fade=fff;0.1"
    field.caption = setting.type == "choice" and caption(value) or "Clear..."
  end
  add(key, field)
  if setting.type ~= "action" then
    add("reset_" .. key, {
      type = "button", position = {218, y + 2}, callback = "weditReset", data = key,
      base = path .. "reset.png", hover = path .. "reset.png?multiply=faa"
    })
  elseif value then
    widget.setText("binds.wedit_" .. key, "Requested")
    widget.setButtonEnabled("binds.wedit_" .. key, false)
  end
end

function selectCategory(...)
  session, confirming = nil, false
  selectBindsCategory(...)
  local selected = widget.getListSelected("categories.list")
  if not selected or widget.getText("categories.list." .. selected .. ".button") ~= category.name then return end

  local added, offset = {}, 0
  for _, name in ipairs(widget.getData("binds") or {}) do
    added[#added + 1] = name
    offset = math.min(offset, widget.getPosition("binds." .. name)[2] - 14)
  end
  local function add(name, config)
    name = "wedit_" .. name
    config.position[2] = config.position[2] + offset
    widget.addChild("binds", config, name)
    added[#added + 1] = name
  end

  session = root.getConfiguration("weditSession")
  if session then
    -- The player script may be paused until the options menu closes.
    for key, value in pairs(pendingChanges()) do session.values[key] = value end
    for row, setting in ipairs(category.settings) do addRow(add, row, setting) end
  else
    addRow(add, 1, {type = "header", name = "Load a character to configure WEdit."})
  end
  widget.setData("binds", added)
end
