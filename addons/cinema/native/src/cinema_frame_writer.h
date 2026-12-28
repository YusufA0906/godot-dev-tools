#pragma once

// Movie Maker writer for the cinematic recorder, with film-like motion blur
// (the Cinema add-on, addons/cinema/README.md; built by native/build.ps1 here).
//   godot --write-movie <dir>/frame.cine --fixed-fps <fps x subframes> ... -- --subframes=8 --shutter=0.5
// The game renders `subframes` frames per video frame; the first
// round(subframes x shutter) of each group (180 degrees = half) are averaged
// in linear light and written as <dir>/frame########.png (RGB); every frame's
// audio goes to <dir>/frame.wav. subframes=1 writes each frame as it is (the
// sRGB -> linear -> sRGB round trip is exact).
// Frames are dropped while `hold` is on (from the start: loading and the
// pre-roll); the recorder turns it off at the first real frame, so the PNGs
// and the WAV start there, numbered from 0. The engine's singleton
// "CinemaFrameWriter" is this writer.

#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/movie_writer.hpp>

#include <vector>

namespace godot {

class CinemaFrameWriter : public MovieWriter {
	GDCLASS(CinemaFrameWriter, MovieWriter)

	bool hold = true;
	int subframes = 1;
	int open = 1;
	int sub = 0;
	int fps = 60;
	int frames_written = 0;
	String base_path;
	Ref<FileAccess> wav;
	uint64_t wav_data_pos = 0;
	uint32_t mix_rate = 48000;
	int channels = 2;
	uint32_t audio_block = 0;
	std::vector<uint32_t> acc; // linear RGB sums, 3 per pixel
	int acc_n = 0;
	Vector2i acc_size;

	void _reset_group();

protected:
	static void _bind_methods();

public:
	// Shared by the writer and blend() (so the check tests the real code).
	void add_image(const Ref<Image> &p_image);
	Ref<Image> finish_image();

	// For the check: the blend of these images, as the writer would write it.
	Ref<Image> blend(const TypedArray<Image> &p_images);

	void set_hold(bool p_hold);
	bool get_hold() const { return hold; }
	int get_frames_written() const { return frames_written; }
	int get_subframes() const { return subframes; }
	int get_open() const { return open; }
	int get_fps() const { return fps; }

	uint32_t _get_audio_mix_rate() const override;
	AudioServer::SpeakerMode _get_audio_speaker_mode() const override;
	bool _handles_file(const String &p_path) const override;
	PackedStringArray _get_supported_extensions() const override;
	Error _write_begin(const Vector2i &p_movie_size, uint32_t p_fps, const String &p_base_path) override;
	Error _write_frame(const Ref<Image> &p_frame_image, const void *p_audio_frame_block) override;
	void _write_end() override;
};

} // namespace godot
