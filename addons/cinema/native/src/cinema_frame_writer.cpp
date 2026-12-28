#include "cinema_frame_writer.h"

#include <godot_cpp/classes/os.hpp>
#include <godot_cpp/classes/project_settings.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <algorithm>
#include <cmath>
#include <thread>

using namespace godot;

namespace {

uint16_t to_lin[256];
uint8_t to_srgb[65536];
bool luts_ready = false;

void make_luts() {
	if (luts_ready) {
		return;
	}
	for (int i = 0; i < 256; i++) {
		double c = i / 255.0;
		double l = c <= 0.04045 ? c / 12.92 : std::pow((c + 0.055) / 1.055, 2.4);
		to_lin[i] = uint16_t(std::lround(l * 65535.0));
	}
	for (int i = 0; i < 65536; i++) {
		double l = i / 65535.0;
		double c = l <= 0.0031308 ? l * 12.92 : 1.055 * std::pow(l, 1.0 / 2.4) - 0.055;
		to_srgb[i] = uint8_t(std::clamp(std::lround(c * 255.0), 0L, 255L));
	}
	luts_ready = true;
}

// Splits [0, n) over a few threads (4K frames are 8 M pixels).
template <typename F>
void parallel(int64_t n, F f) {
	int t = int(std::clamp<int64_t>(n / 250000, 1, std::max(1u, std::thread::hardware_concurrency())));
	if (t == 1) {
		f(0, n);
		return;
	}
	std::vector<std::thread> threads;
	int64_t step = (n + t - 1) / t;
	for (int i = 0; i < t; i++) {
		int64_t a = i * step, b = std::min(n, a + step);
		if (a < b) {
			threads.emplace_back(f, a, b);
		}
	}
	for (std::thread &th : threads) {
		th.join();
	}
}

String zeros(int i) {
	return String::num_int64(i).pad_zeros(8);
}

} // namespace

void CinemaFrameWriter::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_hold", "hold"), &CinemaFrameWriter::set_hold);
	ClassDB::bind_method(D_METHOD("get_hold"), &CinemaFrameWriter::get_hold);
	ClassDB::bind_method(D_METHOD("get_frames_written"), &CinemaFrameWriter::get_frames_written);
	ClassDB::bind_method(D_METHOD("get_subframes"), &CinemaFrameWriter::get_subframes);
	ClassDB::bind_method(D_METHOD("get_open"), &CinemaFrameWriter::get_open);
	ClassDB::bind_method(D_METHOD("get_fps"), &CinemaFrameWriter::get_fps);
	ClassDB::bind_method(D_METHOD("blend", "images"), &CinemaFrameWriter::blend);
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "hold"), "set_hold", "get_hold");
}

void CinemaFrameWriter::_reset_group() {
	sub = 0;
	acc_n = 0;
}

void CinemaFrameWriter::set_hold(bool p_hold) {
	if (hold && !p_hold) {
		_reset_group();
	}
	hold = p_hold;
}

void CinemaFrameWriter::add_image(const Ref<Image> &p_image) {
	ERR_FAIL_COND(p_image.is_null());
	make_luts();
	Ref<Image> img = p_image;
	if (img->get_format() != Image::FORMAT_RGBA8 && img->get_format() != Image::FORMAT_RGB8) {
		img = p_image->duplicate();
		img->convert(Image::FORMAT_RGBA8);
	}
	const int stride = img->get_format() == Image::FORMAT_RGBA8 ? 4 : 3;
	const Vector2i size = img->get_size();
	const int64_t n = int64_t(size.x) * size.y;
	if (acc_n == 0 || size != acc_size) {
		acc.assign(n * 3, 0);
		acc_size = size;
		acc_n = 0;
	}
	const uint8_t *src = img->ptr();
	uint32_t *dst = acc.data();
	parallel(n, [src, dst, stride](int64_t a, int64_t b) {
		for (int64_t i = a; i < b; i++) {
			const uint8_t *s = src + i * stride;
			uint32_t *d = dst + i * 3;
			d[0] += to_lin[s[0]];
			d[1] += to_lin[s[1]];
			d[2] += to_lin[s[2]];
		}
	});
	acc_n++;
}

Ref<Image> CinemaFrameWriter::finish_image() {
	ERR_FAIL_COND_V(acc_n == 0, Ref<Image>());
	const int64_t n = int64_t(acc_size.x) * acc_size.y;
	PackedByteArray out;
	out.resize(n * 3);
	uint8_t *o = out.ptrw();
	const uint32_t *s = acc.data();
	const uint32_t k = uint32_t(acc_n);
	parallel(n * 3, [o, s, k](int64_t a, int64_t b) {
		for (int64_t i = a; i < b; i++) {
			o[i] = to_srgb[(s[i] + k / 2) / k];
		}
	});
	acc_n = 0;
	return Image::create_from_data(acc_size.x, acc_size.y, false, Image::FORMAT_RGB8, out);
}

