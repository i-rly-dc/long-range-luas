assert(bit32, "needs Lua 5.2 or 5.3, the versions EdgeTX uses")

local scriptPath, sceneName = arg[1], arg[2]
local seconds, frameTime = tonumber(arg[3]), tonumber(arg[4])

local HOME = { lat = -82.1, lon = 54.96667 }
local METRES_PER_DEGREE = 111195
local GRAVITY = 9.81
local TICKS_PER_SECOND, TICKS_PER_CALL = 100, 5
local ENTER = 98
local SENSORS = { "RQly", "TPWR", "1RSS", "2RSS", "RxBt", "Curr", "Capa", "Sats", "GPS", "GAlt", "Alt",
  "GSpd", "VSpd", "Hdg", "Yaw", "Ptch", "Roll", "FM" }

local function wave(t, period, size)
  return size * (math.sin(6.2832 * t / period) + 0.5 * math.sin(6.2832 * t / (period * 0.37) + 1)) / 1.5
end

local function round(v) return math.floor(v + 0.5) end

local function ease(t, from, to)
  local x = math.max(0, math.min(1, (t - from) / (to - from)))
  return x * x * (3 - 2 * x)
end

local function offset(north, east)
  return { lat = HOME.lat + north / METRES_PER_DEGREE,
    lon = HOME.lon + east / METRES_PER_DEGREE / math.cos(math.rad(HOME.lat)) }
end

local function onTheGround(mode)
  return { RQly = 100, TPWR = 25, ["1RSS"] = -34, ["2RSS"] = -37, RxBt = 25.1, Curr = 0.6, Capa = 12, Sats = 14,
    GPS = HOME, GAlt = 0, Alt = 0, GSpd = 0, VSpd = 0, Hdg = 0, Yaw = 0, Ptch = 0, Roll = 0, FM = mode }
end

local function takeOff(t)
  if t < -8 then return onTheGround("AIR*") end
  if t < -6 then return onTheGround("AIR") end
end

local function flight(plan)
  local step, from = 0.05, -6
  local path, north, east, heading = {}, plan.north, plan.east, plan.heading
  for i = 0, (seconds - from) / step do
    local t = from + i * step
    local bank, speed = plan.bank(t), plan.speed(t) / 3.6
    heading = heading + step * math.deg(GRAVITY * math.tan(math.rad(bank)) / speed)
    north = north + step * speed * math.cos(math.rad(heading))
    east = east + step * speed * math.sin(math.rad(heading))
    path[i] = { north = north, east = east, heading = heading % 360, bank = bank }
  end
  return function(t)
    local ground = takeOff(t)
    if ground then return ground end
    local at = path[math.floor((t - from) / step + 0.5)]
    local altitude = plan.altitude(t)
    return { RQly = round(94 + wave(t, 9, 5)), TPWR = 100, ["1RSS"] = round(-71 + wave(t, 7, 4)),
      ["2RSS"] = round(-75 + wave(t, 6, 4)), RxBt = 22.1 + wave(t, 5, 0.2), Curr = 21 + wave(t, 4, 5),
      Capa = 2880 + t * 6, Sats = 16, GPS = offset(at.north, at.east), GAlt = altitude, Alt = altitude,
      GSpd = plan.speed(t), VSpd = (plan.altitude(t + 0.5) - plan.altitude(t - 0.5)), Hdg = at.heading,
      Yaw = math.rad(at.heading), Ptch = math.rad(-plan.pitch(t)), Roll = math.rad(at.bank), FM = "AIR" }
  end
end

local turningHome = flight({
  north = 2700, east = -2450, heading = 318,
  bank = function(t) return 34 * (ease(t, 1, 4) - ease(t, 12, 15)) + wave(t, 3.1, 3) end,
  pitch = function(t) return -31 + 10 * (ease(t, 1, 4) - ease(t, 12, 15)) + wave(t, 2.7, 3) end,
  speed = function(t) return 84 + wave(t, 11, 7) end,
  altitude = function(t) return 1210 + 25 * ease(t, 1, 9) - 30 * ease(t, 12, 19) + wave(t, 6, 2) end,
})

