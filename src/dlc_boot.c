/* Pasang paket "minimap" SAAT GAME BOOT, tanpa Orbx.
 * ProcessList game (yang memproses daftar pack DLC) disadap; pada panggilan pertama paket kita didaftarkan dulu lewat AddPack,
 * jadi ikut dimuat bersama DLC bawaan, sebelum HUD memuat minimap.
 * BELUM diuji di console. Saklar darurat: buat file /data/GoldHEN/Roleplay/dlc_boot_off.txt */
#include "platform.h"

#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <GoldHEN.h>
#include <Detour.h>

#define BOOT_AWALAN  ROLEPLAY_LOG_DIR "/dlc/minimap/"

/* sama dengan shv_core.c (k_dlc_sig "add" dan "proc"); CUSA00411 bergeser +0x1880 */
#define VA_ADD     0x90D020ULL
#define VA_PROC    0x90B080ULL
#define GESER_411  0x1880ULL

static const unsigned char SIG_ADD[24]  = { 0x55, 0x48, 0x89, 0xE5, 0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x53, 0x48, 0x81, 0xE4, 0xE0, 0xFF, 0xFF, 0xFF, 0x48, 0x81, 0xEC, 0x40, 0x02, 0x00 };
static const unsigned char SIG_PROC[24] = { 0x55, 0x48, 0x89, 0xE5, 0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x53, 0x48, 0x81, 0xEC, 0x98, 0x00, 0x00, 0x00, 0x89, 0x95, 0x54, 0xFF };

typedef unsigned char (*add_fn)(void *mgr, const char *awalan);
typedef uint64_t (*proc_fn)(void *mgr, uint64_t a, uint64_t b);

static Detour g_det;
static add_fn g_add;
static volatile int g_sudah;
int g_dlc_boot_minimap;                 /* 1 = minimap sudah didaftarkan saat boot (dibaca shv_lua.c) */

static int ada_file(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    fclose(f);
    return 1;
}

static uint64_t hook_proses(void *mgr, uint64_t a, uint64_t b)
{
    if (!__sync_lock_test_and_set(&g_sudah, 1)) {
        plat_roleplaylog("roleplay dlc_boot: daftar pack diproses game, mendaftarkan minimap");
        int r = g_add(mgr, BOOT_AWALAN) & 0xFF;
        g_dlc_boot_minimap = r != 0;
        plat_roleplaylog(r ? "roleplay dlc_boot: minimap diterima" : "roleplay dlc_boot: minimap DITOLAK");
    }
    return ((proc_fn)g_det.StubPtr)(mgr, a, b);
}

void dlc_boot_pasang(void)
{
    uintptr_t base = 0;
    size_t tsize = 0;
    unsigned long long geser;

    if (ada_file(ROLEPLAY_LOG_DIR "/dlc_boot_off.txt") || !ada_file(BOOT_AWALAN "dlc.rpf")) return;
    plat_main_module(&base, &tsize);
    if (!base || tsize < VA_ADD + GESER_411 + sizeof SIG_ADD) return;
    for (geser = 0; geser <= GESER_411; geser += GESER_411) {
        if (memcmp((const void *)(base + VA_ADD + geser), SIG_ADD, sizeof SIG_ADD) != 0 ||
            memcmp((const void *)(base + VA_PROC + geser), SIG_PROC, sizeof SIG_PROC) != 0)
            continue;
        g_add = (add_fn)(base + VA_ADD + geser);
        Detour_Construct(&g_det, DetourMode_x32);
        Detour_DetourFunction(&g_det, (uint64_t)(base + VA_PROC + geser), (void *)hook_proses);
        plat_roleplaylog("roleplay dlc_boot: menunggu game memproses daftar pack");
        return;
    }
    plat_roleplaylog("roleplay dlc_boot: build game tidak cocok, dilewati");
}
