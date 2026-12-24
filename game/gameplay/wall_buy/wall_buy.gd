class_name WallBuy
extends Node3D
## A wall-buy spot: a board on a wall where the run's points buy a weapon, the way a horde
## shooter's wall buys work. The first use charges `price` and gives the weapon with full ammo
## (its full magazine and its full reserve, `max_reserve`); from then on the same spot sells
## ammunition for the weapon (`ammo_price`, half the gun's price) for as long as the run lasts.
## A use the run cannot pay does nothing here: the manager (the `rounds` group) says
## `spend_rejected`, and the board waits. A use the run pays says the purchase's sound at the
## spot (the run's audio listener).
##
## The spot is found the way a door is: an `Interactable` child on the Sensors layer, used by a
## character's interactor; it joins the `buy_spot` group and answers `prompt_text(player)` with
## the offer's words ("Buy Ridgeway Carbine — 500") while the player stands within `prompt_range`
## of it, so the HUD's buy prompt can show it. The root carries no collision: the board is a
## sign, never an obstacle.
##
## A purchase runs through `purchase(by)` whoever asks: the `Use` button's path reaches it as the
## `Interactable`'s `interacted` signal, and the HUD's buy popup (the pressable card near the
## board) presses it for a finger, the offer's words and price from `offer_name()` and
## `offer_price()`.

## The weapon (or its rounds) was given: the spot now sells ammunition.
signal purchased

## The group every buy spot joins, for the HUD's prompt to find.
const SPOT_GROUP := &"buy_spot"

@export_group("Offer")
## The weapon the spot gives.
@export var weapon: WeaponDef
## What the weapon costs, in points.
@export_range(0, 99999, 25, "suffix:points") var price := 500
## The rounds an ammunition sale gives. Zero gives the weapon's `start_reserve`.
@export_range(0, 999, 1, "or_greater") var ammo_rounds := 0

@export_group("Prompt")
## How close the player must be for the prompt to show (the interactor's reach is shorter).
@export_range(0.5, 10.0, 0.5, "suffix:m") var prompt_range := 3.0

var _bought := false

@onready var _sign: Label3D = %Sign
@onready var _usable: Interactable = %Interactable


func _ready() -> void:
	add_to_group(SPOT_GROUP)
	if _sign != null and weapon != null:
		_sign.text = weapon.display_name
	if _usable != null:
		_usable.prompt = _offer_text()
		_usable.interacted.connect(purchase)


## The offer's words at any distance: what the spot sells now and for what.
func _offer_text() -> String:
	if weapon == null:
		return ""
	if _bought:
		return "Buy %s ammo — %d" % [weapon.display_name, ammo_price()]
	return "Buy %s — %d" % [weapon.display_name, price]


## What the prompt shows for `player`: the offer's words while the player stands within
## `prompt_range`, and empty from anywhere else (the HUD's prompt reads it per frame).
func prompt_text(player: Node) -> String:
	var body := player as Node3D
	if body == null or not is_instance_valid(body):
		return ""
	var here := body.global_position - global_position
	here.y = 0.0
	if here.length() > prompt_range:
		return ""
	return _offer_text()


## What an ammunition sale costs: half the gun's price.
func ammo_price() -> int:
	return price / 2


## The rounds an ammunition sale gives: `ammo_rounds`, or the weapon's starting reserve.
func ammo_amount() -> int:
	return ammo_rounds if ammo_rounds > 0 and weapon != null else weapon.start_reserve


## The buy popup's name for the spot: the gun's name, or the ammunition's once the weapon is
## bought. Empty when the spot has no weapon.
func offer_name() -> String:
	if weapon == null:
		return ""
	return "%s ammo" % weapon.display_name if _bought else weapon.display_name


## What one purchase costs now: the gun's price, or the ammunition's once the weapon is bought.
func offer_price() -> int:
	return ammo_price() if _bought else price


## One purchase for `by`: the weapon the first time (the points gone, the weapon given), the
## rounds after. The `Interactable`'s use runs it (the `Use` button's path), and the HUD's buy
## popup presses it for a finger.
func purchase(by: Node3D) -> void:
	var loadout := _loadout_of(by)
	var manager := _manager()
	if loadout == null or weapon == null or manager == null:
		return
	if not _bought:
		if not manager.spend_points(price):
			return
		_bought = true
		# Full ammo, Noah's contract (~02:00 2026-12-24): the magazine comes full with the gun,
		# and the reserve fills to `max_reserve`, not to the `start_reserve`.
		loadout.give(weapon, weapon.max_reserve)
		purchased.emit()
		_sound_the_purchase()
	else:
		var cost := ammo_price()
		if not manager.spend_points(cost):
			return
		if not loadout.take_ammo(weapon.ammo_item, ammo_amount()):
			manager.add_points(cost)
		else:
			_sound_the_purchase()
	if _usable != null:
		_usable.prompt = _offer_text()


# The run's economy, found by its group; null when no run owns points yet.
func _manager() -> RoundManager:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group(&"rounds") as RoundManager


# The purchase's sound at the spot: the run's listener, found by its group the way the economy
# above is. Null in a test arena, and the listener stays silent outside the run scene, so the
# sound rides the run alone.
func _sound_the_purchase() -> void:
	if not is_inside_tree():
		return
	var audio := get_tree().get_first_node_in_group(RunAudio.LISTENER_GROUP) as RunAudio
	if audio != null:
		audio.play_purchase(global_position)


# The loadout of what used the spot: a character's own, or a `WeaponLoadout` under it.
static func _loadout_of(body: Node3D) -> WeaponLoadout:
	var character := body as Character
	if character != null:
		return character.loadout
	for child in body.get_children():
		if child is WeaponLoadout:
			return child
	return null
