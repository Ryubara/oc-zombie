# The HUD's buy prompt: the nearest buy spot's offer shows while the player stands close, the
# nearest wins, and it is gone when the player walks away. A spend the run cannot pay
# (`spend_rejected` from the manager, the `rounds` group) flashes the refusal for its linger.
extends GdUnitTestSuite

const SPOT := "res://gameplay/wall_buy/wall_buy.tscn"
const WIDGET := "res://ui/hud/hud_buy_prompt.tscn"
const CARBINE := "res://gameplay/weapon/ridgeway_carbine.tres"
const SMG := "res://gameplay/weapon/sweeper_smg.tres"

var _arena: PlayArena
var _player: Player
var _manager: RoundManager
var _widget: HudBuyPrompt


func before_test() -> void:
	InputSim.release_all()
	_arena = auto_free(PlayArena.new())
	add_child(_arena)
	_player = _arena.add_player(Vector3.ZERO)
	# The manager first: the widget connects `spend_rejected` when it binds to the player.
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
	var board := (load(SPOT) as PackedScene).instantiate() as WallBuy
	board.weapon = load(weapon_path) as WeaponDef
	board.price = price
	board.position = spot
	add_child(board)
	return board


func test_the_prompt_shows_the_offer_while_the_player_stands_close() -> void:
	_add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	_player.position = Vector3(0.0, 0.0, 1.3)
	await InputSim.ticks(get_tree(), 2)
	assert_bool(_widget.visible).is_true()
	assert_str(_widget.label.text).is_equal("Buy Ridgeway Carbine — 500")


func test_the_prompt_is_gone_when_the_player_walks_away() -> void:
	_add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	_player.position = Vector3(0.0, 0.0, 1.3)
	await InputSim.ticks(get_tree(), 2)
	assert_bool(_widget.visible).is_true()
	_player.position = Vector3(6.0, 0.0, 0.0)
	await InputSim.ticks(get_tree(), 2)
	assert_bool(_widget.visible).is_false()


func test_the_nearest_spot_wins() -> void:
	_add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	_add_spot(SMG, 1500, Vector3(0.0, 1.0, 2.4))
	_player.position = Vector3(0.0, 0.0, 1.0)
	await InputSim.ticks(get_tree(), 2)
	assert_str(_widget.label.text).is_equal("Buy Ridgeway Carbine — 500")


func test_a_refusal_flashes_and_then_gives_the_offer_back() -> void:
	_widget.reject_linger = 0.3
	_player.position = Vector3(0.0, 0.0, 1.3)
	# The run cannot pay: the board says nothing, the manager refuses, the flash stands in.
	var spot := _add_spot(CARBINE, 500, Vector3(0.0, 1.0, 0.0))
	await InputSim.ticks(get_tree(), 2)
	spot.get_node("Interactable").interact(_player)
	assert_int(_manager.points).is_equal(0)
	assert_bool(_widget.visible).is_true()
	assert_str(_widget.label.text).is_equal("Not enough points")
	# The flash ends; the player walks away: there is nothing left to show.
	_player.position = Vector3(6.0, 0.0, 0.0)
	await InputSim.ticks(get_tree(), 30)
	assert_bool(_widget.visible).is_false()


func test_the_widgets_exports_and_manner_are_pinned() -> void:
	assert_object(_widget.label).is_same(_widget.get_node("Label"))
	assert_float(_widget.reject_linger).is_equal(1.0)
	assert_str(_widget.reject_text).is_equal("Not enough points")
	assert_str(_widget.touch_region).is_equal("Stay")
	assert_bool(_widget.hide_without_data).is_true()
	assert_int(_widget.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
