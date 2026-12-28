/* Keyboard USB / Bluetooth dibaca langsung (libSceIme), supaya keyboard layar PS4 tidak perlu dibuka.
 * Susunan struct mengikuti hasil rekayasa balik; BELUM diuji di console. 8 kejadian pertama dicatat ke roleplay.log. */
#include "platform.h"
#include <stdint.h>
#include <stdio.h>

#include <string.h>

extern int shv_load_module(const char *path, size_t argc, const void *argv, uint32_t flags, const void *opt, int *res)
    __asm__("sceKernelLoadStartModule");
extern int shv_dlsym(int handle, const char *symbol, void **out) __asm__("sceKernelDlsym");
extern const char *shv_sandbox_word(void) __asm__("sceKernelGetFsSandboxRandomWord");

static void catat(const char *apa, int nilai)
{
    char line[160];
    snprintf(line, sizeof line, "roleplay kbd: %s (0x%08X)", apa, (unsigned)nilai);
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

typedef struct { uint32_t option; uint8_t r1[4]; void *arg; void (*handler)(void *, const void *); uint8_t r2[8]; } kbd_param;
typedef struct { uint32_t id; uint32_t pad; union { uint16_t u16[32]; uint32_t u32[16]; uint8_t raw[64]; } p; } kbd_event;

#define IME_SIBUK   ((int)0x80BC0001)   /* keyboard sudah dibuka pihak lain di proses ini */
#define EV_OPEN     256
#define EV_DOWN     257
#define EV_REPEAT   259
#define EV_CONNECT  260
#define EV_DISCONN  261

static int (*p_user)(int32_t *);
static int (*p_open)(int32_t, const kbd_param *);
static int (*p_close)(int32_t);
static int (*p_update)(void (*)(void *, const void *));

static int32_t g_user;
static int g_siap, g_buka, g_ada, g_catat;
static int g_galat, g_galat_update;      /* kode terakhir, supaya tiap perubahan dicatat sekali saja */
static char g_ketikan[64];
static int g_n;

static void masuk(char c) { if (g_n < (int)sizeof g_ketikan) g_ketikan[g_n++] = c; }

static void kejadian(void *arg, const void *data)
{
    const kbd_event *e = (const kbd_event *)data;
    (void)arg;
    if (!e) return;
    if (g_catat < 8) { g_catat++; catat("kejadian", (int)e->id); }
    if (e->id == EV_OPEN) {                      /* p: user_id, resource_id[5] */
        g_ada = 0;
        for (int i = 1; i <= 5; i++) if (e->p.u32[i]) g_ada = 1;
    } else if (e->id == EV_CONNECT) {
        g_ada = 1;
    } else if (e->id == EV_DISCONN) {
        g_ada = 0;
    } else if (e->id == EV_DOWN || e->id == EV_REPEAT) {   /* p: keycode, karakter */
        uint16_t k = e->p.u16[0], c = e->p.u16[1];
        g_ada = 1;
        if (k == 0x28 || k == 0x58) masuk('\r');
        else if (k == 0x29) masuk(27);
        else if (k == 0x2A) masuk('\b');
        else if (c >= 32 && c < 127) masuk((char)c);
        else if (k >= 0x04 && k <= 0x1D) masuk((char)('a' + k - 0x04));
        else if (k >= 0x1E && k <= 0x26) masuk((char)('1' + k - 0x1E));
        else if (k == 0x27) masuk('0');
        else if (k == 0x2C) masuk(' ');
    }
}

static void siapkan(void)
{
    int user = muat("libSceUserService.sprx"), ime = muat("libSceIme.sprx");
    g_siap = -1;
    if (user < 0 || ime < 0) return;
    if (ambil(user, "sceUserServiceGetInitialUser", &p_user) || ambil(ime, "sceImeKeyboardOpen", &p_open) ||
        ambil(ime, "sceImeKeyboardClose", &p_close) || ambil(ime, "sceImeUpdate", &p_update) || p_user(&g_user) != 0)
        return;
    g_siap = 1;
}

/* Panggil tiap frame dari thread script. out menerima ketikan baru; return 1 kalau ada keyboard external. */
int kbd_baca(char *out, size_t max, size_t *len)
{
    *len = 0;
    if (!g_siap) siapkan();
    if (g_siap < 0) return 0;
    if (!g_buka) {
        static kbd_param par;
        int r;
        memset(&par, 0, sizeof par);
        par.handler = kejadian;
        r = p_open(g_user, &par);
        if (r == IME_SIBUK) {                    /* ambil alih: tutup dulu, lalu buka dengan handler kita */
            int c = p_close(g_user);
            r = p_open(g_user, &par);
            if (r == 0 || r != g_galat) catat("sibuk, hasil tutup", c);
        }
        if (r != 0) {
            if (r != g_galat) { g_galat = r; catat("gagal membuka", r); }
            return 0;
        }
        g_galat = 0;
        g_buka = 1;
        if (g_catat < 8) catat("terbuka, user", g_user);
    }
    g_n = 0;
    {
        int u = p_update(kejadian);
        if (u != g_galat_update) { g_galat_update = u; catat("update", u); }
    }
    *len = (size_t)g_n < max ? (size_t)g_n : max;
    memcpy(out, g_ketikan, *len);
    return g_ada;
}

/* Lepaskan sebelum keyboard layar dibuka. */
void kbd_tutup(void)
{
    if (g_buka) { p_close(g_user); g_buka = 0; }
}