Ref<Image> CinemaFrameWriter::blend(const TypedArray<Image> &p_images) {
	acc_n = 0;
	for (int i = 0; i < p_images.size(); i++) {
		add_image(p_images[i]);
	}
	return finish_image();
}

uint32_t CinemaFrameWriter::_get_audio_mix_rate() const {
	return mix_rate;
}

AudioServer::SpeakerMode CinemaFrameWriter::_get_audio_speaker_mode() const {
	return AudioServer::SPEAKER_MODE_STEREO;
}

bool CinemaFrameWriter::_handles_file(const String &p_path) const {
	return p_path.get_extension().to_lower() == "cine";
}

PackedStringArray CinemaFrameWriter::_get_supported_extensions() const {
	PackedStringArray r;
	r.push_back("cine");
	return r;
}

Error CinemaFrameWriter::_write_begin(const Vector2i &p_movie_size, uint32_t p_fps, const String &p_base_path) {
	subframes = 1;
	double shutter = 0.5;
	PackedStringArray args = OS::get_singleton()->get_cmdline_user_args();
	for (int i = 0; i < args.size(); i++) {
		if (args[i].begins_with("--subframes=")) {
			subframes = std::max(1, int(args[i].get_slice("=", 1).to_int()));
		} else if (args[i].begins_with("--shutter=")) {
			shutter = std::clamp(args[i].get_slice("=", 1).to_float(), 0.0, 1.0);
		}
	}
	fps = int(p_fps);
	open = std::clamp(int(std::lround(subframes * shutter)), 1, subframes);
	base_path = p_base_path.get_basename();
	if (base_path.is_relative_path()) {
		base_path = "res://" + base_path;
	}
	mix_rate = uint32_t(int(ProjectSettings::get_singleton()->get_setting("editor/movie_writer/mix_rate", 48000)));
	channels = 2;
	const int block_align = 4 * channels; // 32-bit PCM, as the engine mixes it
	audio_block = (mix_rate / p_fps) * block_align;
	wav = FileAccess::open(base_path + ".wav", FileAccess::WRITE_READ);
	ERR_FAIL_COND_V(wav.is_null(), ERR_CANT_OPEN);
	wav->store_buffer(String("RIFF").to_ascii_buffer());
	wav->store_32(36);
	wav->store_buffer(String("WAVEfmt ").to_ascii_buffer());
	wav->store_32(16);
	wav->store_16(1);
	wav->store_16(channels);
	wav->store_32(mix_rate);
	wav->store_32(mix_rate * block_align);
	wav->store_16(block_align);
	wav->store_16(32);
	wav->store_buffer(String("data").to_ascii_buffer());
	wav->store_32(0);
	wav_data_pos = wav->get_position();
	frames_written = 0;
	_reset_group();
	UtilityFunctions::print(vformat("CINEMA writer: %dx%d, %d sub-frames at %d fps, %d open (motion blur %s)",
			p_movie_size.x, p_movie_size.y, subframes, p_fps, open, subframes > 1 ? "on" : "off"));
	return OK;
}

Error CinemaFrameWriter::_write_frame(const Ref<Image> &p_frame_image, const void *p_audio_frame_block) {
	ERR_FAIL_COND_V(wav.is_null(), ERR_UNCONFIGURED);
	if (hold) {
		return OK;
	}
	PackedByteArray audio;
	audio.resize(audio_block);
	memcpy(audio.ptrw(), p_audio_frame_block, audio_block);
	wav->store_buffer(audio);
	if (sub < open) {
		add_image(p_frame_image);
		if (sub == open - 1) {
			Ref<Image> out = finish_image();
			Error err = out->save_png(base_path + zeros(frames_written) + ".png");
			ERR_FAIL_COND_V(err != OK, err);
			frames_written++;
		}
	}
	sub = (sub + 1) % subframes;
	return OK;
}

void CinemaFrameWriter::_write_end() {
	if (wav.is_valid()) {
		uint64_t data = wav->get_position() - wav_data_pos;
		wav->seek(4);
		wav->store_32(uint32_t(36 + data));
		wav->seek(wav_data_pos - 4);
		wav->store_32(uint32_t(data));
		wav->close();
		wav.unref();
	}
	UtilityFunctions::print(vformat("CINEMA writer: %d frames written", frames_written));
}
