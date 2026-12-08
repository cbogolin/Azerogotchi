-- Azerogotchi: a Tamagotchi-style tracker for your summoned companion pet.

local ADDON = "Azerogotchi"
local DB

---------------------------------------------------------------------
-- Tuning
---------------------------------------------------------------------
local MAX_LEVEL        = 100
local HUNGER_PER_HOUR  = 12    -- fullness lost per hour while summoned (~8h to empty)
local JOY_PER_HOUR     = 8     -- happiness lost per hour while summoned
local STARVING_JOY_HIT = 10    -- extra happiness lost per hour while hungry
local SLEEP_JOY_GAIN   = 15    -- happiness gained per hour while sleeping
local AWAY_RATE        = 0.25  -- decay rate while pet is not summoned / you are offline
local AWAY_MAX_LOSS    = 50    -- most points lost to being away
local AWAY_FLOOR       = 10    -- being away never drops a stat below this
local FEED_AMOUNT      = 35
local PET_COOLDOWN     = 15    -- seconds between petting
local YARDS_PER_XP     = 150
local XP_KILL, XP_QUEST, XP_EXPLORE = 5, 10, 15
local GAME_XP_PLAYS = 10   -- mini-game plays per day that earn XP

local DEFAULTS = {
    scale = 1,
    textSize = 11,
    minimal = false,
    pixel = false,
    fontIndex = 1,
    animLevel = 2,   -- 0 = off, 1-4 = how often the pet animates
    attn = 1,        -- attention calls: 0 off, 1 icon, 2 icon + sound
    scanlines = false,
    fade = false,    -- fade the window when the mouse is away
    sfx = true,      -- button click sounds
    alpha = 1,       -- overall frame opacity
    alphas = { shell = 1, screen = 1, ink = 1, border = 1, title = 1 }, -- per-color opacity
    themeIndex = 1,
    shapeIndex = 1,
    colors = {
        shell  = {0.96, 0.62, 0.78},
        screen = {0.61, 0.74, 0.06},
        ink    = {0.06, 0.22, 0.06},
        border = {0.336, 0.217, 0.273},
        title  = {0.336, 0.217, 0.273},
    },
}

local function xpNeeded(level) return 40 + level * 20 end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function readable(v) return not (issecretvalue and issecretvalue(v)) end
local function say(msg) print("|cff9bbc0f[Azerogotchi]|r " .. msg) end
local function copyColor(c) return { c[1], c[2], c[3] } end

