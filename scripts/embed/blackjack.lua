-- blackjack.lua: meja blackjack di Diamond Casino. Kartu dan hasil ditentukan relay (blackjack_server.py), paket "K".

local N = Native

local MEJA = { { x = 1129.406, y = 262.358, z = -51.04 }, { x = 1145.329, y = 248.068, z = -51.04 } }
local TARUHAN = { 100, 500, 1000, 5000, 10000, 50000 }

BLACKJACK = {}
local duduk            -- nomor meja tempatku duduk
local data             -- keadaan meja terakhir dari relay
local dataAt, kirimAt, pilih, minta = 0, 0, 1, nil
local buku = {}        -- ronde -> { potong, bayar }: tiap ronde dipotong dan dibayar tepat satu kali

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function kirim(cmd) ROLEPLAY.kirimBJ(duduk .. " " .. cmd) end

local function pecah(s, sep)
  local t = {}
  for v in (s .. sep):gmatch("([^" .. sep .. "]*)%" .. sep) do t[#t + 1] = v end
  return t
end
local function angka(s)
  local t = {}
  for v in s:gmatch("%d+") do t[#t + 1] = math.tointeger(tonumber(v)) end
  return t
end

local NAMA = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
local JENIS = { "Sekop", "Hati", "Wajik", "Keriting" }
local function teksKartu(k)
  local t, total, as = {}, 0, 0
  for _, c in ipairs(k) do
    if c == 0 then t[#t + 1] = "??"
    else
      local r = (c - 1) % 13 + 1
      t[#t + 1] = NAMA[r] .. " " .. JENIS[(c - 1) // 13 + 1]
      total = total + (r == 1 and 11 or math.min(r, 10))
      if r == 1 then as = as + 1 end
    end
  end
  while total > 21 and as > 0 do total, as = total - 10, as - 1 end
  return table.concat(t, ", ") .. (total > 0 and ("  = " .. total) or "")
end

function BLACKJACK.terima(isi)
  local f = pecah(isi, "|")
  if #f < 10 or tonumber(f[1]) ~= duduk then return end
  local d = { ronde = f[2], fase = f[3], sisa = tonumber(f[4]) or 0, giliran = tonumber(f[5]) or 0,
              bandar = angka(f[6]), kursi = {} }
  local aku = ROLEPLAY.id()
  for i = 1, 4 do
    local p = pecah(f[6 + i], ":")
    if #p >= 5 then
      d.kursi[i] = { id = p[1], bet = math.tointeger(tonumber(p[2])) or 0, bayar = math.tointeger(tonumber(p[3])) or -1,
                     kartu = angka(p[4]), nama = p[5] }
      if p[1] == aku then d.aku = i end
    end
  end
  data, dataAt = d, GetGameTimer()
  local s = d.aku and d.kursi[d.aku]
  if not s or s.bet <= 0 then return end
  local b = buku[d.ronde] or {}
  buku[d.ronde] = b
  if not b.potong then b.potong = true; JOB.kurangUang(s.bet) end
  if s.bayar >= 0 and not b.bayar then
    b.bayar = true
    if s.bayar > 0 then JOB.tambahUang(s.bayar) end
    native.notify(s.bayar > s.bet and ("Blackjack: menang +$" .. (s.bayar - s.bet))
      or s.bayar == s.bet and "Blackjack: seri, taruhan kembali" or ("Blackjack: kalah -$" .. s.bet))
  end
end

local function teks(s, x, y, skala, r, g, b)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(0.0, skala)
  N.SET_TEXT_COLOUR(r or 255, g or 255, b or 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function berdiri()
  kirim("keluar"); kirim("keluar")
  N.FREEZE_ENTITY_POSITION(N.PLAYER_PED_ID(), false)
  duduk, data, minta = nil, nil, nil
end

local function main(now)
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  local s = data and data.aku and data.kursi[data.aku]
  -- detak (menjaga kursi) + ulangi permintaan sampai relay menerimanya (UDP bisa hilang)
  if now >= kirimAt then
    kirimAt = now + 700
    kirim("duduk")
    if minta and data and data.ronde == minta.ronde then kirim(minta.cmd) end
  end
  N.DRAW_RECT(0.5, 0.29, 0.56, 0.44, 0, 60, 30, 220)
  teks("BLACKJACK - MEJA " .. duduk, 0.5, 0.08, 0.6, 255, 210, 80)
  if not data or now - dataAt > 4000 then
    teks("Menunggu server... (O berdiri)", 0.5, 0.2, 0.4)
    if tekan(202) then berdiri() end
    return
  end
  teks("Bandar: " .. teksKartu(data.bandar), 0.5, 0.14, 0.42)
  for i = 1, 4 do
    local k = data.kursi[i]
    if k then
      local baris = k.nama .. "  $" .. k.bet .. "  " .. teksKartu(k.kartu)
      teks((data.giliran == i and "> " or "") .. baris, 0.5, 0.17 + i * 0.045, 0.38, 255, 255, data.aku == i and 120 or 255)
    end
  end
  local bantu, bisaKeluar = "Menunggu ronde berikutnya", not s or s.bet == 0 or data.fase == "hasil"
  if not s then bantu = "Meja penuh"
  elseif data.fase == "taruhan" and s.bet == 0 then
    if tekan(174) then pilih = math.max(1, pilih - 1) end
    if tekan(175) then pilih = math.min(#TARUHAN, pilih + 1) end
    local n = TARUHAN[pilih]
    bantu = "Taruhan $" .. n .. "   Kiri/Kanan ubah   X pasang   (" .. data.sisa .. ")"
    if tekan(201) then
      if JOB.uang() < n then native.notify("uang tidak cukup")
      else minta = { ronde = data.ronde, cmd = "taruh " .. n }; kirim(minta.cmd) end
    end
  elseif data.fase == "main" and data.giliran == data.aku then
    bantu = "Giliranmu: X = Hit (tambah)   KOTAK = Stand (cukup)   (" .. data.sisa .. ")"
    local cmd = tekan(201) and ("hit " .. #s.kartu) or tekan(203) and "stand"
    if cmd then minta = { ronde = data.ronde, cmd = cmd }; kirim(cmd) end
  elseif data.fase == "hasil" then bantu = "Ronde selesai"
  end
  teks(bantu .. (bisaKeluar and "   O berdiri" or ""), 0.5, 0.45, 0.36, 200, 255, 200)
  if bisaKeluar and tekan(202) then berdiri() end
end

CreateThread(function()
  while true do
    local tunggu = 500
    if ROLEPLAY and ROLEPLAY.aktif and ROLEPLAY.aktif() and JOB then
      local ped = N.PLAYER_PED_ID()
      if duduk then
        tunggu = 0
        if ya(N.IS_ENTITY_DEAD(ped)) then berdiri() else main(GetGameTimer()) end
      else
        local x, y, z = N.GET_ENTITY_COORDS(ped, true)
        for i, m in ipairs(MEJA) do
          if (x - m.x) ^ 2 + (y - m.y) ^ 2 < 400.0 and math.abs(z - m.z) < 5.0 then
            tunggu = 0
            N.DRAW_MARKER(1, m.x, m.y, m.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 2.6, 2.6, 0.4, 60, 200, 90, 90,
              false, false, 2, false, nil, nil, false)
            if (x - m.x) ^ 2 + (y - m.y) ^ 2 < 4.0 then
              teks("D-pad KANAN: main blackjack", 0.5, 0.85, 0.45)
              if tekan(175) or ya(N.IS_CONTROL_JUST_PRESSED(0, 175)) then
                duduk, data, minta, dataAt, kirimAt = i, nil, nil, 0, 0
                N.FREEZE_ENTITY_POSITION(ped, true)
              end
            end
          end
        end
      end
    elseif duduk then duduk, data = nil, nil
    end
    Wait(tunggu)
  end
end)
