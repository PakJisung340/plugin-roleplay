/*
 * Plugin GoldHEN (.prx): Script Hook untuk GTA V PS4, hanya story mode.
 *
 * Cara kerja:
 *  1. Thread init menunggu sampai game selesai mendaftarkan native (tabel terisi).
 *  2. Handler native GET_GAME_TIMER di tabel diganti wrapper kita (hanya menulis data,
 *     tidak ada patch kode). Script game memanggilnya hampir tiap frame, jadi wrapper
 *     jalan di thread script game dengan konteks yang benar.
 *  3. Tiap kali nilai timer berubah, wrapper menjalankan satu tick Lua.
 *
 * Asumsi yang HARUS dibuktikan di console (lihat README, bagian "Belum terbukti"):
 *  - Script game me-resolve handler dari tabel SETELAH plugin memasang hook.
 *  - plugin_load dipanggil GoldHEN (dikonfirmasi dari main.c plugin contoh, build #3).
 */
#include "offsets.h"
#include "platform.h"
#include "shv_core.h"
#include "shv_lua.h"
#include "mic.h"
#include "voice.h"
#include "net.h"

#include <stdint.h>
#include <stdio.h>
#include <GoldHEN.h>
#include <stdlib.h>
#include <string.h>

#if defined(__has_include)
# if __has_include(<plugin_common.h>)
#  include <plugin_common.h>
# endif
#endif
#ifndef attr_public
# define attr_public __attribute__((visibility("default")))
#endif
#ifndef attr_module_hidden
# define attr_module_hidden
#endif

#define WAIT_HOOK_MAX_MS 600000u
#define WAIT_TICK_MAX_S  900u

void dlc_boot_pasang(void);              /* dlc_boot.c */
void minimap_alih_pasang(void);          /* minimap_alih.c */

static shv_native_fn g_orig_timer;
static volatile int  g_started;
static volatile int  g_busy;
static volatile int  g_lua_ready;
static volatile uint32_t g_ticks;
static uint32_t      g_last_timer;
static uint32_t      g_last_frame = 0xFFFFFFFFu;
static int           g_frame_ok = 1;      /* 0 kalau GET_FRAME_COUNT tidak bisa dipanggil */

static void core_log(const char *m) { plat_log(m); }

static void timer_wrapper(shv_ctx *ctx)
{
    uint32_t t;
    g_orig_timer(ctx);                       /* hasil asli ditulis ke ctx->ret */
    if (!ctx->ret) return;
    t = (uint32_t)*(int32_t *)ctx->ret;
    if (t == g_last_timer) return;           /* timer harus berubah */
    if (g_frame_ok) {                        /* satu tick per FRAME, bukan per panggilan timer */
        uint64_t fr[8];
        if (shv_call(H_GET_FRAME_COUNT, NULL, 0, fr) != 0) { g_frame_ok = 0; plat_log("GET_FRAME_COUNT tidak tersedia; tick per perubahan timer"); }
        else {
            uint32_t fc = (uint32_t)fr[0];
            if (fc == g_last_frame) return;
            g_last_frame = fc;
        }
    }
    if (__sync_lock_test_and_set(&g_busy, 1)) return; /* cegah masuk ulang / thread lain */
    g_last_timer = t;
    if (!g_lua_ready) {
        g_lua_ready = (shv_lua_init() == 0);
        if (!g_lua_ready) plat_log("shv_lua_init gagal; script tidak jalan");
    }
    if (g_lua_ready) { shv_lua_tick(t); g_ticks++; }
    __sync_lock_release(&g_busy);
}

/* Pilih hash GET_GAME_TIMER. Build lama: hash kanonik. Build 1.57: hash berbeda, jadi pilih lewat PERILAKU:
 * handler getter variabel global yang naik ~1 ms per ms nyata. Bentuk kode saja tidak cukup unik. */
