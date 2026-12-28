/* UDP sederhana untuk script Lua (fitur roleplay). Satu socket, non-blocking. */
#ifndef SHV_NET_H
#define SHV_NET_H

#include <stddef.h>

/* Buka socket UDP ke ip:port (ip bentuk "a.b.c.d"). local_port 0 = port bebas.
 * Return 0 sukses; selain itu lihat net_last_error(). Memanggil ulang menutup socket lama. */
int         net_open(const char *ip, int port, int local_port);
/* Kirim satu datagram. Return jumlah byte terkirim, <0 gagal. */
int         net_send(const void *data, size_t len);
/* Ambil satu datagram kalau ada. Return jumlah byte, 0 = kosong, <0 = belum dibuka / galat.
 * from_ip diisi "a.b.c.d" pengirim. Tidak pernah menunggu lama. */
int         net_recv(void *buf, size_t max, char *from_ip, size_t from_cap);
void        net_close(void);
/* buka != 0: selama keyboard layar terbuka, thread sendiri mengirim posisi terakhir tiap detik (maks 180 detik). */
void        net_ketik(int buka);
const char *net_last_error(void);

#endif
