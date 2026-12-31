// The C calls of `apps/core`, described in docs/core.md.
#include <stddef.h>
#include <stdint.h>

uint64_t inkan_call(const uint8_t *name, size_t name_len, const uint8_t *input, size_t input_len);
uint64_t inkan_buf_len(uint64_t handle);
uint64_t inkan_buf_take(uint64_t handle, uint8_t *out, size_t cap);
