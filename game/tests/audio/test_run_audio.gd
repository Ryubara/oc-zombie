# The v1 SFX set (assets/audio/zombie, player, rounds, economy, barrier) and its listener,
# `RunAudio`: every clip is in the game one-shot (a `.import` beside it, `loop` off) with its
# folder's `LICENSE.md` entry and no raw mp3 anywhere, every player sits on the SFX bus at its
# shipped volume, and the run's events play them — the round-start sting on `round_started`, the
# spawn's groan and the groan and the rattle on a zombie's rise, hit and death, the grunt and the
# cry on the player's damage and death — and only in the run scene (a test copy of the world stays
# silent, the `ZombieDriver.is_run_scene` gate).
# The three later-event sounds (a purchase, a repair, a chew) have their players and methods
# here, and the economy features fire them: the wall-buy and the paid door, the barrier's
# board-up and its gnaw for a chew — each case fires one at the run's own spot and pins the
# sound's place, and a world that is not the run stays silent however it is fired.
# The points tick rides the manager's `points_changed`: an earn (the delta up) says the tick at
# the listener's own pace — the direction gate keeps a spend silent, and the burst cap
# (`RunAudio.TICK_MIN_INTERVAL`) holds a flush's many earns to one tick, the cases pinned below.
extends GdUnitTestSuite

## The set's folders and the clips each holds (the staging manifest's inventory).
const FOLDERS := {
	"zombie": 8,
	"player": 4,
	"rounds": 1,
	"economy": 4,
	"barrier": 2,
}
## Every player's shipped level (dB) — the mix the listening clip was recorded at.
const LEVELS := {
	"Sting": -18.0,
	"PointsTick": -20.0,
	"ZombieSpawn": -16.0,
	"ZombieHurt": -16.0,
	"ZombieDeath": -16.0,
	"PlayerHurt": -14.0,
	"PlayerDeath": -14.0,
	"WallbuyPurchase": -14.0,
	"BarrierRepair": -14.0,
	"ZombieChew": -14.0,
}

var _scene: Node
var _run_audio: RunAudio
var _previous_scene: Node
var _made_run := false


func before_test() -> void:
	InputSim.release_all()
	_scene = scene_runner("res://main.tscn").scene()
	await InputSim.ticks(get_tree(), 8)
	_run_audio = _scene.get_node("World/RunAudio")


func after_test() -> void:
	if _made_run:
		get_tree().current_scene = _previous_scene
		_made_run = false
	InputSim.release_all()
	AudioDrain.stop_all(_scene)
	# A zombie the run spawned leaves its pool's parked bodies as orphans to the watcher
	# (the driver suite's pattern): the world's teardown frees them, the test does not wait.
	for spawner: AiSpawner in _scene.find_children("*", "AiSpawner", true, false):
		spawner.pool().clear()


## Stands the run up as the run (the gate's current scene) and lets the driver adopt: round 1
## runs and its sting has played. The first round holds its spawns a grace (the balance
## sweep's `ROUND_ONE_GRACE`), so no zombie is out yet — a test that needs a body calls
## `_await_a_zombie`.
func _stand_up_the_run() -> void:
	_previous_scene = get_tree().current_scene
	get_tree().current_scene = _scene
	_made_run = true
	await InputSim.ticks(get_tree(), 16)


## A zombie out: the run's first round holds its spawns a grace, so the tests that need a body
## start the next round — its first zombie is due at once.
func _await_a_zombie() -> AiCharacter:
	_manager().start_round(2)
	await InputSim.ticks(get_tree(), 3)
	assert_int(_spawner().alive.size()).is_greater(0)
	return _spawner().alive[0]


func _manager() -> RoundManager:
	return _scene.get_node("World/RoundManager") as RoundManager


func _spawner() -> AiSpawner:
	return _scene.get_node("World/ZombieSpawner") as AiSpawner


func _player() -> Player:
	return _scene.get_node("PlayerRig/Player") as Player


