#include "cinema_frame_writer.h"

#include <gdextension_interface.h>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

static CinemaFrameWriter *frame_writer = nullptr;

static void initialize(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(CinemaFrameWriter);
		// Registered here (the scene level), before the engine picks the
		// --write-movie writer (main.cpp looks right after this level).
		frame_writer = memnew(CinemaFrameWriter);
		MovieWriter::add_writer(frame_writer);
		Engine::get_singleton()->register_singleton("CinemaFrameWriter", frame_writer);
	}
}

static void uninitialize(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE && frame_writer) {
		Engine::get_singleton()->unregister_singleton("CinemaFrameWriter");
		memdelete(frame_writer);
		frame_writer = nullptr;
	}
}

extern "C" GDExtensionBool GDE_EXPORT cinema_blur_init(GDExtensionInterfaceGetProcAddress get_proc_address,
		const GDExtensionClassLibraryPtr library, GDExtensionInitialization *init) {
	GDExtensionBinding::InitObject obj(get_proc_address, library, init);
	obj.register_initializer(initialize);
	obj.register_terminator(uninitialize);
	obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return obj.init();
}
