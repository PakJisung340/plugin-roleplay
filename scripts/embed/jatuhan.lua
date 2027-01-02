-- jatuhan.lua: buang barang dari inventory ke tanah, bisa dipungut siapa saja. Data dipegang relay.py.
local N = Native
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local PUNGUT = 51             -- D-pad kanan
local JARAK_PUNGUT = 1.6
local PROP = "prop_cs_cardbox_01"

JATUHAN = {}
local daftar, objek, tunda = {}, {}, {}
local siap, seq, listAt = false, 0, 0     -- siap: relay sudah membalas, jadi relay.py mendukung fitur ini
local buf = native.alloc(4)

local function baru() if seq == 0 then seq = GetGameTimer() % 100000000 end; seq = seq + 1; return seq end
local function kirim(p) ROLEPLAY.kirimBagasi(p) end

local function hapus(id)
  local o = objek[id]
  if o and ya(N.DOES_ENTITY_EXIST(o)) then
    N.SET_ENTITY_AS_MISSION_ENTITY(o, true, true)
    native.poke(buf, "i32", o)
    N.DELETE_OBJECT(buf)
  end
  objek[id] = nil
end

local function op(jenis, isi, kode, n)
  local s = baru()
  local pesan = string.format("%s %s %d", jenis, isi, s)
  tunda[s] = { jenis = jenis, kode = kode, n = n, pesan = pesan, at = GetGameTimer() }
  kirim(pesan)
end

function JATUHAN.buang(it, jumlah)
  if not siap then native.notify("server belum mendukung buang barang\nperbarui relay.py"); return end
  if next(tunda) then native.notify("tunggu sebentar"); return end
  if it.jenis == "uang" then native.notify("uang tidak bisa dibuang"); return end
  local ped = N.PLAYER_PED_ID()
  if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then native.notify("turun dari kendaraan dulu"); return end
  local kode, n
  if it.jenis == "senjata" then
    if not INVENTORY.senjataPribadi(it.kode) then native.notify("senjata dinas tidak bisa dibuang"); return end
    local nama, peluru = INVENTORY.lepasSenjata(it.kode)
    if not nama then return end
    kode, n = "wp_" .. nama, peluru
  else
    kode, n = it.kode, math.min(math.floor(jumlah), INVENTORY.jumlah(it.kode))
    if n < 1 or not INVENTORY.kurang(kode, n) then return end
  end
  local x, y, z = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, 0.0, 0.8, -0.95)
  op("d", string.format("%s %d %.2f %.2f %.2f", kode, n, x, y, z), kode, n)
end

local function terimaBarang(kode, n)
  local wp = kode:match("^wp_(.+)$")
  if wp then
    if not INVENTORY.bolehTerimaSenjata(wp) then return false end
  elseif not INVENTORY.muat(kode, n) then return false end
  INVENTORY.kembalikan(kode, n)
  return true
end

-- paket "MABAR1j": "0 daftar <id,kode,n,x,y,z;...|->" atau "<seq> <ok|penuh|kosong|tolak> <jumlah> <kode>"
function JATUHAN.paket(d)
  siap = true
  local isi = d:match("^0 daftar (%S+)$")
  if isi then
    local ada = {}
    for id, kode, n, x, y, z in isi:gmatch("(%d+),([%w_]+),(%d+),([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)") do
      ada[id] = { kode = kode, n = tonumber(n), x = tonumber(x), y = tonumber(y), z = tonumber(z) }
    end
    for id in pairs(objek) do if not ada[id] then hapus(id) end end
    daftar = ada
    return
  end
  local s, hasil, n, kode = d:match("^(%d+) (%a+) (%d+) (%S+)$")
  local p = s and tunda[tonumber(s)]
  if not p then return end
  tunda[tonumber(s)] = nil
  listAt = 0
  if p.jenis == "d" then
    if hasil == "ok" then native.notify("dibuang: " .. INVENTORY.namaBarang(p.kode))
    else INVENTORY.kembalikan(p.kode, p.n); native.notify("tidak bisa dibuang, barang dikembalikan") end
  elseif hasil == "ok" then
    n = tonumber(n)
    if terimaBarang(kode, n) then native.notify("dipungut: " .. INVENTORY.namaBarang(kode))
    else                                                   -- tidak muat: taruh lagi di tanah
      local x, y, z = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
      op("d", string.format("%s %d %.2f %.2f %.2f", kode, n, x, y, z - 0.95), kode, n)
      native.notify("inventory penuh")
    end
  else
    native.notify("barang sudah tidak ada")
  end
end

local function bersihkan()
  for id in pairs(objek) do hapus(id) end
  daftar, tunda, siap = {}, {}, false
end

CreateThread(function()
  while true do
    local jeda = 500
    local ok, err = pcall(function()
      if not (ROLEPLAY and ROLEPLAY.aktif()) then bersihkan(); return end
      jeda = 0
      local now = GetGameTimer()
      local ped = N.PLAYER_PED_ID()
      local px, py, pz = N.GET_ENTITY_COORDS(ped, true)
      if now - listAt >= 2000 then listAt = now; kirim(string.format("l %.1f %.1f", px, py)) end
      for _, p in pairs(tunda) do                          -- kirim ulang (seq sama) sampai dibalas
        if now - p.at >= 1500 then p.at = now; kirim(p.pesan) end
      end
      local dekat, jarak = nil, JARAK_PUNGUT
      for id, b in pairs(daftar) do
        local j = math.sqrt((b.x - px) ^ 2 + (b.y - py) ^ 2 + (b.z + 1.0 - pz) ^ 2)
        if j < 40.0 then
          if not (objek[id] and ya(N.DOES_ENTITY_EXIST(objek[id]))) then
            local model = native.joaat(PROP)
            N.REQUEST_MODEL(model)
            if ya(N.HAS_MODEL_LOADED(model)) then
              local o = N.CREATE_OBJECT(model, b.x, b.y, b.z, false, false, false)
              N.PLACE_OBJECT_ON_GROUND_PROPERLY(o)
              N.FREEZE_ENTITY_POSITION(o, true)
              N.SET_ENTITY_COLLISION(o, false, false)
              objek[id] = o
              N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
            end
          end
          if j < jarak then dekat, jarak = id, j end
        else
          hapus(id)
        end
      end
      if dekat and not INVENTORY.terbuka() and ya(N.IS_PED_ON_FOOT(ped)) and not (KEMATIAN and KEMATIAN.sekarat) then
        local b = daftar[dekat]
        N.SET_TEXT_FONT(4)
        N.SET_TEXT_SCALE(0.4, 0.4)
        N.SET_TEXT_COLOUR(255, 255, 255, 255)
        N.SET_TEXT_CENTRE(true)
        N.SET_TEXT_OUTLINE()
        N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
        N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("D-PAD KANAN: pungut " .. INVENTORY.namaBarang(b.kode) ..
          (b.kode:match("^wp_") and "" or (" x" .. b.n)))
        N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, 0.86)
        N.DISABLE_CONTROL_ACTION(0, PUNGUT, true)
        if ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, PUNGUT)) and not next(tunda) then op("g", dekat) end
      end
    end)
    if not ok then log("jatuhan: " .. tostring(err)) end
    Wait(jeda)
  end
end)
