-- cayo.lua: pulau Cayo Perico (port load.lua resource FiveM). Dimuat saat pemain dekat pulau, selama mode Roleplay.

local N = Native

-- false = tidak memanggil ON_ENTER_MP (uji crash saat mendekat)
local PAKAI_MP = false

local IPL = {
  "h4_mph4_terrain_01_grass_0", "h4_mph4_terrain_01_grass_1", "h4_mph4_terrain_02_grass_0",
  "h4_mph4_terrain_02_grass_1", "h4_mph4_terrain_02_grass_2", "h4_mph4_terrain_02_grass_3",
  "h4_mph4_terrain_04_grass_0", "h4_mph4_terrain_04_grass_1", "h4_mph4_terrain_05_grass_0",
  "h4_mph4_terrain_06_grass_0", "h4_islandx_terrain_01", "h4_islandx_terrain_01_lod",
  "h4_islandx_terrain_01_slod", "h4_islandx_terrain_02", "h4_islandx_terrain_02_lod",
  "h4_islandx_terrain_02_slod", "h4_islandx_terrain_03", "h4_islandx_terrain_03_lod",
  "h4_islandx_terrain_04", "h4_islandx_terrain_04_lod", "h4_islandx_terrain_04_slod",
  "h4_islandx_terrain_05", "h4_islandx_terrain_05_lod", "h4_islandx_terrain_05_slod",
  "h4_islandx_terrain_06", "h4_islandx_terrain_06_lod", "h4_islandx_terrain_06_slod",
  "h4_islandx_terrain_props_05_a", "h4_islandx_terrain_props_05_a_lod", "h4_islandx_terrain_props_05_b",
  "h4_islandx_terrain_props_05_b_lod", "h4_islandx_terrain_props_05_c", "h4_islandx_terrain_props_05_c_lod",
  "h4_islandx_terrain_props_05_d", "h4_islandx_terrain_props_05_d_lod", "h4_islandx_terrain_props_05_d_slod",
  "h4_islandx_terrain_props_05_e", "h4_islandx_terrain_props_05_e_lod", "h4_islandx_terrain_props_05_e_slod",
  "h4_islandx_terrain_props_05_f", "h4_islandx_terrain_props_05_f_lod", "h4_islandx_terrain_props_05_f_slod",
  "h4_islandx_terrain_props_06_a", "h4_islandx_terrain_props_06_a_lod", "h4_islandx_terrain_props_06_a_slod",
  "h4_islandx_terrain_props_06_b", "h4_islandx_terrain_props_06_b_lod", "h4_islandx_terrain_props_06_b_slod",
  "h4_islandx_terrain_props_06_c", "h4_islandx_terrain_props_06_c_lod", "h4_islandx_terrain_props_06_c_slod",
  "h4_mph4_terrain_01", "h4_mph4_terrain_01_long_0", "h4_mph4_terrain_02",
  "h4_mph4_terrain_03", "h4_mph4_terrain_04", "h4_mph4_terrain_05",
  "h4_mph4_terrain_06", "h4_mph4_terrain_06_strm_0", "h4_mph4_terrain_lod",
  "h4_mph4_terrain_occ_00", "h4_mph4_terrain_occ_01", "h4_mph4_terrain_occ_02",
  "h4_mph4_terrain_occ_03", "h4_mph4_terrain_occ_04", "h4_mph4_terrain_occ_05",
  "h4_mph4_terrain_occ_06", "h4_mph4_terrain_occ_07", "h4_mph4_terrain_occ_08",
  "h4_mph4_terrain_occ_09", "h4_boatblockers", "h4_islandx",
  "h4_islandx_disc_strandedshark", "h4_islandx_disc_strandedshark_lod", "h4_islandx_disc_strandedwhale",
  "h4_islandx_disc_strandedwhale_lod", "h4_islandx_props", "h4_islandx_props_lod",
  "h4_islandx_sea_mines", "h4_mph4_island", "h4_mph4_island_long_0",
  "h4_mph4_island_strm_0", "h4_aa_guns", "h4_aa_guns_lod",
  "h4_beach", "h4_beach_bar_props", "h4_beach_lod",
  "h4_beach_party", "h4_beach_party_lod", "h4_beach_props",
  "h4_beach_props_lod", "h4_beach_props_party", "h4_beach_props_slod",
  "h4_beach_slod", "h4_islandairstrip", "h4_islandairstrip_doorsclosed",
  "h4_islandairstrip_doorsclosed_lod", "h4_islandairstrip_doorsopen", "h4_islandairstrip_doorsopen_lod",
  "h4_islandairstrip_hangar_props", "h4_islandairstrip_hangar_props_lod", "h4_islandairstrip_hangar_props_slod",
  "h4_islandairstrip_lod", "h4_islandairstrip_props", "h4_islandairstrip_propsb",
  "h4_islandairstrip_propsb_lod", "h4_islandairstrip_propsb_slod", "h4_islandairstrip_props_lod",
  "h4_islandairstrip_props_slod", "h4_islandairstrip_slod", "h4_islandxcanal_props",
  "h4_islandxcanal_props_lod", "h4_islandxcanal_props_slod", "h4_islandxdock",
  "h4_islandxdock_lod", "h4_islandxdock_props", "h4_islandxdock_props_2",
  "h4_islandxdock_props_2_lod", "h4_islandxdock_props_2_slod", "h4_islandxdock_props_lod",
  "h4_islandxdock_props_slod", "h4_islandxdock_slod", "h4_islandxdock_water_hatch",
  "h4_islandxtower", "h4_islandxtower_lod", "h4_islandxtower_slod",
  "h4_islandxtower_veg", "h4_islandxtower_veg_lod", "h4_islandxtower_veg_slod",
  "h4_islandx_barrack_hatch", "h4_islandx_barrack_props", "h4_islandx_barrack_props_lod",
  "h4_islandx_barrack_props_slod", "h4_islandx_checkpoint", "h4_islandx_checkpoint_lod",
  "h4_islandx_checkpoint_props", "h4_islandx_checkpoint_props_lod", "h4_islandx_checkpoint_props_slod",
  "h4_islandx_maindock", "h4_islandx_maindock_lod", "h4_islandx_maindock_props",
  "h4_islandx_maindock_props_2", "h4_islandx_maindock_props_2_lod", "h4_islandx_maindock_props_2_slod",
  "h4_islandx_maindock_props_lod", "h4_islandx_maindock_props_slod", "h4_islandx_maindock_slod",
  "h4_islandx_mansion", "h4_islandx_mansion_b", "h4_islandx_mansion_b_lod",
  "h4_islandx_mansion_b_side_fence", "h4_islandx_mansion_b_slod", "h4_islandx_mansion_entrance_fence",
  "h4_islandx_mansion_guardfence", "h4_islandx_mansion_lights", "h4_islandx_mansion_lockup_01",
  "h4_islandx_mansion_lockup_01_lod", "h4_islandx_mansion_lockup_02", "h4_islandx_mansion_lockup_02_lod",
  "h4_islandx_mansion_lockup_03", "h4_islandx_mansion_lockup_03_lod", "h4_islandx_mansion_lod",
  "h4_islandx_mansion_office", "h4_islandx_mansion_office_lod", "h4_islandx_mansion_props",
  "h4_islandx_mansion_props_lod", "h4_islandx_mansion_props_slod", "h4_islandx_mansion_slod",
  "h4_islandx_mansion_vault", "h4_islandx_mansion_vault_lod", "h4_island_padlock_props",
  "h4_mansion_gate_closed", "h4_mansion_remains_cage", "h4_mph4_airstrip",
  "h4_mph4_airstrip_interior_0_airstrip_hanger", "h4_mph4_beach", "h4_mph4_dock",
  "h4_mph4_island_lod", "h4_mph4_island_ne_placement", "h4_mph4_island_nw_placement",
  "h4_mph4_island_se_placement", "h4_mph4_island_sw_placement", "h4_mph4_mansion",
  "h4_mph4_mansion_b", "h4_mph4_mansion_b_strm_0", "h4_mph4_mansion_strm_0",
  "h4_mph4_wtowers", "h4_ne_ipl_00", "h4_ne_ipl_00_lod",
  "h4_ne_ipl_00_slod", "h4_ne_ipl_01", "h4_ne_ipl_01_lod",
  "h4_ne_ipl_01_slod", "h4_ne_ipl_02", "h4_ne_ipl_02_lod",
  "h4_ne_ipl_02_slod", "h4_ne_ipl_03", "h4_ne_ipl_03_lod",
  "h4_ne_ipl_03_slod", "h4_ne_ipl_04", "h4_ne_ipl_04_lod",
  "h4_ne_ipl_04_slod", "h4_ne_ipl_05", "h4_ne_ipl_05_lod",
  "h4_ne_ipl_05_slod", "h4_ne_ipl_06", "h4_ne_ipl_06_lod",
  "h4_ne_ipl_06_slod", "h4_ne_ipl_07", "h4_ne_ipl_07_lod",
  "h4_ne_ipl_07_slod", "h4_ne_ipl_08", "h4_ne_ipl_08_lod",
  "h4_ne_ipl_08_slod", "h4_ne_ipl_09", "h4_ne_ipl_09_lod",
  "h4_ne_ipl_09_slod", "h4_nw_ipl_00", "h4_nw_ipl_00_lod",
  "h4_nw_ipl_00_slod", "h4_nw_ipl_01", "h4_nw_ipl_01_lod",
  "h4_nw_ipl_01_slod", "h4_nw_ipl_02", "h4_nw_ipl_02_lod",
  "h4_nw_ipl_02_slod", "h4_nw_ipl_03", "h4_nw_ipl_03_lod",
  "h4_nw_ipl_03_slod", "h4_nw_ipl_04", "h4_nw_ipl_04_lod",
  "h4_nw_ipl_04_slod", "h4_nw_ipl_05", "h4_nw_ipl_05_lod",
  "h4_nw_ipl_05_slod", "h4_nw_ipl_06", "h4_nw_ipl_06_lod",
  "h4_nw_ipl_06_slod", "h4_nw_ipl_07", "h4_nw_ipl_07_lod",
  "h4_nw_ipl_07_slod", "h4_nw_ipl_08", "h4_nw_ipl_08_lod",
  "h4_nw_ipl_08_slod", "h4_nw_ipl_09", "h4_nw_ipl_09_lod",
  "h4_nw_ipl_09_slod", "h4_se_ipl_00", "h4_se_ipl_00_lod",
  "h4_se_ipl_00_slod", "h4_se_ipl_01", "h4_se_ipl_01_lod",
  "h4_se_ipl_01_slod", "h4_se_ipl_02", "h4_se_ipl_02_lod",
  "h4_se_ipl_02_slod", "h4_se_ipl_03", "h4_se_ipl_03_lod",
  "h4_se_ipl_03_slod", "h4_se_ipl_04", "h4_se_ipl_04_lod",
  "h4_se_ipl_04_slod", "h4_se_ipl_05", "h4_se_ipl_05_lod",
  "h4_se_ipl_05_slod", "h4_se_ipl_06", "h4_se_ipl_06_lod",
  "h4_se_ipl_06_slod", "h4_se_ipl_07", "h4_se_ipl_07_lod",
  "h4_se_ipl_07_slod", "h4_se_ipl_08", "h4_se_ipl_08_lod",
  "h4_se_ipl_08_slod", "h4_se_ipl_09", "h4_se_ipl_09_lod",
  "h4_se_ipl_09_slod", "h4_sw_ipl_00", "h4_sw_ipl_00_lod",
  "h4_sw_ipl_00_slod", "h4_sw_ipl_01", "h4_sw_ipl_01_lod",
  "h4_sw_ipl_01_slod", "h4_sw_ipl_02", "h4_sw_ipl_02_lod",
  "h4_sw_ipl_02_slod", "h4_sw_ipl_03", "h4_sw_ipl_03_lod",
  "h4_sw_ipl_03_slod", "h4_sw_ipl_04", "h4_sw_ipl_04_lod",
  "h4_sw_ipl_04_slod", "h4_sw_ipl_05", "h4_sw_ipl_05_lod",
  "h4_sw_ipl_05_slod", "h4_sw_ipl_06", "h4_sw_ipl_06_lod",
  "h4_sw_ipl_06_slod", "h4_sw_ipl_07", "h4_sw_ipl_07_lod",
  "h4_sw_ipl_07_slod", "h4_sw_ipl_08", "h4_sw_ipl_08_lod",
  "h4_sw_ipl_08_slod", "h4_sw_ipl_09", "h4_sw_ipl_09_lod",
  "h4_sw_ipl_09_slod", "h4_underwater_gate_closed", "h4_islandx_placement_01",
  "h4_islandx_placement_02", "h4_islandx_placement_03", "h4_islandx_placement_04",
  "h4_islandx_placement_05", "h4_islandx_placement_06", "h4_islandx_placement_07",
  "h4_islandx_placement_08", "h4_islandx_placement_09", "h4_islandx_placement_10",
  "h4_mph4_island_placement",
}

