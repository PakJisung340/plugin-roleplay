/*
 * Voice chat jarak dekat. BELUM dikompilasi atau diuji di console.
 *
 * Kirim : mic.c mengumpulkan 1024 sampel (16 kHz mono) -> IMA ADPCM 4-bit (516 byte) -> "MABAR1M"+seq+data ke relay.
 * Relay : meneruskan hanya ke pemain dalam JARAK_SUARA, dengan byte volume sesuai jarak:
 *         "MABAR1M" + id pengirim (16 hex) + volume (0..255) + seq + data.
 * Terima: net_recv() mengalihkan paket itu ke voice_terima(); didekode ke ring per pembicara. Thread audio
 *         mencampur semua pembicara, menaikkan 16 kHz -> 48 kHz, lalu memutarnya lewat sceAudioOut.
 *
 * libSceAudioOut dan libSceUserService dimuat saat jalan (bukan ditautkan), sama seperti mic.c.
 * Tipe port dicoba berurutan (VOICE, BGM, MAIN) dan hasilnya dicatat di roleplay.log.
 */
#include "voice.h"
#include "net.h"
#include "platform.h"

#include <stdio.h>
#include <string.h>

extern int shv_load_module(const char *path, size_t argc, const void *argv, uint32_t flags, const void *opt, int *res)
    __asm__("sceKernelLoadStartModule");
extern int shv_dlsym(int handle, const char *symbol, void **out) __asm__("sceKernelDlsym");
extern const char *shv_sandbox_word(void) __asm__("sceKernelGetFsSandboxRandomWord");

#define PAKET_MASUK   (7 + 16 + 1 + 1 + 4 + VOICE_SAMPEL / 2)   /* dari relay */
#define PAKET_KELUAR  (7 + 1 + 4 + VOICE_SAMPEL / 2)            /* ke relay */
#define GRAIN         768          /* sampel 48 kHz per putaran output = 256 sampel 16 kHz = 16 ms */
#define IN_PER_GRAIN  (GRAIN / 3)
#define RING          8192         /* sampel 16 kHz per pembicara, pangkat dua */
#define MAKS_BICARA   8
#define PREBUFFER     1280         /* mulai putar setelah sekian sampel terkumpul (80 ms) */
#define BATAS_DELAY   4096         /* kalau antrean lebih panjang dari ini, loncat ke 2048 (kejar ketinggalan) */
#define IDLE_GRAIN    250          /* ~4 detik tanpa paket = slot dibebaskan */
#define VOL_MAKS      32768        /* SCE_AUDIO_VOLUME_0dB */

/* ---------------------------------------------------------------- IMA ADPCM */
static const int16_t k_step[89] = {
    7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107,
    118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963,
    1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894,
    6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767 };
static const int8_t k_idx[16] = { -1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8 };

typedef struct { int pred, idx; } adpcm_st;

static int adpcm_langkah(adpcm_st *st, int code)       /* terapkan satu kode ke keadaan; return sampel hasil */
{
    int step = k_step[st->idx], vp = step >> 3;
    if (code & 4) vp += step;
    if (code & 2) vp += step >> 1;
    if (code & 1) vp += step >> 2;
    st->pred += (code & 8) ? -vp : vp;
    if (st->pred > 32767) st->pred = 32767; else if (st->pred < -32768) st->pred = -32768;
    st->idx += k_idx[code];
    if (st->idx < 0) st->idx = 0; else if (st->idx > 88) st->idx = 88;
    return st->pred;
}

static int adpcm_kode(adpcm_st *st, int s)
{
    int diff = s - st->pred, step = k_step[st->idx], code = 0;
    if (diff < 0) { code = 8; diff = -diff; }
    if (diff >= step) { code |= 4; diff -= step; }
    step >>= 1; if (diff >= step) { code |= 2; diff -= step; }
    step >>= 1; if (diff >= step) code |= 1;
    adpcm_langkah(st, code);
    return code;
}

/* ---------------------------------------------------------------- kirim */
static adpcm_st g_enc;
static uint8_t  g_seq;
static volatile int g_aktif, g_stop;

void voice_set_aktif(int on) { g_aktif = on; }
static volatile int g_radio;
void voice_set_radio(int on) { g_radio = on; }
void voice_mulai_bicara(void) { g_enc.pred = 0; g_enc.idx = 0; }

