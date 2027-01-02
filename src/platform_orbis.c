/*
 * Lapisan platform PS4 (OpenOrbis + GoldHEN Plugin SDK).
 *
 * PERHATIAN: file ini BELUM dikompilasi atau diuji. Saya tidak punya OpenOrbis
 * di sesi tempat ini dibuat, dan dokumentasi GoldHEN untuk signature
 * module_start serta API hook tidak sempat terbaca. Fungsi di bawah memakai
 * nama API libkernel standar (scePthreadCreate, sceKernelUsleep) dan libc.
 * Kalau compiler protes, sesuaikan di sini saja; file lain tidak bergantung SDK.
 */
#include <unistd.h>
#include "platform.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/*
 * Header OpenOrbis v0.5.4 tidak mendeklarasikan tipe ScePthread (build #2 gagal di sini),
 * jadi dua fungsi libkernel dideklarasikan sendiri dengan nama lokal; __asm__ menjaga
 * nama simbol aslinya untuk linker. Nama lokal berbeda mencegah konflik dengan header.
 */
extern int shv_pthread_create(void **thread, const void *attr, void *(*entry)(void *),
                              void *arg, const char *name) __asm__("scePthreadCreate");
extern int shv_usleep(unsigned int usec) __asm__("sceKernelUsleep");

/*
 * Header OpenOrbis memetakan errno ke __errno_location(), tetapi libSceLibcInternal
 * (yang ditautkan Makefile kerangka GoldHEN) tidak mengekspornya: build #4 gagal di tahap
 * link hanya karena simbol ini, dipakai oleh lauxlib.c (luaL_fileresult dkk., tidak kita pakai).
 * Sediakan sendiri; hidden supaya tidak keluar sebagai ekspor modul.
 */
static int g_shv_errno;
__attribute__((visibility("hidden"))) int *__errno_location(void)
{
    return &g_shv_errno;
}

/*
 * Base eboot. Pada PS4 retail, modul utama (eboot.bin) umumnya dimuat di 0x400000
 * (dipakai juga oleh cheat GoldHEN: "eboot.bin + offset"). Kalau base di console
 * kamu beda, taruh angkanya (misalnya 0x400000) di SHV_DIR/base.txt.
 * Signature byte dicek di shv_core_init, jadi base yang salah akan ditolak
 * dengan pesan di log, bukan dipakai diam-diam.
 */
/*
 * Daftar modul proses (libkernel). Tata letak SceKernelModuleInfo dari kode homebrew PS4
 * (ukuran total 0x160 byte). BELUM diuji di console; kalau hasilnya gagal, jatuh ke 0x400000
 * dan semua modul yang terbaca dikirim ke plat_log untuk diagnosis.
 */
extern int shv_get_module_list(int *handles, size_t num, size_t *actual) __asm__("sceKernelGetModuleList");
extern int shv_get_module_info(int handle, void *info) __asm__("sceKernelGetModuleInfo");

typedef struct { void *address; unsigned int size; int prot; } shv_modseg;
typedef struct {
    size_t size;
    char name[256];
    shv_modseg seg[4];
    unsigned int seg_count;
    unsigned char fingerprint[20];
} shv_modinfo;

void plat_main_module(uintptr_t *base_out, size_t *size_out)
{
    char *buf = NULL; size_t len = 0;
    uintptr_t base = 0, first_base = 0;
    size_t tsize = 0, first_size = 0;
    int handles[256];
    size_t n = 0;
    char line[256];

    /* 1. override manual */
    if (plat_read_file(SHV_DIR "/base.txt", &buf, &len) == 0) {
        unsigned long long v = strtoull(buf, NULL, 0);
        free(buf);
        if (v) {
            snprintf(line, sizeof line, "base dari base.txt: 0x%llx", v);
            plat_log(line);
            *base_out = (uintptr_t)v;
            *size_out = 0x27AAC0CUL;      /* ukuran segmen kode eboot analisis: pasti terbaca */
            return;
        }
    }

    /* 2. tanya sistem: modul bernama eboot */
    memset(handles, 0, sizeof handles);
    if (shv_get_module_list(handles, 256, &n) == 0) {
        for (size_t i = 0; i < n && i < 256; i++) {
            shv_modinfo mi;
            memset(&mi, 0, sizeof mi);
            mi.size = sizeof mi;
            if (shv_get_module_info(handles[i], &mi) != 0) continue;
            mi.name[sizeof mi.name - 1] = 0;
            snprintf(line, sizeof line, "modul[%u] handle=%d nama=%s seg0=0x%llx size=0x%x segmen=%u",
                     (unsigned)i, handles[i], mi.name, (unsigned long long)(uintptr_t)mi.seg[0].address,
                     mi.seg[0].size, mi.seg_count);
            plat_log(line);
            if (i == 0 || strstr(mi.name, "eboot")) {
                for (unsigned k = 0; k < mi.seg_count && k < 4; k++) {
                    snprintf(line, sizeof line, "  seg[%u] addr=0x%llx size=0x%x prot=%d", k,
                             (unsigned long long)(uintptr_t)mi.seg[k].address, mi.seg[k].size, mi.seg[k].prot);
                    plat_log(line);
                }
            }
            if (!first_base) { first_base = (uintptr_t)mi.seg[0].address; first_size = mi.seg[0].size; }
            if (!base && strstr(mi.name, "eboot")) { base = (uintptr_t)mi.seg[0].address; tsize = mi.seg[0].size; }
        }
    } else {
        plat_log("sceKernelGetModuleList gagal");
    }

    if (!base) { base = first_base; tsize = first_size; }   /* modul pertama = executable utama */
    if (!base) { plat_log("base tidak terbaca dari sistem, memakai 0x400000"); base = 0x400000; }
    if (!tsize) tsize = 0x27AAC0CUL;
    snprintf(line, sizeof line, "base dipakai: 0x%llx, ukuran kode: 0x%llx",
             (unsigned long long)base, (unsigned long long)tsize);
    plat_log(line);
    *base_out = base;
    *size_out = tsize;
}

/*
 * Notifikasi layar lewat sceKernelSendNotificationRequest (libkernel). Tata letak struct
 * diambil dari kode homebrew PS4 yang umum dipakai, BELUM diuji di console ini; kalau salah,
 * paling buruk notifikasi tidak muncul. URI ikon sama dengan TEX_ICON_SYSTEM di
 * plugin_common.h milik GoldHEN.
 */
extern int shv_send_notification(int device, void *req, size_t size, int blocking)
    __asm__("sceKernelSendNotificationRequest");

typedef struct {
    int type, reqId, priority, msgId, targetId, userId, unk1, unk2, appId, errorNum, unk3;
    unsigned char useIconImageUri;
    char message[1024];
    char iconImageUri[1024];
    char unk[1024];
} shv_notify_req;

/*
 * Ikon notifikasi kustom: icon0.png ditanam di dalam .prx (src/embedded_icon.h, dibuat oleh
 * tools/embed_icon.py) lalu ditulis ke SHV_DIR/icon0.png sekali per sesi, karena notifikasi
 * sistem membaca ikon dari path file. Kalau penulisan gagal, dipakai ikon bawaan sistem.
 */
#include "embedded_icon.h"
#define SHV_NOTIFY_ICON SHV_DIR "/icon0.png"

static int notify_icon_ready(void)
{
    static int state = -1; /* -1 belum dicek, 0 gagal, 1 siap */
    if (state < 0) {
        FILE *f = fopen(SHV_NOTIFY_ICON, "rb");
        long sz = -1;
        if (f) {
            if (fseek(f, 0, SEEK_END) == 0) sz = ftell(f);
            fclose(f);
        }
        if (sz == (long)SHV_ICON_LEN) state = 1;
        else state = (plat_write_file(SHV_NOTIFY_ICON, (const char *)SHV_ICON, SHV_ICON_LEN) == 0) ? 1 : 0;
        plat_log(state ? "ikon notifikasi siap: " SHV_NOTIFY_ICON : "ikon notifikasi GAGAL ditulis, pakai ikon bawaan sistem");
    }
    return state;
}

void plat_notify(const char *msg)
{
    shv_notify_req req;
    memset(&req, 0, sizeof req);
    req.type = 0;
    req.targetId = -1;
    req.useIconImageUri = 1;
    snprintf(req.message, sizeof req.message, "%s", msg);
    {
        /* Uji tanpa build ulang: kalau SHV_DIR/icon_uri.txt ada, baris pertamanya dipakai sebagai URI ikon. */
        static char ovr[512];
        static int ovr_state = -1;               /* -1 belum dicek, 0 tidak ada, 1 ada */
        if (ovr_state < 0) {
            char *b = NULL; size_t bl = 0;
            ovr_state = 0;
            if (plat_read_file(SHV_DIR "/icon_uri.txt", &b, &bl) == 0) {
                size_t k = 0;
                while (k < bl && k < sizeof ovr - 1 && b[k] != '\r' && b[k] != '\n') { ovr[k] = b[k]; k++; }
                ovr[k] = 0;
                free(b);
                if (k) { ovr_state = 1; plat_log("icon_uri.txt dipakai sebagai URI ikon"); }
            }
        }
        if (ovr_state == 1)
            snprintf(req.iconImageUri, sizeof req.iconImageUri, "%s", ovr);
        else
            snprintf(req.iconImageUri, sizeof req.iconImageUri, "%s",
                     notify_icon_ready() ? SHV_NOTIFY_ICON : "cxml://psnotification/tex_icon_system");
    }
    {
        int r = shv_send_notification(0, &req, sizeof req, 0);
        char ln[200];
        snprintf(ln, sizeof ln, "notifikasi dikirim: hasil=%d ikon=%s", r, req.iconImageUri);
        plat_log(ln);
    }
}

int plat_start_thread(void *(*fn)(void *), void *arg)
{
    void *t = NULL; /* ScePthread adalah pointer ke struct thread */
    return shv_pthread_create(&t, NULL, fn, arg, "shv_init") == 0 ? 0 : -1;
}

void plat_sleep_ms(unsigned ms)
{
    shv_usleep(ms * 1000u);
}

extern int shv_mkdir(const char *path, int mode) __asm__("sceKernelMkdir");

/* scripthook.log dan crash.log ditiadakan. Fungsinya dibiarkan kosong supaya pemanggil tidak perlu diubah. */
int plat_log_ok(void) { return 1; }
void plat_log(const char *msg) { (void)msg; }

/* Semua pesan roleplay. Kalau > 256 KB saat start, log lama pindah ke roleplay.old.log. */
void plat_roleplaylog(const char *msg)
{
    static int started;
    FILE *f;
    if (!started) {
        long sz = 0;
        started = 1;
        shv_mkdir("/data/GoldHEN", 0777);       /* sudah ada = abaikan error */
        shv_mkdir(ROLEPLAY_LOG_DIR, 0777);
        f = fopen(ROLEPLAY_LOG_DIR "/roleplay.log", "rb");
        if (f) {
            if (fseek(f, 0, SEEK_END) == 0) sz = ftell(f);
            fclose(f);
        }
        if (sz > 256 * 1024) {
            remove(ROLEPLAY_LOG_DIR "/roleplay.old.log");
            rename(ROLEPLAY_LOG_DIR "/roleplay.log", ROLEPLAY_LOG_DIR "/roleplay.old.log");
        }
    }
    f = fopen(ROLEPLAY_LOG_DIR "/roleplay.log", "a");
    if (!f) return;
    fputs(msg, f);
    fputc('\n', f);
    fclose(f);
}

extern int shv_flex_free(size_t *size) __asm__("sceKernelAvailableFlexibleMemorySize");
extern int shv_direct_free(int64_t start, int64_t end, size_t align, int64_t *phys, size_t *size)
    __asm__("sceKernelAvailableDirectMemorySize");
extern size_t shv_direct_total(void) __asm__("sceKernelGetDirectMemorySize");

void plat_meminfo(long long *flex, long long *direct)
{
    size_t f = 0, d = 0;
    int64_t phys = 0;
    *flex = shv_flex_free(&f) == 0 ? (long long)f : -1;
    /* direct: blok bebas TERBESAR, bukan total sisa */
    *direct = shv_direct_free(0, (int64_t)shv_direct_total(), 0, &phys, &d) == 0 ? (long long)d : -1;
}

/* Catatan crash: baris ditulis dan ditutup SEBELUM native berisiko dipanggil. Log sesi sebelumnya jadi crash.old.log. */
void plat_crashlog(const char *msg)
{
    static int started;
    FILE *f;
    if (!started) {
        started = 1;
        shv_mkdir("/data/GoldHEN", 0777);
        shv_mkdir(ROLEPLAY_LOG_DIR, 0777);
        remove(ROLEPLAY_LOG_DIR "/crash.old.log");
        rename(ROLEPLAY_LOG_DIR "/crash.log", ROLEPLAY_LOG_DIR "/crash.old.log");
    }
    f = fopen(ROLEPLAY_LOG_DIR "/crash.log", "a");
    if (!f) return;
    fputs(msg, f);
    fputc('\n', f);
    fclose(f);
}

int plat_read_file(const char *path, char **buf, size_t *len)
{
    FILE *f = fopen(path, "rb");
    long n;
    char *b;
    if (!f) return -1;
    fseek(f, 0, SEEK_END);
    n = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (n < 0 || n > (8 * 1024 * 1024)) { fclose(f); return -1; }
    b = (char *)malloc((size_t)n + 1);
    if (!b) { fclose(f); return -1; }
    if (fread(b, 1, (size_t)n, f) != (size_t)n) { free(b); fclose(f); return -1; }
    b[n] = 0;
    fclose(f);
    *buf = b;
    if (len) *len = (size_t)n;
    return 0;
}


/*
 * Diagnosis saat layout tidak ditemukan: cari hash native sebagai byte mentah di segmen kode
 * yang berjalan, catat konteksnya, dan (kalau ada SHV_DIR/dump.txt) simpan segmen itu ke
 * SHV_DIR/eboot_mem.bin supaya bisa dianalisis ulang. Hanya membaca memori yang sudah terbaca.
 */
static void hexline(const unsigned char *p, size_t n, char *out, size_t cap)
{
    size_t o = 0;
    for (size_t i = 0; i < n && o + 4 < cap; i++) o += (size_t)snprintf(out + o, cap - o, "%02x ", p[i]);
    out[o] = 0;
}

void plat_diag(uintptr_t base, size_t size)
{
    static const struct { const char *name; unsigned char b[8]; } pats[] = {
        { "GET_GAME_TIMER", {0x63,0x84,0x62,0x45,0x00,0x7B,0xD2,0x9C} },
        { "PLAYER_PED_ID",  {0xA6,0x88,0xE9,0x74,0xFC,0x58,0x09,0xD8} },
        { "GET_ENTITY_COORDS", {0x5A,0x0D,0x96,0x40,0x0D,0x77,0xEF,0x3F} },
    };
    const unsigned char *m = (const unsigned char *)base;
    char line[400], hx[200];
    unsigned int dumped = 0;
    char *buf = NULL; size_t len = 0;

    snprintf(line, sizeof line, "diag: 16 byte awal modul: ");
    hexline(m, 16, hx, sizeof hx);
    strncat(line, hx, sizeof line - strlen(line) - 1);
    plat_log(line);

    for (unsigned k = 0; k < 3; k++) {
        unsigned hits8 = 0, hits4 = 0;
        for (size_t i = 0; i + 8 <= size; i++) {
            if (m[i] != pats[k].b[0]) continue;
            if (memcmp(m + i, pats[k].b, 4) == 0) {
                hits4++;
                if (memcmp(m + i, pats[k].b, 8) == 0) {
                    hits8++;
                    if (hits8 <= 4 && i >= 16 && i + 24 <= size) {
                        snprintf(line, sizeof line, "diag: %s ketemu di +0x%llx : ", pats[k].name, (unsigned long long)i);
                        hexline(m + i - 16, 40, hx, sizeof hx);
                        strncat(line, hx, sizeof line - strlen(line) - 1);
                        plat_log(line);
                    }
                }
            }
        }
        snprintf(line, sizeof line, "diag: %s byte-penuh=%u 4-byte-rendah=%u", pats[k].name, hits8, hits4);
        plat_log(line);
    }

    if (plat_read_file(SHV_DIR "/dump.txt", &buf, &len) == 0) {
        free(buf);
        FILE *f = fopen(SHV_DIR "/eboot_mem.bin", "wb");
        if (f) {
            size_t off = 0;
            while (off < size) {
                size_t n = size - off > 0x100000 ? 0x100000 : size - off;
                if (fwrite(m + off, 1, n, f) != n) break;
                off += n;
            }
            fclose(f);
            dumped = (unsigned)(off >> 20);
        }
        snprintf(line, sizeof line, "diag: dump selesai %u MB ke eboot_mem.bin", dumped);
        plat_log(line);
    } else {
        plat_log("diag: buat file dump.txt di folder scripthook untuk menyimpan dump kode (eboot_mem.bin)");
    }
}


/* Tulis file untuk fitur ekspor (native.writefile). Folder cinema dibuat kalau belum ada. */
int plat_write_file(const char *path, const char *data, size_t len)
{
    FILE *f;
    shv_mkdir(SHV_DIR, 0777);
    shv_mkdir(SHV_DIR "/cinema", 0777);
    shv_mkdir(ROLEPLAY_LOG_DIR, 0777);
    f = fopen(path, "wb");
    if (!f) return -1;
    if (len && fwrite(data, 1, len, f) != len) { fclose(f); return -1; }
    fclose(f);
    return 0;
}


/* Paket DLC hasil unduhan dari relay, cara Orbx Engine v1.4:
 *   file  : /data/orbx/gta/rpf/dlc_addon/<nama>/dlc.rpf
 *   daftar: /data/orbx/gta/dlclist.xml harus berisi <Item>/data/orbx/gta/rpf/dlc_addon/<nama>/</Item>
 * Pack dimuat engine saat game dijalankan (bukan saat game berjalan), jadi unduhan baru dipakai setelah game dijalankan ulang. */
#define ORBX_DLC_BASE  "/data/orbx/gta/rpf/dlc_addon"
#define ORBX_DLCLIST   "/data/orbx/gta/dlclist.xml"

int plat_simpan_dlc(const char *nama, const char *data, size_t len, int orbx)
{
    char dir[160], path[192];
    FILE *f;
    if (orbx) {
        snprintf(dir, sizeof dir, ORBX_DLC_BASE "/%s", nama);
        shv_mkdir("/data/orbx", 0777);
        shv_mkdir("/data/orbx/gta", 0777);
        shv_mkdir("/data/orbx/gta/rpf", 0777);
        shv_mkdir(ORBX_DLC_BASE, 0777);
    } else {
        snprintf(dir, sizeof dir, ROLEPLAY_LOG_DIR "/dlc/%s", nama);
        shv_mkdir("/data/GoldHEN", 0777);
        shv_mkdir(ROLEPLAY_LOG_DIR, 0777);
        shv_mkdir(ROLEPLAY_LOG_DIR "/dlc", 0777);
    }
    shv_mkdir(dir, 0777);
    snprintf(path, sizeof path, "%s/dlc.rpf", dir);
    f = fopen(path, "wb");
    if (!f) return -1;
    if (len && fwrite(data, 1, len, f) != len) { fclose(f); return -1; }
    fclose(f);
    return 0;
}

static void dlc_dir_siap(const char *nama, int orbx, char *dir, size_t n)
{
    if (orbx) {
        snprintf(dir, n, ORBX_DLC_BASE "/%s", nama);
        shv_mkdir("/data/orbx", 0777);
        shv_mkdir("/data/orbx/gta", 0777);
        shv_mkdir("/data/orbx/gta/rpf", 0777);
        shv_mkdir(ORBX_DLC_BASE, 0777);
    } else {
        snprintf(dir, n, ROLEPLAY_LOG_DIR "/dlc/%s", nama);
        shv_mkdir("/data/GoldHEN", 0777);
        shv_mkdir(ROLEPLAY_LOG_DIR, 0777);
        shv_mkdir(ROLEPLAY_LOG_DIR "/dlc", 0777);
    }
    shv_mkdir(dir, 0777);
}

int plat_dlc_mulai(const char *nama, int orbx)
{
    char dir[160], path[192];
    dlc_dir_siap(nama, orbx, dir, sizeof dir);
    snprintf(path, sizeof path, "%s/dlc.tmp", dir);
    remove(path);
    return 0;
}

int plat_dlc_tulis(const char *nama, size_t offset, const char *data, size_t len, int orbx)
{
    char dir[160], path[192];
    FILE *f;
    dlc_dir_siap(nama, orbx, dir, sizeof dir);
    snprintf(path, sizeof path, "%s/dlc.tmp", dir);
    f = fopen(path, "r+b");
    if (!f) f = fopen(path, "w+b");
    if (!f) return -1;
    if (fseek(f, (long)offset, SEEK_SET) != 0) { fclose(f); return -1; }
    if (len && fwrite(data, 1, len, f) != len) { fclose(f); return -1; }
    fclose(f);
    return 0;
}

int plat_dlc_tutup(const char *nama, uint32_t crc_want, int orbx, size_t *len_out)
{
    static unsigned char buf[16384];            /* static: tidak memakai stack / heap Lua */
    char dir[160], tmp[192], dst[192];
    FILE *f;
    uint32_t c = 0xFFFFFFFFu;
    size_t n, i, total = 0;
    int k;
    dlc_dir_siap(nama, orbx, dir, sizeof dir);
    snprintf(tmp, sizeof tmp, "%s/dlc.tmp", dir);
    snprintf(dst, sizeof dst, "%s/dlc.rpf", dir);
    f = fopen(tmp, "rb");
    if (!f) return -1;
    while ((n = fread(buf, 1, sizeof buf, f)) > 0) {
        total += n;
        for (i = 0; i < n; i++) { c ^= buf[i]; for (k = 0; k < 8; k++) c = (c >> 1) ^ (0xEDB88320u & (0u - (c & 1u))); }
    }
    fclose(f);
    if (len_out) *len_out = total;
    if (total < 16 || total > 64u * 1024u * 1024u) return -2;
    if (~c != crc_want) return -3;
    remove(dst);
    if (rename(tmp, dst) != 0) return -4;
    return 0;
}

/* Hapus dlc.rpf dan dlc.tmp milik satu paket. 0 = dlc.rpf sudah tidak ada. */
int plat_dlc_hapus(const char *nama, int orbx)
{
    char dir[160], path[200];
    dlc_dir_siap(nama, orbx, dir, sizeof dir);
    snprintf(path, sizeof path, "%s/dlc.tmp", dir);
    unlink(path);
    snprintf(path, sizeof path, "%s/dlc.rpf", dir);
    unlink(path);
    rmdir(dir);
    return plat_ada_dlc(nama, orbx) ? -1 : 0;
}

int plat_ada_dlc(const char *nama, int orbx)
{
    char path[192];
    FILE *f;
    if (orbx) snprintf(path, sizeof path, ORBX_DLC_BASE "/%s/dlc.rpf", nama);
    else      snprintf(path, sizeof path, ROLEPLAY_LOG_DIR "/dlc/%s/dlc.rpf", nama);
    f = fopen(path, "rb");
    if (!f) return 0;
    fclose(f);
    return 1;
}

/* Pastikan dlclist.xml Orbx memuat pack ini. Return 0 = baru ditambahkan, 1 = sudah ada, -1 = dlclist.xml tidak ada (Orbx 1.4 belum terpasang), -2 = gagal menulis. */
int plat_orbx_dlclist(const char *nama)
{
    char item[200], *buf = NULL, *pos;
    size_t len = 0, il;
    FILE *f;
    snprintf(item, sizeof item, ORBX_DLC_BASE "/%s/", nama);
    if (plat_read_file(ORBX_DLCLIST, &buf, &len) != 0) return -1;
    if (strstr(buf, item)) { free(buf); return 1; }
    pos = strstr(buf, "</Paths>");
    if (!pos) { free(buf); return -2; }
    f = fopen(ORBX_DLCLIST, "wb");
    if (!f) { free(buf); return -2; }
    il = strlen(item);
    fwrite(buf, 1, (size_t)(pos - buf), f);
    fwrite("\t<Item>", 1, 7, f); fwrite(item, 1, il, f); fwrite("</Item>\r", 1, 8, f);
    fwrite(pos, 1, len - (size_t)(pos - buf), f);
    fclose(f);
    free(buf);
    return 0;
}

/* Daftar nama modul yang sedang dimuat (untuk memeriksa PRX asing di sesi Roleplay). */
int plat_module_names(char *out, size_t n)
{
    int handles[256];
    size_t cnt = 0, used = 0;
    int found = 0;
    if (!out || n < 2) return -1;
    out[0] = 0;
    memset(handles, 0, sizeof handles);
    if (shv_get_module_list(handles, 256, &cnt) != 0) return -1;
    for (size_t i = 0; i < cnt && i < 256; i++) {
        shv_modinfo mi;
        size_t l;
        memset(&mi, 0, sizeof mi);
        mi.size = sizeof mi;
        if (shv_get_module_info(handles[i], &mi) != 0) continue;
        /* lewati plugin ini sendiri (apa pun nama modulnya), supaya tidak memblokir diri sendiri */
        {
            uintptr_t self = (uintptr_t)&plat_module_names;
            int ini_saya = 0;
            for (unsigned k = 0; k < mi.seg_count && k < 4; k++) {
                uintptr_t a = (uintptr_t)mi.seg[k].address;
                if (self >= a && self < a + mi.seg[k].size) ini_saya = 1;
            }
            if (ini_saya) continue;
        }
        mi.name[sizeof mi.name - 1] = 0;
        l = strlen(mi.name);
        if (used + l + 2 > n) break;
        memcpy(out + used, mi.name, l);
        used += l;
        out[used++] = '\n';
        out[used] = 0;
        found++;
    }
    return found;
}