func test_the_v1_set_is_in_the_game_one_shot_with_a_licence_entry_and_no_raw_cache() -> void:
	for folder: String in FOLDERS:
		var dir := DirAccess.open("res://assets/audio/%s" % folder)
		assert_object(dir).is_not_null()
		var files := dir.get_files()
		var oggs: Array[String] = []
		for file in files:
			if file.ends_with(".ogg"):
				oggs.append(file)
		assert_int(oggs.size()).is_equal(FOLDERS[folder] as int)
		(
			assert_bool(files.has("LICENSE.md"))
			. override_failure_message("%s has no licence entry" % folder)
			. is_true()
		)
		for file in oggs:
			assert_bool(files.has("%s.import" % file)).is_true()
			var import_text := FileAccess.get_file_as_string(
				"res://assets/audio/%s/%s.import" % [folder, file]
			)
			assert_bool(import_text.contains("loop=false")).is_true()
	# The staging cache's raw takes never ride along: no mp3 anywhere under assets/audio.
	var assets := DirAccess.open("res://assets")
	var mp3s: Array[String] = []
	_scan_for(assets, "res://assets", ".mp3", mp3s)
	assert_array(mp3s).is_empty()


func _scan_for(dir: DirAccess, path: String, suffix: String, found: Array[String]) -> void:
	for file in dir.get_files():
		var full := "%s/%s" % [path, file]
		if dir.dir_exists(file):
			var sub := DirAccess.open(full)
			if sub != null:
				_scan_for(sub, full, suffix, found)
		elif file.ends_with(suffix):
			found.append(full)


func test_every_v1_player_is_on_the_sfx_bus_at_its_shipped_volume() -> void:
	for player_name: String in LEVELS:
		var player: Node = _run_audio.get_node(player_name)
		assert_object(player).is_not_null()
		assert_str(String(player.get("bus"))).is_equal("SFX")
		assert_float(player.get("volume_db")).is_equal(LEVELS[player_name])
	# The sting is the one signature file; every variant sound is a randomizer of its two takes.
	var sting: AudioStreamPlayer = _run_audio.get_node("Sting")
	assert_str(sting.stream.resource_path).is_equal("res://assets/audio/rounds/round_sting_1.ogg")
	for player_name: String in [
		"PointsTick",
		"ZombieSpawn",
		"ZombieHurt",
		"ZombieDeath",
		"PlayerHurt",
		"PlayerDeath",
		"WallbuyPurchase",
		"BarrierRepair",
		"ZombieChew"
	]:
		# The tick is a 2D player like the sting (the payment window has no place), the rest
		# are 3D — the two player classes are siblings in Godot 4, so each is read as its own.
		var node: Node = _run_audio.get_node(player_name)
		var stream: AudioStream
		if node is AudioStreamPlayer:
			stream = (node as AudioStreamPlayer).stream
		elif node is AudioStreamPlayer3D:
			stream = (node as AudioStreamPlayer3D).stream
		else:
			stream = null
		var randomizer := stream as AudioStreamRandomizer
		assert_object(randomizer).is_not_null()
		assert_int(randomizer.streams_count).is_equal(2)


func test_the_round_started_signal_plays_the_sting() -> void:
	await _stand_up_the_run()
	# The driver kicked off round 1 when it adopted, and the sting (2.37 s) is still playing.
	assert_int(_manager().round).is_equal(1)
	assert_bool((_run_audio.get_node("Sting") as AudioStreamPlayer).playing).is_true()
	# The next round's start plays it again: the cue is one signature sound per round.
	_manager().start_round(2)
	assert_bool((_run_audio.get_node("Sting") as AudioStreamPlayer).playing).is_true()


func test_an_earn_says_the_tick_and_a_spend_is_silent() -> void:
	await _stand_up_the_run()
	var said: Array[int] = []
	_run_audio.tick_played.connect(func(gain: int) -> void: said.append(gain))
	# The payment window's earn says the tick, with the points it paid: the round's first kill
	# pays its torso reward ...
	_manager().report_zombie_killed()
	assert_array(said).is_equal([RoundManager.TORSO_REWARD])
	assert_bool((_run_audio.get_node("PointsTick") as AudioStreamPlayer).playing).is_true()
	# ... a hit's report pays the hit reward too, once the interval has passed (ten frames at
	# the pinned 60 physics ticks a second clear `TICK_MIN_INTERVAL`) ...
	await InputSim.ticks(get_tree(), 10)
	_manager().report_zombie_hit()
	assert_array(said).is_equal([RoundManager.TORSO_REWARD, RoundManager.HIT_REWARD])
	# ... and a spend is silent: the direction gate reads the delta down and says nothing.
	_manager().spend_points(RoundManager.TORSO_REWARD + RoundManager.HIT_REWARD)
	assert_array(said).is_equal([RoundManager.TORSO_REWARD, RoundManager.HIT_REWARD])


