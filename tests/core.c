// Lets a test drive the core as the apps do, through its C calls, each on a thread of its own: a line in with a number, a
// name and JSON, with tabs between them, and a line out with the number and 0 and JSON, or 1 and a message.
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../apps/core/include/inkan_core.h"

static pthread_mutex_t out = PTHREAD_MUTEX_INITIALIZER;

static void *answer(void *given) {
  char *line = given;
  char *name = strchr(line, '\t');
  char *input = name ? strchr(name + 1, '\t') : NULL;
  if (!input) abort();
  *name++ = 0;
  *input++ = 0;
  uint64_t handle = inkan_call((uint8_t *)name, strlen(name), (uint8_t *)input, strlen(input));
  uint64_t size = inkan_buf_len(handle);
  uint8_t *reply = malloc(size + 1);
  if (!reply || size == 0 || inkan_buf_take(handle, reply, size) != size) abort();
  for (uint64_t i = 1; i < size; i++) if (reply[i] == '\n') reply[i] = ' ';
  pthread_mutex_lock(&out);
  printf("%s\t%c", line, reply[0] ? '1' : '0');
  fwrite(reply + 1, 1, size - 1, stdout);
  putchar('\n');
  fflush(stdout);
  pthread_mutex_unlock(&out);
  free(reply);
  free(line);
  return NULL;
}

int main(void) {
  char *line = NULL;
  size_t room = 0;
  ssize_t n;
  pthread_attr_t own;
  pthread_attr_init(&own);
  pthread_attr_setdetachstate(&own, PTHREAD_CREATE_DETACHED);
  pthread_attr_setstacksize(&own, 8 << 20);
  while ((n = getline(&line, &room, stdin)) > 0) {
    line[n - 1] = 0;
    pthread_t thread;
    if (pthread_create(&thread, &own, answer, strdup(line))) return 1;
  }
  return 0;
}
