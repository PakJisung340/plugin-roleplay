/* Keyboard external DIMATIKAN: diduga membuat game crash saat dibuka.
 * Fungsi tetap ada supaya shv_lua.c tidak perlu diubah. libSceIme tidak dimuat / dibuka oleh plugin. */
#include <stddef.h>

int kbd_baca(char *out, size_t max, size_t *len)
{
    (void)out; (void)max;
    *len = 0;
    return 0;   /* tidak ada keyboard external: script memakai keyboard layar PS4 */
}

void kbd_tutup(void) {}