int voice_kirim(const int16_t *pcm)
{
    uint8_t pkt[PAKET_KELUAR];
    uint8_t *p = pkt;
    int i;
    memcpy(p, "MABAR1M", 7); p += 7;
    *p++ = g_seq++;
    *p++ = (uint8_t)(g_enc.pred & 0xFF); *p++ = (uint8_t)((g_enc.pred >> 8) & 0xFF);    /* keadaan awal untuk dekoder */
    *p++ = (uint8_t)g_enc.idx; *p++ = (uint8_t)(g_radio ? 1 : 0);    /* byte terakhir: 1 = radio */
    for (i = 0; i < VOICE_SAMPEL; i += 2) {
        int lo = adpcm_kode(&g_enc, pcm[i]);
        int hi = adpcm_kode(&g_enc, pcm[i + 1]);
        *p++ = (uint8_t)(lo | (hi << 4));
    }
    return net_send(pkt, sizeof pkt) == (int)sizeof pkt ? 0 : -1;
}

/* ---------------------------------------------------------------- terima */
typedef struct {
    volatile int used;
    char         id[17];
    int16_t      ring[RING];
    volatile unsigned w, r;           /* penulis (thread game) hanya mengubah w; pembaca (thread audio) hanya r */
    volatile int playing, idle, vol;  /* vol 0..255 */
    float        gain;
    int          prev;
    int          mode;                /* MODE_JELAS / MODE_RADIO / MODE_TELEPON, diisi relay.py */
    int          ekor, ekor_vol;      /* sisa sampel 48 kHz bunyi "kresek" penutup radio */
    float        z[4][2];             /* keadaan filter */
} bicara;

static bicara g_b[MAKS_BICARA];

/* ---------------------------------------------------------------- efek suara
 * jelas = apa adanya (jarak dekat); telepon = pita 300..3400 Hz; radio = pita 500..2700 Hz, pecah, desis,
 * dan bunyi "kresek" saat tombol bicara ditekan / dilepas. */
enum { MODE_JELAS = 0, MODE_RADIO = 1, MODE_TELEPON = 2 };
#define JEDA_BARU    14              /* grain (16 ms) tanpa paket = transmisi sudah selesai */
#define KRESEK_AWAL  960             /* 60 ms pada 16 kHz */
#define KRESEK_AKHIR 7200            /* 150 ms pada 48 kHz */

/* { b0, b1, b2, a1, a2 } pada 16 kHz */
static const float k_radio[2][5] = { { 0.870315f, -1.740630f, 0.870315f, -1.723745f, 0.757515f },
                                     { 0.158122f, 0.316244f, 0.158122f, -0.604340f, 0.236827f } };
static const float k_telepon[2][5] = { { 0.920055f, -1.840111f, 0.920055f, -1.833711f, 0.846511f },
                                       { 0.227104f, 0.454208f, 0.227104f, -0.276648f, 0.185064f } };

static unsigned g_acak = 0x1234567u;
static int desis(int kuat)           /* derau -kuat..kuat (thread game) */
{
    g_acak ^= g_acak << 13; g_acak ^= g_acak >> 17; g_acak ^= g_acak << 5;
    return (int)(g_acak % (unsigned)(2 * kuat + 1)) - kuat;
}

static float biquad(const float *k, float *z, float x)
{
    float y = k[0] * x + z[0];
    z[0] = k[1] * x - k[3] * y + z[1];
    z[1] = k[2] * x - k[4] * y;
    return y;
}

static int16_t efek(bicara *b, int s)
{
    const float (*k)[5];
    float x = (float)s;
    if (b->mode == MODE_JELAS) return (int16_t)s;
    k = b->mode == MODE_RADIO ? k_radio : k_telepon;
    x = biquad(k[0], b->z[0], x); x = biquad(k[0], b->z[1], x);    /* dua tahap: potongan lebih tajam */
    x = biquad(k[1], b->z[2], x); x = biquad(k[1], b->z[3], x);
    if (b->mode == MODE_RADIO) {
        x *= 3.0f / 32768.0f;                                      /* diperkeras lalu dipotong halus = pecah */
        x = x / (1.0f + (x < 0 ? -x : x)) * 26000.0f + (float)desis(550);
    } else {
        x *= 1.3f;
    }
    return (int16_t)(x > 32767.0f ? 32767.0f : (x < -32768.0f ? -32768.0f : x));
}

