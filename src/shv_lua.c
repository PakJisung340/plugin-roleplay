/*
 * Jembatan Lua 5.4 -> native GTA V.
 * Butuh sumber Lua 5.4 di third_party/lua (lihat README). BELUM dikompilasi: Lua tidak
 * tersedia di sesi tempat file ini ditulis.
 *
 * API untuk script:
 *   native.call(hash, "i"|"u"|"f"|"b"|"s"|"p"|"v"|"", args...)
 *       argumen: integer Lua -> int32 (atau 64-bit kalau di luar rentang int32),
 *                float Lua -> float32, boolean -> 0/1, string -> char* sementara,
 *                nil -> 0, native.alloc() -> pointer.
 *       return : "i" int32, "u" uint32, "f" float, "b" boolean, "s" string,
 *                "p" pointer, "v" tiga float (x, y, z), "" tidak ada.
 *   native.alloc(n)  -> pointer ke n byte nol (hanya blok ini yang boleh di-peek/poke)
 *   native.free(p)
 *   native.peek(p, "i32"|"u32"|"f32"|"u8"|"i64" [, offset])
 *   native.poke(p, kind, value [, offset])
 *   native.joaat(str) -> hash Jenkins one-at-a-time (huruf kecil, seperti GET_HASH_KEY)
 *   native.udp_open(ip, port [, port_lokal]) -> true | nil, pesan_galat   (ip angka "a.b.c.d")
 *   native.udp_send(str) -> boolean        native.udp_recv() -> str, ip_pengirim | nil (tidak menunggu)
 *   native.udp_close()
 *   log(...)         -> pesan berisi "roleplay" ditulis ke roleplay.log, lainnya dibuang
 *   CreateThread(fn) -> jalankan fn sebagai coroutine; di dalamnya Wait(ms) menunda
 */
#include "shv_lua.h"
#include "shv_core.h"
#include "platform.h"
#include "net.h"
#include "mic.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lua.h"
#include "lauxlib.h"
#include "velora_names.h"
#include "aes256_ctr.h"
#include "crc32_mini.h"
#if defined(__has_include)
#  if __has_include("embedded_scripts.h")
#    include "embedded_scripts.h"
#    define HAVE_EMBED 1
#  endif
#  if __has_include("embedded_key.h")
#    include "embedded_key.h"
#  endif
#endif
#ifndef HAVE_EMBED
#  define HAVE_EMBED 0
#endif
#ifndef SHV_EMBED_KEY_READY
#  define SHV_EMBED_KEY_READY 0
#endif
#ifndef SHV_EMBED_KEY_EXTERNAL
#  define SHV_EMBED_KEY_EXTERNAL 0
#endif
#ifndef SHV_EMBED_KEY_FILE
#  define SHV_EMBED_KEY_FILE "key.bin"
#endif
#include "lualib.h"

#define HOOK_EVERY      100000   /* instruksi VM per hook */
#define BUDGET_HOOKS    50       /* 50 x 100000 = 5 juta instruksi per tick, lalu script dihentikan */
#define MAX_BLOCKS      64

static lua_State *L;
static int g_hook_fires;
static struct { void *p; size_t n; } g_blocks[MAX_BLOCKS];

static const char PRELUDE[] =
"local scripts, now, beku = {}, 0, 0\n"
"function __bekukan(ms) beku = now + (ms or 0) end\n"
"function GetGameTimer() return now end\n"
"function Wait(ms) coroutine.yield(ms or 0) end\n"
"function CreateThread(fn)\n"
"  scripts[#scripts+1] = { co = coroutine.create(fn), wake = 0 }\n"
"end\n"
"local lastErr\n"
"function __tick(t)\n"
"  now = t\n"
"  if t < beku then return end\n"
"  if type(onFrame) == 'function' then\n"
"    local ok, e = pcall(onFrame)\n"
"    if not ok and tostring(e) ~= lastErr then lastErr = tostring(e); log('error onFrame: ' .. lastErr) end\n"
"  end\n"
"  local snapshot = {}\n"
"  for i = 1, #scripts do snapshot[i] = scripts[i] end\n"
"  for _, s in ipairs(snapshot) do\n"
"    if s.wake <= t and coroutine.status(s.co) == 'suspended' then\n"
"      local ok, ms = coroutine.resume(s.co)\n"
"      if not ok then\n"
"        log('error script: ' .. tostring(ms))\n"
"        s.dead = true\n"
"      elseif coroutine.status(s.co) == 'dead' then\n"
"        s.dead = true\n"
"      else\n"
"        s.wake = t + (tonumber(ms) or 0)\n"
"      end\n"
"    end\n"
"  end\n"
"  local alive = {}\n"
"  for _, s in ipairs(scripts) do if not s.dead then alive[#alive+1] = s end end\n"
"  scripts = alive\n"
"end\n";


/* Lapisan kompatibilitas Velora: Velora.invoke/Print dan tabel Native (nama -> handler lewat alamat). */
static const char PRELUDE_VELORA[] =
"local T = {}\n"
"for name, a, ty in __NAMES:gmatch('(%S+) (%x+) (%S+)\\n') do T[name] = { tonumber(a, 16), ty } end\n"
"__NAMES = nil\n"
"local blocked = { WAIT = true, START_NEW_SCRIPT = true, START_NEW_SCRIPT_WITH_ARGS = true,\n"
"  START_NEW_SCRIPT_WITH_NAME_HASH = true, START_NEW_SCRIPT_WITH_NAME_HASH_AND_ARGS = true }\n"
"local invoke = native.invoke\n"
"Velora = { invoke = invoke }\n"
"function Velora.Print(m) log('[Print] ' .. (tostring(m):gsub('~%a~', ''))) end\n"
"Native = setmetatable({}, { __index = function(t, k)\n"
"  local e = T[k]\n"
"  if not e then return nil end\n"
"  local f\n"
"  if blocked[k] or e[1] == 0 then f = function() return nil end\n"
"  else local addr, ty = e[1], e[2]; f = function(...) return invoke(addr, ty, ...) end end\n"
"  rawset(t, k, f)\n"
"  return f\n"
"end })\n";

