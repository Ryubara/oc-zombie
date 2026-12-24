# The wall-buy popup: the pressable card near a wall-buy. It shows the nearest wall-buy's offer
# while the player stands close and is gone when they walk away; a press of the `buy` action — the
# touch layer's place for the button, which itself takes no mouse and no focus — buys through the
# spot's own `purchase`: the points gone, the weapon given, the offer becoming the ammunition's —
# and a press the run cannot pay buys nothing. The `Use` button's path keeps working beside it (the
# desktop's buy), and the paid door is passed over (Noah scoped the popup to the wall-buys).
extends GdUnitTestSuite

const SPOT := "res://gameplay/wall_buy/wall_buy.tscn"
const CARBINE := "res://gameplay/weapon/ridgeway_carbine.tres"
const WIDGET := "res://ui/hud/hud_buy_popup.tscn"

var _arena: PlayArena
var _player: Player
var _manager: RoundManager
var _widget: HudBuyPopup


func before_test() -> void:
	InputSim.release_all()
	_arena = auto_free(PlayArena.new())
	add_child(_arena)
	_player = _arena.add_player(Vector3.ZERO)
	# The manager first: the widget's presses are read against the run that exists.
	_manager = auto_free(RoundManager.new())
	add_child(_manager)
	_manager.start_round(1)
	_widget = auto_free((load(WIDGET) as PackedScene).instantiate())
	add_child(_widget)
	await InputSim.ticks(get_tree(), 2)


func after_test() -> void:
	InputSim.release_all()
	AudioDrain.stop_all(_arena)
	_widget = null
	_manager = null
	_player = null
	_arena = null


func _add_spot(weapon_path: String, price: int, spot: Vector3) -> WallBuy:
	# auto_free: a board left in the tree would answer `prompt_text` for the tests after.
	var board: WallBuy = auto_free((load(SPOT) as PackedScene).instantiate())
	board.weapon = load(weapon_path) as WeaponDef
	board.price = price
	board.position = spot
	add_child(board)
	return board


# Puts the player within the spot's prompt range of the board.
func _stand_close() -> void:
	_player.position = Vector3(0.0, 0.0, 1.3)
	await InputSim.ticks(get_tree(), 2)


func test_the_popup_shows_the_offer_while_the_player_stands_close() -> void:
	_add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	await _stand_close()
	assert_bool(_widget.visible).is_true()
	assert_str(_widget.name_label.text).is_equal("Ridgeway Carbine")
	assert_str(_widget.price_label.text).is_equal("500")


func test_the_popup_is_gone_when_the_player_walks_away() -> void:
	_add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	await _stand_close()
	assert_bool(_widget.visible).is_true()
	_player.position = Vector3(6.0, 0.0, 0.0)
	await InputSim.ticks(get_tree(), 2)
	assert_bool(_widget.visible).is_false()


func test_a_press_of_the_buy_action_buys_through_the_spot() -> void:
	_add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	await _stand_close()
	_manager.add_points(1000)
	# The touch layer presses the action where a finger lands on the button; the widget reads it.
	Input.action_press(&"buy")
	await InputSim.ticks(get_tree(), 2)
	Input.action_release(&"buy")
	assert_int(_manager.points).is_equal(500)
	assert_int(_player.loadout.slot_of(load(CARBINE) as WeaponDef)).is_greater_equal(0)


func test_a_hold_of_the_buy_action_buys_once() -> void:
	_add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	await _stand_close()
	_manager.add_points(1000)
	Input.action_press(&"buy")
	await InputSim.ticks(get_tree(), 6)
	Input.action_release(&"buy")
	await InputSim.ticks(get_tree(), 2)
	# One purchase per press: the gun at 500, and no ammunition bought after it.
	assert_int(_manager.points).is_equal(500)
	assert_int(_player.loadout.slot_of(load(CARBINE) as WeaponDef)).is_greater_equal(0)


