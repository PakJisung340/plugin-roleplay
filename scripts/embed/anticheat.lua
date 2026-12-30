-- anticheat.lua: teleport / spawn kendaraan DI LUAR plugin (mod menu lain) dilaporkan ke relay (paket "q") -> banned.
-- Semua teleport dan spawn plugin (termasuk menu jisung admin) lewat tabel Native, jadi otomatis dianggap sah.
-- Dimuat tepat setelah roleplay.lua.
local N = Native

local AMAN_MS   = 30000   -- baru masuk roleplay: belum diperiksa
local TANDA_MS  = 3000    -- sesudah teleport sah, lompatan posisi diabaikan selama ini
local JARAK_TP  = 60.0    -- meter; ditambah LAJU_MAKS x selang waktu
local LAJU_MAKS = 250.0   -- m/detik (di atas kendaraan tercepat)
local SPAWN_MS  = 3000    -- menyetir kendaraan yang bukan buatan plugin selama ini = hasil spawn

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local sahSampai = 0

local function milikku(e)
  local me = N.PLAYER_PED_ID()
  if e == me then return true end
  return ya(N.IS_PED_IN_ANY_VEHICLE(me, false)) and N.GET_VEHICLE_PED_IS_IN(me, false) == e
end

local function sah() sahSampai = GetGameTimer() + TANDA_MS end

for _, nama in ipairs({ "SET_ENTITY_COORDS", "SET_ENTITY_COORDS_NO_OFFSET", "SET_PED_INTO_VEHICLE" }) do
  local asli = N[nama]
  N[nama] = function(e, ...)
    if milikku(e) then sah() end
    return asli(e, ...)
  end
end
local hidupkan = N.NETWORK_RESURRECT_LOCAL_PLAYER
N.NETWORK_RESURRECT_LOCAL_PLAYER = function(...) sah(); return hidupkan(...) end

CreateThread(function()
  local mulai, x0, y0, z0, t0, liar, liarAt, dilapor
  local bawaan = {}                      -- kendaraan yang sudah kunaiki sebelum pemeriksaan dimulai
  while true do
    if ROLEPLAY and ROLEPLAY.aktif() and ROLEPLAY.kirimCurang then
      local now, me = GetGameTimer(), N.PLAYER_PED_ID()
      mulai = mulai or now
      local x, y, z = N.GET_ENTITY_COORDS(me, true)
      local v = ya(N.IS_PED_IN_ANY_VEHICLE(me, false)) and N.GET_VEHICLE_PED_IS_IN(me, false) or nil
      if ya(N.IS_ENTITY_DEAD(me)) then sah() end              -- mati / respawn bawaan game
      if now - mulai < AMAN_MS then
        if v then bawaan[v] = true end
      else
        -- teleport: lompatan jauh dalam waktu singkat (jeda panjang = game pause / loading: tidak dinilai)
        if x0 and now - t0 < 1000 and now > sahSampai and not ya(N.IS_ENTITY_ATTACHED(me)) then
          local d = math.sqrt((x - x0) ^ 2 + (y - y0) ^ 2 + (z - z0) ^ 2)
          if d > JARAK_TP + LAJU_MAKS * (now - t0) / 1000.0 then dilapor = "tp " .. math.floor(d) end
        end
        -- spawn: jadi sopir kendaraan yang tidak pernah dibuat plugin
        local asing = v and not bawaan[v] and N.GET_PED_IN_VEHICLE_SEAT(v, -1) == me
                      and (KENDARAAN_PLUGIN or {})[v] ~= N.GET_ENTITY_MODEL(v)
                      and not (DUNIA and DUNIA.tercatat and DUNIA.tercatat(v))   -- mobil dunia yang tercatat bukan spawn mod menu
        if not asing then liar = nil
        elseif liar ~= v then liar, liarAt = v, now
        elseif now - liarAt >= SPAWN_MS then dilapor = "spawn " .. ((math.tointeger(N.GET_ENTITY_MODEL(v)) or 0) & 0xFFFFFFFF) end
        if dilapor then ROLEPLAY.kirimCurang(dilapor) end     -- diulang sampai dikeluarkan (UDP bisa hilang)
      end
      x0, y0, z0, t0 = x, y, z, now
    else
      mulai, x0, liar, dilapor, bawaan = nil, nil, nil, nil, {}
    end
    Wait(200)
  end
end)
