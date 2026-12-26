/* Roleplay Installer (PS4, GoldHEN): pasang / perbarui roleplay.prx dari server.
 * Server: http://SERVER_IP:PORT/version.txt berisi "<build> <ukuran> <sha256>", dan /roleplay.prx */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <unistd.h>
#include <sys/stat.h>
#include <orbis/libkernel.h>
#include <orbis/Net.h>
#include <orbis/Sysmodule.h>
#include <orbis/SystemService.h>
#include <GoldHEN.h>

#define SERVER_IP "116.212.73.219"
#define PORT      8080
#define DIR_GH    "/data/GoldHEN"
#define PRX       DIR_GH "/plugins/roleplay.prx"
#define INI       DIR_GH "/plugins.ini"
#define MAKS      (32 * 1024 * 1024)

static void notif(const char *fmt, ...)
{
    OrbisNotificationRequest r;
    va_list a;
    memset(&r, 0, sizeof r);
    r.type = NotificationRequest;
    r.targetId = -1;
    va_start(a, fmt);
    vsnprintf(r.message, sizeof r.message, fmt, a);
    va_end(a);
    sceKernelSendNotificationRequest(0, &r, sizeof r, 0);
}

/* ---- SHA-256 ---- */
#define ROR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))
static void blok(uint32_t h[8], const uint8_t *p)
{
    static const uint32_t K[64] = {
        0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
        0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
        0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
        0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
        0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
        0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
        0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
        0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};
    uint32_t w[64], v[8];
    int i;
    for (i = 0; i < 16; i++)
        w[i] = (uint32_t)p[4*i] << 24 | (uint32_t)p[4*i+1] << 16 | (uint32_t)p[4*i+2] << 8 | p[4*i+3];
    for (; i < 64; i++)
        w[i] = w[i-16] + w[i-7] + (ROR(w[i-15],7) ^ ROR(w[i-15],18) ^ (w[i-15] >> 3))
             + (ROR(w[i-2],17) ^ ROR(w[i-2],19) ^ (w[i-2] >> 10));
    memcpy(v, h, sizeof v);
    for (i = 0; i < 64; i++) {
        uint32_t t1 = v[7] + (ROR(v[4],6) ^ ROR(v[4],11) ^ ROR(v[4],25)) + ((v[4] & v[5]) ^ (~v[4] & v[6])) + K[i] + w[i];
        uint32_t t2 = (ROR(v[0],2) ^ ROR(v[0],13) ^ ROR(v[0],22)) + ((v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]));
        memmove(v + 1, v, 7 * sizeof v[0]);
        v[4] += t1;
        v[0] = t1 + t2;
    }
    for (i = 0; i < 8; i++) h[i] += v[i];
}

static void sha256hex(const uint8_t *d, size_t n, char out[65])
{
    uint32_t h[8] = {0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19};
    uint8_t ekor[128] = {0};
    size_t i, sisa = n % 64, pjg = sisa < 56 ? 64 : 128;
    for (i = 0; i + 64 <= n; i += 64) blok(h, d + i);
    memcpy(ekor, d + i, sisa);
    ekor[sisa] = 0x80;
    for (i = 0; i < 8; i++) ekor[pjg - 1 - i] = (uint8_t)(((uint64_t)n * 8) >> (8 * i));
    for (i = 0; i < pjg; i += 64) blok(h, ekor + i);
    for (i = 0; i < 8; i++) snprintf(out + 8 * i, 9, "%08x", h[i]);
}

/* ---- HTTP GET sederhana. Mengembalikan isi (di-free pemanggil) atau NULL ---- */
static uint8_t *ambil(const char *nama, size_t *pjg)
{
    struct { uint8_t sin_len, sin_family; uint16_t sin_port; uint32_t sin_addr; uint16_t sin_vport; char zero[6]; } a;
    int waktu = 15 * 1000 * 1000;                 /* mikrodetik */
    int s, n, kirim;
    size_t ada = 0, muat = 65536;
    uint8_t *buf = NULL, *baru;
    char req[256], *isi;

    s = sceNetSocket("rp", 2 /* AF_INET */, 1 /* STREAM */, 0);
    if (s < 0) return NULL;
    sceNetSetsockopt(s, 0xffff, 0x1005, &waktu, sizeof waktu);   /* SO_SNDTIMEO */
    sceNetSetsockopt(s, 0xffff, 0x1006, &waktu, sizeof waktu);   /* SO_RCVTIMEO */
    memset(&a, 0, sizeof a);
    a.sin_len = sizeof a;
    a.sin_family = 2;
    a.sin_port = sceNetHtons(PORT);
    sceNetInetPton(2, SERVER_IP, &a.sin_addr);
    if (sceNetConnect(s, (OrbisNetSockaddr *)&a, sizeof a) < 0) goto gagal;
    kirim = snprintf(req, sizeof req, "GET /%s HTTP/1.0\r\nHost: " SERVER_IP "\r\n\r\n", nama);
    if (sceNetSend(s, req, kirim, 0) != kirim) goto gagal;
    if (!(buf = malloc(muat + 1))) goto gagal;
    for (;;) {
        if (ada == muat) {
            if (muat >= MAKS || !(baru = realloc(buf, muat * 2 + 1))) goto gagal;
            buf = baru;
            muat *= 2;
        }
        n = sceNetRecv(s, buf + ada, muat - ada, 0);
        if (n < 0) goto gagal;
        if (n == 0) break;
        ada += n;
    }
    buf[ada] = 0;
    isi = strstr((char *)buf, "\r\n\r\n");
    if (!isi || strncmp((char *)buf, "HTTP/1.", 7) || strncmp((char *)buf + 8, " 200", 4)) goto gagal;
    isi += 4;
    *pjg = ada - (size_t)((uint8_t *)isi - buf);
    memmove(buf, isi, *pjg);
    buf[*pjg] = 0;
    sceNetSocketClose(s);
    return buf;
gagal:
    free(buf);
    sceNetSocketClose(s);
    return NULL;
}

