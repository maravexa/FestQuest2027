// MIT. Scope C++ thread-local destructors to this engine library's lifetime.
// The linker wraps __cxa_thread_atexit so outstanding main-thread destructors
// cannot keep an unloaded core resident in the frontend until process exit.
#include <cstdlib>
#include <pthread.h>

namespace {
struct Finalizer {
  void (*destroy)(void *);
  void *object;
  Finalizer *next;
};
pthread_key_t key;
pthread_once_t once = PTHREAD_ONCE_INIT;
bool created = false;
void drain(void *value) {
  auto *entry = static_cast<Finalizer *>(value);
  pthread_setspecific(key, nullptr);
  while (entry) {
    auto *next = entry->next;
    entry->destroy(entry->object);
    free(entry);
    entry = next;
  }
}
void create_key() { created = pthread_key_create(&key, drain) == 0; }
} // namespace
extern "C" int __wrap___cxa_thread_atexit(void (*destroy)(void *), void *object,
                                          void *) {
  pthread_once(&once, create_key);
  if (!created)
    return -1;
  auto *entry = static_cast<Finalizer *>(malloc(sizeof(Finalizer)));
  if (!entry)
    return -1;
  *entry = {destroy, object,
            static_cast<Finalizer *>(pthread_getspecific(key))};
  return pthread_setspecific(key, entry);
}
void festquest_finalize_thread_locals() {
  if (!created)
    return;
  // Engine workers have already joined. Only the frontend thread remains.
  while (void *value = pthread_getspecific(key))
    drain(value);
  pthread_key_delete(key);
  created = false;
}