static void budget_hook(lua_State *l, lua_Debug *ar)
{
    (void)ar;
    if (++g_hook_fires > BUDGET_HOOKS)
        luaL_error(l, "script melebihi batas instruksi per tick, dihentikan");
}

static int l_log(lua_State *l)
{
    int n = lua_gettop(l);
    char line[512]; size_t pos = 0;
    for (int i = 1; i <= n; i++) {
        size_t len; const char *s = luaL_tolstring(l, i, &len);
        if (pos + len + 2 < sizeof line) {
            if (i > 1) line[pos++] = ' ';
            memcpy(line + pos, s, len); pos += len;
        }
        lua_pop(l, 1);
    }
    line[pos] = 0;
    /* pesan roleplay, termasuk galat dari roleplay.lua, punya file sendiri */
    if (strstr(line, "roleplay")) plat_roleplaylog(line);
    else plat_log(line);
    return 0;
}

static int block_index(void *p)
{
    for (int i = 0; i < MAX_BLOCKS; i++) if (g_blocks[i].p == p) return i;
    return -1;
}

static int l_alloc(lua_State *l)
{
    lua_Integer n = luaL_checkinteger(l, 1);
    if (n <= 0 || n > 65536) return luaL_error(l, "ukuran alloc 1..65536");
    for (int i = 0; i < MAX_BLOCKS; i++) {
        if (!g_blocks[i].p) {
            void *p = calloc(1, (size_t)n);
            if (!p) return luaL_error(l, "alloc gagal");
            g_blocks[i].p = p; g_blocks[i].n = (size_t)n;
            lua_pushlightuserdata(l, p);
            return 1;
        }
    }
    return luaL_error(l, "terlalu banyak blok alloc (maks %d)", MAX_BLOCKS);
}

static int l_free(lua_State *l)
{
    void *p = lua_touserdata(l, 1);
    int i = block_index(p);
    if (i < 0) return luaL_error(l, "pointer bukan dari native.alloc");
    free(p); g_blocks[i].p = NULL; g_blocks[i].n = 0;
    return 0;
}

static unsigned char *checked_addr(lua_State *l, int pidx, lua_Integer off, size_t width)
{
    void *p = lua_touserdata(l, pidx);
    int i = block_index(p);
    if (i < 0) luaL_error(l, "peek/poke hanya untuk blok dari native.alloc");
    if (off < 0 || (size_t)off + width > g_blocks[i].n) luaL_error(l, "offset di luar blok");
    return (unsigned char *)p + off;
}

/* native.dlc_tambah("/data/GoldHEN/Roleplay/dlc/uji/") -> ok(bool), pesan. ok=true kalau engine menerima packnya. */
static int l_dlc_tambah(lua_State *l)
{
    char msg[160]; int r = shv_dlc_tambah(luaL_checkstring(l, 1), msg, sizeof msg);
    lua_pushboolean(l, r == 1); lua_pushstring(l, msg); return 2;
}

/* ---- unduhan DLC dari relay: native.dlc_simpan(nama, data, crc32hex) -> ok(bool), pesan ; native.dlc_ada(nama) -> bool ----
 * nama 1..32 karakter [A-Za-z0-9_-]. Data diperiksa CRC32-nya dulu; file baru ditulis kalau cocok (maks 16 MB). */
