/* Voice chat jarak dekat: mic -> ADPCM -> UDP ke relay; paket suara pemain lain -> campur -> speaker. */
#ifndef SHV_VOICE_H
#define SHV_VOICE_H
#include <stdint.h>

#define VOICE_SAMPEL 1024            /* sampel mono 16 kHz per paket (64 ms) */

void voice_start(void);
void voice_stop(void);
void voice_set_aktif(int on);        /* hanya bekerja selama sesi Roleplay */
/* Dipanggil mic.c: enkode VOICE_SAMPEL sampel lalu kirim ke relay. Return 0 kalau terkirim. */
int  voice_kirim(const int16_t *pcm);
void voice_jarak(const char *id, int vol);  /* volume 0..255 satu pembicara sesuai bar suaranya (suara biasa saja) */
void voice_set_radio(int on);         /* 1 = paket suara ditandai untuk saluran radio */
void voice_mulai_bicara(void);       /* reset enkoder tiap kali PTT mulai ditahan */
/* Dipanggil net_orbis.c untuk paket "MABAR1M..." dari relay. */
void voice_terima(const uint8_t *d, int len);
#endif
