class_name HudBuyPrompt
extends HudWidget
## The buy prompt: what the nearest wall-buy spot offers ("Buy Ridgeway Carbine — 500"), shown
## while the player stands close enough to one, and gone when they walk away. A spot is any node
## of the `buy_spot` group with a `prompt_text(player)` method (a wall-buy, a paid door): the
## widget asks each one per frame and shows the nearest answer that is not empty.
##
## A spend the run cannot pay flashes `reject_text` for `reject_linger` seconds: the manager (the
## `rounds` group) says `spend_rejected`, and the flash stands in for the prompt while it lasts.
## It reads the spots and the manager and never writes.

## The group every buy spot joins (the wall-buy and the paid door define it too).
const SPOT_GROUP := &"buy_spot"

@export_group("Look")
## The words the prompt shows.
@export var label: Label
## How long the refusal flashes after a spend the run cannot pay, in seconds.
@export_range(0.0, 5.0, 0.1, "suffix:s") var reject_linger := 1.0
## The words the refusal flash shows.
@export var reject_text := "Not enough points"

var _prompt := ""
var _reject_left := 0.0
var _spent_source: RoundManager


func _ready() -> void:
	super()
	set_process(true)


func _on_bound(_node: Node) -> void:
	_spent_source = get_tree().get_first_node_in_group(&"rounds") as RoundManager
	if _spent_source != null:
		_spent_source.spend_rejected.connect(_on_rejected)


func _let_go() -> void:
	if is_instance_valid(_spent_source) and _spent_source.spend_rejected.is_connected(_on_rejected):
		_spent_source.spend_rejected.disconnect(_on_rejected)
	_spent_source = null
	super()


func _process(delta: float) -> void:
	if _reject_left > 0.0:
		_reject_left = maxf(_reject_left - delta, 0.0)
	_prompt = _nearest_prompt()
	update()


## True while there is something to show: an offer near, or the refusal still flashing.
func _has_data() -> bool:
	return _bound != null and (_prompt != "" or _reject_left > 0.0)


func _refresh() -> void:
	if label != null:
		label.text = reject_text if _reject_left > 0.0 else _prompt


# The nearest spot's offer: the shortest flat distance wins; a spot without the method, or one
# whose answer is empty (the player stands too far from it), is passed over.
func _nearest_prompt() -> String:
	var body := _bound as Node3D
	if body == null or not is_instance_valid(body):
		return ""
	var best := ""
	var best_distance := INF
	for spot in get_tree().get_nodes_in_group(SPOT_GROUP):
		var node := spot as Node
		if node == null or not node.has_method(&"prompt_text"):
			continue
		var text := String(node.call(&"prompt_text", body))
		if text.is_empty():
			continue
		var away := INF
		var spot_node := spot as Node3D
		if spot_node != null:
			var here := body.global_position - spot_node.global_position
			here.y = 0.0
			away = here.length()
		if away < best_distance:
			best_distance = away
			best = text
	return best


# A spend the run could not pay: the flash stands in for the prompt while it lasts.
func _on_rejected(_cost: int) -> void:
	_reject_left = reject_linger
	update()
