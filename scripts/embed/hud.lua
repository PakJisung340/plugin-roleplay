--[[
  hud.lua (Velora) -- HUD meniru tampilan NUI asli (ui.html + main.css + app.js)

  Velora tidak punya HTML/CSS/JS (NUI), jadi semua elemen digambar ulang dengan
  DRAW_RECT + teks native. Ukuran/posisi memakai satuan yang sama dengan main.css
  (vh / vw) lewat helper VX()/VY(), jadi proporsinya ikut resolusi layar.

  Meniru:
    - bar HP (merah) & armor (hitam) dengan border putih + animasi isi 0.2 dtk
    - 3 kotak indikator suara (hijau saat bicara)
    - kompas bergulir (N/E/S/W + NE/SE/SW/NW)
    - panel mobil: kmh, mph, ikon sabuk (kuning/hijau), ikon mesin (kuning/merah),
      jam dan odometer
  Ikon PNG (seatbelt / engine) diubah jadi pixel-art 24x24 karena Velora tidak bisa
  memuat gambar atau font TTF. Font memakai font bawaan game.

  Urutan bar: darah > armor > nafas (stamina lari / oksigen saat menyelam) > alkohol > titik suara.
  Alkohol: bar mengikuti efek mabuk bawaan game (tidak menambah efek sendiri).
  Bisa juga diisi manual lewat HUD_SetAlcohol(0..100) / HUD_AddAlcohol(n).

  Tidak ada (tidak mungkin di Velora): bar lapar/haus/pendarahan (esx_status),
  bensin (esx_LegacyFuel), nama jalan/zona, uang (&euro;), proximity pma-voice.

  Kontrol: X = sabuk pengaman, F7 = tampil/sembunyi HUD.
]]

-- ============================================================
--  SAFE NATIVE ACCESS
-- ============================================================
local unpack = table.unpack or unpack
local missing = {}
local lastNativeErr = nil

local function lookup(name)
    local nat = _G.Native
    local f = nat and nat[name]
    if f == nil then f = _G[name] end
    return f
end

local function _perr(name, ok, ...)
    if ok then return ... end
    lastNativeErr = name .. ": " .. tostring((...))
    return nil
end
local function ncall(name, ...)
    local f = lookup(name)
    if not f then
        missing[name] = true
        return nil
    end
    return _perr(name, pcall(f, ...))
end

local N = setmetatable({}, {
    __index = function(t, name)
        local fn = function(...) return ncall(name, ...) end
        rawset(t, name, fn)
        return fn
    end,
})

-- ============================================================
--  CONFIG
-- ============================================================
local DEBUG = false

local CONFIG = {
    Show      = true,
    ToggleKey = 168,          -- F7
    ToggleSeatbelt = 73,      -- X (INPUT_VEH_DUCK)

    NoRadarVehicles = {
        "bmx", "cruiser", "fixter", "scorcher",
        "tribike", "tribike2", "tribike3",
    },

    EjectSpeed = 45.0,        -- mph
    EjectAccel = 100.0,       -- g

    -- posisi & ukuran bar HP/armor (satuan vh, sama seperti CSS .ui-bars-container)
    Bars = {
        Left   = 5.00,        -- jarak dari kiri layar
        Bottom = 1.8,         -- jarak dari bawah layar
        Width  = 25.3,        -- lebar total semua bar + kotak (dipakai kalau AlignMinimap = false)
        Height = 2.5,         -- tinggi bar
        -- true = lebar bar disamakan dengan lebar minimap (dan tepi kiri sejajar minimap). Posisi vertikal tetap
        -- di bawah, memakai jarak Bottom dari tepi bawah minimap (ikut safe zone & rasio layar).
        -- false = pakai Left/Bottom/Width di atas.
        AlignMinimap = true,
    },

    -- bar nafas (lari) & alkohol
    -- arah nilai native stamina: "auto" = dideteksi sendiri saat karakter diam (penuh), "used" = 0 penuh/100 habis,
    -- "remaining" = 100 penuh/0 habis
    StaminaMode   = "auto",
    AlcoholRiseSeconds   = 20.0,  -- lama bar alkohol naik 0 -> 100 saat minum (makin besar = makin pelan)
    AlcoholExpectSeconds = 60.0,  -- perkiraan total lama efek mabuk; dipelajari otomatis dari efek sebelumnya
    AlcoholSoberDrain    = 40.0,  -- bar turun per detik begitu efek mabuk BERAKHIR (sadar): kosong <= 2,5 dtk
    AlcoholDecay         = 0.5,   -- hanya untuk isi manual HUD_SetAlcohol/HUD_AddAlcohol (0 = tidak turun sendiri)

    -- cadangan bila native stamina tidak berubah saat lari: bar dihitung sendiri
    StaminaSimDrain = 8.0,    -- detik lari terus sampai bar habis
    StaminaSimRegen = 6.0,    -- detik diam/jalan sampai bar penuh lagi
    StaminaRecover  = 0.30,   -- setelah habis, sprint baru boleh lagi saat bar >= 30%

    -- true = minimap SELALU tampil (jalan kaki maupun di kendaraan, termasuk sepeda). Bar HP/armor bawaan
    -- GTA dibiarkan tampil (hide_bar.lua sudah dihapus). false = perilaku lama (radar hanya di kendaraan, mati saat jalan kaki).
    RadarAlways = true,

    -- Minimap kosong saat pertama naik kendaraan: radar sengaja dimatikan saat jalan kaki, jadi minimap
    -- bawaan belum sempat siap. Selama N frame pertama setelah layar tampil, radar dibiarkan menyala
    -- (60 frame ~ 1 detik). Setelah itu baru disembunyikan lagi saat jalan kaki. 0 = matikan fitur ini.
    RadarWarmupFrames = 240,
    -- Minimap BLANK saat baru masuk game (jalan kaki), baru muncul setelah naik kendaraan:
    -- minimap bawaan belum "bangun". Script menyegarkannya sendiri begitu layar siap, lalu
    -- mengulang di waktu (ms sejak layar siap) yang tercantum di bawah. {} atau nil = matikan.
    -- Saat penyegaran peta besar tampil sekilas (+-0,3 detik) -- itu normal.
    -- Kalau masih blank: tambah waktu, mis. { 2500, 7000, 12000 }.
    -- JISUNG FIX: dimatikan ({}) karena penyegaran ini memunculkan peta besar sekilas, terlihat seperti
    -- minimap tiba-tiba zoom sendiri. Kalau minimap blank lagi saat baru masuk game, ubah ke { 2000, 6000 }.
    RadarKickAtMs = {},

    -- "key"    = titik hijau selama tombol TalkKey ditahan (untuk single player: native tidak bisa
    --            membaca mic, dan NETWORK_IS_PLAYER_TALKING malah membaca suara karakter/NPC)
    -- "native" = pakai NETWORK_IS_PLAYER_TALKING (untuk online dengan voice chat mumble)
    VoiceMode = "key",
    -- true = titik suara juga hijau saat KARAKTER GAME ASLI berbicara (dialog/ambient speech pemain)
    VoiceCharacterSpeech = true,
    TalkKey   = 249,          -- N (INPUT_PUSH_TO_TALK)

    VoicePlayerIndex = nil,   -- nil = otomatis (PLAYER_ID). Isi angka 0-31 kalau salah orang; atau tekan F8 untuk kalibrasi
    CalibrateKey = 169,       -- F8: kalibrasi index suara (bicara 4 detik)
    TalkHoldMs  = 250,        -- lama titik tetap hijau setelah suara berhenti (ms)
    VoiceBlocks = 3,          -- jumlah kotak suara yang tampil (1-3), pengganti data pma-voice

    -- kalibrasi teks (font bawaan game beda ukuran dengan CSS)
    Font    = 4,
    TextK   = 0.21,           -- skala teks GTA per 1vh font-size CSS
    TextLH  = 0.105,          -- tinggi baris per 1 skala (untuk centering vertikal)
}

