-- Recovr: crash-recovery QR code for EdgeTX 128x64 B&W radios (Jumper T20 V2)
-- Scan the QR with a phone camera -> "lat,lon" of the last known position as plain text.
-- Telemetry: ExpressLRS + Betaflight or INAV (sensors GPS, GAlt/Alt, Sats, FM, Capa).
-- (tools/qr_tables.py writes the QR tables: edit the settings below, not the tables)
-- Runs on EdgeTX 2.9/2.10 (Lua 5.2) and 2.11+ (Lua 5.3, 32-bit numbers).

-- ======================= settings =======================
local OLED      = true   -- true: OLED (lit pixel = white). false: classic LCD
local SAVE_FILE = "/SCRIPTS/TELEMETRY/recovr.dat" -- last fix, shown after a radio reboot (nil = off)
local CRASH_FILE = "/SCRIPTS/TELEMETRY/recovr_crash.dat" -- last 3 crash positions, shown with ENTER (nil = off)
local SAVE_T    = 500    -- while live, the file is rewritten at most every 5 s (if moved)
local HOME_SATS = 5      -- satellites needed before a position may become "home"
local REENC_M   = 3      -- live QR is rebuilt only if the drone moved more than this (m)
local REENC_T   = 500    -- ...and at most every 500 x 10 ms = 5 s
local SAMPLE_T  = 40     -- telemetry sampling period, 10 ms ticks (must stay < 100)
local REHOME_M  = 30     -- lost within this of home = landed: a new link clears the position, arming = new home
-- ========================================================

local getValue, getTime, getFieldInfo = getValue, getTime, getFieldInfo
local byte, find, fmt, match = string.byte, string.find, string.format, string.match
local floor, sqrt, cos, abs = math.floor, math.sqrt, math.cos, math.abs
local bxor = bit32.bxor
local clear, text, fill, line = lcd.clear, lcd.drawText, lcd.drawFilledRectangle, lcd.drawLine
local TIN, SML, MID, DBL, INV, RGT, BLD = TINSIZE or 0x100, SMLSIZE, MIDSIZE, DBLSIZE, INVERS, RIGHT, BOLD
local FRC, ERS, DOT = FORCE, ERASE, DOTTED
local ENT = EVT_VIRTUAL_ENTER
local QBG, QFG = FRC, ERS                -- QR light background / dark modules
if not OLED then QBG, QFG = ERS, FRC end

