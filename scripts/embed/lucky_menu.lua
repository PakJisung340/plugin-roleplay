-- lucky_menu.lua: port resource FiveM "lucky_menu" (roda radial wheelnav + NUI) untuk PS4, aktif selama mode Roleplay.
-- PS4 tidak punya NUI/HTML, jadi roda digambar dengan DRAW_RECT + teks game (ikon dari assets/menu/*.png lewat
-- tools/embed_menu.py -> ikon_menu.lua, dimuat sebelum file ini lewat embed.txt).
--
-- Tombol:
--   Buka / tutup : tekan R3 (klik stik kanan). Di kendaraan yang tampil roda kendaraan, di luar kendaraan roda utama.
--                  (R3 bawaan game = melihat ke belakang; selama mode Roleplay aksi itu dimatikan supaya tidak bentrok)
--   Di dalam     : stik kiri arahkan ke irisan / D-pad kiri-kanan pindah irisan, X pilih, O kembali (di roda pertama = tutup),
--                  Segitiga = hentikan animasi. Roda dengan dua cincin (Animasi): stik didorong penuh = cincin luar,
--                  setengah = cincin dalam, atau D-pad atas / bawah ganti cincin.
--   Daftar emote : D-pad atas / bawah (atau stik kiri) = pilih, D-pad kiri / kanan = loncat 10, L1 / R1 = loncat huruf, X = mainkan, O = kembali.
--
-- Isi (sama dengan config.lua / radialmenu.lua / commands.lua aslinya):
--   Utama      : Pakaian, Animasi, Dokumen, Tagihan, ID Card, Kendaraan  (Telepon dan Inventory sengaja tidak dipakai)
--   Dokumen    : Dokumen publik, Dokumen pekerjaan, Dokumen saya
--   Kendaraan  : Rumah (= roda utama), Pindah kursi, Mesin, Pintu, Bagasi, Kap mesin
--   Pintu      : 4 pintu.   Kendaraan (dekat mobil): kunci (hanya kendaraan PRIBADI hasil beli dealer), bagasi.
--   Bagasi     : membuka pintu bagasi + inventory (kiri = pemain, kanan = isi bagasi). Berlaku untuk SEMUA kendaraan, termasuk milik pemain
--                lain; isi bagasi dipegang relay.py dan dipakai bersama (INVENTORY.bukaBagasi di inventory.lua).   ID Card: cek / tunjukkan KTP, SIM, dan lisensi senjata (port jsfour-idcard)
--   Pakaian    : lepas / pasang topi, kacamata, earphone, baju, celana, sepatu, topeng; "Pakaian" = pasang semua lagi
--   Animasi    : EMOTE / DANCE / PROP = daftar lengkap dpemotes (emote_dp.lua, dibuat tools/embed_dpemotes.py; pilih dari daftar),
--                CEPAT = 18 emote pilihan (roda dua cincin), STOP = hentikan animasi. Semua emote ikut terlihat pemain lain (gerak.lua).
--
--   Dokumen    : port esx_documents. Dokumen publik / pekerjaan (Polisi, Medis) -> isi kolom lewat keyboard layar -> tanda tangan & simpan.
--                Dokumen saya: lihat, tunjukkan ke pemain di sekitar, beri salinan, hapus. Tersimpan di file PS4 per karakter (dokumen_<ID>).
--
-- Yang TIDAK ada di PS4 (resource aslinya memanggil skrip lain yang tidak ikut): Tagihan -> hanya pesan.
-- Menu "me" / "do" di config aslinya sudah dikomentari (tidak bisa dibuka), jadi tidak ikut dibuat.
--
-- Skrip lain: LUCKY_MENU.terbuka()

local N = Native

---------------------------------------------------------------- pengaturan
local TOMBOL_R3     = { 26, 79 }   -- INPUT_LOOK_BEHIND (jalan kaki) / INPUT_VEH_LOOK_BEHIND (di kendaraan) = klik stik kanan
local TOMBOL_PILIH  = 201          -- X
local TOMBOL_BATAL  = 202          -- O
local TOMBOL_STOP   = 204          -- Segitiga (hentikan animasi)
local TOMBOL_JUMP   = 22           -- Kotak: menghentikan animasi yang sedang diputar
local JARAK_MOBIL   = 6.0          -- meter ke mobil terdekat (kunci / bagasi)
local BAGASI_CEK_KUNCI = true    -- true = bagasi kendaraan yang terkunci (lihat menu Kunci) tidak bisa dibuka
local ASPECT        = 16 / 9
local GRACE_MS      = 250          -- abaikan tombol sesaat setelah menu terbuka
local SUARA_SET, SUARA_NAMA = "HUD_AMMO_SHOP_SOUNDSET", "NAV"

-- warna dari config.lua aslinya: default hitam 0.40, hover #0090ff 0.60
local WARNA_TILE  = { 0, 0, 0, 102 }
local WARNA_HOVER = { 0, 144, 255, 153 }

---------------------------------------------------------------- alat bantu
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function me() return N.PLAYER_PED_ID() end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function lapor(s) native.notify(s) end
local function samaModel(a, b)
  local ia, ib = math.tointeger(a), math.tointeger(b)
  return ia ~= nil and ib ~= nil and (ia & 0xFFFFFFFF) == (ib & 0xFFFFFFFF)
end
local function suara() N.PLAY_SOUND_FRONTEND(-1, SUARA_NAMA, SUARA_SET, true) end

local function tekanR3()
  for _, c in ipairs(TOMBOL_R3) do if tekan(c) then return true end end
  return false
end

local function muatAnim(dict)
  N.REQUEST_ANIM_DICT(dict)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_DICT_LOADED(dict)) and GetGameTimer() - t < 2000 do Wait(0) end
  return ya(N.HAS_ANIM_DICT_LOADED(dict))
end

local function disini()
  local ped = me()
  return ped, ya(N.IS_PED_IN_ANY_VEHICLE(ped, false))
end

local function kendaraanDekat()
  local ped, dalam = disini()
  if dalam then
    local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
    if ada(v) then return v end
    return nil
  end
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  local v = N.GET_CLOSEST_VEHICLE(x, y, z, JARAK_MOBIL, 0, 70)
  if ada(v) then return v end
  return nil
end

---------------------------------------------------------------- ikon (kotak warna dari ikon_menu.lua)
local ALFABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/"
local IDX64 = {}
for i = 1, #ALFABET do IDX64[ALFABET:sub(i, i)] = i - 1 end
local cacheIkon = {}

local function muatIkon(nama, tingkat)
  local d, tg = RECTB.data(IKON_MENU and IKON_MENU[nama], tingkat)
  if not d then return nil end
  local key = nama .. "|" .. tg
  local c = cacheIkon[key]
  if c ~= nil then return c or nil end
  local pal = {}
  for i = 1, #d[3], 6 do
    pal[#pal + 1] = { tonumber(d[3]:sub(i, i + 1), 16), tonumber(d[3]:sub(i + 2, i + 3), 16), tonumber(d[3]:sub(i + 4, i + 5), 16) }
  end
  c = { d[1], d[2] }
  local s = d[4]
  for i = 1, #s, 5 do
    local w = pal[IDX64[s:sub(i + 4, i + 4)] + 1]
    if w then
      c[#c + 1] = { IDX64[s:sub(i, i)], IDX64[s:sub(i + 1, i + 1)], IDX64[s:sub(i + 2, i + 2)], IDX64[s:sub(i + 3, i + 3)], w[1], w[2], w[3] }
    end
  end
  cacheIkon[key] = c
  return c
end

---------------------------------------------------------------- gambar
local function rectC(cx, cy, w, h, r, g, b, a) N.DRAW_RECT(cx, cy, w, h, r, g, b, a) end

local function teks(str, x, y, skala, r, g, b)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r or 255, g or r or 255, b or r or 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

-- teks tanpa outline untuk kartu terang
local function teksKartu(str, x, y, skala, r, g, b, kiri)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r, g, b, 255)
  N.SET_TEXT_CENTRE(not kiri)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

-- tingkat detail ikon (k/t/s/b) diisi gambarRoda() tiap frame sesuai sisa jatah DRAW_RECT (lihat rectbudget.lua)
local tierUmum, tierSorot = "t", "t"

local function gambarIkon(nama, cx, cy, tw, th, tingkat)
  if IKON_SPRITE and IKON_SPRITE.gambar("menu", nama, cx, cy, tw * 0.80, th * 0.80, ASPECT) then return end   -- texture dari DLC (ikon_sprite.lua)
  local ik = muatIkon(nama, tingkat)
  if not ik then return end
  local gw, gh = ik[1], ik[2]
  local sy = math.min(th * 0.80 / gh, tw * 0.80 * ASPECT / gw)   -- tinggi satu petak (satuan layar)
  local sx = sy / ASPECT
  local l0, t0 = cx - gw * sx / 2, cy - gh * sy / 2
  for i = 3, #ik do
    local r = ik[i]
    -- lebih besar sedikit (0.0004) supaya tidak ada celah garis antar kotak
    rectC(l0 + (r[1] + r[3] / 2) * sx, t0 + (r[2] + r[4] / 2) * sy, r[3] * sx + 0.0004, r[4] * sy + 0.0004, r[5], r[6], r[7], 255)
  end
end

local function gambarTile(cx, cy, tw, th, it, hover)
  local b = hover and 255 or 0
  rectC(cx, cy, tw + 0.003 / ASPECT * 2, th + 0.003 * 2, b, b, b, hover and 235 or 150)   -- bingkai
  local c = hover and WARNA_HOVER or WARNA_TILE
  rectC(cx, cy, tw, th, 22, 28, 36, 170)                                                    -- alas gelap (ikon terang terlihat jelas)
  rectC(cx, cy, tw, th, c[1], c[2], c[3], c[4])
  if it.ikon then gambarIkon(it.ikon, cx, cy, tw, th, hover and tierSorot or tierUmum)
  else teks(string.upper(it.nama), cx, cy - 0.013, 0.30, 255) end
end

---------------------------------------------------------------- aksi: pakaian
-- Perlengkapan yang dilepas disimpan di sini supaya bisa dipasang lagi (per model ped).
local MP_M, MP_F = native.joaat("mp_m_freemode_01"), native.joaat("mp_f_freemode_01")
local TELANJANG = {
  m = { [1] = 0, [3] = 15, [4] = 21, [6] = 34, [8] = 15, [11] = 15 },
  f = { [1] = 0, [3] = 15, [4] = 15, [6] = 35, [8] = 15, [11] = 15 },
}
-- nama -> daftar bagian. "k" = komponen (SET_PED_COMPONENT_VARIATION), "p" = prop (SET_PED_PROP_INDEX)
local BAGIAN = {
  topi     = { { "p", 0 } },
  kacamata = { { "p", 1 } },
  earphone = { { "p", 2 } },
  topeng   = { { "k", 1 } },
  baju     = { { "k", 11 }, { "k", 8 }, { "k", 3 } },
  celana   = { { "k", 4 } },
  sepatu   = { { "k", 6 } },
}
local NAMA_BAGIAN = { topi = "topi", kacamata = "kacamata", earphone = "earphone", topeng = "topeng",
                      baju = "baju", celana = "celana", sepatu = "sepatu" }
local disimpan, modelDisimpan = {}, nil

local function polosan(ped, id)
  local m = N.GET_ENTITY_MODEL(ped)
  local t = samaModel(m, MP_M) and TELANJANG.m or (samaModel(m, MP_F) and TELANJANG.f or nil)
  return t and t[id] or 0     -- ped bukan freemode: drawable 0 (tebakan terbaik)
end

local function lepasPasang(nama)
  local ped = me()
  local model = N.GET_ENTITY_MODEL(ped)
  if modelDisimpan ~= model then disimpan, modelDisimpan = {}, model end
  local simpan = disimpan[nama]
  if simpan then                                           -- pasang lagi
    for _, s in ipairs(simpan) do
      if s[1] == "p" then N.SET_PED_PROP_INDEX(ped, s[2], s[3], s[4], true)
      else N.SET_PED_COMPONENT_VARIATION(ped, s[2], s[3], s[4], s[5]) end
    end
    disimpan[nama] = nil
    lapor("Memasang " .. NAMA_BAGIAN[nama])
    return
  end
  local sv, ada_ = {}, false
  for _, b in ipairs(BAGIAN[nama]) do
    if b[1] == "p" then
      local d = N.GET_PED_PROP_INDEX(ped, b[2])
      if d and d >= 0 then
        sv[#sv + 1] = { "p", b[2], d, N.GET_PED_PROP_TEXTURE_INDEX(ped, b[2]) }
        N.CLEAR_PED_PROP(ped, b[2])
        ada_ = true
      end
    else
      local d = N.GET_PED_DRAWABLE_VARIATION(ped, b[2])
      local nude = polosan(ped, b[2])
      if d ~= nude then
        sv[#sv + 1] = { "k", b[2], d, N.GET_PED_TEXTURE_VARIATION(ped, b[2]), N.GET_PED_PALETTE_VARIATION(ped, b[2]) }
        N.SET_PED_COMPONENT_VARIATION(ped, b[2], nude, 0, 0)
        ada_ = true
      end
    end
  end
  if ada_ then
    disimpan[nama] = sv
    lapor("Melepas " .. NAMA_BAGIAN[nama])
  else
    lapor("Kamu tidak memakai " .. NAMA_BAGIAN[nama])
  end
end

local function pasangSemua()
  local ada_ = false
  for nama in pairs(disimpan) do ada_ = true end
  if not ada_ then lapor("Semua pakaian sudah terpasang") return end
  local daftar = {}
  for nama in pairs(disimpan) do daftar[#daftar + 1] = nama end
  for _, nama in ipairs(daftar) do lepasPasang(nama) end
end

---------------------------------------------------------------- aksi: animasi
-- { dict, anim, flag, lama ms (-1 = sampai dihentikan) }  atau { scenario = "..." }
-- flag: 0 sekali (seluruh badan), 1 ulang (seluruh badan), 48 sekali (badan atas), 49 ulang (badan atas, tetap bisa jalan)
local EMOTE = {
  no         = { "gestures@m@standing@casual", "gesture_no_way", 48, 2000 },
  cheer      = { "amb@world_human_cheering@male_a", "base", 1, -1 },
  slowclap   = { "anim@mp_player_intcelebrationmale@slow_clap", "slow_clap", 0, 3500 },
  foldarms2  = { "anim@amb@nightclub@peds@", "rcmme_amanda1_stand_loop_cop", 49, -1 },
  leanwall   = { scenario = "WORLD_HUMAN_LEANING" },
  gangsign   = { "mp_player_int_uppergang_sign_a", "mp_player_int_gang_sign_a", 49, -1 },
  gangsign2  = { "mp_player_int_uppergang_sign_b", "mp_player_int_gang_sign_b", 49, -1 },
  salute     = { "mp_player_int_uppersalute", "mp_player_int_salute", 49, -1 },
  finger     = { "mp_player_int_upperfinger", "mp_player_int_finger", 49, -1 },
  peace      = { "mp_player_int_upperpeace_sign", "mp_player_int_peace_sign", 49, -1 },
  facepalm   = { "anim@mp_player_intcelebrationmale@face_palm", "face_palm", 48, 2800 },
  damn       = { "gestures@m@standing@casual", "gesture_damn", 48, 2000 },
  fallover   = { "random@drunk_driver_1", "drunk_fall_over", 0, 4000 },
  fallover2  = { "missfam5_blackout", "pass_out", 0, 5000 },
  countdown  = { "random@street_race", "grid_girl_race_start", 0, 4500 },
  holster    = { "move_m@intimidation@cop@unarmed", "idle", 49, -1 },
  copbeacon  = { scenario = "WORLD_HUMAN_CAR_PARK_ATTENDANT" },
}

-- emote dpemotes (emote_dp.lua): kode "e<nomor>" = urutan di DPEMOTE, sama di semua pemain karena skripnya sama.
local DP_LIST = { emote = {}, dance = {}, prop = {} }     -- kategori -> { { nama, kode } } (sudah terurut dari generator)
if DPEMOTE then
  for i, it in ipairs(DPEMOTE) do
    local kode = "e" .. i
    local def
    if it.s then def = { scenario = it.s, objek = it.so, loop = true, nama = it.n }
    else def = { it.d, it.a, it.f, it.l, loop = (it.f & 1) == 1, props = it.p, nama = it.n } end
    EMOTE[kode] = def
    local l = DP_LIST[it.k]
    if l then l[#l + 1] = { nama = it.n, kode = kode } end
  end
end

-- boombox (boombox.lua). Ditambahkan di sini karena emote_dp.lua hasil generator.
EMOTE.kasurrs = { "amb@world_human_sunbathe@male@back@base", "base", 1, -1, loop = true, nama = "Berbaring di kasur" }   -- kasur.lua
EMOTE.boombox = { "move_weapon@jerrycan@generic", "idle", 51, -1, loop = true, nama = "Boombox",
                  props = { { "prop_boombox_01", 57005, 0.27, 0.0, 0.0, 0.0, 263.0, 58.0 } } }
table.insert(DP_LIST.prop, 1, { nama = "Boombox", kode = "boombox" })

local gagalDict = {}       -- dict animasi yang tidak ada di game ini: jangan diminta lagi (tiap permintaan menunggu sampai 2 detik)
local function animTersedia(dict)
  if gagalDict[dict] then return false end
  if muatAnim(dict) then return true end
  gagalDict[dict] = true
  return false
end

-- prop emote (payung, kopi, dll): objek lokal yang ditempel ke ped; pemain lain membuat prop-nya sendiri dari kode emote yang sama
local propPed = {}         -- ped -> { objek, ... }
local bufHapus = native.alloc(4)

local function hapusProp(ped)
  local d = propPed[ped]
  if not d then return end
  propPed[ped] = nil
  for _, o in ipairs(d) do
    if ada(o) then
      N.SET_ENTITY_AS_MISSION_ENTITY(o, true, true)
      native.poke(bufHapus, "i32", o)
      N.DELETE_OBJECT(bufHapus)
    end
  end
end

local function pasangProp(ped, daftar)
  hapusProp(ped)
  local hasil = {}
  propPed[ped] = hasil
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  for _, p in ipairs(daftar) do
    local model = native.joaat(p[1])
    if ya(N.IS_MODEL_IN_CDIMAGE(model)) then
      N.REQUEST_MODEL(model)
      local t = GetGameTimer()
      while not ya(N.HAS_MODEL_LOADED(model)) and GetGameTimer() - t < 3000 do Wait(0) end
      if ya(N.HAS_MODEL_LOADED(model)) then
        local o = N.CREATE_OBJECT(model, x, y, z + 0.2, false, false, true)
        N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
        if ada(o) then
          if propPed[ped] ~= hasil or not ada(ped) then      -- emote sudah dihentikan / diganti selagi model dimuat
            N.SET_ENTITY_AS_MISSION_ENTITY(o, true, true)
            native.poke(bufHapus, "i32", o)
            N.DELETE_OBJECT(bufHapus)
            return
          end
          N.ATTACH_ENTITY_TO_ENTITY(o, ped, N.GET_PED_BONE_INDEX(ped, p[2]), p[3], p[4], p[5], p[6], p[7], p[8], true, true, false, true, 1, true)
          hasil[#hasil + 1] = o
        end
      end
    end
  end
end

-- prop milik ped yang sudah hilang (pemain keluar / ped dibuat ulang) ikut dihapus
CreateThread(function()
  while true do
    for ped in pairs(propPed) do
      if not ada(ped) then hapusProp(ped) end
    end
    Wait(500)
  end
end)

-- memutar definisi emote di ped mana pun (pemain ini lewat mainkanEmote, pemain lain lewat gerak.lua)
local function mulaiDef(ped, def)
  hapusProp(ped)
  if def.scenario then
    N.CLEAR_PED_TASKS(ped)
    if def.objek then
      local x, y, z = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, 0.0, -0.5, -0.5)
      N.TASK_START_SCENARIO_AT_POSITION(ped, def.scenario, x, y, z, N.GET_ENTITY_HEADING(ped), 0, true, false)
    else
      N.TASK_START_SCENARIO_IN_PLACE(ped, def.scenario, 0, true)
    end
    return true
  end
  if not animTersedia(def[1]) then return false end
  N.TASK_PLAY_ANIM(ped, def[1], def[2], 8.0, -8.0, def[4], def[3], 0.0, false, false, false)
  if def.props then pasangProp(ped, def.props) end
  return true
end

-- animasi berulang yang terhapus tugas lain: putar lagi tanpa menyentuh prop
local function ulangiDef(ped, def)
  if def.scenario or not animTersedia(def[1]) then return false end
  N.TASK_PLAY_ANIM(ped, def[1], def[2], 8.0, -8.0, def[4], def[3], 0.0, false, false, false)
  return true
end

local emoteAktif = nil          -- { nama, def, penuh, loop, mulai = ms, lama = ms } selama animasi dari menu ini jalan

local function akhiriEmote()    -- emote selesai / dibatalkan sistem: lepas status + prop (tanpa CLEAR_PED_TASKS)
  emoteAktif = nil
  hapusProp(me())
end

local function hentikanEmote()
  if not emoteAktif then return end
  akhiriEmote()
  N.CLEAR_PED_TASKS(me())
end

local function mainkanEmote(nama)
  local e = EMOTE[nama]
  local ped, dalam = disini()
  if not e then return end
  if dalam then lapor("Animasi tidak bisa dipakai di dalam kendaraan") return end
  if sekarat() then return end
  hentikanEmote()
  if not mulaiDef(ped, e) then lapor("Animasi " .. (e.nama or nama) .. " tidak tersedia") return end
  if e.scenario then
    emoteAktif = { nama = nama, def = e, penuh = true, loop = true, mulai = GetGameTimer(), lama = -1 }
    return
  end
  emoteAktif = { nama = nama, def = e, penuh = (e[3] & 16) == 0, loop = (e.loop ~= nil) and e.loop or (e[4] < 0),
                 mulai = GetGameTimer(), lama = e[4] }
end

-- animasi berhenti: stik digerakkan (animasi seluruh badan) / Kotak (semua) / kendaraan / mati
CreateThread(function()
  while true do
    if emoteAktif then
      local e = emoteAktif
      local ped, dalam = disini()
      if not aktif() or dalam or sekarat() then akhiriEmote()
      elseif e.lama > 0 and GetGameTimer() - e.mulai > e.lama + 300 then akhiriEmote()
      elseif not e.loop and e.lama < 0 and GetGameTimer() - e.mulai > 1500
             and not ya(N.IS_ENTITY_PLAYING_ANIM(ped, e.def[1], e.def[2], 3)) then akhiriEmote()     -- sekali putar dan sudah selesai
      elseif GetGameTimer() - e.mulai > 600 then
        local sx, sy = N.GET_CONTROL_NORMAL(0, 30) or 0.0, N.GET_CONTROL_NORMAL(0, 31) or 0.0
        local gerak = e.penuh and (math.abs(sx) > 0.35 or math.abs(sy) > 0.35)
        if gerak or ya(N.IS_CONTROL_JUST_PRESSED(0, TOMBOL_JUMP)) then
          N.DISABLE_CONTROL_ACTION(0, TOMBOL_JUMP, true)
          hentikanEmote()
        end
      end
    end
    Wait(0)
  end
end)

---------------------------------------------------------------- animasi lepas / pasang aksesoris
-- Didaftarkan sebagai emote biasa: kodenya ikut paket "G" (gerak.lua), jadi pemain lain melihat animasi yang sama.
-- { dict, anim, flag, lama ms }. Flag 48 = hanya badan atas (bisa sambil jalan).
local ANIM_GANTI = {
  topi     = { "mp_masks@standard_car@ds@", "put_on_mask", 48, 800 },
  kacamata = { "clothingspecs", "take_off", 48, 1400 },
  earphone = { "mp_cp_stolen_tut", "b_think", 48, 900 },
  topeng   = { "mp_masks@standard_car@ds@", "put_on_mask", 48, 900 },
  baju     = { "clothingtie", "try_tie_negative_a", 48, 1800 },
  celana   = { "re@construction", "out_of_breath", 48, 1300 },
  sepatu   = { "random@domestic", "pickup_low", 0, 1200 },
}
for nama, def in pairs(ANIM_GANTI) do EMOTE["lp" .. nama] = def end

local sedangGanti = false

-- ada yang bisa dilepas / dipasang? (kalau tidak, tidak perlu animasi)
local function adaBarang(nama)
  local ped = me()
  if modelDisimpan == N.GET_ENTITY_MODEL(ped) and disimpan[nama] then return true end
  for _, b in ipairs(BAGIAN[nama]) do
    if b[1] == "p" then
      if (N.GET_PED_PROP_INDEX(ped, b[2]) or -1) >= 0 then return true end
    elseif N.GET_PED_DRAWABLE_VARIATION(ped, b[2]) ~= polosan(ped, b[2]) then return true end
  end
  return false
end

-- putar animasi, ganti barangnya di tengah gerakan. Di kendaraan / sekarat: langsung ganti tanpa animasi.
local function denganAnim(nama, aksi)
  if sedangGanti then return end
  local _, dalam = disini()
  if dalam or sekarat() then aksi() return end
  sedangGanti = true
  CreateThread(function()
    local ok, err = pcall(function()
      mainkanEmote("lp" .. nama)
      Wait(math.floor(ANIM_GANTI[nama][4] * 0.6))
      if aktif() then aksi() end
    end)
    if not ok then log("lucky_menu: ganti aksesoris: " .. tostring(err)) end
    sedangGanti = false
  end)
end

---------------------------------------------------------------- aksi: kendaraan
local function pintu(idx, nama)
  local v = kendaraanDekat()
  if not v then lapor("Tidak ada kendaraan di dekatmu") return end
  if (N.GET_VEHICLE_DOOR_ANGLE_RATIO(v, idx) or 0.0) > 0.1 then N.SET_VEHICLE_DOOR_SHUT(v, idx, false)
  else N.SET_VEHICLE_DOOR_OPEN(v, idx, false, false) end
end

local function mesin()
  local ped, dalam = disini()
  if not dalam then lapor("Kamu tidak di dalam kendaraan") return end
  local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
  if N.GET_PED_IN_VEHICLE_SEAT(v, -1, false) ~= ped then lapor("Hanya pengemudi yang bisa menyalakan mesin") return end
  local hidup = ya(N.GET_IS_VEHICLE_ENGINE_RUNNING(v))
  N.SET_VEHICLE_ENGINE_ON(v, not hidup, false, true)
  lapor(hidup and "Mesin dimatikan" or "Mesin dinyalakan")
end

local function geserKursi()
  local ped, dalam = disini()
  if not dalam then lapor("Kamu tidak di dalam kendaraan") return end
  N.TASK_SHUFFLE_TO_NEXT_VEHICLE_SEAT(ped, N.GET_VEHICLE_PED_IS_IN(ped, false), 0)
end

-- kendaraan pribadi = hasil beli di dealer, tercatat di VEHICLESHOP.milik() (disimpan di database PC lewat roleplay.lua).
-- Sama dengan cek kendaraanPribadi() di garasi.lua: entitas yang dikeluarkan dealer / garasi, atau plat + model cocok daftar milik.
-- Seluruhnya data lokal di PS4, relay.py tidak perlu diubah.
local function kendaraanPribadi(v)
  if not (VEHICLESHOP and VEHICLESHOP.milik and VEHICLESHOP.diLuar and VEHICLESHOP.platKeAngka and VEHICLESHOP.platKendaraan) then
    return false
  end
  for _, e in pairs(VEHICLESHOP.diLuar()) do
    if e == v then return true end
  end
  local angka = VEHICLESHOP.platKeAngka(VEHICLESHOP.platKendaraan(v))
  if not angka then return false end
  local model = N.GET_ENTITY_MODEL(v)
  for _, k in ipairs(VEHICLESHOP.milik()) do
    if k.plat == angka and samaModel(k.model, model) then return true end
  end
  return false
end

-- animasi kunci: tangan menekan remote kunci (hanya kalau pemain di luar kendaraan) + lampu kendaraan berkedip
-- kali = jumlah kedip (1 = buka, 2 = kunci)
local function animasiKunci(ped, v, kali)
  local dalam = ya(N.IS_PED_IN_ANY_VEHICLE(ped, false))
  if not dalam and muatAnim("anim@mp_player_intmenu@key_fob@") then
    N.TASK_PLAY_ANIM(ped, "anim@mp_player_intmenu@key_fob@", "fob_click", 8.0, -8.0, 1000, 48, 0.0, false, false, false)
  end
  CreateThread(function()
    for _ = 1, kali do
      N.SET_VEHICLE_LIGHTS(v, 2); Wait(180)
      N.SET_VEHICLE_LIGHTS(v, 0); Wait(180)
    end
  end)
end

-- bunyi remote + klakson pendek dari arah mobilnya (kali: 1 = buka, 2 = kunci), sama di layar pemain lain
KUNCI_SUARA = {}
function KUNCI_SUARA.bunyi(v, kali)
  CreateThread(function()
    N.PLAY_SOUND_FROM_ENTITY(-1, "Remote_Control_Fob", "PI_Menu_Sounds", v, false, 0)
    for _ = 1, kali do
      if not ada(v) then return end
      N.START_VEHICLE_HORN(v, 80, native.joaat("HELDDOWN"), false)
      Wait(220)
    end
  end)
end
function KUNCI_SUARA.teman(plat, kali)
  if not (plat and (kali == 1 or kali == 2) and DUNIA and DUNIA.semua) then return end
  for _, m in ipairs(DUNIA.semua()) do
    if m[2] == plat and ada(m[1]) then
      N.SET_VEHICLE_DOORS_LOCKED(m[1], kali)      -- kali: 1 = buka, 2 = kunci (sama dengan status kunci game)
      KUNCI_SUARA.bunyi(m[1], kali); return
    end
  end
end
function KUNCI_SUARA.siar(v, kali)
  KUNCI_SUARA.bunyi(v, kali)
  for _, m in ipairs((DUNIA and DUNIA.semua and DUNIA.semua()) or {}) do
    if m[1] == v then
      if ROLEPLAY.kirimJob then ROLEPLAY.kirimJob("kunci_mobil " .. m[2] .. " " .. kali, "*") end
      return
    end
  end
end

local function kunci()
  local v = kendaraanDekat()
  if not v then lapor("Tidak ada kendaraan di dekatmu") return end
  if not (kendaraanPribadi(v) or (DUNIA and DUNIA.dinasMilikku and DUNIA.dinasMilikku(v))) then lapor("Ini bukan kendaraanmu") return end
  local ped = me()
  local st = N.GET_VEHICLE_DOOR_LOCK_STATUS(v)
  if st == 2 or st == 4 then
    N.SET_VEHICLE_DOORS_LOCKED(v, 1); animasiKunci(ped, v, 1); KUNCI_SUARA.siar(v, 1); lapor("Kendaraan dibuka")
  else
    N.SET_VEHICLE_DOORS_LOCKED(v, 2); animasiKunci(ped, v, 2); KUNCI_SUARA.siar(v, 2); lapor("Kendaraan dikunci")
  end
  if DUNIA and DUNIA.kunciUbah then DUNIA.kunciUbah(v) end      -- sebarkan status kunci ke pemain lain (mobil_dunia.lua)
end

-- Bagasi: buka pintu bagasi lalu inventory (pemain + kendaraan). Pintu menutup sendiri saat inventory ditutup
-- (kecuali sebelumnya memang sudah terbuka). Berlaku untuk semua kendaraan: kunci bagasi di relay = "<model>-<PLAT>".
local function kunciBagasi(v)
  if not (VEHICLESHOP and VEHICLESHOP.platKendaraan) then return nil end
  local teksPlat = VEHICLESHOP.platKendaraan(v)
  local plat = (tostring(teksPlat):upper():gsub("[^A-Z0-9]", "")):sub(1, 8)
  if plat == "" then return nil end
  local model = math.tointeger(N.GET_ENTITY_MODEL(v))
  if not model then return nil end
  return string.format("%d-%s", model & 0xFFFFFFFF, plat), tostring(teksPlat)
end

local function bagasi()
  local v = kendaraanDekat()
  if not v then lapor("Tidak ada kendaraan di dekatmu") return end
  if not (INVENTORY and INVENTORY.bukaBagasi) then lapor("Bagasi belum siap") return end
  local key, teksPlat = kunciBagasi(v)
  if not key then lapor("Plat kendaraan tidak terbaca") return end
  if BAGASI_CEK_KUNCI then
    local st = N.GET_VEHICLE_DOOR_LOCK_STATUS(v)
    if st == 2 or st == 4 then lapor("Kendaraan terkunci") return end
  end
  local sudahTerbuka = (N.GET_VEHICLE_DOOR_ANGLE_RATIO(v, 5) or 0.0) > 0.1
  if not INVENTORY.bukaBagasi(key, teksPlat) then lapor("Inventory tidak bisa dibuka sekarang") return end
  N.SET_VEHICLE_DOOR_OPEN(v, 5, false, false)
  CreateThread(function()
    while INVENTORY.terbuka() and aktif() do Wait(100) end
    if not sudahTerbuka and ada(v) then N.SET_VEHICLE_DOOR_SHUT(v, 5, false) end
  end)
end

---------------------------------------------------------------- aksi: kartu identitas
-- Setara jsfour-idcard (users: firstname/lastname, dateofbirth, sex, height; user_licenses: drive / drive_bike / drive_truck / weapon).
-- PS4 tidak punya database ESX, jadi: nama + ID dari ROLEPLAY, jenis kelamin dari model ped, sedangkan tanggal lahir dan
-- tinggi badan dibuat DETERMINISTIK dari nama + ID (selalu sama untuk karakter yang sama, tanpa perlu disimpan).
local function hashTeks(str)
  local h = 5381
  for i = 1, #str do h = (h * 33 + str:byte(i)) & 0x7FFFFFFF end
  return h
end

local function dataSaya()
  local nama = (ROLEPLAY.nama and ROLEPLAY.nama()) or "Warga"
  local id = (ROLEPLAY.id and ROLEPLAY.id()) or 0
  local job = (JOB and JOB.job and JOB.job()) or 0
  local namaJob = (job > 0 and JOB.namaJob and JOB.namaJob(job)) or "Pengangguran"
  return tostring(nama), tostring(id), tostring(namaJob)
end

-- { lahir = "DD/MM/YYYY", kelamin = "Laki-laki" | "Perempuan", tinggi = "175 cm" }
local function identitas(nama, id)
  local perempuan = samaModel(N.GET_ENTITY_MODEL(me()), MP_F)
  local h = hashTeks(nama .. "|" .. id)
  local tahun, bulan, hari = 1970 + h % 33, 1 + (h // 33) % 12, 1 + (h // 400) % 28
  local tinggi = (perempuan and 152 or 164) + (h // 11200) % 26
  local l = ROLEPLAY.lahir                       -- data formulir identitas.lua (karakter lama: tetap angka buatan di atas)
  if l then hari, bulan, tahun = l % 100, l // 100 % 100, l // 10000 end
  tinggi = ROLEPLAY.tinggi or tinggi
  return {
    lahir = string.format("%02d/%02d/%04d", hari, bulan, tahun),
    kelamin = perempuan and "Perempuan" or "Laki-laki",
    tinggi = tostring(tinggi) .. " cm",
  }
end

-- kategori SIM (jsfour: drive = car, drive_bike = bike). Diambil dari sim.lua: pemain baru belum punya SIM sama sekali,
-- harus lulus tes di Sekolah Mengemudi dulu (SIM mobil dan / atau SIM motor).
local function kategoriDaftar()
  if SIM and SIM.daftar then return SIM.daftar() end
  return {}
end

local function punyaSIM() return #kategoriDaftar() > 0 end
local function tanpaSIM() lapor("Kamu belum punya SIM\nBuat dulu di Sekolah Mengemudi (blip mobil di peta)") end

local function kategoriSim() return table.concat(kategoriDaftar(), ", ") end

local kartuAktif = false

-- Gambar latar kartu (ikon_kartu.lua, dari assets/kartu/*.png jsfour-idcard) -> kotak warna. Format: x,y,lebar,tinggi 2 karakter, warna 1 karakter.
local cacheKartu = {}
local function muatKartu(nama)
  local c = cacheKartu[nama]
  if c ~= nil then return c or nil end
  local d = IKON_KARTU and IKON_KARTU[nama]
  if not d then cacheKartu[nama] = false; return nil end
  local pal = {}
  for i = 1, #d[3], 6 do
    pal[#pal + 1] = { tonumber(d[3]:sub(i, i + 1), 16), tonumber(d[3]:sub(i + 2, i + 3), 16), tonumber(d[3]:sub(i + 4, i + 5), 16) }
  end
  c = { d[1], d[2] }
  local s = d[4]
  local function dua(i) return IDX64[s:sub(i, i)] * 64 + IDX64[s:sub(i + 1, i + 1)] end
  for i = 1, #s, 9 do
    local w = pal[IDX64[s:sub(i + 8, i + 8)] + 1]
    if w then c[#c + 1] = { dua(i), dua(i + 2), dua(i + 4), dua(i + 6), w[1], w[2], w[3] } end
  end
  cacheKartu[nama] = c
  return c
end

-- Ukuran kartu sama dengan jsfour: 457 x 272 piksel. Semua posisi di bawah dalam piksel kartu asli (CSS style.css jsfour-idcard).
local KARTU_W = 0.30
local KARTU_H = KARTU_W * 272 / 457 * ASPECT

-- Mode HD: gambar kartu asli (457x272) dipasang sebagai texture dictionary "kartu_id" (idcard / license / firearm),
-- digambar dengan DRAW_SPRITE (tidak memakan jatah ~400 DRAW_RECT per frame). Cara membuatnya: tools/buat_tekstur_kartu.py.
-- Kalau dictionary belum terpasang di game, otomatis jatuh kembali ke kotak warna (ikon_kartu.lua).
local DICT_KARTU = "kartu_id"
local spriteKartu = nil          -- nil = belum dicoba, true = siap, false = tidak ada
local versiDlcDicoba = -1          -- UNDUH_DLC.versi saat terakhir dicoba: dicoba lagi kalau ada paket DLC baru terpasang
local function siapkanSprite()
  local vd = UNDUH_DLC and UNDUH_DLC.versi or 0
  if spriteKartu then
    if ya(N.HAS_STREAMED_TEXTURE_DICT_LOADED(DICT_KARTU)) then return true end   -- dictionary bisa terbuang dari memori: muat ulang
  elseif spriteKartu ~= nil and vd == versiDlcDicoba then
    return false
  end
  versiDlcDicoba = vd
  spriteKartu = false
  N.REQUEST_STREAMED_TEXTURE_DICT(DICT_KARTU, false)
  local t = GetGameTimer()
  while GetGameTimer() - t < 1500 do
    if N.HAS_STREAMED_TEXTURE_DICT_LOADED(DICT_KARTU) then spriteKartu = true break end
    Wait(0)
  end
  return spriteKartu
end

-- Penjaga: setelah dictionary kartu pernah termuat, minta lagi tiap 1 detik supaya tidak dibuang game dari memori streaming
CreateThread(function()
  while true do
    Wait(1000)
    if spriteKartu then N.REQUEST_STREAMED_TEXTURE_DICT(DICT_KARTU, false) end
  end
end)

-- Kartu polos kalau DLC "kartu" belum terpasang. Versi lama menggambar kartu dari ribuan kotak warna (ikon_kartu.lua) tiap frame;
-- itu jauh melewati batas DRAW_RECT per frame dan membuat game mati / menu macet, terutama saat DLC kartu masih diunduh.
-- Sekarang hanya 1-2 kotak; teks kartu tetap digambar oleh lihatKartu.
local WARNA_POLOS = { idcard = { 196, 218, 240 }, license = { 236, 226, 206 }, firearm = { 45, 50, 60 } }
local function gambarKartu(nama, kiri, atas)
  if spriteKartu and not ya(N.HAS_STREAMED_TEXTURE_DICT_LOADED(DICT_KARTU)) then spriteKartu = false end   -- hilang saat kartu terbuka: kartu polos
  if spriteKartu then
    N.DRAW_SPRITE(DICT_KARTU, nama, kiri + KARTU_W / 2, atas + KARTU_H / 2, KARTU_W, KARTU_H, 0.0, 255, 255, 255, 255)
    return
  end
  local w = WARNA_POLOS[nama] or { 200, 200, 200 }
  rectC(kiri + KARTU_W / 2, atas + KARTU_H / 2, KARTU_W, KARTU_H, w[1], w[2], w[3], 255)
  if nama == "license" then                                  -- pita judul gelap untuk teks putih "SURAT IZIN MENGEMUDI"
    local tinggi = KARTU_H * 42 / 272
    rectC(kiri + KARTU_W / 2, atas + tinggi / 2, KARTU_W, tinggi, 40, 60, 110, 255)
  end
end

-- teks di posisi piksel kartu: px, py = pojok kiri-atas teks (atau titik tengah bila tengah = true), ukuran dalam piksel CSS
local function teksPx(str, kiri, atas, px, py, ukuran, warna, font, tengah)
  local tinggi = ukuran * KARTU_H / 272
  N.SET_TEXT_FONT(font or 4)
  local skala = tinggi / (font == 1 and 0.060 or 0.0455)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(warna[1], warna[2], warna[3], 255)
  N.SET_TEXT_CENTRE(tengah and true or false)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(kiri + px * KARTU_W / 457, atas + py * KARTU_H / 272 - tinggi * 0.12)
end

-- jenis: "ktp" | "sim" | "senjata". Tampil sampai O / X ditekan atau 7 detik.
-- Tata letak mengikuti jsfour-idcard: nama (144,54) 18px; tgl lahir / kelamin / tinggi (144 / 234 / 294, 109); daftar lisensi (374,109);
-- tanda tangan (152,177) font tulisan tangan. Teks tetap pada gambar asli digambar ulang karena kotak warna tidak cukup tajam untuk huruf kecil.
local function lihatKartuInner(jenis, data)
  local nama, d, daftarLisensi
  if data then                                   -- kartu milik pemain lain yang ditunjukkan kepadaku
    nama, d, daftarLisensi = data.nama, data, data.lisensi
  else
    local id
    nama, id = dataSaya()
    d = identitas(nama, id)
    daftarLisensi = kategoriDaftar()
  end
  siapkanSprite()
  local mulai = GetGameTimer()
  local kiri, atas = 0.5 - KARTU_W / 2, 0.5 - KARTU_H / 2
  local gambar = jenis == "ktp" and "idcard" or (jenis == "sim" and "license" or "firearm")
  local NAMA = nama:upper()
  local HIT, ABU, SAMAR, EMAS, EMASGELAP = { 20, 20, 20 }, { 158, 158, 158 }, { 40, 40, 40 }, { 220, 205, 130 }, { 214, 170, 90 }
  local PUTIH = { 255, 255, 255 }
  local lisensi = {}
  if jenis == "sim" then
    for _, k in ipairs(daftarLisensi) do lisensi[#lisensi + 1] = k:upper() end
  end
  while GetGameTimer() - mulai < 7000 and aktif() and not sekarat() do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    rectC(0.5, 0.5, KARTU_W + 0.006 / ASPECT, KARTU_H + 0.012, 20, 20, 20, 160)   -- bayangan tipis
    gambarKartu(gambar, kiri, atas)
    local function T(str, px, py, uk, w, f, c) teksPx(str, kiri, atas, px, py, uk, w, f, c) end
    if spriteKartu then
      -- teks tetap sudah ada pada gambar HD; hanya data pemilik yang digambar
    elseif jenis == "ktp" then
      T("KARTU TANDA PENDUDUK", 225, 4, 17, HIT, 4, true)
      T("INDONESIA", 225, 20, 17, HIT, 4, true)
      T("TANGGAL LAHIR", 144, 97, 10, HIT); T("KELAMIN", 232, 97, 10, HIT); T("TINGGI", 291, 97, 10, HIT)
      T("TANDA TANGAN", 144, 141, 10, HIT)
      T("BERLAKU SEUMUR HIDUP", 88, 199, 9, HIT)
      T("KARTU TANDA PENDUDUK INI RESMI DIKELUARKAN PEMERINTAH", 88, 212, 8.5, HIT)
      T("MENJADI BUKTI BAHWA YANG BERSANGKUTAN MEMILIKI HAK DAN KEWAJIBAN", 88, 224, 8.5, HIT)
      T("SEBAGAI WARGA", 88, 236, 8.5, HIT)
    elseif jenis == "sim" then
      T("SURAT IZIN MENGEMUDI", 50, 13, 18, PUTIH)
      T("KEPOLISIAN RIAU", 280, 17, 14, { 255, 215, 0 })
      T("TANGGAL LAHIR", 144, 97, 10, HIT); T("KELAMIN", 232, 97, 10, HIT); T("TINGGI", 291, 97, 10, HIT); T("LICENSES", 371, 97, 10, HIT)
      T("TANDA TANGAN", 144, 141, 10, HIT)
      T("BERLAKU SEUMUR HIDUP", 110, 201, 9, HIT)
      T("SURAT IZIN MENGEMUDI DITERBITKAN OLEH KEPOLISIAN", 110, 213, 8.5, HIT)
      T("DAPAT DICABUT APABILA YANG BERSANGKUTAN TIDAK MENAATI LALU LINTAS", 110, 224, 8.5, HIT)
      T("DI KOTA", 110, 235, 8.5, HIT)
    else
      T("GOVERNMENT OF INDONESIA", 17, 11, 8, EMASGELAP)
      T("INDONESIA", 17, 22, 15, PUTIH)
      T("FIREARMS LICENSE", 100, 22, 15, EMAS)
      T("DATE OF BIRTH", 144, 97, 10, PUTIH)
      T("SIGNATURE", 144, 141, 10, PUTIH)
      T("EXPIRES FEB 2030", 144, 204, 10, PUTIH)
      T("THIS IDENTIFICATION CARD HAS BEEN ISSUED BY THE LOS SANTOS GOVERNMENT.", 147, 231, 6, { 150, 140, 130 })
      T("IF YOU'RE NOT THE OWNER OF THIS CARD PLEASE CUT IT IN HALF OR RETURN IT AT THE", 147, 239, 6, { 150, 140, 130 })
      T("NEAREST POLICE STATION. THIS IS JUST A RANDOM TEXT THAT NO ONE WILL READ.", 147, 247, 6, { 150, 140, 130 })
    end
    -- data pemilik (posisi sama dengan jsfour)
    T(NAMA, 144, 54, 18, jenis == "senjata" and { 217, 217, 217 } or SAMAR)
    T(d.lahir, 144, 109, 12, jenis == "senjata" and { 217, 217, 217 } or ABU)
    if jenis ~= "senjata" then
      T(d.kelamin:upper(), 234, 109, 12, ABU)
      T(d.tinggi:upper(), 294, 109, 12, ABU)
      for i, l in ipairs(lisensi) do T(l, 374, 109 + (i - 1) * 18, 12, ABU) end
    end
    T(nama, 152, 174, 22, jenis == "senjata" and { 217, 217, 217 } or { 177, 177, 119 }, 1)
    teks("O: tutup", 0.5, 0.5 + KARTU_H / 2 + 0.012, 0.30, 255)
    Wait(0)
    if GetGameTimer() - mulai > 300 and (tekan(TOMBOL_BATAL) or tekan(TOMBOL_PILIH)) then break end
  end
end

-- Pembungkus: apa pun yang terjadi di dalam (galat Lua, texture hilang), kartuAktif SELALU dikembalikan ke false.
-- Dulu galat di tengah loop meninggalkan kartuAktif = true selamanya, sehingga bisaBuka() terus false dan Lucky Menu tidak bisa dibuka lagi.
local function lihatKartu(jenis, data)
  if kartuAktif then return end
  kartuAktif = true
  local ok, err = pcall(lihatKartuInner, jenis, data)
  kartuAktif = false
  if not ok then
    log("lucky_menu: galat saat menampilkan kartu " .. tostring(jenis) .. ": " .. tostring(err))
    lapor("Kartu gagal ditampilkan")
  end
end

local terakhirTunjuk = -100000
local JARAK_TUNJUK = 5.0          -- meter: pemain lain harus sedekat ini untuk diperlihatkan kartu

-- pemain lain di sekitar (terdekat dulu): { id = ID relay, no = nomor ID di kota, nama =, jarak = }
local function pemainDekat()
  local hasil = {}
  if not (ROLEPLAY and ROLEPLAY.semua) then return hasil end
  local papan = {}
  for _, p in ipairs(ROLEPLAY.papan and ROLEPLAY.papan() or {}) do papan[tostring(p.id)] = p end
  for id, P in pairs(ROLEPLAY.semua()) do
    if P.remote and P.jarak and P.jarak <= JARAK_TUNJUK and not P.pergi then
      local info = papan[tostring(id)]
      hasil[#hasil + 1] = { id = tostring(id), no = info and info.no and tostring(info.no) or "?", nama = info and info.nama and tostring(info.nama) or "Warga", jarak = P.jarak }
    end
  end
  table.sort(hasil, function(a, b) return a.jarak < b.jarak end)
  return hasil
end

-- daftar pilihan kalau ada lebih dari satu pemain di sekitar. Atas/bawah pilih, X kirim, O batal. Hasil: item daftar atau nil.
local function pilihTarget(daftar, judul)
  local sel, mulai = 1, GetGameTimer()
  while GetGameTimer() - mulai < 20000 and aktif() and not sekarat() do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    local H = 0.075 + #daftar * 0.040
    local W = 0.26
    rectC(0.5, 0.5, W + 0.006 / ASPECT, H + 0.012, 20, 20, 20, 230)
    rectC(0.5, 0.5, W, H, 30, 36, 46, 245)
    teks(judul, 0.5, 0.5 - H / 2 + 0.010, 0.40, 255)
    for i, it in ipairs(daftar) do
      local y = 0.5 - H / 2 + 0.055 + (i - 1) * 0.040
      if i == sel then rectC(0.5, y + 0.016, W - 0.012 / ASPECT, 0.036, WARNA_HOVER[1], WARNA_HOVER[2], WARNA_HOVER[3], 200) end
      teksKartu("ID " .. it.no, 0.5 - W / 2 + 0.014 / ASPECT, y, 0.36, 255, 255, 255, true)
      teksKartu(it.nama:sub(1, 16), 0.5 - W / 2 + 0.075, y, 0.36, 255, 255, 255, true)
      teksKartu(string.format("%.0f m", it.jarak), 0.5 + W / 2 - 0.045, y, 0.34, 200, 200, 200, true)
    end
    teks("ATAS/BAWAH: pilih   X: tunjukkan   O: batal", 0.5, 0.5 + H / 2 + 0.012, 0.28, 255)
    Wait(0)
    if tekan(172) or tekan(188) then sel = sel > 1 and sel - 1 or #daftar; suara() end
    if tekan(173) or tekan(187) then sel = sel < #daftar and sel + 1 or 1; suara() end
    if GetGameTimer() - mulai > 300 then
      if tekan(TOMBOL_BATAL) then return nil end
      if tekan(TOMBOL_PILIH) then return daftar[sel] end
    end
  end
  return nil
end

local function bersih(str, maks) return ((tostring(str):gsub("[^%w ]", "")):sub(1, maks)) end

-- pesan ke pemain tujuan (paket "J", huruf/angka/spasi, maks 80 karakter):
-- "kartu <k|s|g> <DDMMYYYY> <L|P> <tinggi cm> <bit kategori: 1 mobil, 2 motor> <nama>"
local function kirimKartu(jenis, target)
  local nama, id = dataSaya()
  local d = identitas(nama, id)
  local kode = jenis == "ktp" and "k" or (jenis == "sim" and "s" or "g")
  local kat = 0                                              -- bit: 1 mobil, 2 motor
  for _, k in ipairs(kategoriDaftar()) do kat = kat | (k == "Motor" and 2 or 1) end
  ROLEPLAY.kirimJob(string.format("kartu %s %s %s %s %d %s", kode, d.lahir:gsub("/", ""), d.kelamin == "Perempuan" and "P" or "L",
    d.tinggi:match("%d+") or "170", kat, bersih(nama, 30)), target)
end

-- Tunjukkan kartu ke pemain lain di sekitar. Tidak ada pemain -> gagal. Satu pemain -> langsung dia. Banyak -> pilih per nomor ID.
local function tunjukkan(jenis)
  if kartuAktif then return end
  if GetGameTimer() - terakhirTunjuk < 2500 then lapor("Tunggu sebentar") return end
  local judulJenis = jenis == "ktp" and "KTP" or (jenis == "sim" and "SIM" or "LISENSI SENJATA")
  if ROLEPLAY and ROLEPLAY.mintaPapan and ROLEPLAY.versiPapan then      -- segarkan nama + nomor ID pemain (papan skor diisi relay hanya kalau diminta)
    local v = ROLEPLAY.versiPapan()
    ROLEPLAY.mintaPapan()
    local t = GetGameTimer()
    while ROLEPLAY.versiPapan() == v and GetGameTimer() - t < 600 do Wait(0) end
  end
  local dekat = pemainDekat()
  if #dekat == 0 then lapor("Tidak ada pemain di sekitar untuk diperlihatkan " .. judulJenis) return end
  local target = dekat[1]
  if #dekat > 1 then
    target = pilihTarget(dekat, "TUNJUKKAN " .. judulJenis .. " KE")
    if not target then return end
  end
  terakhirTunjuk = GetGameTimer()
  local ped, dalam = disini()
  if not dalam and muatAnim("mp_common") then
    N.TASK_PLAY_ANIM(ped, "mp_common", "givetake2_a", 3.5, -8.0, 2000, 48, 0.0, false, false, false)
  end
  kirimKartu(jenis, target.id)
  lapor("Menunjukkan " .. judulJenis .. " ke ID " .. target.no)
  lihatKartu(jenis)
end

---------------------------------------------------------------- dokumen (port esx_documents)
-- Buat dokumen dari formulir (publik / khusus pekerjaan), isi kolom lewat keyboard layar, tanda tangan otomatis (nama + pekerjaan + tanggal),
-- simpan, lihat, tunjukkan ke pemain di sekitar, beri salinan, hapus. NUI HTML aslinya diganti kertas yang digambar native;
-- tabel MySQL user_documents diganti file di PS4 (dokumen_<ID karakter>), jadi relay.py tidak perlu diubah.
-- Tunjukkan / salinan dikirim lewat paket "J" (hanya huruf, angka, spasi) -> teks di-hex dan dipotong beberapa paket "dok ...".
local DOK
do
local DOK_MAKS_TERSIMPAN = 25
local DOK_MAKS_TEKS      = 80      -- karakter per kolom
local DOK_POTONG         = 52      -- karakter hex per paket

-- { judul, subjudul, kolom = { { label, "input" | "textarea", isi awal, tetap = true (tidak bisa diubah) } } }
local DOK_FORM = {
  publik = {
    { "SURAT KETERANGAN", "Surat Keterangan.", { { "Isi Surat :", "textarea", "" } } },
    { "SURAT KESAKSIAN", "Surat Kesaksian.", {
      { "Nama :", "input", "" }, { "Tanggal dan Waktu", "input", "" }, { "Isi Surat :", "textarea", "" } } },
    { "SURAT IZIN TOURING", "Surat izin touring di Kota Los Santos.", {
      { "PLAT NOMOR", "input", "" }, { "NAMA", "input", "" }, { "TANGGAL DAN WAKTU", "input", "" },
      { "INFORMASI", "textarea", "Banyak anggota :" } } },
    { "SURAT PINJAMAN DANA", "Official Pinjaman Dana.", {
      { "NAMA DEPAN PEMINJAM", "input", "" }, { "NAMA BELAKANG PEMINJAM", "input", "" }, { "JUMLAH", "input", "" },
      { "JATUH TEMPO", "input", "" }, { "CATATAN", "textarea", "" } } },
    { "SURAT PENGAJUAN KASUS", "Surat diberikan kepada kepolisian.", {
      { "NAMA DEPAN", "input", "" }, { "NAMA BELAKANG", "input", "" }, { "TANGGAL PENGAJUAN", "input", "" },
      { "PENGAJUAN KASUS", "textarea", "Dengan surat ini saya mengajukan kasus berupa" } } },
  },
  [1] = {                                                  -- Polisi (police + polantas)
    { "SURAT PENILANGAN", "Surat Tilang.", {
      { "NAMA DEPAN", "input", "" }, { "NAMA BELAKANG", "input", "" }, { "TANGGAL PENILANGAN", "input", "" },
      { "PELANGGARAN", "textarea", "Jenis Pelanggaran :" } } },
    { "CRIMINAL RECORD", "Criminal Record Warga.", {
      { "NAMA DEPAN", "input", "" }, { "NAMA BELAKANG", "input", "" }, { "TANGGAL", "input", "" },
      { "KRIMINAL", "textarea", "Kriminal yang dilakukan :" }, { "DENDA", "textarea", "Denda yang diberikan :" } } },
    { "PEMBERSIHAN KASUS", "Catatan pembersihan kasus warga.", {
      { "NAMA DEPAN", "input", "" }, { "NAMA BELAKANG", "input", "" }, { "TANGGAL", "input", "" },
      { "CATATAN", "textarea", "DENGAN INI POLICE DEPARTEMENT MENYATAKAN BAHWA WARGA BERSIH DARI CRIMINAL RECORD.", tetap = true } } },
    { "SURAT IZIN MENGEMUDI", "SURAT IZIN MENGEMUDI.", {
      { "NAMA PEMILIK", "input", "" }, { "JENIS KELAMIN", "input", "" }, { "TINGGI", "input", "" },
      { "KEWARGANEGARAAN", "input", "" }, { "MASA BERLAKU", "textarea", "Masa Berlaku :" } } },
    { "SURAT STNK", "Surat STNK.", {
      { "NAMA KENDARAAN", "input", "" }, { "PLAT KENDARAAN", "input", "" }, { "TANGGAL PEMBUATAN", "input", "" },
      { "KETERANGAN", "textarea", "Keterangan Kendaraan :" } } },
  },
  [3] = {                                                  -- Medis (ambulance)
    { "LAPORAN MEDIS - PATOLOGI", "Laporan medis resmi dari ahli patologi.", {
      { "NAMA DEPAN PASIEN", "input", "" }, { "NAMA BELAKANG PASIEN", "input", "" }, { "BERLAKU SAMPAI", "input", "" },
      { "CATATAN MEDIS", "textarea", "WARGA TERSEBUT TELAH DIPERIKSA TENAGA MEDIS DAN DINYATAKAN SEHAT TANPA KONDISI JANGKA PANJANG. LAPORAN INI BERLAKU SAMPAI TANGGAL TERSEBUT.", tetap = true } } },
    { "LAPORAN MEDIS - PSIKOLOGI", "Laporan medis resmi dari psikolog.", {
      { "NAMA DEPAN PASIEN", "input", "" }, { "NAMA BELAKANG PASIEN", "input", "" }, { "BERLAKU SAMPAI", "input", "" },
      { "CATATAN MEDIS", "textarea", "WARGA TERSEBUT TELAH DIPERIKSA TENAGA MEDIS DAN DINYATAKAN SEHAT SECARA MENTAL MENURUT STANDAR PSIKOLOGI TERENDAH YANG DISETUJUI. LAPORAN INI BERLAKU SAMPAI TANGGAL TERSEBUT.", tetap = true } } },
    { "LAPORAN MEDIS - SPESIALIS MATA", "Laporan medis resmi dari dokter spesialis mata.", {
      { "NAMA DEPAN PASIEN", "input", "" }, { "NAMA BELAKANG PASIEN", "input", "" }, { "BERLAKU SAMPAI", "input", "" },
      { "CATATAN MEDIS", "textarea", "WARGA TERSEBUT TELAH DIPERIKSA TENAGA MEDIS DAN DINYATAKAN MEMILIKI PENGLIHATAN YANG SEHAT DAN AKURAT. LAPORAN INI BERLAKU SAMPAI TANGGAL TERSEBUT.", tetap = true } } },
    { "BPJS", "Official pillbox BPJS.", {
      { "Nama Lengkap", "input", "" }, { "Kelas", "input", "" }, { "Pekerjaan", "input", "" }, { "Expired", "input", "" } } },
  },
}

local function dokForm(ref)
  ref = tostring(ref or "")
  local p = ref:match("^p(%d+)$")
  if p then local f = DOK_FORM.publik[tonumber(p)]; return f end
  local j, i = ref:match("^j(%d+)_(%d+)$")
  if j and DOK_FORM[tonumber(j)] then return DOK_FORM[tonumber(j)][tonumber(i)] end
  return nil
end

local function dokBersih(s, maks)
  local t = tostring(s or ""):gsub("%c", " ")
  return t:sub(1, maks or DOK_MAKS_TEKS)
end

local function dokTanggal()
  local ok, t = pcall(os.date, "%d/%m/%Y")
  if ok and type(t) == "string" and #t == 10 then return t end
  return string.format("%02d/%02d/%04d", tonumber(N.GET_CLOCK_DAY_OF_MONTH()) or 1, (tonumber(N.GET_CLOCK_MONTH()) or 0) + 1, tonumber(N.GET_CLOCK_YEAR()) or 2026)
end

local function dokHex(s) return (s:gsub(".", function(c) return string.format("%02x", c:byte()) end)) end
local function dokUnhex(h) return (h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)) end

local function dokBungkus(str, maks)
  local baris, cur = {}, ""
  for kata0 in tostring(str):gmatch("%S+") do
    local kata = kata0
    while #kata > maks do
      if cur ~= "" then baris[#baris + 1] = cur; cur = "" end
      baris[#baris + 1] = kata:sub(1, maks); kata = kata:sub(maks + 1)
    end
    if cur == "" then cur = kata
    elseif #cur + 1 + #kata <= maks then cur = cur .. " " .. kata
    else baris[#baris + 1] = cur; cur = kata end
  end
  if cur ~= "" then baris[#baris + 1] = cur end
  if #baris == 0 then baris[1] = "" end
  return baris
end

---- penyimpanan (file di PS4, satu file per karakter)
local dokDaftar, dokDaftarId = nil, nil
local function dokBerkas() return "dokumen_" .. tostring((ROLEPLAY.id and ROLEPLAY.id()) or 0) end

local function dokMuat()
  local id = dokBerkas()
  if dokDaftar and dokDaftarId == id then return dokDaftar end
  dokDaftar, dokDaftarId = {}, id
  local isi = native.readfile(id) or ""
  for baris in isi:gmatch("[^\n]+") do
    local p = {}
    for f in (baris .. "\t"):gmatch("([^\t]*)\t") do p[#p + 1] = f end
    local form = dokForm(p[1])
    if form and #p >= 5 then
      local d = { ref = p[1], nama = p[2], lahir = p[3], job = p[4], tgl = p[5], nilai = {} }
      for i = 1, #form[3] do d.nilai[i] = p[5 + i] or "" end
      dokDaftar[#dokDaftar + 1] = d
    end
  end
  return dokDaftar
end

local function dokSimpan()
  local baris = {}
  for _, d in ipairs(dokDaftar or {}) do
    local p = { d.ref, d.nama, d.lahir, d.job, d.tgl }
    for _, v in ipairs(d.nilai) do p[#p + 1] = v end
    baris[#baris + 1] = table.concat(p, "\t")
  end
  native.writefile(dokBerkas(), #baris > 0 and table.concat(baris, "\n") or "-")
end

local function dokTambah(d)
  local l = dokMuat()
  l[#l + 1] = d
  while #l > DOK_MAKS_TERSIMPAN do table.remove(l, 1) end      -- penuh: dokumen paling lama dibuang
  dokSimpan()
end

---- alat tampilan
local function dokKetik(awalTeks, maks)
  N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", awalTeks or "", "", "", "", maks)
  local status = 0
  while status == 0 do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
    status = N.UPDATE_ONSCREEN_KEYBOARD()
  end
  if status == 1 then return dokBersih(N.GET_ONSCREEN_KEYBOARD_RESULT(), maks) end
  return nil
end

-- daftar pilihan bergulir. Return nomor pilihan atau nil (O)
local function dokPilih(judul, daftar, petunjuk)
  if #daftar == 0 then return nil end
  local sel, awal, mulai, BARIS = 1, 1, GetGameTimer(), 9
  while aktif() and not sekarat() do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    if sel < awal then awal = sel elseif sel > awal + BARIS - 1 then awal = sel - BARIS + 1 end
    local tampil = math.min(BARIS, #daftar)
    local W, H = 0.40, 0.095 + tampil * 0.040
    rectC(0.5, 0.5, W + 0.006 / ASPECT, H + 0.012, 20, 20, 20, 230)
    rectC(0.5, 0.5, W, H, 30, 36, 46, 245)
    teks(judul, 0.5, 0.5 - H / 2 + 0.010, 0.40, 255)
    for k = 0, tampil - 1 do
      local i = awal + k
      local y = 0.5 - H / 2 + 0.055 + k * 0.040
      if i == sel then rectC(0.5, y + 0.016, W - 0.012 / ASPECT, 0.036, WARNA_HOVER[1], WARNA_HOVER[2], WARNA_HOVER[3], 200) end
      teksKartu(daftar[i]:sub(1, 44), 0.5 - W / 2 + 0.014 / ASPECT, y, 0.36, 255, 255, 255, true)
    end
    if #daftar > BARIS then teksKartu(sel .. " / " .. #daftar, 0.5 + W / 2 - 0.05, 0.5 - H / 2 + 0.012, 0.30, 200, 200, 200, true) end
    teks(petunjuk or "ATAS/BAWAH: pilih   X: buka   O: kembali", 0.5, 0.5 + H / 2 + 0.012, 0.28, 255)
    Wait(0)
    if tekan(172) or tekan(188) then sel = sel > 1 and sel - 1 or #daftar; suara() end
    if tekan(173) or tekan(187) then sel = sel < #daftar and sel + 1 or 1; suara() end
    if GetGameTimer() - mulai > 300 then
      if tekan(TOMBOL_BATAL) then return nil end
      if tekan(TOMBOL_PILIH) then return sel end
    end
  end
  return nil
end

local function dokKonfirmasi(pertanyaan)
  local mulai = GetGameTimer()
  while aktif() and not sekarat() do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    rectC(0.5, 0.5, 0.36 + 0.006 / ASPECT, 0.15, 20, 20, 20, 235)
    rectC(0.5, 0.5, 0.36, 0.14, 30, 36, 46, 250)
    teks(pertanyaan, 0.5, 0.455, 0.40, 255)
    teks("X: ya        O: tidak", 0.5, 0.515, 0.32, 200)
    Wait(0)
    if GetGameTimer() - mulai > 300 then
      if tekan(TOMBOL_PILIH) then return true end
      if tekan(TOMBOL_BATAL) then return false end
    end
  end
  return false
end


local DOK_BARIS = 36          -- karakter per baris pada kertas

local function dokBlok(doc, i, penuh)
  local b = dokBungkus(doc.nilai[i] or "", DOK_BARIS)
  if not penuh and #b > 3 then b = { b[1], b[2], b[3] .. "..." } end
  return b
end

-- kertas dokumen. mode "isi": sel = kolom terpilih (n + 1 = simpan, n + 2 = batal); mode "lihat": awal = kolom pertama yang tampil.
-- Return nomor kolom terakhir yang muat di layar.
local function dokGambar(doc, form, mode, sel, awal)
  local el, n = form[3], #form[3]
  local W = 0.50
  rectC(0.5, 0.5, W + 0.006 / ASPECT, 0.87, 20, 20, 20, 200)
  rectC(0.5, 0.5, W, 0.86, 238, 232, 214, 255)
  local kiri = 0.5 - W / 2 + 0.018
  teksKartu(form[1], 0.5, 0.068, 0.50, 40, 40, 40)
  teksKartu(form[2], 0.5, 0.112, 0.30, 90, 90, 90)
  teksKartu("Nama: " .. doc.nama .. "     Lahir: " .. doc.lahir, kiri, 0.150, 0.30, 40, 40, 40, true)
  teksKartu("Pekerjaan: " .. doc.job .. "     Tanggal: " .. (mode == "isi" and "(saat disimpan)" or doc.tgl), kiri, 0.175, 0.30, 40, 40, 40, true)
  rectC(0.5, 0.208, W - 0.03, 0.002, 120, 120, 120, 255)

  local y, terakhir = 0.220, awal - 1
  for i = awal, n do
    local b = dokBlok(doc, i, mode == "lihat")
    local tinggi = 0.026 + #b * 0.028 + 0.012
    if y + tinggi > 0.795 then break end
    if mode == "isi" and i == sel then rectC(0.5, y + tinggi / 2 - 0.004, W - 0.02, tinggi, 170, 205, 245, 255) end
    teksKartu(el[i][1] .. (el[i].tetap and "  (tetap)" or ""), kiri, y, 0.26, 100, 100, 100, true)
    for k, baris in ipairs(b) do teksKartu(baris, kiri, y + 0.022 + (k - 1) * 0.028, 0.32, 20, 20, 20, true) end
    y = y + tinggi
    terakhir = i
  end
  if awal > 1 then teksKartu("^ ada di atas", 0.5 + W / 2 - 0.06, 0.212, 0.24, 90, 90, 90, true) end
  if terakhir < n then teksKartu("v masih ada di bawah", 0.5 + W / 2 - 0.08, 0.800, 0.24, 90, 90, 90, true) end
  rectC(0.5, 0.815, W - 0.03, 0.002, 120, 120, 120, 255)

  if mode == "isi" then
    local ps = sel == n + 1
    local pb = sel == n + 2
    rectC(0.38, 0.860, 0.22, 0.050, ps and 70 or 200, ps and 140 or 195, ps and 230 or 180, 255)
    rectC(0.62, 0.860, 0.16, 0.050, pb and 230 or 200, pb and 100 or 195, pb and 90 or 180, 255)
    teksKartu("TANDA TANGAN & SIMPAN", 0.38, 0.843, 0.28, ps and 255 or 40, ps and 255 or 40, ps and 255 or 40)
    teksKartu("BATAL", 0.62, 0.843, 0.28, pb and 255 or 40, pb and 255 or 40, pb and 255 or 40)
  else
    teksKartu("Ditandatangani oleh", 0.5, 0.825, 0.24, 90, 90, 90)
    teksKartu(doc.nama .. "  -  " .. doc.job, 0.5, 0.848, 0.34, 20, 40, 120)
    teksKartu(doc.tgl, 0.5, 0.878, 0.28, 20, 40, 120)
  end
  return terakhir
end

-- isi formulir baru. Return dokumen tersimpan atau nil kalau dibatalkan.
local function dokIsi(ref)
  local form = dokForm(ref)
  if not form then return nil end
  local nama, id, namaJob = dataSaya()
  local ident = identitas(nama, id)
  local doc = { ref = ref, nama = nama, lahir = ident.lahir, job = namaJob, tgl = dokTanggal(), nilai = {} }
  local el = form[3]
  local n = #el
  for i = 1, n do doc.nilai[i] = el[i][3] end
  local sel, awal, terakhir, mulai = 1, 1, 1, GetGameTimer()
  while aktif() and not sekarat() do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    terakhir = dokGambar(doc, form, "isi", sel, awal)
    teks("ATAS/BAWAH: pilih   X: isi / pilih   O: batal", 0.5, 0.940, 0.28, 255)
    if sel <= n then
      if sel < awal then awal = sel elseif sel > terakhir then awal = awal + 1 end
    end
    Wait(0)
    if tekan(172) or tekan(188) then sel = sel > 1 and sel - 1 or n + 2; suara() end
    if tekan(173) or tekan(187) then sel = sel < n + 2 and sel + 1 or 1; suara() end
    if GetGameTimer() - mulai > 300 then
      local pilih = tekan(TOMBOL_PILIH)
      local batal = tekan(TOMBOL_BATAL) or (pilih and sel == n + 2)
      if batal then
        if dokKonfirmasi("Batalkan dokumen ini?") then return nil end
      elseif pilih then
        if sel <= n then
          if el[sel].tetap then
            lapor("Kolom ini tetap, tidak bisa diubah")
          else
            local v = dokKetik(doc.nilai[sel], DOK_MAKS_TEKS)
            if v then doc.nilai[sel] = v end
          end
        else                                               -- tanda tangan & simpan
          local kosong = nil
          for i = 1, n do
            if (doc.nilai[i]:gsub("%s", "")) == "" then kosong = i break end
          end
          if kosong then
            sel = kosong
            lapor("Kolom \"" .. el[kosong][1] .. "\" belum diisi")
          else
            doc.tgl = dokTanggal()
            dokTambah(doc)
            lapor("Dokumen ditandatangani dan disimpan\nlihat di Dokumen saya")
            return doc
          end
        end
      end
    end
  end
  return nil
end

-- tampilkan dokumen (milik sendiri atau yang ditunjukkan orang lain). X / O menutup, atas / bawah menggulir.
local function dokLihat(doc, batasMs)
  local form = dokForm(doc.ref)
  if not form then return end
  local awal, terakhir, mulai = 1, 1, GetGameTimer()
  while aktif() and not sekarat() and GetGameTimer() - mulai < (batasMs or 600000) do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    terakhir = dokGambar(doc, form, "lihat", 0, awal)
    teks("ATAS/BAWAH: gulir   X / O: tutup", 0.5, 0.940, 0.28, 255)
    Wait(0)
    if (tekan(172) or tekan(188)) and awal > 1 then awal = awal - 1 end
    if (tekan(173) or tekan(187)) and terakhir < #form[3] then awal = awal + 1 end
    if GetGameTimer() - mulai > 300 and (tekan(TOMBOL_BATAL) or tekan(TOMBOL_PILIH)) then return end
  end
end

-- kirim dokumen ke pemain di sekitar. mode "l" = tunjukkan (hanya dilihat), "s" = beri salinan (tersimpan di dia)
local function dokKirim(doc, mode)
  if GetGameTimer() - terakhirTunjuk < 2500 then lapor("Tunggu sebentar") return end
  local judulMode = mode == "l" and "TUNJUKKAN DOKUMEN KE" or "BERI SALINAN KE"
  if ROLEPLAY and ROLEPLAY.mintaPapan and ROLEPLAY.versiPapan then
    local v = ROLEPLAY.versiPapan()
    ROLEPLAY.mintaPapan()
    local t = GetGameTimer()
    while ROLEPLAY.versiPapan() == v and GetGameTimer() - t < 600 do Wait(0) end
  end
  local dekat = pemainDekat()
  if #dekat == 0 then lapor("Tidak ada pemain di sekitar") return end
  local target = dekat[1]
  if #dekat > 1 then
    target = pilihTarget(dekat, judulMode)
    if not target then return end
  end
  local p = { doc.ref, doc.nama, doc.lahir, doc.job, doc.tgl }
  for _, v in ipairs(doc.nilai) do p[#p + 1] = v end
  local hex = dokHex(table.concat(p, "\t"))
  local n = math.ceil(#hex / DOK_POTONG)
  if n > 40 then lapor("Dokumen terlalu panjang untuk dikirim") return end
  terakhirTunjuk = GetGameTimer()
  local sid = math.random(10, 99)
  lapor(mode == "l" and "Menunjukkan dokumen..." or "Mengirim salinan dokumen...")
  for i = 1, n do
    ROLEPLAY.kirimJob(string.format("dok %s %d %d %d %s", mode, sid, i, n, hex:sub((i - 1) * DOK_POTONG + 1, i * DOK_POTONG)), target.id)
    Wait(90)
  end
  lapor(mode == "l" and "Dokumen ditunjukkan ke ID " .. target.no or "Salinan dokumen dikirim ke ID " .. target.no)
end

local function dokJudulDoc(d)
  local f = dokForm(d.ref)
  return d.tgl .. " - " .. (f and f[1] or "?")
end

-- aksi untuk satu dokumen tersimpan
local function dokAksi(doc)
  while aktif() and not sekarat() do
    local pil = dokPilih(dokJudulDoc(doc):sub(1, 40), { "Lihat", "Tunjukkan ke pemain", "Beri salinan", "Hapus", "Kembali" })
    if not pil or pil == 5 then return end
    if pil == 1 then dokLihat(doc)
    elseif pil == 2 then dokKirim(doc, "l")
    elseif pil == 3 then dokKirim(doc, "s")
    elseif pil == 4 then
      if dokKonfirmasi("Hapus dokumen ini?") then
        local l = dokMuat()
        for i, d in ipairs(l) do if d == doc then table.remove(l, i) break end end
        dokSimpan()
        lapor("Dokumen dihapus")
        return
      end
    end
  end
end

local function dokSaya()
  while aktif() and not sekarat() do
    local l = dokMuat()
    local daftar, peta = {}, {}
    for i = #l, 1, -1 do daftar[#daftar + 1] = dokJudulDoc(l[i]); peta[#peta + 1] = l[i] end
    if #daftar == 0 then lapor("Belum ada dokumen tersimpan") return end
    local pil = dokPilih("DOKUMEN SAYA", daftar)
    if not pil then return end
    dokAksi(peta[pil])
  end
end

local function dokPilihForm(judul, forms, awalRef)
  local daftar = {}
  for i, f in ipairs(forms) do daftar[i] = f[1] end
  local pil = dokPilih(judul, daftar, "ATAS/BAWAH: pilih   X: buat dokumen   O: kembali")
  if pil then dokIsi(awalRef(pil)) end
end

local function dokPublik() dokPilihForm("DOKUMEN PUBLIK", DOK_FORM.publik, function(i) return "p" .. i end) end

local function dokPekerjaan()
  local job = (JOB and JOB.job and JOB.job()) or 0
  local forms = DOK_FORM[job]
  if not forms then lapor("Pekerjaanmu tidak punya dokumen khusus") return end
  dokPilihForm("DOKUMEN " .. tostring(JOB.namaJob(job)):upper(), forms, function(i) return "j" .. job .. "_" .. i end)
end

-- jalankan satu layar dokumen. kartuAktif menahan roda menu dan tampilan kartu selama dokumen terbuka (galat apa pun tetap mengembalikannya)
local function dokJalan(fn)
  if kartuAktif then return end
  kartuAktif = true
  local ok, err = pcall(fn)
  kartuAktif = false
  if not ok then
    log("lucky_menu: galat dokumen: " .. tostring(err))
    lapor("Dokumen gagal ditampilkan")
  end
end

-- dokumen dari pemain lain (dipanggil job.lua dari pesan "dok ..."): isi = "<l|s> <id kirim> <urutan> <jumlah> <hex>"
local dokTerima = {}
local function dokTerimaPesan(isi, dari)
  if not aktif() or sekarat() then return end
  local mode, sid, i, n, hex = tostring(isi):match("^(%a) (%d+) (%d+) (%d+) (%x+)$")
  i, n = tonumber(i), tonumber(n)
  if not (mode == "l" or mode == "s") or not i or not n or n < 1 or n > 40 or i < 1 or i > n or #hex > 64 then return end
  local kunci = tostring(dari or "?")
  local b = dokTerima[kunci]
  if not b or b.sid ~= sid or b.n ~= n or b.mode ~= mode or GetGameTimer() - b.t > 30000 then
    b = { sid = sid, n = n, mode = mode, bagian = {}, jml = 0, t = GetGameTimer() }
    dokTerima[kunci] = b
  end
  if not b.bagian[i] then b.bagian[i] = hex; b.jml = b.jml + 1 end
  if b.jml < n then return end
  dokTerima[kunci] = nil

  local p = {}
  for f in (dokUnhex(table.concat(b.bagian)) .. "\t"):gmatch("([^\t]*)\t") do p[#p + 1] = f end
  local form = dokForm(p[1])
  if not form or #p ~= 5 + #form[3] then return end                 -- bentuk tidak cocok: abaikan
  local doc = { ref = p[1], nama = dokBersih(p[2], 30), lahir = dokBersih(p[3], 10), job = dokBersih(p[4], 24), tgl = dokBersih(p[5], 10), nilai = {} }
  for k = 1, #form[3] do doc.nilai[k] = dokBersih(p[5 + k]) end
  suara()
  if mode == "s" then
    dokTambah(doc)
    lapor(doc.nama .. " memberimu salinan dokumen\n" .. form[1] .. "\nlihat di Dokumen saya")
  elseif kartuAktif then
    lapor(doc.nama .. " mencoba menunjukkan dokumen, tapi layarmu sedang sibuk")
  else
    lapor(doc.nama .. " menunjukkan dokumen kepadamu")
    CreateThread(function() dokJalan(function() dokLihat(doc, 120000) end) end)
  end
end

DOK = { publik = dokPublik, pekerjaan = dokPekerjaan, saya = dokSaya, jalan = dokJalan, terima = dokTerimaPesan }
end

---------------------------------------------------------------- dorong kendaraan
DORONG = { jalan = false }
local DORONG_LAJU = 1.2     -- m/s
local DORONG_BELOK = 30.0   -- derajat per detik saat analog kiri mentok
local BALIK_MS     = 2000   -- kendaraan terguling: lama mendorong sebelum tegak lagi

local function terguling(v)
  return math.abs(tonumber(N.GET_ENTITY_ROLL(v)) or 0.0) > 60.0
end

-- dorong kendaraan terguling / terbalik (dari sisi mana saja): sesudah BALIK_MS posisinya tegak lagi
local function balikkan(v, ped)
  DORONG.jalan = true
  CreateThread(function()
    local ok, err = pcall(function()
      N.TASK_TURN_PED_TO_FACE_ENTITY(ped, v, 600)
      Wait(600)
      local dict = "missfinale_c2ig_11"
      if muatAnim(dict) then N.TASK_PLAY_ANIM(ped, dict, "pushcar_offcliff_m", 2.0, -8.0, -1, 35, 0.0, false, false, false) end
      lapor("Membalikkan kendaraan...\nO: batal")
      local mulai = GetGameTimer()
      while GetGameTimer() - mulai < BALIK_MS do
        for _, c in ipairs({ 21, 22, 23, 24, 25, 30, 31, 75 }) do N.DISABLE_CONTROL_ACTION(0, c, true) end
        local batal = N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 177)
        local s = N.GET_PED_IN_VEHICLE_SEAT(v, -1)
        if batal == 1 or batal == true or (s and s ~= 0) or not ada(v) or not aktif() or sekarat() then return end
        Wait(0)
      end
      N.CLEAR_PED_TASKS(ped)
      local x, y, z = N.GET_ENTITY_COORDS(v, true)
      local h = N.GET_ENTITY_HEADING(v)
      N.FREEZE_ENTITY_POSITION(v, false)
      N.SET_ENTITY_COORDS_NO_OFFSET(v, x, y, z + 1.0, false, false, false)
      N.SET_ENTITY_ROTATION(v, 0.0, 0.0, h, 2, true)
      N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0)
      Wait(500)                                     -- tunggu mobil diam sebelum posisinya disiarkan
      if not ada(v) then return end
      local plat = DUNIA and DUNIA.dorong and DUNIA.dorong(v)
      if plat and ROLEPLAY.kirimJob then            -- "maju 0": pemain lain memindahkan salinannya ke posisi tegak
        local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
        local pesan = string.format("dorong_mobil %d %.2f %.2f %.2f %.1f 0.00 0.00 0", plat, vx, vy, vz, N.GET_ENTITY_HEADING(v))
        ROLEPLAY.kirimJob(pesan, "*"); ROLEPLAY.kirimJob(pesan, "*")   -- dua kali: UDP bisa hilang
      end
      if DUNIA and DUNIA.dorongSelesai then DUNIA.dorongSelesai(plat) end
    end)
    if not ok then log("lucky_menu: balikkan: " .. tostring(err)) end
    N.CLEAR_PED_TASKS(N.PLAYER_PED_ID())
    DORONG.jalan = false
  end)
end

function DORONG.mulai(v)
  if DORONG.jalan then return end
  local ped, dalam = disini()
  if dalam then lapor("Turun dulu untuk mendorong") return end
  if not v then lapor("Tidak ada kendaraan di dekatmu") return end
  local supir = N.GET_PED_IN_VEHICLE_SEAT(v, -1)
  if supir and supir ~= 0 then lapor("Kendaraan sedang ada sopirnya") return end
  local st = N.GET_VEHICLE_DOOR_LOCK_STATUS(v)
  if st == 2 or st == 4 then lapor("Kendaraan terkunci") return end
  if terguling(v) then balikkan(v, ped) return end
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  local ox, oy, oz = N.GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS(v, x, y, z)
  if math.abs(oy) < 1.2 then lapor("Berdiri di belakang atau depan kendaraan") return end
  local arah = oy < 0 and 1.0 or -1.0          -- di belakang: maju, di depan: mundur
  DORONG.jalan = true
  CreateThread(function()
    local platDorong, ay, az
    local function kabari(maju)                 -- pemain lain: posisi mobil + tempatku menempel
      if not (platDorong and ay and ada(v) and ROLEPLAY.kirimJob) then return end
      local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
      ROLEPLAY.kirimJob(string.format("dorong_mobil %d %.2f %.2f %.2f %.1f %.2f %.2f %d",
        platDorong, vx, vy, vz, N.GET_ENTITY_HEADING(v), ay, az, maju), "*")
    end
    local ok, err = pcall(function()
      local dict = "missfinale_c2ig_11"
      local punya = muatAnim(dict)
      N.FREEZE_ENTITY_POSITION(v, false)
      N.SET_VEHICLE_HANDBRAKE(v, false)
      local jarak = math.max(1.6, math.min(6.0, math.abs(oy)))
      ay, az = -arah * jarak, math.max(-0.2, math.min(1.6, oz))
      N.ATTACH_ENTITY_TO_ENTITY(ped, v, 0, 0.0, ay, az,
        0.0, 0.0, arah > 0 and 0.0 or 180.0, false, false, false, true, 2, true)
      if punya then N.TASK_PLAY_ANIM(ped, dict, "pushcar_offcliff_m", 2.0, -8.0, -1, 35, 0.0, false, false, false) end
      lapor("Mendorong kendaraan\nanalog kiri: belok   O: berhenti")
      local mulai, kirimAt = GetGameTimer(), 0
      local lalu = mulai
      while aktif() and not sekarat() and ada(v) and GetGameTimer() - mulai < 60000 do
        for _, c in ipairs({ 21, 22, 23, 24, 25, 30, 31, 75 }) do N.DISABLE_CONTROL_ACTION(0, c, true) end
        local s = N.GET_PED_IN_VEHICLE_SEAT(v, -1)
        if (s and s ~= 0) or N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 177) == 1
           or N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 177) == true then break end
        local t = GetGameTimer()
        local dt = math.min(0.05, (t - lalu) / 1000.0)
        lalu = t
        local stik = N.GET_DISABLED_CONTROL_NORMAL(0, 30) or 0.0
        if math.abs(stik) < 0.15 then stik = 0.0 end           -- zona mati analog
        N.SET_VEHICLE_STEER_BIAS(v, -stik * arah)              -- tampilan roda depan
        if stik ~= 0.0 then                                    -- tanpa sopir roda tidak membelokkan: putar mobilnya
          local rx, ry, rz = N.GET_ENTITY_ROTATION(v, 2)       -- kemiringan (tanjakan) tetap dipertahankan
          N.SET_ENTITY_ROTATION(v, rx, ry, rz - stik * DORONG_BELOK * dt, 2, true)
        end
        N.SET_VEHICLE_FORWARD_SPEED(v, arah * DORONG_LAJU)
        local now = GetGameTimer()
        if now - kirimAt >= 200 then
          kirimAt = now
          platDorong = DUNIA and DUNIA.dorong and DUNIA.dorong(v)
          kabari(1)
        end
        Wait(0)
      end
    end)
    if not ok then log("lucky_menu: dorong: " .. tostring(err)) end
    local p = N.PLAYER_PED_ID()
    N.DETACH_ENTITY(p, true, true)
    N.CLEAR_PED_TASKS(p)
    if ada(v) then N.SET_VEHICLE_FORWARD_SPEED(v, 0.0) end
    pcall(kabari, 0); pcall(kabari, 0)          -- dua kali: UDP bisa hilang
    if DUNIA and DUNIA.dorongSelesai then pcall(DUNIA.dorongSelesai, platDorong) end
    DORONG.jalan = false
  end)
end

---------------------------------------------------------------- data menu (urutan irisan searah jarum jam dari atas)
local function belum(nama, ket) return function() lapor(nama .. ": " .. ket) end end
local function emote(nama) return function() mainkanEmote(nama) end end
local function pakai(nama)
  return function()
    if adaBarang(nama) then denganAnim(nama, function() lepasPasang(nama) end) else lepasPasang(nama) end
  end
end
local function pakaiSemua()                          -- satu animasi untuk memasang semuanya
  if next(disimpan) then denganAnim("baju", pasangSemua) else pasangSemua() end
end

-- kartu ijin senjata (toko_senjata.lua): tanpa kartu, lisensi tidak bisa dilihat / ditunjukkan
local function izinSenjata() return TOKO_SENJATA == nil or TOKO_SENJATA.punyaIzin() end
local function tanpaIzin() lapor("Belum punya kartu ijin senjata\nbeli kartu atau ikuti tes tembak di toko senjata") end

local MENU = {}

MENU.utama = {
  judul = "MENU",
  ring = { { r = 0.29, tile = 0.15, item = {
    { ikon = "pakaian",   nama = "Pakaian",   sub = "pakaian" },
    { ikon = "animation", nama = "Animasi",   sub = "animasi" },
    { ikon = "document",  nama = "Dokumen",   sub = "dokumen" },
    { ikon = "billing",   nama = "Tagihan",   aksi = belum("Tagihan", "kirim lewat menu job (L1 + Segitiga)") },
    { ikon = "idcard",    nama = "ID Card",   sub = "idcard" },
    { ikon = "mobil",     nama = "Kendaraan", sub = "mobil" },
  } } },
}

MENU.kendaraan = {
  judul = "KENDARAAN",
  ring = { { r = 0.30, tile = 0.15, item = {
    { ikon = "home",       nama = "Rumah",        sub = "utama" },
    { ikon = "key",        nama = "Kunci / buka", aksi = kunci },
    { ikon = "mobil",      nama = "Jual",         aksi = function() if VEHICLESHOP and VEHICLESHOP.jualPemain then VEHICLESHOP.jualPemain() end end },
    { ikon = "changeseat", nama = "Pindah kursi", aksi = geserKursi },
    { ikon = "engine",     nama = "Mesin",        aksi = mesin },
    { ikon = "doors",      nama = "Pintu",        sub = "pintu" },
    { ikon = "trunk",      nama = "Bagasi",       aksi = bagasi },
    { ikon = "hood",       nama = "Kap mesin",    aksi = function() pintu(4) end },
  } } },
}

MENU.pintu = {
  judul = "PINTU",
  ring = { { r = 0.27, tile = 0.15, item = {
    { ikon = "kembali",        nama = "Kembali",        kembali = true },
    { ikon = "kanan-depan",    nama = "Kanan depan",    aksi = function() pintu(1) end },
    { ikon = "kanan-belakang", nama = "Kanan belakang", aksi = function() pintu(3) end },
    { ikon = "kiri-belakang",  nama = "Kiri belakang",  aksi = function() pintu(2) end },
    { ikon = "kiri-depan",     nama = "Kiri depan",     aksi = function() pintu(0) end },
  } } },
}

MENU.mobil = {
  judul = "KENDARAAN",
  ring = { { r = 0.25, tile = 0.15, item = {
    { ikon = "kembali", nama = "Kembali",       kembali = true },
    { ikon = "key",     nama = "Kunci / buka",  aksi = kunci },
    { ikon = "mobil",   nama = "Jual",          aksi = function() if VEHICLESHOP and VEHICLESHOP.jualPemain then VEHICLESHOP.jualPemain() end end },
    { ikon = "trunke",  nama = "Bagasi",        aksi = bagasi },
    { ikon = "mobil",   nama = "Dorong",        aksi = function() DORONG.mulai(kendaraanDekat()) end },
  } } },
}

MENU.idcard = {
  judul = "ID CARD",
  ring = { { r = 0.30, tile = 0.15, item = {
    { ikon = "kembali",  nama = "Kembali",            kembali = true },
    { ikon = "cktp",     nama = "Lihat KTP",          aksi = function() lihatKartu("ktp") end },
    { ikon = "ktp",      nama = "Tunjukkan KTP",      aksi = function() tunjukkan("ktp") end },
    { ikon = "csim",     nama = "Lihat SIM",          aksi = function() if punyaSIM() then lihatKartu("sim") else tanpaSIM() end end },
    { ikon = "sim",      nama = "Tunjukkan SIM",      aksi = function() if punyaSIM() then tunjukkan("sim") else tanpaSIM() end end },
    { ikon = "csenjata", nama = "Lihat lisensi",      aksi = function() if izinSenjata() then lihatKartu("senjata") else tanpaIzin() end end },
    { ikon = "senjata",  nama = "Tunjukkan lisensi",  aksi = function() if izinSenjata() then tunjukkan("senjata") else tanpaIzin() end end },
  } } },
}

MENU.dokumen = {
  judul = "DOKUMEN",
  ring = { { r = 0.27, tile = 0.15, item = {
    { ikon = "kembali",   nama = "Kembali",         kembali = true },
    { ikon = "document",  nama = "Dokumen publik",  aksi = function() DOK.jalan(DOK.publik) end },
    { ikon = "idcard",    nama = "Dokumen pekerjaan", aksi = function() DOK.jalan(DOK.pekerjaan) end },
    { ikon = "inventory", nama = "Dokumen saya",    aksi = function() DOK.jalan(DOK.saya) end },
  } } },
}

MENU.pakaian = {
  judul = "PAKAIAN",
  ring = { { r = 0.31, tile = 0.15, item = {
    { ikon = "pakaian",  nama = "Pasang semua", aksi = pakaiSemua },
    { ikon = "earphone", nama = "Earphone",     aksi = pakai("earphone") },
    { ikon = "helm",     nama = "Topi / helm",  aksi = pakai("topi") },
    { ikon = "celana",   nama = "Celana",       aksi = pakai("celana") },
    { ikon = "baju",     nama = "Baju",         aksi = pakai("baju") },
    { ikon = "kacamata", nama = "Kacamata",     aksi = pakai("kacamata") },
    { ikon = "sandal",   nama = "Sepatu",       aksi = pakai("sepatu") },
    { ikon = "topeng",   nama = "Topeng",       aksi = pakai("topeng") },
  } } },
}

local function emoteItem(label, kode) return { nama = label, aksi = emote(kode) } end

-- Animasi: roda pilihan kategori; EMOTE / DANCE / PROP membuka daftar lengkap dpemotes, CEPAT = 18 emote lama
MENU.animasi = {
  judul = "ANIMASI",
  ring = { { r = 0.25, tile = 0.085, lebar = 0.11, item = {
    { nama = "Emote", sub = "dp_emote" },
    { nama = "Dance", sub = "dp_dance" },
    { nama = "Prop",  sub = "dp_prop" },
    { nama = "Cepat", sub = "cepat" },
    { nama = "Stop",  aksi = function() hentikanEmote() end },
  } } },
}
MENU.dp_emote = { judul = "EMOTE", daftar = "emote" }
MENU.dp_dance = { judul = "DANCE", daftar = "dance" }
MENU.dp_prop  = { judul = "PROP",  daftar = "prop" }

MENU.cepat = {
  judul = "CEPAT",
  ring = {
    { r = 0.165, tile = 0.075, lebar = 0.092, item = {
      emoteItem("NO", "no"), emoteItem("CHEER", "cheer"), emoteItem("CLAP", "slowclap"),
      emoteItem("FOLDARMS", "foldarms2"), emoteItem("LEAN", "leanwall"), emoteItem("GANG1", "gangsign"),
    } },
    { r = 0.375, tile = 0.075, lebar = 0.092, item = {
      emoteItem("SALUTE", "salute"), emoteItem("FINGER", "finger"), emoteItem("PEACE", "peace"),
      emoteItem("FACEPALM", "facepalm"), emoteItem("DAMN", "damn"), emoteItem("FALLOVER", "fallover"),
      emoteItem("FALLOVER2", "fallover2"), emoteItem("GANG1", "gangsign"), emoteItem("GANG2", "gangsign2"),
      emoteItem("COUNTDOWN", "countdown"), emoteItem("HOLSTER", "holster"), emoteItem("COPBEACON", "copbeacon"),
    } },
  },
}

---------------------------------------------------------------- roda
local terbuka = false
LUCKY_MENU = {}

-- dipakai gerak.lua untuk menyinkronkan ke pemain lain
function LUCKY_MENU.emote() return emoteAktif and emoteAktif.nama or nil end     -- nama emote yang sedang main (nil = tidak ada)
function LUCKY_MENU.def(nama) return EMOTE[nama] end                             -- definisi emote: { dict, anim, flag, lama, loop, props } atau { scenario = }
function LUCKY_MENU.mulai(ped, def) return mulaiDef(ped, def) end                -- putar emote di ped lain (dipakai gerak.lua)
function LUCKY_MENU.ulangi(ped, def) return ulangiDef(ped, def) end              -- putar ulang animasi berulang yang terhapus
function LUCKY_MENU.hapusProp(ped) hapusProp(ped) end                            -- lepas prop emote dari ped
function LUCKY_MENU.mainkan(nama) mainkanEmote(nama) end                        -- dipakai boombox.lua
function LUCKY_MENU.hentikan() hentikanEmote() end

local URUT_LEPAS = { "topi", "kacamata", "earphone", "topeng", "baju", "celana", "sepatu" }   -- urutan bit di paket "G"
function LUCKY_MENU.lepasMask()                       -- bitmask perlengkapan yang sedang kulepas
  local m = 0
  for i, nama in ipairs(URUT_LEPAS) do
    if disimpan[nama] then m = m | (1 << (i - 1)) end
  end
  return m
end
function LUCKY_MENU.terapkanLepas(ped, mask)          -- lepaskan perlengkapan sesuai mask dari ped pemain lain (tanpa menyimpannya)
  for i, nama in ipairs(URUT_LEPAS) do
    if (mask >> (i - 1)) & 1 == 1 then
      for _, b in ipairs(BAGIAN[nama]) do
        if b[1] == "p" then N.CLEAR_PED_PROP(ped, b[2])
        else N.SET_PED_COMPONENT_VARIATION(ped, b[2], polosan(ped, b[2]), 0, 0) end
      end
    end
  end
end
function LUCKY_MENU.terbuka() return terbuka end

function LUCKY_MENU.terimaDokumen(isi, dari) return DOK.terima(isi, dari) end     -- dokumen dari pemain lain (job.lua, pesan "dok ...")

-- kartu pemain lain yang ditunjukkan kepadaku (dipanggil job.lua dari pesan "kartu ..."). isi: "<k|s|g> <DDMMYYYY> <L|P> <tinggi> <kat> <nama>"
function LUCKY_MENU.terimaKartu(isi)
  if kartuAktif or not aktif() or sekarat() then return end
  local kode, tgl, kel, tinggi, kat, nama = tostring(isi):match("^(%a) (%d%d%d%d%d%d%d%d) (%a) (%d+) (%d) (.+)$")
  if not kode then return end
  local jenis = kode == "k" and "ktp" or (kode == "s" and "sim" or (kode == "g" and "senjata" or nil))
  if not jenis then return end
  local k = tonumber(kat) or 1
  local lisensi = {}
  if k & 1 ~= 0 then lisensi[#lisensi + 1] = "Mobil" end
  if k & 2 ~= 0 then lisensi[#lisensi + 1] = "Motor" end
  local data = { nama = bersih(nama, 30), lahir = tgl:sub(1, 2) .. "/" .. tgl:sub(3, 4) .. "/" .. tgl:sub(5), kelamin = kel == "P" and "Perempuan" or "Laki-laki",
                 tinggi = bersih(tinggi, 3) .. " cm", lisensi = lisensi }
  suara()
  lapor("Seseorang menunjukkan " .. (jenis == "ktp" and "KTP" or (jenis == "sim" and "SIM" or "lisensi senjata")) .. " kepadamu")
  CreateThread(function() lihatKartu(jenis, data) end)
end

-- posisi tengah irisan i dari n pada cincin ber-radius r (y), bulat di layar 16:9
local function posisi(i, n, r)
  local a = (i - 1) * 2 * math.pi / n
  return 0.5 + (r / ASPECT) * math.sin(a), 0.5 - r * math.cos(a)
end

local function irisanDariStik(n, sx, sy)
  local deg = math.deg(math.atan(sx, -sy)) % 360
  local lebar = 360 / n
  return math.floor(((deg + lebar / 2) % 360) / lebar) + 1
end

local function gambarRoda(m, cincin, sel)
  -- jatah kotak: PS4 membuang DRAW_RECT setelah ~400 per frame. Tile yang disorot dapat ikon paling tajam, sisanya berbagi rata.
  local nTile = 0
  for _, rg in ipairs(m.ring) do nTile = nTile + #rg.item end
  local sisaKotak = RECTB.anggaran(12 + 3 * nTile)
  local jatahSorot = math.min(RECTB.NOMINAL_MENU.b, math.max(RECTB.NOMINAL_MENU.t, math.floor(sisaKotak * 0.4)))
  tierSorot = RECTB.terbesar(jatahSorot, RECTB.NOMINAL_MENU, "b")
  tierUmum = RECTB.rata(math.max(nTile - 1, 1), sisaKotak - RECTB.NOMINAL_MENU[tierSorot], RECTB.NOMINAL_MENU, "s")
  teks(m.judul, 0.5, 0.455, 0.36, 200, 220, 255)
  local it = m.ring[cincin].item[sel[cincin]]
  if it then teks(it.nama, 0.5, 0.49, 0.46, 255) end
  for ci, rg in ipairs(m.ring) do
    local n = #rg.item
    local tw = rg.lebar or (rg.tile / ASPECT)
    for i, item in ipairs(rg.item) do
      local x, y = posisi(i, n, rg.r)
      gambarTile(x, y, tw, rg.tile, item, ci == cincin and i == sel[ci])
    end
  end
  local petunjuk = "Stik kiri / D-pad: pilih     X: ok     O: kembali     R3: tutup"
  if emoteAktif then petunjuk = petunjuk .. "     Segitiga: hentikan animasi" end
  teks(petunjuk, 0.5, 0.945, 0.28, 255)
end

---------------------------------------------------------------- daftar emote (dpemotes)
local BARIS_DAFTAR = 11

local function gambarDaftar(m, L, idx)
  local n = #L
  local lebar, tinggi, tengah = 0.30, 0.046, 6
  rectC(0.5, 0.5, lebar + 0.03, tinggi * BARIS_DAFTAR + 0.16, 0, 0, 0, 150)
  teks(m.judul .. (n > 0 and ("   " .. idx .. " / " .. n) or ""), 0.5, 0.5 - tinggi * BARIS_DAFTAR / 2 - 0.058, 0.42, 200, 220, 255)
  if n == 0 then teks("Daftar kosong", 0.5, 0.485, 0.40, 255) end
  for r = 1, BARIS_DAFTAR do
    local i = idx + (r - tengah)
    if i >= 1 and i <= n then
      local y = 0.5 + (r - tengah) * tinggi
      local sorot = i == idx
      local c = sorot and WARNA_HOVER or WARNA_TILE
      rectC(0.5, y, lebar, tinggi - 0.004, 22, 28, 36, 170)
      rectC(0.5, y, lebar, tinggi - 0.004, c[1], c[2], c[3], c[4])
      teks(L[i].nama, 0.5, y - 0.016, sorot and 0.42 or 0.36, 255)
    end
  end
  local petunjuk = "Atas / bawah: pilih     Kiri / kanan: loncat 10     L1 / R1: huruf     X: mainkan     O: kembali     R3: tutup"
  if emoteAktif then petunjuk = petunjuk .. "     Segitiga: hentikan" end
  teks(petunjuk, 0.5, 0.945, 0.28, 255)
end

local function awalGrup(L, i)          -- indeks awal kelompok huruf pertama yang sama
  local h = L[i].nama:sub(1, 1):upper()
  while i > 1 and L[i - 1].nama:sub(1, 1):upper() == h do i = i - 1 end
  return i
end

local tahan = {}                       -- tombol / arah -> waktu pengulangan berikutnya (tahan = ulang)
local function pulsa(kunci, ditekan)
  local now = GetGameTimer()
  if not ditekan then tahan[kunci] = nil return false end
  if tahan[kunci] == nil then tahan[kunci] = now + 380 return true end
  if now >= tahan[kunci] then tahan[kunci] = now + 70 return true end
  return false
end

local function bukaRoda(awal)
  terbuka = true
  local tumpuk = { awal }
  local sel, cincin = {}, 1
  local lp = {}                -- posisi terakhir tiap daftar emote
  local function reset() sel, cincin = { 1, 1 }, 1 end
  reset()
  local mulai = GetGameTimer()
  local pilihan = nil          -- aksi yang dijalankan setelah roda ditutup
  suara()
  while terbuka do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
    local m = MENU[tumpuk[#tumpuk]]
    if m.daftar then
      local L = DP_LIST[m.daftar] or {}
      local n = #L
      local idx = math.max(1, math.min(lp[m.daftar] or 1, math.max(n, 1)))
      local sy = N.GET_DISABLED_CONTROL_NORMAL(0, 31) or 0.0
      if n > 0 then
        if pulsa("atas", ya(N.IS_DISABLED_CONTROL_PRESSED(0, 172)) or sy < -0.6) then idx = (idx - 2) % n + 1 end
        if pulsa("bawah", ya(N.IS_DISABLED_CONTROL_PRESSED(0, 173)) or sy > 0.6) then idx = idx % n + 1 end
        if pulsa("kiri", ya(N.IS_DISABLED_CONTROL_PRESSED(0, 174))) then idx = math.max(1, idx - 10) end
        if pulsa("kanan", ya(N.IS_DISABLED_CONTROL_PRESSED(0, 175))) then idx = math.min(n, idx + 10) end
        if tekan(205) then            -- L1: awal huruf ini, atau huruf sebelumnya
          local s = awalGrup(L, idx)
          if s == idx then s = awalGrup(L, idx > 1 and idx - 1 or n) end
          idx = s
        end
        if tekan(206) then            -- R1: huruf berikutnya
          local h, j = L[idx].nama:sub(1, 1):upper(), idx
          while j <= n and L[j].nama:sub(1, 1):upper() == h do j = j + 1 end
          idx = j <= n and j or 1
        end
      end
      lp[m.daftar] = idx
      gambarDaftar(m, L, idx)
      if GetGameTimer() - mulai > GRACE_MS then
        if tekan(TOMBOL_STOP) and emoteAktif then hentikanEmote(); suara() end
        if tekanR3() then terbuka = false
        elseif tekan(TOMBOL_BATAL) then
          suara()
          if #tumpuk > 1 then tumpuk[#tumpuk] = nil; reset() else terbuka = false end
        elseif tekan(TOMBOL_PILIH) and n > 0 then
          local kode = L[idx].kode
          suara()
          pilihan = function() mainkanEmote(kode) end
          terbuka = false
        end
      end
    else
      local nc = #m.ring
      -- stik kiri
      local sx, sy = N.GET_DISABLED_CONTROL_NORMAL(0, 30) or 0.0, N.GET_DISABLED_CONTROL_NORMAL(0, 31) or 0.0
      local mag = math.sqrt(sx * sx + sy * sy)
      if mag > 0.5 then
        if nc > 1 then cincin = mag >= 0.85 and 2 or 1 end
        sel[cincin] = irisanDariStik(#m.ring[cincin].item, sx, sy)
      end
      local n = #m.ring[cincin].item
      if tekan(174) then sel[cincin] = (sel[cincin] - 2) % n + 1 end
      if tekan(175) then sel[cincin] = sel[cincin] % n + 1 end
      if nc > 1 then
        if tekan(172) then cincin = 2 elseif tekan(173) then cincin = 1 end
      end
      if sel[cincin] > #m.ring[cincin].item then sel[cincin] = 1 end
      gambarRoda(m, cincin, sel)

      if GetGameTimer() - mulai > GRACE_MS then
        if tekan(TOMBOL_STOP) and emoteAktif then hentikanEmote(); suara() end
        if tekanR3() then terbuka = false
        elseif tekan(TOMBOL_BATAL) then
          suara()
          if #tumpuk > 1 then tumpuk[#tumpuk] = nil; reset() else terbuka = false end
        elseif tekan(TOMBOL_PILIH) then
          local it = m.ring[cincin].item[sel[cincin]]
          suara()
          if it.sub then
            tumpuk[#tumpuk + 1] = it.sub; reset()
          elseif it.kembali then
            if #tumpuk > 1 then tumpuk[#tumpuk] = nil; reset() else terbuka = false end
          elseif it.aksi then
            pilihan = it.aksi
            terbuka = false
          end
        end
      end
    end
    if sekarat() or not aktif() or ya(N.IS_PAUSE_MENU_ACTIVE()) then terbuka = false; pilihan = nil end
  end
  terbuka = false
  if pilihan then pcall(pilihan) end      -- setelah roda tertutup supaya aksi lain (mis. inventory) boleh terbuka
end

---------------------------------------------------------------- pemicu: R3
local function bisaBuka()
  if sekarat() or kartuAktif then return false end
  if BENSIN and BENSIN.terbuka() then return false end
  if ya(N.IS_PAUSE_MENU_ACTIVE()) then return false end
  for _, m in ipairs({ { RADIO or {}, "terbuka" }, { INVENTORY, "terbuka" }, { JISUNG_ADMIN, "terbuka" }, { OBROLAN, "sibuk" }, { BANK, "terbuka" }, { BOOMBOX or {}, "terbuka" },
                       { VEHICLESHOP, "terbuka" }, { GARASI, "terbuka" }, { BARBERSHOP, "terbuka" }, { JOB, "menuTerbuka" } }) do
    local t = m[1]
    if t and t[m[2]] and t[m[2]]() then return false end
  end
  if JOB and JOB.diborgol and JOB.diborgol() then return false end
  return true
end

CreateThread(function()
  while true do
    if aktif() then
      -- R3 bawaan game (lihat ke belakang) dimatikan supaya kamera tidak ikut berputar saat menu dibuka
      for _, c in ipairs(TOMBOL_R3) do N.DISABLE_CONTROL_ACTION(0, c, true) end
      if not terbuka and bisaBuka() and tekanR3() then
        local _, dalam = disini()
        local ok, err = pcall(bukaRoda, dalam and "kendaraan" or "utama")
        if not ok then terbuka = false; log("roleplay: error roda menu: " .. tostring(err)) end
      end
    else
      terbuka = false
      if emoteAktif then akhiriEmote() end
    end
    Wait(0)
  end
end)