static uint32_t crc32_buf(const unsigned char *p, size_t n)
{
    uint32_t c = 0xFFFFFFFFu; size_t i; int k;
    for (i = 0; i < n; i++) { c ^= p[i]; for (k = 0; k < 8; k++) c = (c >> 1) ^ (0xEDB88320u & (0u - (c & 1u))); }
    return ~c;
}
static int nama_dlc_sah(const char *s)
{
    size_t i, n = strlen(s);
    if (n < 1 || n > 32) return 0;
    for (i = 0; i < n; i++) {
        char c = s[i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-')) return 0;
    }
    return 1;
}
static int dlc_mode_orbx(lua_State *l, int idx)
{
    const char *m = lua_isstring(l, idx) ? lua_tostring(l, idx) : NULL;
    return m && strcmp(m, "orbx") == 0;
}
static int l_dlc_simpan(lua_State *l)      /* native.dlc_simpan(nama, data, crc32hex [, "orbx"]) -> ok, pesan */
{
    size_t len; char msg[112];
    const char *nama = luaL_checkstring(l, 1);
    const char *data = luaL_checklstring(l, 2, &len);
    const char *hex = luaL_checkstring(l, 3);
    int orbx = dlc_mode_orbx(l, 4);
    unsigned long want = strtoul(hex, NULL, 16);
    if (!nama_dlc_sah(nama)) { lua_pushboolean(l, 0); lua_pushstring(l, "nama tidak valid"); return 2; }
    if (len < 16 || len > 16u * 1024u * 1024u) { lua_pushboolean(l, 0); lua_pushstring(l, "ukuran file tidak wajar"); return 2; }
    if (crc32_buf((const unsigned char *)data, len) != (uint32_t)want) { lua_pushboolean(l, 0); lua_pushstring(l, "crc tidak cocok"); return 2; }
    if (plat_simpan_dlc(nama, data, len, orbx) != 0) { lua_pushboolean(l, 0); lua_pushstring(l, "gagal menulis file"); return 2; }
    if (orbx) {
        int dl = plat_orbx_dlclist(nama);
        snprintf(msg, sizeof msg, "tersimpan %u byte; dlclist.xml: %s", (unsigned)len,
                 dl == 0 ? "ditambahkan" : dl == 1 ? "sudah ada" : dl == -1 ? "TIDAK ADA (pasang Orbx 1.4)" : "gagal ditulis");
    } else {
        snprintf(msg, sizeof msg, "tersimpan %u byte", (unsigned)len);
    }
    lua_pushboolean(l, 1); lua_pushstring(l, msg); return 2;
}
/* native.dlc_mulai(nama [, "orbx"]) -> bool : buang dlc.tmp lama, siap menerima potongan */
static int l_dlc_mulai(lua_State *l)
{
    const char *nama = luaL_checkstring(l, 1);
    lua_pushboolean(l, nama_dlc_sah(nama) && plat_dlc_mulai(nama, dlc_mode_orbx(l, 2)) == 0);
    return 1;
}
/* native.dlc_tulis(nama, offset, data [, "orbx"]) -> bool : tulis satu potongan langsung ke dlc.tmp (tanpa menumpuk di RAM Lua) */
static int l_dlc_tulis(lua_State *l)
{
    size_t len;
    const char *nama = luaL_checkstring(l, 1);
    lua_Integer off = luaL_checkinteger(l, 2);
    const char *data = luaL_checklstring(l, 3, &len);
    if (!nama_dlc_sah(nama) || off < 0 || off > 16 * 1024 * 1024 || len > 4096) { lua_pushboolean(l, 0); return 1; }
    lua_pushboolean(l, plat_dlc_tulis(nama, (size_t)off, data, len, dlc_mode_orbx(l, 4)) == 0);
    return 1;
}
/* native.dlc_tutup(nama, crc32hex [, "orbx"]) -> ok, pesan : periksa CRC32 file tmp lalu jadikan dlc.rpf */
static int l_dlc_tutup(lua_State *l)
{
    char msg[112]; size_t len = 0; int r;
    const char *nama = luaL_checkstring(l, 1);
    const char *hex = luaL_checkstring(l, 2);
    int orbx = dlc_mode_orbx(l, 3);
    if (!nama_dlc_sah(nama)) { lua_pushboolean(l, 0); lua_pushstring(l, "nama tidak valid"); return 2; }
    r = plat_dlc_tutup(nama, (uint32_t)strtoul(hex, NULL, 16), orbx, &len);
    if (r != 0) {
        snprintf(msg, sizeof msg, "%s (kode %d, %u byte)",
                 r == -1 ? "dlc.tmp tidak terbuka" : r == -2 ? "ukuran file tidak wajar" : r == -3 ? "crc tidak cocok" : "gagal rename", r, (unsigned)len);
        lua_pushboolean(l, 0); lua_pushstring(l, msg); return 2;
    }
    if (orbx) {
        int dl = plat_orbx_dlclist(nama);
        snprintf(msg, sizeof msg, "tersimpan %u byte; dlclist.xml: %s", (unsigned)len,
                 dl == 0 ? "ditambahkan" : dl == 1 ? "sudah ada" : dl == -1 ? "TIDAK ADA (pasang Orbx 1.4)" : "gagal ditulis");
    } else {
        snprintf(msg, sizeof msg, "tersimpan %u byte", (unsigned)len);
    }
    lua_pushboolean(l, 1); lua_pushstring(l, msg); return 2;
}
static int l_dlc_ada(lua_State *l)         /* native.dlc_ada(nama [, "orbx"]) -> bool */
{
    const char *nama = luaL_checkstring(l, 1);
    lua_pushboolean(l, nama_dlc_sah(nama) && plat_ada_dlc(nama, dlc_mode_orbx(l, 2)));
    return 1;
}
/* native.dlc_proses() -> ok(bool), pesan */
static int l_dlc_proses(lua_State *l)
{
    char msg[160]; int r = shv_dlc_proses(msg, sizeof msg);
    lua_pushboolean(l, r == 1); lua_pushstring(l, msg); return 2;
}

static int l_peek(lua_State *l)
{
    const char *k = luaL_checkstring(l, 2);
    lua_Integer off = luaL_optinteger(l, 3, 0);
    if (!strcmp(k, "i32")) { int32_t v;  memcpy(&v, checked_addr(l, 1, off, 4), 4); lua_pushinteger(l, v); }
    else if (!strcmp(k, "u32")) { uint32_t v; memcpy(&v, checked_addr(l, 1, off, 4), 4); lua_pushinteger(l, v); }
    else if (!strcmp(k, "f32")) { float v;    memcpy(&v, checked_addr(l, 1, off, 4), 4); lua_pushnumber(l, v); }
    else if (!strcmp(k, "u8"))  { lua_pushinteger(l, *checked_addr(l, 1, off, 1)); }
    else if (!strcmp(k, "i64")) { int64_t v;  memcpy(&v, checked_addr(l, 1, off, 8), 8); lua_pushinteger(l, v); }
    else return luaL_error(l, "jenis tidak dikenal: %s", k);
    return 1;
}

static int l_poke(lua_State *l)
{
    const char *k = luaL_checkstring(l, 2);
    lua_Integer off = luaL_optinteger(l, 4, 0);
    if (!strcmp(k, "i32") || !strcmp(k, "u32")) { int32_t v = (int32_t)luaL_checkinteger(l, 3); memcpy(checked_addr(l, 1, off, 4), &v, 4); }
    else if (!strcmp(k, "f32")) { float v = (float)luaL_checknumber(l, 3); memcpy(checked_addr(l, 1, off, 4), &v, 4); }
    else if (!strcmp(k, "u8"))  { *checked_addr(l, 1, off, 1) = (unsigned char)luaL_checkinteger(l, 3); }
    else if (!strcmp(k, "i64")) { int64_t v = luaL_checkinteger(l, 3); memcpy(checked_addr(l, 1, off, 8), &v, 8); }
    else return luaL_error(l, "jenis tidak dikenal: %s", k);
    return 0;
}

/* native.notify("teks") -> notifikasi sistem PS4 (maks 256 karakter, dibatasi 8 per sesi) */
static int l_notify(lua_State *l)
{
    static int sent;
    char buf[257];
    const char *m = luaL_checkstring(l, 1);
    if (sent >= 8) return 0;
    sent++;
    snprintf(buf, sizeof buf, "%s", m);
    plat_notify(buf);
    return 0;
}

/* Nama file ekspor: 1..32 karakter [A-Za-z0-9_-]; di SHV_DIR/cinema/<nama>.txt (mabar_* di ROLEPLAY_LOG_DIR). */
static int cinema_path(lua_State *l, char *out, size_t n)
{
    size_t len, i;
    const char *name = luaL_checklstring(l, 1, &len);
    if (len < 1 || len > 32) return luaL_error(l, "nama file 1..32 karakter");
    for (i = 0; i < len; i++) {
        char c = name[i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-'))
            return luaL_error(l, "nama file hanya boleh huruf/angka/_/-");
    }
    /* file mabar_* (id, pos, skin) disimpan di ROLEPLAY_LOG_DIR; selain itu tetap di cinema */
    if (len > 6 && strncmp(name, "mabar_", 6) == 0)
        snprintf(out, n, ROLEPLAY_LOG_DIR "/%s.txt", name);
    else
        snprintf(out, n, SHV_DIR "/cinema/%s.txt", name);
    return 0;
}

/* native.writefile("nama", "isi") -> true/false. Maks 64 KB. */
static int l_writefile(lua_State *l)
{
    char path[160]; size_t len;
    const char *data;
    cinema_path(l, path, sizeof path);
    data = luaL_checklstring(l, 2, &len);
    if (len > 65536) return luaL_error(l, "isi file terlalu besar (maks 64 KB)");
    lua_pushboolean(l, plat_write_file(path, data, len) == 0);
    return 1;
}

/* native.readfile("nama") -> string atau nil kalau tidak ada. */
static int l_readfile(lua_State *l)
{
    char path[160], *buf = NULL; size_t len = 0;
    cinema_path(l, path, sizeof path);
    if (plat_read_file(path, &buf, &len) != 0) { lua_pushnil(l); return 1; }
    if (len > 65536) len = 65536;
    lua_pushlstring(l, buf, len);
    free(buf);
    return 1;
}

static int l_joaat(lua_State *l)
{
    size_t len; const unsigned char *s = (const unsigned char *)luaL_checklstring(l, 1, &len);
    uint32_t h = 0;
    for (size_t i = 0; i < len; i++) {
        unsigned char c = s[i];
        if (c >= 'A' && c <= 'Z') c = (unsigned char)(c + 32);
        h += c; h += h << 10; h ^= h >> 6;
    }
    h += h << 3; h ^= h >> 11; h += h << 15;
    lua_pushinteger(l, h);
    return 1;
}

/* Ring buffer string persisten: pointer tetap valid sampai 128 string berikutnya (native tertentu
 * menyimpan pointer sebentar). */
#define STR_SLOTS 128
#define STR_LEN   256
static char g_strs[STR_SLOTS][STR_LEN];
static unsigned g_str_next;

/* Ubah argumen Lua [first, first+n) menjadi slot 8-byte native. Return 0 sukses, lain = pesan galat sudah dilempar. */
static int marshal_args(lua_State *l, int first, int n, uint64_t *args)
{
    if (n > 32) return luaL_error(l, "terlalu banyak argumen (maks 32)");
    for (int i = 0; i < n; i++) {
        int idx = first + i;
        switch (lua_type(l, idx)) {
        case LUA_TNUMBER:
            if (lua_isinteger(l, idx)) {
                lua_Integer v = lua_tointeger(l, idx);
                args[i] = (v >= INT32_MIN && v <= INT32_MAX) ? (uint64_t)(int64_t)(int32_t)v : (uint64_t)v;
            } else {
                float f = (float)lua_tonumber(l, idx);
                uint32_t bits; memcpy(&bits, &f, 4);
                args[i] = bits;
            }
            break;
        case LUA_TBOOLEAN: args[i] = lua_toboolean(l, idx) ? 1 : 0; break;
        case LUA_TNIL:     args[i] = 0; break;
        case LUA_TLIGHTUSERDATA: args[i] = (uint64_t)(uintptr_t)lua_touserdata(l, idx); break;
        case LUA_TSTRING: {
            size_t len; const char *str = lua_tolstring(l, idx, &len);
            char *slot = g_strs[g_str_next++ % STR_SLOTS];
            if (len >= STR_LEN) return luaL_error(l, "string argumen terlalu panjang (maks %d)", STR_LEN - 1);
            memcpy(slot, str, len + 1);
            args[i] = (uint64_t)(uintptr_t)slot;
            break;
        }
        default: return luaL_error(l, "argumen %d: tipe tidak didukung", i + 1);
        }
    }
    return 0;
}

static float slot_f(uint64_t v) { float f; uint32_t b = (uint32_t)v; memcpy(&f, &b, 4); return f; }

/* kode tipe: i int32, u uint32, b bool, f float, p pointer, s string, v vector3, 0 void */
static int push_ret(lua_State *l, char rk, const uint64_t *r)
{
    switch (rk) {
    case 'i': lua_pushinteger(l, (int32_t)r[0]); return 1;
    case 'u': lua_pushinteger(l, (uint32_t)r[0]); return 1;
    case 'b': lua_pushboolean(l, (uint32_t)r[0] != 0); return 1;
    case 'f': lua_pushnumber(l, slot_f(r[0])); return 1;
    case 'p': lua_pushlightuserdata(l, (void *)(uintptr_t)r[0]); return 1;
    case 's': if (r[0]) lua_pushstring(l, (const char *)(uintptr_t)r[0]); else lua_pushnil(l); return 1;
    case 'v':
        for (int i = 0; i < 3; i++) lua_pushnumber(l, slot_f(r[i]));
        return 3;
    default: return 0;
    }
}

static int l_call(lua_State *l)
{
    uint64_t hash = (uint64_t)luaL_checkinteger(l, 1);
    const char *rk = luaL_checkstring(l, 2);
    int n = lua_gettop(l) - 2;
    uint64_t args[32], r[8];

    marshal_args(l, 3, n, args);
    if (shv_call(hash, args, (uint32_t)n, r) != 0) {
        char m[64]; snprintf(m, sizeof m, "native 0x%llX tidak ada di tabel", (unsigned long long)hash);
        return luaL_error(l, "%s", m);
    }
    return push_ret(l, rk[0], r);
}

/* ---------------- CATATAN CRASH (penulisannya ditiadakan) ----------------
 * Crash game mematikan seluruh proses, jadi tidak bisa "ditangkap" dari script. Caranya: catat SEBELUM
 * memanggil native yang memuat/membuat model, ped, kendaraan, objek, atau map, lalu catat "ok" setelahnya.
 * Setiap baris langsung ditutup ke disk. */
enum { W_HEX0, W_HEX1, W_HEX2, W_STR0 };
static struct { const char *name; int kind; uint64_t va; } g_watch[] = {
    { "REQUEST_MODEL", W_HEX0, 0 }, { "CREATE_VEHICLE", W_HEX0, 0 }, { "CREATE_PED", W_HEX1, 0 },
    { "CREATE_PED_INSIDE_VEHICLE", W_HEX2, 0 }, { "CREATE_OBJECT", W_HEX0, 0 },
    { "CREATE_OBJECT_NO_OFFSET", W_HEX0, 0 }, { "SET_PLAYER_MODEL", W_HEX1, 0 },
    { "REQUEST_WEAPON_ASSET", W_HEX0, 0 }, { "GIVE_WEAPON_TO_PED", W_HEX1, 0 },
    { "REQUEST_IPL", W_STR0, 0 }, { "REMOVE_IPL", W_STR0, 0 }, { "REQUEST_ANIM_DICT", W_STR0, 0 },
    { "REQUEST_STREAMED_TEXTURE_DICT", W_STR0, 0 }, { "REQUEST_SCALEFORM_MOVIE", W_STR0, 0 },
    { "REQUEST_NAMED_PTFX_ASSET", W_STR0, 0 },
};
#define N_WATCH ((int)(sizeof g_watch / sizeof g_watch[0]))
#define N_MODEL_NAMES 256
static struct { uint32_t hash; char name[40]; } g_models[N_MODEL_NAMES];
static unsigned g_model_next;
static uint64_t g_hashkey_va;
static uint32_t g_seen[64], g_seen_next, g_now_ms;

static uint64_t velora_va(const char *name)
{
    size_t n = strlen(name);
    for (const char *p = VELORA_NAMES; (p = strstr(p, name)) != NULL; p += n)
        if ((p == VELORA_NAMES || p[-1] == '\n') && p[n] == ' ') return strtoull(p + n + 1, NULL, 16);
    return 0;
}

static void watch_init(void)
{
    for (int i = 0; i < N_WATCH; i++) g_watch[i].va = velora_va(g_watch[i].name);
    g_hashkey_va = velora_va("GET_HASH_KEY");
}

static const char *model_name(uint32_t h)
{
    for (int i = 0; i < N_MODEL_NAMES; i++) if (g_models[i].hash == h && g_models[i].name[0]) return g_models[i].name;
    return "?";
}

static void remember_model(uint32_t h, const char *s)
{
    if (!h || !s || model_name(h)[0] != '?') return;
    unsigned i = g_model_next++ % N_MODEL_NAMES;
    g_models[i].hash = h;
    snprintf(g_models[i].name, sizeof g_models[i].name, "%s", s);
}

/* return 1 kalau baris "mulai" ditulis (supaya pemanggil menulis "ok") */
static int watch_before(uint64_t va, const uint64_t *args, int n)
{
    for (int i = 0; i < N_WATCH; i++) {
        if (!va || g_watch[i].va != va) continue;
        int k = g_watch[i].kind, a = (k == W_HEX1) ? 1 : (k == W_HEX2) ? 2 : 0;
        char what[96], line[192];
        if (n <= a) return 0;
        if (k == W_STR0) snprintf(what, sizeof what, "%s", args[0] ? (const char *)(uintptr_t)args[0] : "(null)");
        else snprintf(what, sizeof what, "0x%08X (%s)", (unsigned)(uint32_t)args[a], model_name((uint32_t)args[a]));
        /* REQUEST_* sering diulang tiap frame: cukup sekali */
        if (!strncmp(g_watch[i].name, "REQUEST_", 8)) {
            uint32_t key = 2166136261u;
            for (const char *c = what; *c; c++) key = (key ^ (unsigned char)*c) * 16777619u;
            key = (key ^ (uint32_t)i) * 16777619u;
            for (int j = 0; j < 64; j++) if (g_seen[j] == key) return 0;
            g_seen[g_seen_next++ % 64] = key;
        }
        snprintf(line, sizeof line, "[%u] mulai %s %s", (unsigned)g_now_ms, g_watch[i].name, what);
        plat_crashlog(line);
        return 1;
    }
    return 0;
}

static int l_crashlog(lua_State *l)
{
    char line[256];
    snprintf(line, sizeof line, "[%u] %s", (unsigned)g_now_ms, luaL_checkstring(l, 1));
    plat_crashlog(line);
    return 0;
}

/* native.meminfo() -> flex_bebas_byte, direct_blok_bebas_byte */
static int l_meminfo(lua_State *l)
{
    long long f, d;
    plat_meminfo(&f, &d);
    lua_pushinteger(l, (lua_Integer)f);
    lua_pushinteger(l, (lua_Integer)d);
    return 2;
}

/* native.modules() -> string nama modul dipisah "\\n", atau nil kalau gagal dibaca */
static int l_modules(lua_State *l)
{
    static char buf[8192];
    int n = plat_module_names(buf, sizeof buf);
    if (n < 0) { lua_pushnil(l); return 1; }
    lua_pushstring(l, buf);
    return 1;
}

/* Velora.invoke(alamat, "void"|"bool"|"int"|"float"|"vector3"|"string", ...): sama dengan loader Velora. */
static int l_invoke(lua_State *l)
{
    uint64_t va = (uint64_t)luaL_checkinteger(l, 1);
    const char *rt = luaL_checkstring(l, 2);
    int n = lua_gettop(l) - 2;
    uint64_t args[32], r[8];
    char rk = 0;

    if (!strcmp(rt, "bool")) rk = 'b';
    else if (!strcmp(rt, "int")) rk = 'i';
    else if (!strcmp(rt, "float")) rk = 'f';
    else if (!strcmp(rt, "vector3")) rk = 'v';
    else if (!strcmp(rt, "string")) rk = 's';
    marshal_args(l, 3, n, args);
    int logged = watch_before(va, args, n);
    if (shv_call_va(va, args, (uint32_t)n, r) != 0) {
        char m[64]; snprintf(m, sizeof m, "alamat 0x%llX bukan handler native terdaftar", (unsigned long long)va);
        return luaL_error(l, "%s", m);
    }
    if (logged) plat_crashlog("  ok");
    if (va == g_hashkey_va && va && n >= 1 && args[0])
        remember_model((uint32_t)r[0], (const char *)(uintptr_t)args[0]);
    return push_ret(l, rk, r);
}

static void run_script_buffer(const char *name, const char *buf, size_t len, const char *src)
{
    g_hook_fires = 0;
    if (luaL_loadbuffer(L, buf, len, name) != LUA_OK || lua_pcall(L, 0, 0, 0) != LUA_OK) {
        const char *em = lua_tostring(L, -1);
        plat_roleplaylog("roleplay: gagal memuat script:"); plat_roleplaylog(name);
        plat_roleplaylog(em ? em : "(galat bukan string)");
        lua_pop(L, 1);
    } else {
        plat_log(src); plat_log(name);
    }
}

static void run_script_file(const char *name)
{
    char path[256], *buf = NULL; size_t len = 0;
    snprintf(path, sizeof path, SHV_DIR "/%s", name);
    if (plat_read_file(path, &buf, &len) != 0) { plat_log("tidak bisa baca script:"); plat_log(path); return; }
    run_script_buffer(name, buf, len, "script dimuat:");
    free(buf);
}

static int is_embedded(const char *name)
{
#if HAVE_EMBED
    for (int i = 0; i < SHV_EMBED_N; i++)
        if (SHV_EMBED[i].name && !strcmp(SHV_EMBED[i].name, name)) return 1;
#endif
    (void)name;
    return 0;
}

/* ---- UDP untuk roleplay (lihat net.h) ---- */
/* ID bawaan konsol (16 byte), dari libkernel. */
extern int shv_openpsid(void *out) __asm__("sceKernelGetOpenPsIdForSystem");

/* Pemuat modul + dlsym (pola yang sama dengan mic.c). Dipakai supaya API cadangan yang tidak ada
   di firmware tidak membuat plugin gagal di-link. */
extern int shv_kload(const char *path, size_t argc, const void *argv, unsigned flags, const void *opt, int *res)
    __asm__("sceKernelLoadStartModule");
extern int shv_kdlsym(int handle, const char *symbol, void **out) __asm__("sceKernelDlsym");
extern const char *shv_ksandbox(void) __asm__("sceKernelGetFsSandboxRandomWord");

static int id_muat(const char *nama)
{
    char path[160];
    const char *word = shv_ksandbox();
    int h = -1;
    if (word) {
        snprintf(path, sizeof path, "/%s/common/lib/%s", word, nama);
        h = shv_kload(path, 0, NULL, 0, NULL, NULL);
    }
    if (h < 0) {
        snprintf(path, sizeof path, "/system/common/lib/%s", nama);
        h = shv_kload(path, 0, NULL, 0, NULL, NULL);
    }
    return h;
}

static void id_log(const char *apa, int rc, int ada)
{
    char line[120];
    snprintf(line, sizeof line, "roleplay: idmesin %s rc=0x%08X isi=%s", apa, (unsigned)rc, ada ? "ada" : "kosong");
    plat_roleplaylog(line);
}

static int id_nol(const unsigned char *b, int n)
{
    int i, a = 0;
    for (i = 0; i < n; i++) a |= b[i];
    return a != 0;
}

/* Sumber 1: OpenPsId (ID bawaan konsol, 16 byte). Kode balikan tidak dipercaya, hanya isi buffer. */
static int id_psid(unsigned char *id, int catat)
{
    int rc = shv_openpsid(id);
    int ada = id_nol(id, 16);
    if (catat) id_log("openpsid", rc, ada);
    return ada;
}

/* Sumber 2: nama lain untuk OpenPsId di libkernel, dicari saat jalan (boleh tidak ada). */
static int id_psid_alt(unsigned char *id, int catat)
{
    int (*fn)(void *) = NULL;
    void *p = NULL;
    int h = id_muat("libkernel.sprx"), rc, ada;
    if (h < 0) h = 0x2001;                                  /* handle libkernel yang lazim */
    rc = shv_kdlsym(h, "sceKernelGetOpenPsId", &p);
    if (rc != 0 || !p) { if (catat) id_log("openpsid-alt tidak ada", rc, 0); return 0; }
    fn = (int (*)(void *))p;
    rc = fn(id);
    ada = id_nol(id, 16);
    if (catat) id_log("openpsid-alt", rc, ada);
    return ada;
}

/* Sumber 3: alamat MAC jaringan konsol (6 byte), lewat sceNetCtlGetInfo(ETHER_ADDR). Tetap untuk satu konsol.
   Ditolak kalau semua nol / semua FF / bit multicast menyala / dua byte terakhir nol (artinya bukan MAC). */
static int id_mac(unsigned char *id, int catat)
{
    static unsigned char info[512];
    int (*fn)(int, void *) = NULL;
    void *p = NULL;
    int h = id_muat("libSceNetCtl.sprx"), rc, ok;
    if (h < 0) { if (catat) id_log("mac: libSceNetCtl gagal dimuat", h, 0); return 0; }
    rc = shv_kdlsym(h, "sceNetCtlGetInfo", &p);
    if (rc != 0 || !p) { if (catat) id_log("mac: sceNetCtlGetInfo tidak ada", rc, 0); return 0; }
    fn = (int (*)(int, void *))p;
    memset(info, 0, sizeof info);
    rc = fn(2, info);                                       /* 2 = ETHER_ADDR */
    ok = rc == 0 && id_nol(info, 6) && (info[0] & 1) == 0 && (info[4] | info[5]) != 0 &&
         !(info[0] == 0xFF && info[1] == 0xFF && info[2] == 0xFF);
    if (catat) id_log("mac", rc, ok);
    if (!ok) return 0;
    memset(id, 0, 16);
    memcpy(id, info, 6);
    return 1;
}

/* native.idmesin() -> 16 huruf hex, tetap untuk satu PS4; nil kalau semua sumber gagal.
   Yang dikirim hasil hash, bukan ID aslinya. Sumber dicoba berurutan, hasil tiap sumber dicatat
   ke roleplay.log pada panggilan pertama (kode balikan + apakah isinya kosong). */
static int l_idmesin(lua_State *l)
{
    static int catat = 1;
    unsigned char id[32];
    unsigned long long h = 14695981039346656037ULL;   /* FNV-1a 64 */
    int i, t, ok = 0;
    char out[17];
    int pakaiMac = lua_toboolean(l, 1);                 /* MAC hanya kalau diminta: ID harus sama tiap boot */
    for (t = 0; t < 2 && !ok; t++) {
        memset(id, 0, sizeof id);
        ok = id_psid(id, catat && t == 0);
        if (!ok) { memset(id, 0, sizeof id); ok = id_psid_alt(id, catat && t == 0); }
        if (!ok && pakaiMac) { memset(id, 0, sizeof id); ok = id_mac(id, catat && t == 0); }
    }
    catat = 0;                                         /* Lua mencoba berulang: jangan penuhi log */
    if (!ok) { lua_pushnil(l); return 1; }
    for (i = 0; i < 16; i++) h = (h ^ id[i]) * 1099511628211ULL;
    snprintf(out, sizeof out, "%016llx", h);
    lua_pushstring(l, out);
    return 1;
}

static int l_udp_open(lua_State *l)
{
    const char *ip = luaL_checkstring(l, 1);
    int port = (int)luaL_checkinteger(l, 2);
    int lport = (int)luaL_optinteger(l, 3, 0);
    if (net_open(ip, port, lport) != 0) { lua_pushnil(l); lua_pushstring(l, net_last_error()); return 2; }
    lua_pushboolean(l, 1);
    return 1;
}
static int l_udp_send(lua_State *l)
{
    size_t n; const char *s = luaL_checklstring(l, 1, &n);
    if (n > 1400) n = 1400;
    lua_pushboolean(l, net_send(s, n) == (int)n);
    return 1;
}
static int l_udp_recv(lua_State *l)
{
    char buf[1500], ip[20];
    int n = net_recv(buf, sizeof buf, ip, sizeof ip);
    if (n <= 0) { lua_pushnil(l); return 1; }
    lua_pushlstring(l, buf, (size_t)n);
    lua_pushstring(l, ip);
    return 2;
}
static int l_udp_close(lua_State *l) { (void)l; net_close(); return 0; }

/* native.ptt() -> true selama klik trackpad kanan ditahan */
static int l_ptt(lua_State *l) { int p = mic_ptt(); lua_pushboolean(l, p != 0); lua_pushboolean(l, p == 2); return 2; }   /* kedua: D-pad kiri (radio) */
/* native.micradio(bool): izinkan D-pad kiri sebagai tombol bicara radio (radio.lua) */
static int l_micradio(lua_State *l) { mic_set_radio(lua_toboolean(l, 1)); return 0; }
/* native.micaktif(bool): nyalakan/matikan mic, dipanggil roleplay.lua saat masuk/keluar Roleplay */
static int l_micaktif(lua_State *l) { mic_set_aktif(lua_toboolean(l, 1)); return 0; }

int shv_lua_init(void)
{
    static const luaL_Reg libs[] = {
        { LUA_GNAME, luaopen_base }, { LUA_COLIBNAME, luaopen_coroutine },
        { LUA_TABLIBNAME, luaopen_table }, { LUA_STRLIBNAME, luaopen_string },
        { LUA_MATHLIBNAME, luaopen_math }, { LUA_UTF8LIBNAME, luaopen_utf8 },
        { NULL, NULL }
    };
    static const luaL_Reg nat[] = {
        { "call", l_call }, { "invoke", l_invoke }, { "alloc", l_alloc }, { "free", l_free },
        { "peek", l_peek }, { "poke", l_poke }, { "joaat", l_joaat }, { "notify", l_notify },
        { "writefile", l_writefile }, { "readfile", l_readfile }, { "crashlog", l_crashlog }, { "meminfo", l_meminfo },
        { "idmesin", l_idmesin }, { "udp_open", l_udp_open }, { "udp_send", l_udp_send }, { "udp_recv", l_udp_recv }, { "udp_close", l_udp_close },
        { "dlc_tambah", l_dlc_tambah }, { "dlc_proses", l_dlc_proses }, { "dlc_simpan", l_dlc_simpan }, { "dlc_mulai", l_dlc_mulai }, { "dlc_tulis", l_dlc_tulis }, { "dlc_tutup", l_dlc_tutup }, { "dlc_ada", l_dlc_ada },
        { "ptt", l_ptt }, { "micaktif", l_micaktif }, { "micradio", l_micradio }, { "modules", l_modules },
        { NULL, NULL }
    };
    char *list = NULL; size_t len = 0;

    watch_init();
    L = luaL_newstate();
    if (!L) return -1;
    for (const luaL_Reg *p = libs; p->func; p++) { luaL_requiref(L, p->name, p->func, 1); lua_pop(L, 1); }
    /* tanpa io/os/package/debug: script tidak boleh menyentuh file atau proses */
    luaL_newlib(L, nat); lua_setglobal(L, "native");
    lua_pushcfunction(L, l_log); lua_setglobal(L, "log");
    lua_sethook(L, budget_hook, LUA_MASKCOUNT, HOOK_EVERY);

    if (luaL_dostring(L, PRELUDE) != LUA_OK) { plat_log(lua_tostring(L, -1)); return -1; }
    lua_pushstring(L, VELORA_NAMES); lua_setglobal(L, "__NAMES");
    if (luaL_dostring(L, PRELUDE_VELORA) != LUA_OK) { plat_log(lua_tostring(L, -1)); return -1; }

    int n_embedded = 0;
#if HAVE_EMBED
#if SHV_EMBED_KEY_READY
    /* script tertanam disimpan terenkripsi (AES-256-CTR) di embedded_scripts.h;
     * key ditanam terpecah dua bagian di embedded_key.h (lihat tools/embed_scripts_enc.py).
     * Didekripsi ke buffer sementara di memori, dicek CRC32-nya, baru dijalankan. */
    uint8_t shv_embed_key[32];
    for (int i = 0; i < 32; i++) shv_embed_key[i] = SHV_KEY_A[i] ^ SHV_KEY_B[i];

    for (int i = 0; i < SHV_EMBED_N; i++) {            /* script yang tertanam di dalam .prx, urutan tetap */
        if (!SHV_EMBED[i].name) continue;
        const shv_embedded *e = &SHV_EMBED[i];
        uint8_t *plain = malloc(e->len ? e->len : 1);
        if (!plain) { plat_log("roleplay: malloc gagal saat dekripsi script tertanam"); continue; }
        aes256_ctr_crypt(shv_embed_key, e->iv, e->data, plain, e->len);
        if (shv_crc32(plain, e->len) != e->crc32) {
            plat_roleplaylog("roleplay: crc tidak cocok (script tertanam rusak atau key salah):");
            plat_roleplaylog(e->name);
            free(plain);
            continue;
        }
        run_script_buffer(e->name, (const char *)plain, e->len, "script tertanam dimuat (dekripsi):");
        memset(plain, 0, e->len);   /* higienitas: jangan tinggalkan plaintext di heap lebih lama dari perlu */
        free(plain);
        n_embedded++;
    }
    memset(shv_embed_key, 0, sizeof shv_embed_key);
#elif SHV_EMBED_KEY_EXTERNAL
    /* Key TIDAK ada di dalam .prx (lihat tools/embed_scripts_enc_nokey.py). Dibaca
     * dari file terpisah di konsol, yang kamu salin sendiri lewat FTP/GoldHEN, bukan
     * ikut ter-build ke plugin. Kalau file tidak ada/salah ukuran, script tertanam
     * dilewati (bukan crash) dan plugin lanjut ke scripts.txt/main.lua biasa. */
    char *keybuf = NULL; size_t keylen = 0;
    if (plat_read_file(SHV_DIR "/" SHV_EMBED_KEY_FILE, &keybuf, &keylen) == 0 && keylen == 32) {
        uint8_t shv_embed_key[32];
        memcpy(shv_embed_key, keybuf, 32);
        for (int i = 0; i < SHV_EMBED_N; i++) {
            if (!SHV_EMBED[i].name) continue;
            const shv_embedded *e = &SHV_EMBED[i];
            uint8_t *plain = malloc(e->len ? e->len : 1);
            if (!plain) { plat_log("roleplay: malloc gagal saat dekripsi script tertanam"); continue; }
            aes256_ctr_crypt(shv_embed_key, e->iv, e->data, plain, e->len);
            if (shv_crc32(plain, e->len) != e->crc32) {
                plat_roleplaylog("roleplay: crc tidak cocok (script tertanam rusak atau key salah):");
                plat_roleplaylog(e->name);
                free(plain);
                continue;
            }
            run_script_buffer(e->name, (const char *)plain, e->len, "script tertanam dimuat (dekripsi, key eksternal):");
            memset(plain, 0, e->len);
            free(plain);
            n_embedded++;
        }
        memset(shv_embed_key, 0, sizeof shv_embed_key);
    } else {
        plat_roleplaylog("roleplay: key eksternal " SHV_EMBED_KEY_FILE " tidak ada/tidak valid di konsol - script tertanam dilewati");
    }
    if (keybuf) { memset(keybuf, 0, keylen); free(keybuf); }
#else
    /* embedded_key.h tidak ada (build lama tanpa enkripsi) - jalankan apa adanya */
    for (int i = 0; i < SHV_EMBED_N; i++) {
        if (!SHV_EMBED[i].name) continue;
        run_script_buffer(SHV_EMBED[i].name, (const char *)SHV_EMBED[i].data, SHV_EMBED[i].len, "script tertanam dimuat:");
        n_embedded++;
    }
#endif
#endif
    if (plat_read_file(SHV_DIR "/scripts.txt", &list, &len) != 0) {
        if (!n_embedded) { plat_log("scripts.txt tidak ada, mencoba main.lua"); run_script_file("main.lua"); }
        return 0;
    }
    for (char *line = strtok(list, "\r\n"); line; line = strtok(NULL, "\r\n")) {
        while (*line == ' ' || *line == '\t') line++;
        if (!*line || *line == '#') continue;
        if (strstr(line, "..") || strchr(line, '/')) { plat_log("nama script ditolak (tidak boleh ada / atau ..):"); plat_log(line); continue; }
        if (is_embedded(line)) continue;                 /* sudah tertanam */
        run_script_file(line);
    }
    free(list);
    return 0;
}

void shv_lua_tick(uint32_t now_ms)
{
    if (!L) return;
    g_now_ms = now_ms;
    g_hook_fires = 0;
    lua_getglobal(L, "__tick");
    lua_pushinteger(L, now_ms);
    if (lua_pcall(L, 1, 0, 0) != LUA_OK) {
        const char *em = lua_tostring(L, -1);
        plat_roleplaylog("roleplay: error di tick:"); plat_roleplaylog(em ? em : "(galat bukan string)");
        lua_pop(L, 1);
    }
}

void shv_lua_shutdown(void)
{
    net_close();
    if (L) { lua_close(L); L = NULL; }
    for (int i = 0; i < MAX_BLOCKS; i++) { free(g_blocks[i].p); g_blocks[i].p = NULL; }
}