-- ---------------------------------------------------------------- QR tables
-- V2 (25x25), ECC Q (repairs 11 of 44 codewords), byte mode, mask 0, baked by tools/qr_tables.py.
-- Payload "lat,lon", 15..20 chars: 20 is all this version holds.
local ORD  = "\199\007\198\016\191\009\190\000\183\007\182\016\175\009\174\000\167\007\166\016\159\009\158\000\151\007\150\016\143\009\142\000\135\007\134\016\127\009~\000w\007v\016o\009n\000g\007f\016_\009^\000W\007V\016O\009N\000N\012N\006V\004V\010^\012^\006f\004f\010n\012n\006v\004v\010~\012~\006\134\004\134\010\142\012\142\006\150\004\150\010\158\012\158\006\166\004\166\010\174\012\174\006\182\004\182\010\190\012\190\006\198\004\198\010\198\007\197\016\190\009\189\000\182\007\181\016\174\009\173\000~\009}\000v\007u\016n\009m\000f\007e\016^\009]\000V\007U\016N\009M\000M\012M\006U\004U\010]\012]\006e\004e\010m\012m\006u\004u\010}\012}\006\173\012\173\006\181\004\181\010\189\012\189\006\197\004\197\010\197\007\196\016\189\009\188\000\181\007\180\016\173\009\172\000\164\016\156\000\148\016\140\000\132\016}\009|\000u\007t\016m\009l\000e\007d\016]\009\092\000U\007T\016M\009L\000E\007D\016=\009<\000-\009,\000%\007$\016\029\009\028\000\021\007\020\016\013\009\012\000\005\007\004\016\004\004\004\010\012\012\012\006\020\004\020\010\028\012\028\006$\004$\010,\012,\006<\012<\006D\004D\010L\012L\006T\004T\010\092\012\092\006d\004d\010l\012l\006t\004t\010|\012|\006\132\004\132\010\140\012\140\006\148\004\148\010\156\012\156\006\164\004\164\010\172\012\172\006\180\004\180\010\188\012\188\006\196\004\196\010\196\007\195\016\188\009\187\000\180\007\179\016\172\009\171\000\164\007\163\016\156\009\155\000\148\007\147\016\140\009\139\000\132\007\131\016|\009{\000t\007s\016l\009k\000d\007c\016\092\009[\000T\007S\016L\009K\000D\007C\016<\009;\000,\009+\000$\007#\016\028\009\027\000\020\007\019\016\012\009\011\000\004\007\003\016\003\004\003\010\011\012\011\006\019\004\019\010\027\012\027\006#\004#\010+\012+\006;\012;\006C\004C\010K\012K\006S\004S\010[\012[\006c\004c\010k\012k\006s\004s\010{\012{\006\131\004\131\010\139\012\139\006\147\004\147\010\155\012\155\006\163\004\163\010\171\012\171\006\179\004\179\010\187\012\187\006\195\004\195\010\131\007\130\016{\009z\000s\007r\016k\009j\000c\007b\016[\009Z\000S\007R\016K\009J\000J\006J\009R\010R\007Z\006Z\009b\010b\007j\006j\009r\010r\007z\006z\009\130\010\130\007\129\016\129\004y\000y\012q\016q\004i\000i\012a\016a\004Y\000Y\012Q\016Q\004I\000I\012I\006I\009Q\010Q\007Y\006Y\009a\010a\007i\006"   -- 44 codewords x 8 bits x (nibble index, value+8)
local BASE = "\015\007\005\005\013\015\001\000\001\004\011\010\004\000\001\000\013\005\005\005\005\007\001\000\013\005\011\010\004\007\001\000\013\005\005\005\005\007\001\000\001\004\010\010\004\000\001\000\015\007\005\005\013\015\001\000\000\000\011\010\000\000\000\000\006\013\004\005\005\015\001\000\010\010\010\010\010\010\000\000\005\005\005\005\005\005\001\000\010\010\010\010\010\010\000\000\005\005\005\005\005\005\001\000\010\010\010\010\010\010\000\000\005\005\005\005\005\005\001\000\010\010\010\010\010\010\000\000\005\005\005\005\015\005\001\000\000\000\011\010\001\011\000\000\015\007\005\005\005\005\001\000\001\004\010\010\001\011\000\000\013\005\005\005\015\005\001\000\013\005\010\010\010\010\000\000\013\005\005\005\005\005\001\000\001\004\011\010\010\010\000\000\015\007\004\005\005\005\001\000"  -- 25 rows x 8 nibbles: function patterns, format, mask
local EXPS = "\001\002\004\008\016 @\128\029:t\232\205\135\019&L\152-Z\180u\234\201\143\003\006\012\0240`\192\157'N\156%J\1485j\212\181w\238\193\159#F\140\005\010\020(P\160]\186i\210\185o\222\161_\190a\194\153/^\188e\202\137\015\030<x\240\253\231\211\187k\214\177\127\254\225\223\163[\182q\226\217\175C\134\017\034D\136\013\0264h\208\189g\206\129\031>|\248\237\199\147;v\236\197\1513f\204\133\023.\092\184m\218\169O\158!B\132\021*T\168M\154)R\164U\170I\1469r\228\213\183s\230\209\191c\198\145?~\252\229\215\179{\246\241\255\227\219\171K\1501b\196\1497n\220\165W\174A\130\0252d\200\141\007\014\0288p\224\221\167S\166Q\162Y\178y\242\249\239\195\155+V\172E\138\009\018$H\144=z\244\245\247\243\251\235\203\139\011\022,X\176}\250\233\207\131\0276l\216\173G\142\001\002\004\008\016 @\128\029:t\232\205\135\019&L\152-Z\180u\234\201\143\003\006\012\0240`\192\157'N\156%J\1485j\212\181w\238\193\159#F\140\005\010\020(P\160]\186i\210\185o\222\161_\190a\194\153/^\188e\202\137\015\030<x\240\253\231\211\187k\214\177\127\254\225\223\163[\182q\226\217\175C\134\017\034D\136\013\0264h\208\189g\206\129\031>|\248\237\199\147;v\236\197\1513f\204\133\023.\092\184m\218\169O\158!B\132\021*T\168M\154)R\164U\170I\1469r\228\213\183s\230\209\191c\198\145?~\252\229\215\179{\246\241\255\227\219\171K\1501b\196\1497n\220\165W\174A\130\0252d\200\141\007\014\0288p\224\221\167S\166Q\162Y\178y\242\249\239\195\155+V\172E\138\009\018$H\144=z\244\245\247\243\251\235\203\139\011\022,X\176}\250\233\207\131\0276l\216\173G\142"  -- GF(256) antilog, doubled
local LOGS = "\000\001\025\0022\026\198\003\2233\238\027h\199K\004d\224\0144\141\239\129\028\193i\248\200\008Lq\005\138e/\225$\015!5\147\142\218\240\018\130E\029\181\194}j'\249\185\201\154\009xM\228r\166\006\191\139bf\2210\253\226\152%\179\016\145\034\1366\208\148\206\143\150\219\189\241\210\019\092\1318F@\030B\182\163\195H~nk:(T\250\133\186=\202^\155\159\010\021y+N\212\229\172s\243\167W\007p\192\247\140\128c\013gJ\222\2371\197\254\024\227\165\153w&\184\180|\017D\146\217# \137.7?\209[\149\188\207\205\144\135\151\178\220\252\190a\242V\211\171\020*]\158\132<9SGmA\162\031-C\216\183{\164v\196\023I\236\127\012o\246l\161;R)\157U\170\251`\134\177\187\204>Z\203Y_\176\156\169\160Q\011\245\022\235zu,\215O\174\213\233\230\231\173\232t\214\244\234\168PX\175"  -- GF(256) log
local NS = {[0]="0000","1000","0100","1100","0010","1010","0110","1110",
            "0001","1001","0101","1101","0011","1011","0111","1111"}

