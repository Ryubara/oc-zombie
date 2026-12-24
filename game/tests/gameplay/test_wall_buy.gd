# The wall-buy spot's economy through its `Interactable`: the first use costs the price and
# gives the weapon with full ammo (its full magazine and its full reserve), the spot then sells
# ammunition for half the gun's price — a sale the reserve cannot take says no and moves no
# points (the buyer's refund path), a spend the run cannot pay does nothing (the manager says
# `spend_rejected`), and the prompt shows the offer's words only while the player stands close.
# One case walks the whole buy through the player's own interactor.
extends GdUnitTestSuite

const SPOT := "res://gameplay/wall_buy/wall_buy.tscn"
const CARBINE := "res://gameplay/weapon/ridgeway_carbine.tres"

var _arena: PlayArena
var _player: Player
var _spot: WallBuy
var _manager: RoundManager


func before_test() -> void:
	InputSim.release_all()
	_arena = auto_free(PlayArena.new())
	add_child(_arena)
	_player = _arena.add_player(Vector3.ZERO)
	_manager = auto_free(RoundManager.new())
	add_child(_manager)
	_manager.start_round(1)
	_spot = auto_free((load(SPOT) as PackedScene).instantiate())
	_spot.weapon = load(CARBINE) as WeaponDef
	_spot.price = 500
	_spot.position = Vector3(0.0, 1.0, 0.0)
	add_child(_spot)
	await InputSim.ticks(get_tree(), 2)


func after_test() -> void:
	InputSim.release_all()
	AudioDrain.stop_all(_arena)
	_spot = null
	_manager = null
	_player = null
	_arena = null


# Puts the player within the interactor's reach of the spot, facing it.
func _at_the_spot() -> void:
	_player.position = Vector3(0.0, 0.0, 1.3)
	_player.facing = PI
	await InputSim.ticks(get_tree(), 2)


# Waits `seconds` of physics ticks; the switch times below count in them (the suite runs at the
# fixed 60 fps of the test command).
func _seconds(seconds: float) -> void:
	await InputSim.ticks(get_tree(), ceili(seconds * Engine.physics_ticks_per_second) + 1)


func test_the_spot_offers_its_weapon_for_its_price() -> void:
	_player.position = Vector3(0.5, 0.0, 0.5)
	assert_str(_spot.prompt_text(_player)).is_equal("Buy Ridgeway Carbine — 500")
	assert_int(_spot.ammo_price()).is_equal(250)


func test_the_prompt_is_empty_from_a_distance() -> void:
	_player.position = Vector3(6.0, 0.0, 0.0)
	assert_str(_spot.prompt_text(_player)).is_equal("")


func test_the_first_use_costs_the_price_and_gives_the_weapon() -> void:
	_manager.add_points(1000)
	_spot.get_node("Interactable").interact(_player)
	assert_int(_manager.points).is_equal(500)
	var slot := _player.loadout.slot_of(load(CARBINE) as WeaponDef)
	assert_int(slot).is_greater_equal(0)
	var ammo: Array = _player.loadout.ammo_of(slot)
	assert_int(ammo[0]).is_equal(20)
	# The full reserve, not the `start_reserve` (the contract the full-ammo case below pins).
	assert_int(ammo[1]).is_equal(180)


func test_a_wall_bought_weapon_arrives_with_full_ammo() -> void:
	# Noah's contract (~02:00 2026-12-24 playtest): a wall-bought gun comes with FULL ammo — the
	# full magazine and the full reserve (`max_reserve`), not its `start_reserve`. The price is
	# untouched; only what the gun carries with it changes.
	_manager.add_points(1000)
	_spot.get_node("Interactable").interact(_player)
	var definition := load(CARBINE) as WeaponDef
	var slot := _player.loadout.slot_of(definition)
	assert_int(slot).is_greater_equal(0)
	var ammo: Array = _player.loadout.ammo_of(slot)
	assert_int(ammo[0]).override_failure_message("magazine").is_equal(definition.magazine_size)
	assert_int(ammo[1]).override_failure_message("reserve").is_equal(definition.max_reserve)
	# The gun once the switch brings it out carries the same full numbers.
	await _seconds(0.7)
	ammo = _player.loadout.ammo_of(slot)
	assert_int(ammo[0]).override_failure_message("held magazine").is_equal(definition.magazine_size)
	assert_int(ammo[1]).override_failure_message("held reserve").is_equal(definition.max_reserve)


