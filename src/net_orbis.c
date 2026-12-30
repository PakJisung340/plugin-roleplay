/*
 * UDP untuk PS4 (libkernel). BELUM dikompilasi atau diuji di console.
 *
 * Fungsi socket dideklarasikan sendiri dengan nama simbol libkernel supaya tidak bergantung
 * pada header OpenOrbis (yang sudah terbukti kurang lengkap, lihat platform_orbis.c).
 * Kalau tahap link gagal dengan "undefined symbol: socket/bind/sendto/recvfrom/...",
 * berarti libkernel tidak mengekspor nama itu; kirim build-log ke Claude.
 *
 * Alamat sockaddr_in memakai tata letak FreeBSD (ada byte panjang di depan), 16 byte.
 */
#include "net.h"
#include "platform.h"
#include "voice.h"

#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern int  shv_s_socket(int domain, int type, int proto) __asm__("socket");
extern int  shv_s_bind(int s, const void *addr, unsigned len) __asm__("bind");
extern long shv_s_sendto(int s, const void *buf, size_t n, int flags, const void *addr, unsigned len) __asm__("sendto");
extern long shv_s_recvfrom(int s, void *buf, size_t n, int flags, void *addr, unsigned *len) __asm__("recvfrom");
extern int  shv_s_setsockopt(int s, int level, int opt, const void *val, unsigned len) __asm__("setsockopt");
extern int  shv_s_close(int s) __asm__("close");

#define SHV_AF_INET      2
#define SHV_SOCK_DGRAM   2
#define SHV_SOL_SOCKET   0xFFFF
#define SHV_SO_BROADCAST 0x0020
#define SHV_SO_RCVTIMEO  0x1006
#define SHV_MSG_DONTWAIT 0x0080

typedef struct { uint8_t len, family; uint16_t port; uint8_t addr[4]; uint8_t zero[8]; } shv_sin;
typedef struct { int64_t sec; int64_t usec; } shv_timeval;

static int       g_sock = -1;
static shv_sin   g_dest;
static char      g_err[96] = "belum dibuka";
static unsigned  g_sent, g_recv;

/* Detak: thread sendiri terus mengirim posisi terakhir kalau script game berhenti (loading, jeda, keyboard layar),
 * supaya relay tidak menganggap putus. Tanpa batas waktu; berhenti hanya saat keluar sesi, di-kick, atau game ditutup. */
static volatile int g_diam;      /* detik sejak posisi terakhir dari script */
#define UKURAN_S 55              /* paket posisi "MABAR1S..." */
#define KECEPATAN_S 27           /* offset vx vy vz (3 float) */
static uint8_t      g_posisi[UKURAN_S];
static volatile int g_ada_posisi;
static volatile int g_ketik;     /* sisa detik; 0 = keyboard tertutup */
static int          g_thread_ketik;

static void set_err(const char *m) { snprintf(g_err, sizeof g_err, "%s", m); plat_roleplaylog(m); }

static int parse_ip(const char *s, uint8_t out[4])
{
    int part = 0, val = -1;
    for (;; s++) {
        if (*s >= '0' && *s <= '9') {
            val = (val < 0 ? 0 : val * 10) + (*s - '0');
            if (val > 255) return -1;
        } else if (*s == '.' || *s == 0) {
            if (val < 0 || part > 3) return -1;
            out[part++] = (uint8_t)val; val = -1;
            if (*s == 0) break;
        } else return -1;
    }
    return part == 4 ? 0 : -1;
}

static uint16_t be16(int p) { return (uint16_t)(((p & 0xFF) << 8) | ((p >> 8) & 0xFF)); }

void net_close(void)
{
    if (g_sock >= 0) { shv_s_close(g_sock); g_sock = -1; }
}

int net_open(const char *ip, int port, int local_port)
{
    shv_sin local;
    int on = 1;
    shv_timeval tv = { 0, 1000 };     /* jaring pengaman: kalau MSG_DONTWAIT diabaikan, tunggu paling lama ~1 ms */

    net_close();
    g_ada_posisi = 0; g_ketik = 0; g_diam = 0;
    g_sent = g_recv = 0;
    memset(&g_dest, 0, sizeof g_dest);
    g_dest.len = sizeof g_dest; g_dest.family = SHV_AF_INET; g_dest.port = be16(port);
    if (port < 1 || port > 65535 || parse_ip(ip, g_dest.addr) != 0) { set_err("udp: alamat ip/port tidak valid (pakai angka a.b.c.d)"); return -1; }

    g_sock = shv_s_socket(SHV_AF_INET, SHV_SOCK_DGRAM, 0);
    if (g_sock < 0) { g_sock = -1; set_err("udp: socket() gagal"); return -2; }

    shv_s_setsockopt(g_sock, SHV_SOL_SOCKET, SHV_SO_BROADCAST, &on, sizeof on);
    shv_s_setsockopt(g_sock, SHV_SOL_SOCKET, SHV_SO_RCVTIMEO, &tv, sizeof tv);

    memset(&local, 0, sizeof local);
    local.len = sizeof local; local.family = SHV_AF_INET; local.port = be16(local_port);   /* addr 0.0.0.0 */
    if (shv_s_bind(g_sock, &local, sizeof local) < 0) { net_close(); set_err("udp: bind() gagal"); return -3; }

    snprintf(g_err, sizeof g_err, "ok");
    plat_roleplaylog("udp: socket siap");
    return 0;
}