local flyingOut = flight({
  north = 1640, east = -1730, heading = 316,
  bank = function(t) return wave(t, 5, 4) end,
  pitch = function(t) return -34 + wave(t, 3, 3) end,
  speed = function(t) return 88 + wave(t, 9, 6) end,
  altitude = function(t) return 640 + 9 * t + wave(t, 6, 3) end,
})

local function gpsLocking(t)
  local packet = onTheGround("AIR!")
  packet.Sats = math.max(0, math.min(17, math.floor((t + 1) * 0.8)))
  packet["1RSS"], packet["2RSS"] = round(-35 + wave(t, 6, 2)), round(-37 + wave(t, 7, 2))
  packet.GPS = { lat = 0, lon = 0 }
  if packet.Sats >= 4 then
    packet.GPS = offset(wave(t, 8, 14 / packet.Sats), wave(t, 9, 14 / packet.Sats))
  end
  if packet.Sats >= 8 then packet.FM = "AIR*" end
  return packet
end

local crash = offset(2540, -2610)

local function crashed(t)
  local packet = takeOff(t) or onTheGround("AIR")
  if t >= -6 then packet.GPS, packet.GAlt, packet.Alt = crash, -18, -18 end
  return packet
end

local function weakLink(t, packet)
  packet.RQly = round(58 + wave(t, 5, 14))
  return packet
end

local function lockingFrom(start, t, packet, position)
  packet.Sats = math.min(12, math.floor((t - start) * 0.8))
  packet.GPS = packet.Sats >= 6 and position or { lat = 0, lon = 0 }
  return packet
end

local function searching(t)
  if t < -4 then return crashed(t) end
  if t < -3 then return end
  if t < -2 then return onTheGround(t < -2.5 and "AIR*" or "AIR") end
  local packet = weakLink(t, onTheGround("AIR"))
  local flown = (t + 2) * 19
  packet.RQly = round(95 + wave(t, 7, 4))
  packet.GPS, packet.GAlt, packet.Alt = offset(flown, -flown * 0.9), 60 + wave(t, 6, 3), 60
  return packet
end

local SCENES = {
  nodata = { packet = function() end },
  locking = { packet = gpsLocking },
  unplugged = { packet = function(t) if t < 0 then return onTheGround("AIR*") end end },
  turning = { packet = turningHome },
  lost = { packet = function(t)
    if t < -5 then return turningHome(t) end
    if t < 0 then return turningHome(t + 9) end
  end },
  out = { packet = flyingOut },
  saved = { packet = function(t) if t < -3 then return crashed(t) end end, restart = -2 },
  nofix = { restart = -2, packet = function(t)
    if t < -3 then return crashed(t) end
    if t < 2 then return end
    local packet = weakLink(t, onTheGround("AIR!"))
    packet.GPS, packet.Sats = { lat = 0, lon = 0 }, math.min(3, math.floor((t - 2) / 4))
    return packet
  end },
  newfix = { restart = -2, packet = function(t)
    if t < -3 then return crashed(t) end
    local packet = weakLink(t, onTheGround("AIR!"))
    local fixed = t >= 5
    packet.GPS = fixed and offset(2547 + wave(t, 9, 1), -2598) or { lat = 0, lon = 0 }
    packet.Sats = fixed and math.min(9, math.floor(t)) or 4
    return packet
  end },
  nextquad = { away = 120, packet = function(t)
    if t < -6 then return takeOff(t) end
    if t >= -3 and t < 4 then return end
    local packet = onTheGround(t < -4 and "AIR" or "AIR*")
    packet.GPS = offset(9, -7)
    if t < 0 then return packet end
    return lockingFrom(4, t, packet, offset(4 + wave(t, 9, 1), 11))
  end },
  crashback = { away = 1500, packet = function(t)
    if t < -3 then return crashed(t) end
    if t < 4 then return end
    return lockingFrom(4, t, weakLink(t, onTheGround("AIR!")), offset(2547 + wave(t, 9, 1), -2598))
  end },
  search = { packet = searching },
  searchenter = { packet = searching, enter = { 4, 13 } },
}

