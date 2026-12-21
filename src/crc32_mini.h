/*
 * crc32_mini.h — CRC32 (polinomial standar 0xEDB88320) tanpa tabel lookup,
 * supaya tidak nambah binary size banyak. Dipakai untuk memastikan hasil
 * dekripsi AES-256-CTR di embedded_scripts.h belum rusak / salah key,
 * sebelum dijalankan sebagai Lua.
 */
#ifndef SHV_CRC32_MINI_H
#define SHV_CRC32_MINI_H
#include <stdint.h>
#include <stddef.h>

static uint32_t shv_crc32(const uint8_t *data, size_t len)
{
    uint32_t crc = 0xFFFFFFFFu;
    for (size_t i = 0; i < len; i++) {
        crc ^= data[i];
        for (int b = 0; b < 8; b++)
            crc = (crc >> 1) ^ (0xEDB88320u & (uint32_t)(-(int32_t)(crc & 1)));
    }
    return crc ^ 0xFFFFFFFFu;
}

#endif