func test_the_button_takes_no_mouse_and_no_focus() -> void:
	_add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	await _stand_close()
	# The kit's HUD rule: no control under the HUD takes the mouse, and the card's button takes
	# no focus either — the desktop buys with the Use verb's path
	# (test_the_use_button_still_buys_with_the_popup_up), the finger with the action's.
	assert_int(_widget.buy_button.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	assert_int(_widget.buy_button.focus_mode).is_equal(Control.FOCUS_NONE)
	# A stray press signal buys nothing: the finger's path is the action, and only it.
	_widget.buy_button.pressed.emit()
	assert_int(_manager.points).is_equal(0)
	assert_int(_player.loadout.slot_of(load(CARBINE) as WeaponDef)).is_equal(-1)


func test_a_press_the_run_cannot_pay_buys_nothing() -> void:
	_add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	await _stand_close()
	Input.action_press(&"buy")
	await InputSim.ticks(get_tree(), 2)
	Input.action_release(&"buy")
	assert_int(_manager.points).is_equal(0)
	assert_int(_player.loadout.slot_of(load(CARBINE) as WeaponDef)).is_equal(-1)
	# The offer stands: the card is still there, still offering the gun.
	assert_bool(_widget.visible).is_true()
	assert_str(_widget.price_label.text).is_equal("500")


func test_the_popup_then_offers_the_ammo() -> void:
	_add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	await _stand_close()
	_manager.add_points(1000)
	Input.action_press(&"buy")
	await InputSim.ticks(get_tree(), 2)
	Input.action_release(&"buy")
	assert_str(_widget.name_label.text).is_equal("Ridgeway Carbine ammo")
	assert_str(_widget.price_label.text).is_equal("250")


func test_the_use_button_still_buys_with_the_popup_up() -> void:
	var board := _add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	assert_object(board).is_not_null()
	_player.position = Vector3(0.0, 0.0, 1.3)
	_player.facing = PI
	await InputSim.ticks(get_tree(), 2)
	_manager.add_points(1000)
	assert_bool(_widget.visible).is_true()
	# The desktop and the touch `Use` button's path: the interactor finds the board in front.
	var used := _player.interact()
	assert_object(used).is_same(board)
	assert_int(_manager.points).is_equal(500)
	assert_int(_player.loadout.slot_of(load(CARBINE) as WeaponDef)).is_greater_equal(0)


func test_the_paid_door_is_passed_over() -> void:
	# The popup answers the wall-buys (Noah's scope); the paid door keeps its text prompt.
	var door: PaidDoor = auto_free(PaidDoor.new())
	door.position = Vector3(0.0, 1.0, 0.0)
	add_child(door)
	await _stand_close()
	assert_bool(_widget.visible).is_false()
	var board := _add_spot(CARBINE, 500, Vector3(2.0, 1.0, 0.0))
	assert_object(board).is_not_null()
	await InputSim.ticks(get_tree(), 2)
	assert_bool(_widget.visible).is_true()
	assert_str(_widget.name_label.text).is_equal("Ridgeway Carbine")


func test_the_button_is_a_touch_zone_while_the_popup_shows() -> void:
	_add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	await _stand_close()
	var zones: Array[Dictionary] = _widget.touch_zones()
	assert_int(zones.size()).is_equal(1)
	assert_str(String(zones[0]["action"])).is_equal("buy")
	var rect := zones[0]["rect"] as Rect2
	var button := _widget.buy_button
	var middle := button.get_global_transform() * (button.size * 0.5)
	assert_bool(rect.has_point(middle)).is_true()
	_player.position = Vector3(6.0, 0.0, 0.0)
	await InputSim.ticks(get_tree(), 2)
	assert_array(_widget.touch_zones()).is_empty()


func test_the_widgets_exports_and_manner_are_pinned() -> void:
	assert_object(_widget.name_label).is_same(_widget.get_node("Box/Head/Name"))
	assert_object(_widget.price_label).is_same(_widget.get_node("Box/Head/Price"))
	assert_object(_widget.buy_button).is_same(_widget.get_node("Box/BuyButton"))
	assert_str(_widget.buy_button.text).is_equal("Buy")
	assert_str(_widget.touch_region).is_equal("Stay")
	assert_bool(_widget.hide_without_data).is_true()
	assert_int(_widget.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	assert_bool(InputMap.has_action(&"buy")).is_true()