-- false = TIDAK meminta daftar IPL di atas (uji crash), pulau hanya diaktifkan lewat SET_ISLAND_ENABLED
local PAKAI_IPL = false

local PUSAT_X, PUSAT_Y = 4840.571, -5174.425
local JARAK_MUAT = 2000.0
local RADAR = native.joaat("h4_fake_islandx") & 0xFFFFFFFF

local iplDimuat, sedangMuat = false, false

local function aktifkan(nyala)
  N.SET_ISLAND_ENABLED("HeistIsland", nyala)
  N.SET_ALLOW_STREAM_HEIST_ISLAND_NODES(nyala)
  N.SET_SCENARIO_GROUP_ENABLED("Heist_Island_Peds", nyala)
  N.SET_AMBIENT_ZONE_LIST_STATE_PERSISTENT("AZL_DLC_Hei4_Island_Zones", nyala, nyala)
  N.SET_AMBIENT_ZONE_LIST_STATE_PERSISTENT("AZL_DLC_Hei4_Island_Disabled_Zones", not nyala, nyala)
  if nyala then N.SET_DEEP_OCEAN_SCALER(0.0) else N.RESET_DEEP_OCEAN_SCALER() end
end

local function muatIpl()
  while sedangMuat do Wait(100) end      -- sedang dimuat thread lain: tunggu, jangan dobel
  if iplDimuat then return end
  sedangMuat = true
  log("cayo: memuat peta online, pakai IPL = " .. tostring(PAKAI_IPL))
  if PAKAI_MP then pcall(N.ON_ENTER_MP) end
  Wait(1500)
  log("cayo: tahap peta MP lewat, ON_ENTER_MP = " .. tostring(PAKAI_MP))
  for i, nama in ipairs(PAKAI_IPL and IPL or {}) do
    N.REQUEST_IPL(nama)
    if i % 3 == 0 then Wait(0) end       -- dicicil supaya PS4 tidak tersendat
    if i % 100 == 0 then log("cayo: IPL " .. i .. "/" .. #IPL) end
  end
  iplDimuat, sedangMuat = true, false
  log("cayo: tahap IPL selesai")
end

-- dipanggil jisung_admin.lua SEBELUM teleport ke pulau
CAYO = {}
function CAYO.tujuan(x, y) return (x - PUSAT_X) ^ 2 + (y - PUSAT_Y) ^ 2 < JARAK_MUAT ^ 2 end
function CAYO.siapkan()
  muatIpl()
  aktifkan(true)
  log("cayo: pulau diaktifkan")
  Wait(3000)
end

-- jalankan fungsi teleport; kalau tujuannya Cayo, muat pulaunya dulu di balik layar hitam
function CAYO.lalu(x, y, fn)
  if not CAYO.tujuan(x, y) then return fn() end
  CreateThread(function()
    log("cayo: teleport diminta, memuat pulau dulu")
    N.DO_SCREEN_FADE_OUT(500)
    Wait(600)
    local ok, e = pcall(CAYO.siapkan)
    if ok then log("cayo: teleport sekarang"); ok, e = pcall(fn) end
    if not ok then log("cayo: teleport gagal: " .. tostring(e)) end
    N.DO_SCREEN_FADE_IN(500)
  end)
end

CreateThread(function()
  local dekat, cekAt = false, 0
  while true do
    if GetGameTimer() >= cekAt then
      cekAt = GetGameTimer() + 2000
      local mau = false
      if ROLEPLAY and ROLEPLAY.aktif and ROLEPLAY.aktif() then
        local x, y = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
        mau = (x - PUSAT_X) ^ 2 + (y - PUSAT_Y) ^ 2 < JARAK_MUAT ^ 2
      end
      if mau ~= dekat then
        if mau then muatIpl() end
        aktifkan(mau)
        dekat = mau
      end
    end
    local aktifRP = ROLEPLAY and ROLEPLAY.aktif and ROLEPLAY.aktif()
    local petaBuka = aktifRP and N.IS_PAUSE_MENU_ACTIVE()
    if dekat or (petaBuka and petaBuka ~= 0) then    -- peta kecil (dekat pulau) dan peta besar (dari mana saja)
      N.SET_RADAR_AS_EXTERIOR_THIS_FRAME()
      N.SET_RADAR_AS_INTERIOR_THIS_FRAME(RADAR, 4700.0, -5145.0, 0, 0)
    end
    Wait(aktifRP and 0 or 500)
  end
end)
