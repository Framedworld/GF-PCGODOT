// PCGODOT native acceleration library: registers the classes with Godot.
// Copyright 2026 Framedworld. Licensed under the Apache License, Version 2.0.
#include "loom_box_index.h"
#include "loom_point_index.h"
#include "loom_sort.h"

#include <gdextension_interface.h>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

namespace {

void pcgodot_register(godot::ModuleInitializationLevel p_level) {
	if (p_level == godot::MODULE_INITIALIZATION_LEVEL_SCENE) {
		godot::ClassDB::register_class<godot::LoomPointIndex>();
		godot::ClassDB::register_class<godot::LoomBoxIndex>();
		godot::ClassDB::register_class<godot::LoomSort>();
	}
}

void pcgodot_unregister(godot::ModuleInitializationLevel) {
}

} // namespace

extern "C" GDExtensionBool GDE_EXPORT pcgodot_library_init(GDExtensionInterfaceGetProcAddress p_get_proc_address, GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization) {
	godot::GDExtensionBinding::InitObject binding(p_get_proc_address, p_library, r_initialization);
	binding.register_initializer(pcgodot_register);
	binding.register_terminator(pcgodot_unregister);
	binding.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
	return binding.init();
}
