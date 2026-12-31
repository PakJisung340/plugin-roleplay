-- ikon_sprite.lua: gambar ikon item dan ikon menu sebagai TEXTURE (DRAW_SPRITE) dari paket DLC, bukan mosaik kotak (DRAW_RECT).
-- Texture dictionary:  ikon_item (inventory.lua)  dan  ikon_menu (lucky_menu.lua), dibuat dengan tools/buat_tekstur_ikon.py
-- lalu dimasukkan ke unduhan/kartu/dlc.rpf (satu folder stream dengan kartu_id.otd). Sprite tidak memakan jatah ~400 DRAW_RECT per frame.
-- Selama dictionary belum termuat (DLC belum terunduh / belum game dijalankan ulang) gambar() mengembalikan false dan pemanggil
-- memakai kotak warna yang lama (ikon_item.lua / ikon_menu.lua), jadi pemain tanpa DLC tidak melihat perubahan.
--
-- Nama texture = kunci di IKON_ITEM / IKON_MENU; tanda "-" diganti "_" (kanan-depan -> kanan_depan).
-- Ikon tambahan yang tidak ada di IKON_ITEM / IKON_MENU: isi IKON_SPRITE.EKSTRA.item["nama"] = true (atau .menu).

local N = Native

IKON_SPRITE = { EKSTRA = { item = {}, menu = {} } }

