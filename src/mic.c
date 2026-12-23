/*
 * Uji mikrofon (headset di stik) dengan push-to-talk (trackpad = jarak dekat, D-pad kiri = radio). BELUM diuji di console.
 * Suara hanya dibaca selama tombol ditahan, tidak disimpan. Sampel dikumpulkan per 1024 dan dikirim lewat voice.c
 * (voice chat jarak dekat lewat relay).
 *
 * libScePad, libSceAudioIn, libSceUserService dimuat saat jalan (bukan ditautkan), supaya
 * kegagalan di sini tidak membuat seluruh plugin gagal dimuat.
 */
#include "mic.h"
#include "platform.h"
#include "voice.h"

#include <stdint.h>
#include <stdio.h>

extern int shv_load_module(const char *path, size_t argc, const void *argv, uint32_t flags, const void *opt, int *res)
    __asm__("sceKernelLoadStartModule");
extern int shv_dlsym(int handle, const char *symbol, void **out) __asm__("sceKernelDlsym");
extern const char *shv_sandbox_word(void) __asm__("sceKernelGetFsSandboxRandomWord");

#define PAD_TOUCH_BUTTON 0x100000u
#define PAD_LEFT         0x80u
#define PAD_L1           0x400u
#define AUDIO_TYPE_VOICE 0
#define AUDIO_S16_MONO   0
#define BLOK             256      /* sampel per baca: 16 ms pada 16 kHz */

/* Tata letak OrbisPadData (OpenOrbis, orbis/_types/pad.h). */
typedef struct { uint16_t x, y; uint8_t finger, pad[3]; } pad_touch;
typedef struct {
    uint32_t buttons;
    uint8_t  lx, ly, rx, ry, l2, r2;
    uint16_t padding;
    float    orientation[4], acceleration[3], angular[3];
    uint8_t  fingers, pad1[3];
    uint32_t pad2;
    pad_touch touch[2];
    uint8_t  sisa[128];           /* field lain; dilebihkan supaya aman */
} pad_data;

