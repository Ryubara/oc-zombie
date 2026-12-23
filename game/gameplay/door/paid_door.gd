class_name PaidDoor
extends Node3D
## The economy gate on a locked door: a child node of a `door.tscn` instance in the level, set
## `locked` on the door. The first use charges `price` points to the run's manager (the `rounds`
## group); the door unlocks and opens, and from then on it is an ordinary door. A use the run
## cannot pay charges nothing: the manager says `spend_rejected` (the refusal's word) and the
## door's own `blocked` said the lock held.
##
## The door scene's own wiring (`interacted` to `Door.interact`) stays: it runs first and the
## locked door says `blocked`; this node listens second and pays, and the pay says the purchase's
## sound at the door (the run's audio listener). Like a wall-buy spot it joins the `buy_spot`
## group and answers `prompt_text(player)` ("Open — 750 points") while the player stands within
## `prompt_range` and the door is still unpaid.

## The group every buy spot joins, for the HUD's prompt to find.
const SPOT_GROUP := &"buy_spot"

@export_group("Price")
## What the first opening costs, in points.
@export_range(0, 99999, 25, "suffix:points") var price := 750

@export_group("Prompt")
## How close the player must be for the prompt to show (the interactor's reach is shorter).
@export_range(0.5, 10.0, 0.5, "suffix:m") var prompt_range := 3.0

var _paid := false
var _door: Door
var _usable: Interactable


func _ready() -> void:
	add_to_group(SPOT_GROUP)
	_door = get_parent() as Door
	if _door == null:
		return
	for child in _door.get_children():
		if child is Interactable:
			_usable = child
			break
	if _usable != null:
		_usable.interacted.connect(_on_interacted)
	_refresh_prompt()


## The offer's words at any distance: what the first opening costs while it is still unpaid.
func _offer_text() -> String:
	return "Open — %d points" % price


## What the prompt shows for `player`: the price while the door is unpaid and the player stands
## within `prompt_range`, and empty from anywhere else or once it is paid.
func prompt_text(player: Node) -> String:
	var body := player as Node3D
	if body == null or not is_instance_valid(body):
		return ""
	if _paid:
		return ""
	var here := body.global_position - global_position
	here.y = 0.0
	if here.length() > prompt_range:
		return ""
	return _offer_text()


# One use of the door's `Interactable` (after the door's own wiring said `blocked`): pay once,
# then unlock and open; a spend the run cannot pay leaves the door locked and says nothing here.
func _on_interacted(_by: Node3D) -> void:
	if _paid or _door == null:
		return
	var manager := _manager()
	if manager == null:
		return
	if not manager.spend_points(price):
		return
	_paid = true
	_door.unlock()
	_door.open()
	_refresh_prompt()
	_sound_the_purchase()


func _refresh_prompt() -> void:
	if _usable != null:
		_usable.prompt = "Open" if _paid else _offer_text()


# The run's economy, found by its group; null when no run owns points yet.
func _manager() -> RoundManager:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group(&"rounds") as RoundManager


# The purchase's sound at the door: the run's listener, found by its group the way the economy
# above is. Null in a test arena, and the listener stays silent outside the run scene, so the
# sound rides the run alone.
func _sound_the_purchase() -> void:
	if not is_inside_tree():
		return
	var audio := get_tree().get_first_node_in_group(RunAudio.LISTENER_GROUP) as RunAudio
	if audio != null:
		audio.play_purchase(global_position)