---------------------------------------------------------------------
-- Fonts
---------------------------------------------------------------------
-- Fonts that ship with the game client. Index 1 follows the game's own default
-- (STANDARD_TEXT_FONT, a global set by Blizzard's UI for your client language).
local FONT_CHOICES = {
    { name = "Game default",   path = nil },
    { name = "Friz Quadrata",  path = "Fonts\\FRIZQT__.TTF" },
    { name = "Arial Narrow",   path = "Fonts\\ARIALN.TTF" },
    { name = "Morpheus",       path = "Fonts\\MORPHEUS.TTF" },
    { name = "Skurri",         path = "Fonts\\skurri.ttf" },
    { name = "2002 (blocky)",  path = "Fonts\\2002.TTF" },
}

local function SetFS(fs, size)
    local choice = FONT_CHOICES[(DB and DB.fontIndex) or 1] or FONT_CHOICES[1]
    local path = choice.path or STANDARD_TEXT_FONT
    local flags = (DB and DB.pixel) and "MONOCHROME" or ""
    local ok = fs:SetFont(path, size, flags)
    if ok == false then fs:SetFont(STANDARD_TEXT_FONT, size, flags) end
end

---------------------------------------------------------------------
-- Window shapes and themes
---------------------------------------------------------------------
-- rt/rb = corner radius (top/bottom), padTop/padSide = space around the LCD,
-- btnPad = how far the bottom buttons sit from the sides. padTop includes a
-- 16px row for the icon buttons.
local SHAPES = {
    { name = "Square",  rt = 0,  rb = 0,  kind = "round",   padTop = 42, padSide = 12, btnPad = 14 },
    { name = "Rounded", rt = 22, rb = 22, kind = "round",   padTop = 46, padSide = 14, btnPad = 16 },
    { name = "Chamfer", rt = 16, rb = 16, kind = "chamfer", padTop = 44, padSide = 12, btnPad = 14 },
    { name = "Egg",     rt = 64, rb = 44, kind = "round",   padTop = 58, padSide = 18, btnPad = 22 },
    { name = "Capsule", rt = 48, rb = 48, kind = "round",   padTop = 56, padSide = 16, btnPad = 22 },
    { name = "Octagon", rt = 30, rb = 30, kind = "chamfer", padTop = 50, padSide = 16, btnPad = 22 },
}

-- shape = index into SHAPES; border/title are optional (default: dark shell)
local THEMES = {
    { name = "Classic Egg",  shape = 4, shell = {0.96, 0.62, 0.78}, screen = {0.61, 0.74, 0.06}, ink = {0.06, 0.22, 0.06} },
    { name = "Digivice",     shape = 3, shell = {0.35, 0.50, 0.72}, screen = {0.62, 0.76, 0.56}, ink = {0.08, 0.20, 0.10} },
    { name = "Giga Pet",     shape = 2, shell = {0.22, 0.68, 0.66}, screen = {0.80, 0.86, 0.58}, ink = {0.14, 0.24, 0.12} },
    { name = "Game & Watch", shape = 1, shell = {0.86, 0.70, 0.26}, screen = {0.76, 0.76, 0.70}, ink = {0.12, 0.12, 0.12} },
    { name = "Mono LCD",     shape = 1, shell = {0.16, 0.16, 0.18}, screen = {0.72, 0.78, 0.70}, ink = {0.05, 0.08, 0.05} },
    { name = "Midnight",     shape = 2, shell = {0.12, 0.14, 0.26}, screen = {0.04, 0.06, 0.14}, ink = {0.40, 0.90, 1.00},
      border = {0.30, 0.50, 0.80}, title = {0.40, 0.90, 1.00} },
    { name = "Game Boy",     shape = 2, shell = {0.72, 0.72, 0.70}, screen = {0.58, 0.69, 0.12}, ink = {0.06, 0.20, 0.06},
      border = {0.40, 0.40, 0.42}, title = {0.30, 0.10, 0.45} },
    { name = "Virtual Boy",  shape = 6, shell = {0.10, 0.02, 0.02}, screen = {0.10, 0.00, 0.00}, ink = {1.00, 0.12, 0.12},
      border = {0.55, 0.05, 0.05}, title = {1.00, 0.25, 0.25} },
    { name = "Pip-Boy",      shape = 2, shell = {0.05, 0.12, 0.05}, screen = {0.02, 0.07, 0.02}, ink = {0.25, 1.00, 0.35},
      border = {0.10, 0.50, 0.15}, title = {0.30, 1.00, 0.40} },
    { name = "Alliance",     shape = 3, shell = {0.12, 0.25, 0.55}, screen = {0.80, 0.86, 0.95}, ink = {0.08, 0.15, 0.35},
      border = {0.85, 0.68, 0.20}, title = {0.95, 0.80, 0.30} },
    { name = "Horde",        shape = 6, shell = {0.30, 0.04, 0.04}, screen = {0.85, 0.78, 0.65}, ink = {0.25, 0.05, 0.05},
      border = {0.08, 0.03, 0.03}, title = {0.90, 0.75, 0.55} },
    { name = "Goblin Gizmo", shape = 5, shell = {0.70, 0.42, 0.18}, screen = {0.80, 0.62, 0.12}, ink = {0.22, 0.10, 0.02},
      border = {0.30, 0.18, 0.08}, title = {0.95, 0.80, 0.40} },
    { name = "Sakura",       shape = 5, shell = {0.98, 0.85, 0.90}, screen = {0.95, 0.96, 0.85}, ink = {0.55, 0.25, 0.35},
      border = {0.85, 0.45, 0.60}, title = {0.80, 0.35, 0.55} },
    { name = "Frostmourne",  shape = 6, shell = {0.08, 0.14, 0.22}, screen = {0.70, 0.88, 0.95}, ink = {0.05, 0.15, 0.30},
      border = {0.40, 0.75, 1.00}, title = {0.60, 0.90, 1.00} },
}

local function ThemeColor(t, key)
    if t[key] then return { t[key][1], t[key][2], t[key][3] } end
    local sh = t.shell -- border and title default to a darkened shell color
    return { sh[1] * 0.35, sh[2] * 0.35, sh[3] * 0.35 }
end

---------------------------------------------------------------------
-- State
---------------------------------------------------------------------
local active, activeGUID, activeName
local ui, optionsFrame, infoFrame
local feedItemID, feedArmed
local walkYards = 0
local lastPet = 0
local happyUntil = 0
local faceOverride, faceUntil = nil, 0
local sleeping = false
local pendingLayout = false
local animEnd, animNext, animId, animReplayAt, finishEvent
local attnActive, lastAttnMsg, lastAttnSound = false, 0, 0
local lastLoot = 0
local ToggleOptions, ToggleInfo, UpdateInfo, TogglePicker -- defined later
local page = 1            -- 1 pet, 2 stats, 3 diary, 4 play
local lcdDiaryOffset = 0
local game = { num = nil, streak = 0, msg = nil }

---------------------------------------------------------------------
-- Growth stages, pet records, diary
---------------------------------------------------------------------
local STAGES = {
    { name = "Egg",   minLevel = 1,  scale = 1.00 },
    { name = "Baby",  minLevel = 2,  scale = 0.55 },
    { name = "Child", minLevel = 10, scale = 0.75 },
    { name = "Teen",  minLevel = 25, scale = 0.95 },
    { name = "Adult", minLevel = 50, scale = 1.15 },
}

local function StageIndex(level)
    local idx = 1
    for i, st in ipairs(STAGES) do
        if level >= st.minLevel then idx = i end
    end
    return idx
end

local function NormalizePet(p)
    p.level = p.level or 1
    p.xp = p.xp or 0
    p.hunger = p.hunger or 80
    p.happy = p.happy or 70
    p.fed = p.fed or 0
    p.lastTick = p.lastTick or time()
    p.visited = p.visited or {}
    p.zonesSeen = p.zonesSeen or {}
    p.diary = p.diary or {}
    p.born = p.born or time()
    p.kills = p.kills or 0
    p.quests = p.quests or 0
    p.explored = p.explored or 0
    p.walked = p.walked or 0
    p.petted = p.petted or 0
    p.mistakes = p.mistakes or 0
    p.cleaned = p.cleaned or 0
    p.mess = p.mess or 0
    p.sick = p.sick or false
    p.restSecs = p.restSecs or 0
    p.starveSecs = p.starveSecs or 0
    p.messSecs = p.messSecs or 0
    p.comfort = p.comfort or 0
    p.gamesWon = p.gamesWon or 0
    p.bestStreak = p.bestStreak or 0
    p.gamePlays = p.gamePlays or 0
    return p
end

local function NewPetRecord()
    return NormalizePet({ level = 1, xp = 0, hunger = 80, happy = 70 })
end

local function Diary(text)
    local p = active
    if not p then return end
    table.insert(p.diary, 1, { t = time(), text = text })
    while #p.diary > 60 do table.remove(p.diary) end
    if UpdateInfo then UpdateInfo() end
end

---------------------------------------------------------------------
-- Palette (derived from the three user-chosen colors)
---------------------------------------------------------------------
local function Palette()
    local c = DB.colors
    local sh, sc, ink = c.shell, c.screen, c.ink
    local edge  = c.border or { sh[1] * 0.35, sh[2] * 0.35, sh[3] * 0.35 }
    local hover = { edge[1] + (sh[1] - edge[1]) * 0.4,
                    edge[2] + (sh[2] - edge[2]) * 0.4,
                    edge[3] + (sh[3] - edge[3]) * 0.4 }
    local empty = { sc[1] * 0.9, sc[2] * 0.9, sc[3] * 0.9 }
    return { shell = sh, screen = sc, ink = ink, edge = edge, hover = hover, empty = empty,
             title = c.title or edge, a = DB.alphas }
end

---------------------------------------------------------------------
-- Pixel sprites made from colored squares
---------------------------------------------------------------------
local function BuildSprite(parent, rows, sq, frameType)
    local f = CreateFrame(frameType or "Frame", nil, parent)
    f:SetSize(#rows[1] * sq, #rows * sq)
    f.sq = {}
    for r, row in ipairs(rows) do
        for c = 1, #row do
            local ch = row:sub(c, c)
            if ch ~= "." then
                local t = f:CreateTexture(nil, "ARTWORK")
                t:SetSize(sq, sq)
                t:SetPoint("TOPLEFT", (c - 1) * sq, -(r - 1) * sq)
                t.ch = ch
                f.sq[#f.sq + 1] = t
            end
        end
    end
    return f
end

local function ColorSprite(f, map)
    for _, t in ipairs(f.sq) do
        local c = map[t.ch]
        if c then t:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end
    end
end

local GEAR = { "..#.#..", ".#####.", "##...##", ".#...#.", "##...##", ".#####.", "..#.#.." }
local INFO = { "..###..", "..###..", ".......", ".####..", "..###..", "..###..", ".#####." }
local MESS = { "...#...", "..###..", ".#####.", ".#####.", "#######" }
local PAW  = { "#.#.#.#", ".......", "..###..", ".#####.", ".#####.", "..###.." }
local MINI = { ".......", ".......", ".......", ".......", ".......", "#######", "#######" }
local MAXI = { "#######", "#.....#", "#.....#", "#.....#", "#.....#", "#.....#", "#######" }
local ATTN = { "##", "##", "##", "##", "..", "##" }
local EGG = {
    "....###....",
    "...#####...",
    "..#######..",
    "..###o###..",
    ".#########.",
    ".#o#####o#.",
    ".#########.",
    ".####o####.",
    "..#######..",
    "...#####...",
}

---------------------------------------------------------------------
-- UI refresh
---------------------------------------------------------------------
local function SetBar(row, frac)
    local P = Palette()
    frac = clamp(frac, 0, 1)
    local filled = frac > 0 and math.max(1, math.floor(frac * 10 + 0.5)) or 0
    for i, seg in ipairs(row.segs) do
        local c = (i <= filled) and P.ink or P.empty
        local a = (i <= filled) and P.a.ink or P.a.screen
        seg:SetColorTexture(c[1], c[2], c[3], a)
    end
end

local function NeedsAttention()
    local p = active
    if not p or sleeping or StageIndex(p.level) == 1 then return false end
    return p.hunger < 25 or p.happy < 25 or p.sick or p.mess >= 2
end

local function Face()
    local now = GetTime()
    if faceOverride and now < faceUntil then return faceOverride end
    if now < happyUntil then return "(^3^)" end
    if not active then return DB.minimal and "zZ" or "(-.-)zZ" end
    if sleeping then return DB.minimal and "zZ" or "(-.-)zZ" end
    if StageIndex(active.level) == 1 then return "(o)" end
    if active.sick then return "(x_x)" end
    if active.hunger < 20 then return "(o_O)" end
    if active.happy < 25 then return "(;_;)" end
    if active.happy >= 75 then return "(^o^)" end
    return "(-_-)"
end

local PAGE_NAMES = { "PET", "STATS", "DIARY", "PLAY" }

local function PageText()
    local p = active
    if not p then return "No pet summoned." end
    local si = StageIndex(p.level)
    if page == 2 then
        local m = p.mistakes or 0
        local grade = (m <= 2 and "A") or (m <= 6 and "B") or (m <= 12 and "C") or "D"
        local status = "Healthy"
        if si == 1 then status = "Egg"
        elseif sleeping then status = "Sleeping"
        elseif p.sick then status = "SICK" end
        return table.concat({
            "TRAINING",
            ("STR %d   STA %d"):format(math.floor((p.kills or 0) * 0.2), math.floor((p.walked or 0) / 500)),
            ("CUR %d   BOND %d"):format(
                math.floor((p.explored or 0) + (p.quests or 0) * 0.5),
                math.floor((p.petted or 0) + (p.fed or 0) * 0.3)),
            ("CARE %s   MESS %d"):format(grade, p.mess or 0),
            "STATUS " .. status,
            p.title and ("FORM " .. string.upper(p.title)) or "",
        }, "\n")
    elseif page == 3 then
        local d = {}
        for i = lcdDiaryOffset + 1, #p.diary do
            local e = p.diary[i]
            d[#d + 1] = date("%m/%d", e.t) .. " " .. e.text
        end
        if #d == 0 then return "Nothing yet." end
        return table.concat(d, "\n")
    else -- play
        if si == 1 then return "Too young to play!\nHatch the egg first." end
        local today = date("%Y%m%d")
        local plays = (p.gameDay == today) and (p.gamePlays or 0) or 0
        if not game.num then game.num = math.random(1, 9) end
        return table.concat({
            "HIGHER OR LOWER?",
            "NOW: " .. game.num,
            ("STREAK %d  BEST %d"):format(game.streak, p.bestStreak or 0),
            ("XP PLAYS %d/%d"):format(math.min(plays, GAME_XP_PLAYS), GAME_XP_PLAYS),
            game.msg or "",
        }, "\n")
    end
end

local function UpdateUI()
    if not ui then return end
    local p = active
    local showPet = (page == 1) or DB.minimal

    ui.pageText:SetShown(not showPet)
    ui.gameUp:Hide()
    ui.gameDown:Hide()
    ui.face:SetShown(showPet)

    if not p then
        ui.name:SetText("NO PET")
        ui.level:SetText(DB.minimal and "" or "Summon a companion")
        ui.model:Hide()
        ui.egg:Hide()
        ui.face:SetText(Face())
        SetBar(ui.food, 0); SetBar(ui.joy, 0); SetBar(ui.exp, 0)
        for _, m in ipairs(ui.mess) do m:Hide() end
        ui.attn:Hide()
        ui.dim:Hide()
        if not showPet then ui.pageText:SetText(PageText()) end
        return
    end

    local si = StageIndex(p.level)
    ui.name:SetText(string.upper(activeName or "PET"))
    if DB.minimal then
        ui.level:SetText("LV " .. p.level)
    else
        local t = "LV " .. p.level .. " " .. string.upper(STAGES[si].name)
        if p.title then t = t .. " " .. string.upper(p.title) end
        ui.level:SetText(t)
    end
    ui.face:SetText(Face())
    SetBar(ui.food, p.hunger / 100)
    SetBar(ui.joy, p.happy / 100)
    if p.level >= MAX_LEVEL then
        SetBar(ui.exp, 1)
    else
        SetBar(ui.exp, p.xp / xpNeeded(p.level))
    end

    ui.egg:SetShown(si == 1 and showPet and not DB.minimal)
    ui.model:SetShown(si > 1 and showPet and not DB.minimal)
    ui.dim:SetShown(sleeping)
    for i, m in ipairs(ui.mess) do
        m:SetShown(showPet and si > 1 and i <= p.mess)
    end
    ui.attn:SetShown(DB.attn > 0 and NeedsAttention())

    if not showPet then
        ui.pageText:SetMaxLines(math.max(1, (ui.maxLines or 6) - (page == 4 and 2 or 0)))
        ui.pageText:SetText(PageText())
        if page == 4 and si > 1 then
            ui.gameUp:Show()
            ui.gameDown:Show()
        end
    end
end

---------------------------------------------------------------------
-- Window shape: drawn from colored strips so corners can be rounded
---------------------------------------------------------------------
local function ShapeRows(W, H, shape)
    local rows = {}
    local step = 2
    local function inset(y, r, kind)
        if r <= 0 or y >= r then return 0 end
        if kind == "chamfer" then return r - y end
        local dy = r - y
        return r - math.sqrt(math.max(0, r * r - dy * dy))
    end
    local rt = math.min(shape.rt, H / 2)
    local rb = math.min(shape.rb, H / 2)

    local y = 0
    while y < rt do
        rows[#rows + 1] = { y0 = y, y1 = math.min(y + step, rt),
                            inset = inset(y + step / 2, rt, shape.kind) }
        y = y + step
    end
    if H - rb > rt then
        rows[#rows + 1] = { y0 = rt, y1 = H - rb, inset = 0 }
    end
    local bottoms = {}
    local yb = 0
    while yb < rb do
        bottoms[#bottoms + 1] = { y0 = H - math.min(yb + step, rb), y1 = H - yb,
                                  inset = inset(yb + step / 2, rb, shape.kind) }
        yb = yb + step
    end
    for i = #bottoms, 1, -1 do rows[#rows + 1] = bottoms[i] end
    return rows
end

local function HideShell()
    for _, t in ipairs(ui.edgeTex) do t:Hide() end
    for _, t in ipairs(ui.fillTex) do t:Hide() end
    ui.edgeCount, ui.fillCount = 0, 0
end

local function RebuildShell(W, H)
    local shape = SHAPES[DB.shapeIndex] or SHAPES[1]
    local rows = ShapeRows(W, H, shape)
    local e, f = 0, 0
    local B = 3 -- border thickness

    local function edge(x0, y0, x1, y1)
        if x1 <= x0 or y1 <= y0 then return end
        e = e + 1
        local t = ui.edgeTex[e]
        if not t then
            t = ui.shell:CreateTexture(nil, "BACKGROUND", nil, -8)
            ui.edgeTex[e] = t
        end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", ui.shell, "TOPLEFT", x0, -y0)
        t:SetSize(x1 - x0, y1 - y0)
        t:Show()
    end
    local function fill(x0, y0, x1, y1)
        if x1 <= x0 or y1 <= y0 then return end
        f = f + 1
        local t = ui.fillTex[f]
        if not t then
            t = ui.shell:CreateTexture(nil, "BACKGROUND", nil, -7)
            ui.fillTex[f] = t
        end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", ui.shell, "TOPLEFT", x0, -y0)
        t:SetSize(x1 - x0, y1 - y0)
        t:Show()
    end

    for _, r in ipairs(rows) do
        local y0, y1, inset = r.y0, r.y1, r.inset
        -- border ring (so translucent shells don't double-blend)
        local ey0, ey1 = y0, y1
        if ey0 < B then
            local cut = math.min(ey1, B)
            edge(inset, ey0, W - inset, cut)
            ey0 = cut
        end
        if ey1 > H - B then
            local cut = math.max(ey0, H - B)
            edge(inset, cut, W - inset, ey1)
            ey1 = cut
        end
        if ey1 > ey0 then
            edge(inset, ey0, inset + B, ey1)
            edge(W - inset - B, ey0, W - inset, ey1)
        end
        -- body fill
        fill(inset + B, math.max(y0, B), W - inset - B, math.min(y1, H - B))
    end

    for i = e + 1, #ui.edgeTex do ui.edgeTex[i]:Hide() end
    for i = f + 1, #ui.fillTex do ui.fillTex[i]:Hide() end
    ui.edgeCount, ui.fillCount = e, f
end

local function RebuildScan(w, h)
    local n = DB.scanlines and math.floor((h - 6) / 3) or 0
    for i = 1, n do
        local t = ui.scan[i]
        if not t then
            t = ui.lcd:CreateTexture(nil, "OVERLAY", nil, 3)
            t:SetColorTexture(0, 0, 0, 0.13)
            ui.scan[i] = t
        end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", ui.lcd, "TOPLEFT", 3, -(5 + (i - 1) * 3))
        t:SetSize(w - 6, 1)
        t:Show()
    end
    for i = n + 1, #ui.scan do ui.scan[i]:Hide() end
end

---------------------------------------------------------------------
-- Style (colors + fonts): safe to apply in combat
---------------------------------------------------------------------
local function ApplyFonts()
    if not ui then return end
    local base = DB.textSize
    for _, e in ipairs(ui.fonts) do
        SetFS(e.fs, math.max(6, base + e.off))
    end
end

local function ApplyStyle()
    if not ui then return end
    local P = Palette()
    local a = P.a

    ui.shell:SetAlpha(DB.alpha)
    ui.curAlpha = DB.alpha

    for i = 1, ui.edgeCount do
        ui.edgeTex[i]:SetColorTexture(P.edge[1], P.edge[2], P.edge[3], a.border)
    end
    for i = 1, ui.fillCount do
        ui.fillTex[i]:SetColorTexture(P.shell[1], P.shell[2], P.shell[3], a.shell)
    end

    ui.lcd:SetBackdropColor(P.screen[1], P.screen[2], P.screen[3], a.screen)
    ui.lcd:SetBackdropBorderColor(P.ink[1], P.ink[2], P.ink[3], a.ink)

    ApplyFonts()
    for _, e in ipairs(ui.fonts) do
        if e.ink then e.fs:SetTextColor(P.ink[1], P.ink[2], P.ink[3], a.ink) end
    end
    ui.title:SetTextColor(P.title[1], P.title[2], P.title[3], a.title)

    for _, b in ipairs(ui.styled) do
        b.bg:SetColorTexture(P.edge[1], P.edge[2], P.edge[3], a.shell)
    end

    local lcdMap = {
        ["#"] = { P.ink[1], P.ink[2], P.ink[3], a.ink },
        ["o"] = { P.empty[1], P.empty[2], P.empty[3], a.screen },
    }
    for _, sp in ipairs(ui.lcdSprites) do ColorSprite(sp, lcdMap) end

    local gc = DB.minimal and { 1, 1, 1, 1 } or { P.title[1], P.title[2], P.title[3], a.title }
    for _, sp in ipairs(ui.icons) do ColorSprite(sp, { ["#"] = gc }) end
    ColorSprite(ui.attn, { ["#"] = { 0.9, 0.1, 0.1, 1 } })

    UpdateUI()
end

---------------------------------------------------------------------
-- Layout (sizes, scale, shape, minimal mode): needs to wait for combat to
-- end, because the Feed button is a secure frame.
---------------------------------------------------------------------
local function SavePos()
    local p, _, rp, x, y = ui.shell:GetPoint()
    if p then DB.pos = { p, rp, x, y } end
end

local function PlaceBar(row, y, size, pitch, startX, labelX)
    row.label:ClearAllPoints()
    row.label:SetPoint("TOPLEFT", ui.lcd, "TOPLEFT", labelX, y)
    for i, seg in ipairs(row.segs) do
        seg:SetSize(size, size)
        seg:ClearAllPoints()
        seg:SetPoint("TOPLEFT", ui.lcd, "TOPLEFT", startX + (i - 1) * pitch, y + 1)
    end
end

local function ApplyLayout()
    if not ui then return end
    if InCombatLockdown() then
        pendingLayout = true
        if optionsFrame then optionsFrame.note:Show() end
        return
    end
    pendingLayout = false
    if optionsFrame then optionsFrame.note:Hide() end

    local shell, lcd = ui.shell, ui.lcd
    local base = DB.textSize

    -- Fonts first, so the text measurements below are correct
    ApplyFonts()

    -- Scale, keeping the window centered where it was
    local oldScale, newScale = shell:GetScale(), DB.scale
    if math.abs(oldScale - newScale) > 0.001 then
        local x, y = shell:GetCenter()
        shell:SetScale(newScale)
        if x and y then
            shell:ClearAllPoints()
            shell:SetPoint("CENTER", UIParent, "BOTTOMLEFT",
                x * oldScale / newScale, y * oldScale / newScale)
            SavePos()
        end
    end

    local labelW = ui.food.label:GetStringWidth() or 30

    -- Works out bar block size/spacing so 10 blocks always fit in `avail` pixels
    local function BarMetrics(labelX, avail, wantPitch, rowH, pad)
        local startX = labelX + labelW + 6
        local pitch = math.min(wantPitch, (avail - startX - 8) / 10)
        local size = clamp(pitch - 3, 4, rowH - pad)
        return startX, pitch, size
    end

    local function Put(btn, rel, x, y, point)
        btn:ClearAllPoints()
        btn:SetPoint(point or "TOPRIGHT", shell, rel or "TOPRIGHT", x, y)
    end

    if DB.minimal then
        page = 1
        local w = clamp(190 + (base - 11) * 14, 170, 340)
        local headH = base + 3
        local rowH = base + 3
        local barsTop = 6 + headH + 6
        local bh = math.max(20, base + 9)
        local h = barsTop + 3 * rowH + 6 + bh + 8

        shell:SetSize(w, h)
        HideShell()
        lcd:ClearAllPoints()
        lcd:SetAllPoints(shell)
        ui.title:Hide()
        ui.pageText:Hide()

        ui.face:ClearAllPoints()
        ui.face:SetPoint("TOPLEFT", lcd, "TOPLEFT", 8, -6)
        ui.name:ClearAllPoints()
        ui.name:SetPoint("LEFT", ui.face, "RIGHT", 4, 0)
        ui.name:SetJustifyH("LEFT")
        ui.name:SetWidth(math.max(40, w - 24 - base * 3.4 - base * 4))
        ui.level:ClearAllPoints()
        ui.level:SetPoint("TOPRIGHT", lcd, "TOPRIGHT", -8, -6)
        ui.level:SetJustifyH("RIGHT")

        local startX, pitch, size = BarMetrics(8, w, 11, rowH, 4)
        PlaceBar(ui.food, -barsTop,              size, pitch, startX, 8)
        PlaceBar(ui.joy,  -(barsTop + rowH),     size, pitch, startX, 8)
        PlaceBar(ui.exp,  -(barsTop + 2 * rowH), size, pitch, startX, 8)

        for i, m in ipairs(ui.mess) do
            m:ClearAllPoints()
            m:SetPoint("TOPRIGHT", lcd, "TOPRIGHT", -8, -(barsTop + (i - 1) * rowH))
        end

        local bw = (w - 24) / 2
        ui.feed:ClearAllPoints()
        ui.feed:SetSize(bw, bh)
        ui.feed:SetPoint("BOTTOMLEFT", shell, "BOTTOMLEFT", 8, 8)
        ui.petBtn:ClearAllPoints()
        ui.petBtn:SetSize(bw, bh)
        ui.petBtn:SetPoint("BOTTOMRIGHT", shell, "BOTTOMRIGHT", -8, 8)

        -- Icons sit just above the strip
        Put(ui.gear,   "TOPRIGHT", 0,   3, "BOTTOMRIGHT")
        Put(ui.pick,   "TOPRIGHT", -18, 3, "BOTTOMRIGHT")
        Put(ui.maxBtn, "TOPRIGHT", -36, 3, "BOTTOMRIGHT")
        ui.pageBtn:Hide()
        ui.minBtn:Hide()
        ui.maxBtn:Show()

        RebuildScan(w, h)
    else
        local shape = SHAPES[DB.shapeIndex] or SHAPES[1]
        local padT, padS = shape.padTop, shape.padSide
        local nameH, levelH, faceH = base + 3, base + 1, base + 3
        local rowH = base + 5
        local bw = math.max(80, base * 5.2 + 16)
        local btnH = math.max(26, base + 12)
        local btnPad = shape.btnPad
        local shellW = math.max(200 + (padS - 12) * 2, 2 * bw + 2 * btnPad + 8)
        local lcdW = shellW - 2 * padS

        local levelY = 8 + nameH + 2
        local modelY = levelY + levelH + 4
        local faceY = modelY + 86 + 2
        local areaBottom = faceY + faceH
        local barsTop = areaBottom + 6
        local lcdH = barsTop + 3 * rowH + 4
        local shellH = padT + lcdH + 14 + btnH + 14

        shell:SetSize(shellW, shellH)
        RebuildShell(shellW, shellH)
        lcd:ClearAllPoints()
        lcd:SetPoint("TOPLEFT", shell, "TOPLEFT", padS, -padT)
        lcd:SetSize(lcdW, lcdH)
        ui.title:Show()

        ui.name:ClearAllPoints()
        ui.name:SetPoint("TOP", lcd, "TOP", 0, -8)
        ui.name:SetJustifyH("CENTER")
        ui.name:SetWidth(lcdW - 16)
        ui.level:ClearAllPoints()
        ui.level:SetPoint("TOP", lcd, "TOP", 0, -levelY)
        ui.level:SetJustifyH("CENTER")
        ui.model:ClearAllPoints()
        ui.model:SetPoint("TOP", lcd, "TOP", 0, -modelY)
        ui.eggY = modelY + 13
        ui.egg:ClearAllPoints()
        ui.egg:SetPoint("TOP", lcd, "TOP", 0, -ui.eggY)
        ui.face:ClearAllPoints()
        ui.face:SetPoint("TOP", lcd, "TOP", 0, -faceY)

        -- In-window pages (stats / diary / play) use the model + face area
        ui.maxLines = math.max(1, math.floor((areaBottom - modelY) / (base + 3)))
        ui.pageText:ClearAllPoints()
        ui.pageText:SetPoint("TOPLEFT", lcd, "TOPLEFT", 8, -modelY)
        ui.pageText:SetWidth(lcdW - 16)
        local gw = (lcdW - 24) / 2
        ui.gameUp:ClearAllPoints()
        ui.gameUp:SetSize(gw, 18)
        ui.gameUp:SetPoint("TOPLEFT", lcd, "TOPLEFT", 8, -(areaBottom - 20))
        ui.gameDown:ClearAllPoints()
        ui.gameDown:SetSize(gw, 18)
        ui.gameDown:SetPoint("TOPRIGHT", lcd, "TOPRIGHT", -8, -(areaBottom - 20))

        local startX, pitch, size = BarMetrics(8, lcdW, 12, rowH, 5)
        PlaceBar(ui.food, -barsTop,              size, pitch, startX, 8)
        PlaceBar(ui.joy,  -(barsTop + rowH),     size, pitch, startX, 8)
        PlaceBar(ui.exp,  -(barsTop + 2 * rowH), size, pitch, startX, 8)

        for i, m in ipairs(ui.mess) do
            m:ClearAllPoints()
            m:SetPoint("TOPRIGHT", lcd, "TOPRIGHT", -8, -(modelY + 8 + (i - 1) * 18))
        end

        ui.feed:ClearAllPoints()
        ui.feed:SetSize(bw, btnH)
        ui.feed:SetPoint("BOTTOMLEFT", shell, "BOTTOMLEFT", btnPad, 14)
        ui.petBtn:ClearAllPoints()
        ui.petBtn:SetSize(bw, btnH)
        ui.petBtn:SetPoint("BOTTOMRIGHT", shell, "BOTTOMRIGHT", -btnPad, 14)

        -- Icon row between the title and the screen, right-aligned
        local iy = -(padT - 18)
        Put(ui.gear,    "TOPRIGHT", -padS,        iy)
        Put(ui.pageBtn, "TOPRIGHT", -(padS + 18), iy)
        Put(ui.pick,    "TOPRIGHT", -(padS + 36), iy)
        Put(ui.minBtn,  "TOPRIGHT", -(padS + 54), iy)
        ui.pageBtn:Show()
        ui.minBtn:Show()
        ui.maxBtn:Hide()

        RebuildScan(lcdW, lcdH)
    end

    ApplyStyle()
end

---------------------------------------------------------------------
-- Pet animations
-- SetAnimation plays once and then the model freezes, so we replay it
-- until its time is up and then send the model back to idle (0).
---------------------------------------------------------------------
local ANIMS = {
    { id = 4,  dur = 8.0, w = 3 }, -- walk
    { id = 5,  dur = 5.0, w = 2 }, -- run
    { id = 60, dur = 3.0, w = 2 }, -- talk
    { id = 67, dur = 3.0, w = 2 }, -- wave
    { id = 69, dur = 6.0, w = 2 }, -- dance
    { id = 70, dur = 3.0, w = 1 }, -- laugh
    { id = 38, dur = 2.5, w = 1 }, -- jump
    { id = 61, dur = 4.0, w = 1 }, -- eat
}
local SLEEP_ANIM = 71
local ANIM_RANGES = { [1] = { 60, 120 }, [2] = { 30, 60 }, [3] = { 12, 30 }, [4] = { 4, 12 } }
local ANIM_LABELS = { [0] = "Off", "Rare", "Sometimes", "Often", "Lively" }

local function RandomInterval()
    local r = ANIM_RANGES[DB.animLevel]
    if not r then return 60 end
    return r[1] + math.random() * (r[2] - r[1])
end

local function ScheduleAnim()
    animNext = GetTime() + RandomInterval()
end

local function PlayAnim(id, dur)
    if not ui or not ui.model:IsShown() then return end
    animId = id
    pcall(ui.model.SetAnimation, ui.model, id)
    animEnd = GetTime() + dur
    animReplayAt = GetTime() + 1.5
end

local function PickAnim()
    local total = 0
    for _, a in ipairs(ANIMS) do total = total + a.w end
    local roll = math.random() * total
    for _, a in ipairs(ANIMS) do
        roll = roll - a.w
        if roll <= 0 then return a end
    end
    return ANIMS[1]
end

-- One-off reactions (feeding, petting, leveling up...), only if animations are on
local function ReactAnim(id, dur)
    if not DB or DB.animLevel <= 0 or sleeping then return end
    PlayAnim(id, dur)
    animNext = math.max(animNext or 0, GetTime() + dur + 3)
end

local function TickAnimation()
    if not ui or not DB then return end
    local now = GetTime()

    -- Sleeping pets play the sleep animation for as long as they're asleep
    if sleeping and active and ui.model:IsShown() then
        if animId ~= SLEEP_ANIM then PlayAnim(SLEEP_ANIM, 3600) end
    elseif animId == SLEEP_ANIM then
        animEnd = now -- woke up
    end

    if animEnd and now >= animEnd then
        animEnd, animId = nil, nil
        pcall(ui.model.SetAnimation, ui.model, 0) -- back to idle
    end
    -- Fallback for clients that don't send OnAnimFinished: replay on a timer
    if animId and animEnd and not finishEvent and animReplayAt and now >= animReplayAt then
        pcall(ui.model.SetAnimation, ui.model, animId)
        animReplayAt = now + 1.5
    end

    if sleeping or DB.animLevel <= 0 or not active or DB.minimal or not ui.model:IsShown() then return end
    if not animNext then ScheduleAnim() return end
    if not animEnd and now >= animNext then
        local a = PickAnim()
        PlayAnim(a.id, a.dur)
        animNext = now + a.dur + RandomInterval()
    end
end

---------------------------------------------------------------------
-- Stage changes, evolution, XP
---------------------------------------------------------------------
local function ApplyModelScale()
    if not ui or not active then return end
    local st = STAGES[StageIndex(active.level)]
    pcall(ui.model.SetModelScale, ui.model, st.scale)
end

local function Evolve(si)
    local p = active
    local scores = {
        Glutton   = (p.fed or 0) * 1,
        Explorer  = (p.explored or 0) * 2,
        Fighter   = (p.kills or 0) * 0.25,
        Cuddlebug = (p.petted or 0) * 2,
    }
    local best, bestV = nil, 0
    for k, v in pairs(scores) do
        if v > bestV then best, bestV = k, v end
    end
    if (p.mistakes or 0) >= 6 and (p.mistakes * 3) > bestV then best = "Scruffy" end
    p.title = best or "Newcomer"
    Diary(("Evolved into a %s %s!"):format(p.title, STAGES[si].name))
    say(("%s evolved into a %s %s!"):format(activeName or "Your pet", p.title, STAGES[si].name))
end

local function OnStageChange(si)
    local st = STAGES[si]
    local nm = activeName or "Your pet"
    if si == 2 then
        Diary("Hatched from its egg!")
        say(nm .. " hatched from its egg!")
    else
        Diary("Grew into a " .. st.name .. ".")
        say(("%s grew into a %s!"):format(nm, st.name))
    end
    if si >= 4 then Evolve(si) end
    UpdateUI()
    ApplyModelScale()
    ReactAnim(68, 5)
end

local function AddXP(base, joy)
    local p = active
    if not p then return end
    local mult = 1
    if p.sick or p.hunger < 20 then mult = 0.5 elseif p.happy >= 80 then mult = 1.25 end
    p.happy = clamp(p.happy + (joy or 0), 0, 100)
    if p.level >= MAX_LEVEL then return end
    p.xp = p.xp + base * mult
    while p.level < MAX_LEVEL and p.xp >= xpNeeded(p.level) do
        local oldStage = StageIndex(p.level)
        p.xp = p.xp - xpNeeded(p.level)
        p.level = p.level + 1
        say(("%s reached level %d!"):format(activeName or "Your pet", p.level))
        if p.level % 5 == 0 then Diary("Reached level " .. p.level .. ".") end
        if SOUNDKIT and SOUNDKIT.UI_LEGENDARY_LOOT_TOAST then
            PlaySound(SOUNDKIT.UI_LEGENDARY_LOOT_TOAST)
        end
        happyUntil = GetTime() + 3
        local newStage = StageIndex(p.level)
        if newStage > oldStage then
            OnStageChange(newStage)
        else
            ReactAnim(69, 6)
        end
    end
end

---------------------------------------------------------------------
-- Sickness
---------------------------------------------------------------------
local function GetSick()
    local p = active
    if not p or p.sick then return end
    p.sick = true
    p.restSecs, p.comfort = 0, 0
    p.mistakes = (p.mistakes or 0) + 1
    Diary("Got sick from neglect.")
    say((activeName or "Your pet") .. " is sick! Pet it a few times, or let it rest at an inn.")
end

local function Cure(how)
    local p = active
    if not p or not p.sick then return end
    p.sick = false
    p.restSecs, p.comfort = 0, 0
    Diary("Recovered (" .. how .. ").")
    say((activeName or "Your pet") .. " is feeling better!")
end

---------------------------------------------------------------------
-- Feeding (secure button: /use needs a real click)
---------------------------------------------------------------------
local FOOD_MODES = { "First in bags", "Most plentiful", "Cheapest" }
local ignoreClickUntil = 0

local function FoodName(id)
    return (C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or ("item " .. id)
end

-- Every distinct Food & Drink item in your bags, in bag order
local function ScanFoods()
    local list, seen = {}, {}
    if not C_Container then return list end
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id and not seen[id] then
                local _, _, _, _, _, classID, subID = C_Item.GetItemInfoInstant(id)
                if classID == 0 and subID == 5 then -- Food & Drink
                    seen[id] = true
                    list[#list + 1] = id
                end
            end
        end
    end
    return list
end

local function FindFood()
    -- 1. The food you chose yourself, if you still have some
    if DB.foodID and C_Item.GetItemCount(DB.foodID) > 0 then return DB.foodID end
    -- 2. Otherwise pick automatically
    local list = ScanFoods()
    if #list == 0 then return nil end
    local mode = DB.foodMode or 1
    local best = list[1]
    if mode == 2 then
        local bestN = -1
        for _, id in ipairs(list) do
            local n = C_Item.GetItemCount(id)
            if n > bestN then best, bestN = id, n end
        end
    elseif mode == 3 then
        local bestP = math.huge
        for _, id in ipairs(list) do
            local price = select(11, C_Item.GetItemInfo(id)) -- vendor sell price
            if price and price < bestP then best, bestP = id, price end
        end
    end
    return best
end

local function FoodLabel()
    if not DB.foodID then return "Auto" end
    local n = FoodName(DB.foodID)
    if C_Item.GetItemCount(DB.foodID) == 0 then n = n .. " (none)" end
    return n
end

local function RefreshFood()
    if not ui or InCombatLockdown() then return end
    feedItemID = FindFood()
    if feedItemID then
        ui.feed:SetAttribute("macrotext", "/use item:" .. feedItemID)
        ui.feed.label:SetText("FEED x" .. C_Item.GetItemCount(feedItemID))
    else
        ui.feed:SetAttribute("macrotext", "")
        ui.feed.label:SetText("NO FOOD")
    end
end

-- Drop a food item from your bags onto the Feed button to choose it
local function ReceiveFood()
    local kind, id = GetCursorInfo()
    if kind ~= "item" or not id then return end
    ignoreClickUntil = GetTime() + 0.4 -- the drop also counts as a click; ignore that
    local _, _, _, _, _, classID, subID = C_Item.GetItemInfoInstant(id)
    if classID == 0 and subID == 5 then
        DB.foodID = id
        ClearCursor()
        say("Feed button will now use " .. FoodName(id) .. ".")
        RefreshFood()
        if optionsFrame and optionsFrame.refresh then optionsFrame.refresh() end
    else
        say("That isn't food or drink.")
    end
end

local function Feed()
    if not active then return end
    active.hunger = clamp(active.hunger + FEED_AMOUNT, 0, 100)
    active.happy  = clamp(active.happy + 3, 0, 100)
    active.fed    = (active.fed or 0) + 1
    if not active.messDue then
        active.messDue = time() + math.random(60, 150) -- what goes in must come out
    end
    happyUntil = GetTime() + 2
    ReactAnim(61, 4)
    say((activeName or "Your pet") .. " munches happily!")
    UpdateUI()
end

---------------------------------------------------------------------
-- Tracking the summoned pet
---------------------------------------------------------------------
local function ActivatePet(guid, p)
    -- Catch-up decay for time spent away (offline or unsummoned), at a reduced rate.
    local away = time() - (p.lastTick or time())
    if away > 60 and StageIndex(p.level) > 1 then
        local hours = away / 3600
        local hLoss = math.min(hours * HUNGER_PER_HOUR * AWAY_RATE, AWAY_MAX_LOSS)
        local jLoss = math.min(hours * JOY_PER_HOUR * AWAY_RATE, AWAY_MAX_LOSS)
        p.hunger = math.max(math.min(p.hunger, AWAY_FLOOR), p.hunger - hLoss)
        p.happy  = math.max(math.min(p.happy,  AWAY_FLOOR), p.happy  - jLoss)
    end
    p.lastTick = time()
end

local function RefreshPet()
    if not DB then return end
    if not (C_PetJournal and C_PetJournal.GetSummonedPetGUID) then return end

    local guid = C_PetJournal.GetSummonedPetGUID()
    if guid == activeGUID then UpdateUI() return end

    if not guid then
        activeGUID, active, activeName = nil, nil, nil
        sleeping = false
        UpdateUI()
        return
    end

    local speciesID, customName, _, _, _, displayID, _, name, _, _, creatureID =
        C_PetJournal.GetPetInfoByPetID(guid)
    if not speciesID then
        C_Timer.After(1, RefreshPet) -- pet data not loaded yet
        return
    end

    activeGUID = guid
    game.num, game.streak, game.msg = nil, 0, nil
    lcdDiaryOffset = 0
    local isNew = DB.pets[guid] == nil
    DB.pets[guid] = NormalizePet(DB.pets[guid] or {})
    active = DB.pets[guid]
    activeName = customName or name
    ActivatePet(guid, active)
    if isNew then Diary("You summoned " .. (activeName or "this pet") .. " for the first time.") end

    if ui then
        pcall(function()
            ui.model:ClearModel()
            if displayID and displayID > 0 then
                ui.model:SetDisplayInfo(displayID)
            elseif creatureID then
                ui.model:SetCreature(creatureID)
            end
            ui.model:SetFacing(0.5)
        end)
        ApplyModelScale()
        animEnd, animId = nil, nil
        ScheduleAnim()
    end
    RefreshFood()
    UpdateUI()
end

---------------------------------------------------------------------
-- Building the main UI
---------------------------------------------------------------------
local function StyleButton(btn, text)
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    btn.bg = bg
    local fs = btn:CreateFontString(nil, "OVERLAY")
    SetFS(fs, 11)
    fs:SetPoint("CENTER")
    fs:SetText(text)
    fs:SetTextColor(1, 0.95, 0.9)
    btn.label = fs
    btn:HookScript("OnEnter", function()
        local P = Palette()
        bg:SetColorTexture(P.hover[1], P.hover[2], P.hover[3], P.a.shell)
    end)
    btn:HookScript("OnLeave", function()
        local P = Palette()
        bg:SetColorTexture(P.edge[1], P.edge[2], P.edge[3], P.a.shell)
    end)
end

local function MakeBar(parent, label, fonts)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    SetFS(fs, 10) -- must have a font before SetText
    fs:SetText(label)
    table.insert(fonts, { fs = fs, off = -1, ink = true })
    local row = { label = fs, segs = {} }
    for i = 1, 10 do
        row.segs[i] = parent:CreateTexture(nil, "ARTWORK")
    end
    return row
end

local function IconTooltip(btn, text)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(text)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------
-- Sounds, mini-game, page switching, minimize
---------------------------------------------------------------------
local function Click()
    if DB and DB.sfx and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    end
end

local function GamePlay(dir)
    local p = active
    if not p then return end
    if sleeping then say((activeName or "Your pet") .. " is sleeping. Shh!") return end
    if StageIndex(p.level) == 1 then return end
    if not game.num then game.num = math.random(1, 9) end

    local nxt = math.random(1, 9)
    while nxt == game.num do nxt = math.random(1, 9) end
    local old = game.num
    game.num = nxt
    local win = (dir > 0 and nxt > old) or (dir < 0 and nxt < old)

    local today = date("%Y%m%d")
    if p.gameDay ~= today then p.gameDay = today; p.gamePlays = 0 end
    p.gamePlays = (p.gamePlays or 0) + 1

    if win then
        game.streak = game.streak + 1
        p.bestStreak = math.max(p.bestStreak or 0, game.streak)
        p.gamesWon = (p.gamesWon or 0) + 1
        p.happy = clamp(p.happy + 4, 0, 100)
        if p.gamePlays <= GAME_XP_PLAYS then AddXP(4, 0) end
        game.msg = ("%d > %d  WIN!"):format(old, nxt)
        happyUntil = GetTime() + 2
    else
        game.streak = 0
        p.happy = clamp(p.happy + 1, 0, 100)
        game.msg = ("%d > %d  MISS"):format(old, nxt)
    end
    Click()
    UpdateUI()
end

local function CyclePage(dir)
    if DB.minimal then return end
    page = ((page - 1 + (dir or 1)) % #PAGE_NAMES) + 1
    lcdDiaryOffset = 0
    Click()
    UpdateUI()
end

local function ToggleMinimal()
    DB.minimal = not DB.minimal
    if DB.minimal then page = 1 end
    ApplyLayout()
    if optionsFrame and optionsFrame.refresh then optionsFrame.refresh() end
    Click()
end

---------------------------------------------------------------------
-- Building the main UI
---------------------------------------------------------------------
local function BuildUI()
    local fonts = {}
    local function NewFS(parent, off, ink)
        local fs = parent:CreateFontString(nil, "OVERLAY")
        SetFS(fs, 11 + off) -- must have a font before SetText
        table.insert(fonts, { fs = fs, off = off, ink = ink })
        return fs
    end

    local shell = CreateFrame("Frame", "AzerogotchiFrame", UIParent)
    shell:SetSize(200, 280)
    shell:SetClampedToScreen(true)
    shell:SetMovable(true)
    shell:EnableMouse(true)
    shell:RegisterForDrag("LeftButton")
    shell:SetScale(DB.scale)

    local pos = DB.pos
    if pos then
        shell:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        shell:SetPoint("CENTER", UIParent, "CENTER", 350, 0)
    end
    shell:SetScript("OnDragStart", function(self)
        if not InCombatLockdown() then self:StartMoving() end
    end)
    shell:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePos()
    end)

    local title = NewFS(shell, 0, false)
    title:SetPoint("TOP", 0, -8)
    title:SetText("AZEROGOTCHI")

    local lcd = CreateFrame("Frame", nil, shell, "BackdropTemplate")
    lcd:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8",
                      edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 3 })
    -- The screen forwards dragging to the window and scrolls the diary page
    lcd:EnableMouse(true)
    lcd:EnableMouseWheel(true)
    lcd:RegisterForDrag("LeftButton")
    lcd:SetScript("OnDragStart", function()
        if not InCombatLockdown() then shell:StartMoving() end
    end)
    lcd:SetScript("OnDragStop", function()
        shell:StopMovingOrSizing()
        SavePos()
    end)
    lcd:SetScript("OnMouseWheel", function(_, delta)
        if page == 3 and active then
            lcdDiaryOffset = clamp(lcdDiaryOffset - delta, 0, math.max(0, #active.diary - 1))
            UpdateUI()
        end
    end)

    local name  = NewFS(lcd, 1, true)
    name:SetWordWrap(false)
    local level = NewFS(lcd, -1, true)
    level:SetWordWrap(false)
    local face  = NewFS(lcd, 1, true)

    local pageText = NewFS(lcd, -1, true)
    pageText:SetJustifyH("LEFT")
    pageText:SetJustifyV("TOP")
    pageText:SetSpacing(2)
    pageText:Hide()

    local model = CreateFrame("PlayerModel", nil, lcd)
    model:SetPoint("TOP", lcd, "TOP", 0, -36)
    model:SetSize(120, 86)
    model:Hide()
    -- When one cycle of an animation finishes, play it again until its time is up.
    pcall(model.SetScript, model, "OnAnimFinished", function()
        finishEvent = true
        if animId and animEnd and GetTime() < animEnd then
            pcall(model.SetAnimation, model, animId)
        end
    end)

    ui = { shell = shell, lcd = lcd, title = title, name = name, level = level,
           face = face, model = model, fonts = fonts, pageText = pageText,
           edgeTex = {}, fillTex = {}, edgeCount = 0, fillCount = 0,
           lcdSprites = {}, icons = {}, mess = {}, scan = {}, styled = {}, maxLines = 6 }
    ui.food = MakeBar(lcd, "FOOD", fonts)
    ui.joy  = MakeBar(lcd, "JOY",  fonts)
    ui.exp  = MakeBar(lcd, "EXP",  fonts)

    -- Egg sprite (shown until the pet hatches at level 2)
    local egg = BuildSprite(lcd, EGG, 6)
    egg:Hide()
    ui.egg = egg
    table.insert(ui.lcdSprites, egg)

    -- Sleep overlay
    local dim = lcd:CreateTexture(nil, "OVERLAY")
    dim:SetAllPoints()
    dim:SetColorTexture(0, 0, 0, 0.3)
    dim:Hide()
    ui.dim = dim

    -- Messes (click to clean)
    for i = 1, 3 do
        local m = BuildSprite(lcd, MESS, 2, "Button")
        m:SetFrameLevel(lcd:GetFrameLevel() + 5)
        m:SetHitRectInsets(-4, -4, -4, -4)
        m:Hide()
        IconTooltip(m, "Click to clean up")
        m:SetScript("OnClick", function()
            if not active or active.mess <= 0 then return end
            active.mess = active.mess - 1
            active.cleaned = (active.cleaned or 0) + 1
            active.happy = clamp(active.happy + 2, 0, 100)
            Click()
            UpdateUI()
        end)
        ui.mess[i] = m
        table.insert(ui.lcdSprites, m)
    end

    -- Attention "!" (sits just left of the window)
    local attn = BuildSprite(shell, ATTN, 3)
    attn:SetPoint("RIGHT", shell, "LEFT", -4, 0)
    attn:Hide()
    ui.attn = attn

    -- Mini-game buttons (shown on the PLAY page)
    local function GameButton(text, dir)
        local b = CreateFrame("Button", nil, lcd)
        b:SetFrameLevel(lcd:GetFrameLevel() + 5)
        StyleButton(b, text)
        table.insert(fonts, { fs = b.label, off = -1, ink = false })
        b:SetScript("OnClick", function() GamePlay(dir) end)
        b:Hide()
        table.insert(ui.styled, b)
        return b
    end
    ui.gameUp = GameButton("HIGHER", 1)
    ui.gameDown = GameButton("LOWER", -1)

    -- Feed: secure button so /use works on a real click
    local feed = CreateFrame("Button", "AzerogotchiFeedButton", shell, "SecureActionButtonTemplate")
    feed:RegisterForClicks("LeftButtonUp")
    feed:SetAttribute("useOnKeyDown", false)
    feed:SetAttribute("type", "macro")
    feed:SetAttribute("macrotext", "")
    StyleButton(feed, "NO FOOD")
    table.insert(fonts, { fs = feed.label, off = 0, ink = false })
    table.insert(ui.styled, feed)
    feed:SetScript("PreClick", function()
        feedArmed = false
        if GetCursorInfo() or GetTime() < ignoreClickUntil then
            ReceiveFood()
            if not InCombatLockdown() then feed:SetAttribute("macrotext", "") end
            return
        end
        if not active then say("Summon a companion pet first.") return end
        if StageIndex(active.level) == 1 then say("An egg doesn't eat!") return end
        if not feedItemID then say("No food in your bags (or set one with /azg food <itemID>).") return end
        if active.hunger >= 90 then
            say((activeName or "Your pet") .. " isn't hungry.")
            if not InCombatLockdown() then feed:SetAttribute("macrotext", "") end
            return
        end
        feedArmed = true
        if not InCombatLockdown() then
            feed:SetAttribute("macrotext", "/use item:" .. feedItemID)
        end
    end)
    feed:SetScript("PostClick", function()
        if feedArmed then Feed() Click() feedArmed = false end
        C_Timer.After(0.5, RefreshFood)
    end)
    ui.feed = feed
    feed:SetScript("OnReceiveDrag", ReceiveFood)
    feed:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Feed")
        GameTooltip:AddLine("Food: " .. (feedItemID and FoodName(feedItemID) or "none in bags"), 1, 1, 1)
        GameTooltip:AddLine("Drag a food item here to choose it.", 0.7, 0.7, 0.7)
        GameTooltip:AddLine("More choices: settings > Feeding", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    feed:HookScript("OnLeave", function() GameTooltip:Hide() end)

    -- Pet: plain button
    local petBtn = CreateFrame("Button", nil, shell)
    StyleButton(petBtn, "PET")
    table.insert(fonts, { fs = petBtn.label, off = 0, ink = false })
    table.insert(ui.styled, petBtn)
    petBtn:SetScript("OnClick", function()
        if not active then say("Summon a companion pet first.") return end
        if sleeping then say((activeName or "Your pet") .. " is sleeping. Shh!") return end
        local now = GetTime()
        local cd = active.sick and 3 or PET_COOLDOWN
        if now - lastPet < cd then
            say((activeName or "Your pet") .. " needs a moment.")
            return
        end
        lastPet = now
        active.petted = (active.petted or 0) + 1
        active.happy = clamp(active.happy + 6, 0, 100)
        happyUntil = now + 2
        ReactAnim(70, 3)
        Click()
        if active.sick then
            active.comfort = (active.comfort or 0) + 1
            if active.comfort >= 3 then Cure("comforted") end
        end
        UpdateUI()
    end)
    ui.petBtn = petBtn

    -- Icon buttons ---------------------------------------------------
    local function Icon(rows, tip, onClick)
        local b = BuildSprite(shell, rows, 2, "Button")
        b:SetFrameLevel(shell:GetFrameLevel() + 5)
        IconTooltip(b, tip)
        b:SetScript("OnClick", onClick)
        return b
    end

    ui.gear = Icon(GEAR, "Azerogotchi settings", function() ToggleOptions() end)
    ui.pick = Icon(PAW, "Switch pets", function() TogglePicker() end)
    ui.minBtn = Icon(MINI, "Minimize", ToggleMinimal)
    ui.maxBtn = Icon(MAXI, "Restore full view", ToggleMinimal)

    -- Page button: pet / stats / diary / play. Right-click goes back a page,
    -- shift-click opens the separate Pet Info window.
    local pageBtn = BuildSprite(shell, INFO, 2, "Button")
    pageBtn:SetFrameLevel(shell:GetFrameLevel() + 5)
    pageBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    pageBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Page: " .. PAGE_NAMES[page])
        GameTooltip:AddLine("Click: next page   Right-click: previous", 1, 1, 1)
        GameTooltip:AddLine("Shift-click: Pet Info window", 1, 1, 1)
        GameTooltip:Show()
    end)
    pageBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pageBtn:SetScript("OnClick", function(_, button)
        if IsShiftKeyDown() then ToggleInfo()
        elseif button == "RightButton" then CyclePage(-1)
        else CyclePage(1) end
    end)
    ui.pageBtn = pageBtn

    ui.icons = { ui.gear, ui.pick, ui.minBtn, ui.maxBtn, pageBtn }
    ui.maxBtn:Hide()

    if DB.hidden then shell:Hide() end
    ApplyLayout()
end

---------------------------------------------------------------------
-- Pet info window: stats, training and diary
---------------------------------------------------------------------
local DIALOG_BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 8, right = 8, top = 8, bottom = 8 },
}

local diaryOffset = 0
local DIARY_LINES = 8

local function BuildInfo()
    local f = CreateFrame("Frame", "AzerogotchiInfo", UIParent, "BackdropTemplate")
    f:SetSize(310, 410)
    f:SetPoint("CENTER", -320, 0)
    f:SetFrameStrata("HIGH")
    f:SetBackdrop(DIALOG_BACKDROP)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    table.insert(UISpecialFrames, "AzerogotchiInfo")
    f:Hide()

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -16)
    title:SetText("Pet Info")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)

    f.info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.info:SetPoint("TOPLEFT", 22, -42)
    f.info:SetWidth(266)
    f.info:SetJustifyH("LEFT")
    f.info:SetJustifyV("TOP")
    f.info:SetSpacing(3)

    f.dhdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.dhdr:SetPoint("TOPLEFT", 22, -246)
    f.dhdr:SetText("Diary (scroll for older)")

    f.diary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.diary:SetPoint("TOPLEFT", 22, -266)
    f.diary:SetWidth(266)
    f.diary:SetJustifyH("LEFT")
    f.diary:SetJustifyV("TOP")
    f.diary:SetSpacing(2)
    f.diary:SetMaxLines(11)

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        local n = active and #active.diary or 0
        diaryOffset = clamp(diaryOffset - delta, 0, math.max(0, n - DIARY_LINES))
        UpdateInfo()
    end)
    f:SetScript("OnShow", function() diaryOffset = 0 UpdateInfo() end)

    infoFrame = f
    return f
end

UpdateInfo = function()
    if not infoFrame or not infoFrame:IsShown() then return end
    local p = active
    if not p then
        infoFrame.info:SetText("No pet summoned.\nSummon a companion to see its stats.")
        infoFrame.diary:SetText("")
        return
    end

    local si = StageIndex(p.level)
    local xpText = (p.level >= MAX_LEVEL) and "MAX" or ("%d/%d"):format(math.floor(p.xp), xpNeeded(p.level))
    local status = "Healthy"
    if si == 1 then status = "Egg"
    elseif sleeping then status = "Sleeping"
    elseif p.sick then status = "|cffff5050Sick|r" end

    local m = p.mistakes or 0
    local grade = (m <= 2 and "A") or (m <= 6 and "B") or (m <= 12 and "C") or "D"

    local lines = {
        ("|cffffd100%s|r  %s %s"):format(activeName or "Pet", STAGES[si].name, p.title or ""),
        ("Level %d   XP %s"):format(p.level, xpText),
        "Together since " .. date("%b %d, %Y", p.born),
        ("Status: %s    Mess: %d"):format(status, p.mess or 0),
        ("Care grade: %s  (mistakes %d, cleaned %d)"):format(grade, m, p.cleaned or 0),
        "",
        "|cffffd100Training|r",
        ("STR  %d   (kills %d)"):format(math.floor((p.kills or 0) * 0.2), p.kills or 0),
        ("STA  %d   (walked %d yd)"):format(math.floor((p.walked or 0) / 500), math.floor(p.walked or 0)),
        ("CUR  %d   (explored %d, quests %d)"):format(
            math.floor((p.explored or 0) + (p.quests or 0) * 0.5), p.explored or 0, p.quests or 0),
        ("BOND %d   (petted %d, fed %d)"):format(
            math.floor((p.petted or 0) + (p.fed or 0) * 0.3), p.petted or 0, p.fed or 0),
    }
    infoFrame.info:SetText(table.concat(lines, "\n"))

    local d = {}
    for i = diaryOffset + 1, math.min(#p.diary, diaryOffset + DIARY_LINES) do
        local e = p.diary[i]
        d[#d + 1] = ("|cff9bbc0f%s|r  %s"):format(date("%b %d", e.t), e.text)
    end
    if #d == 0 then d[1] = "Nothing yet." end
    infoFrame.diary:SetText(table.concat(d, "\n"))
end

ToggleInfo = function()
    if not DB then return end
    local f = infoFrame or BuildInfo()
    f:SetShown(not f:IsShown())
end

---------------------------------------------------------------------
-- Pet picker: switch between the pets you've raised
-- Rows are secure macro buttons (/summonpet <GUID>), so they work from
-- an addon. They can only be updated out of combat.
---------------------------------------------------------------------
local pickerFrame
local pickerOffset = 0
local PICK_ROWS = 8

local function PickerList()
    local list = {}
    if not (C_PetJournal and C_PetJournal.GetPetInfoByPetID) then return list end
    for guid, p in pairs(DB.pets) do
        local speciesID, customName, _, _, _, _, _, name, icon = C_PetJournal.GetPetInfoByPetID(guid)
        if speciesID then
            list[#list + 1] = { guid = guid, name = customName or name or "Pet",
                                icon = icon, p = p, last = p.lastTick or 0 }
        end
    end
    table.sort(list, function(a, b) return a.last > b.last end)
    return list
end

local function RefreshPicker()
    if not pickerFrame or InCombatLockdown() then return end
    local list = PickerList()
    local total = #list + 1 -- first entry is "Random pet"
    pickerOffset = clamp(pickerOffset, 0, math.max(0, total - PICK_ROWS))
    for i = 1, PICK_ROWS do
        local idx = pickerOffset + i
        local r = pickerFrame.rows[i]
        if idx > total then
            r:Hide()
        elseif idx == 1 then
            r:SetAttribute("macrotext", "/randompet")
            r.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
            r.name:SetText("Random pet")
            r.name:SetTextColor(0.8, 0.8, 0.8)
            r.meta:SetText("")
            r:Show()
        else
            local e = list[idx - 1]
            local si = StageIndex(e.p.level)
            r:SetAttribute("macrotext", "/summonpet " .. e.guid)
            r.icon:SetTexture(e.icon)
            r.name:SetText(e.name)
            if e.guid == activeGUID then r.name:SetTextColor(1, 0.82, 0)
            else r.name:SetTextColor(1, 1, 1) end
            r.meta:SetText(("Lv %d %s"):format(e.p.level, STAGES[si].name))
            r:Show()
        end
    end
    pickerFrame.hint:SetText(total > PICK_ROWS and "Scroll for more" or "")
end

local function BuildPicker()
    local f = CreateFrame("Frame", "AzerogotchiPicker", UIParent, "BackdropTemplate")
    f:SetSize(236, PICK_ROWS * 24 + 28)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0, 0, 0, 0.92)
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, d)
        pickerOffset = math.max(0, pickerOffset - d)
        RefreshPicker()
    end)
    table.insert(UISpecialFrames, "AzerogotchiPicker")
    f:Hide()

    f.rows = {}
    for i = 1, PICK_ROWS do
        local r = CreateFrame("Button", nil, f, "SecureActionButtonTemplate")
        r:SetSize(220, 22)
        r:SetPoint("TOPLEFT", 8, -8 - (i - 1) * 24)
        r:RegisterForClicks("LeftButtonUp")
        r:SetAttribute("useOnKeyDown", false)
        r:SetAttribute("type", "macro")
        r:SetAttribute("macrotext", "")
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 2, 0)
        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.name:SetWidth(120)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.meta = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.meta:SetPoint("RIGHT", -4, 0)
        r.meta:SetJustifyH("RIGHT")
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.15)
        r:SetScript("PostClick", function()
            Click()
            if not InCombatLockdown() then f:Hide() end
        end)
        r:Hide()
        f.rows[i] = r
    end

    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hint:SetPoint("BOTTOM", 0, 8)

    pickerFrame = f
    return f