func test_a_use_the_run_cannot_pay_does_nothing() -> void:
	var refused: Array[int] = []
	_manager.spend_rejected.connect(func(cost: int) -> void: refused.append(cost))
	_spot.get_node("Interactable").interact(_player)
	assert_array(refused).is_equal([500])
	assert_int(_manager.points).is_equal(0)
	assert_int(_player.loadout.slot_of(load(CARBINE) as WeaponDef)).is_equal(-1)


func test_the_spot_then_sells_ammo_for_half() -> void:
	_manager.add_points(1000)
	_spot.get_node("Interactable").interact(_player)
	var slot := _player.loadout.slot_of(load(CARBINE) as WeaponDef)
	# The switch brings the gun out (holster + draw), and the fighting spends its reserve down:
	# the gun arrives full (the full-ammo contract), and a sale at a full reserve is refused (the
	# case below pins it) — the sale tops a spent reserve.
	await _seconds(0.9)
	_player.weapon.set_ammo(_player.weapon.ammo, 60)
	_spot.get_node("Interactable").interact(_player)
	assert_int(_manager.points).is_equal(250)
	var ammo: Array = _player.loadout.ammo_of(slot)
	# The sale gives the weapon's `start_reserve` rounds (the spot's `ammo_rounds` is 0): 60 of
	# the 120 the spent reserve had room for.
	assert_int(ammo[1]).is_equal(120)


func test_an_ammo_sale_at_a_full_reserve_says_no_and_moves_no_points() -> void:
	# #21's full-reserve grant made this reachable in normal play: the gun arrives with its
	# reserve full, and the spot keeps selling ammunition. A sale with zero rounds fitting says
	# no — `WeaponLoadout.take_ammo` returns false — and the buyer's refund path (the spot's own
	# `purchase`) says it: the run's points do not move, and no round is spent for nothing.
	_manager.add_points(1000)
	_spot.get_node("Interactable").interact(_player)
	var slot := _player.loadout.slot_of(load(CARBINE) as WeaponDef)
	await _seconds(0.9)  # The gun is in the hands; its reserve is still full.
	var ammo: Array = _player.loadout.ammo_of(slot)
	assert_int(ammo[1]).is_equal(180)
	var was_points := _manager.points  # The gun's price is spent; the sale comes next.
	_spot.get_node("Interactable").interact(_player)
	assert_int(_manager.points).is_equal(was_points)  # The sale said no: no points moved.
	ammo = _player.loadout.ammo_of(slot)
	assert_int(ammo[1]).is_equal(180)  # And the reserve is untouched.


func test_an_ammo_sale_the_run_cannot_pay_leaves_the_stock_alone() -> void:
	_manager.add_points(600)
	_spot.get_node("Interactable").interact(_player)
	var slot := _player.loadout.slot_of(load(CARBINE) as WeaponDef)
	_spot.get_node("Interactable").interact(_player)
	assert_int(_manager.points).is_equal(100)
	var ammo: Array = _player.loadout.ammo_of(slot)
	assert_int(ammo[1]).is_equal(180)


func test_the_interactable_prompt_shows_the_offer_then_the_ammo() -> void:
	var usable := _spot.get_node("Interactable") as Interactable
	assert_str(usable.prompt).is_equal("Buy Ridgeway Carbine — 500")
	_manager.add_points(1000)
	usable.interact(_player)
	assert_str(usable.prompt).is_equal("Buy Ridgeway Carbine ammo — 250")


func test_the_sign_shows_the_weapon_name() -> void:
	assert_str((_spot.get_node("Sign") as Label3D).text).is_equal("Ridgeway Carbine")


func test_the_buy_walks_through_the_players_own_interactor() -> void:
	_manager.add_points(1000)
	await _at_the_spot()
	var used := _player.interact()
	assert_object(used).is_same(_spot)
	assert_int(_manager.points).is_equal(500)
	assert_int(_player.loadout.slot_of(load(CARBINE) as WeaponDef)).is_greater_equal(0)
