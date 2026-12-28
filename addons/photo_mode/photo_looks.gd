class_name PhotoLooks
extends RefCounted
## Photo mode's film looks: the film_look.gdshader values and the 60s presets.

## [key, name, min, max, default]
const KEYS := [
	["exposure", "Exposure", -2.0, 2.0, 0.0],
	["contrast", "Contrast", 0.5, 2.0, 1.0],
	["saturation", "Saturation", 0.0, 2.0, 1.0],
	["warmth", "Warmth", -1.0, 1.0, 0.0],
	["tint", "Tint", -1.0, 1.0, 0.0],
	["fade", "Faded blacks", 0.0, 0.5, 0.0],
	["mono", "Black and white", 0.0, 1.0, 0.0],
	["sepia", "Sepia", 0.0, 1.0, 0.0],
	["halation", "Halation", 0.0, 1.0, 0.0],
	["vignette", "Vignette", 0.0, 1.0, 0.0],
	["grain", "Grain", 0.0, 1.0, 0.0],
]

## Presets set every key (missing ones go back to their default).
const PRESETS := {
	"None": {},
	"Slide film": {"contrast": 1.18, "saturation": 1.22, "warmth": 0.25, "halation": 0.15, "vignette": 0.25, "grain": 0.15},
	"Press black and white": {"contrast": 1.35, "mono": 1.0, "vignette": 0.3, "grain": 0.45},
	"Faded print": {"contrast": 0.9, "saturation": 0.72, "warmth": 0.35, "tint": -0.12, "fade": 0.12, "vignette": 0.4, "grain": 0.25},
	"Sepia": {"contrast": 1.1, "sepia": 1.0, "fade": 0.06, "vignette": 0.45, "grain": 0.3},
	"Cool reversal": {"contrast": 1.12, "saturation": 1.05, "warmth": -0.3, "tint": 0.1, "vignette": 0.2, "grain": 0.15},
	"Home movie": {"exposure": 0.1, "contrast": 1.05, "saturation": 1.1, "warmth": 0.3, "fade": 0.08, "halation": 0.35, "vignette": 0.55, "grain": 0.5},
}


static func defaults() -> Dictionary:
	var d := {}
	for k: Array in KEYS:
		d[k[0]] = k[4]
	return d


static func preset(name: String) -> Dictionary:
	var d := defaults()
	d.merge(PRESETS.get(name, {}), true)
	return d


## The preset these values match, or "" (custom).
static func match_preset(values: Dictionary) -> String:
	for n: String in PRESETS:
		var p := preset(n)
		var same := true
		for k in p:
			if absf(float(values.get(k, p[k])) - float(p[k])) > 0.001:
				same = false
				break
		if same:
			return n
	return ""