end

TogglePicker = function()
    if not DB or not ui then return end
    if InCombatLockdown() then say("Can't switch pets during combat.") return end
    local f = pickerFrame or BuildPicker()
    if f:IsShown() then
        f:Hide()
    else
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", ui.shell, "BOTTOMLEFT", 0, -4)
        pickerOffset = 0
        RefreshPicker()
        f:Show()
    end
end

---------------------------------------------------------------------
-- Options window (scrollable)
---------------------------------------------------------------------
local function PickColor(key, swatch)
    local prev = copyColor(DB.colors[key])
    local function onChange()
        local r, g, b = ColorPickerFrame:GetColorRGB()
        DB.colors[key] = { r, g, b }
        swatch.refresh()
        ApplyStyle()
    end
    local function onCancel()
        DB.colors[key] = copyColor(prev)
        swatch.refresh()
        ApplyStyle()
    end
    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow({
            r = prev[1], g = prev[2], b = prev[3], hasOpacity = false,
            swatchFunc = onChange, cancelFunc = onCancel,
        })
    else
        ColorPickerFrame.func = onChange
        ColorPickerFrame.cancelFunc = onCancel
        ColorPickerFrame.hasOpacity = false
        ColorPickerFrame:SetColorRGB(prev[1], prev[2], prev[3])
        ColorPickerFrame:Hide()
        ColorPickerFrame:Show()
    end