local scene = assert(SCENES[sceneName], "unknown scene: " .. tostring(sceneName))
local now, linked, values, current, drawn, files = 0, false, {}, {}, {}, {}
local idOf, nameOf = {}, {}
for i, name in ipairs(SENSORS) do idOf[name], nameOf[i] = i, name end

local function record(kind)
  return function(...)
    local call = { kind, ... }
    for i, v in ipairs(call) do
      if type(v) == "number" then
        assert(v % 1 == 0, "the radio only draws at whole pixels")
        call[i] = string.format("%d", v)
      end
    end
    drawn[#drawn + 1] = table.concat(call, "\t")
  end
end

local function radio()
  local env = setmetatable({}, { __index = _G })
  env.EVT_VIRTUAL_ENTER = ENTER
  env.TINSIZE, env.SMLSIZE, env.MIDSIZE = 0x100, 0x200, 0x300
  env.INVERS, env.FORCE, env.RIGHT, env.ERASE = 2, 2, 4, 4
  env.SOLID, env.DOTTED = 0xff, 0x55
  env.getTime = function() return now end
  env.getDateTime = function() return { year = 2026, mon = 12, day = 27, hour = 16, min = 24, sec = 0 } end
  env.getGeneralSettings = function() return { battMin = 6.6, battMax = 8.4, battWarn = 7.0 } end
  env.getFieldInfo = function(name) return idOf[name] and { id = idOf[name], name = name } end
  env.getValue = function(source)
    if source == "tx-voltage" then return 7.9 end
    local value = values[nameOf[source]]
    return linked and value ~= nil and value or 0
  end
  env.getSourceValue = function(source)
    local name = nameOf[source]
    return values[name], current[name] or false, current[name] or false
  end
  env.lcd = {
    clear = function() drawn = {} end,
    drawText = function(x, y, text, flags) record("text")(x, y, flags or 0, text) end,
    drawFilledRectangle = record("fill"),
    drawRectangle = record("rect"),
    drawLine = record("line"),
  }
  env.io = {
    open = function(path, mode)
      if mode == "w" then files[path] = "" end
      return files[path] and { path = path }
    end,
    write = function(file, text) files[file.path] = files[file.path] .. text end,
    read = function(file) return files[file.path] end,
    close = function() end,
  }
  values, current, drawn = {}, {}, {}
  local script = assert(loadfile(scriptPath, "t", env))()
  if script.init then script.init() end
  return script
end

local script, restarted, pressed = radio(), false, 0
local first = -10 * TICKS_PER_SECOND
local nextFrame = 0
for tick = first, seconds * TICKS_PER_SECOND - 1, TICKS_PER_CALL do
  local t = tick / TICKS_PER_SECOND
  now = tick - first + (t >= 0 and scene.away or 0) * TICKS_PER_SECOND
  if scene.restart and not restarted and t >= scene.restart then
    script, restarted = radio(), true
  end
  local packet = scene.packet(t)
  linked = packet ~= nil
  if packet then
    for name, value in pairs(packet) do values[name], current[name] = value, true end
  else
    current = {}
  end
  if script.background then script.background() end
  local event = 0
  if scene.enter and scene.enter[pressed + 1] and t >= scene.enter[pressed + 1] then
    event, pressed = ENTER, pressed + 1
  end
  script.run(event)
  if t >= nextFrame - 1e-6 then
    print(table.concat(drawn, "\n"))
    print("frame")
    nextFrame = nextFrame + frameTime
  end
end