static uint64_t pick_timer_hash(void)
{
    static shv_timer_cand c[1024];
    static uint32_t v0[1024];
    static unsigned s_calls;      /* jumlah percobaan gagal berturut-turut (untuk membatasi log) */
    int nA = 0, nB = 0, n, pass = 0;
    uint64_t guess = shv_xlate(H_GET_GAME_TIMER), best = 0;
    char line[160];

    if (shv_has_native(H_GET_GAME_TIMER)) return H_GET_GAME_TIMER;
    n = shv_find_timer_candidates(c, 1024, &nA, &nB);
    /* Selama loading, counter timer belum jalan sehingga probe gagal berulang. Log hanya percobaan
     * pertama dan tiap ke-20 supaya log tidak membengkak. */
    int verbose = (s_calls % 20 == 0);
    if (verbose) {
        snprintf(line, sizeof line, "timer: %d kandidat bentuk (A=%d B=%d), tebakan crossmap=0x%llx", n, nA, nB,
                 (unsigned long long)guess);
        plat_log(line);
    }
    for (int i = 0; i < n; i++) v0[i] = *(volatile uint32_t *)c[i].counter;
    plat_sleep_ms(500);
    for (int i = 0; i < n; i++) {
        uint32_t d = *(volatile uint32_t *)c[i].counter - v0[i];
        if (d >= 350 && d <= 1500) {
            pass++;
            snprintf(line, sizeof line, "timer: lolos uji perilaku hash=0x%llx delta=%u%s",
                     (unsigned long long)c[i].hash, d, c[i].hash == guess ? " (= tebakan crossmap)" : "");
            plat_log(line);
            if (!best || c[i].hash == guess) best = c[i].hash;
        }
    }
    if (pass == 0) {
        if (verbose) {
            snprintf(line, sizeof line, "timer: 0 lolos uji perilaku (game belum berjalan/loading), percobaan ke-%u", s_calls + 1);
            plat_log(line);
        }
        s_calls++;
        return 0;
    }
    snprintf(line, sizeof line, "timer: %d lolos uji perilaku, dipakai 0x%llx (setelah %u percobaan)", pass,
             (unsigned long long)best, s_calls + 1);
    plat_log(line);
    s_calls = 0;
    return best;
}

/* ---- diagnosis build: tulis ke roleplay.log apakah byte di alamat penting cocok dengan eboot analisis (9c9b37) ---- */
typedef struct { const char *nama; unsigned long long va; unsigned n; unsigned char b[24]; } diag_sig_t;
static const diag_sig_t k_diag[] = {
    { "regnative", 0x1AB0840ULL, 20, { 0x55, 0x48, 0x89, 0xE5, 0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x53, 0x50, 0x49, 0x89, 0xF6, 0x49, 0x89, 0xFF } },
    { "timer", 0x915FB0ULL, 6, { 0x48, 0x8B, 0x07, 0x48, 0x8D, 0x0D } },
};

static void diag_build(uintptr_t base, size_t tsize, int core_ok)
{
    char line[256];
    size_t pos;
    unsigned i;

    pos = (size_t)snprintf(line, sizeof line, "roleplay: build base=0x%llx kode=0x%llx core=%s |",
                           (unsigned long long)base, (unsigned long long)tsize, core_ok ? "ok" : "gagal");
    for (i = 0; i < sizeof k_diag / sizeof k_diag[0] && pos + 24 < sizeof line; i++) {
        const diag_sig_t *s = &k_diag[i];
        const char *hasil;
        if (!core_ok || !base) hasil = "dilewati";                                      /* base belum tentu benar: jangan baca memori */
        else if (s->va + s->n > (unsigned long long)tsize) hasil = "diluar";           /* di luar segmen kode: tidak dibaca */
        else hasil = memcmp((const void *)(base + (uintptr_t)s->va), s->b, s->n) == 0 ? "cocok" : "beda";
        pos += (size_t)snprintf(line + pos, sizeof line - pos, " %s=%s", s->nama, hasil);
    }
    {
        char dlc[96];
        if (core_ok) shv_dlc_diag(dlc, sizeof dlc); else snprintf(dlc, sizeof dlc, "dilewati");
        snprintf(line + pos, sizeof line - pos, " | dlc: %s", dlc);
    }
    plat_roleplaylog(line);
}

