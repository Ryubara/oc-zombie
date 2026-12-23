# The zombie faction in the shipped table: the horde is hostile to the player and the allies,
# unfriendly toward the civilians (watched, not eaten), allied among itself, and every other
# faction is hostile to it — a row without the zombie would be Neutral, and Neutral never
# fights. The profile carries the faction the table reads.
extends GdUnitTestSuite

const RELATIONS := "res://gameplay/ai/relations/ai_relations.tres"
const PROFILE := "res://gameplay/ai/profiles/zombie.tres"


func _table() -> AiRelations:
	return (load(RELATIONS) as AiRelations).copy()


func test_the_table_has_the_zombie_faction() -> void:
	var relations := _table()
	assert_int(relations.index_of(&"zombie")).is_greater_equal(0)
	assert_object(relations.faction(&"zombie")).is_not_null()


func test_the_zombies_are_hostile_to_the_living_and_allied_among_themselves() -> void:
	var relations := _table()
	assert_bool(relations.is_hostile(&"zombie", &"player")).is_true()
	assert_bool(relations.is_hostile(&"zombie", &"ally")).is_true()
	assert_float(relations.attitude(&"zombie", &"civilian")).is_equal(-50.0)
	assert_int(relations.band(&"zombie", &"civilian")).is_equal(AiRelations.Band.UNFRIENDLY)
	assert_int(relations.band(&"zombie", &"zombie")).is_equal(AiRelations.Band.ALLIED)


func test_every_other_faction_is_hostile_to_the_zombie() -> void:
	var relations := _table()
	for id: StringName in [&"player", &"enemy", &"ally", &"civilian"]:
		assert_bool(relations.is_hostile(id, &"zombie")).is_true()


func test_the_zombies_do_not_hurt_each_other() -> void:
	var relations := _table()
	assert_bool(relations.faction(&"zombie").hurts_friends).is_false()


func test_the_encoded_table_counts_five_factions() -> void:
	var relations := _table()
	assert_int(relations.encode_all().size()).is_equal(1 + 5 * 5)


func test_the_zombie_profile_carries_the_zombie_faction() -> void:
	var profile: AiProfile = load(PROFILE)
	assert_str(String(profile.faction)).is_equal("zombie")
	assert_float(profile.courage).is_equal(1.0)
	assert_float(profile.aggression).is_equal(1.0)
	assert_float(profile.flee_below_health).is_equal(0.0)
