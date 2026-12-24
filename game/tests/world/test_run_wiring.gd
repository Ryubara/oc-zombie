# The run's furniture (`world/run_wiring.gd`): in the run scene the wiring moves the player's
# spawns from the prototype to Cinderfield and retires the prototype's daylight, so the night the
# run plays under is Cinderfield's. A test's copy of the world stands beside the tree — the
# run-scene gate says no there — so the swap waits for the asking: a stood copy keeps the
# prototype's spawns and its sun until the wiring is asked, and the asking is idempotent.
extends GdUnitTestSuite

const MAIN := "res://main.tscn"

var _main: Node


func before() -> void:
	_main = load(MAIN).instantiate()
	(_main.get_node("PlayerRig/Player") as Player).start_at_spawn = false
	add_child(_main)


func after() -> void:
	_main.free()


func test_a_stood_copy_keeps_the_prototype_until_the_wiring_is_asked() -> void:
	assert_bool(_point("World/Level/Spawns/PlayerA").enabled).is_true()
	assert_bool(_point("World/Cinderfield/Spawns/PlayerStart").enabled).is_false()
	assert_object(_main.get_node("World").get_node_or_null("Level/Daylight")).is_not_null()


func test_the_wiring_moves_the_spawns_and_retires_the_daylight() -> void:
	var wiring := _main.get_node("World/RunWiring") as RunWiring
	wiring.apply_run_furniture()
	assert_bool(_point("World/Level/Spawns/PlayerA").enabled).is_false()
	assert_bool(_point("World/Cinderfield/Spawns/PlayerStart").enabled).is_true()
	assert_object(_main.get_node("World").get_node_or_null("Level/Daylight")).is_null()
	# Asked twice: the swap holds, nothing is applied a second time.
	wiring.apply_run_furniture()
	assert_bool(_point("World/Level/Spawns/PlayerA").enabled).is_false()
	assert_bool(_point("World/Cinderfield/Spawns/PlayerStart").enabled).is_true()


func _point(path: String) -> SpawnPoint:
	return _main.get_node(path) as SpawnPoint
