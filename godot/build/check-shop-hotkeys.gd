extends SceneTree

const Rules = preload("res://scripts/rules.gd")

func _initialize() -> void:
	verify.call_deferred()

func key(code: Key, repeat := false, ctrl := false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	event.echo = repeat
	event.ctrl_pressed = ctrl
	root.push_input(event, true)

func verify() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.hero_id = "engineer"
	game.request_start()
	game.start_game()
	game.sound_on = false
	game.set_physics_process(false)
	game.place_hero(Rules.CAMP_AT + Vector2(-4.05, -0.5))
	game.gold = 2000
	key(KEY_B)
	var journal: CampMenu = game.ui.camp_menu
	assert(game.camp_menu_open and journal.tab == "shop", "B opens the actual armory menu")
	assert(journal.gear["weapon:shotgun"].act.text.begins_with("[T]"))
	assert(not journal.gear["ammo:shotgun"].act.is_visible_in_tree(), "ammo is hidden until the weapon is owned")
	var before: int = game.gold
	var price: int = game.weapon_price("shotgun")
	key(KEY_T, false, true)
	assert(game.gold == before and not game.weapons.has("shotgun"), "a browser modifier never buys")
	key(KEY_T)
	assert(game.weapons.has("shotgun") and game.gold == before - price, "one key buys at the normal price")
	assert(journal.last_purchases.get("shop") == "weapon:shotgun")
	assert(journal.repeat_button() == null, "a weapon already in the kit must not be bought twice")
	assert(journal.gear["ammo:shotgun"].act.text.begins_with("[G]"), "newly available ammo has a stable key")
	assert(journal.gear["ammo:shotgun"].act.text.contains("Купить патроны"))
	assert(journal.gear["weapon:shotgun"].line.text.contains("Оружие уже куплено"))
	assert(journal.gear["ammo:shotgun"].act.get_parent() == journal.gear["weapon:shotgun"].act.get_parent(), "shared card")
	assert(journal.gear["ammo:shotgun"].act.get_index() < journal.gear["weapon:shotgun"].act.get_index(), "ammo is the primary action")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		journal.scroll.ensure_control_visible(journal.gear["weapon:shotgun"].card)
		await process_frame
		await RenderingServer.frame_post_draw
		assert(root.get_texture().get_image().save_png(args[0].path_join("armory-owned-ammo.png")) == OK)
	game.reserves["shotgun"] = 0
	journal.refresh()
	var pack_price: int = game.ammo_price("shotgun")
	before = game.gold
	key(KEY_G)
	assert(game.gold == before - pack_price and journal.last_purchases.get("shop") == "ammo:shotgun")
	key(KEY_G, true)
	assert(game.gold == before - pack_price, "holding the key does not buy again")
	key(KEY_B)
	assert(not game.camp_menu_open, "B closes without using Escape")
	key(KEY_R)
	assert(game.gold == before - pack_price, "repeat does not buy while the menu is closed")
	key(KEY_B)
	key(KEY_R)
	assert(game.gold == before - 2 * pack_price, "R repeats the confirmed purchase after reopening")
	journal.show_tab("medpost")
	key(KEY_R)
	assert(game.gold == before - 2 * pack_price, "repeat does not cross tabs")
	game.gold = 0
	journal.show_tab("shop")
	key(KEY_R)
	assert(game.gold == 0 and journal.last_purchases.get("shop") == "ammo:shotgun", "blocked purchase does not spend or replace the last purchase")
	game.apply_coop_purchase("medkit", "")
	assert(journal.last_purchases.get("medpost") == "medkit", "confirmed server purchase is remembered")
	print("PASS shop shortcuts: stable labels, actual purchases, repeat, blockers, scope and exit")
	quit()