local V, B = {}, nil             -- variable codewords, nibble matrix
local Q, nQ = {}, 0              -- packed rectangles (x + 64y + 4096w + 262144h)
local SS, SE, SI, gen, sC = {}, {}, {}, 0, 0   -- vertical merge state (array part, keys 1..31)
for i = 1, 31 do SS[i], SE[i], SI[i] = 0, 0, 0 end

-- phase 1: "lat,lon" -> 22 data codewords, then room for 22 Reed-Solomon codewords
local function encA(c)
  local m = #c                            -- 15..20 chars
  local prev = m % 16
  V[1] = 64 + (m - prev) / 16             -- byte mode, high length nibble
  for i = 1, m do
    local b = byte(c, i)
    local lo = b % 16
    V[i + 1] = prev * 16 + (b - lo) / 16
    prev = lo
  end
  V[m + 2] = prev * 16                    -- low nibble + 4-bit terminator
  local pad = 236
  for i = m + 3, 22 do V[i] = pad; pad = 253 - pad end
  for i = 23, 44 do V[i] = 0 end
end

-- phase 1b, 1c: Reed-Solomon over data codewords i0..i1 (half each frame: halves the peak)
local function encR(i0, i1)
  local e1,e2,e3,e4,e5,e6,e7,e8,e9,e10,e11,e12,e13,e14,e15,e16,e17,e18,e19,e20,e21,e22 = V[23],V[24],V[25],V[26],V[27],V[28],V[29],V[30],V[31],V[32],V[33],V[34],V[35],V[36],V[37],V[38],V[39],V[40],V[41],V[42],V[43],V[44]
  for i = i0, i1 do
    local f = bxor(V[i], e1)
    if f == 0 then
      e1,e2,e3,e4,e5,e6,e7,e8,e9,e10,e11,e12,e13,e14,e15,e16,e17,e18,e19,e20,e21,e22 = e2,e3,e4,e5,e6,e7,e8,e9,e10,e11,e12,e13,e14,e15,e16,e17,e18,e19,e20,e21,e22,0
    else
      local l = byte(LOGS, f) + 1
      e1 = bxor(e2, byte(EXPS, l + 210))
      e2 = bxor(e3, byte(EXPS, l + 171))
      e3 = bxor(e4, byte(EXPS, l + 247))
      e4 = bxor(e5, byte(EXPS, l + 242))
      e5 = bxor(e6, byte(EXPS, l + 93))
      e6 = bxor(e7, byte(EXPS, l + 230))
      e7 = bxor(e8, byte(EXPS, l + 14))
      e8 = bxor(e9, byte(EXPS, l + 109))
      e9 = bxor(e10, byte(EXPS, l + 221))
      e10 = bxor(e11, byte(EXPS, l + 53))
      e11 = bxor(e12, byte(EXPS, l + 200))
      e12 = bxor(e13, byte(EXPS, l + 74))
      e13 = bxor(e14, byte(EXPS, l + 8))
      e14 = bxor(e15, byte(EXPS, l + 172))
      e15 = bxor(e16, byte(EXPS, l + 98))
      e16 = bxor(e17, byte(EXPS, l + 80))
      e17 = bxor(e18, byte(EXPS, l + 219))
      e18 = bxor(e19, byte(EXPS, l + 134))
      e19 = bxor(e20, byte(EXPS, l + 160))
      e20 = bxor(e21, byte(EXPS, l + 105))
      e21 = bxor(e22, byte(EXPS, l + 165))
      e22 = byte(EXPS, l + 231)
    end
  end
  V[23],V[24],V[25],V[26],V[27],V[28],V[29],V[30],V[31],V[32],V[33],V[34],V[35],V[36],V[37],V[38],V[39],V[40],V[41],V[42],V[43],V[44] = e1,e2,e3,e4,e5,e6,e7,e8,e9,e10,e11,e12,e13,e14,e15,e16,e17,e18,e19,e20,e21,e22
