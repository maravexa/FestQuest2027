// Icons Mini 2D libretro platform adapter. MIT; see LICENSE in this directory.
// Compiled into the pinned Godot engine, not loaded as a game GDExtension.
#include "core/config/engine.h"
#include "core/input/input.h"
#include "core/input/input_event.h"
#include "core/io/dir_access.h"
#include "core/os/main_loop.h"
#include "drivers/gles3/rasterizer_gles3.h"
#include "drivers/gles3/storage/texture_storage.h"
#include "libretro.h"
#include "main/main.h"
#include "os_linuxbsd.h"
#include "retroarch_version.h"
#include "scene/2d/polygon_2d.h"
#include "scene/main/canvas_layer.h"
#include "scene/main/scene_tree.h"
#include "scene/main/window.h"
#include "servers/audio/audio_driver_dummy.h"
#include "servers/display/display_server_headless.h"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <string>
#include <vector>

void festquest_finalize_thread_locals();

namespace {
constexpr unsigned WIDTH = 1280, HEIGHT = 800, RATE = 48000, FPS = 60;
retro_environment_t environment = nullptr;
retro_video_refresh_t video = nullptr;
retro_audio_sample_t audio_sample = nullptr;
retro_audio_sample_batch_t audio_batch = nullptr;
retro_input_poll_t input_poll = nullptr;
retro_input_state_t input_state = nullptr;
retro_log_printf_t logger = nullptr;
retro_hw_render_callback hw = {};
std::string content_path, save_path;
bool running = false, loaded = false, context_ready = false, failed = false;
bool mouse_left = false, mouse_right = false, keys[RETROK_LAST] = {};
bool pad_keys[5] = {};
bool keyboard_callback_enabled = false;
struct KeyboardEvent {
  bool down;
  unsigned code;
  uint32_t character;
  uint16_t modifiers;
};
std::vector<KeyboardEvent> keyboard_events;
void keyboard_callback(bool down, unsigned code, uint32_t character,
                       uint16_t modifiers) {
  if (loaded && keyboard_events.size() < 4096)
    keyboard_events.push_back({down, code, character, modifiers});
}
Vector2 pointer(WIDTH / 2, HEIGHT / 2);
Polygon2D *cursor = nullptr;

void message(const char *text) {
  if (logger)
    logger(RETRO_LOG_ERROR, "[Icons Mini] %s\n", text);
  else
    fprintf(stderr, "[Icons Mini] %s\n", text);
  retro_message msg = {text, 360};
  if (environment)
    environment(RETRO_ENVIRONMENT_SET_MESSAGE, &msg);
}

class RetroOS : public OS_LinuxBSD {
public:
  String get_user_data_dir(const String &) const override {
    return String::utf8(save_path.c_str());
  }
};
RetroOS *os = nullptr;

class RetroDisplay : public DisplayServerHeadless {
  String clipboard;

public:
  String get_name() const override { return "libretro"; }
  bool has_feature(DisplayServerEnums::Feature f) const override {
    return f == DisplayServerEnums::FEATURE_MOUSE ||
           f == DisplayServerEnums::FEATURE_CLIPBOARD;
  }
  int get_screen_count() const override { return 1; }
  int window_get_current_screen(
      DisplayServerEnums::WindowID = 0) const override {
    return 0;
  }
  Size2i screen_get_size(int = 0) const override {
    return Size2i(WIDTH, HEIGHT);
  }
  Rect2i screen_get_usable_rect(int = 0) const override {
    return Rect2i(Point2i(), screen_get_size());
  }
  float screen_get_refresh_rate(int = 0) const override { return FPS; }
  Vector<DisplayServerEnums::WindowID> get_window_list() const override {
    return {0};
  }
  Size2i window_get_size(DisplayServerEnums::WindowID = 0) const override {
    return Size2i(WIDTH, HEIGHT);
  }
  Size2i window_get_size_with_decorations(
      DisplayServerEnums::WindowID = 0) const override {
    return window_get_size();
  }
  DisplayServerEnums::WindowMode
  window_get_mode(DisplayServerEnums::WindowID = 0) const override {
    return DisplayServerEnums::WINDOW_MODE_WINDOWED;
  }
  bool window_can_draw(DisplayServerEnums::WindowID = 0) const override {
    return true;
  }
  bool can_any_window_draw() const override { return true; }
  Point2i mouse_get_position() const override { return pointer; }
  BitField<MouseButtonMask> mouse_get_button_state() const override {
    return (mouse_left ? MouseButtonMask::LEFT : MouseButtonMask::NONE) |
           (mouse_right ? MouseButtonMask::RIGHT : MouseButtonMask::NONE);
  }
  void warp_mouse(const Point2i &p) override { pointer = p; }
  void clipboard_set(const String &text) override { clipboard = text; }
  String clipboard_get() const override { return clipboard; }
  static Vector<String> drivers() { return {"opengl3"}; }
  static DisplayServer *create(const String &, DisplayServerEnums::WindowMode,
                               DisplayServerEnums::VSyncMode, uint32_t,
                               const Vector2i *, const Vector2i &, int,
                               DisplayServerEnums::Context, int64_t,
                               Error &err) {
    RasterizerGLES3::make_current(true);
    err = OK;
    return memnew(RetroDisplay);
  }
};

void stop_engine() {
  cursor = nullptr;
  if (running) {
    os->get_main_loop()->finalize();
    running = false;
    Main::cleanup();
  }
  if (os) {
    delete os;
    os = nullptr;
  }
  keyboard_events.clear();
  mouse_left = mouse_right = false;
  std::fill(std::begin(keys), std::end(keys), false);
  std::fill(std::begin(pad_keys), std::end(pad_keys), false);
}

void make_cursor() {
  auto *tree = SceneTree::get_singleton();
  auto *layer = memnew(CanvasLayer);
  layer->set_name("RetroArchPointer");
  layer->set_layer(100);
  tree->get_root()->add_child(layer);
  cursor = memnew(Polygon2D);
  PackedVector2Array points;
  for (Vector2 p :
       {Vector2(0, 0), Vector2(0, 26), Vector2(7, 20), Vector2(12, 31),
        Vector2(17, 29), Vector2(12, 18), Vector2(22, 18)})
    points.push_back(p);
  cursor->set_polygon(points);
  cursor->set_color(Color(0.05, 0.05, 0.05));
  layer->add_child(cursor);
  auto *inside = memnew(Polygon2D);
  PackedVector2Array inner;
  for (Vector2 p :
       {Vector2(2, 5), Vector2(2, 22), Vector2(8, 17), Vector2(13, 28),
        Vector2(14, 27), Vector2(9, 16), Vector2(17, 16)})
    inner.push_back(p);
  inside->set_polygon(inner);
  inside->set_color(Color(1, 1, 1));
  cursor->add_child(inside);
}

bool start_engine() {
  if (running || !loaded || !context_ready || failed)
    return running;
  os = new RetroOS;
  static bool registered = false;
  if (!registered) {
    DisplayServer::register_create_function("libretro", RetroDisplay::create,
                                            RetroDisplay::drivers);
    registered = true;
  }
  std::vector<std::string> args = {"--main-pack",
                                   content_path,
                                   "--display-driver",
                                   "libretro",
                                   "--rendering-method",
                                   "gl_compatibility",
                                   "--rendering-driver",
                                   "opengl3",
                                   "--audio-driver",
                                   "Dummy",
                                   "--resolution",
                                   "1280x800",
                                   "--fixed-fps",
                                   "60",
                                   "--disable-crash-handler",
                                   "--",
                                   "--mini-2d"};
  std::vector<char *> argv;
  for (auto &arg : args)
    argv.push_back(arg.data());
  if (Main::setup("iconsmini_libretro", argv.size(), argv.data(), false) !=
      OK) {
    failed = true;
    message(
        "Could not initialize Godot. Check the RetroArch log and content PCK.");
    return false;
  }
  auto *audio = AudioDriverDummy::get_dummy_singleton();
  audio->set_use_threads(false);
  audio->set_mix_rate(RATE);
  audio->set_speaker_mode(AudioDriver::SPEAKER_MODE_STEREO);
  GLES3::TextureStorage::system_fbo = hw.get_current_framebuffer();
  if (Main::setup2() != OK || Main::start() != EXIT_SUCCESS) {
    failed = true;
    message("Could not start Icons Mini 2D. See the RetroArch log.");
    return false;
  }
  os->get_main_loop()->initialize();
  running = true;
  DirAccess::make_dir_recursive_absolute(String::utf8(save_path.c_str()));
  make_cursor();
  if (logger)
    logger(RETRO_LOG_INFO, "[Icons Mini] Started 1280x800, 60 Hz. Saves: %s\n",
           save_path.c_str());
  return true;
}

void reset_context() {
  context_ready = true;
  // Start on retro_run, after the frontend has finished initializing its
  // framebuffer.
}
void destroy_context() {
  stop_engine();
  context_ready = false;
}

bool button(unsigned id) {
  return input_state && input_state(0, RETRO_DEVICE_JOYPAD, 0, id);
}
void key_event(Key key, bool pressed, char32_t unicode = 0,
               uint16_t modifiers = 0) {
  Ref<InputEventKey> event;
  event.instantiate();
  event->set_keycode(key);
  event->set_physical_keycode(key);
  event->set_unicode(unicode);
  event->set_shift_pressed(modifiers & RETROKMOD_SHIFT);
  event->set_ctrl_pressed(modifiers & RETROKMOD_CTRL);
  event->set_alt_pressed(modifiers & RETROKMOD_ALT);
  event->set_meta_pressed(modifiers & RETROKMOD_META);
  event->set_pressed(pressed);
  Input::get_singleton()->parse_input_event(event);
}
Key translate_key(unsigned key) {
  if (key >= RETROK_a && key <= RETROK_z)
    return Key('A' + key - RETROK_a);
  if (key >= RETROK_SPACE && key <= RETROK_BACKQUOTE)
    return Key(key);
  switch (key) {
  case RETROK_RETURN:
    return Key::ENTER;
  case RETROK_ESCAPE:
    return Key::ESCAPE;
  case RETROK_BACKSPACE:
    return Key::BACKSPACE;
  case RETROK_TAB:
    return Key::TAB;
  case RETROK_DELETE:
    return Key::KEY_DELETE;
  case RETROK_LEFT:
    return Key::LEFT;
  case RETROK_RIGHT:
    return Key::RIGHT;
  case RETROK_UP:
    return Key::UP;
  case RETROK_DOWN:
    return Key::DOWN;
  case RETROK_LSHIFT:
  case RETROK_RSHIFT:
    return Key::SHIFT;
  case RETROK_LCTRL:
  case RETROK_RCTRL:
    return Key::CTRL;
  case RETROK_LALT:
  case RETROK_RALT:
    return Key::ALT;
  case RETROK_HOME:
    return Key::HOME;
  case RETROK_END:
    return Key::END;
  default:
    return Key::NONE;
  }
}
void mouse_button(MouseButton button, bool down) {
  Ref<InputEventMouseButton> event;
  event.instantiate();
  event->set_position(pointer);
  event->set_global_position(pointer);
  event->set_button_index(button);
  event->set_pressed(down);
  event->set_button_mask(mouse_left ? MouseButtonMask::LEFT
                                    : MouseButtonMask::NONE);
  Input::get_singleton()->parse_input_event(event);
}
void poll_input() {
  if (!input_state)
    return;
  if (input_poll)
    input_poll();
  Vector2 before = pointer;
  auto axis = [](int id) {
    float v = input_state(0, RETRO_DEVICE_ANALOG,
                          RETRO_DEVICE_INDEX_ANALOG_LEFT, id) /
              32767.0f;
    return std::abs(v) < 0.18f
               ? 0.0f
               : std::copysign((std::abs(v) - 0.18f) / 0.82f, v);
  };
  float speed = button(RETRO_DEVICE_ID_JOYPAD_L2) ? 3.0f : 12.0f;
  pointer +=
      Vector2(axis(RETRO_DEVICE_ID_ANALOG_X), axis(RETRO_DEVICE_ID_ANALOG_Y)) *
      speed;
  pointer += Vector2(int(button(RETRO_DEVICE_ID_JOYPAD_RIGHT)) -
                         int(button(RETRO_DEVICE_ID_JOYPAD_LEFT)),
                     int(button(RETRO_DEVICE_ID_JOYPAD_DOWN)) -
                         int(button(RETRO_DEVICE_ID_JOYPAD_UP))) *
             speed;
  pointer +=
      Vector2(input_state(0, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_X),
              input_state(0, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_Y));
  bool touch =
      input_state(0, RETRO_DEVICE_POINTER, 0, RETRO_DEVICE_ID_POINTER_PRESSED);
  if (touch) {
    pointer.x =
        (input_state(0, RETRO_DEVICE_POINTER, 0, RETRO_DEVICE_ID_POINTER_X) +
         32767.0f) *
        WIDTH / 65534.0f;
    pointer.y =
        (input_state(0, RETRO_DEVICE_POINTER, 0, RETRO_DEVICE_ID_POINTER_Y) +
         32767.0f) *
        HEIGHT / 65534.0f;
  }
  pointer.x = CLAMP(pointer.x, 0.0f, float(WIDTH - 1));
  pointer.y = CLAMP(pointer.y, 0.0f, float(HEIGHT - 1));
  if (pointer != before) {
    Ref<InputEventMouseMotion> event;
    event.instantiate();
    event->set_position(pointer);
    event->set_global_position(pointer);
    event->set_relative(pointer - before);
    event->set_button_mask(mouse_left ? MouseButtonMask::LEFT
                                      : MouseButtonMask::NONE);
    Input::get_singleton()->parse_input_event(event);
  }
  bool left = touch || button(RETRO_DEVICE_ID_JOYPAD_B) ||
              button(RETRO_DEVICE_ID_JOYPAD_R2) ||
              input_state(0, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_LEFT);
  bool right =
      button(RETRO_DEVICE_ID_JOYPAD_Y) ||
      input_state(0, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_RIGHT);
  if (left != mouse_left) {
    mouse_left = left;
    mouse_button(MouseButton::LEFT, left);
  }
  if (right != mouse_right) {
    mouse_right = right;
    mouse_button(MouseButton::RIGHT, right);
  }
  bool wheel_up =
      input_state(0, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_WHEELUP);
  bool wheel_down =
      input_state(0, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_WHEELDOWN);
  // Shoulder buttons repeat scroll at 10 Hz.
  if (Engine::get_singleton()->get_process_frames() % 6 == 0) {
    wheel_up |= button(RETRO_DEVICE_ID_JOYPAD_L);
    wheel_down |= button(RETRO_DEVICE_ID_JOYPAD_R);
  }
  for (auto pair : {std::make_pair(wheel_up, MouseButton::WHEEL_UP),
                    std::make_pair(wheel_down, MouseButton::WHEEL_DOWN)}) {
    if (pair.first) {
      mouse_button(pair.second, true);
      mouse_button(pair.second, false);
    }
  }
  const unsigned pad_buttons[] = {
      RETRO_DEVICE_ID_JOYPAD_A, RETRO_DEVICE_ID_JOYPAD_START,
      RETRO_DEVICE_ID_JOYPAD_X, RETRO_DEVICE_ID_JOYPAD_SELECT,
      RETRO_DEVICE_ID_JOYPAD_R3};
  const Key mapped[] = {Key::ESCAPE, Key::ESCAPE, Key::SPACE, Key::TAB,
                        Key::ENTER};
  for (int i = 0; i < 5; ++i) {
    bool down = button(pad_buttons[i]);
    if (down != pad_keys[i]) {
      key_event(mapped[i], down);
      pad_keys[i] = down;
    }
  }
  for (const auto &event : keyboard_events) {
    key_event(translate_key(event.code), event.down, event.character,
              event.modifiers);
  }
  keyboard_events.clear();
  for (unsigned k = 0; !keyboard_callback_enabled && k < RETROK_LAST; ++k) {
    bool down = input_state(0, RETRO_DEVICE_KEYBOARD, 0, k);
    if (down != keys[k]) {
      Key translated = translate_key(k);
      if (translated != Key::NONE)
        key_event(translated, down, k >= 32 && k < 127 ? k : 0);
      keys[k] = down;
    }
  }
  if (cursor)
    cursor->set_position(SceneTree::get_singleton()
                             ->get_root()
                             ->get_final_transform()
                             .affine_inverse()
                             .xform(pointer));
  Input::get_singleton()->flush_buffered_events();
}
} // namespace

