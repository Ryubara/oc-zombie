class_name HudBuyPopup
extends HudWidget
## The wall-buy popup: the nearest wall-buy spot's offer as a pressable card — the gun's name,
## its price and a [Buy] button — shown while the player stands close to one and gone when they
## walk away. Pressing the button buys through the spot's own `purchase`, the one path the
## `Use` button's `interacted` signal runs too, so the points, the weapon or the rounds and the
## purchase's sound ride the spot alone; the popup reads the spot's new offer next frame (the
## ammunition's words once the weapon is bought).
##
## Two presses reach the button, one purchase each: a finger on a touch screen (the button is a
## place of the HUD — `touch_zones()` gives the `Hud` and through it the touch layer the
## button's box and the `buy` action, which this part reads while it shows, the way a weapon
## slot's tap reads its key) and a mouse click on a desktop (the button's own `pressed`). The
## text prompt (`HudBuyPrompt`) keeps its place beside this card: it answers every buy spot,
## including the paid door, this card answers the wall-buys.
##
## It reads the spots and the run, and writes nothing but the one purchase.

## The group every buy spot joins (the wall-buy and the paid door define it too).
const SPOT_GROUP := &"buy_spot"

## The action the touch layer presses where a finger lands on the button. The project declares
## it touch-only: no key, and the controls screen does not list it.
const BUY_ACTION := &"buy"

@export_group("Look")
## The gun's name (the ammunition's once the weapon is bought).
@export var name_label: Label
## The price the purchase costs now.
@export var price_label: Label
## The button that buys.
@export var buy_button: Button

var _spot: WallBuy
var _buy_was_down := false


func _ready() -> void:
	super()
	set_process(true)
	if buy_button != null:
		buy_button.pressed.connect(_on_buy_pressed)


func _process(_delta: float) -> void:
	_spot = _nearest_spot()
	_read_buy_press()
	update()


## True while there is something to show: a wall-buy spot near with an offer.
func _has_data() -> bool:
	return _bound != null and is_instance_valid(_spot)


func _refresh() -> void:
	if not is_instance_valid(_spot):
		return
	if name_label != null:
		name_label.text = _spot.offer_name()
	if price_label != null:
		price_label.text = str(_spot.offer_price())


## The button's box on the canvas and the `buy` action, for a finger: `{rect, action}` (empty
## while the part hides, so the box is a place only while the offer shows).
func touch_zones() -> Array[Dictionary]:
	var zones: Array[Dictionary] = []
	if not is_visible_in_tree() or buy_button == null or not InputMap.has_action(BUY_ACTION):
		return zones
	var transform := buy_button.get_global_transform()
	(
		zones
		. append(
			{
				"rect": Rect2(transform.origin, transform.basis_xform(buy_button.size)),
				"action": BUY_ACTION,
			}
		)
	)
	return zones


# The nearest wall-buy whose offer answers the player (its own `prompt_range`), or null: the
# paid door and the other spots are passed over (Noah scoped the popup to the wall-buys), and a
# spot too far from the player answers nothing.
func _nearest_spot() -> WallBuy:
	var body := _bound as Node3D
	if body == null or not is_instance_valid(body):
		return null
	var best: WallBuy = null
	var best_distance := INF
	for node in get_tree().get_nodes_in_group(SPOT_GROUP):
		var spot := node as WallBuy
		if spot == null or not is_instance_valid(spot):
			continue
		if spot.prompt_text(body).is_empty():
			continue
		var here := body.global_position - spot.global_position
		here.y = 0.0
		var away := here.length()
		if away < best_distance:
			best_distance = away
			best = spot
	return best


# One purchase per press of the `buy` action: the touch layer presses it where a finger lands on
# the button and holds it until the finger lifts, so the press is the action's first frame down.
func _read_buy_press() -> void:
	var down := InputMap.has_action(BUY_ACTION) and Input.is_action_pressed(BUY_ACTION)
	var pressed := down and not _buy_was_down
	_buy_was_down = down
	if pressed:
		_buy()


# The purchase the button asks for: the spot's own path — the points, the weapon or the rounds,
# the purchase's sound — or nothing when the player is no longer near an offer.
func _buy() -> void:
	if _spot != null and is_instance_valid(_spot) and is_instance_valid(_bound):
		_spot.purchase(_bound as Node3D)


# The desktop's press: a mouse click on the button asks for the same purchase the action
# carries from a finger (a touch screen's finger never clicks: the layer turns the mouse
# emulation off, so the two paths cannot fire for one tap).
func _on_buy_pressed() -> void:
	_buy()
