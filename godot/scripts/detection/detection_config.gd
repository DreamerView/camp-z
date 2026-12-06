## Gameplay knowledge parameters; independent of graphical Quality presets.
extends Resource
@export var view_distance := 22.0
@export_range(1.0, 179.0) var field_of_view := 110.0
@export var scan_interval := 0.25
@export var memory_seconds := 10.0
@export var hearing_distance := 16.0
@export var noise_seconds := 3.0
@export var noise_cell_size := 8.0
@export var fade_seconds := 0.25
@export var checks_per_frame := 24
@export var rays_per_frame := 8
@export var max_markers := 192
@export var eye_height := 1.6
@export var target_height := 1.1
