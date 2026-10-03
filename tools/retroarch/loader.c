// MIT. Each content session gets a freshly loaded Godot runtime. Godot 4.7.2's
// process-wide class caches cannot be initialized twice after Main::cleanup().
#define _GNU_SOURCE
#include "libretro.h"
#include "retroarch_version.h"
#include <dlfcn.h>
#include <limits.h>
#include <link.h>
#include <stdio.h>
#include <string.h>

static void *runtime;
static retro_environment_t frontend_environment;
static retro_video_refresh_t frontend_video;
static retro_audio_sample_t frontend_audio;
static retro_audio_sample_batch_t frontend_audio_batch;
static retro_input_poll_t frontend_poll;
static retro_input_state_t frontend_input;
static retro_hw_context_reset_t engine_context_reset, engine_context_destroy;

#define API(ret, name, args) static ret(*engine_##name) args
API(void, retro_init, (void));
API(void, retro_deinit, (void));
API(bool, retro_load_game, (const struct retro_game_info *));
API(void, retro_unload_game, (void));
API(void, retro_run, (void));
API(void, retro_reset, (void));
API(void, retro_set_environment, (retro_environment_t));
API(void, retro_set_video_refresh, (retro_video_refresh_t));
API(void, retro_set_audio_sample, (retro_audio_sample_t));
API(void, retro_set_audio_sample_batch, (retro_audio_sample_batch_t));
API(void, retro_set_input_poll, (retro_input_poll_t));
API(void, retro_set_input_state, (retro_input_state_t));
#undef API

static bool open_runtime(void);
static void close_runtime(void);
static bool content_loaded, restoring_context;
static char content_path[PATH_MAX];
static struct retro_hw_render_callback frontend_hw;

