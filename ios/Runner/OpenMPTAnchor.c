// Pulls libopenmpt into the final binary (paired with -force_load in
// Flutter/OpenMPT.xcconfig) so Dart FFI can resolve openmpt_* via
// DynamicLibrary.process().

// Symbol address only — no call, no header dependency.
extern char openmpt_module_create_from_memory2;
extern char openmpt_module_ext_create_from_memory;
extern char openmpt_module_set_repeat_count;
extern char openmpt_module_get_current_channel_vu_left;

__attribute__((used)) void nazrin_openmpt_anchor(void) {
  (void)&openmpt_module_create_from_memory2;
  (void)&openmpt_module_ext_create_from_memory;
  (void)&openmpt_module_set_repeat_count;
  (void)&openmpt_module_get_current_channel_vu_left;
}