static uint8_t *baca(const char *path, size_t *pjg)
{
    FILE *f = fopen(path, "rb");
    uint8_t *b = NULL;
    long n;
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    n = ftell(f);
    rewind(f);
    if (n >= 0 && n <= MAKS && (b = malloc(n + 1)) && fread(b, 1, n, f) == (size_t)n) {
        b[n] = 0;
        *pjg = n;
    } else {
        free(b);
        b = NULL;
    }
    fclose(f);
    return b;
}

/* Tulis ke file sementara lalu ganti nama, supaya file lama tidak rusak kalau gagal di tengah. */
static int tulis(const char *path, const void *d, size_t n)
{
    char tmp[256];
    FILE *f;
    int ok;
    snprintf(tmp, sizeof tmp, "%s.tmp", path);
    if (!(f = fopen(tmp, "wb"))) return -1;
    ok = fwrite(d, 1, n, f) == n;
    ok = fclose(f) == 0 && ok;
    if (ok && rename(tmp, path) == 0) { chmod(path, 0777); return 0; }
    unlink(tmp);
    return -1;
}

/* Tulis plugins.ini: bagian CUSA00419 dan CUSA00411 isinya hanya roleplay.prx.
 * Bagian lain (mis. [default]) tidak diubah. 0 = sukses. */
static int daftar_ini(void)
{
    static const char *const seksi[2] = { "[CUSA00419]", "[CUSA00411]" };
    size_t n = 0, pos = 0;
    char *lama = (char *)baca(INI, &n), *baru, *p;
    int ada[2] = { 0, 0 }, buang = 0, hasil = 0, i;
    struct stat st;
    if (!lama && stat(INI, &st) == 0) return -1;          /* ada tapi tidak terbaca: jangan ditimpa */
    if (!(baru = malloc(n + 512))) { free(lama); return -1; }
    for (p = lama; p && *p; ) {
        char *akhir = strchr(p, '\n');
        size_t penuh = akhir ? (size_t)(akhir - p) + 1 : strlen(p), l = akhir ? penuh - 1 : penuh;
        while (l && (p[l-1] == '\r' || p[l-1] == ' ')) l--;
        if (l && p[0] == '[') {
            buang = 0;
            for (i = 0; i < 2; i++) {
                if (l != strlen(seksi[i]) || strncmp(p, seksi[i], l)) continue;
                buang = 1;                                 /* isi lama bagian ini dibuang */
                if (!ada[i]) pos += sprintf(baru + pos, "%s\n%s\n", seksi[i], PRX);
                ada[i] = 1;
            }
        }
        if (!buang) { memcpy(baru + pos, p, penuh); pos += penuh; }
        p += penuh;
    }
    for (i = 0; i < 2; i++) {
        if (ada[i]) continue;
        if (pos && baru[pos-1] != '\n') baru[pos++] = '\n';
        pos += sprintf(baru + pos, "%s\n%s\n", seksi[i], PRX);
    }
    if (!lama || pos != n || memcmp(lama, baru, n)) hasil = tulis(INI, baru, pos);
    free(baru);
    free(lama);
    return hasil;
}

static void proses(void)
{
    size_t n = 0, lokal_n = 0;
    unsigned build = 0, ukuran = 0;
    char sha[65] = "", hitung[65];
    uint8_t *v, *data, *lokal;

    v = ambil("version.txt", &n);
    if (!v || sscanf((char *)v, "%u %u %64s", &build, &ukuran, sha) != 3 || !ukuran || ukuran > MAKS) {
        notif("Roleplay: server update tidak bisa dihubungi");
        free(v);
        return;
    }
    free(v);
    mkdir(DIR_GH, 0777);
    mkdir(DIR_GH "/plugins", 0777);

    lokal = baca(PRX, &lokal_n);
    if (lokal) {
        sha256hex(lokal, lokal_n, hitung);
        free(lokal);
        if (!strcmp(hitung, sha)) {
            if (daftar_ini()) notif("Roleplay: gagal menulis plugins.ini");
            else notif("Roleplay sudah terbaru (build %u)", build);
            return;
        }
    }
    notif("Roleplay: mengunduh build %u...", build);
    data = ambil("roleplay.prx", &n);
    if (data && n == ukuran) sha256hex(data, n, hitung);
    if (!data || n != ukuran || strcmp(hitung, sha))
        notif("Roleplay: unduhan rusak / gagal, coba lagi");
    else if (tulis(PRX, data, n))
        notif("Roleplay: gagal menyimpan plugin");
    else if (daftar_ini())
        notif("Roleplay: gagal menulis plugins.ini");
    else
        notif("Roleplay build %u terpasang. Jalankan ulang GTA V.", build);
    free(data);
}

int main(void)
{
    struct jailbreak_backup jb;
    sceSystemServiceHideSplashScreen();
    if (sys_sdk_jailbreak(&jb) != 0) {
        notif("Roleplay: butuh GoldHEN yang aktif");
    } else {
        if (sceSysmoduleLoadModuleInternal(ORBIS_SYSMODULE_INTERNAL_NET) < 0 || sceNetInit() < 0)
            notif("Roleplay: jaringan tidak bisa dipakai");
        else
            proses();
        sys_sdk_unjailbreak(&jb);
    }
    sleep(4);
    sceSystemServiceLoadExec("exit", NULL);
    for (;;) sleep(1);
}
