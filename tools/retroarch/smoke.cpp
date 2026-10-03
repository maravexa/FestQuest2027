// Real OpenGL libretro host for testing lifecycle, rendering, audio and
// scripted input. Build: c++ -std=c++17 smoke.cpp -o smoke $(pkg-config
// --cflags --libs sdl2) -lGL -ldl
#define GL_GLEXT_PROTOTYPES
#include "libretro.h"
#include <SDL2/SDL.h>
#include <SDL2/SDL_opengl.h>
#include <cassert>
#include <chrono>
#include <dlfcn.h>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <map>
#include <thread>
#include <vector>

static retro_hw_render_callback hw;
static retro_keyboard_callback keyboard_cb;
static GLuint fbo, texture, depth;
static std::string save_dir, output_dir;
static uint64_t video_frames, audio_frames, audible_samples;
static unsigned frame;
static bool shutdown_requested;
struct Step {
  int x = 640, y = 400;
  unsigned pad = 0;
  unsigned key = 0;
};
static Step state, previous;
static std::map<unsigned, Step> script;
static uintptr_t framebuffer() { return fbo; }
static retro_proc_address_t proc(const char *name) {
  return reinterpret_cast<retro_proc_address_t>(SDL_GL_GetProcAddress(name));
}
static bool env(unsigned cmd, void *data) {
  switch (cmd) {
  case RETRO_ENVIRONMENT_SET_KEYBOARD_CALLBACK:
    if (!getenv("SMOKE_KEYBOARD_CALLBACK"))
      return false;
    keyboard_cb = *static_cast<retro_keyboard_callback *>(data);
    return true;
  case RETRO_ENVIRONMENT_SET_HW_RENDER: {
    auto *p = static_cast<retro_hw_render_callback *>(data);
    assert(p->context_type == RETRO_HW_CONTEXT_OPENGL_CORE);
    p->get_current_framebuffer = framebuffer;
    p->get_proc_address = proc;
    hw = *p;
    return true;
  }
  case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
    *static_cast<const char **>(data) = save_dir.c_str();
    return true;
  case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
    return *static_cast<retro_pixel_format *>(data) ==
           RETRO_PIXEL_FORMAT_XRGB8888;
  case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
    return true;
  case RETRO_ENVIRONMENT_SET_MESSAGE:
    std::cerr << static_cast<retro_message *>(data)->msg << '\n';
    return true;
  case RETRO_ENVIRONMENT_SHUTDOWN:
    shutdown_requested = true;
    return true;
  default:
    return false;
  }
}
static void snapshot(const std::string &name) {
  glBindFramebuffer(GL_FRAMEBUFFER, fbo);
  std::vector<unsigned char> pixels(1280 * 800 * 3);
  glReadPixels(0, 0, 1280, 800, GL_RGB, GL_UNSIGNED_BYTE, pixels.data());
  size_t lit = 0;
  for (auto p : pixels)
    if (p > 32)
      ++lit;
  assert(lit > 10000 && "No rendered game image");
  std::ofstream image(output_dir + "/" + name + ".ppm", std::ios::binary);
  image << "P6\n1280 800\n255\n";
  for (int y = 799; y >= 0; --y)
    image.write(reinterpret_cast<char *>(pixels.data() + y * 1280 * 3),
                1280 * 3);
}
static void video(const void *data, unsigned w, unsigned h, size_t) {
  assert(w == 1280 && h == 800);
  if (data == RETRO_HW_FRAME_BUFFER_VALID)
    ++video_frames;
}
static size_t audio(const int16_t *data, size_t frames) {
  audio_frames += frames;
  for (size_t i = 0; i < frames * 2; ++i)
    if (data[i] != 0)
      ++audible_samples;
  return frames;
}
static void poll() {
  if (keyboard_cb.callback && state.key != previous.key) {
    if (previous.key)
      keyboard_cb.callback(false, previous.key, 0, 0);
    if (state.key)
      keyboard_cb.callback(true, state.key, state.key, 0);
  }
}
static int16_t input(unsigned port, unsigned device, unsigned, unsigned id) {
  if (port)
    return 0;
  if (device == RETRO_DEVICE_MOUSE) {
    if (id == RETRO_DEVICE_ID_MOUSE_X)
      return state.x - previous.x;
    if (id == RETRO_DEVICE_ID_MOUSE_Y)
      return state.y - previous.y;
  }
  if (device == RETRO_DEVICE_JOYPAD)
    return (state.pad >> id) & 1;
  if (device == RETRO_DEVICE_KEYBOARD)
    return state.key && id == state.key;
  return 0;
}
int main(int argc, char **argv) {
  if (argc < 4) {
    std::cerr << "smoke CORE PCK OUTPUT_DIR [INPUT_SCRIPT] [FRAMES=240]\n";
    return 2;
  }
  output_dir = std::filesystem::absolute(argv[3]);
  save_dir = output_dir + "/saves";
  std::filesystem::create_directories(save_dir);
  if (argc > 4 && std::string(argv[4]) != "-") {
    std::ifstream in(argv[4]);
    unsigned f;
    Step s;
    while (in >> f >> s.x >> s.y >> s.pad >> s.key)
      script[f] = s;
  }
  int frames = argc > 5 ? atoi(argv[5]) : 240;
  assert(SDL_Init(SDL_INIT_VIDEO) == 0);
  SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
  SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 3);
  SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_CORE);
  auto *window = SDL_CreateWindow("Icons Mini libretro smoke", 0, 0, 1280, 800,
                                  SDL_WINDOW_OPENGL | SDL_WINDOW_HIDDEN);
  assert(window);
  auto context = SDL_GL_CreateContext(window);
  assert(context);
  std::cout << "OpenGL: " << glGetString(GL_VERSION) << '\n';
  glGenFramebuffers(1, &fbo);
  glBindFramebuffer(GL_FRAMEBUFFER, fbo);
  glGenTextures(1, &texture);
  glBindTexture(GL_TEXTURE_2D, texture);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1280, 800, 0, GL_RGBA,
               GL_UNSIGNED_BYTE, nullptr);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D,
                         texture, 0);
  glGenRenderbuffers(1, &depth);
  glBindRenderbuffer(GL_RENDERBUFFER, depth);
  glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8, 1280, 800);
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT,
                            GL_RENDERBUFFER, depth);
  assert(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE);
  void *lib = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!lib) {
    std::cerr << dlerror() << '\n';
    return 1;
  }
