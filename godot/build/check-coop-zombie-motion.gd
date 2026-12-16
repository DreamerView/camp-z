extends SceneTree
const WorldSync = preload("res://scripts/net/coop_world.gd")

class Proxy:
	var at := Vector2.ZERO
	var net_target := Vector2.ZERO
	var net_vel := Vector2.ZERO
	var net_age := 0.0

func _initialize() -> void:
	var proxy := Proxy.new()
	for i in range(1, 16):
		var sample := Vector2(i * 0.36, 0.0)
		WorldSync._enemy_sample(proxy, sample, 0.1)
		assert(proxy.net_vel.is_equal_approx(Vector2(3.6, 0.0)), "steady host travel must produce steady guest velocity")
		for frame in 6:
			var previous := proxy.at
			WorldSync._step_enemy_visual(proxy, 1.0 / 60.0)
			assert(proxy.at.x >= previous.x)
		assert(proxy.net_target == sample, "render steps must not dirty the authoritative sample")
	# One lost sample doubles the authoritative distance, not the estimated speed.
	WorldSync._enemy_sample(proxy, Vector2(17 * 0.36, 0.0), 0.2)
	assert(proxy.net_vel.is_equal_approx(Vector2(3.6, 0.0)))
	for frame in 120:
		WorldSync._step_enemy_visual(proxy, 1.0 / 60.0)
	assert(proxy.at.x <= proxy.net_target.x + 3.6 * 0.15 + 0.001, "prediction must stop on a stalled network")
	var old := proxy.at
	WorldSync._enemy_sample(proxy, Vector2(31.0, 0.0), 0.1)
	WorldSync._step_enemy_visual(proxy, 1.0 / 60.0)
	assert(old.distance_to(proxy.at) <= 20.0 / 60.0 + 0.001, "large corrections must not teleport")
	print("PASS coop zombie motion: immutable samples, gap compensation, bounded prediction and correction")
	quit()