static bicara *cari(const char *id, int buat)
{
    int i;
    for (i = 0; i < MAKS_BICARA; i++)
        if (g_b[i].used && memcmp(g_b[i].id, id, 16) == 0) return &g_b[i];
    if (!buat) return NULL;
    for (i = 0; i < MAKS_BICARA; i++) {
        if (!g_b[i].used) {
            bicara *b = &g_b[i];
            memcpy(b->id, id, 16); b->id[16] = 0;
            b->w = b->r = 0; b->playing = 0; b->idle = 0; b->gain = 0.0f; b->prev = 0;
            b->mode = MODE_JELAS; b->ekor = 0; memset(b->z, 0, sizeof b->z);
            __sync_synchronize();
            b->used = 1;
            return b;
        }
    }
    return NULL;
}

void voice_terima(const uint8_t *d, int len)
{
    bicara *b;
    adpcm_st st;
    const uint8_t *p;
    unsigned w;
    int i, mode, baru;
    if (len != PAKET_MASUK || !g_aktif) return;
    b = cari((const char *)d + 7, 1);
    if (!b) return;
    b->vol = d[7 + 16];
    baru = b->w == 0 || b->idle >= JEDA_BARU;
    b->idle = 0;
    p = d + 7 + 16 + 2;
    st.pred = (int16_t)(p[0] | (p[1] << 8)); st.idx = p[2]; mode = p[3] <= MODE_TELEPON ? p[3] : MODE_JELAS; p += 4;
    if (st.idx > 88) return;
    if ((unsigned)(b->w - b->r) > RING - VOICE_SAMPEL - 2048) return;     /* antrean kepenuhan: buang paket baru */
    w = b->w;
    if (baru || mode != b->mode) { b->mode = mode; memset(b->z, 0, sizeof b->z); }
    if (baru && mode == MODE_RADIO)                                  /* "kresek" pembuka */
        for (i = 0; i < KRESEK_AWAL; i++) b->ring[w++ & (RING - 1)] = (int16_t)desis(5000);
    for (i = 0; i < VOICE_SAMPEL / 2; i++) {
        b->ring[w++ & (RING - 1)] = efek(b, adpcm_langkah(&st, p[i] & 15));
        b->ring[w++ & (RING - 1)] = efek(b, adpcm_langkah(&st, p[i] >> 4));
    }
    __sync_synchronize();
    b->w = w;
}

/* ---------------------------------------------------------------- audio */
static int (*p_user)(int32_t *);
static int (*p_out_init)(void);
static int (*p_out_open)(int32_t, int32_t, int32_t, uint32_t, uint32_t, uint32_t);
static int (*p_out_output)(int32_t, const void *);
static int (*p_out_close)(int32_t);

