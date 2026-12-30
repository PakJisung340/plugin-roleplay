-- kembang_api.lua: port ak_fireworks (AK_Scripts). Bukan lagi perintah /firework: kembang api adalah item inventory,
-- dinyalakan dari inventory (KOTAK). Pemain lain yang dekat melihatnya lewat pesan job "kembangapi <jenis> <x> <y> <z>".
KEMBANGAPI = {}
local N = Native

local PTFX = "scr_indep_fireworks"
local DICT, ANIM, LAMA_PASANG = "anim@mp_fireworks", "place_firework_3_box", 2000
local JARAK_LIHAT = 250.0      -- meter: kembang api pemain lain di luar jarak ini tidak dimunculkan
local MAKS_SEKALIGUS = 6       -- batas kembang api yang menyala bersamaan di satu PS4

local WARNA = { { 255, 0, 0 }, { 0, 255, 0 }, { 0, 0, 255 } }
local JENIS = {
  kembangapi1 = { prop = "ind_prop_firework_04", efek = "scr_indep_firework_shotburst", tembak = 1,   jeda = 1500, warna = WARNA },
  kembangapi2 = { prop = "ind_prop_firework_03", efek = "scr_indep_firework_starburst", tembak = 15,  jeda = 1700, warna = WARNA },
  kembangapi3 = { prop = "ind_prop_firework_02", efek = "scr_indep_firework_shotburst", tembak = 100, jeda = 200,
                  warna = { { 255, 255, 255 } } },
}

local menyala, punyaku = 0, false
local buf = native.alloc(4)
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end

local function tunggu(cek)
  local t = GetGameTimer()
  while not ya(cek()) and GetGameTimer() - t < 2000 do Wait(0) end
  return ya(cek())
end

local function pasangProp(nama, x, y, z, h)
  local model = native.joaat(nama)
  N.REQUEST_MODEL(model)
  if not tunggu(function() return N.HAS_MODEL_LOADED(model) end) then return nil end
  local p = N.CREATE_OBJECT(model, x, y, z, false, false, false)     -- lokal: tiap PS4 membuat sendiri
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not p or p == 0 then return nil end
  N.PLACE_OBJECT_ON_GROUND_PROPERLY(p)
  N.SET_ENTITY_HEADING(p, h)
  N.FREEZE_ENTITY_POSITION(p, true)
  return p
end

local function hapusProp(p)
  if not p or not ya(N.DOES_ENTITY_EXIST(p)) then return end
  N.SET_ENTITY_AS_MISSION_ENTITY(p, true, true)
  native.poke(buf, "i32", p)
  N.DELETE_OBJECT(buf)
end

-- x, y, z = titik di tanah. selesai() dipanggil setelah tembakan terakhir.
local function nyalakan(j, x, y, z, h, selesai)
  menyala = menyala + 1
  CreateThread(function()
    local ok, e = pcall(function()
      local prop = pasangProp(j.prop, x, y, z, h)
      N.REQUEST_NAMED_PTFX_ASSET(PTFX)
      if tunggu(function() return N.HAS_NAMED_PTFX_ASSET_LOADED(PTFX) end) then
        for i = 1, j.tembak do
          if not aktif() then break end
          local c = j.warna[(i - 1) % #j.warna + 1]
          N.USE_PARTICLE_FX_ASSET(PTFX)
          N.SET_PARTICLE_FX_NON_LOOPED_COLOUR(c[1] / 255, c[2] / 255, c[3] / 255)
          N.START_PARTICLE_FX_NON_LOOPED_AT_COORD(j.efek, x, y, z + 0.5, 0.0, 0.0, 0.0, 1.0, false, false, false)
          Wait(j.jeda)
        end
      end
      hapusProp(prop)
    end)
    menyala = menyala - 1
    if selesai then selesai() end
    if not ok and log then log("kembang_api: " .. tostring(e)) end
  end)
end

-- dipanggil inventory.lua. true = mulai memasang (item sudah diambil dari tas; dikembalikan kalau batal).
function KEMBANGAPI.pakai(kode, nama)
  local j = JENIS[kode]
  if not j then return false end
  local ped = N.PLAYER_PED_ID()
  if sekarat() or not ya(N.IS_PED_ON_FOOT(ped)) or ya(N.IS_PED_RAGDOLL(ped)) then
    native.notify("nyalakan kembang api sambil berdiri"); return false
  end
  if ya(N.GET_INTERIOR_FROM_ENTITY(ped) ~= 0) then native.notify("kembang api hanya di luar ruangan"); return false end
  if punyaku or menyala >= MAKS_SEKALIGUS then native.notify("tunggu kembang api sebelumnya selesai"); return false end
  if not INVENTORY.kurang(kode, 1) then return false end
  punyaku = true
  CreateThread(function()
    N.REQUEST_ANIM_DICT(DICT)
    if tunggu(function() return N.HAS_ANIM_DICT_LOADED(DICT) end) then
      N.TASK_PLAY_ANIM(ped, DICT, ANIM, 8.0, -8.0, LAMA_PASANG, 0, 0.0, false, false, false)
    end
    local t, batal = GetGameTimer(), false
    while GetGameTimer() - t < LAMA_PASANG do
      if not aktif() or sekarat() or ya(N.IS_PED_RAGDOLL(ped)) then batal = true; break end
      N.DISABLE_CONTROL_ACTION(0, 24, true)
      N.DISABLE_CONTROL_ACTION(0, 257, true)
      N.DISABLE_CONTROL_ACTION(0, 23, true)
      if PROGRES and PROGRES.gambar then PROGRES.gambar("Menyalakan " .. nama, (GetGameTimer() - t) / LAMA_PASANG) end
      Wait(0)
    end
    N.STOP_ANIM_TASK(ped, DICT, ANIM, 1.0)
    if batal then INVENTORY.tambah(kode, 1); punyaku = false; return end
    local x, y, z = N.GET_ENTITY_COORDS(ped, true)
    local h = N.GET_ENTITY_HEADING(ped)
    x, y, z = x - math.sin(math.rad(h)) * 1.5, y + math.cos(math.rad(h)) * 1.5, z - 0.98
    if ROLEPLAY.kirimJob then ROLEPLAY.kirimJob(string.format("kembangapi %s %.1f %.1f %.1f", kode, x, y, z), "*") end
    nyalakan(j, x, y, z, h, function() punyaku = false end)
  end)
  return true
end

-- kembang api pemain lain (dipanggil JOB.pesan di job.lua)
function KEMBANGAPI.teman(kode, x, y, z)
  local j = JENIS[kode]
  if not (j and x and y and z) or menyala >= MAKS_SEKALIGUS then return end
  local px, py, pz = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
  if (px - x) ^ 2 + (py - y) ^ 2 + (pz - z) ^ 2 > JARAK_LIHAT ^ 2 then return end
  nyalakan(j, x + 0.0, y + 0.0, z + 0.0, 0.0)
end