/* GTA V "Jisung Patch" 1.59 (bisa dilonggarkan lewat server.cfg "cek_versi 0"). Versi diminta ke GoldHEN (berasal dari APP_VER di param.sfo patch).
 * struct proc_info dan sys_sdk_proc_info() berasal dari GoldHEN.h (libGoldHEN_Hook). */
static int patch_jisung(int *title_ok)
{
    struct proc_info info;
    memset(&info, 0, sizeof info);
    int r = sys_sdk_proc_info(&info);
    char line[128];
    snprintf(line, sizeof line, "patch: r=%d titleid=%.15s versi=%.5s", r, info.titleid, info.version);
    plat_log(line);
    *title_ok = r == 0 && (strncmp(info.titleid, "CUSA00419", 9) == 0 || strncmp(info.titleid, "CUSA00411", 9) == 0);
    return *title_ok && strncmp(info.version, "01.59", 5) == 0;
}

/* samakan dengan SERVER_IP dan PORT di scripts/embed/roleplay.lua */
#define SERVER_IP_BAWAAN   "116.212.73.219"
#define SERVER_PORT_BAWAAN 47777

/* Tanya relay apakah cek versi dimatikan. Hanya dipanggil kalau versi bukan 1.59.
 * Return 1 hanya kalau relay menjawab "MABAR1V0"; tidak ada jawaban = cek tetap ON. */
static int cek_versi_dimatikan(void)
{
    char ip[16], *isi = NULL, buf[2048];
    size_t len = 0;
    int port = SERVER_PORT_BAWAAN;

    snprintf(ip, sizeof ip, "%s", SERVER_IP_BAWAAN);
    if (plat_read_file(ROLEPLAY_LOG_DIR "/mabar_server.txt", &isi, &len) == 0) {
        unsigned a, b, c, d, p = 0;
        const char *s = isi;
        while (*s && (*s < '0' || *s > '9')) s++;
        int n = sscanf(s, "%3u.%3u.%3u.%3u:%5u", &a, &b, &c, &d, &p);
        if (n >= 4 && a <= 255 && b <= 255 && c <= 255 && d <= 255) {
            snprintf(ip, sizeof ip, "%u.%u.%u.%u", a, b, c, d);
            if (n == 5 && p >= 1 && p <= 65535) port = (int)p;
        }
        free(isi);
    }

    for (int coba = 0; coba < 10; coba++) {          /* jaringan bisa belum siap saat game baru dibuka */
        if (net_open(ip, port, 0) == 0) {
            net_send("MABAR1V?", 8);
            for (int i = 0; i < 10; i++) {
                plat_sleep_ms(100);
                int r = net_recv(buf, sizeof buf, NULL, 0);
                if (r == 8 && memcmp(buf, "MABAR1V", 7) == 0) {
                    int mati = buf[7] == '0';
                    net_close();
                    return mati;
                }
            }
            net_close();
        } else {
            plat_sleep_ms(1000);
        }
    }
    plat_log("cek_versi: relay tidak menjawab, cek versi tetap ON");
    return 0;
}