-- Nama texture di ikon_item.otd = nama file asli (alive_chicken, bread, cash, ...), bukan kode item. Tabel ini menerjemahkan kode -> nama texture.
-- Kode yang tidak ada di sini memakai kodenya sendiri sebagai nama texture (burger, soda, WEAPON_PISTOL, ...).
IKON_SPRITE.NAMA = {
  air = "water", airmurni = "purifiedwater", alatbody = "carotool", alathacking = "hackingdevice",
  alatperbaikan = "fixtool", anggur = "wine", anggurmerah = "vine", anggurtandan = "grapperaisin",
  ayamhidup = "alive_chicken", ayamkemas = "packaged_chicken", ayampotong = "slaughtered_chicken", bacon = "vitela",
  baconbakar = "vitelaass", bahantahu = "bahan_tahu", baja = "steel", ban = "opona",
  barangberharga = "valuablegoods", batangbaja = "steel_bar", batangtembaga = "copper_bar", batu = "stone",
  batucuci = "washed_stone", baut = "sruby", bensin = "essence", berlian = "diamond",
  berlianmentah = "rough_diamond", besi = "iron", besitua = "scrap", bijihemas = "gold_nugget",
  bijihmentah = "raw_ore", bijihtembaga = "copper_nugget", bijikopi = "biji_kopi", bor = "drill",
  borgol = "handcuff", botol = "bottle", bubuk = "poudre", bubukcoklat = "bubuk_coklat",
  bukucatatan = "notepad", bulurusa = "deerfur", cabai = "cabe", cacing = "lbait",
  cerutu = "cigar", chiphitam = "black_chip", chiptuner = "tunerchip", cincin = "ring",
  cookedmeat = "cookedMeat", daging = "meat", dagingayam = "viandepoulet", daginggiling = "viande",
  daunkoka = "coca_leaf", daunteh = "daun_teh", dauntembakau = "feuilletabac", dietrich = "lockpick",
  emas = "gold", emasbatang = "goldbar", emasmentah = "rawgold", emberpasir = "sable",
  es = "ice", esbatu = "glacon", esteh = "icetea", flashdisk = "pendrive",
  ganjakantong = "weed_pooch", garamkasar = "bgaram", gelas = "glass", ginseng = "gingseng",
  gipskaki = "legbrace", gipsleher = "neckbrace", gorillapak = "gorilla_pack", grandcru = "grand_cru",
  gulatebu = "sucrecanne", guntingbaja = "heavycutters", gurita = "polvo", hiu = "shark",
  ikan = "fish", ikankecil = "lfish", ikanputih = "whitefish", jahe = "ginger",
  jamrolex = "rolex", jamurajaib = "magic_mushroom", jamurkantong = "magic_mushroom_pooch", jeriken = "jerrycan", drigen = "jerrycan",
  jeruk = "orange", jus = "juice", kabelpendek = "shortcable", kacamatahitam = "sunglasses",
  kacang = "bolcacahuetes", kain = "fabric", kainkayu = "wood_rag", kainlap = "rag",
  kaleng = "can", kalengsusu = "milk_can", kalungemas = "goldchain", kamerapengawas = "jamcam",
  kantongkertas = "paper_bag", kantonguang = "sacbillets", karat = "ironoxide", karet = "rubber",
  kartuakses = "keycard", kartuamankan = "secure_card", kartuchip = "chipcard", kartugosok = "scratchoff",
  kartuidentitas = "idcard", kartukredit = "credit", kartumedis = "medical_card", kartururusak = "brokencard",
  kartusim = "sim", kawat = "wire", kayu = "wood", kayugelondong = "bois",
  kayuolahan = "pro_wood", kayupotong = "cutted_wood", kepitinggoreng = "crab_fried", kerang = "shell",
  kertas = "papers", kertasrokok = "rolling_paper", ketamin = "ketamine", kismis = "raisin",
  kitbody = "carokit", kitkendaraan = "promag", kitperbaikan = "fixkit", kitservis = "repairkit",
  kokainbata = "cocainebrick", kokainkantong = "coke_pooch", kontrak = "contract", korek = "lighter",
  kotak = "box", kotakp3k = "firstaidkit", kulit = "leather", kulitboarbad = "leather_boar_bad",
  kulitboargood = "leather_boar_good", kulitboarperfect = "leather_boar_perfect", kulitcormorantbad = "leather_cormorant_bad", kulitcormorantgood = "leather_cormorant_good",
  kulitcormorantperfect = "leather_cormorant_perfect", kulitcoyotebad = "leather_coyote_bad", kulitcoyotegood = "leather_coyote_good", kulitcoyoteperfect = "leather_coyote_perfect",
  kulitdeerbad = "leather_deer_bad", kulitdeergood = "leather_deer_good", kulitdeerperfect = "leather_deer_perfect", kulitmlionbad = "leather_mlion_bad",
  kulitmliongood = "leather_mlion_good", kulitmlionperfect = "leather_mlion_perfect", kulitrabbitbad = "leather_rabbit_bad", kulitrabbitgood = "leather_rabbit_good",
  kulitrabbitperfect = "leather_rabbit_perfect", kulitsenjata = "leather_gun", kunci = "key", kunciborgol = "handcuffs_key",
  kuncikunci = "keys", kuncinggris = "wrench", kuncirumah = "keyhouse", kura = "turtle",
  kursicamo = "pladchair", kursilipat = "greenchair", laptophacker = "laptop_hacker", laptophacking = "hackinglaptop",
  laptoprusak = "brokenlaptop", laptoptuner = "tunerlaptop", laras = "gunbarrel", layar = "screen",
  lele = "catfish", lencana = "badge", lisensi = "license", lisensia = "license_card_A",
  lisensib = "license_card_B", lisensibrankas = "licence_vault", lisensic = "license_card_C", lisensidokter = "license_doctor",
  logam = "metal", lokalisator = "lokalizator", lsdkantong = "lsd_pooch", lycheetea = "lycheeocha",
  magazen = "clip", marlboro = "marlboromerah", maskeroksigen = "oxygen_mask", maskerselam = "mask_swim",
  matabor = "drill_bit", mawar = "rose", mentega = "manteiga", mesinlas = "welding_machine",
  methbiru = "jammeth", methkantong = "meth_pooch", mint = "menthe", minyak = "petrol",
  minyaksuling = "petrol_raffin", morfin = "morphine", nitrooksida = "nitrousoxide", nugget = "paquetnuggets",
  opiumkantong = "opium_pooch", optik = "viseur", p3k = "firstaid", pakaian = "clothe",
  pancing = "fishingrod", panggangan = "grill", papan = "packaged_plank", papanmentah = "planche",
  parasut = "parachute", pasir = "sand", payung = "umbrella", pegas = "spring",
  pelacak = "tracker", pelatuk = "guntrigger", peluru = "ammo", peluruburu = "ammo_hunt",
  pelurupistol = "ammo_pistol", pelurupython = "ammo_phyton", pelururifle = "ammo_rifle", pelurushotgun = "np_shotgun-ammo",
  pelurusmg = "ammo_smg", pelurusniper = "ammo_snp", penutupmata = "blindfold", perban = "bandage",
  perhiasan = "jewels", pil = "pills", plastik = "plastic", platpalsu = "fakeplates",
  ponsel = "phone", ponselrusak = "brokenphone", popor = "gunstock", prosesorrusak = "brokenproc",
  proteinshake = "protein_shake", radiobesar = "highradio", rangka = "gunframe", rempah = "spice",
  rokok = "cigarett", rompi = "armor", rompiberat = "HeavyArmor", rongsokan = "ferraille",
  roti = "bread", rum = "rhum", rumcola = "rhumcoca", rumput = "grass",
  rumputpak = "grass_pack", sabupak = "sabu_pack", sampah = "wetshit", sekop = "pelle",
  sekopkecil = "truele", selongsong = "bullet", senter = "flashlight", serbukkopi = "serbuk_kopi",
  shisha = "hookah", sirup = "sirop", surat = "letter", susu = "milk",
  tabunggas = "gazbottle", tabungnitro = "nitrocannister", tahubulat = "tahu_bulat", tali = "rope",
  tanah = "terre", tanahliat = "clay", tanduk = "deer_horn", tastaktis = "sactactique",
  tehkantong = "teh_kantong", telur = "egg", tembaga = "copper", tembakaukering = "tabacsec",
  tempatsampah = "poubelle", tentakel = "polvogre", teropong = "binoculars", tiketdiskon = "ticket_reduc",
  tiketlotre = "lotteryticket", timbangan = "hqscale", tomat = "tomate", topengpesta = "littlepricks1",
  topi = "hat", tumpukanban = "opony", tumpukankertas = "packofpapers", uang = "cash",
  uanghitam = "black_money", umpan = "bait", umpanhewan = "animal_bait", umpanikan = "fishbait",
  umpankura = "turtlebait", vape = "vapepen", velg = "highrim", whiskycola = "whiskycoca",
  wol = "wool",
}