/* script diam lebih lama dari ini (game macet) = berhenti mengirim posisi, supaya relay mengeluarkan pemainnya */
#define DIAM_MAKS 15

static void *thread_ketik(void *arg)
{
    (void)arg;
    for (;;) {
        plat_sleep_ms(1000);
        if (g_diam <= DIAM_MAKS) g_diam++;
        if (g_sock < 0) continue;
        if (g_ketik > 0) {
            g_ketik--;                              /* batas aman kalau tanda tutup tidak pernah datang */
            shv_s_sendto(g_sock, "MABAR1y1", 8, 0, &g_dest, sizeof g_dest);
        } else if (g_diam < 2 || g_diam > DIAM_MAKS) {
            continue;                               /* script masih mengirim sendiri, atau sudah macet terlalu lama */
        }
        if (g_ada_posisi) shv_s_sendto(g_sock, g_posisi, UKURAN_S, 0, &g_dest, sizeof g_dest);
    }
    return NULL;
}

void net_ketik(int buka)
{
    if (buka && !g_thread_ketik) g_thread_ketik = plat_start_thread(thread_ketik, NULL) == 0;
    g_diam = 0;
    g_ketik = buka ? 180 : 0;
}

int net_send(const void *data, size_t len)
{
    long r;
    if (len >= 7 && (memcmp(data, "MABAR1Z", 7) == 0 || memcmp(data, "MABAR1F", 7) == 0))
        g_ada_posisi = 0;                           /* keluar sesi / kick AFK: jangan sampai detak memasukkan lagi */
    if (len == UKURAN_S && memcmp(data, "MABAR1S", 7) == 0) {
        g_diam = 0;
        if (!g_thread_ketik) g_thread_ketik = plat_start_thread(thread_ketik, NULL) == 0;
    }
    if (len == UKURAN_S && memcmp(data, "MABAR1S", 7) == 0 && !g_ketik) {   /* simpan posisi terakhir */
        memcpy(g_posisi, data, UKURAN_S);
        memset(g_posisi + KECEPATAN_S, 0, 12);      /* diam: pemain lain tidak melihatku meluncur */
        g_ada_posisi = 1;
    }
    if (g_sock < 0) return -1;
    r = shv_s_sendto(g_sock, data, len, 0, &g_dest, sizeof g_dest);
    if (r < 0) { if (g_sent == 0) plat_roleplaylog("udp: sendto() gagal"); return -2; }
    g_sent++;
    return (int)r;
}

int net_recv(void *buf, size_t max, char *from_ip, size_t from_cap)
{
    shv_sin from;
    unsigned fl = sizeof from;
    long r;
    if (g_sock < 0) return -1;
    memset(&from, 0, sizeof from);
    for (int n = 0;; n++) {
        fl = sizeof from;
        r = shv_s_recvfrom(g_sock, buf, max, SHV_MSG_DONTWAIT, &from, &fl);
        if (r <= 0) return 0;                   /* kosong (EAGAIN/timeout) */
        if (r >= 7 && memcmp(buf, "MABAR1M", 7) == 0) {
            voice_terima((const uint8_t *)buf, (int)r);
            if (n >= 16) return 0;              /* terlalu banyak paket suara beruntun: sisanya di panggilan berikutnya */
            continue;
        }
        if (r >= 7 && memcmp(buf, "MABAR1Q", 7) == 0) g_ada_posisi = 0;    /* dikeluarkan server: detak berhenti */
        break;                                  /* paket biasa: serahkan ke Lua */
    }
    g_recv++;
    if (from_ip && from_cap >= 16)
        snprintf(from_ip, from_cap, "%u.%u.%u.%u", from.addr[0], from.addr[1], from.addr[2], from.addr[3]);
    return (int)r;
}

const char *net_last_error(void) { return g_err; }
