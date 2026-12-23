# The round and points HUD parts (`hud_round.tscn`, `hud_points.tscn`) against a stand-in rounds
# subject: the banner and the counter follow the manager's signals and hide when their data says
# so, both find the manager by the `rounds` group, both let go when it leaves, and their export
# defaults are pinned. Split from test_hud.gd for gdlint's 20-public-methods limit (the kit's
# pattern, #969). Where the parts sit on a phone with the touch controls is test_hud_layout.gd.
extends GdUnitTestSuite

const ROUNDS := "res://ui/hud/hud_round.tscn"
const POINTS := "res://ui/hud/hud_points.tscn"

var _scene: Node
var _hud: Hud
var _window_size: Vector2i


func before_test() -> void:
	InputSim.release_all()
	# A headless window is 64 pixels square: give it a desktop's size, so the stretch is 2/3.
	_window_size = get_tree().root.size
	get_tree().root.size = Vector2i(1280, 720)
	_scene = scene_runner("res://main.tscn").scene()
	_hud = _scene.get_node("Hud")
	await InputSim.ticks(get_tree(), 8)


func after_test() -> void:
	InputSim.release_all()
	get_tree().root.size = _window_size
	AudioDrain.stop_all(_scene)


# A round or points part in the tree, bound to `subject` through its `manager` export.
func _fed_round_part(path: String, region_name: StringName, subject: RoundsSubject) -> HudWidget:
	add_child(auto_free(subject))
	var part := (load(path) as PackedScene).instantiate() as HudWidget
	part.set(&"manager", subject)
	_hud.add_widget(part, region_name)
	return part


func test_the_round_banner_shows_the_round_and_follows_the_signal() -> void:
	var subject := RoundsSubject.new()
	var part := _fed_round_part(ROUNDS, &"TopCenter", subject) as HudRound
	# No round yet: the banner is hidden, and the first round's number shows it.
	assert_bool(part.visible).is_false()
	subject.set_round(1)
	assert_bool(part.visible).is_true()
	assert_str(part.value_label.text).is_equal("1")
	subject.set_round(9)
	assert_str(part.value_label.text).is_equal("9")


func test_the_round_banner_hides_again_when_the_round_goes_back_to_none() -> void:
	var subject := RoundsSubject.new()
	var part := _fed_round_part(ROUNDS, &"TopCenter", subject) as HudRound
	subject.set_round(3)
	assert_bool(part.visible).is_true()
	subject.set_round(0)
	assert_bool(part.visible).is_false()


func test_the_points_counter_shows_the_points_and_follows_the_signal() -> void:
	var subject := RoundsSubject.new()
	var part := _fed_round_part(POINTS, &"TopLeft", subject) as HudPoints
	# The points show from the first bind, at 0, and follow every change.
	assert_bool(part.visible).is_true()
	assert_str(part.value_label.text).is_equal("0")
	subject.set_points(500)
	assert_str(part.value_label.text).is_equal("500")
	subject.set_points(450)
	assert_str(part.value_label.text).is_equal("450")


func test_the_round_and_points_parts_find_the_manager_by_group() -> void:
	var subject := RoundsSubject.new()
	add_child(auto_free(subject))
	subject.set_round(4)
	subject.set_points(150)
	var round_part := (load(ROUNDS) as PackedScene).instantiate() as HudRound
	_hud.add_widget(round_part, &"TopCenter")
	var points_part := (load(POINTS) as PackedScene).instantiate() as HudPoints
	_hud.add_widget(points_part, &"TopLeft")
	assert_object(round_part.bound_to()).is_same(subject)
	assert_object(points_part.bound_to()).is_same(subject)
	assert_bool(round_part.visible).is_true()
	assert_str(round_part.value_label.text).is_equal("4")
	assert_bool(points_part.visible).is_true()
	assert_str(points_part.value_label.text).is_equal("150")


func test_the_round_and_points_parts_let_go_of_a_subject_that_leaves() -> void:
	var subject := RoundsSubject.new()
	add_child(auto_free(subject))
	var round_part := (load(ROUNDS) as PackedScene).instantiate() as HudRound
	round_part.manager = subject
	_hud.add_widget(round_part, &"TopCenter")
	var points_part := (load(POINTS) as PackedScene).instantiate() as HudPoints
	points_part.manager = subject
	_hud.add_widget(points_part, &"TopLeft")
	subject.set_round(2)
	subject.set_points(300)
	assert_bool(round_part.visible).is_true()
	assert_bool(points_part.visible).is_true()
	subject.get_parent().remove_child(subject)
	assert_object(round_part.bound_to()).is_null()
	assert_object(points_part.bound_to()).is_null()
	assert_bool(round_part.visible).is_false()
	assert_bool(points_part.visible).is_false()
	assert_int(subject.round_changed.get_connections().size()).is_equal(0)
	assert_int(subject.points_changed.get_connections().size()).is_equal(0)


func test_every_export_of_the_round_and_points_parts_has_its_default_pinned() -> void:
	var round_part := auto_free((load(ROUNDS) as PackedScene).instantiate()) as HudRound
	var points_part := auto_free((load(POINTS) as PackedScene).instantiate()) as HudPoints
	var pins := {
		&"player": null,
		&"hide_without_data": true,
		&"touch_region": "Stay",
		&"manager": null,
		&"title": "Round",
		&"title_label": null,
		&"value_label": null,
	}
	assert_array(ExportPins.differences(round_part, pins)).is_empty()
	var values := pins.duplicate()
	for node_key in [&"player", &"manager", &"title_label", &"value_label"]:
		values.erase(node_key)
	assert_array(ExportPins.wrong_values(round_part, values)).is_empty()
	# The points part leaves the crowded top left column while the touch controls show.
	pins[&"title"] = "Points"
	pins[&"touch_region"] = "TopCenter"
	assert_array(ExportPins.differences(points_part, pins)).is_empty()
	values = pins.duplicate()
	for node_key in [&"player", &"manager", &"title_label", &"value_label"]:
		values.erase(node_key)
	assert_array(ExportPins.wrong_values(points_part, values)).is_empty()
