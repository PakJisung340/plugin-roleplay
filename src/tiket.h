/* Kunci launcher: PRX hanya aktif kalau launcher baru saja membuat tiket (isi: waktu unix dalam detik).
 * Tiket dihapus setelah dibaca, jadi hanya berlaku sekali. Harus sama dengan TIKET di launcher/main.c. */
#include <stdint.h>

#ifndef TIKET_PATH
#define TIKET_PATH "/data/GoldHEN/Roleplay/tiket.txt"
#endif
#define TIKET_UMUR_MAKS 300      /* detik: cukup untuk GTA V terbuka */

extern int  tk_open(const char *path, int flags, ...) __asm__("open");
extern long tk_read(int fd, void *buf, unsigned long n) __asm__("read");
extern int  tk_close(int fd) __asm__("close");
extern int  tk_unlink(const char *path) __asm__("unlink");
extern int  tk_gettimeofday(void *tv, void *tz) __asm__("gettimeofday");

char rp_tiket[33];                /* tiket dari launcher; dikirim ke relay lewat native.tiket() */

static int tiket_sah(void)
{
    char isi[64];
    struct { int64_t detik, mikro; } kini = { 0, 0 };
    int64_t t = 0;
    long n;
    int fd = tk_open(TIKET_PATH, 0 /* O_RDONLY */);
    if (fd < 0) return 0;
    n = tk_read(fd, isi, sizeof isi - 1);
    tk_close(fd);
    tk_unlink(TIKET_PATH);
    for (long i = 0; i < n && i < 18 && isi[i] >= '0' && isi[i] <= '9'; i++) t = t * 10 + (isi[i] - '0');
    {
        long i = 0, o = 0;
        while (i < n && isi[i] != ' ') i++;
        for (i++; i < n && o < 32 && ((isi[i] >= '0' && isi[i] <= '9') || (isi[i] >= 'a' && isi[i] <= 'f')); i++) rp_tiket[o++] = isi[i];
        rp_tiket[o] = 0;
    }
    if (tk_gettimeofday(&kini, 0) != 0) return 0;
    return t > 0 && kini.detik - t >= -5 && kini.detik - t <= TIKET_UMUR_MAKS;
}