end

local function MakeSwatch(parent, label, key, y)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", 20, y - 5)
    fs:SetText(label)

    local b = CreateFrame("Button", nil, parent)
    b:SetSize(24, 24)
    b:SetPoint("TOPRIGHT", -20, y)
    local border = b:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0, 0, 0, 1)
    local tex = b:CreateTexture(nil, "ARTWORK")
    tex:SetPoint("TOPLEFT", 2, -2)
    tex:SetPoint("BOTTOMRIGHT", -2, 2)
    b:SetScript("OnClick", function() PickColor(key, b) end)

    -- Mini opacity slider for this color
    local pct = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pct:SetPoint("TOPLEFT", 206, y - 7)
    pct:SetWidth(34)
    pct:SetJustifyH("LEFT")

    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(100, 14)
    s:SetPoint("TOPLEFT", 100, y - 5)
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(3)
    track:SetColorTexture(0.25, 0.25, 0.25, 1)
    s:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local th = s:GetThumbTexture()
    th:SetSize(6, 14)
    th:SetVertexColor(1, 0.82, 0)
    s:SetMinMaxValues(0, 1)
    s:SetValueStep(0.05)
    s:SetObeyStepOnDrag(true)

    local refreshing = false
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / 0.05 + 0.5) * 0.05
        pct:SetText(("%d%%"):format(v * 100 + 0.5))
        if not refreshing then
            DB.alphas[key] = v
            ApplyStyle()
        end
    end)

    b.refresh = function()
        local c = DB.colors[key]
        tex:SetColorTexture(c[1], c[2], c[3], 1)
        refreshing = true
        s:SetValue(DB.alphas[key])
        pct:SetText(("%d%%"):format(DB.alphas[key] * 100 + 0.5))
        refreshing = false
    end
    b.refresh()
    return b