func test_the_tick_holds_its_minimum_interval_under_a_burst() -> void:
	await _stand_up_the_run()
	# The decision pinned: one tick per 0.15 s at most, whatever the burst (the constant's
	# comment carries the reasoning).
	assert_float(RunAudio.TICK_MIN_INTERVAL).is_equal(0.15)
	var said: Array[int] = []
	_run_audio.tick_played.connect(func(gain: int) -> void: said.append(gain))
	# The burst's shape — the driver's deferred flush pays a frame's hits at once: ten earns in
	# the same frame say one tick, the first; the rest pay silently under the interval.
	for _i in 10:
		_manager().report_zombie_hit()
	assert_array(said).is_equal([RoundManager.HIT_REWARD])
	assert_bool((_run_audio.get_node("PointsTick") as AudioStreamPlayer).playing).is_true()
	# The interval's passes: the next earn says the tick again.
	await InputSim.ticks(get_tree(), 10)
	_manager().report_zombie_hit()
	assert_array(said).is_equal([RoundManager.HIT_REWARD, RoundManager.HIT_REWARD])


func test_a_zombie_spawn_says_its_groan_at_the_zombie() -> void:
	await _stand_up_the_run()
	var zombie := await _await_a_zombie()
	# The spawner says `spawned` each time a body is out (the pool reuses them): fired again, the
	# listener says the groan at the zombie's place — the two ticks of walking are far under the
	# tolerance.
	_spawner().spawned.emit(zombie)
	await InputSim.ticks(get_tree(), 2)
	var groan := _run_audio.get_node("ZombieSpawn") as AudioStreamPlayer3D
	assert_bool(groan.playing).is_true()
	assert_vector(groan.global_position).is_equal_approx(zombie.global_position, Vector3.ONE * 0.5)


func test_a_zombie_hit_plays_its_groan_and_its_death_its_rattle_at_the_zombie() -> void:
	await _stand_up_the_run()
	var zombie := await _await_a_zombie()
	var hurt := _run_audio.get_node("ZombieHurt") as AudioStreamPlayer3D
	zombie.hit(10.0)
	await InputSim.ticks(get_tree(), 2)
	assert_bool(hurt.playing).is_true()
	assert_vector(hurt.global_position).is_equal_approx(zombie.global_position, Vector3.ONE * 0.5)
	var death := _run_audio.get_node("ZombieDeath") as AudioStreamPlayer3D
	zombie.die()
	await InputSim.ticks(get_tree(), 2)
	assert_bool(death.playing).is_true()
	assert_vector(death.global_position).is_equal_approx(zombie.global_position, Vector3.ONE * 0.5)


func test_the_players_damage_plays_its_grunt_at_the_player() -> void:
	await _stand_up_the_run()
	var player := _scene.get_node("PlayerRig/Player") as Player
	var grunt := _run_audio.get_node("PlayerHurt") as AudioStreamPlayer3D
	player.hit(5.0)
	await InputSim.ticks(get_tree(), 2)
	assert_bool(grunt.playing).is_true()
	assert_vector(grunt.global_position).is_equal_approx(player.global_position, Vector3.ONE * 0.5)


func test_the_players_death_plays_its_cry_under_the_games_over_pause() -> void:
	await _stand_up_the_run()
	var player := _player()
	# The death itself is the watch's and the horde's; the listener only hears `died` (the watch
	# suite's pattern for a death that has already happened).
	player.emit_signal(&"died")
	# The watch opens the game-over screen over the paused game: settle it, then the cry —
	# PROCESS_MODE_ALWAYS, the menu service's pattern — has run to its end under the pause.
	assert_bool(await MenuFixture.settle(get_tree())).is_true()
	var cry := _run_audio.get_node("PlayerDeath") as AudioStreamPlayer3D
	assert_bool(cry.playing).is_true()
	assert_vector(cry.global_position).is_equal_approx(player.global_position, Vector3.ONE * 0.5)
	assert_int(cry.process_mode).is_equal(Node.PROCESS_MODE_ALWAYS)
	# Leave the tree as the suite found it: no screen over the run, no pause.
	ScreenHost.current.close(UITransition.Kind.CUT)
	await MenuFixture.settle(get_tree())
	get_tree().paused = false


