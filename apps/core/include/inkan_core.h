// The C calls of the core. docs/core.md describes them.
#pragma once
#include <stddef.h>
#include <stdint.h>

// Answers a call with a handle, or 0 when the core itself broke.
uint64_t inkan_call(const uint8_t *name, size_t name_len, const uint8_t *input, size_t input_len);
// The size of a reply: a status byte, and then JSON or a message.
uint64_t inkan_buf_len(uint64_t handle);
// Copies a reply and frees it.
uint64_t inkan_buf_take(uint64_t handle, uint8_t *out, size_t cap);