static int (*p_user)(int32_t *);
static int (*p_pad_handle)(int32_t, uint32_t, uint32_t);
static int (*p_pad_read)(int32_t, pad_data *);
static int (*p_in_open)(int32_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
static int (*p_in_input)(int32_t, void *);
static int (*p_in_close)(int32_t);
static int (*p_in_silent)(int32_t);

static volatile int g_ptt, g_stop, g_aktif, g_radio_boleh;

void mic_set_aktif(int on) { g_aktif = on; voice_set_aktif(on); }
void mic_set_radio(int boleh) { g_radio_boleh = boleh; }   /* diatur radio.lua */

int  mic_ptt(void)  { return g_ptt; }
void mic_stop(void) { g_stop = 1; g_ptt = 0; plat_sleep_ms(100); }

static void catat(const char *apa, int nilai)
{
    char line[160];
    snprintf(line, sizeof line, "roleplay mic: %s (0x%08X)", apa, (unsigned)nilai);
    plat_roleplaylog(line);
}

static int muat(const char *nama)
{
    char path[160];
    const char *word = shv_sandbox_word();
    int h = -1;
    if (word) {
        snprintf(path, sizeof path, "/%s/common/lib/%s", word, nama);
        h = shv_load_module(path, 0, NULL, 0, NULL, NULL);
    }
    if (h < 0) {
        snprintf(path, sizeof path, "/system/common/lib/%s", nama);
        h = shv_load_module(path, 0, NULL, 0, NULL, NULL);
    }
    if (h < 0) catat(nama, h);
    return h;
}

static int ambil(int h, const char *nama, void *out)
{
    void *p = NULL;
    int r = shv_dlsym(h, nama, &p);
    if (r != 0 || !p) { catat(nama, r); return -1; }
    *(void **)out = p;
    return 0;
}

static int siapkan(void)
{
    int user = muat("libSceUserService.sprx"), pad = muat("libScePad.sprx"), in = muat("libSceAudioIn.sprx");
    if (user < 0 || pad < 0 || in < 0) return -1;
    if (ambil(user, "sceUserServiceGetInitialUser", &p_user) || ambil(pad, "scePadGetHandle", &p_pad_handle) ||
        ambil(pad, "scePadReadState", &p_pad_read) || ambil(in, "sceAudioInOpen", &p_in_open) ||
        ambil(in, "sceAudioInInput", &p_in_input) || ambil(in, "sceAudioInClose", &p_in_close))
        return -1;
    ambil(in, "sceAudioInGetSilentState", &p_in_silent);   /* hanya untuk diagnosis */
    return 0;
}

static int ditekan(const pad_data *d)
{
    /* D-pad kiri = radio, hanya kalau radio.lua mengizinkan. L1 + D-pad kiri milik "angkat tangan" (gerak.lua). */
    if (g_radio_boleh && (d->buttons & PAD_LEFT) && !(d->buttons & PAD_L1)) return 2;
    return (d->buttons & PAD_TOUCH_BUTTON) ? 1 : 0;       /* klik trackpad: bicara jarak dekat */
}

static void *mic_thread(void *arg)
{
    static int16_t buf[BLOK * 2];
    static int16_t acc[VOICE_SAMPEL];
    int nacc = 0;
    static pad_data d;
    int32_t user = -1;
    int pad = -1, mic = -1, puncak = 0, blok = 0, gagal = 0, notif = 0;
    (void)arg;

    if (siapkan() != 0) { plat_roleplaylog("roleplay mic: library tidak bisa dimuat, uji mic dibatalkan"); return NULL; }
    plat_roleplaylog("roleplay mic: siap, tahan klik trackpad untuk bicara, D-pad kiri untuk radio");

    while (!g_stop) {
        if (pad < 0) {
            if (p_user(&user) == 0) pad = p_pad_handle(user, 0, 0);
            if (pad < 0) { plat_sleep_ms(1000); continue; }
        }
        /* jangan pakai && ke ditekan(): hasilnya jadi 0/1 saja, nilai 2 (radio) hilang */
        int tekan = (g_aktif && p_pad_read(pad, &d) == 0) ? ditekan(&d) : 0;

        if (tekan) voice_set_radio(tekan == 2);
        if (tekan && !g_ptt) {                       /* mulai bicara */
            puncak = blok = gagal = 0;
            nacc = 0;
            voice_mulai_bicara();
            if (mic < 0) {
                mic = p_in_open(user, AUDIO_TYPE_VOICE, 0, BLOK, 16000, AUDIO_S16_MONO);
                catat(mic < 0 ? "gagal membuka mic" : "mic terbuka", mic);
            }
            if (mic >= 0 && p_in_silent) catat("status senyap, 0 = normal", p_in_silent(mic));
        }
        if (tekan && mic >= 0) {
            int r = p_in_input(mic, buf);            /* menunggu sampai satu blok terisi */
            if (r < 0) { if (!gagal++) catat("gagal membaca mic", r); plat_sleep_ms(20); }
            else {
                blok++;
                for (int i = 0; i < BLOK; i++) {
                    int v = buf[i] < 0 ? -(int)buf[i] : buf[i];
                    if (v > puncak) puncak = v;
                    acc[nacc++] = buf[i];
                    if (nacc == VOICE_SAMPEL) { voice_kirim(acc); nacc = 0; }
                }
            }
        }
        if (!tekan && g_ptt) {                       /* selesai bicara */
            char line[128];
            int persen = puncak * 100 / 32768;
            snprintf(line, sizeof line, "roleplay mic: selesai, %d blok, puncak suara %d%%", blok, persen);
            plat_roleplaylog(line);
            if (nacc > 0) {                              /* sisa sampel: isi nol sampai penuh lalu kirim */
                for (int i = nacc; i < VOICE_SAMPEL; i++) acc[i] = 0;
                voice_kirim(acc); nacc = 0;
            }
            (void)notif;                                 /* notifikasi mic dimatikan; hasil cukup di roleplay.log */
            if (mic >= 0 && (gagal || !blok)) { p_in_close(mic); mic = -1; }   /* buka ulang lain kali */
        }
        g_ptt = tekan;
        if (!tekan) plat_sleep_ms(20);
    }
    if (mic >= 0) p_in_close(mic);
    return NULL;
}

void mic_start(void)
{
    if (plat_start_thread(mic_thread, NULL) != 0) plat_roleplaylog("roleplay mic: thread gagal dibuat");
}
