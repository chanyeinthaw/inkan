// Stand-ins for mac.m where the app only draws itself for checks.
#include <stdint.h>
#include <stdlib.h>

uint64_t inkan_mac_event(uint8_t *out, uint64_t cap) { (void)out; (void)cap; return 0; }
uint32_t inkan_mac_is_dark(void) { return getenv("INKAN_DARK") != NULL; }
void inkan_mac_listen(void) {}
void inkan_mac_start(const uint8_t *glyph, uint64_t len) { (void)glyph; (void)len; }
void inkan_mac_count(uint32_t count) { (void)count; }
void inkan_mac_place(float width, float height, float *out) { (void)width; (void)height; out[0] = out[1] = 0; }
void inkan_mac_dress(void) {}
void inkan_mac_show(void) {}
int64_t inkan_mac_copy(const uint8_t *text, uint64_t len) { (void)text; (void)len; return 0; }
void inkan_mac_uncopy(int64_t copy) { (void)copy; }
int32_t inkan_mac_keep(const uint8_t *path, uint64_t path_len, const uint8_t *secret, uint64_t len) { (void)path; (void)path_len; (void)secret; (void)len; return 2; }
int64_t inkan_mac_open(const uint8_t *path, uint64_t path_len, const uint8_t *reason, uint64_t reason_len, uint8_t *out, uint64_t cap) {
    (void)path; (void)path_len; (void)reason; (void)reason_len; (void)out; (void)cap;
    return -2;
}
int32_t inkan_mac_forget(const uint8_t *path, uint64_t len) { (void)path; (void)len; return 0; }

// Not a code, only as dense as one.
uint32_t inkan_mac_qr(const uint8_t *text, uint64_t len, uint8_t *out, uint64_t cap) {
    (void)cap;
    uint32_t seed = 7;
    for (uint32_t i = 0; i < 41 * 41; i++) {
        seed = seed * 1103515245u + 12345u + (len ? text[i % len] : 0);
        out[i] = seed >> 16 & 1;
    }
    return 41;
}