static void catat(const char *apa, int nilai)
{
    char line[160];
    snprintf(line, sizeof line, "roleplay voice: %s (0x%08X)", apa, (unsigned)nilai);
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

static int buka_port(void)
{
    static const int tipe[3] = { 2 /* VOICE */, 1 /* BGM */, 0 /* MAIN */ };
    int32_t user = -1;
    int i, h = -1;
    if (p_user(&user) != 0) { plat_roleplaylog("roleplay voice: user belum siap"); return -1; }
    if (p_out_init) p_out_init();                                   /* error "sudah init" tidak masalah */
    for (i = 0; i < 3 && h < 0; i++) {
        h = p_out_open(user, tipe[i], 0, GRAIN, 48000, 0 /* S16 mono */);
        catat(h < 0 ? "gagal membuka port audio, tipe" : "port audio terbuka, tipe", h < 0 ? h : tipe[i]);
    }
    return h;
}

/* volume per pembicara dari Lua (bar suara 1..3); menggantikan volume jarak dari relay untuk suara biasa */
#define MAKS_JARAK 64
static struct { char id[16]; volatile int ada, vol; } g_j[MAKS_JARAK];

void voice_jarak(const char *id, int vol)
{
    static int putar;
    int i;
    for (i = 0; i < MAKS_JARAK; i++)
        if (g_j[i].ada && memcmp(g_j[i].id, id, 16) == 0) { g_j[i].vol = vol; return; }
    i = putar++ % MAKS_JARAK;
    g_j[i].ada = 0;
    memcpy(g_j[i].id, id, 16); g_j[i].vol = vol;
    __sync_synchronize();
    g_j[i].ada = 1;
}

static int volume(const bicara *b)
{
    int i;
    if (b->mode != MODE_JELAS) return b->vol;          /* radio dan telepon tidak terpengaruh jarak */
    for (i = 0; i < MAKS_JARAK; i++)
        if (g_j[i].ada && memcmp(g_j[i].id, b->id, 16) == 0) return g_j[i].vol;
    return b->vol;
}

static void campur(int32_t *acc)      /* tambahkan satu grain dari semua pembicara ke acc[GRAIN] */
{
    int i, k, j;
    for (i = 0; i < MAKS_BICARA; i++) {
        bicara *b = &g_b[i];
        unsigned r, tersedia;
        float tujuan, langkah, g;
        if (!b->used) continue;
        if (++b->idle > IDLE_GRAIN) { b->used = 0; continue; }
        if (b->idle == JEDA_BARU && b->mode == MODE_RADIO) {          /* tombol radio dilepas */
            b->ekor = KRESEK_AKHIR; b->ekor_vol = b->vol;
        }
        if (b->ekor > 0) {
            static unsigned acak = 0x7654321u;                        /* milik thread audio sendiri */
            for (k = 0; k < GRAIN && b->ekor > 0; k++, b->ekor--) {
                if (b->ekor % 3 == 0) { acak ^= acak << 13; acak ^= acak >> 17; acak ^= acak << 5; }
                acc[k] += ((int)(acak % 9001u) - 4500) * b->ekor_vol / 255;
            }
        }
        tersedia = b->w - b->r;
        if (tersedia > BATAS_DELAY) { b->r = b->w - 2048; tersedia = 2048; }     /* terlalu tertinggal: loncat */
        if (!b->playing) {
            if (tersedia < PREBUFFER) continue;
            b->playing = 1;
        }
        if (tersedia < IN_PER_GRAIN) { b->playing = 0; continue; }              /* kehabisan: tunggu isi ulang */
        __sync_synchronize();
        r = b->r;
        tujuan = (float)volume(b) / 255.0f;
        tujuan *= tujuan;                                                      /* kurva halus: pelan di jauh */
        g = b->gain;
        langkah = (tujuan - g) / (float)GRAIN;
        for (k = 0; k < IN_PER_GRAIN; k++) {
            int s = b->ring[r++ & (RING - 1)];
            for (j = 0; j < 3; j++) {
                int v = b->prev + (s - b->prev) * (j + 1) / 3;
                g += langkah;
                acc[k * 3 + j] += (int32_t)((float)v * g);
            }
            b->prev = s;
        }
        b->gain = g;
        __sync_synchronize();
        b->r = r;
    }
}

static void *audio_thread(void *arg)
{
    static int16_t out[GRAIN];
    static int32_t acc[GRAIN];
    int user_h, out_h, ud_h, i, port = -1, gagal = 0;
    (void)arg;

    user_h = muat("libSceUserService.sprx");
    out_h  = muat("libSceAudioOut.sprx");
    if (user_h < 0 || out_h < 0) { plat_roleplaylog("roleplay voice: library tidak bisa dimuat, suara pemain lain dibatalkan"); return NULL; }
    ud_h = user_h;
    if (ambil(ud_h, "sceUserServiceGetInitialUser", &p_user) || ambil(out_h, "sceAudioOutOpen", &p_out_open) ||
        ambil(out_h, "sceAudioOutOutput", &p_out_output) || ambil(out_h, "sceAudioOutClose", &p_out_close))
        return NULL;
    ambil(out_h, "sceAudioOutInit", &p_out_init);
    plat_roleplaylog("roleplay voice: siap");

    while (!g_stop) {
        if (!g_aktif) {                                   /* di luar Roleplay: tutup port, buang antrean */
            if (port >= 0) { p_out_close(port); port = -1; }
            for (i = 0; i < MAKS_BICARA; i++) g_b[i].used = 0;
            plat_sleep_ms(200);
            continue;
        }
        if (port < 0) {
            port = buka_port();
            if (port < 0) { if (++gagal >= 5) { plat_roleplaylog("roleplay voice: port audio tidak bisa dibuka, berhenti"); return NULL; } plat_sleep_ms(2000); continue; }
        }
        memset(acc, 0, sizeof acc);
        campur(acc);
        for (i = 0; i < GRAIN; i++) {
            int32_t v = acc[i];
            out[i] = (int16_t)(v > 32767 ? 32767 : (v < -32768 ? -32768 : v));
        }
        if (p_out_output(port, out) < 0) plat_sleep_ms(16);   /* gagal: jangan berputar liar */
    }
    if (port >= 0) p_out_close(port);
    return NULL;
}

void voice_start(void)
{
    if (plat_start_thread(audio_thread, NULL) != 0) plat_roleplaylog("roleplay voice: thread audio gagal dibuat");
}

void voice_stop(void) { g_stop = 1; g_aktif = 0; plat_sleep_ms(100); }
