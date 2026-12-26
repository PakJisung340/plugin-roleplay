/* Uji mikrofon dengan push-to-talk: klik trackpad sisi KANAN. Hasil di roleplay.log. */
#ifndef SHV_MIC_H
#define SHV_MIC_H
void mic_start(void);
void mic_stop(void);
int  mic_headset(void); /* 1 tercolok, 0 tidak, -1 belum diketahui */
int  mic_ptt(void);   /* 1 selama push-to-talk ditahan */
void mic_set_radio(int boleh);  /* 1 = D-pad kiri boleh dipakai bicara di radio */
void mic_set_aktif(int on);   /* mic hanya bekerja selama sesi Roleplay */
#endif
