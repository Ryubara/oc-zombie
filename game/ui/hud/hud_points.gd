@tool
class_name HudPoints
extends HudWidget
## The points counter at the top left, under the item counter: the word "Points" over the run's
## points, read from the round manager (its `points`, refreshed on `points_changed`). It finds
## the manager the way the base finds the player — its `manager` export, else the first node of
## the `rounds` group — and shows nothing while there is no manager, so the manager can land in
## the scene later with no change here.
##
## While the touch controls show it moves to the top middle column (with the round banner): the
## top left column there already holds the parts the touch layout moves up (health, the hotbar),
## and the stack of four would reach the stick's resting ring on a phone.
##
## The look is the theme's alone: a `HudCard` with a `HudCaption` over a `HudNumber`.

## The group the round manager joins (the data contract pins the name; the manager joins it
## the same way the player joins `player`).
const GROUP := &"rounds"

@export_group("Data")
## The node that holds the points. Empty looks for the first node of the `rounds` group when
## the scene starts (`rebind()` looks again).
@export var manager: Node:
	set(value):
		manager = value
		if is_node_ready() and not Engine.is_editor_hint():
			rebind()

@export_group("Look")
## The word over the number.
@export var title := "Points":
	set(value):
		title = value
		_show_title()

@export_group("Parts")
## The word's label.
@export var title_label: Label
## The number's label.
@export var value_label: Label


func _ready() -> void:
	_show_title()
	super()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	for part_name: String in ["title_label", "value_label"]:
		if get(part_name) == null:
			warnings.append("Set `%s` in the Parts group." % part_name)
	return warnings


## Looks for the round manager again (the `manager` export, else the `rounds` group) and reads
## it afresh: the base's player lookup is not this part's data.
func rebind() -> void:
	_let_go()
	var found := manager
	if found == null and is_inside_tree():
		found = get_tree().get_first_node_in_group(GROUP)
	if found != null and found.is_inside_tree():
		_bound = found
		found.tree_exiting.connect(_on_bound_leaving, CONNECT_ONE_SHOT)
		_on_bound(found)
	update()


func _on_bound(node: Node) -> void:
	refresh_on(node, &"points_changed")


func _has_data() -> bool:
	return _bound != null


func _refresh() -> void:
	if value_label != null:
		value_label.text = str(_points())


## The points the manager holds: 0 while it has no number.
func _points() -> int:
	var value: Variant = _bound.get(&"points") if _bound != null else null
	return int(value) if typeof(value) in [TYPE_INT, TYPE_FLOAT] else 0


func _show_title() -> void:
	if title_label != null:
		title_label.text = title
