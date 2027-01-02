/* Satu-satunya batas ke SDK PS4. Implementasi: platform_orbis.c (PS4) atau stub host. */
#ifndef SHV_PLATFORM_H
#define SHV_PLATFORM_H

#include <stddef.h>
#include <stdint.h>

#define SHV_DIR "/data/GoldHEN/scripthook"

/* Alamat load dan ukuran segmen kode (R-X) modul utama game. Ukuran dipakai untuk memindai. */
void plat_main_module(uintptr_t *base_out, size_t *text_size_out);
/* Mulai thread latar. Return 0 sukses. */
int  plat_start_thread(void *(*fn)(void *), void *arg);
void plat_sleep_ms(unsigned ms);
/* Ditiadakan: tidak menulis apa pun. */
void plat_log(const char *msg);
/* Log roleplay dipisah: ROLEPLAY_LOG_DIR/roleplay.log */
#define ROLEPLAY_LOG_DIR "/data/GoldHEN/Roleplay"
void plat_roleplaylog(const char *msg);
void plat_meminfo(long long *flex, long long *direct);  /* byte bebas; -1 = gagal dibaca */
void plat_crashlog(const char *msg);   /* ROLEPLAY_LOG_DIR/crash.log */
/* 0 kalau penulisan log pernah gagal (folder tidak ada / tidak boleh ditulis). */
int  plat_log_ok(void);
/* Tampilkan notifikasi di layar PS4 (boleh berisi \n). */
void plat_notify(const char *msg);
/* Baca seluruh file; buffer dari malloc, NUL-terminated. Return 0 sukses. */
int  plat_read_file(const char *path, char **buf, size_t *len);
/* Tulis (timpa) file; buat folder SHV_DIR/cinema kalau belum ada. Return 0 sukses. */
int  plat_write_file(const char *path, const char *data, size_t len);
/* Paket DLC hasil unduhan. orbx=0: ROLEPLAY_LOG_DIR/dlc/<nama>/dlc.rpf (dipasang PRX ini lewat dlc_tambah, tanpa Orbx);
 * orbx=1: /data/orbx/gta/rpf/dlc_addon/<nama>/dlc.rpf (dimuat Orbx v1.4 lewat dlclist.xml). 0 = sukses. nama sudah divalidasi pemanggil. */
int  plat_simpan_dlc(const char *nama, const char *data, size_t len, int orbx);
int  plat_dlc_hapus(const char *nama, int orbx);    /* hapus dlc.rpf + dlc.tmp; 0 = sukses */
int  plat_ada_dlc(const char *nama, int orbx);      /* 1 kalau dlc.rpf ada */
/* Unduhan bertahap (hemat RAM Lua): mulai = hapus dlc.tmp lama; tulis = tulis potongan di offset; tutup = periksa CRC32 + panjang, lalu dlc.tmp -> dlc.rpf.
 * mulai/tulis: 0 = sukses. tutup: 0 sukses, -1 tmp tidak terbuka, -2 ukuran tidak wajar, -3 crc tidak cocok, -4 gagal rename. *len_out = panjang file. */
int  plat_dlc_mulai(const char *nama, int orbx);
int  plat_dlc_tulis(const char *nama, size_t offset, const char *data, size_t len, int orbx);
int  plat_dlc_tutup(const char *nama, uint32_t crc_want, int orbx, size_t *len_out);
/* Tambahkan <Item> pack ke /data/orbx/gta/dlclist.xml bila belum ada. 0 ditambah, 1 sudah ada, -1 dlclist.xml tidak ada, -2 gagal tulis. */
int  plat_orbx_dlclist(const char *nama);

/* Nama semua modul (PRX/SPRX/eboot) yang sedang dimuat, satu per baris. Return jumlah modul, -1 gagal. */
int  plat_module_names(char *out, size_t n);

/* Diagnosis saat layout tidak ditemukan (log + dump opsional). */
void plat_diag(uintptr_t base, size_t size);

#endif