static void *init_thread(void *arg)
{
    unsigned waited_ms = 0;
    int hooked = 0;
    int core_ok = 0;
    char line[96];
    (void)arg;

    plat_log("=== roleplay start (CUSA00419/CUSA00411; layout v2 build 1.57 + v1 cadangan) ===");
    if (!plat_log_ok())
        plat_notify("Roleplay: log tidak bisa ditulis ke\n/data/GoldHEN/scripthook\nCoded by Said Awali");
    int title_ok = 0;
    if (!patch_jisung(&title_ok) && !(title_ok && cek_versi_dimatikan())) {
        plat_log("berhenti: bukan GTA V Jisung Patch 1.59 (versi dari GoldHEN bukan 01.59)");
        plat_notify("Roleplay hanya untuk\nGTA V Jisung Patch 1.59\nCoded by Said Awali");
        return NULL;
    }
    {
        uintptr_t base = 0; size_t tsize = 0;
        plat_main_module(&base, &tsize);
        core_ok = (shv_core_init_auto(base, tsize, core_log) == 0);
        diag_build(base, tsize, core_ok);
        if (!core_ok) plat_diag(base, tsize);
    }
    if (!core_ok) {
        char msg[400];
        plat_log("berhenti: layout game tidak ditemukan. Lihat docs/ANALISIS.md dan README.");
        /* diagnosis ikut ditampilkan di layar karena log belum tentu bisa ditulis */
        snprintf(msg, sizeof msg, "Roleplay tidak cocok dengan versi game ini\n%s\nCoded by Said Awali",
                 shv_last_diag());
        plat_notify(msg);
        return NULL;
    }

    /* Tabel native diisi saat init engine. Tunggu sampai terisi, lalu pilih native timer.
     * waited_ms menghitung waktu NYATA (semua sleep dijumlahkan). Batas 10 menit karena loading
     * ke story mode bisa lebih dari 3 menit. */
    {
        uint64_t th = 0;
        int settled = 0;
        while (waited_ms < WAIT_HOOK_MAX_MS) {
            if (shv_native_count() >= 3000 || shv_has_native(H_GET_GAME_TIMER)) {
                if (!settled) { plat_sleep_ms(1500); waited_ms += 1500; settled = 1; } /* registrasi selesai */
                th = pick_timer_hash();           /* sudah termasuk sleep 500 ms uji perilaku */
                waited_ms += 500;
                if (th && shv_hook_native(th, timer_wrapper, &g_orig_timer) == 0) { hooked = 1; break; }
            }
            plat_sleep_ms(500);
            waited_ms += 500;
        }
    }
    if (!hooked) {
        plat_log("berhenti: native timer tidak ditemukan / tidak bisa di-hook dalam 10 menit");
        plat_notify("Roleplay gagal dimuat\nCoded by Said Awali");
        return NULL;
    }
    snprintf(line, sizeof line, "hook dipasang setelah %u ms menunggu", waited_ms);
    plat_log(line);
    plat_notify("Roleplay aktif\nCoded by Said Awali");
    mic_start();
    voice_start();

    /* Pengawas: hook baru dipanggil setelah game masuk dunia (bukan saat loading), jadi tunggu cukup lama
     * sebelum curiga. 120 detik terlalu pendek dan memicu peringatan palsu. */
    for (unsigned sec = 0; sec < WAIT_TICK_MAX_S; sec++) {
        plat_sleep_ms(1000);
        if (g_ticks > 0) {
            snprintf(line, sizeof line, "tick aktif: script mulai berjalan (%u detik setelah hook)", sec + 1);
            plat_log(line);
            return NULL;
        }
    }
    plat_log("PERINGATAN: hook terpasang tapi belum ada tick setelah 15 menit. Kemungkinan game masih di menu/loading, "
             "atau script game sudah men-cache handler lama (README bagian 'Belum terbukti' langkah 2).");
    return NULL;
}

/* Metadata yang dibaca GoldHEN (sama seperti plugin contoh di GoldHEN_Plugins_Repository). */
attr_public const char *g_pluginName = "roleplay";
attr_public const char *g_pluginDesc = "Script Hook (Lua) untuk GTA V PS4, story mode";
attr_public const char *g_pluginAuth = "Said Awali";
attr_public unsigned int g_pluginVersion = 0x00000100; /* 1.00 */

/* Titik masuk sebenarnya: GoldHEN memanggil plugin_load saat plugin dimuat di proses game.
 * module_start/module_stop di plugin contoh hanya "return 0", jadi dibuat sama. */
int attr_public plugin_load(int argc, const char *argv[])
{
    (void)argc; (void)argv;
    if (__sync_lock_test_and_set(&g_started, 1)) return 0;   /* cegah thread init ganda */
    minimap_alih_pasang();
    dlc_boot_pasang();                                       /* matikan lewat dlc_boot_off.txt */
    return plat_start_thread(init_thread, NULL) == 0 ? 0 : -1;
}

int attr_public plugin_unload(int argc, const char *argv[])
{
    (void)argc; (void)argv;
    mic_stop();
    voice_stop();
    shv_unhook_all();
    shv_lua_shutdown();
    return 0;
}

int attr_module_hidden module_start(long argc, const void *args)
{
    (void)argc; (void)args;
    return 0;
}

int attr_module_hidden module_stop(long argc, const void *args)
{
    (void)argc; (void)args;
    return 0;
}