end

local function MakeSlider(parent, label, minV, maxV, step, y, get, set, fmt)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", 20, y)
    fs:SetText(label)
    local val = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    val:SetPoint("TOPRIGHT", -20, y)

    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(250, 16)
    s:SetPoint("TOPLEFT", 20, y - 20)
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)
    track:SetColorTexture(0.25, 0.25, 0.25, 1)
    s:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local th = s:GetThumbTexture()
    th:SetSize(10, 16)
    th:SetVertexColor(1, 0.82, 0)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    s:SetObeyStepOnDrag(true)

    local refreshing = false
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        val:SetText(fmt(v))
        if not refreshing then set(v) end
    end)
    s.refresh = function()
        refreshing = true
        s:SetValue(get())
        val:SetText(fmt(get()))
        refreshing = false
    end
    s.refresh()
    return s
end

local function MakeCheck(parent, label, y, get, set)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", 14, y)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    fs:SetText(label)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    cb.refresh = function() cb:SetChecked(get()) end
    return cb
end

-- "< name >" selector
local function MakeCycle(parent, label, y, getName, step)
    local fl = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fl:SetPoint("TOPLEFT", 20, y - 4)
    fl:SetText(label)
    local nextB = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    nextB:SetSize(24, 22)
    nextB:SetPoint("TOPRIGHT", -20, y)
    nextB:SetText(">")
    local fname = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fname:SetPoint("RIGHT", nextB, "LEFT", -6, 0)
    fname:SetWidth(120)
    fname:SetJustifyH("CENTER")
    fname:SetWordWrap(false)
    local prevB = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    prevB:SetSize(24, 22)
    prevB:SetPoint("RIGHT", fname, "LEFT", -6, 0)
    prevB:SetText("<")
    local c = {}
    c.refresh = function() fname:SetText(getName()) end
    nextB:SetScript("OnClick", function() step(1) c.refresh() end)
    prevB:SetScript("OnClick", function() step(-1) c.refresh() end)
    c.refresh()
    return c
