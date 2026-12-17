## Local visual preference. No gameplay values, geometry, RNG or packet formats depend on it.
extends RefCounted

const IDS := ["summer", "autumn", "winter"]
const TITLES := ["Лето", "Осень", "Зима"]
const SECTION := "options"
const KEY := "season"
const SUMMER := 0
const AUTUMN := 1
const WINTER := 2
const AMBIENT := [Color("#abb8d1"), Color("#b7ad9d"), Color("#b8c5dc")]
const FOG := [Color("#687687"), Color("#817368"), Color("#8395a8")]
const SUN := [Color("#ffd3a5"), Color("#ffd09a"), Color("#efeff5")]
const FOLIAGE := [Vector3.ONE, Vector3(1.17, 0.89, 0.61), Vector3(0.82, 0.91, 0.99)]

static func valid(index: int) -> int:
	return index if index >= 0 and index < IDS.size() else SUMMER

static func load_choice(settings: ConfigFile) -> int:
	var id := str(settings.get_value(SECTION, KEY, "summer"))
	return valid(IDS.find(id))

static func save_choice(settings: ConfigFile, index: int) -> void:
	settings.set_value(SECTION, KEY, IDS[valid(index)])

static func next(index: int) -> int:
	return (valid(index) + 1) % IDS.size()

static func title(index: int) -> String:
	return TITLES[valid(index)]

## Existing decoration batches only; the same quality profile still caps their density.
static func decor_share(index: int, kind: String) -> float:
	if index == WINTER:
		if kind == "flowers_cream" or kind == "flowers_coral":
			return 0.0
		if kind == "grass":
			return 0.18
		return 0.55
	if index == AUTUMN and (kind == "flowers_cream" or kind == "flowers_coral"):
		return 0.3
	return 1.0