-- ============================================================
--  STATE
-- ============================================================
local hudShown    = CONFIG.Show
local seatbeltOn  = false
local currSpeed   = 0.0
local prevVel     = { x = 0.0, y = 0.0, z = 0.0 }
local odometer    = {}
local noRadarHash = {}
local lastRadar   = 0
local readyFrames = 0       -- frame sejak layar tampil (masa pemanasan minimap)
local initDone    = false
local lastError   = nil
local dispHealth, dispArmor = 0.0, 0.0     -- nilai yang dianimasikan (transition .2s)
local ASPECT      = 16 / 9
local talkUntil   = 0                  -- tahan hijau sebentar supaya tidak berkedip
local rawTalking  = false              -- nilai mentah native (untuk debug)
local voiceIdx     = nil                -- index pemain untuk cek suara (hasil kalibrasi / config)
local calibUntil   = 0
local calibHits    = {}
local lastScan     = 0
local talkers      = {}                 -- index pemain yang sedang bicara (debug/kalibrasi)
local lastFrameMs  = 0
local dbgHp, dbgMax, dbgArmor = 0, 0, 0
local oxyMax = 10.0          -- detik napas maksimum (diperbarui otomatis saat menyelam)
local wasUnder = false
local oxyTarget, dispOxy = 1.0, 1.0   -- level oksigen (0..1): target dari game & nilai yang digambar
local oxyRefill = false              -- true = baru naik ke permukaan, bar sedang terisi lagi
local lastAspect  = 0
local dispStam    = 1.0          -- nafas lari (stamina) yang digambar, 0..1
local alcohol     = 0.0          -- kadar alkohol 0..100 (diisi script lain lewat HUD_SetAlcohol / HUD_AddAlcohol)
local alcLastMs   = 0
local stamDir      = nil          -- (lama, tidak dipakai lagi)
local stamFull     = nil          -- nilai native saat stamina penuh (diam >1,5 dtk)
local stamFar      = 0.0          -- selisih terbesar dari nilai penuh yang pernah terbaca
local stamIdleT    = 0.0          -- lama diam (detik)
local stamSprintT  = 0.0          -- lama sprint berturut-turut (detik)
local stamSeenMax  = 0.0          -- nilai native terbesar yang pernah terbaca
local stamDead     = false        -- true = native tidak bergerak saat lari -> pakai simulasi
local stamSim      = 1.0          -- stamina simulasi (cadangan), 0..1
local stamExhaust  = false        -- true = nafas habis -> sprint diblokir sampai pulih

-- ============================================================
--  HELPER
-- ============================================================
local function truthy(v)
    return v == true or (type(v) == "number" and v ~= 0)
end

local function u32(h)
    return (tonumber(h) or 0) % 4294967296
end

-- native "int" kadang membawa sampah di 32 bit atas -> ambil 32 bit bawah bertanda
local function i32(v)
    v = tonumber(v)
    if not v then return nil end
    v = math.floor(v) % 4294967296
    if v >= 2147483648 then v = v - 4294967296 end
    return v
end

local function clamp01(v)
    if v < 0 then return 0 end
    if v > 1 then return 1 end
    return v
end

local function now()
    return N.GET_GAME_TIMER() or 0
end

-- motor (class 8) dan sepeda (class 13) tidak memakai fitur sabuk pengaman
local function noBeltVehicle(veh)
    if not veh then return false end
    local cls = i32(N.GET_VEHICLE_CLASS(veh))
    return cls == 8 or cls == 13
end

local function notify(msg)
    msg = tostring(msg):sub(1, 90)
    if NOTIF and NOTIF.kirim then NOTIF.kirim(msg); return end
    if Velora and Velora.Print then
        Velora.Print(msg)
        return
    end
    N.BEGIN_TEXT_COMMAND_PRINT("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(msg)
    N.END_TEXT_COMMAND_PRINT(2500, true)
end

local function vec3(a, b, c)
    local t = type(a)
    if t == "table" or t == "userdata" then
        local ok, x, y, z = pcall(function()
            return a.x or a[1], a.y or a[2], a.z or a[3]
        end)
        if ok and x then return x, y or 0.0, z or 0.0 end
        return 0.0, 0.0, 0.0
    end
    return a or 0.0, b or 0.0, c or 0.0
end

local prevDown = {}
local function pressedEdge(ctrl)
    local down = truthy(N.IS_CONTROL_PRESSED(0, ctrl))
    local edge = truthy(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, ctrl))
        or truthy(N.IS_CONTROL_JUST_PRESSED(0, ctrl))
        or (down and not prevDown[ctrl])
    prevDown[ctrl] = down
    return edge
end

-- ============================================================
--  LAYOUT (satuan CSS -> koordinat layar 0..1)
-- ============================================================
local function VX(vh) return vh / 100 / ASPECT end   -- vh -> lebar layar
local function VY(vh) return vh / 100 end             -- vh -> tinggi layar

local function updateAspect()
    local t = now()
    if t - lastAspect < 2000 then return end
    lastAspect = t
    local a = tonumber(N.GET_SCREEN_ASPECT_RATIO())
    if a and a > 1.0 and a < 4.0 then ASPECT = a end
end

-- rect berdasarkan sudut kiri-atas (seperti CSS)
local function rectLT(l, t, w, h, r, g, b, a)
    N.DRAW_RECT(l + w / 2, t + h / 2, w, h, r, g, b, a)
end

-- ============================================================
--  TEKS
-- ============================================================
local widthCache = {}

