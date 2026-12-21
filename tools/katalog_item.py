# Katalog item tambahan (sumber tunggal). Dipakai tools/tambah_item.py untuk membuat:
#   scripts/embed/item_tambahan.lua, assets/items/<kode>.png, blok BERAT_ITEM di relay.py, tools/kode_item_baru.txt
# Format baris: file|kode|Nama|berat kg|jenis|lapar|haus
#   file  = nama PNG di items/ tanpa ekstensi (kosong = sama dengan kode)
#   kode  = huruf kecil / angka saja (dipakai baris "inv_<kode>" di database PC)
#   jenis = m makanan | n minuman | b barang (tidak bisa dipakai) | x hanya ikon untuk kode yang sudah ada
KATALOG = """
# --- ikon untuk bahan kerja yang sudah ada di inventory.lua
alive_chicken|ayamhidup|||x
slaughtered_chicken|ayampotong|||x
packaged_chicken|ayamkemas|||x
wood|kayu|||x
cutted_wood|kayupotong|||x
packaged_plank|papan|||x
fish|ikan|||x
stone|batu|||x
washed_stone|batucuci|||x
copper|tembaga|||x
iron|besi|||x
gold|emas|||x
diamond|berlian|||x
petrol|minyak|||x
petrol_raffin|minyaksuling|||x
essence|bensin|||x
wool|wol|||x
fabric|kain|||x
clothe|pakaian|||x
# --- makanan
bubur||Bubur|0.4|m|35|0
donut||Donat|0.2|m|25|0
cupcake||Cupcake|0.2|m|25|0
pie||Pie|0.4|m|35|0
pizza||Pizza|0.6|m|55|0
hotdog||Hotdog|0.4|m|40|0
hamburger||Hamburger|0.8|m|55|0
veganburger||Burger Vegan|0.7|m|50|0
heartstopper||Burger Heartstopper|0.9|m|65|0
taco||Taco|0.4|m|35|0
sandwich||Sandwich|0.4|m|35|0
nasi||Nasi|0.4|m|30|0
nasgor||Nasi Goreng|0.4|m|45|0
nasipadang||Nasi Padang|0.5|m|55|0
nasbung||Nasi Bungkus|0.4|m|40|0
nasib||Nasi Bungkus Kertas|0.4|m|40|0
miegoreng||Mie Goreng|0.4|m|45|0
noodles||Mi Instan|0.3|m|35|0
siomay||Siomay|0.3|m|30|0
tahu_bulat|tahubulat|Tahu Bulat|0.2|m|20|0
chickenteriyaki||Ayam Teriyaki|0.5|m|50|0
crab_fried|kepitinggoreng|Kepiting Goreng|0.4|m|45|0
sushi||Sushi|0.3|m|35|0
megasushi||Mega Sushi|0.6|m|55|0
royalesushi||Royal Sushi|0.6|m|60|0
crownbento||Crown Bento|0.6|m|60|0
cookedMeat|cookedmeat|Daging Matang|0.4|m|40|0
chocolate||Cokelat|0.1|m|10|0
marabou||Cokelat Batang|0.1|m|12|0
chips||Keripik|0.1|m|10|0
bolcacahuetes|kacang|Kacang|0.2|m|10|0
pistachio||Pistachio|0.1|m|10|0
queijo||Keju|0.2|m|10|0
picnic||Paket Piknik|0.8|m|50|0
sportlunch||Makan Siang Olahraga|0.5|m|45|0
esbuah||Es Buah|0.3|m|20|10
glida||Es Krim|0.2|m|15|5
egg|telur|Telur|0.1|m|8|0
paquetnuggets|nugget|Paket Nugget|0.4|m|40|0
saucisson||Sosis Kering|0.2|m|20|0
# --- minuman
beer||Bir|0.5|n|0|15
bluemocktail||Blue Mocktail|0.3|n|0|25
blueparadisecocktail||Blue Paradise|0.3|n|0|25
cocktail||Koktail|0.3|n|0|20
redgingercocktail||Red Ginger Cocktail|0.3|n|0|25
boba||Boba|0.4|n|5|30
cocacola||Coca-Cola|0.4|n|0|30
cola||Cola|0.4|n|0|30
fanta||Fanta|0.4|n|0|30
sprite||Sprite|0.4|n|0|30
mizone||Mizone|0.5|n|0|35
gatorade||Gatorade|0.5|n|0|35
powerade||Powerade|0.5|n|0|35
energidrink||Energy Drink|0.3|n|0|20
monster||Monster Energy|0.4|n|0|25
redbull||Red Bull|0.3|n|0|25
powerrun||Power Run|0.3|n|0|25
gintonic||Gin Tonic|0.3|n|0|20
martini||Martini|0.3|n|0|15
rhum|rum|Rum|0.5|n|0|15
rhumcoca|rumcola|Rum Cola|0.4|n|0|20
tequila||Tequila|0.5|n|0|15
vodka||Vodka|0.5|n|0|15
vodkaenergy||Vodka Energi|0.4|n|0|20
whisky||Whisky|0.5|n|0|15
whiskycoca|whiskycola|Whisky Cola|0.4|n|0|20
wine|anggur|Anggur|0.5|n|0|15
vine|anggurmerah|Anggur Merah|0.5|n|0|15
grand_cru|grandcru|Grand Cru|0.5|n|0|15
lemonade||Lemonade|0.4|n|0|30
icetea|esteh|Es Teh|0.4|n|0|30
juice|jus|Jus|0.4|n|0|30
orangina||Orangina|0.4|n|0|30
milk|susu|Susu|0.4|n|10|25
kopi||Kopi|0.2|n|0|20
teh||Teh|0.3|n|0|25
tehkotak||Teh Kotak|0.3|n|0|30
yakult||Yakult|0.2|n|0|20
jamu||Jamu|0.3|n|0|20
lycheeocha|lycheetea|Lychee Tea|0.4|n|0|30
protein_shake|proteinshake|Protein Shake|0.4|n|15|15
purifiedwater|airmurni|Air Murni|0.5|n|0|40
marimas||Marimas|0.1|n|0|20
madu||Madu|0.3|m|10|0
orange|jeruk|Jeruk|0.2|n|10|10
# --- obat dan medis (belum ada efek, tidak bisa dipakai)
antibiotik||Antibiotik|0.05|b|0|0
bandage|perban|Perban|0.1|b|0|0
firstaid|p3k|P3K|0.5|b|0|0
firstaidkit|kotakp3k|Kotak P3K|0.8|b|0|0
medikit||Medikit|0.8|b|0|0
medkit||Medkit|0.8|b|0|0
morphine|morfin|Morfin|0.05|b|0|0
panadol||Panadol|0.05|b|0|0
paracetamol||Paracetamol|0.05|b|0|0
pills|pil|Pil|0.05|b|0|0
vitaminc||Vitamin C|0.05|b|0|0
oxy||Oxy|0.05|b|0|0
vicodin||Vicodin|0.05|b|0|0
staminas||Ramuan Stamina|0.1|b|0|0
legbrace|gipskaki|Gips Kaki|0.5|b|0|0
neckbrace|gipsleher|Gips Leher|0.4|b|0|0
# --- peluru dan perlengkapan
ammo|peluru|Peluru|0.02|b|0|0
ammo_hunt|peluruburu|Peluru Berburu|0.02|b|0|0
ammo_pistol|pelurupistol|Peluru Pistol|0.02|b|0|0
ammo_rifle|pelururifle|Peluru Rifle|0.03|b|0|0
ammo_smg|pelurusmg|Peluru SMG|0.02|b|0|0
ammo_snp|pelurusniper|Peluru Sniper|0.04|b|0|0
ammo_phyton|pelurupython|Peluru Python|0.03|b|0|0
np_shotgun-ammo|pelurushotgun|Peluru Shotgun|0.04|b|0|0
bullet|selongsong|Selongsong Peluru|0.01|b|0|0
clip|magazen|Magazen|0.2|b|0|0
armor|rompi|Rompi Anti Peluru|2.0|b|0|0
HeavyArmor|rompiberat|Rompi Berat|3.0|b|0|0
gunbarrel|laras|Laras Senjata|0.8|b|0|0
gunframe|rangka|Rangka Senjata|0.8|b|0|0
gunstock|popor|Popor Senjata|0.6|b|0|0
guntrigger|pelatuk|Pelatuk Senjata|0.1|b|0|0
grip||Grip Senjata|0.2|b|0|0
viseur|optik|Optik Senjata|0.3|b|0|0
sactactique|tastaktis|Tas Taktis|1.0|b|0|0
handcuff|borgol|Borgol|0.3|b|0|0
handcuffs_key|kunciborgol|Kunci Borgol|0.05|b|0|0
headbag||Kantong Kepala|0.1|b|0|0
blindfold|penutupmata|Penutup Mata|0.05|b|0|0
badge|lencana|Lencana|0.05|b|0|0
heavycutters|guntingbaja|Gunting Baja|0.8|b|0|0
lockpick|dietrich|Kunci Pembobol|0.1|b|0|0
# --- berburu dan memancing
fishingrod|pancing|Pancing|0.5|b|0|0
animal_bait|umpanhewan|Umpan Hewan|0.1|b|0|0
bait|umpan|Umpan|0.1|b|0|0
fishbait|umpanikan|Umpan Ikan|0.1|b|0|0
lbait|cacing|Cacing Umpan|0.05|b|0|0
turtlebait|umpankura|Umpan Kura-kura|0.1|b|0|0
catfish|lele|Ikan Lele|0.4|b|0|0
whitefish|ikanputih|Ikan Putih|0.4|b|0|0
lfish|ikankecil|Ikan Kecil|0.1|b|0|0
shark|hiu|Hiu|2.0|b|0|0
turtle|kura|Kura-kura|1.0|b|0|0
deer_horn|tanduk|Tanduk Rusa|0.5|b|0|0
deerfur|bulurusa|Bulu Rusa|0.3|b|0|0
leather|kulit|Kulit|0.3|b|0|0
leather_gun|kulitsenjata|Kulit Senjata|0.3|b|0|0
meat|daging|Daging Mentah|0.4|b|0|0
viande|daginggiling|Daging Giling|0.4|b|0|0
viandepoulet|dagingayam|Daging Ayam|0.4|b|0|0
vitela|bacon|Bacon|0.2|b|0|0
vitelaass|baconbakar|Bacon Bakar|0.2|b|0|0
# --- bahan dapur dan pertanian
beras||Beras|1.0|b|0|0
garam||Garam|0.1|b|0|0
bgaram|garamkasar|Garam Kasar|0.3|b|0|0
gula||Gula|0.2|b|0|0
sambal||Sambal|0.1|b|0|0
cabe|cabai|Cabai|0.1|b|0|0
tomate|tomat|Tomat|0.1|b|0|0
tebu||Tebu|0.5|b|0|0
padi||Padi|0.5|b|0|0
biji_kopi|bijikopi|Biji Kopi|0.1|b|0|0
serbuk_kopi|serbukkopi|Serbuk Kopi|0.1|b|0|0
bubuk_coklat|bubukcoklat|Bubuk Cokelat|0.1|b|0|0
daun_teh|daunteh|Daun Teh|0.1|b|0|0
teh_kantong|tehkantong|Teh Kantong|0.1|b|0|0
bahan_tahu|bahantahu|Bahan Tahu|0.3|b|0|0
houblon||Hop|0.1|b|0|0
malt||Malt|0.2|b|0|0
raisin|kismis|Kismis|0.1|b|0|0
grapperaisin|anggurtandan|Tandan Anggur|0.3|b|0|0
raspberry||Raspberry|0.1|b|0|0
menthe|mint|Daun Mint|0.05|b|0|0
spice|rempah|Rempah|0.1|b|0|0
ginger|jahe|Jahe|0.1|b|0|0
gingseng|ginseng|Ginseng|0.1|b|0|0
manteiga|mentega|Mentega|0.2|b|0|0
milk_can|kalengsusu|Kaleng Susu|0.5|b|0|0
sirop|sirup|Sirup|0.3|b|0|0
ice|es|Es|0.2|b|0|0
glacon|esbatu|Es Batu|0.2|b|0|0
sucrecanne|gulatebu|Gula Tebu|0.2|b|0|0
# --- bahan dan material
bois|kayugelondong|Kayu Gelondong|0.5|b|0|0
planche|papanmentah|Papan Mentah|0.3|b|0|0
pro_wood|kayuolahan|Kayu Olahan|0.3|b|0|0
clay|tanahliat|Tanah Liat|0.3|b|0|0
sand|pasir|Pasir|0.3|b|0|0
sable|emberpasir|Ember Pasir|0.8|b|0|0
terre|tanah|Tanah|0.5|b|0|0
plastic|plastik|Plastik|0.1|b|0|0
rubber|karet|Karet|0.2|b|0|0
steel|baja|Baja|0.3|b|0|0
steel_bar|batangbaja|Batang Baja|0.5|b|0|0
metal|logam|Logam|0.3|b|0|0
scrap|besitua|Besi Tua|0.3|b|0|0
ferraille|rongsokan|Rongsokan|0.3|b|0|0
ironoxide|karat|Besi Berkarat|0.3|b|0|0
copper_bar|batangtembaga|Batang Tembaga|0.5|b|0|0
copper_nugget|bijihtembaga|Bijih Tembaga|0.2|b|0|0
goldbar|emasbatang|Emas Batangan|1.0|b|0|0
goldchain|kalungemas|Kalung Emas|0.05|b|0|0
gold_nugget|bijihemas|Bijih Emas|0.1|b|0|0
rawgold|emasmentah|Emas Mentah|0.1|b|0|0
raw_ore|bijihmentah|Bijih Mentah|0.3|b|0|0
rough_diamond|berlianmentah|Berlian Mentah|0.02|b|0|0
sruby|baut|Baut|0.05|b|0|0
shell|kerang|Kerang|0.05|b|0|0
spring|pegas|Pegas|0.1|b|0|0
wire|kawat|Kawat|0.1|b|0|0
shortcable|kabelpendek|Kabel Pendek|0.05|b|0|0
rope|tali|Tali|0.3|b|0|0
lithium||Lithium|0.1|b|0|0
rag|kainlap|Kain Lap|0.05|b|0|0
wood_rag|kainkayu|Lap Kayu|0.05|b|0|0
wetshit|sampah|Sampah Basah|0.3|b|0|0
poudre|bubuk|Bubuk|0.1|b|0|0
jerrycan|jeriken|Jeriken|1.0|b|0|0
gazbottle|tabunggas|Tabung Gas|1.5|b|0|0
box|kotak|Kotak|0.5|b|0|0
bottle|botol|Botol|0.1|b|0|0
glass|gelas|Gelas|0.1|b|0|0
can|kaleng|Kaleng|0.1|b|0|0
karung||Karung|0.3|b|0|0
paper_bag|kantongkertas|Kantong Kertas|0.05|b|0|0
poubelle|tempatsampah|Tempat Sampah|2.0|b|0|0
# --- alat dan kendaraan
drill|bor|Bor|1.5|b|0|0
drill_bit|matabor|Mata Bor|0.1|b|0|0
welding_machine|mesinlas|Mesin Las|3.0|b|0|0
wrench|kuncinggris|Kunci Inggris|0.5|b|0|0
pelle|sekop|Sekop|1.0|b|0|0
truele|sekopkecil|Sekop Kecil|0.3|b|0|0
carokit|kitbody|Kit Perbaikan Body|1.0|b|0|0
carotool|alatbody|Alat Body|1.0|b|0|0
fixkit|kitperbaikan|Kit Perbaikan|1.0|b|0|0
fixtool|alatperbaikan|Alat Perbaikan|1.0|b|0|0
repairkit|kitservis|Kit Servis|1.0|b|0|0
fakeplates|platpalsu|Plat Palsu|0.1|b|0|0
opona|ban|Ban|1.5|b|0|0
opony|tumpukanban|Tumpukan Ban|3.0|b|0|0
highrim|velg|Velg|1.5|b|0|0
turbo||Turbo|1.5|b|0|0
nitro||Nitro|0.5|b|0|0
nitrocannister|tabungnitro|Tabung Nitro|1.0|b|0|0
nitrousoxide|nitrooksida|Nitro Oksida|0.5|b|0|0
promag|kitkendaraan|Kit Darurat Kendaraan|0.8|b|0|0
flashlight|senter|Senter|0.3|b|0|0
lighter|korek|Korek Api|0.05|b|0|0
grill|panggangan|Panggangan|3.0|b|0|0
hqscale|timbangan|Timbangan|0.8|b|0|0
# --- elektronik
phone|ponsel|Ponsel|0.2|b|0|0
brokenphone|ponselrusak|Ponsel Rusak|0.2|b|0|0
brokenlaptop|laptoprusak|Laptop Rusak|1.0|b|0|0
brokenproc|prosesorrusak|Prosesor Rusak|0.05|b|0|0
brokencard|kartururusak|Kartu Rusak|0.02|b|0|0
black_chip|chiphitam|Chip Hitam|0.02|b|0|0
chip||Chip|0.02|b|0|0
chipcard|kartuchip|Kartu Chip|0.02|b|0|0
laptop||Laptop|1.0|b|0|0
laptop_hacker|laptophacker|Laptop Hacker|1.0|b|0|0
hackinglaptop|laptophacking|Laptop Hacking|1.0|b|0|0
hackingdevice|alathacking|Alat Hacking|0.3|b|0|0
tunerchip|chiptuner|Chip Tuner|0.1|b|0|0
tunerlaptop|laptoptuner|Laptop Tuner|1.0|b|0|0
tracker|pelacak|Pelacak|0.1|b|0|0
lokalizator|lokalisator|Lokalisator|0.1|b|0|0
jamcam|kamerapengawas|Kamera Pengawas|0.3|b|0|0
pendrive|flashdisk|Flashdisk|0.02|b|0|0
radio||Radio|0.5|b|0|0
hifi||Hi-Fi|2.0|b|0|0
highradio|radiobesar|Radio Besar|1.0|b|0|0
speaker||Speaker|1.0|b|0|0
jbl||JBL|0.8|b|0|0
gameboy||Gameboy|0.3|b|0|0
screen|layar|Layar|1.5|b|0|0
binoculars|teropong|Teropong|0.5|b|0|0
sim|kartusim|Kartu SIM|0.01|b|0|0
# --- dokumen dan kartu
notepad|bukucatatan|Buku Catatan|0.1|b|0|0
papers|kertas|Kertas|0.05|b|0|0
packofpapers|tumpukankertas|Tumpukan Kertas|0.3|b|0|0
letter|surat|Surat|0.02|b|0|0
contract|kontrak|Kontrak|0.02|b|0|0
idcard|kartuidentitas|Kartu Identitas|0.02|b|0|0
license|lisensi|Lisensi|0.02|b|0|0
license_card_A|lisensia|Lisensi A|0.02|b|0|0
license_card_B|lisensib|Lisensi B|0.02|b|0|0
license_card_C|lisensic|Lisensi C|0.02|b|0|0
license_doctor|lisensidokter|Lisensi Dokter|0.02|b|0|0
licence_vault|lisensibrankas|Lisensi Brankas|0.02|b|0|0
medical_card|kartumedis|Kartu Medis|0.02|b|0|0
secure_card|kartuamankan|Kartu Pengaman|0.02|b|0|0
keycard|kartuakses|Kartu Akses|0.02|b|0|0
ticket_reduc|tiketdiskon|Tiket Diskon|0.02|b|0|0
tiketoplas|tiketoplas|Tiket Oplas|0.02|b|0|0
lotteryticket|tiketlotre|Tiket Lotre|0.02|b|0|0
scratchoff|kartugosok|Kartu Gosok|0.02|b|0|0
suratbaliknama|suratbaliknama|Surat Balik Nama|0.02|b|0|0
credit|kartukredit|Kartu Kredit|0.02|b|0|0
key|kunci|Kunci|0.05|b|0|0
keys|kuncikunci|Kunci Kunci|0.1|b|0|0
keyhouse|kuncirumah|Kunci Rumah|0.05|b|0|0
sacbillets|kantonguang|Kantong Uang|0.5|b|0|0
black_money|uanghitam|Uang Hitam|0.01|b|0|0
# --- pakaian dan aksesori
sunglasses|kacamatahitam|Kacamata Hitam|0.05|b|0|0
hat|topi|Topi|0.1|b|0|0
mask_swim|maskerselam|Masker Selam|0.2|b|0|0
oxygen_mask|maskeroksigen|Masker Oksigen|0.3|b|0|0
umbrella|payung|Payung|0.4|b|0|0
parachute|parasut|Parasut|3.0|b|0|0
rolex|jamrolex|Jam Rolex|0.05|b|0|0
ring|cincin|Cincin|0.02|b|0|0
jewels|perhiasan|Perhiasan|0.05|b|0|0
valuablegoods|barangberharga|Barang Berharga|0.5|b|0|0
rose|mawar|Mawar|0.05|b|0|0
littlepricks1|topengpesta|Topeng Pesta|0.1|b|0|0
greenchair|kursilipat|Kursi Lipat|2.0|b|0|0
pladchair|kursicamo|Kursi Camo|2.0|b|0|0
# --- rokok dan lainnya
cigar|cerutu|Cerutu|0.05|b|0|0
cigarett|rokok|Rokok|0.05|b|0|0
djarumsuper|djarumsuper|Djarum Super|0.05|b|0|0
sampoerna||Sampoerna|0.05|b|0|0
marlboromerah|marlboro|Marlboro Merah|0.05|b|0|0
tabacsec|tembakaukering|Tembakau Kering|0.05|b|0|0
feuilletabac|dauntembakau|Daun Tembakau|0.05|b|0|0
rolling_paper|kertasrokok|Kertas Rokok|0.01|b|0|0
hookah|shisha|Shisha|1.0|b|0|0
vapepen|vape|Vape|0.1|b|0|0
# --- barang ilegal (hanya ikon, tidak bisa dipakai)
weed||Ganja|0.05|b|0|0
weed_pooch|ganjakantong|Ganja Kantong|0.1|b|0|0
grass|rumput|Rumput|0.05|b|0|0
grass_pack|rumputpak|Rumput Pak|0.1|b|0|0
marijuana||Marijuana|0.05|b|0|0
gorilla_pack|gorillapak|Gorilla Pak|0.1|b|0|0
coca_leaf|daunkoka|Daun Koka|0.05|b|0|0
coke||Kokain|0.05|b|0|0
coke_pooch|kokainkantong|Kokain Kantong|0.1|b|0|0
cocainebrick|kokainbata|Kokain Bata|1.0|b|0|0
opium||Opium|0.05|b|0|0
opium_pooch|opiumkantong|Opium Kantong|0.1|b|0|0
meth||Meth|0.05|b|0|0
meth_pooch|methkantong|Meth Kantong|0.1|b|0|0
jammeth|methbiru|Meth Biru|0.05|b|0|0
lsd||LSD|0.01|b|0|0
lsd_pooch|lsdkantong|LSD Kantong|0.1|b|0|0
mdma||MDMA|0.05|b|0|0
metamdma||MetaMDMA|0.05|b|0|0
magic_mushroom|jamurajaib|Jamur Ajaib|0.05|b|0|0
magic_mushroom_pooch|jamurkantong|Jamur Kantong|0.1|b|0|0
sabu||Sabu|0.05|b|0|0
sabu_pack|sabupak|Sabu Pak|0.1|b|0|0
ketamine|ketamin|Ketamin|0.05|b|0|0
polvo|gurita|Gurita|0.5|b|0|0
polvogre|tentakel|Tentakel|0.3|b|0|0
"""