end

local function BuildOptions()
    local o = CreateFrame("Frame", "AzerogotchiOptions", UIParent, "BackdropTemplate")
    o:SetSize(340, 540)
    o:SetPoint("CENTER")
    o:SetFrameStrata("HIGH")
    o:SetBackdrop(DIALOG_BACKDROP)
    o:SetMovable(true)
    o:EnableMouse(true)
    o:SetClampedToScreen(true)
    o:RegisterForDrag("LeftButton")
    o:SetScript("OnDragStart", o.StartMoving)
    o:SetScript("OnDragStop", o.StopMovingOrSizing)
    table.insert(UISpecialFrames, "AzerogotchiOptions")
    o:Hide()

    local title = o:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -16)
    title:SetText("Azerogotchi Settings")
    local close = CreateFrame("Button", nil, o, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)

    -- Scrollable content area
    local CONTENT_H = 870
    local VIEW_H = 540 - 44 - 80
    local scroll = CreateFrame("ScrollFrame", nil, o)
    scroll:SetPoint("TOPLEFT", 16, -44)
    scroll:SetPoint("BOTTOMRIGHT", -34, 80)
    local c = CreateFrame("Frame", nil, scroll)
    c:SetSize(290, CONTENT_H)
    scroll:SetScrollChild(c)

    local bar = CreateFrame("Slider", nil, o)
    bar:SetOrientation("VERTICAL")
    bar:SetPoint("TOPRIGHT", -14, -48)
    bar:SetPoint("BOTTOMRIGHT", -14, 84)
    bar:SetWidth(12)
    local btrack = bar:CreateTexture(nil, "BACKGROUND")
    btrack:SetAllPoints()
    btrack:SetColorTexture(0.2, 0.2, 0.2, 0.8)
    bar:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local bth = bar:GetThumbTexture()
    bth:SetSize(12, 30)
    bth:SetVertexColor(1, 0.82, 0)
    bar:SetMinMaxValues(0, CONTENT_H - VIEW_H)
    bar:SetValueStep(1)
    bar:SetValue(0)
    bar:SetScript("OnValueChanged", function(_, v) scroll:SetVerticalScroll(v) end)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, d) bar:SetValue(bar:GetValue() - d * 40) end)

    local function Header(text, y)
        local h = c:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        h:SetPoint("TOPLEFT", 16, y)
        h:SetText(text)
    end

    -- Look ---------------------------------------------------------
    Header("Look", -6)

    local themeCycle = MakeCycle(c, "Theme", -32,
        function() return THEMES[DB.themeIndex].name end,
        function(dir)
            local n = #THEMES
            DB.themeIndex = ((DB.themeIndex - 1 + dir) % n) + 1
            local t = THEMES[DB.themeIndex]
            for k in pairs(DEFAULTS.colors) do DB.colors[k] = ThemeColor(t, k) end
            DB.shapeIndex = t.shape
            if optionsFrame then optionsFrame.refresh() end
            ApplyLayout()
        end)

    local shapeCycle = MakeCycle(c, "Shape", -62,
        function() return SHAPES[DB.shapeIndex].name end,
        function(dir)
            local n = #SHAPES
            DB.shapeIndex = ((DB.shapeIndex - 1 + dir) % n) + 1
            ApplyLayout()
        end)

    local minimalCb = MakeCheck(c, "Minimal mode (compact bars only)", -90,
        function() return DB.minimal end,
        function(v) DB.minimal = v if v then page = 1 end ApplyLayout() end)

    local pixelCb = MakeCheck(c, "Pixelated retro text", -116,
        function() return DB.pixel end,
        function(v) DB.pixel = v ApplyLayout() end)

    local scanCb = MakeCheck(c, "LCD scanlines", -142,
        function() return DB.scanlines end,
        function(v) DB.scanlines = v ApplyLayout() end)

    local fadeCb = MakeCheck(c, "Fade when mouse is away", -168,
        function() return DB.fade end,
        function(v) DB.fade = v end)

    local fontCycle = MakeCycle(c, "Font", -200,
        function() return (FONT_CHOICES[DB.fontIndex] or FONT_CHOICES[1]).name end,
        function(dir)
            local n = #FONT_CHOICES
            DB.fontIndex = ((DB.fontIndex - 1 + dir) % n) + 1
            ApplyLayout()
        end)

    local scale = MakeSlider(c, "Scale", 0.6, 1.6, 0.05, -234,
        function() return DB.scale end,
        function(v) DB.scale = v ApplyLayout() end,
        function(v) return ("%d%%"):format(v * 100 + 0.5) end)

    local text = MakeSlider(c, "Text size", 8, 20, 1, -282,
        function() return DB.textSize end,
        function(v) DB.textSize = v ApplyLayout() end,
        function(v) return tostring(v) end)

    local opacity = MakeSlider(c, "Frame opacity", 0.2, 1, 0.05, -330,
        function() return DB.alpha end,
        function(v) DB.alpha = v ApplyStyle() end,
        function(v) return ("%d%%"):format(v * 100 + 0.5) end)

    local hdr = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdr:SetPoint("TOPLEFT", 20, -382)
    hdr:SetText("Colors and opacity")
    local sw1 = MakeSwatch(c, "Shell",       "shell",  -404)
    local sw2 = MakeSwatch(c, "Screen",      "screen", -434)
    local sw3 = MakeSwatch(c, "Text & bars", "ink",    -464)
    local sw4 = MakeSwatch(c, "Border",      "border", -494)
    local sw5 = MakeSwatch(c, "Title text",  "title",  -524)

    -- Pet ----------------------------------------------------------
    Header("Pet", -570)

    local anim = MakeSlider(c, "Pet animations", 0, 4, 1, -596,
        function() return DB.animLevel end,
        function(v)
            DB.animLevel = v
            if v > 0 then
                ScheduleAnim()
            elseif ui then
                animEnd, animId = nil, nil
                pcall(ui.model.SetAnimation, ui.model, 0)
            end
        end,
        function(v) return ANIM_LABELS[v] or tostring(v) end)

    local attn = MakeSlider(c, "Attention calls", 0, 2, 1, -644,
        function() return DB.attn end,
        function(v) DB.attn = v attnActive = false UpdateUI() end,
        function(v) return ({ [0] = "Off", "Icon", "Icon + sound" })[v] or tostring(v) end)

    local sfxCb = MakeCheck(c, "Button sounds", -692,
        function() return DB.sfx end,
        function(v) DB.sfx = v end)

    -- Feeding ------------------------------------------------------
    Header("Feeding", -736)

    local modeCycle = MakeCycle(c, "Auto pick", -762,
        function() return FOOD_MODES[DB.foodMode] end,
        function(dir)
            DB.foodMode = ((DB.foodMode - 1 + dir) % #FOOD_MODES) + 1
            RefreshFood()
        end)

    local foodCycle = MakeCycle(c, "Food", -792,
        FoodLabel,
        function(dir)
            local list = { false } -- false = Auto
            for _, id in ipairs(ScanFoods()) do list[#list + 1] = id end
            local cur = 1
            if DB.foodID then
                cur = nil
                for i, id in ipairs(list) do
                    if id == DB.foodID then cur = i end
                end
                if not cur then list[#list + 1] = DB.foodID cur = #list end
            end
            local nxt = ((cur - 1 + dir) % #list) + 1
            DB.foodID = list[nxt] or nil
            RefreshFood()
        end)

    local foodNote = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    foodNote:SetPoint("TOPLEFT", 20, -820)
    foodNote:SetWidth(250)
    foodNote:SetJustifyH("LEFT")
    foodNote:SetText("Auto picks only when your chosen food is out of stock. You can also drop an item on the Feed button.")

    -- Fixed footer ---------------------------------------------------
    o.note = o:CreateFontString(nil, "OVERLAY", "GameFontRed")
    o.note:SetPoint("BOTTOM", 0, 56)
    o.note:SetText("In combat: size changes apply when it ends.")
    o.note:Hide()

    local reset = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    reset:SetSize(150, 24)
    reset:SetPoint("BOTTOM", 0, 22)
    reset:SetText("Reset to defaults")

    o.refresh = function()
        themeCycle.refresh(); shapeCycle.refresh(); fontCycle.refresh()
        minimalCb.refresh(); pixelCb.refresh(); scanCb.refresh(); fadeCb.refresh()
        scale.refresh(); text.refresh(); opacity.refresh()
        sw1.refresh(); sw2.refresh(); sw3.refresh(); sw4.refresh(); sw5.refresh()
        anim.refresh(); attn.refresh(); sfxCb.refresh()
        modeCycle.refresh(); foodCycle.refresh()
    end
    reset:SetScript("OnClick", function()
        DB.scale = DEFAULTS.scale
        DB.textSize = DEFAULTS.textSize
        DB.minimal = DEFAULTS.minimal
        DB.pixel = DEFAULTS.pixel
        DB.scanlines = DEFAULTS.scanlines
        DB.fade = DEFAULTS.fade
        DB.sfx = DEFAULTS.sfx
        DB.fontIndex = DEFAULTS.fontIndex
        DB.foodID = nil
        DB.foodMode = 1
        DB.animLevel = DEFAULTS.animLevel
        DB.attn = DEFAULTS.attn
        DB.alpha = DEFAULTS.alpha
        DB.themeIndex = DEFAULTS.themeIndex
        DB.shapeIndex = DEFAULTS.shapeIndex
        for k, v in pairs(DEFAULTS.alphas) do DB.alphas[k] = v end
        for k, v in pairs(DEFAULTS.colors) do DB.colors[k] = copyColor(v) end
        ScheduleAnim()
        o.refresh()
        ApplyLayout()
    end)
    o:SetScript("OnShow", o.refresh)

    optionsFrame = o
    if pendingLayout then o.note:Show() end
    return o
end

ToggleOptions = function()
    if not DB then return end
    local o = optionsFrame or BuildOptions()
    o:SetShown(not o:IsShown())
end

---------------------------------------------------------------------
-- Ticking: care, sleep, walking XP, attention
---------------------------------------------------------------------
local function UpdateSleep(moving)
    sleeping = (active and not InCombatLockdown() and IsResting() and not moving
                and StageIndex(active.level) > 1) and true or false
end

local function Decay()
    local p = active
    if not p then return end
    local now = time()
    local dt = math.max(0, now - (p.lastTick or now))
    p.lastTick = now
    if StageIndex(p.level) == 1 then return end -- eggs need no care

    local hours = dt / 3600
    local hungerRate = HUNGER_PER_HOUR
    local joyDelta = -JOY_PER_HOUR
    if sleeping then
        hungerRate = hungerRate * 0.5
        joyDelta = SLEEP_JOY_GAIN
    end
    p.hunger = clamp(p.hunger - hungerRate * hours, 0, 100)
    if p.hunger < 30 then joyDelta = joyDelta - STARVING_JOY_HIT end
    if p.mess >= 2 then joyDelta = joyDelta - 4 * p.mess end
    if p.sick then joyDelta = joyDelta - 10 end
    p.happy = clamp(p.happy + joyDelta * hours, 0, 100)

    -- A mess appears a little while after a meal
    if p.messDue and now >= p.messDue then
        p.messDue = nil
        p.mess = math.min(3, p.mess + 1)
        say((activeName or "Your pet") .. " made a mess! Click it to clean up.")
    end

    -- Neglect timers
    if p.hunger <= 0 then p.starveSecs = p.starveSecs + dt else p.starveSecs = 0 end
    if p.mess >= 3 then p.messSecs = p.messSecs + dt else p.messSecs = 0 end
    if not p.sick and not sleeping and (p.starveSecs > 600 or p.messSecs > 900) then
        GetSick()
    end

    -- Resting at an inn cures sickness
    if sleeping and p.sick then
        p.restSecs = p.restSecs + dt
        if p.restSecs >= 120 then Cure("rested") end
    end
end

local function CheckAttention()
    local need = DB.attn > 0 and NeedsAttention()
    if need and not attnActive then
        attnActive = true
        local now = GetTime()
        if now - lastAttnMsg > 600 then
            lastAttnMsg = now
            say((activeName or "Your pet") .. " needs your attention!")
        end
        if DB.attn >= 2 and now - lastAttnSound > 600 then
            lastAttnSound = now
            if SOUNDKIT and SOUNDKIT.TELL_MESSAGE then PlaySound(SOUNDKIT.TELL_MESSAGE) end
        end
    elseif not need then
        attnActive = false
    end
end

local WOBBLE = { 0, 2, 0, -2 }

local driver = CreateFrame("Frame")
local acc, decayAcc, infoAcc = 0, 0, 0
driver:SetScript("OnUpdate", function(_, elapsed)
    if ui and DB then
        local target = DB.alpha
        if DB.fade and not ui.shell:IsMouseOver() then target = target * 0.35 end
        local cur = ui.curAlpha or DB.alpha
        if cur ~= target then
            cur = cur + (target - cur) * math.min(1, elapsed * 8)
            if math.abs(cur - target) < 0.01 then cur = target end
            ui.curAlpha = cur
            ui.shell:SetAlpha(cur)
        end
    end
    acc = acc + elapsed
    decayAcc = decayAcc + elapsed
    infoAcc = infoAcc + elapsed

    if acc >= 0.5 then
        local dt = acc
        acc = 0
        local speed = GetUnitSpeed("player")
        local moving = readable(speed) and speed and speed > 0
        UpdateSleep(moving)

        if active and moving and not sleeping then
            local yards = speed * dt
            if IsMounted() then yards = yards * 0.5 end
            active.walked = (active.walked or 0) + yards
            walkYards = walkYards + yards
            while walkYards >= YARDS_PER_XP do
                walkYards = walkYards - YARDS_PER_XP
                AddXP(1, 0.1)
            end
        end

        CheckAttention()
        UpdateUI()
        TickAnimation()

        if ui then
            if ui.attn:IsShown() then
                ui.attn:SetAlpha((math.floor(GetTime() * 2) % 2 == 0) and 1 or 0.3)
            end
            if ui.egg:IsShown() and ui.eggY then
                local off = WOBBLE[math.floor(GetTime() * 2) % 4 + 1]
                ui.egg:ClearAllPoints()
                ui.egg:SetPoint("TOP", ui.lcd, "TOP", off, -ui.eggY)
            end
        end
    end
    if decayAcc >= 5 then
        decayAcc = 0
        Decay()
    end
    if infoAcc >= 2 then
        infoAcc = 0
        UpdateInfo()
    end
end)

---------------------------------------------------------------------
-- Events
---------------------------------------------------------------------
local function LocationKey()
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") or 0
    local sub = GetSubZoneText()
    if not sub or sub == "" then sub = GetZoneText() or "?" end
    return map .. ":" .. sub, sub, map
end

local function ItemQualityFromText(text)
    local q = text:match("|cnIQ(%d):")
    if q then return tonumber(q) end
    local hex = text:match("|cff(%x%x%x%x%x%x)")
    local map = { ["0070dd"] = 3, ["a335ee"] = 4, ["ff8000"] = 5, ["e6cc80"] = 6 }
    return (hex and map[hex:lower()]) or 1
end

local function Celebrate(text, joy)
    if not active then return end
    active.happy = clamp(active.happy + (joy or 0), 0, 100)
    happyUntil = GetTime() + 3
    ReactAnim(68, 4)
    if text then Diary(text) end
    UpdateUI()
end

local function InitDB()
    AzerogotchiDB = AzerogotchiDB or {}
    DB = AzerogotchiDB

    -- One-time import from the old BogPetPal saved data
    if not DB.migrated then
        if BogPetPalDB and BogPetPalDB.pets then
            for k, v in pairs(BogPetPalDB) do
                if DB[k] == nil then DB[k] = v end
            end
            DB.migratedFromBogPetPal = true
        end
        DB.migrated = true
    end

    DB.pets = DB.pets or {}
    for _, p in pairs(DB.pets) do NormalizePet(p) end

    if DB.scale == nil then DB.scale = DEFAULTS.scale end
    if DB.textSize == nil then DB.textSize = DEFAULTS.textSize end
    DB.textSize = clamp(DB.textSize, 8, 20)
    if DB.minimal == nil then DB.minimal = DEFAULTS.minimal end
    if DB.pixel == nil then DB.pixel = DEFAULTS.pixel end
    if not FONT_CHOICES[DB.fontIndex or 0] then DB.fontIndex = DEFAULTS.fontIndex end
    if DB.animLevel == nil then DB.animLevel = DEFAULTS.animLevel end
    DB.animLevel = clamp(math.floor(DB.animLevel), 0, 4)
    if DB.attn == nil then DB.attn = DEFAULTS.attn end
    DB.attn = clamp(math.floor(DB.attn), 0, 2)
    if DB.alpha == nil then DB.alpha = DEFAULTS.alpha end
    DB.alpha = clamp(DB.alpha, 0.2, 1)
    if not THEMES[DB.themeIndex or 0] then DB.themeIndex = DEFAULTS.themeIndex end
    if not SHAPES[DB.shapeIndex or 0] then DB.shapeIndex = DEFAULTS.shapeIndex end

    DB.alphas = DB.alphas or {}
    for k, v in pairs(DEFAULTS.alphas) do
        if DB.alphas[k] == nil then DB.alphas[k] = v end
    end
    DB.colors = DB.colors or {}
    -- border/title colors are new: start them from the existing shell color so nothing changes
    do
        local sh = DB.colors.shell or DEFAULTS.colors.shell
        if not DB.colors.border then DB.colors.border = { sh[1] * 0.35, sh[2] * 0.35, sh[3] * 0.35 } end
        if not DB.colors.title then DB.colors.title = copyColor(DB.colors.border) end
    end
    if DB.scanlines == nil then DB.scanlines = DEFAULTS.scanlines end
    if DB.fade == nil then DB.fade = DEFAULTS.fade end
    if DB.sfx == nil then DB.sfx = DEFAULTS.sfx end
    if not FOOD_MODES[DB.foodMode or 0] then DB.foodMode = 1 end
    for k, v in pairs(DEFAULTS.colors) do
        if not DB.colors[k] then DB.colors[k] = copyColor(v) end
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("COMPANION_UPDATE")
f:RegisterEvent("PET_JOURNAL_LIST_UPDATE")
f:RegisterEvent("NEW_PET_ADDED")
f:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
f:RegisterEvent("QUEST_TURNED_IN")
f:RegisterEvent("ZONE_CHANGED")
f:RegisterEvent("ZONE_CHANGED_INDOORS")
f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
f:RegisterEvent("BAG_UPDATE_DELAYED")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:RegisterEvent("PLAYER_LEVEL_UP")
f:RegisterEvent("PLAYER_DEAD")
f:RegisterEvent("CHAT_MSG_LOOT")
f:RegisterEvent("ACHIEVEMENT_EARNED")

f:SetScript("OnEvent", function(_, event, ...)
    local arg1 = ...
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        InitDB()
    elseif event == "PLAYER_LOGIN" then
        BuildUI()
        RefreshPet()
        RefreshFood()
        if DB.migratedFromBogPetPal then
            DB.migratedFromBogPetPal = nil
            say("Imported your pets from BogPetPal. You can delete the old BogPetPal folder.")
        end
    elseif event == "COMPANION_UPDATE" or event == "PET_JOURNAL_LIST_UPDATE"
        or event == "NEW_PET_ADDED" or event == "PLAYER_ENTERING_WORLD" then
        RefreshPet()
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        if active then active.kills = (active.kills or 0) + 1 end
        AddXP(XP_KILL, 1)
    elseif event == "QUEST_TURNED_IN" then
        if active then active.quests = (active.quests or 0) + 1 end
        AddXP(XP_QUEST, 3)
    elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS"
        or event == "ZONE_CHANGED_NEW_AREA" then
        if active then
            local key, sub, map = LocationKey()
            local zone = GetZoneText()
            if zone and zone ~= "" and not active.zonesSeen[map] then
                active.zonesSeen[map] = true
                Diary("Visited " .. zone .. ".")
            end
            if not active.visited[key] then
                active.visited[key] = true
                active.explored = (active.explored or 0) + 1
                AddXP(XP_EXPLORE, 5)
                say(("%s explored %s!"):format(activeName or "Your pet", sub))
            end
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        RefreshFood()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingLayout then ApplyLayout() end
        RefreshFood()
    elseif event == "PLAYER_LEVEL_UP" then
        Celebrate("You reached level " .. tostring(arg1) .. "!", 10)
    elseif event == "PLAYER_DEAD" then
        if active then
            faceOverride, faceUntil = "(O_O)", GetTime() + 6
            active.happy = clamp(active.happy - 5, 0, 100)
            Diary("You fell in battle. " .. (activeName or "Your pet") .. " hid its eyes.")
            UpdateUI()
        end
    elseif event == "CHAT_MSG_LOOT" then
        if not active then return end
        local text, guid = arg1, select(12, ...)
        if type(text) ~= "string" or not readable(text) then return end
        if not guid or not readable(guid) or guid ~= UnitGUID("player") then return end
        if ItemQualityFromText(text) >= 3 and GetTime() - lastLoot > 5 then
            lastLoot = GetTime()
            local item = text:match("%[(.-)%]") or "something shiny"
            Celebrate("You found [" .. item .. "]!", 3)
        end
    elseif event == "ACHIEVEMENT_EARNED" then
        local ok, _, aname = pcall(GetAchievementInfo, arg1)
        Celebrate("Achievement earned" .. ((ok and aname) and (": " .. aname) or "") .. "!", 5)
    end
end)

---------------------------------------------------------------------
-- Slash commands: /azg
---------------------------------------------------------------------
SLASH_AZEROGOTCHI1 = "/azg"
SLASH_AZEROGOTCHI2 = "/azerogotchi"
SlashCmdList["AZEROGOTCHI"] = function(msg)
    msg = msg or ""
    local cmd, arg = msg:match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if cmd == "config" or cmd == "options" or cmd == "settings" then
        ToggleOptions()
    elseif cmd == "info" or cmd == "diary" or cmd == "stats" then
        ToggleInfo()
    elseif cmd == "show" or cmd == "hide" or cmd == "toggle" or cmd == "" then
        if not ui then return end
        if InCombatLockdown() then say("Can't show or hide the tracker during combat.") return end
        local show = (cmd == "show") or ((cmd == "toggle" or cmd == "") and not ui.shell:IsShown())
        ui.shell:SetShown(show)
        DB.hidden = not show
    elseif cmd == "food" then
        local id = tonumber(arg) or tonumber(arg:match("item:(%d+)"))
        if id then
            DB.foodID = id
            say("Preferred food set to " .. FoodName(id))
        else
            DB.foodID = nil
            say("Preferred food cleared; choosing automatically.")
        end
        RefreshFood()
    elseif cmd == "pets" or cmd == "pick" then
        TogglePicker()
    elseif cmd == "page" then
        CyclePage(1)
    elseif cmd == "min" or cmd == "minimize" then
        ToggleMinimal()
    elseif cmd == "pos" or cmd == "resetpos" then
        DB.pos = nil
        if ui and not InCombatLockdown() then
            ui.shell:ClearAllPoints()
            ui.shell:SetPoint("CENTER", UIParent, "CENTER", 350, 0)
        end
    elseif cmd == "test" then
        if active then
            active.hunger = 15
            AddXP(25, 0)
            UpdateUI()
            say("Test: hunger set to 15, +25 XP.")
        else
            say("Summon a companion pet first.")
        end
    elseif cmd == "level" then
        local n = tonumber(arg)
        if active and n then
            local old = StageIndex(active.level)
            active.level = clamp(math.floor(n), 1, MAX_LEVEL)
            active.xp = 0
            local new = StageIndex(active.level)
            if new > old then OnStageChange(new) end
            ApplyModelScale()
            UpdateUI()
            say("Test: level set to " .. active.level)
        else
            say("Usage: /azg level <1-100> (with a pet summoned)")
        end
    elseif cmd == "mess" then
        if active then active.mess = math.min(3, active.mess + 1) UpdateUI() end
    elseif cmd == "sick" then
        if active then GetSick() UpdateUI() end
    elseif cmd == "wipe" then
        if activeGUID then DB.pets[activeGUID] = NewPetRecord(); active = DB.pets[activeGUID] end
        UpdateUI()
        say("Current pet's progress reset.")
    else
        say("Commands: /azg (toggle), config, info, pets, page, min, show, hide, food <itemID>, pos, wipe")
        say("Testing: /azg test, level <n>, mess, sick")
    end
end