// Used by the tiny renderer patch instead of platform GL/GLX loaders.
void (*festquest_gl_proc(const char *name))() {
  return hw.get_proc_address(name);
}

extern "C" {
RETRO_API unsigned retro_api_version() { return RETRO_API_VERSION; }
RETRO_API void retro_set_environment(retro_environment_t cb) {
  environment = cb;
}
RETRO_API void retro_set_video_refresh(retro_video_refresh_t cb) { video = cb; }
RETRO_API void retro_set_audio_sample(retro_audio_sample_t cb) {
  audio_sample = cb;
}
RETRO_API void retro_set_audio_sample_batch(retro_audio_sample_batch_t cb) {
  audio_batch = cb;
}
RETRO_API void retro_set_input_poll(retro_input_poll_t cb) { input_poll = cb; }
RETRO_API void retro_set_input_state(retro_input_state_t cb) {
  input_state = cb;
}
RETRO_API void retro_set_controller_port_device(unsigned, unsigned) {}
RETRO_API void retro_init() {
  retro_log_callback log = {};
  if (environment(RETRO_ENVIRONMENT_GET_LOG_INTERFACE, &log))
    logger = log.log;
}
RETRO_API void retro_deinit() {
  stop_engine();
  festquest_finalize_thread_locals();
  loaded = false;
}
RETRO_API void retro_get_system_info(retro_system_info *info) {
  *info = {};
  info->library_name = "Icons Mini 2D";
  info->library_version = ICONSMINI_BUILD_VERSION " / Godot 4.7.2";
  info->valid_extensions = "pck";
  info->need_fullpath = true;
  info->block_extract = false;
}
RETRO_API void retro_get_system_av_info(retro_system_av_info *info) {
  *info = {{WIDTH, HEIGHT, WIDTH, HEIGHT, float(WIDTH) / HEIGHT}, {FPS, RATE}};
}
RETRO_API unsigned retro_get_region() { return RETRO_REGION_NTSC; }
RETRO_API bool retro_load_game(const retro_game_info *game) {
  if (!game || !game->path || loaded)
    return false;
  // Reject a missing or obviously wrong content file before initializing engine
  // globals.
  FILE *pack = fopen(game->path, "rb");
  char magic[4] = {};
  bool valid =
      pack && fread(magic, 1, 4, pack) == 4 && std::string(magic, 4) == "GDPC";
  if (pack)
    fclose(pack);
  if (!valid) {
    message("Select the Icons Mini 2D .pck supplied with this core.");
    return false;
  }
  content_path = game->path;
  const char *dir = nullptr;
  if (!environment(RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY, &dir) || !dir ||
      !*dir) {
    message("Set a writable RetroArch Save Files directory before loading "
            "Icons Mini.");
    return false;
  }
  save_path = std::string(dir) + "/IconsMini2D";
  retro_pixel_format format = RETRO_PIXEL_FORMAT_XRGB8888;
  if (!environment(RETRO_ENVIRONMENT_SET_PIXEL_FORMAT, &format))
    return false;
  hw = {};
  hw.context_type = RETRO_HW_CONTEXT_OPENGL_CORE;
  hw.version_major = 3;
  hw.version_minor = 3;
  hw.context_reset = reset_context;
  hw.context_destroy = destroy_context;
  hw.depth = true;
  hw.stencil = true;
  hw.bottom_left_origin = true;
  hw.cache_context = true;
  if (!environment(RETRO_ENVIRONMENT_SET_HW_RENDER, &hw)) {
    message("Icons Mini requires OpenGL 3.3. Select RetroArch's glcore video "
            "driver.");
    return false;
  }
  static retro_input_descriptor descriptors[] = {
      {0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_B, "Click / drag"},
      {0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A, "Back / cancel"},
      {0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_Y, "Right click"},
      {0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_X, "Space"},
      {0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_L, "Scroll up"},
      {0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_R, "Scroll down"},
      {0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_L2,
       "Precision pointer"},
      {0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_R2, "Click / drag"},
      {0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_START, "Pause / back"},
      {0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_SELECT, "Tab"},
      {0, RETRO_DEVICE_ANALOG, RETRO_DEVICE_INDEX_ANALOG_LEFT,
       RETRO_DEVICE_ID_ANALOG_X, "Pointer X"},
      {0, RETRO_DEVICE_ANALOG, RETRO_DEVICE_INDEX_ANALOG_LEFT,
       RETRO_DEVICE_ID_ANALOG_Y, "Pointer Y"},
      {0, 0, 0, 0, nullptr}};
  environment(RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS, descriptors);
  retro_keyboard_callback keyboard = {keyboard_callback};
  keyboard_callback_enabled =
      environment(RETRO_ENVIRONMENT_SET_KEYBOARD_CALLBACK, &keyboard);
  loaded = true;
  failed = false;
  pointer = Vector2(WIDTH / 2, HEIGHT / 2);
  return true;
}
RETRO_API bool retro_load_game_special(unsigned, const retro_game_info *,
                                       size_t) {
  return false;
}
RETRO_API void retro_unload_game() {
  stop_engine();
  loaded = false;
}
RETRO_API void retro_reset() {
  // Reset the game scene without destroying/reinitializing the engine's global
  // registries.
  if (running)
    SceneTree::get_singleton()->change_scene_to_file(
        "res://icons_mini/scenes/mini_main.tscn");
}
RETRO_API void retro_run() {
  if (!start_engine()) {
    if (failed)
      environment(RETRO_ENVIRONMENT_SHUTDOWN, nullptr);
    if (video)
      video(nullptr, WIDTH, HEIGHT, 0);
    return;
  }
  GLES3::TextureStorage::system_fbo = hw.get_current_framebuffer();
  glBindFramebuffer(GL_FRAMEBUFFER, GLES3::TextureStorage::system_fbo);
  poll_input();
  bool quit = Main::iteration();
  int32_t mixed[2 * RATE / FPS];
  int16_t pcm[2 * RATE / FPS];
  AudioDriverDummy::get_dummy_singleton()->mix_audio(RATE / FPS, mixed);
  for (unsigned i = 0; i < 2 * RATE / FPS; ++i)
    pcm[i] = mixed[i] >> 16;
  if (audio_batch)
    audio_batch(pcm, RATE / FPS);
  else if (audio_sample)
    for (unsigned i = 0; i < RATE / FPS; ++i)
      audio_sample(pcm[2 * i], pcm[2 * i + 1]);
  if (video)
    video(RETRO_HW_FRAME_BUFFER_VALID, WIDTH, HEIGHT, 0);
  if (quit)
    environment(RETRO_ENVIRONMENT_SHUTDOWN, nullptr);
}
RETRO_API size_t retro_serialize_size() { return 0; }
RETRO_API bool retro_serialize(void *, size_t) { return false; }
RETRO_API bool retro_unserialize(const void *, size_t) { return false; }
RETRO_API void *retro_get_memory_data(unsigned) { return nullptr; }
RETRO_API size_t retro_get_memory_size(unsigned) { return 0; }
RETRO_API void retro_cheat_reset() {}
RETRO_API void retro_cheat_set(unsigned, bool, const char *) {}
}