local function textWidth(text, vh)
    local key = text .. "|" .. vh
    local c = widthCache[key]
    if c then return c end
    local s = vh * CONFIG.TextK
    N.SET_TEXT_FONT(CONFIG.Font)
    N.SET_TEXT_SCALE(0.0, s)
    N.BEGIN_TEXT_COMMAND_GET_SCREEN_WIDTH_OF_DISPLAY_TEXT("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(text)
    local w = tonumber(N.END_TEXT_COMMAND_GET_SCREEN_WIDTH_OF_DISPLAY_TEXT(true))
    if not w or w <= 0 or w > 1 then
        w = #text * s * 0.0155            -- perkiraan kalau native gagal
    end
    widthCache[key] = w
    return w
end

-- yc = titik tengah vertikal teks
local function drawText(text, x, yc, vh, r, g, b, a, centre)
    local s = vh * CONFIG.TextK
    N.SET_TEXT_FONT(CONFIG.Font)
    N.SET_TEXT_SCALE(0.0, s)
    N.SET_TEXT_COLOUR(r, g, b, a)
    N.SET_TEXT_DROPSHADOW(1, 0, 0, 0, 255)       -- text-shadow: 1px 1px 0 #000
    if centre then N.SET_TEXT_CENTRE(true) end
    N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(text)
    N.END_TEXT_COMMAND_DISPLAY_TEXT(x, yc - s * CONFIG.TextLH / 2, 0)
end

-- ============================================================
--  IKON PIXEL-ART (dari seatbelt.png, seatbelt-on.png, engine.png)
-- ============================================================
local ICON_SRC = {
    seatbelt = {
        ".....................#..",
        "....................###.",
        "...................#####",
        "..................#####.",
        "...............#######..",
        "..............#######...",
        ".............##.####....",
        "............##...###....",
        "............##....##....",
        ".............##..##.....",
        "..............####......",
        "...............##.......",
        ".........##.............",
        ".......##.##............",
        ".....###...#............",
        ".....####.#.............",
        "....#######.............",
        "....######..............",
        "...#######..............",
        "..######................",
        ".#####..................",
        "#####...................",
        ".###....................",
        "..#.....................",
    },
    engine = {
        "........................",
        "........................",
        "...........#............",
        "..........###...........",
        "..........######........",
        "..........######........",
        "..........###...........",
        "..........######........",
        "..........######........",
        "..........###...........",
        "..........######........",
        "..........######........",
        "..........###...........",
        "..........###...........",
        "..##...#..####.##...##..",
        "...#####..####..#####...",
        "....###...###....###....",
        "........................",
        "...#...####..####...#...",
        "...##################...",
        "....###...####...###....",
        "........................",
        "........................",
        "........................",
    },
    seatbelt_on = {
        "........................",
        "........................",
        "...................#....",
        "..................###...",
        ".................#####..",
        "................#####...",
        "...............#####....",
        "............#######.....",
        "...........##.####......",
        "..........##...##.......",
        "..........##...##.......",
        ".........####..##.......",
        ".......#########........",
        ".......########.........",
        ".......######...........",
        "......######............",
        ".....######.............",
        "....#####...............",
        "...#####................",
        "..#####.................",
        "...###..................",
        "....#...................",
        "........................",
        "........................",
    },
    heart = {
        ".##...##.",
        "####.####",
        "#########",
        "#########",
        ".#######.",
        "..#####..",
        "...###...",
        "....#....",
    },
    oxygen = {
        "..###..",
        ".#...#.",
        "#.....#",
        "#.....#",
        "#.....#",
        ".#...#.",
        "..###..",
        ".......",
    },
    water = {
        "...#...",
        "...#...",
        "..###..",
        ".#####.",
        "#######",
        "#######",
        ".#####.",
        "..###..",
    },
    glass = {
        "#######",
        ".#####.",
        "..###..",
        "...#...",
        "...#...",
        "...#...",
        "..###..",
        ".#####.",
    },
    food = {
        "..#.#..",
        ".#####.",
        "#######",
        "#######",
        "#######",
        ".#####.",
        "..###..",
        ".......",
    },
    drink = {
        "..###..",
        "..###..",
        ".#####.",
        ".#####.",
        ".#####.",
        ".#####.",
        ".#####.",
        ".#####.",
    },
    shield = {
        "#######",
        "#######",
        "#######",
        "#######",
        "#######",
        ".#####.",
        "..###..",
        "...#...",
    },
}

-- ubah grid jadi daftar "run" horizontal supaya draw call sedikit
local ICONS = {}
for name, rows in pairs(ICON_SRC) do
    local runs = {}
    for ri, row in ipairs(rows) do
        local c = 1
        while c <= #row do
            if row:sub(c, c) == "#" then
                local c0 = c
                while c <= #row and row:sub(c, c) == "#" do c = c + 1 end
                runs[#runs + 1] = { ri - 1, c0 - 1, c - 1 }
            else
                c = c + 1
            end
        end
    end
    ICONS[name] = { runs = runs, gw = #rows[1], gh = #rows }
end

local function drawIcon(name, l, t, w, h, r, g, b, a)
    local ic = ICONS[name]
    if not ic then return end
    local cw, ch = w / ic.gw, h / ic.gh
    for i = 1, #ic.runs do
        local run = ic.runs[i]
        rectLT(l + run[2] * cw, t + run[1] * ch, (run[3] - run[2]) * cw, ch, r, g, b, a)
    end
end

-- ============================================================
--  KOMPONEN UI (meniru main.css)
-- ============================================================

-- .ui-bigbar : border .2vh rgb(228,228,228), isi dari kiri
local function drawBigBar(l, t, w, h, pct, fr, fg, fb, icon)
    local bx, by = VX(0.2), VY(0.2)
    local br, bg, bb = 228, 228, 228
    rectLT(l, t, w, by, br, bg, bb, 255)
    rectLT(l, t + h - by, w, by, br, bg, bb, 255)
    rectLT(l, t, bx, h, br, bg, bb, 255)
    rectLT(l + w - bx, t, bx, h, br, bg, bb, 255)

    local iw, ih = w - 2 * bx, h - 2 * by
    pct = clamp01(pct)
    if pct > 0 then
        rectLT(l + bx, t + by, iw * pct, ih, fr, fg, fb, 255)
    end

    -- ikon: padding .5vh di dalam border, ukuran font 1.3vh
    drawIcon(icon, l + bx + VX(0.5), t + by + VY(0.5), VX(1.4), VY(1.3), 249, 249, 249, 255)
end

-- kotak persegi (nafas / alkohol): isi dari bawah, berkurang ke bawah (atas kosong dulu)
local function drawSquareBar(l, t, sw, h, pct, fr, fg, fb, icon)
    local bx, by = VX(0.2), VY(0.2)
    local br, bg, bb = 228, 228, 228
    rectLT(l, t, sw, by, br, bg, bb, 255)
    rectLT(l, t + h - by, sw, by, br, bg, bb, 255)
    rectLT(l, t, bx, h, br, bg, bb, 255)
    rectLT(l + sw - bx, t, bx, h, br, bg, bb, 255)

    local iw, ih = sw - 2 * bx, h - 2 * by
    pct = clamp01(pct)
    if pct > 0 then
        local fh = ih * pct
        rectLT(l + bx, t + by + (ih - fh), iw, fh, fr, fg, fb, 255)
    end

    -- ikon di tengah kotak
    local icw, ich = VX(1.4), VY(1.3)
    drawIcon(icon, l + (sw - icw) / 2, t + (h - ich) / 2, icw, ich, 249, 249, 249, 255)
end

-- posisi minimap bawaan GTA (rumus standar): kiri-bawah layar, mengikuti safe zone
local function minimapRect()
    local sz = tonumber(N.GET_SAFE_ZONE_SIZE()) or 1.0
    if sz < 0.5 or sz > 1.0 then sz = 1.0 end
    local off = math.abs(sz - 1.0) * 0.5            -- = (1/20) * |sz-1| * 10
    local w = 1.0 / (4.0 * ASPECT)
    local h = 1.0 / 5.674
    local left = off
    local bottom = 1.0 - off
    return left, bottom - h, w, bottom               -- kiri, atas, lebar, bawah
end

local function drawBars(hpPct, armorPct, breathPct, alcPct, breathIcon, hungerPct, thirstPct)
    local B  = CONFIG.Bars
    local l0 = VX(B.Left)
    local W  = VX(B.Width)
    local H  = VY(B.Height)
    local t  = 1.0 - VY(B.Bottom) - H
    if B.AlignMinimap then
        local mL, _, mW, mB = minimapRect()
        l0, W = mL, mW
        t = mB - VY(B.Bottom) - H
    end
    local sq = VX(B.Height)       -- sisi kotak: lebar (x) = tinggi (y) di layar -> persegi
    local gap = VX(0.4)
    local bw = VX(0.7)            -- lebar titik suara

    -- SEMUA elemen harus muat di dalam W (lebar minimap): lebar bar = sisa ruang dibagi rata
    local nBar = hungerPct and 4 or 2
    local barW = (W - 2 * sq - bw - (nBar + 2) * gap) / nBar
    local x = l0
    local function bar(pct, r, g, b, icon)
        drawBigBar(x, t, barW, H, pct, r, g, b, icon)
        x = x + barW + gap
    end
    bar(hpPct,    241, 30, 40, "heart")
    bar(armorPct, 16, 17, 17,  "shield")
    -- lapar dan haus (status.lua) di samping armor; hanya tampil di sesi Roleplay
    if hungerPct then
        bar(hungerPct, 245, 150, 35, "food")
        bar(thirstPct, 30, 110, 230, "drink")
    end

    local xs = x
    drawSquareBar(xs,            t, sq, H, breathPct, 60, 170, 255, breathIcon or "oxygen")
    drawSquareBar(xs + sq + gap, t, sq, H, alcPct,    170, 80, 220, "glass")

    -- kotak suara (titik tiga) di kanan kotak alkohol
    local vx = xs + (sq + gap) * 2         -- tepi kanannya = tepi kanan minimap
    local bs = VY(0.7)
    local talking = now() < talkUntil
    local slots = {
        { 1, t + H - bs },     -- type 1: bawah
        { 2, t + VY(0.9) },    -- type 2: tengah
        { 3, t },              -- type 3: atas
    }
    for i = 1, #slots do
        local typ, y = slots[i][1], slots[i][2]
        if typ <= CONFIG.VoiceBlocks then
            if typ > (SUARA and SUARA.level or 3) then
                rectLT(vx, y, bw, bs, 255, 255, 255, 60)                                   -- bar tidak aktif: redup
            elseif talking then
                rectLT(vx - bw * 0.4, y - bs * 0.4, bw * 1.4, bs * 1.8, 8, 175, 64, 70)   -- glow (tidak melewati tepi kanan)
                rectLT(vx, y, bw, bs, 8, 175, 64, 255)                                    -- #08af40
            else
                rectLT(vx, y, bw, bs, 255, 255, 255, 255)
            end
        end
    end
end

-- ---------- kompas ----------
local COMPASS_L   = 0.17          -- left: 17vw
local COMPASS_W   = 10.2          -- vh
local COMPASS_H   = 4.5           -- vh
local VH_PER_DEG  = 0.1133333333
local CARDINALS   = {
    { 0,   "N", "NE" },
    { 90,  "E", "SE" },
    { 180, "S", "SW" },
    { 270, "W", "NW" },
}
local SMALL_OFF = { -4.3, -3.5, -2.7, 2.7, 3.5, 4.3 }
local BIG_OFF   = { -1.9, 1.9 }

local function drawCompass(heading)
    local winL = COMPASS_L
    local winT = 1.0 - VY(0.28 + COMPASS_H)

    -- rect dengan koordinat vh relatif container, dipotong (overflow: hidden)
    local function crect(x0, x1, y0, y1, r, g, b, a)
        if x0 < 0 then x0 = 0 end
        if x1 > COMPASS_W then x1 = COMPASS_W end
        if x1 <= x0 then return end
        rectLT(winL + VX(x0), winT + VY(y0), VX(x1 - x0), VY(y1 - y0), r, g, b, a)
    end

    local function tick(x, big)
        local y0, y1 = 2.85, 3.85
        local alpha = 153
        if big then y0, y1, alpha = 2.7, 4.0, 255 end
        crect(x - 0.07 + 0.1, x + 0.07 + 0.1, y0 + 0.1, y1 + 0.1, 0, 0, 0, 255)   -- bayangan
        crect(x - 0.07, x + 0.07, y0, y1, 255, 255, 255, alpha)
    end

    for i = 1, #CARDINALS do
        local s, name, diag = CARDINALS[i][1], CARDINALS[i][2], CARDINALS[i][3]
        local d = ((s + heading + 180) % 360) - 180
        local base = 5.5 + VH_PER_DEG * d

        if base > -6 and base < COMPASS_W + 6 then
            for j = 1, #SMALL_OFF do tick(base + SMALL_OFF[j], false) end
            for j = 1, #BIG_OFF do tick(base + BIG_OFF[j], true) end

            -- garis diagonal + label (NE/SE/SW/NW)
            local dx = base + 5.1
            tick(dx, true)
            if dx > 0.9 and dx < COMPASS_W - 0.9 then
                drawText(diag, winL + VX(dx), winT + VY(2.0), 1.3, 255, 255, 255, 255, true)
            end

            -- kotak N/E/S/W
            crect(base - 1.5, base + 1.5, 1.5, 4.2, 0, 0, 0, 102)
            if base > 1.0 and base < COMPASS_W - 1.0 then
                drawText(name, winL + VX(base), winT + VY(3.0), 2.1, 255, 255, 255, 255, true)
            end
        end
    end

    -- penanda tengah (.compass-current)
    crect(COMPASS_W / 2 - 0.07, COMPASS_W / 2 + 0.07, 0, 0.6, 255, 255, 255, 255)
end

-- ---------- panel mobil ----------
local function drawCarInfo(veh, ped)
    local speedMs = N.GET_ENTITY_SPEED(veh) or 0.0
    local kmh = math.ceil(speedMs * 3.6)
    local mph = math.ceil(speedMs * 2.236936)
    local engine = N.GET_VEHICLE_ENGINE_HEALTH(veh) or 1000

    -- odometer (hanya kalau pemain pengemudi)
    local key = tostring(veh)
    odometer[key] = odometer[key] or 0.0
    if N.GET_PED_IN_VEHICLE_SEAT(veh, -1, false) == ped then
        odometer[key] = odometer[key] + (speedMs * (N.GET_FRAME_TIME() or 0.0)) / 1000.0
    end

    -- .ui-car-otherinfo : left 17vw, bottom 4.15vh, tinggi 3vh
    local x    = COMPASS_L
    local rowT = 1.0 - VY(4.15 + 3.0)
    local rowC = rowT + VY(1.5)
    local gap  = VX(1.78)                      -- 4x &nbsp;

    -- kmh
    x = x + gap
    local s1 = tostring(kmh)
    drawText(s1, x, rowC, 1.6, 255, 255, 255, 255)
    x = x + textWidth(s1, 1.6) + VX(0.45)
    drawText("kmh", x, rowC + VY(0.2 - 0.5), 1.0, 255, 255, 255, 255)
    x = x + textWidth("kmh", 1.0)

    -- mph
    x = x + gap
    local s2 = tostring(mph)
    drawText(s2, x, rowC, 1.6, 255, 255, 255, 255)
    x = x + textWidth(s2, 1.6) + VX(0.45)
    drawText("mph", x, rowC + VY(0.2 - 0.43), 0.95, 255, 255, 255, 255)
    x = x + textWidth("mph", 0.95)

    -- ikon sabuk (kuning = lepas, hijau = terpasang) -- tidak tampil di motor/sepeda
    if not noBeltVehicle(veh) then
        x = x + gap
        if seatbeltOn then
            drawIcon("seatbelt_on", x, rowT, VX(3.0), VY(3.0), 40, 197, 48, 255)
        else
            drawIcon("seatbelt", x, rowT, VX(3.0), VY(3.0), 239, 164, 2, 255)
        end
        x = x + VX(3.0)
    end

    -- ikon mesin: kuning < 800, merah < 600, selain itu tersembunyi
    if engine < 800 then
        x = x + gap
        if engine < 600 then
            drawIcon("engine", x, rowT, VX(3.0), VY(3.0), 239, 2, 2, 255)
        else
            drawIcon("engine", x, rowT, VX(3.0), VY(3.0), 239, 164, 2, 255)
        end
    end

    -- .ui-car-time & .ui-car-meters : bottom 4.5vw (relatif lebar layar)
    local timeC = 1.0 - 0.045 * ASPECT - VY(0.85)
    local hh, mm = JAM_NYATA()
    drawText(string.format("%02d:%02d", hh, mm), 0.17, timeC, 1.5, 255, 255, 255, 255)

    local km = tostring(math.floor(odometer[key]))
    local mx = 0.205
    drawText(km, mx, timeC, 1.5, 255, 255, 255, 255)
    drawText("km", mx + textWidth(km, 1.5) + VX(0.4), timeC + VY(0.2 - 0.49), 1.2, 255, 255, 255, 255)

    -- bensin (bensin.lua): "BBM xx%", merah di bawah 15%, kuning di bawah 30%
    local bb = BENSIN and BENSIN.dapat and BENSIN.dapat(veh)
    if bb then
        local fx = mx + textWidth(km, 1.5) + VX(0.4) + textWidth("km", 1.2) + VX(2.0)
        local fr, fg, fb = 255, 255, 255
        if bb < 15 then fr, fg, fb = 239, 2, 2 elseif bb < 30 then fr, fg, fb = 239, 164, 2 end
        drawText("BBM " .. bb .. "%", fx, timeC, 1.5, fr, fg, fb, 255)
    end
end

-- ============================================================
--  LOGIKA (dari main.lua)
-- ============================================================
local function initPlayer(ped)
    -- CATATAN: versi lama mengatur health = 100 untuk ped non-freemode. Di GTA health 100
    -- itu batas mati, jadi bar jadi kosong. Health sekarang TIDAK diubah sama sekali.
    voiceIdx = CONFIG.VoicePlayerIndex

    for i = 1, #CONFIG.NoRadarVehicles do
        noRadarHash[u32(N.GET_HASH_KEY(CONFIG.NoRadarVehicles[i]))] = true
    end
end

local function setSeatbelt(on, silent)
    if seatbeltOn == on then return end
    seatbeltOn = on
    if not silent then
        notify(on and "Seat Belt Enabled" or "Seat Belt Disabled")
    end
end

local function seatbeltCore(ped, veh)
    if noBeltVehicle(veh) then return end   -- motor & sepeda: tanpa sabuk / tanpa efek terlempar

    local prevSpeed = currSpeed
    currSpeed = N.GET_ENTITY_SPEED(veh) or 0.0
    N.SET_PED_CONFIG_FLAG(ped, 32, true)

    if not seatbeltOn then
        local _, sy = vec3(N.GET_ENTITY_SPEED_VECTOR(veh, true))
        local movingFwd = sy > 1.0
        local dt = N.GET_FRAME_TIME() or 0.0
        if dt > 0.0 then
            local acc = (prevSpeed - currSpeed) / dt
            if movingFwd
                and prevSpeed > (CONFIG.EjectSpeed / 2.237)
                and acc > (CONFIG.EjectAccel * 9.81) then
                local px, py, pz = vec3(N.GET_ENTITY_COORDS(ped, true))
                N.SET_ENTITY_COORDS(ped, px, py, pz - 0.47, true, true, true, false)
                N.SET_ENTITY_VELOCITY(ped, prevVel.x, prevVel.y, prevVel.z)
                N.SET_PED_TO_RAGDOLL(ped, 1000, 1000, 0, 0, 0, 0)
                return
            end
        end
        prevVel.x, prevVel.y, prevVel.z = vec3(N.GET_ENTITY_VELOCITY(veh))
    else
        N.DISABLE_CONTROL_ACTION(0, 75, true)
    end
end

-- ============================================================
--  RADAR / MINIMAP
-- ============================================================
-- Bar HP/armor bawaan GTA dibiarkan tampil (tidak disembunyikan).

local radarVisible = false  -- status radar yang KITA terapkan di frame terakhir

-- masa pemanasan: true selama minimap bawaan masih perlu waktu untuk siap setelah masuk game
local function warmupActive()
    local need = tonumber(CONFIG.RadarWarmupFrames) or 0
    if need <= 0 or readyFrames >= need then return false end
    local faded = N.IS_SCREEN_FADED_IN()
    local loading = N.GET_IS_LOADING_SCREEN_ACTIVE()
    if faded == nil then faded = true end          -- native tidak ada -> tetap hitung frame
    if truthy(faded) and not truthy(loading) then readyFrames = readyFrames + 1 end
    return readyFrames < need
end

-- layar belum siap: pause menu / loading / fade. Minimap bawaan sedang di-reset game.
local function screenBlocked()
    if truthy(N.IS_PAUSE_MENU_ACTIVE()) then return true end
    if truthy(N.GET_IS_LOADING_SCREEN_ACTIVE()) then return true end
    local faded = N.IS_SCREEN_FADED_IN()
    if faded ~= nil and not truthy(faded) then return true end
    return false
end

-- ---------- penyegaran minimap (anti blank saat awal permainan) ----------
-- Urutan per penyegaran: radar OFF 150 ms -> peta besar ON 300 ms -> peta besar OFF + zoom default.
-- Memaksa game membangun ulang tekstur minimap, sama seperti yang terjadi saat naik kendaraan.
local kick = { readySince = nil, done = 0, stage = 0, stageAt = 0, finished = false }
local kickHide = false   -- true = updateRadar mematikan radar sebentar (tahap 1)

local function radarKick()
    local list = CONFIG.RadarKickAtMs
    if type(list) ~= "table" or #list == 0 then return end
    if kick.finished then return end      -- penyegaran cukup SEKALI per sesi (anti minimap kedip & bar bawaan muncul)
    local t = now()
    if screenBlocked() then
        -- pause / loading / fade: minimap di-reset game -> mulai hitung dari awal lagi
        if kick.stage == 2 then N.SET_BIGMAP_ACTIVE(false, false) end
        kick.readySince, kick.done, kick.stage = nil, 0, 0
        kickHide = false
        return
    end
    if kick.readySince == nil then kick.readySince = t end
    if kick.stage == 0 then
        local nextAt = list[kick.done + 1]
        if nextAt and t - kick.readySince >= nextAt then
            kick.stage, kick.stageAt = 1, t
        end
        return
    end
    if kick.stage == 1 then
        kickHide = true
        if t - kick.stageAt >= 150 then
            kickHide = false
            kick.stage, kick.stageAt = 2, t
        end
    elseif kick.stage == 2 then
        N.SET_BIGMAP_ACTIVE(true, false)
        if t - kick.stageAt >= 300 then
            N.SET_BIGMAP_ACTIVE(false, false)
            N.SET_RADAR_ZOOM(0)
            kick.done = kick.done + 1
            kick.stage = 0
            if kick.done >= #list then kick.finished = true end
        end
    end
end

local function updateRadar(inVeh, veh, warm)
    local t = now()
    local show
    if warm or CONFIG.RadarAlways then
        show = true
    else
        show = (inVeh and hudShown) and true or false
        if show and veh and truthy(N.DOES_ENTITY_EXIST(veh)) and noRadarHash[u32(N.GET_ENTITY_MODEL(veh))] then
            show = false
        end
    end

    if kickHide then show = false end     -- tahap 1 penyegaran minimap
    N.DISPLAY_RADAR(show)                 -- tiap frame, tanpa cache
    radarVisible = show
    _G.HudRadarShown = show               
end

-- dipertahankan supaya script lain yang memanggil HudResync() tidak error (tidak ada handle lagi di sini)
_G.HudResync = function() end

-- ---------- suara ----------
local function myVoiceIndex()
    return voiceIdx or tonumber(N.PLAYER_ID()) or 0
end

local function scanTalkers()
    local list = {}
    for i = 0, 31 do
        if truthy(N.NETWORK_IS_PLAYER_TALKING(i)) then list[#list + 1] = i end
    end
    return list
end

local function updateVoice()
    local t = now()

    if CONFIG.VoiceMode == "key" then
        rawTalking = truthy(N.IS_CONTROL_PRESSED(0, CONFIG.TalkKey))
            or (native and native.ptt and native.ptt()) or false   -- klik trackpad kanan (mic.c)
    else
        rawTalking = truthy(N.NETWORK_IS_PLAYER_TALKING(myVoiceIndex()))
    end

    -- suara karakter game asli (dialog/ambient speech milik ped pemain)
    if CONFIG.VoiceCharacterSpeech and not rawTalking then
        local ped = N.PLAYER_PED_ID()
        if ped and (truthy(N.IS_ANY_SPEECH_PLAYING(ped)) or truthy(N.IS_AMBIENT_SPEECH_PLAYING(ped))) then
            rawTalking = true
        end
    end
    if rawTalking then talkUntil = t + CONFIG.TalkHoldMs end

    -- scan semua index (hanya saat DEBUG / kalibrasi, 6x per detik)
    if (DEBUG or calibUntil > 0) and t - lastScan >= 150 then
        lastScan = t
        talkers = scanTalkers()
        if calibUntil > 0 then
            for i = 1, #talkers do
                calibHits[talkers[i]] = (calibHits[talkers[i]] or 0) + 1
            end
        end
    end

    if CONFIG.VoiceMode ~= "key" and pressedEdge(CONFIG.CalibrateKey) and calibUntil == 0 then
        calibUntil = t + 4000
        calibHits = {}
        notify("Kalibrasi suara: bicara terus 4 detik (yang lain diam)")
    end

    if calibUntil > 0 and t >= calibUntil then
        calibUntil = 0
        local best, bestN = nil, 0
        for idx, n in pairs(calibHits) do
            if n > bestN then best, bestN = idx, n end
        end
        if best and bestN >= 3 then
            voiceIdx = best
            notify("Index suara = " .. best .. " (isi ke CONFIG.VoicePlayerIndex)")
        else
            notify("Suara tidak terdeteksi, coba lagi")
        end
    end
end

-- API alkohol untuk script lain: HUD_SetAlcohol(0..100), HUD_AddAlcohol(+/-n)
local alcManual = false
function HUD_SetAlcohol(v) alcohol = math.max(0.0, math.min(100.0, tonumber(v) or 0.0)); alcManual = true end
function HUD_AddAlcohol(v) HUD_SetAlcohol(alcohol + (tonumber(v) or 0.0)) end

-- ---------- alkohol: hanya bar, mengikuti efek mabuk BAWAAN game (tanpa menambah efek) ----------
-- Game tidak punya native "kadar mabuk". Yang bisa dibaca: modifier timecycle "drunk" yang sedang aktif.
-- Alur bar:
--   1) efek mabuk mulai (minum)  -> bar NAIK pelan (AlcoholRiseSeconds)
--   2) setelah puncak            -> bar TURUN pelan, dijadwalkan habis tepat di akhir efek
--                                   (lama efek dipelajari dari episode sebelumnya)
--   3) efek mabuk berakhir (sadar) -> sisa bar langsung dikosongkan cepat (AlcoholSoberDrain),
--                                   tidak ada lagi bar nyangkut setelah sadar.
local drunkIdx    = nil
local probeTries  = 0
local probeNextMs = 0
local alcActive   = false   -- efek mabuk game sedang aktif
local alcActiveT  = 0.0     -- sudah berapa detik efek aktif
local alcPeak     = 0.0     -- level puncak saat fase turun dimulai
local alcExpect   = nil     -- perkiraan total lama efek (detik)

local function probeDrunkIndex()
    local cur = i32(N.GET_TIMECYCLE_MODIFIER_INDEX())
    local trn = i32(N.GET_TIMECYCLE_TRANSITION_MODIFIER_INDEX())
    if cur ~= -1 or (trn and trn ~= -1) then return end      -- ada modifier lain aktif: jangan diganggu
    N.SET_TIMECYCLE_MODIFIER("drunk")
    local idx = i32(N.GET_TIMECYCLE_MODIFIER_INDEX())
    N.CLEAR_TIMECYCLE_MODIFIER()                              -- sama frame: tidak sempat tampil
    probeTries = probeTries + 1
    if idx and idx >= 0 then drunkIdx = idx end
end

local function alcoholTick()
    local t = now()
    local dt = (alcLastMs > 0) and ((t - alcLastMs) / 1000) or 0.016
    if dt < 0 or dt > 0.5 then dt = 0.016 end
    alcLastMs = t

    -- cari indeks modifier "drunk" (diulang tiap 5 dtk sampai ketemu, maks 60 percobaan)
    if not drunkIdx and probeTries < 60 and t >= probeNextMs then
        probeNextMs = t + 5000
        if not truthy(N.IS_PAUSE_MENU_ACTIVE()) then probeDrunkIndex() end
    end

    local active = false
    if drunkIdx then
        local cur = i32(N.GET_TIMECYCLE_MODIFIER_INDEX())
        local trn = i32(N.GET_TIMECYCLE_TRANSITION_MODIFIER_INDEX())
        active = (cur == drunkIdx) or (trn == drunkIdx)
    end

    local riseSec = math.max(CONFIG.AlcoholRiseSeconds, 1.0)

    if active then
        if not alcActive then                       -- efek baru mulai (minum)
            alcActive, alcActiveT, alcManual = true, 0.0, false
        end
        alcActiveT = alcActiveT + dt
        local expect = alcExpect or CONFIG.AlcoholExpectSeconds
        if expect < riseSec + 5.0 then expect = riseSec + 5.0 end

        if alcActiveT < riseSec then
            -- fase minum: naik pelan
            alcohol = math.min(100.0, alcohol + (100.0 / riseSec) * dt)
            alcPeak = alcohol
        else
            -- fase mulai sadar: turun pelan, habis kira-kira saat efek berakhir
            local frac = 1.0 - (alcActiveT - riseSec) / (expect - riseSec)
            if frac < 0.06 then frac = 0.06 end     -- sisa kecil selama efek masih ada
            local target = alcPeak * frac
            if alcohol > target then
                alcohol = math.max(target, alcohol - 30.0 * dt)
            end
        end
    else
        if alcActive then                           -- efek BARU SAJA berakhir (sadar)
            alcActive = false
            if alcActiveT > 8.0 then                -- pelajari lama efek untuk episode berikutnya
                alcExpect = alcExpect and (alcExpect * 0.4 + alcActiveT * 0.6) or alcActiveT
            end
            alcActiveT = 0.0
        end
        if alcManual then
            if CONFIG.AlcoholDecay > 0 and alcohol > 0 then
                alcohol = math.max(0.0, alcohol - CONFIG.AlcoholDecay * dt)
            end
        elseif alcohol > 0 then
            alcohol = math.max(0.0, alcohol - CONFIG.AlcoholSoberDrain * dt)   -- sadar -> bar cepat habis
        end
    end
end

-- ---------- stamina lari: baca native, kalibrasi otomatis, cadangan simulasi ----------
-- Nilai native bisa "terpakai" (0 = penuh) atau "sisa" (penuh = angka besar), skala 0..1 atau 0..100.
-- Nilai saat diam >1,5 dtk dianggap penuh; sisanya diukur dari selisihnya. Jika native tidak bergerak
-- sama sekali saat lari >3 dtk, bar dihitung sendiri dari status sprint.
local function staminaLevel(ped, dt)
    local sprinting = truthy(N.IS_PED_SPRINTING(ped))
    local spd = tonumber(N.GET_ENTITY_SPEED(ped)) or 0
    local idle = (not sprinting) and spd < 0.3

    stamIdleT   = idle and (stamIdleT + dt) or 0.0
    stamSprintT = sprinting and (stamSprintT + dt) or 0.0

    -- simulasi cadangan
    if sprinting then
        stamSim = math.max(0.0, stamSim - dt / math.max(CONFIG.StaminaSimDrain, 1.0))
    else
        stamSim = math.min(1.0, stamSim + dt / math.max(CONFIG.StaminaSimRegen, 1.0))
    end

    local st = tonumber(N.GET_PLAYER_SPRINT_STAMINA_REMAINING(N.PLAYER_ID()))
    if st == nil or st ~= st or st > 1.0e6 or st < -1.0e6 then
        return stamSim                                -- native tidak terbaca
    end
    if math.abs(st) > stamSeenMax then stamSeenMax = math.abs(st) end

    if stamIdleT > 1.5 or stamFull == nil then
        if stamIdleT > 1.5 or idle then stamFull = st end
    end
    if stamFull == nil then return stamSim end

    -- skala: 0..100 kecuali terbukti hanya 0..1 setelah sprint >2,5 dtk
    local unit = 100.0
    if stamSprintT > 2.5 and stamSeenMax <= 1.5 then unit = 1.0 end

    local d = math.abs(st - stamFull)
    if d > stamFar then stamFar = d end
    local range = math.max(unit, stamFar)

    if stamFar >= 0.02 * unit then
        stamDead = false                              -- native bergerak: percaya native
    elseif stamSprintT > 3.0 then
        stamDead = true                               -- native diam saat lari: pakai simulasi
    end
    if stamDead then return stamSim end

    return clamp01(1.0 - d / range)
end

local function drawHud(ped, inVeh, veh)
    -- dt dari GET_GAME_TIMER (GET_FRAME_TIME bisa mengembalikan 0 -> bar tidak pernah terisi)
    local t = now()
    local dt = (lastFrameMs > 0) and ((t - lastFrameMs) / 1000) or 0.016
    lastFrameMs = t
    if dt < 0.001 then dt = 0.016 elseif dt > 0.1 then dt = 0.1 end
    local k = clamp01(dt / 0.2)                      -- transition: .2s

    local hp    = i32(N.GET_ENTITY_HEALTH(ped)) or 100
    local maxhp = i32(N.GET_ENTITY_MAX_HEALTH(ped)) or 200
    if maxhp <= 100 or maxhp > 2000 then maxhp = 200 end
    local armor = i32(N.GET_PED_ARMOUR(ped)) or 0
    if armor < 0 or armor > 100 then armor = clamp01(armor / 100) * 100 end
    dbgHp, dbgMax, dbgArmor = hp, maxhp, armor
    local hpT   = clamp01((hp - 100) / (maxhp - 100))
    if KEMATIAN and KEMATIAN.sekarat then hpT = 0.0 end          -- sekarat: bar darah kosong total
    local arT   = clamp01(armor / 100)

    -- di bawah air: tampilkan sisa napas (oksigen) menggantikan armor.
    -- Oksigen habis = bar TETAP kosong, baru terisi lagi setelah naik ke permukaan / menghirup napas.
    local underwater = truthy(N.IS_PED_SWIMMING_UNDER_WATER(ped))
    local showOxy = false
    if underwater then
        local rem = tonumber(N.GET_PLAYER_UNDERWATER_TIME_REMAINING(N.PLAYER_ID()))
        local valid = rem ~= nil and rem >= 0 and rem < 1000
        if valid then
            if not wasUnder and dispOxy >= 0.95 then oxyMax = math.max(rem, 1.0) end  -- mulai dari napas penuh
            if rem > oxyMax then oxyMax = rem end
            local f = clamp01(rem / oxyMax)
            -- bar sudah kosong lalu game tiba-tiba melaporkan penuh: abaikan, tetap kosong sampai ke permukaan
            if oxyTarget <= 0.05 and f > 0.5 then f = 0.0 end
            oxyTarget = f
        else
            -- nilai tidak terbaca / negatif (oksigen habis): jangan lompat ke penuh
            if oxyTarget < 0.2 then oxyTarget = 0.0 end   -- habis -> kosong
            -- selain itu pertahankan nilai terakhir
        end
        dispOxy = dispOxy + (oxyTarget - dispOxy) * k
        oxyRefill = false
        showOxy = true
    else
        if wasUnder then oxyRefill = true end             -- baru muncul ke permukaan: isi lagi
        if oxyRefill then
            oxyTarget = 1.0
            dispOxy = math.min(1.0, dispOxy + dt / 0.8)   -- terisi penuh dalam ~0,8 detik
            showOxy = true
            if dispOxy >= 0.999 then oxyRefill = false end
        else
            oxyTarget, dispOxy = 1.0, 1.0
        end
    end
    wasUnder = underwater

    dispHealth = dispHealth + (hpT - dispHealth) * k
    dispArmor  = dispArmor  + (arT - dispArmor)  * k

    -- nafas: di bawah air = oksigen, di darat = stamina lari
    local breath
    if showOxy then
        breath = dispOxy
        dispStam = 1.0
    else
        local target = 1.0
        if inVeh then
            stamIdleT, stamSprintT, stamSim = 0.0, 0.0, 1.0
        else
            target = staminaLevel(ped, dt)
        end
        dispStam = dispStam + (target - dispStam) * k
        breath = dispStam

        -- bar nafas hanya tampilan; game tidak ikut berhenti. Paksa: habis -> tidak bisa sprint
        -- sampai pulih ke StaminaRecover (histeresis supaya tidak kedip lari-jalan-lari).
        if inVeh or _G.JISUNG_INF_STAMINA then
            stamExhaust = false
        elseif target <= 0.02 then
            stamExhaust = true
        elseif target >= CONFIG.StaminaRecover then
            stamExhaust = false
        end
        if stamExhaust then
            N.DISABLE_CONTROL_ACTION(0, 21, true)          -- 21 = INPUT_SPRINT
            N.SET_PED_MAX_MOVE_BLEND_RATIO(ped, 2.0)       -- 2.0 = lari biasa, 3.0 = sprint
        end
    end

    local st = _G.STATUS
    local lapar, haus
    if st and st.tampil then lapar, haus = clamp01((st.lapar or 0) / 100), clamp01((st.haus or 0) / 100) end
    drawBars(dispHealth, dispArmor, breath, clamp01(alcohol / 100), showOxy and "water" or "oxygen", lapar, haus)
    drawCompass(N.GET_ENTITY_HEADING(ped) or 0.0)

    if inVeh and veh then
        drawCarInfo(veh, ped)
    end
end

-- ============================================================
--  LOOP UTAMA
-- ============================================================
local function frame()
    local ped = N.PLAYER_PED_ID()
    if not ped then return end

    if not initDone then
        initPlayer(ped)
        initDone = true
    end

    updateAspect()

    if pressedEdge(CONFIG.ToggleKey) then
        hudShown = not hudShown
        notify(hudShown and "HUD ON" or "HUD OFF")
    end

    local inVeh = truthy(N.IS_PED_IN_ANY_VEHICLE(ped, false))
    local veh = inVeh and N.GET_VEHICLE_PED_IS_IN(ped, false) or nil

    if inVeh and veh and noBeltVehicle(veh) then
        -- motor/sepeda: tombol sabuk dimatikan, sabuk selalu lepas
        currSpeed = 0.0
        setSeatbelt(false, true)
    elseif inVeh and veh then
        if pressedEdge(CONFIG.ToggleSeatbelt) then
            setSeatbelt(not seatbeltOn)
        end
        seatbeltCore(ped, veh)
    else
        currSpeed = 0.0
        setSeatbelt(false, true)
    end

    local warm = warmupActive()
    updateRadar(inVeh, veh, warm)
    updateVoice()
    alcoholTick()

    if hudShown and not truthy(N.IS_PAUSE_MENU_ACTIVE()) and not (PAUSEMENU and PAUSEMENU.terbuka()) then
        drawHud(ped, inVeh, veh)
    end
end

local function drawDebug()
    local txt = "[HUD] on=" .. tostring(hudShown) .. " aspect=" .. string.format("%.2f", ASPECT) .. " talk=" .. tostring(rawTalking) .. " me=" .. tostring(myVoiceIndex())
        .. " hp=" .. dbgHp .. "/" .. dbgMax .. " ar=" .. dbgArmor
        .. " talkers=" .. table.concat(talkers, ",")
    local miss = {}
    for name in pairs(missing) do
        miss[#miss + 1] = name
        if #miss >= 3 then break end
    end
    if #miss > 0 then txt = txt .. "  MISSING: " .. table.concat(miss, ",") end
    if lastNativeErr then txt = txt .. "  NERR: " .. lastNativeErr:sub(1, 60) end
    if lastError then txt = txt .. "  ERR: " .. lastError:sub(1, 80) end
    drawText(txt, 0.01, 0.02, 1.4, 255, 230, 0, 255)
end

-- ============================================================
--  HOOK YANG DIPANGGIL VELORA (global)
-- ============================================================
-- sambung ke onFrame/onShutdown yang sudah ada (jisung_script, menu, dll) supaya tidak tertimpa
local prevOnFrame = onFrame
local wasCinema = false
local hudSesi = false     -- true selama HUD berjalan di sesi Roleplay

-- kembalikan hal yang sempat diubah HUD saat keluar dari Roleplay
local function akhiriHud()
    hudSesi, wasCinema, initDone = false, false, false
    radarVisible, kickHide, kick.stage = false, false, 0
    _G.HudRadarShown = nil
    setSeatbelt(false, true)
    pcall(N.SET_BIGMAP_ACTIVE, false, false)
    pcall(N.DISPLAY_RADAR, true)
end

function onFrame()
    if prevOnFrame then prevOnFrame() end
    if not (ROLEPLAY and ROLEPLAY.aktif and ROLEPLAY.aktif()) then
        if hudSesi then akhiriHud() end
        return                                  -- Story Mode / menu pilihan: HUD diam total
    end
    if not hudSesi then
        hudSesi = true
        notify("~g~HUD loaded. X = sabuk, F7 = toggle HUD.")
    end
    if _G.CinemaActive then
        wasCinema = true
        -- Mode Sinematik mengatur radar sendiri
        radarVisible = false
        kickHide, kick.stage = false, 0
        return                                  -- HUD buatan disembunyikan
    end
    if wasCinema then wasCinema = false; radarVisible = true end   -- radar dinyalakan lagi oleh mode sinematik
    -- Selalu dijalankan (terpisah dari HUD buatan): error di HUD tidak boleh melewatkan frame
    pcall(radarKick)
    local ok, err = pcall(frame)
    if not ok then
        err = tostring(err)
        if err ~= lastError then
            lastError = err
            if print then print("[hud] error: " .. err) end
        end
    end
    if DEBUG then pcall(drawDebug) end
end

local prevOnShutdown = onShutdown
function onShutdown()
    if prevOnShutdown then prevOnShutdown() end
    pcall(N.DISPLAY_RADAR, true)
end
