// Exported C wrappers around libopenmpt for Dart FFI.
// libopenmpt itself is often built with -fvisibility=hidden; these entry
// points are forced default-visible so DynamicLibrary.process() can find them.

#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "../OpenMPT/lib/include/libopenmpt/libopenmpt.h"
#include "../OpenMPT/lib/include/libopenmpt/libopenmpt_ext.h"

#define NAZRIN_EXPORT __attribute__((visibility("default"))) __attribute__((used))

NAZRIN_EXPORT openmpt_module *nazrin_openmpt_module_create_from_memory2(
    const void *filedata,
    size_t filesize,
    openmpt_log_func logfunc,
    void *loguser,
    openmpt_error_func errfunc,
    void *erruser,
    int *error,
    const char **error_message,
    const openmpt_module_initial_ctl *ctls) {
  return openmpt_module_create_from_memory2(
      filedata, filesize, logfunc, loguser, errfunc, erruser, error,
      error_message, ctls);
}

NAZRIN_EXPORT void nazrin_openmpt_module_destroy(openmpt_module *mod) {
  openmpt_module_destroy(mod);
}

NAZRIN_EXPORT int nazrin_openmpt_module_set_render_param(
    openmpt_module *mod, int param, int32_t value) {
  return openmpt_module_set_render_param(mod, param, value);
}

NAZRIN_EXPORT int nazrin_openmpt_module_set_repeat_count(
    openmpt_module *mod, int32_t repeat_count) {
  return openmpt_module_set_repeat_count(mod, repeat_count);
}

NAZRIN_EXPORT double nazrin_openmpt_module_get_duration_seconds(
    openmpt_module *mod) {
  return openmpt_module_get_duration_seconds(mod);
}

NAZRIN_EXPORT double nazrin_openmpt_module_get_position_seconds(
    openmpt_module *mod) {
  return openmpt_module_get_position_seconds(mod);
}

NAZRIN_EXPORT double nazrin_openmpt_module_set_position_seconds(
    openmpt_module *mod, double seconds) {
  return openmpt_module_set_position_seconds(mod, seconds);
}

NAZRIN_EXPORT int32_t nazrin_openmpt_module_get_current_order(
    openmpt_module *mod) {
  return openmpt_module_get_current_order(mod);
}

NAZRIN_EXPORT int32_t nazrin_openmpt_module_get_current_row(
    openmpt_module *mod) {
  return openmpt_module_get_current_row(mod);
}

NAZRIN_EXPORT double nazrin_openmpt_module_get_time_at_position(
    openmpt_module *mod, int32_t order, int32_t row) {
  return openmpt_module_get_time_at_position(mod, order, row);
}

NAZRIN_EXPORT int32_t nazrin_openmpt_module_get_num_channels(
    openmpt_module *mod) {
  return openmpt_module_get_num_channels(mod);
}

NAZRIN_EXPORT size_t nazrin_openmpt_module_read_interleaved_float_stereo(
    openmpt_module *mod,
    int32_t samplerate,
    size_t count,
    float *interleaved_stereo) {
  return openmpt_module_read_interleaved_float_stereo(
      mod, samplerate, count, interleaved_stereo);
}

NAZRIN_EXPORT float nazrin_openmpt_module_get_current_channel_vu_mono(
    openmpt_module *mod, int32_t channel) {
  return openmpt_module_get_current_channel_vu_mono(mod, channel);
}

NAZRIN_EXPORT float nazrin_openmpt_module_get_current_channel_vu_left(
    openmpt_module *mod, int32_t channel) {
  return openmpt_module_get_current_channel_vu_left(mod, channel);
}

NAZRIN_EXPORT float nazrin_openmpt_module_get_current_channel_vu_right(
    openmpt_module *mod, int32_t channel) {
  return openmpt_module_get_current_channel_vu_right(mod, channel);
}

NAZRIN_EXPORT openmpt_module_ext *nazrin_openmpt_module_ext_create_from_memory(
    const void *filedata,
    size_t filesize,
    openmpt_log_func logfunc,
    void *loguser,
    openmpt_error_func errfunc,
    void *erruser,
    int *error,
    const char **error_message,
    const openmpt_module_initial_ctl *ctls) {
  return openmpt_module_ext_create_from_memory(
      filedata, filesize, logfunc, loguser, errfunc, erruser, error,
      error_message, ctls);
}

NAZRIN_EXPORT openmpt_module *nazrin_openmpt_module_ext_get_module(
    openmpt_module_ext *mod_ext) {
  return openmpt_module_ext_get_module(mod_ext);
}

NAZRIN_EXPORT void nazrin_openmpt_module_ext_destroy(openmpt_module_ext *mod_ext) {
  openmpt_module_ext_destroy(mod_ext);
}

NAZRIN_EXPORT int nazrin_openmpt_module_ext_get_interface(
    openmpt_module_ext *mod_ext,
    const char *interface_id,
    void *interface,
    size_t interface_size) {
  return openmpt_module_ext_get_interface(
      mod_ext, interface_id, interface, interface_size);
}

/// Reliable mute: resolves interactive in C so Dart Struct layout cannot drift.
NAZRIN_EXPORT int nazrin_openmpt_set_channel_mute(
    openmpt_module_ext *mod_ext, int32_t channel, int mute) {
  if (mod_ext == NULL) return 0;
  openmpt_module_ext_interface_interactive iface;
  memset(&iface, 0, sizeof(iface));
  if (!openmpt_module_ext_get_interface(
          mod_ext, LIBOPENMPT_EXT_C_INTERFACE_INTERACTIVE, &iface,
          sizeof(iface))) {
    return 0;
  }
  if (iface.set_channel_mute_status == NULL) return 0;
  return iface.set_channel_mute_status(mod_ext, channel, mute);
}

NAZRIN_EXPORT int nazrin_openmpt_get_channel_mute(
    openmpt_module_ext *mod_ext, int32_t channel) {
  if (mod_ext == NULL) return -1;
  openmpt_module_ext_interface_interactive iface;
  memset(&iface, 0, sizeof(iface));
  if (!openmpt_module_ext_get_interface(
          mod_ext, LIBOPENMPT_EXT_C_INTERFACE_INTERACTIVE, &iface,
          sizeof(iface))) {
    return -1;
  }
  if (iface.get_channel_mute_status == NULL) return -1;
  return iface.get_channel_mute_status(mod_ext, channel);
}

NAZRIN_EXPORT void nazrin_openmpt_anchor(void) {
  // Touched from AppDelegate so the object file is never dead-stripped.
}