static void context_reset(void) {
  // A frontend can recreate its graphics context without unloading the content.
  // Start a fresh engine; normal profile saves survive, an in-progress scene
  // does not.
  if (!runtime && content_loaded) {
    struct retro_game_info game = {content_path, NULL, 0, NULL};
    restoring_context = true;
    bool ok = open_runtime() && engine_retro_load_game(&game);
    restoring_context = false;
    if (!ok) {
      close_runtime();
      content_loaded = false;
      if (frontend_environment)
        frontend_environment(RETRO_ENVIRONMENT_SHUTDOWN, NULL);
      return;
    }
  }
  if (runtime && engine_context_reset)
    engine_context_reset();
}
static void context_destroy(void) {
  if (runtime && engine_context_destroy)
    engine_context_destroy();
  close_runtime();
}
static void (*engine_keyboard)(bool, unsigned, uint32_t, uint16_t);
static void keyboard(bool down, unsigned key, uint32_t character,
                     uint16_t mods) {
  if (runtime && engine_keyboard)
    engine_keyboard(down, key, character, mods);
}
static bool environment(unsigned cmd, void *data) {
  if (cmd == RETRO_ENVIRONMENT_SET_HW_RENDER) {
    struct retro_hw_render_callback *hw = data;
    engine_context_reset = hw->context_reset;
    engine_context_destroy = hw->context_destroy;
    hw->context_reset = context_reset;
    hw->context_destroy = context_destroy;
    if (restoring_context) {
      hw->get_current_framebuffer = frontend_hw.get_current_framebuffer;
      hw->get_proc_address = frontend_hw.get_proc_address;
      return true;
    }
    bool ok = frontend_environment && frontend_environment(cmd, data);
    if (ok)
      frontend_hw = *hw;
    return ok;
  } else if (cmd == RETRO_ENVIRONMENT_SET_KEYBOARD_CALLBACK) {
    struct retro_keyboard_callback *cb = data;
    engine_keyboard = cb->callback;
    cb->callback = keyboard;
  }
  return frontend_environment && frontend_environment(cmd, data);
}
static void report(const char *detail) {
  char text[1024];
  snprintf(text, sizeof(text), "Icons Mini runtime could not load: %s", detail);
  fprintf(stderr, "%s\n", text);
  struct retro_message msg = {text, 600};
  if (frontend_environment)
    frontend_environment(RETRO_ENVIRONMENT_SET_MESSAGE, &msg);
}
static void close_runtime(void) {
  if (!runtime)
    return;
  engine_retro_deinit();
  // The frontend may retain hardware/keyboard callbacks after unloading
  // content. All such callbacks point to this loader and stop dispatching
  // before dlclose.
  engine_context_reset = engine_context_destroy = NULL;
  engine_keyboard = NULL;
  void *old = runtime;
  runtime = NULL;
  dlclose(old);
}
static bool open_runtime(void) {
  Dl_info location;
  char path[PATH_MAX];
  if (!dladdr((void *)retro_init, &location) || !location.dli_fname)
    return false;
  const char *slash = strrchr(location.dli_fname, '/');
  size_t prefix = slash ? (size_t)(slash - location.dli_fname + 1) : 0;
  const char *filename = "iconsmini_godot.runtime";
  if (prefix + strlen(filename) + 1 > sizeof(path))
    return false;
  memcpy(path, location.dli_fname, prefix);
  strcpy(path + prefix, filename);
  runtime = dlopen(path, RTLD_NOW | RTLD_LOCAL | RTLD_DEEPBIND);
  if (!runtime) {
    report(dlerror());
    return false;
  }
#define LOAD(name)                                                             \
  do {                                                                         \
    *(void **)(&engine_##name) = dlsym(runtime, #name);                        \
    if (!engine_##name) {                                                      \
      report("runtime ABI mismatch");                                          \
      dlclose(runtime);                                                        \
      runtime = NULL;                                                          \
      return false;                                                            \
    }                                                                          \
  } while (0)
  LOAD(retro_init);
  LOAD(retro_deinit);
  LOAD(retro_load_game);
  LOAD(retro_unload_game);
  LOAD(retro_run);
  LOAD(retro_reset);
  LOAD(retro_set_environment);
  LOAD(retro_set_video_refresh);
  LOAD(retro_set_audio_sample);
  LOAD(retro_set_audio_sample_batch);
  LOAD(retro_set_input_poll);
  LOAD(retro_set_input_state);
#undef LOAD
  engine_retro_set_environment(environment);
  engine_retro_set_video_refresh(frontend_video);
  engine_retro_set_audio_sample(frontend_audio);
  engine_retro_set_audio_sample_batch(frontend_audio_batch);
  engine_retro_set_input_poll(frontend_poll);
  engine_retro_set_input_state(frontend_input);
  engine_retro_init();
  return true;
}
RETRO_API unsigned retro_api_version(void) { return RETRO_API_VERSION; }
RETRO_API void retro_set_environment(retro_environment_t cb) {
  frontend_environment = cb;
}
RETRO_API void retro_set_video_refresh(retro_video_refresh_t cb) {
  frontend_video = cb;
  if (runtime)
    engine_retro_set_video_refresh(cb);
}
RETRO_API void retro_set_audio_sample(retro_audio_sample_t cb) {
  frontend_audio = cb;
  if (runtime)
    engine_retro_set_audio_sample(cb);
}
RETRO_API void retro_set_audio_sample_batch(retro_audio_sample_batch_t cb) {
  frontend_audio_batch = cb;
  if (runtime)
    engine_retro_set_audio_sample_batch(cb);
}
RETRO_API void retro_set_input_poll(retro_input_poll_t cb) {
  frontend_poll = cb;
  if (runtime)
    engine_retro_set_input_poll(cb);
}
RETRO_API void retro_set_input_state(retro_input_state_t cb) {
  frontend_input = cb;
  if (runtime)
    engine_retro_set_input_state(cb);
}
RETRO_API void retro_set_controller_port_device(unsigned port,
                                                unsigned device) {
  (void)port;
  (void)device;
}
RETRO_API void retro_init(void) {}
RETRO_API void retro_deinit(void) {
  content_loaded = false;
  close_runtime();
}
RETRO_API void retro_get_system_info(struct retro_system_info *info) {
  memset(info, 0, sizeof(*info));
  info->library_name = "Icons Mini 2D";
  info->library_version = ICONSMINI_BUILD_VERSION " / Godot 4.7.2";
  info->valid_extensions = "pck";
  info->need_fullpath = true;
}
RETRO_API void retro_get_system_av_info(struct retro_system_av_info *info) {
  *info =
      (struct retro_system_av_info){{1280, 800, 1280, 800, 1.6f}, {60, 48000}};
}
RETRO_API bool retro_load_game(const struct retro_game_info *game) {
  if (!game || !game->path || strlen(game->path) >= sizeof(content_path) ||
      runtime || !open_runtime())
    return false;
  if (!engine_retro_load_game(game)) {
    close_runtime();
    return false;
  }
  strcpy(content_path, game->path);
  content_loaded = true;
  return true;
}
RETRO_API void retro_unload_game(void) {
  content_loaded = false;
  if (runtime)
    engine_retro_unload_game();
  close_runtime();
}
RETRO_API void retro_run(void) {
  if (runtime)
    engine_retro_run();
}
RETRO_API void retro_reset(void) {
  if (runtime)
    engine_retro_reset();
}
RETRO_API unsigned retro_get_region(void) { return RETRO_REGION_NTSC; }
RETRO_API size_t retro_serialize_size(void) { return 0; }
RETRO_API bool retro_serialize(void *data, size_t size) {
  (void)data;
  (void)size;
  return false;
}
RETRO_API bool retro_unserialize(const void *data, size_t size) {
  (void)data;
  (void)size;
  return false;
}
RETRO_API bool retro_load_game_special(unsigned type,
                                       const struct retro_game_info *info,
                                       size_t count) {
  (void)type;
  (void)info;
  (void)count;
  return false;
}
RETRO_API void retro_cheat_reset(void) {}
RETRO_API void retro_cheat_set(unsigned i, bool enabled, const char *code) {
  (void)i;
  (void)enabled;
  (void)code;
}
RETRO_API void *retro_get_memory_data(unsigned id) {
  (void)id;
  return NULL;
}
RETRO_API size_t retro_get_memory_size(unsigned id) {
  (void)id;
  return 0;
}
