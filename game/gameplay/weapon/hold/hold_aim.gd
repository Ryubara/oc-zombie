class_name HoldAim
extends RefCounted
## Off-forward aim angles for a `TwoHandHold` (gdstudio #1610): one-handed weapons ride a
## `BoneAttachment3D` and are turned by `AimLayer` (`AimOffsetModifier`), which skips a two-hand
## hold because it sits beside the rig under `CharacterModel`. This reads the character's aim
## heading off the body's drawn facing (`Character.aim_yaw` less `CharacterModel.drawn_turn`) and
## elevation (`Character.view_pitch`), held within the current move's `AimLimits`, so any weapon
## using `TwoHandHold` turns its chest, weapon pivot, shoulder pocket and elbow poles onto the aim
## while sliding or turning, and leaves low-ready and straight-ahead poses untouched.

var _body: Character
var _layer: AimLayer


## The horizontal aim offset in `hold`'s space, radians (positive to the character's left),
## weighted by the raised aim share (zero at low ready or while stowed, freed or meleeing).
## Returns 0 when `character` is null, the share is 0, `AimLayer` is disabled, or the move's
## `AimLimits` are off.
func yaw(hold: TwoHandHold, raised: float, down: float, freed: float, blow: float) -> float:
	var character := hold.character
	var share := (
		raised
		* (1.0 - smoothstep(0.0, 1.0, down))
		* (1.0 - smoothstep(0.0, 1.0, freed))
		* (1.0 - blow)
	)
	if character == null or share <= 0.0:
		return 0.0
	var layer := _aim_layer(character)
	if layer != null and layer.disabled:
		return 0.0
	var limits := character.aim_limits
	if limits != null and not limits.enabled:
		return 0.0
	var slot := hold.get_parent() as CharacterModel
	var drawn := slot.drawn_turn if slot != null else 0.0
	var off := wrapf(character.aim_yaw - drawn, -PI, PI)
	if limits != null:
		off = limits.clamp_yaw(off)
	return off * share


## The vertical aim angle in degrees (positive up), held within both `hold.pitch_limit` and the
## move's `AimLimits` when enabled. With no character (a posed stage), returns `hold.posed_pitch`.
static func pitch_degrees(hold: TwoHandHold) -> float:
	var character := hold.character
	if character == null:
		return clampf(hold.posed_pitch, -hold.pitch_limit, hold.pitch_limit)
	var angle := character.view_pitch
	var limits := character.aim_limits
	if limits != null and limits.enabled:
		angle = limits.clamp_pitch(angle)
	return clampf(rad_to_deg(angle), -hold.pitch_limit, hold.pitch_limit)


## Rotates an elbow pole position `at` (in `hold`'s space) about `chest` by `aim_yaw` radians so
## the elbows follow the chest and weapon when aiming off-forward.
static func turn_pole(at: Vector3, chest: Vector3, aim_yaw: float) -> Vector3:
	if aim_yaw == 0.0:
		return at
	return chest + Basis(Vector3.UP, aim_yaw) * (at - chest)


func _aim_layer(character: Character) -> AimLayer:
	if character != _body or (_layer != null and not is_instance_valid(_layer)):
		_body = character
		_layer = character.get_node_or_null(^"AimLayer") as AimLayer
	return _layer