end

-- phase 2: place the 352 bits (XOR with the mask is pre-folded into ORD)
local function encB()
  B = {}
  for o = 0, 192, 8 do                    -- 8 at a time: keeps the Lua stack small
    B[o+1], B[o+2], B[o+3], B[o+4], B[o+5], B[o+6], B[o+7], B[o+8] = byte(BASE, o + 1, o + 8)
  end
  local p = 1
  for i = 1, 44 do
    local b = V[i]
    local k1,v1,k2,v2,k3,v3,k4,v4,k5,v5,k6,v6,k7,v7,k8,v8 = byte(ORD, p, p + 15)
    p = p + 16
    if b > 127 then B[k1] = B[k1] + v1 - 8; b = b - 128 end
    if b > 63 then B[k2] = B[k2] + v2 - 8; b = b - 64 end
    if b > 31 then B[k3] = B[k3] + v3 - 8; b = b - 32 end
    if b > 15 then B[k4] = B[k4] + v4 - 8; b = b - 16 end
    if b > 7 then B[k5] = B[k5] + v5 - 8; b = b - 8 end
    if b > 3 then B[k6] = B[k6] + v6 - 8; b = b - 4 end
    if b > 1 then B[k7] = B[k7] + v7 - 8; b = b - 2 end
    if b > 0 then B[k8] = B[k8] + v8 - 8 end
  end
end

-- phase 3: dark runs per row, identical runs on consecutive rows merged.
-- Rows o0/8..o1/8, in two calls (halves the peak); n and the row stamp carry over.
local function encC(o0, o1)
  local n, st = nQ, sC
  if o0 == 0 then gen = gen + 1; n, st = 0, gen * 32 end
  for o = o0, o1, 8 do
    local s = NS[B[o+1]]..NS[B[o+2]]..NS[B[o+3]]..NS[B[o+4]]..NS[B[o+5]]..NS[B[o+6]]..NS[B[o+7]]..NS[B[o+8]]
    local i, y = 1, o * 16                -- y = 2 px * row * 64
    while true do
      local p, q = find(s, "1+", i)
      if not p then break end
      if SS[p] == st - 1 and SE[p] == q then
        local j = SI[p]
        Q[j] = Q[j] + 524288              -- one more row: h += 2 px
      else
        n = n + 1
        Q[n] = 2 * p - 2 + y + 8192 * (q - p + 1) + 524288
        SI[p], SE[p] = n, q
      end
      SS[p] = st
      i = q + 2
    end
    st = st + 1
  end
  nQ, sC = n, st
