class_name CharacterTriggers
extends RefCounted
## The triggers a `Character` holds: the fire button's and the aim's. A body's tick asks them the
## same way (the full one, `Character._use_weapon()`, and the lean one, `CharacterLean._trigger()`),
## and each one it holds pulls once more every tick (spaced by the weapon's fire rate), with no
## buffer, so letting go stops the shots at once. Its functions are static and keep nothing, like
## the body's other modules.


## True when `command` holds the trigger of an automatic weapon: each tick it is held pulls once
## more (spaced by the fire rate), with no buffer, so letting go stops the shots at once.
static func held_by_fire(body: Character, command: PlayerCommand) -> bool:
	var weapon := body.weapon
	return (
		weapon != null
		and weapon.definition != null
		and weapon.definition.fire_mode == WeaponDef.FireMode.AUTOMATIC
		and command.fire
	)


## True when the aim holds the trigger of an automatic weapon on a hostile (Noah's directive,
## 2026-12-23: aiming down sights on a zombie fires the weapon in the hands, with no press of the
## fire button): the aim button held with the arm up past the shot share, the body up and allowed
## to fire, and the aim ray meeting a body the level's factions say is Hostile to it
## (`meets_hostile()`). A single-shot weapon keeps its press — the Ridgeway Carbine's mode is
## Noah's question, not this change's — and a melee weapon throws no blow this way.
static func held_by_aim(body: Character) -> bool:
	var weapon := body.weapon
	var definition: WeaponDef = weapon.definition if weapon != null else null
	return (
		definition != null
		and definition.kind != WeaponDef.Kind.MELEE
		and definition.fire_mode == WeaponDef.FireMode.AUTOMATIC
		and body.aim_held
		and body._prone.lets_fire(body.prone_tuning)
		and body._weapon_lets_fire(body.aim_held)
		and body.aim_amount >= body.tuning.shot_aim_amount
		and meets_hostile(body)
	)


## True when `body`'s aim ray meets a body hostile to it: the ray the shot's own would take — the
## aim's start moved to the shooter's depth (never back), along the aim, as far as the definition's
## `aim_range`, leaving out the body and its shot hull — resolved to the body under it (the
## character of a part or a shot hull, `HitZones.body_met()`), and the level's factions say the
## two are Hostile (`AiFactions.is_hostile_between()`). No factions in the tree, nothing on the
## ray, a wall, a corpse (a bone of a lying body is in no faction) or a friendly: no trigger. The
## cost is the crosshair's own: one shape query to arm the hulls on the line and one ray, and only
## on the ticks an automatic weapon's aim is held up.
static func meets_hostile(body: Character) -> bool:
	var weapon := body.weapon
	var factions := AiFactions.find(body)
	var along := body._aim_direction()
	var origin := body._aim_origin()
	if (
		weapon == null
		or factions == null
		or not along.is_finite()
		or along.length_squared() < 0.000001
		or not origin.is_finite()
	):
		return false
	origin += along * maxf((body.global_position - origin).dot(along), 0.0)
	var space := body.get_world_3d().direct_space_state
	if space == null:
		return false
	var reach := weapon.definition.aim_range if weapon.definition != null else 100.0
	var query := PhysicsRayQueryParameters3D.create(origin, origin + along * reach, weapon.aim_mask)
	query.exclude = ShotHull.rids_of(body)
	var hit := ShotHull.ray_as_shot(space, query, along)
	if hit.is_empty():
		return false
	var met: Object = hit["collider"]
	var zones := HitZones.of(met)
	if zones != null:
		met = zones.body_met(met)
	if met == null or not is_instance_valid(met) or met == body:
		return false
	return factions.is_hostile_between(body, met)
