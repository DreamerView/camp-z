extends PanelContainer
## A passive chip shared by the room screen and the game HUD. No network traffic of its own.

const Style = preload("res://scripts/interface_style.gd")
const GOOD := Color("#9bc993")
var label: Label
var dot: PanelContainer
var dot_skin: StyleBoxFlat
var last_state := ""
var last_ms := -2
var last_transport := ""

func _ready() -> void:
	name = "RelayIndicator"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	add_theme_stylebox_override("panel", Style.flat(Color(Style.BG, 0.82), 9, 4, 8))
	var row := Style.row(self, 7)
	dot_skin = Style.flat(Style.MUT, 0, 0, 4)
	dot = Style.box(row, dot_skin)
	dot.custom_minimum_size = Vector2(7, 7)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label = Style.text(row, "", 14, Style.LIGHT)
	hide()

func refresh(peer, enabled: bool) -> void:
	var state: String = peer.game_latency_status() if enabled and is_instance_valid(peer) else "hidden"
	visible = state != "hidden"
	if not visible:
		return
	var transport: String = peer.active_transport()
	var ms: int = peer.game_latency_ms()
	if state == last_state and ms == last_ms and transport == last_transport:
		return
	last_state = state
	last_ms = ms
	last_transport = transport
	var marker := "P2P / RELAY" if transport == "MIXED" else transport
	if marker not in ["P2P", "RELAY", "P2P / RELAY", "LAN"]:
		marker = "Сеть"
	var tint := Style.MUT
	match state:
		"good", "fair", "poor":
			label.text = "%s · %d мс" % [marker, ms] if ms >= 0 else "%s · измеряем…" % marker
			tint = GOOD if state == "good" else (Style.ORANGE if state == "fair" else Style.SALMON)
		"connected":
			label.text = "%s · на связи" % marker
			tint = GOOD
		"retrying":
			label.text = "Переподключение…"
			tint = Style.ORANGE
		"stale":
			label.text = "%s · нет ответа" % marker
			tint = Style.SALMON
		"lost":
			label.text = "Связь потеряна"
			tint = Style.SALMON
		_:
			label.text = "%s · измеряем…" % marker
	dot_skin.bg_color = tint