end

local function drawQR(x0, y0)
  fill(x0 - 7, y0 - 7, 64, 64, QBG)
  for i = 1, nQ do
    local v = Q[i]
    local x = v % 64; v = (v - x) / 64
    local y = v % 64; v = (v - y) / 64
    local w = v % 64
    fill(x0 + x, y0 + y, w, (v - w) / 64, QFG)
  end
end

-- ---------------------------------------------------------------- telemetry
local idG, idA, idS, idF, idQ, idM, tRes = nil, nil, nil, nil, nil, nil, -1000
local LA, LO, DALT, SATS = nil, nil, nil, 0   -- last fix, alt above home, sats
local HLA, HLO, HA                            -- home
local TLA, TLO                                -- last take-off: stays when home is cleared
local CLA, CLO                                -- home candidate (while disarmed)
local live, armed, dirty = false, nil, true   -- armed: nil until the FM sensor tells
local noFix, flew = false, false
local tFix, tS, saved = 0, -1000, nil         -- saved: "hh:mm" while showing the SD file
local oldFix = true
local MAH, oldMah, newPack = 0, true, false
local tSv, SLA, SLO = -100000, nil, nil       -- last save: time, position
local ph, PAY, PLA, PLO, QLA, QLO, tEnc = 0, nil, nil, nil, nil, nil, -100000
local HM, DAY = "--:--", "--"                 -- time and date of the last save
local crashes, pend, view = {}, nil, 0        -- lines of CRASH_FILE, one to add, one on screen
local VLA, VLO, VHLA, VHLO, VALT, VHM, VDAY   -- the crash on screen

local function fid(n) local f = getFieldInfo(n) return f and f.id end

local function fcoord(v)                      -- 5 decimals (~1 m), no %f needed
  local s = ""
  if v < 0 then s = "-"; v = -v end
  local d = v - v % 1                         -- x - x % 1 rounds down: exact, no C call
  local f = (v - d) * 100000 + 0.5; f = f - f % 1
  if f > 99999 then d = d + 1; f = 0 end
  return fmt("%s%d.%05d", s, d, f)
end

local function parse(s)
  local a, b, c, d, e, hm, day, g, h = match(s, "(%S+) (%S+) (%S+) (%S+) (%S+) (%S+) ?(%S*) ?(%S*) ?(%S*)")
  local function ok(v, m) v = tonumber(v) return v and v >= -m and v <= m and v end  -- nil, NaN, inf out
  a, b, c, d, e, g, h = ok(a, 90), ok(b, 180), ok(c, 90), ok(d, 180), ok(e, 99999), ok(g, 90), ok(h, 180)
  if not (a and b) or (a == 0 and b == 0) then return end
  if not (c and d) or (c == 0 and d == 0) then c, d = nil, nil end
  if not (g and h) then g, h = c, d end
  return a, b, c, d, e or nil, match(hm, "^%d%d:%d%d$") or "--:--", match(day, "^%d%d%.%d%d%.$") or "--", g, h
end

local function record(la, lo)
  return fcoord(LA).." "..fcoord(LO).." "..(la and fcoord(la).." "..fcoord(lo) or "0 0")
    .." "..floor((DALT or 0) + 0.5).." "..HM.." "..DAY
end

local function save()
  if not (SAVE_FILE and LA) or noFix then return end
  local f = io.open(SAVE_FILE, "w")
  if not f then return end
  local d = getDateTime()
  HM, DAY = fmt("%02d:%02d", d.hour, d.min), fmt("%02d.%02d.", d.day, d.mon)
  io.write(f, record(HLA, HLO)..(TLA and " "..fcoord(TLA).." "..fcoord(TLO) or ""))
  io.close(f)
  tSv, SLA, SLO = getTime(), LA, LO
end

