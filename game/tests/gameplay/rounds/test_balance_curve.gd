# The balance sweep's curve contract (docs/design/rounds.md, docs/design/economy.md,
# docs/research/cod-zombies.md): the round-1 melee anchor — every melee path kills a round-1
# zombie in ONE blow, in its weakest zone, not just the torso; the curve's monotonicity (health,
# count and speed climb, the spawn gap shrinks, each to its documented end); the round-1 grace
# (the first round holds its spawns a beat — Cinderfield's markers sit close to the spawn); and
# the pistol's viability on the early rounds (a round-1 to round-3 zombie dies within one
# magazine). The points table itself is pinned by test_points_economy; the live blow through the
# real hit zones is test_melee's hits-to-kill table.
extends GdUnitTestSuite

const PISTOL := "res://gameplay/weapon/pistol.tres"
const STRONG_FISTS := "res://gameplay/weapon/strong_fists.tres"
const PISTOL_CATEGORY := "res://gameplay/weapon/categories/pistol.tres"
const RIFLE_CATEGORY := "res://gameplay/weapon/categories/rifle.tres"
## The weakest hit-zone multiplier on a character (the arms, character_dressed.tscn): a blow
## counts for this share of its damage there, so the anchor has to hold at this share.
const WEAKEST_ZONE := 0.6
## The head zone's multiplier (character_dressed.tscn): a head hit counts for this share.
const HEAD_ZONE := 3.0


## Every melee path the player fights with: the blow its weapon throws, in points of damage.
func _melee_blows() -> Array:
	return [
		["Strong fists", (load(STRONG_FISTS) as WeaponDef).blow_damage()],
		["Pistol whip", (load(PISTOL_CATEGORY) as WeaponCategory).melee_damage],
		["Rifle butt", (load(RIFLE_CATEGORY) as WeaponCategory).melee_damage],
	]


func test_the_round_one_anchor_every_melee_path_kills_in_one_blow() -> void:
	# The anchor (Noah, the balance sweep): a round-1 zombie dies to ONE melee hit — and in
	# every zone a blow can land in, not just the torso: the weakest share of the blow still
	# reaches the round-1 health.
	var health := RoundManager.zombie_health(1)
	assert_int(health).is_equal(150)  # The classic round-1 health the curve keeps.
	for blow: Array in _melee_blows():
		(
			assert_float(float(blow[1]) * WEAKEST_ZONE)
			. is_greater_equal(float(health))
			. override_failure_message(
				(
					"%s: one blow counts %d, a round-1 zombie holds %d"
					% [blow[0], int(float(blow[1]) * WEAKEST_ZONE), health]
				)
			)
		)


func test_the_curve_is_monotonic_to_its_documented_ends() -> void:
	# Health and count climb every round; speed climbs to its cap; the spawn gap shrinks to its
	# floor. Each to the round the docs name (the cap at round 20, the floor near round 64).
	var prev_health := -1
	var prev_count := -1
	var prev_speed := -1.0
	var prev_gap := INF
	for round_number in range(1, 65):
		var health := RoundManager.zombie_health(round_number)
		var count := RoundManager.zombie_count(round_number)
		var speed := RoundManager.zombie_speed(round_number)
		var gap := RoundManager.spawn_delay(round_number)
		assert_int(health).is_greater(prev_health).override_failure_message(
			"health round %d" % round_number
		)
		assert_int(count).is_greater_equal(prev_count).override_failure_message(
			"count round %d" % round_number
		)
		assert_float(speed).is_greater_equal(prev_speed).override_failure_message(
			"speed round %d" % round_number
		)
		assert_float(gap).is_less_equal(prev_gap).override_failure_message(
			"gap round %d" % round_number
		)
		prev_health = health
		prev_count = count
		prev_speed = speed
		prev_gap = gap
	# The ends: health compounds past round 9, the count follows its square, the speed sits at
	# its cap, the gap at its floor.
	assert_int(RoundManager.zombie_health(20)).is_greater(RoundManager.zombie_health(19))
	assert_int(RoundManager.zombie_count(30)).is_equal(105)
	assert_float(RoundManager.zombie_speed(20)).is_equal(RoundManager.SPEED_CAP)
	assert_float(RoundManager.spawn_delay(64)).is_equal(RoundManager.SPAWN_FLOOR)


func test_round_one_holds_its_first_spawns_for_a_grace() -> void:
	# The grace (the sweep's answer to Cinderfield's close markers — HANDOFF question 8): the
	# run's first round holds its spawns a beat after it starts, so the horde's walk-in and a
	# moment to orient come before the first zombie; the round's first is due the tick the grace
	# ends. Later rounds hold nothing: their first zombie is due at once, as always.
	var rounds: RoundManager = auto_free(RoundManager.new())
	rounds.start_round(1)
	assert_bool(rounds.advance(RoundManager.ROUND_ONE_GRACE * 0.5)).is_false()
	assert_float(rounds.next_spawn_delay()).is_greater(0.0)
	assert_bool(rounds.advance(RoundManager.ROUND_ONE_GRACE)).is_true()
	rounds.start_round(2)
	assert_bool(rounds.advance(0.5)).is_true()


func test_the_pistol_is_viable_on_the_early_rounds() -> void:
	# The starting pistol (the free P-1 Sidearm): a round-1 zombie dies to five body hits (two
	# head hits at the head zone's share) — within one magazine, as the classic M1911 managed
	# its round 1 with nearly a full magazine — and rounds 1 to 3 each die within one magazine
	# of body hits. The viability window is the early rounds; the wall guns carry the rest.
	var pistol := load(PISTOL) as WeaponDef
	var round_one := float(RoundManager.zombie_health(1))
	assert_int(int(ceili(round_one / pistol.damage))).is_equal(5)
	assert_int(int(ceili(round_one / (pistol.damage * HEAD_ZONE)))).is_equal(2)
	assert_bool(pistol.damage * pistol.magazine_size >= round_one).override_failure_message(
		"one magazine must kill a round-1 zombie"
	)
	for round_number in range(1, 4):
		var health := float(RoundManager.zombie_health(round_number))
		assert_bool(ceili(health / pistol.damage) <= pistol.magazine_size).override_failure_message(
			"round %d within one magazine" % round_number
		)