#define LOAD(name)                                                             \
  auto name = reinterpret_cast<decltype(&::name)>(dlsym(lib, #name));          \
  assert(name)
  LOAD(retro_init);
  LOAD(retro_deinit);
  LOAD(retro_load_game);
  LOAD(retro_unload_game);
  LOAD(retro_run);
  LOAD(retro_reset);
  LOAD(retro_serialize_size);
  LOAD(retro_set_environment);
  LOAD(retro_set_video_refresh);
  LOAD(retro_set_audio_sample_batch);
  LOAD(retro_set_input_poll);
  LOAD(retro_set_input_state);
  retro_set_environment(env);
  retro_set_video_refresh(video);
  retro_set_audio_sample_batch(audio);
  retro_set_input_poll(poll);
  retro_set_input_state(input);
  retro_init();
  assert(retro_serialize_size() == 0);
  retro_game_info game = {argv[2], nullptr, 0, nullptr};
  unsigned cycles = getenv("SMOKE_CYCLES") ? atoi(getenv("SMOKE_CYCLES")) : 2;
  for (unsigned cycle = 0; cycle < cycles; ++cycle) {
    assert(retro_load_game(&game));
    hw.context_reset();
    shutdown_requested = false;
    state = previous = Step{};
    for (frame = 0; frame < unsigned(frames) && !shutdown_requested; ++frame) {
      previous = state;
      if (cycle == 0 && script.count(frame))
        state = script.at(frame);
      // Deliberately alter common GL state as a frontend would between core
      // frames.
      glBindFramebuffer(GL_FRAMEBUFFER, 0);
      glBindVertexArray(0);
      glUseProgram(0);
      glActiveTexture(GL_TEXTURE0);
      glDisable(GL_BLEND);
      glDisable(GL_DEPTH_TEST);
      if (getenv("SMOKE_CONTEXT_RESET") && cycle == 0 &&
          frame == unsigned(frames / 2)) {
        hw.context_destroy();
        hw.context_reset();
      }
      retro_run();
      if (frame == 119 || frame == 239 || frame == 359 || frame == 599 ||
          frame == unsigned(frames - 1))
        snapshot("cycle" + std::to_string(cycle) + "-frame" +
                 std::to_string(frame));
      std::this_thread::sleep_for(std::chrono::milliseconds(2));
    }
    retro_reset();
    for (int i = 0; i < 10; ++i)
      retro_run();
    snapshot("cycle" + std::to_string(cycle) + "-reset");
    retro_unload_game();
    hw.context_destroy();
    std::cout << "Completed load/run/reset/unload cycle " << cycle << std::endl;
  }
  retro_deinit();
  assert(video_frames > 200 && audio_frames == video_frames * 800);
  std::cout << "PASS video=" << video_frames << " audio_frames=" << audio_frames
            << " audible_samples=" << audible_samples << std::endl;
  // The loader and companion runtime must both be safe to unload.
  dlclose(lib);
  SDL_GL_DeleteContext(context);
  SDL_DestroyWindow(window);
  SDL_Quit();
}