local function setHome(la, lo, a)
  HLA, HLO, HA, TLA, TLO, newPack = la, lo, a, la, lo, false
end

local function near(la, lo, a, o)
  local r = REHOME_M / 111195
  return a and abs(la - a) < r and abs(lo - o) * cos(a * 0.01745329) < r
end

local function remember(s)
  local la, lo = parse(s)
  local all, out = { s }, s.."\n"
  for i = 1, #crashes do
    local a, o = parse(crashes[i])
    if #all < 3 and not near(la, lo, a, o) then
      all[#all + 1] = crashes[i]
      out = out..crashes[i].."\n"
    end
  end
  crashes = all
  local f = io.open(CRASH_FILE, "w")
  if not f then return end
  io.write(f, out)
  io.close(f)
end

-- Disarmed: Betaflight appends '*' (4.4: always; newer: ready to arm), '!' (arming
-- disabled) or '?' (GPS rescue not ready); INAV sends "OK", "WAIT" or "!ERR". Newer BF
-- sends "!FS!" armed or not: nil, as for a missing value.
local function arming(f)
  local c = type(f) == "string" and byte(f, -1)
  if not c or f == "!FS!" then return nil end
  return c ~= 42 and c ~= 33 and c ~= 63 and f ~= "OK" and f ~= "WAIT" and f ~= "!ERR"
end

local function sample(t)
  if not (idG and idA and idS and idF and idQ and idM) and t - tRes > 200 then
    tRes = t
    idG = idG or fid("GPS"); idA = idA or fid("GAlt") or fid("Alt")
    idS = idS or fid("Sats"); idF = idF or fid("FM"); idQ = idQ or fid("RQly")
    idM = idM or fid("Capa")
  end
  if not idG then return end
  if oldFix then
    local _, current = getSourceValue(idG)
    oldFix = not current
  end
  local g = getValue(idG)
  if type(g) ~= "table" then                  -- link lost: freeze last packet
    oldFix, oldMah = true, true
    if live then live = false; dirty = true; save() end
    return
  end
  if not live then                            -- a quad is linked: show only what it sends
    live, dirty, CLA, CLO, ph = true, true, nil, nil, 0
    local landed = LA and (armed == false and not flew or near(LA, LO, HLA, HLO))
    pend = CRASH_FILE and TLA and LA and not landed and not near(LA, LO, TLA, TLO) and record(TLA, TLO)
    if saved or armed == false then           -- SD fix, or link lost while disarmed (new pack,
      HLA, HLO, HA, DALT = nil                -- new quad, radio off between flights): new
    end                                       -- flight. Lost while armed: same flight, home kept
    if landed then LA, LO, QLA, saved = nil end
    noFix, flew = true, LA and flew
  end
  if idM then
    local v, current = getSourceValue(idM)
    if current then
      if oldMah and v < MAH / 2 then newPack = true end
      MAH, oldMah = v, false
    end
  end
  if pend then
    local arm, new = false, true
    if idF then
      local f
      f, new = getSourceValue(idF)
      arm = arming(f)
    end
    if new and arm ~= nil then
      if not arm then remember(pend) end
      pend = nil
    end
  end
  local s = idS and getValue(idS) or 0
  if s ~= SATS then SATS, dirty = s, true end
  local la, lo = g.lat, g.lon
  if oldFix or not la or (la == 0 and lo == 0) or la > 90 or la < -90 or lo > 180 or lo < -180 then return end
  if noFix then QLA, saved, noFix, ph = nil, nil, false, 0 end
  local a = idA and getValue(idA) or 0
  if la ~= LA or lo ~= LO then dirty = true end
  LA, LO, tFix = la, lo, t
  if idF then
    local arm = arming(getValue(idF))
    if arm == nil then arm = armed end         -- failsafe keeps the previous state
    if arm and armed == false then            -- arming seen (never guessed mid-air)
      local cla, clo = CLA or la, CLO or lo
      if not HLA or newPack or near(cla, clo, HLA, HLO) then
        setHome(cla, clo, a)                  -- last 5+ sat fix before arming; FC zeroes alt now
      else
        HA = a - (DALT or 0)                  -- re-arm (turtle): keep home, FC re-zeroed alt
      end
    end
    if arm then
      if HA then DALT = a - HA end
    elseif s >= HOME_SATS then
      CLA, CLO = la, lo
    end
    if armed ~= arm then                      -- arm: new home; disarm (landed or
      dirty = true                            -- crashed): store it now
      if armed then save() end
    end
    armed, flew = arm, flew or arm
  elseif not HA then                           -- no FM sensor: first good fix of this session is home
    if s >= HOME_SATS then setHome(la, lo, a); dirty = true end
  else
    DALT = a - HA
  end
  if t - tSv >= SAVE_T and (LA ~= SLA or LO ~= SLO) then save() end
end

-- ---------------------------------------------------------------- formatting
local function fdist(d)
  local k                                     -- whole k: (k - k % n) / n is exact
  if d < 999.5 then k = d + 0.5; return fmt("%dm", k - k % 1) end
  if d < 9995 then k = d / 10 + 0.5; k = k - k % 1 return fmt("%d.%02dkm", (k - k % 100) / 100, k % 100) end
  if d < 99950 then k = d / 100 + 0.5; k = k - k % 1 return fmt("%d.%dkm", (k - k % 10) / 10, k % 10) end
  k = d / 1000 + 0.5
  return fmt("%dkm", k - k % 1)
end

local function fage(s)                        -- at most 5 chars, same as preflt
  if s < 60 then return fmt("%ds", s) end
  local m = (s - s % 60) / 60                 -- s is whole: exact
  if s < 600 then return fmt("%dm%02ds", m, s % 60) end
  if s < 3600 then return fmt("%dm", m) end
  local h = (s - s % 3600) / 3600
  if s < 36000 then return fmt("%dh%02dm", h, m % 60) end
  return fmt("%dh", h < 9999 and h or 9999)
end

local qLQ, sLQ                                -- last LQ shown and its text
local function draw(t)
  clear()
  local la, lo, hla, hlo, up = LA, LO, HLA, HLO, DALT
  local live = live and view == 0
  if view > 0 then la, lo, hla, hlo, up = VLA, VLO, VHLA, VHLO, VALT end
  local fix, qr = la ~= nil, QLA ~= nil
  local lost = fix and not live
  local lat, lon, dist, brg, alt, age = "--", "--", "--", "", "--", ""
  local st = view > 0 and "CRASH" or saved and "SAVED" or (fix and "LOST" or "NO DATA")
  if live then                                -- linked: the link quality, as preflt and flight
    local q = idQ and getValue(idQ) or 0
    if q ~= qLQ then qLQ, sLQ = q, fmt("LQ %d", q - q % 1) end   -- a new string only on change
    st = sLQ
  end
  if fix then
    lat, lon = fcoord(la), fcoord(lo)
    local s = (t - tFix - (t - tFix) % 100) / 100
    age = view > 0 and VHM or saved or (live and s == 0 and "" or fage(s))   -- LIVE: hidden while the fix is current
  end
  if fix and hla then
    local dy = (la - hla) * 111195
    local dl = lo - hlo
    if dl > 180 then dl = dl - 360 elseif dl < -180 then dl = dl + 360 end
    local dx = dl * 111195 * cos(hla * 0.01745329)
    local d = sqrt(dx * dx + dy * dy)
    dist = fdist(d)
    if d >= 10 and d < 1000000 then           -- no bearing past 1000 km (no room)
      local ax, ay = abs(dx), abs(dy)
      local ns, ew = dy >= 0 and "N" or "S", dx >= 0 and "E" or "W"
      brg = ax < 0.4142 * ay and ns or (ay < 0.4142 * ax and ew or ns .. ew)
    end
  end
  if up then
    local h = up + 0.5; h = h - h % 1
    local sg = h > 0 and "+" or (h < 0 and "-" or "")
    h = abs(h)
    if h < 1000 then alt = fmt("%s%dm", sg, h)
    else h = h / 100 + 0.5; h = h - h % 1; alt = fmt("%s%d.%dk", sg, (h - h % 10) / 10, h % 10) end
  end
  local sats = (live and oldFix or saved and not live) and "--" or fmt("%d", SATS - SATS % 1)   -- sats are not in the file
  local distb = brg == "" and dist or dist .. " " .. brg
  local aged = age ~= ""
  if qr then drawQR(71, 7) else
    if not fix then
      text(84, 25, "NO", SML)
      if live then
        text(85, 33, "FIX", SML)
      else
        text(83, 33, "GPS", SML)
      end
    end
  end
  if live then
    text(0, 1, st, SML)
    if aged then
      text(61, 1, age, SML+RGT)
    end
  else
    if fix then
      text(1, 1, st.." "..age, SML+INV)
    else
      text(1, 1, st, SML+INV)
    end
  end
  text(0, 12, "LAT", TIN)
  text(61, 11, lat, SML+RGT)
  text(0, 21, "LON", TIN)
  text(61, 20, lon, SML+RGT)
  line(0, 30, 61, 30, DOT, FRC)
  text(0, 35, "DIST", TIN)
  text(61, 34, distb, SML+RGT)
  text(0, 45, "ALT", TIN)
  text(61, 44, alt, SML+RGT)
  text(0, 55, view > 0 and "DATE" or "SATS", TIN)
  text(61, 54, view > 0 and VDAY or sats, SML+RGT)
end

-- ---------------------------------------------------------------- QR scheduler
local tDraw, tRun = -1000, -1000

local function run(event)
  local t = getTime()
  if t - tS >= SAMPLE_T then tS = t; sample(t) end
  local due = event ~= 0 or t - tRun > 20 or t - tDraw >= 100 or (dirty and t - tDraw >= 50)
  tRun = t
  if event == ENT and #crashes > 0 then
    view = view < #crashes and view + 1 or 0
    if view > 0 then VLA, VLO, VHLA, VHLO, VALT, VHM, VDAY = parse(crashes[view]) end
    QLA, ph = nil, 0
  end
  -- A QR phase runs alone in its call: a due redraw goes first and the phase waits a call,
  -- except encC's second half (Q is half built until it ends): the redraw then waits a call.
  if ph == 5 or (ph > 0 and not due) then
    if due then tDraw = t - 100 end
    if ph == 1 then encA(PAY); encR(1, 11); ph = 2
    elseif ph == 2 then encR(12, 22); ph = 3
    elseif ph == 3 then encB(); ph = 4
    elseif ph == 4 then encC(0, 96); ph = 5
    else encC(104, 192); B = nil; ph = 0; QLA, QLO = PLA, PLO; dirty = true end
    return 0
  end
  local la, lo = LA, LO
  if view > 0 then la, lo = VLA, VLO end
  if ph == 0 and la and (la ~= QLA or lo ~= QLO) then
    local go = not QLA or not live or noFix
    if not go and t - tEnc >= REENC_T then
      local dy = abs(la - QLA) * 111195
      local dx = abs(lo - QLO) * 111195 * cos(la * 0.01745329)
      go = dx > REENC_M or dy > REENC_M
    end
    if go then
      PLA, PLO, tEnc = la, lo, t
      PAY = fcoord(la)..","..fcoord(lo)
      ph = 1
    end
  end
  if due then draw(t); tDraw = t; dirty = false end
  return 0
end

local function background()
  local t = getTime()
  if t - tS >= SAMPLE_T then tS = t; sample(t) end
end

local function read(name, n)
  local f = name and io.open(name, "r")
  if not f then return "" end
  local s = io.read(f, n)
  io.close(f)
  return s or ""
end

local function init()                         -- radio (re)boot: show the last saved fix
  local s, i = read(CRASH_FILE, 240), 1
  local line = match(s, "[^\n]+")
  while line do
    if parse(line) then crashes[#crashes + 1] = line end
    i = i + #line + 1
    line = match(s, "[^\n]+", i)
  end
  local a, b, c, d, e, hm, day, g, h = parse(read(SAVE_FILE, 96))
  if a then
    flew = true
    LA, LO, DALT, saved, HM, DAY = a, b, e, hm, hm, day
    if c then setHome(c, d, nil) end           -- for distance only
    TLA, TLO = g, h
  end
end

return { init = init, run = run, background = background }