-- Ikan dan petasan yang texture-nya belum ada di ikon_item.otd: digambar dengan kotak warna (ikon_item.lua).
-- Setelah DDS-nya dimasukkan ke DLC, kosongkan tabel ini. (lele memakai texture "catfish" yang sudah ada.)
IKON_SPRITE.KOTAK = {
  kembangapi1 = true, kembangapi2 = true, kembangapi3 = true,   -- petasan
  mujair = true,
  nila = true,
  kembung = true,
  bandeng = true,
  ikanmas = true,
  patin = true,
  tongkol = true,
  pompano = true,
  gurame = true,
  tenggiri = true,
  kakapmerah = true,
  kerapu = true,
}

-- ar = lebar : tinggi texture (item 256x128 = 2, menu 128x128 = 1; harus sama dengan tools/buat_tekstur_ikon.py)
local JENIS = {
  item = { dict = "ikon_item", ar = 2.0, tabel = function() return IKON_ITEM end },
  menu = { dict = "ikon_menu", ar = 1.0, tabel = function() return IKON_MENU end },
}
local st = { item = { tCek = -10000, tMinta = -10000, versi = -1 }, menu = { tCek = -10000, tMinta = -10000, versi = -1 } }

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end

-- true kalau dictionary sudah termuat. Tidak pernah menunggu (aman dipanggil tiap frame): minta tiap 3 detik / saat ada paket DLC baru,
-- cek hasilnya paling sering tiap 250 ms.
function IKON_SPRITE.siap(jenis)
  local j, s = JENIS[jenis], st[jenis]
  if not j then return false end
  local now = GetGameTimer()
  if s.siap then
    -- dictionary bisa dibuang game dari memori streaming (mis. lama di kota): DRAW_SPRITE lalu menggambar kotak putih.
    -- Jadi jangan percaya cache selamanya: cek ulang tiap 100 ms, dan minta lagi tiap 5 detik supaya tetap dipertahankan.
    if now - (s.tVerif or 0) < 100 then return true end
    s.tVerif = now
    if ya(N.HAS_STREAMED_TEXTURE_DICT_LOADED(j.dict)) then
      return true
    end
    s.siap = false                                  -- hilang: pakai kotak warna lama sampai termuat lagi
    s.tMinta = now
    N.REQUEST_STREAMED_TEXTURE_DICT(j.dict, false)
    return false
  end
  if now - s.tCek < 250 then return false end
  s.tCek = now
  local vd = UNDUH_DLC and UNDUH_DLC.versi or 0
  if now - s.tMinta >= 3000 or vd ~= s.versi then
    s.tMinta, s.versi = now, vd
    N.REQUEST_STREAMED_TEXTURE_DICT(j.dict, false)
  end
  if ya(N.HAS_STREAMED_TEXTURE_DICT_LOADED(j.dict)) then s.siap = true; s.pernah = true; s.tVerif = now end
  return s.siap == true
end

-- Gambar ikon di tengah (cx, cy), muat di dalam kotak kw x kh (satuan layar), rasio texture dipertahankan.
-- aspect = lebar/tinggi layar. Return true kalau sprite tergambar; false = pakai gambar lama.
function IKON_SPRITE.gambar(jenis, nama, cx, cy, kw, kh, aspect)
  local j = JENIS[jenis]
  if not j or not nama then return false end
  if jenis == "item" and IKON_SPRITE.KOTAK[nama] then return false end
  local tabel = j.tabel()
  local tex = (jenis == "item") and IKON_SPRITE.NAMA[nama] or nil           -- nama texture asli di .otd (lihat IKON_SPRITE.NAMA)
  if not (tex or (tabel and tabel[nama]) or IKON_SPRITE.EKSTRA[jenis][nama]) then return false end
  if not IKON_SPRITE.siap(jenis) then return false end
  local tinggi = math.min(kh, kw * aspect / j.ar)
  local lebar = tinggi * j.ar / aspect
  N.DRAW_SPRITE(j.dict, tex or (tostring(nama):gsub("%-", "_")), cx, cy, lebar, tinggi, 0.0, 255, 255, 255, 255)
  return true
end

-- Penjaga: begitu dictionary pernah termuat, minta lagi tiap 1 detik selama game berjalan, supaya game tidak membuangnya
-- dari memori streaming saat lama di server (penyebab ikon inventory / menu jadi kotak putih).
CreateThread(function()
  while true do
    Wait(1000)
    for jenis, j in pairs(JENIS) do
      if st[jenis].pernah then N.REQUEST_STREAMED_TEXTURE_DICT(j.dict, false) end
    end
  end
end)