func test_a_copy_of_the_world_that_is_not_the_run_stays_silent() -> void:
	# This test never stood the run up as the current scene: the gate keeps the listener dark,
	# the manager's rounds and the spawner's zombies stay out, and a round started by hand
	# plays nothing.
	await InputSim.ticks(get_tree(), 16)
	assert_int(_manager().round).is_equal(0)  # The driver never adopted: no kickoff.
	_manager().start_round(1)
	await InputSim.ticks(get_tree(), 2)
	assert_bool((_run_audio.get_node("Sting") as AudioStreamPlayer).playing).is_false()


func test_the_later_event_sounds_play_at_their_spot() -> void:
	await _stand_up_the_run()
	_run_audio.play_purchase(Vector3(3.0, 0.0, 0.0))
	_run_audio.play_repair(Vector3(-3.0, 0.0, 0.0))
	_run_audio.play_chew(Vector3(0.0, 0.0, 4.0))
	var spots := {
		"WallbuyPurchase": Vector3(3.0, 0.0, 0.0),
		"BarrierRepair": Vector3(-3.0, 0.0, 0.0),
		"ZombieChew": Vector3(0.0, 0.0, 4.0),
	}
	for player_name: String in spots:
		var player := _run_audio.get_node(player_name) as AudioStreamPlayer3D
		assert_bool(player.playing).is_true()
		assert_vector(player.global_position).is_equal_approx(spots[player_name], Vector3.ONE * 0.5)


func test_a_wall_buy_purchase_plays_the_purchase_at_the_spot() -> void:
	await _stand_up_the_run()
	var spot := _scene.get_node("World/Level/WallBuys/CarbineSpot") as WallBuy
	_manager().add_points(1000)
	(spot.get_node("Interactable") as Interactable).interact(_player())
	await InputSim.ticks(get_tree(), 2)
	var buy := _run_audio.get_node("WallbuyPurchase") as AudioStreamPlayer3D
	assert_bool(buy.playing).is_true()
	assert_vector(buy.global_position).is_equal_approx(spot.global_position, Vector3.ONE * 0.5)


func test_the_paid_door_plays_the_purchase_at_the_door() -> void:
	await _stand_up_the_run()
	var door := _scene.get_node("World/Level/Doors/BackDoor") as Door
	var paid := door.get_node("PaidDoor") as PaidDoor
	_manager().add_points(1000)
	(door.get_node("Interactable") as Interactable).interact(_player())
	await InputSim.ticks(get_tree(), 2)
	var buy := _run_audio.get_node("WallbuyPurchase") as AudioStreamPlayer3D
	assert_bool(buy.playing).is_true()
	assert_vector(buy.global_position).is_equal_approx(paid.global_position, Vector3.ONE * 0.5)


func test_a_barrier_board_up_plays_the_repair_at_the_barrier() -> void:
	await _stand_up_the_run()
	var barrier := _scene.get_node("World/Level/Room/Barrier") as Barrier
	# Hurt the front plank from a source that is not the player (the player's own shot would be
	# healed back), so the board-up has something to board.
	Health.of(barrier.front_plank()).apply(HitRecord.blow(40.0))
	(barrier.get_node("Interactable") as Interactable).interact(_player())
	await InputSim.ticks(get_tree(), 2)
	var repair := _run_audio.get_node("BarrierRepair") as AudioStreamPlayer3D
	assert_bool(repair.playing).is_true()
	assert_vector(repair.global_position).is_equal_approx(
		barrier.global_position, Vector3.ONE * 0.5
	)


func test_the_chews_bite_plays_the_chew_at_the_barrier() -> void:
	await _stand_up_the_run()
	var barrier := _scene.get_node("World/Level/Room/Barrier") as Barrier
	# The stand-in for the zombie (the chew suite's pattern): the task reads its place and
	# nothing else. The bite rides the plank's health into the barrier, which watches that
	# health and says the gnaw at the barrier — the task names no listener.
	var mouth := Node3D.new()
	_scene.add_child(mouth)
	mouth.global_position = barrier.global_position + Vector3(1.5, 0.0, 0.0)
	var task := AiChewBarrier.new()
	task.target = barrier
	task.character = mouth
	assert_int(task.update(0.25)).is_equal(AiTask.Status.RUNNING)
	await InputSim.ticks(get_tree(), 2)
	var chew := _run_audio.get_node("ZombieChew") as AudioStreamPlayer3D
	assert_bool(chew.playing).is_true()
	assert_vector(chew.global_position).is_equal_approx(barrier.global_position, Vector3.ONE * 0.5)


