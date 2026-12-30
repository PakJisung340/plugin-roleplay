/* Alihkan SATU file (scaleform_minimap.rpf asli) ke salinan editan di PS4.
 * Fungsi game yang memperluas path (%PLATFORM% dll.) disadap; nama file sumbernya diganti sebelum diperluas.
 * Tidak dipasang kalau file pengganti tidak ada atau isi fungsi di game tidak cocok. BELUM diuji di console. */
#include "platform.h"

#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <GoldHEN.h>
#include <Detour.h>

#define ASLI      "patch/data/cdimages/scaleform_minimap.rpf"
#define PENGGANTI ROLEPLAY_LOG_DIR "/minimap/scaleform_minimap.rpf"

#define UNDUHAN   ROLEPLAY_LOG_DIR "/dlc/minimapgfx/dlc.rpf"   /* hasil unduhan dari relay */

#define VA_PATH   0x8F11B0ULL          /* CUSA00419 1.57, cocok dengan eboot */
#define GESER_411 0x1880ULL            /* CUSA00411: dugaan, tetap dijaga pemeriksaan byte */

static const unsigned char SIG_PATH[32] = {
    0x55, 0x48, 0x89, 0xE5, 0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x53, 0x48, 0x83, 0xEC,
    0x28, 0x8A, 0x06, 0x84, 0xC0, 0x0F, 0x84, 0x35, 0x01, 0x00, 0x00, 0x48, 0xFF, 0xC9, 0x0F, 0x84 };

typedef uint64_t (*path_fn)(void *self, const char *masuk, char *keluar, uint64_t ukuran);

static Detour g_det;
static volatile int g_tercatat;

static uint64_t hook_path(void *self, const char *masuk, char *keluar, uint64_t ukuran)
{
    if (masuk && strstr(masuk, ASLI)) {
        if (!__sync_lock_test_and_set(&g_tercatat, 1))
            plat_roleplaylog("roleplay minimap_alih: file minimap dialihkan");
        masuk = PENGGANTI;
    }
    return ((path_fn)g_det.StubPtr)(self, masuk, keluar, ukuran);
}

/* Salin hasil unduhan ke nama aslinya (nama file rpf harus tetap scaleform_minimap.rpf). */
static void salin_unduhan(void)
{
    static char buf[16384];
    size_t n;
    int ok = 1;
    FILE *in = fopen(UNDUHAN, "rb"), *out;

    if (!in) return;
    mkdir(ROLEPLAY_LOG_DIR "/minimap", 0777);
    out = fopen(PENGGANTI ".tmp", "wb");
    if (!out) { fclose(in); return; }
    while ((n = fread(buf, 1, sizeof buf, in)) > 0)
        if (fwrite(buf, 1, n, out) != n) { ok = 0; break; }
    if (ferror(in)) ok = 0;
    fclose(in);
    if (fclose(out) != 0) ok = 0;
    if (ok) { remove(PENGGANTI); ok = rename(PENGGANTI ".tmp", PENGGANTI) == 0; }
    plat_roleplaylog(ok ? "roleplay minimap_alih: unduhan disalin" : "roleplay minimap_alih: GAGAL menyalin unduhan");
}

void minimap_alih_pasang(void)
{
    uintptr_t base = 0;
    size_t tsize = 0;
    unsigned long long geser;
    FILE *f;

    salin_unduhan();
    f = fopen(PENGGANTI, "rb");
    if (!f) { plat_roleplaylog("roleplay minimap_alih: file pengganti tidak ada, dilewati"); return; }
    fclose(f);
    plat_main_module(&base, &tsize);
    if (!base || tsize < VA_PATH + GESER_411 + sizeof SIG_PATH) return;
    for (geser = 0; geser <= GESER_411; geser += GESER_411) {
        if (memcmp((const void *)(base + VA_PATH + geser), SIG_PATH, sizeof SIG_PATH) != 0)
            continue;
        Detour_Construct(&g_det, DetourMode_x32);
        Detour_DetourFunction(&g_det, (uint64_t)(base + VA_PATH + geser), (void *)hook_path);
        plat_roleplaylog("roleplay minimap_alih: kait terpasang");
        return;
    }
    plat_roleplaylog("roleplay minimap_alih: build game tidak cocok, dilewati");
}
