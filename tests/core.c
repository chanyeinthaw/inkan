// Lets a test drive the core as the apps do, through its C calls: a line in with a name, a tab and JSON, and a line out
// with 0 and JSON, or 1 and a message.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../apps/core/include/inkan_core.h"

int main(void) {
  char *line = NULL;
  size_t room = 0;
  ssize_t n;
  while ((n = getline(&line, &room, stdin)) > 0) {
    char *tab = strchr(line, '\t');
    if (!tab) return 1;
    size_t name = (size_t)(tab - line);
    uint64_t handle = inkan_call((uint8_t *)line, name, (uint8_t *)tab + 1, (size_t)n - name - 2);
    uint64_t size = inkan_buf_len(handle);
    uint8_t *reply = malloc(size + 1);
    if (!reply || size == 0 || inkan_buf_take(handle, reply, size) != size) return 1;
    for (uint64_t i = 1; i < size; i++) if (reply[i] == '\n') reply[i] = ' ';
    putchar(reply[0] ? '1' : '0');
    fwrite(reply + 1, 1, size - 1, stdout);
    putchar('\n');
    fflush(stdout);
    free(reply);
  }
  return 0;
}