func test_the_chews_bite_sounds_once_per_interval() -> void:
	await _stand_up_the_run()
	var barrier := _scene.get_node("World/Level/Room/Barrier") as Barrier
	var mouth := Node3D.new()
	_scene.add_child(mouth)
	mouth.global_position = barrier.global_position + Vector3(1.5, 0.0, 0.0)
	var task := AiChewBarrier.new()
	task.target = barrier
	task.character = mouth
	# The first chew sounds the gnaw at once, at the barrier's place.
	assert_int(task.update(0.25)).is_equal(AiTask.Status.RUNNING)
	await InputSim.ticks(get_tree(), 2)
	var chew := _run_audio.get_node("ZombieChew") as AudioStreamPlayer3D
	assert_bool(chew.playing).is_true()
	assert_vector(chew.global_position).is_equal_approx(barrier.global_position, Vector3.ONE * 0.5)
	# Carry the barrier away (the mouth with it, still adjacent): a bite inside the interval
	# does not sound again, so the chew's place still names the barrier's old spot.
	barrier.global_position += Vector3(10.0, 0.0, 0.0)
	mouth.global_position += Vector3(10.0, 0.0, 0.0)
	assert_int(task.update(0.5)).is_equal(AiTask.Status.RUNNING)
	assert_int(task.update(0.5)).is_equal(AiTask.Status.RUNNING)
	assert_vector(chew.global_position).is_equal_approx(
		barrier.global_position - Vector3(10.0, 0.0, 0.0), Vector3.ONE * 0.5
	)
	# The next bite finds the clock at 0 and sounds the gnaw at the barrier's new place: one
	# gnaw per interval of chews, the first at once.
	assert_int(task.update(0.25)).is_equal(AiTask.Status.RUNNING)
	assert_vector(chew.global_position).is_equal_approx(barrier.global_position, Vector3.ONE * 0.5)


func test_an_economy_event_in_a_world_that_is_not_the_run_stays_silent() -> void:
	# The listener keeps its gate however the event is fired: this test never stood the run up as
	# the current scene, so a purchase made by hand at the world's spot plays nothing.
	var spot := _scene.get_node("World/Level/WallBuys/CarbineSpot") as WallBuy
	_manager().add_points(1000)
	(spot.get_node("Interactable") as Interactable).interact(_player())
	await InputSim.ticks(get_tree(), 2)
	assert_bool((_run_audio.get_node("WallbuyPurchase") as AudioStreamPlayer3D).playing).is_false()
	# A chew's bite rides the same gate: the bite lands on the plank, the barrier finds the
	# listener and calls it, and the listener stays dark.
	var barrier := _scene.get_node("World/Level/Room/Barrier") as Barrier
	var mouth := Node3D.new()
	_scene.add_child(mouth)
	mouth.global_position = barrier.global_position + Vector3(1.5, 0.0, 0.0)
	var task := AiChewBarrier.new()
	task.target = barrier
	task.character = mouth
	assert_int(task.update(0.25)).is_equal(AiTask.Status.RUNNING)
	await InputSim.ticks(get_tree(), 2)
	assert_bool((_run_audio.get_node("ZombieChew") as AudioStreamPlayer3D).playing).is_false()
	# An earn rides the same gate: the manager pays by hand and the listener never adopted (the
	# adoption keeps the run scene), so the tick stays dark however the points move.
	_manager().add_points(10)
	assert_bool((_run_audio.get_node("PointsTick") as AudioStreamPlayer).playing).is_false()


func test_every_clip_of_the_set_is_named_by_the_listener_scene() -> void:
	var text := FileAccess.get_file_as_string("res://gameplay/audio/run_audio.tscn")
	for folder: String in FOLDERS:
		var dir := DirAccess.open("res://assets/audio/%s" % folder)
		for file in dir.get_files():
			if file.ends_with(".ogg"):
				(
					assert_bool(text.contains("assets/audio/%s/%s" % [folder, file]))
					. override_failure_message("%s/%s plays nowhere" % [folder, file])
					. is_true()
				)
