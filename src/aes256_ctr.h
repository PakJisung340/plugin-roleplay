/*
 * aes256_ctr.h — AES-256 (mode CTR) minimal, mandiri (tanpa dependensi luar).
 * Dipakai untuk mendekripsi skrip Lua yang ditanam di embedded_scripts.h saat
 * plugin start, supaya source Lua tidak ada sebagai teks polos di file .prx.
 *
 * Hanya mengimplementasikan yang dipakai di sini: key expansion AES-256
 * (14 round) + enkripsi 1 block (dipakai sebagai keystream generator mode CTR).
 * CTR bersifat simetris: fungsi yang sama dipakai untuk enkripsi (di tool
 * Python saat build) dan dekripsi (di plugin saat runtime).
 *
 * CATATAN KEAMANAN:
 *   - Ini melindungi dari "buka file / strings / grep" biasa, BUKAN proteksi
 *     mutlak. Begitu plugin jalan, hasil dekripsi ada di memori proses dan
 *     bisa diambil siapa pun yang men-dump proses itu saat runtime.
 *   - CTR tanpa MAC tidak mendeteksi file yang sengaja dirusak/diubah bit-nya
 *     dengan presisi (malleable). Untuk integritas dipakai CRC32 terpisah,
 *     lihat embedded_scripts.h hasil generate dan pengecekan di shv_lua.c.
 */
#ifndef AES256_CTR_H
#define AES256_CTR_H

#include <stdint.h>
#include <string.h>

#define AES256_NK 8
#define AES256_NR 14
#define AES256_ROUNDKEYS ((AES256_NR + 1) * 16)

typedef struct {
    uint8_t round_key[AES256_ROUNDKEYS];
} aes256_ctx;

static const uint8_t aes256_sbox[256] = {
0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,
0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,
0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,
0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,
0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,
0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,
0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,
0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,
0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,
0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,
0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,
0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,
0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,
0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,
0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,
0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16};

static const uint8_t aes256_rcon[15] = {
    0x01,0x02,0x04,0x08,0x10,0x20,0x40,0x80,0x1b,0x36,0x6c,0xd8,0xab,0x4d,0x9a};

static void aes256_key_expand(aes256_ctx *ctx, const uint8_t key[32])
{
    uint8_t *rk = ctx->round_key;
    memcpy(rk, key, 32);
    unsigned bytes_generated = 32;
    unsigned rcon_iter = 0;
    uint8_t temp[4];

    while (bytes_generated < AES256_ROUNDKEYS) {
        memcpy(temp, rk + bytes_generated - 4, 4);

        if (bytes_generated % 32 == 0) {
            uint8_t t = temp[0];
            temp[0] = aes256_sbox[temp[1]] ^ aes256_rcon[rcon_iter++];
            temp[1] = aes256_sbox[temp[2]];
            temp[2] = aes256_sbox[temp[3]];
            temp[3] = aes256_sbox[t];
        } else if (bytes_generated % 32 == 16) {
            temp[0] = aes256_sbox[temp[0]];
            temp[1] = aes256_sbox[temp[1]];
            temp[2] = aes256_sbox[temp[2]];
            temp[3] = aes256_sbox[temp[3]];
        }
        for (int i = 0; i < 4; i++)
            rk[bytes_generated + i] = rk[bytes_generated - 32 + i] ^ temp[i];
        bytes_generated += 4;
    }
}

static inline uint8_t aes256_xtime(uint8_t a)
{
    return (uint8_t)((a << 1) ^ ((a & 0x80) ? 0x1b : 0x00));
}

static uint8_t aes256_mul(uint8_t a, uint8_t b)
{
    uint8_t p = 0;
    for (int i = 0; i < 8; i++) {
        if (b & 1) p ^= a;
        uint8_t hi = a & 0x80;
        a = (uint8_t)(a << 1);
        if (hi) a ^= 0x1b;
        b >>= 1;
    }
    return p;
}

/* Satu block 16 byte, in-place. state diindeks kolom-mayor seperti spek AES (state[r + 4c]). */
static void aes256_encrypt_block(const aes256_ctx *ctx, uint8_t state[16])
{
    const uint8_t *rk = ctx->round_key;

    for (int i = 0; i < 16; i++) state[i] ^= rk[i];

    for (int round = 1; round <= AES256_NR; round++) {
        /* SubBytes */
        for (int i = 0; i < 16; i++) state[i] = aes256_sbox[state[i]];

        /* ShiftRows (state[r + 4c], r=baris 0..3) */
        {
            uint8_t t;
            /* baris 1: geser kiri 1 */
            t = state[1]; state[1] = state[5]; state[5] = state[9]; state[9] = state[13]; state[13] = t;
            /* baris 2: geser kiri 2 */
            t = state[2]; state[2] = state[10]; state[10] = t;
            t = state[6]; state[6] = state[14]; state[14] = t;
            /* baris 3: geser kiri 3 (= geser kanan 1) */
            t = state[15]; state[15] = state[11]; state[11] = state[7]; state[7] = state[3]; state[3] = t;
        }

        /* MixColumns (dilewati di round terakhir) */
        if (round != AES256_NR) {
            for (int c = 0; c < 4; c++) {
                uint8_t *col = state + c * 4;
                uint8_t a0 = col[0], a1 = col[1], a2 = col[2], a3 = col[3];
                col[0] = (uint8_t)(aes256_mul(a0,2) ^ aes256_mul(a1,3) ^ a2 ^ a3);
                col[1] = (uint8_t)(a0 ^ aes256_mul(a1,2) ^ aes256_mul(a2,3) ^ a3);
                col[2] = (uint8_t)(a0 ^ a1 ^ aes256_mul(a2,2) ^ aes256_mul(a3,3));
                col[3] = (uint8_t)(aes256_mul(a0,3) ^ a1 ^ a2 ^ aes256_mul(a3,2));
            }
        }

        /* AddRoundKey */
        for (int i = 0; i < 16; i++) state[i] ^= rk[round * 16 + i];
    }
}

/* Mode CTR: simetris, dipakai sama untuk enkripsi & dekripsi.
 * iv16 adalah counter awal 128-bit big-endian; counter dinaikkan 1 tiap block 16 byte. */
static void aes256_ctr_crypt(const uint8_t key[32], const uint8_t iv16[16],
                              const uint8_t *in, uint8_t *out, size_t len)
{
    aes256_ctx ctx;
    aes256_key_expand(&ctx, key);

    uint8_t counter[16];
    memcpy(counter, iv16, 16);

    size_t off = 0;
    while (off < len) {
        uint8_t keystream[16];
        memcpy(keystream, counter, 16);
        aes256_encrypt_block(&ctx, keystream);

        size_t chunk = (len - off) < 16 ? (len - off) : 16;
        for (size_t i = 0; i < chunk; i++) out[off + i] = (uint8_t)(in[off + i] ^ keystream[i]);
        off += chunk;

        /* naikkan counter 128-bit big-endian */
        for (int i = 15; i >= 0; i--) { if (++counter[i]) break; }
    }
}

#endif /* AES256_CTR_H */
