# The chew task: a zombie adjacent to a boarded barrier takes its chews out of the front
# plank's health (`chew_rate` a second), the task ends when the zombie is no longer adjacent
# (blocked) or the barrier is gone or open (succeeded), and the barrier keeps one task per
# adjacent zombie — assigning again would merge, so the scan is the guard. The stand-in for the
# zombie is a plain body: the task reads its place and nothing else.
extends GdUnitTestSuite

const BARRIER := "res://gameplay/barrier/barrier.tscn"

var _arena: PlayArena
var _barrier: Barrier
var _zombie: Node3D


func before_test() -> void:
	InputSim.release_all()
	_arena = auto_free(PlayArena.new())
	add_child(_arena)
	_barrier = auto_free((load(BARRIER) as PackedScene).instantiate())
	_barrier.position = Vector3(0.0, 2.0, 0.0)
	add_child(_barrier)
	_zombie = Node3D.new()
	_zombie.position = Vector3(1.5, 0.0, 0.0)
	add_child(_zombie)
	await InputSim.ticks(get_tree(), 2)


func after_test() -> void:
	InputSim.release_all()
	AudioDrain.stop_all(_arena)
	_zombie.free()
	_barrier = null
	_arena = null


func _task() -> AiChewBarrier:
	var task := AiChewBarrier.new()
	task.target = _barrier
	task.character = _zombie
	return task


func _front_health() -> Health:
	return Health.of(_barrier.front_plank())


func test_the_chew_takes_off_the_front_plank() -> void:
	var task := _task()
	var status := task.update(1.0)
	assert_int(status).is_equal(AiTask.Status.RUNNING)
	assert_float(_front_health().value).is_equal(75.0)


func test_the_chew_keeps_going_and_moves_to_the_next_plank() -> void:
	var task := _task()
	# Four seconds at 25 a second take the bottom plank (100) down.
	for _second in 4:
		assert_int(task.update(1.0)).is_equal(AiTask.Status.RUNNING)
	assert_int(_barrier.plank_count()).is_equal(2)
	assert_float(_front_health().value).is_equal(100.0)
	# The task carries on with the plank that came up.
	assert_int(task.update(1.0)).is_equal(AiTask.Status.RUNNING)
	assert_float(_front_health().value).is_equal(75.0)


func test_the_chew_ends_when_the_zombie_is_no_longer_adjacent() -> void:
	_zombie.position = Vector3(6.0, 0.0, 0.0)
	var task := _task()
	var status := task.update(1.0)
	assert_int(status).is_equal(AiTask.Status.FAILED)
	assert_int(task.reason).is_equal(AiTask.Reason.BLOCKED)
	assert_float(_front_health().value).is_equal(100.0)


func test_the_chew_succeeds_when_the_barrier_is_open() -> void:
	for plank in _barrier.get_children():
		var body := plank as Node3D
		if body is StaticBody3D and Health.of(body) != null:
			Health.of(body).kill()
	var task := _task()
	assert_int(task.update(1.0)).is_equal(AiTask.Status.SUCCEEDED)


func test_the_chew_fails_when_the_barrier_is_gone() -> void:
	var task := _task()
	_barrier.free()
	assert_int(task.update(1.0)).is_equal(AiTask.Status.FAILED)
	assert_int(task.reason).is_equal(AiTask.Reason.TARGET_LOST)


func test_the_chew_drives_no_channel_and_never_times_out() -> void:
	var task := _task()
	assert_int(task.channels).is_equal(0)
	assert_int(task.layer).is_equal(AiTask.Layer.ROUTINE)
	assert_str(String(task.id)).is_equal("chew_barrier")
	assert_float(task.hard_timeout).is_equal(0.0)
	assert_bool(task.ends_on_condition).is_true()


func test_the_barrier_assigns_one_chew_per_adjacent_zombie() -> void:
	# A brainless body (a dummy) stands within the barrier's chew range: the sensor sees it, the
	# barrier assigns the chew task, and stepping on assigns it once — the scan is the guard
	# against a second. The chew takes health off the front plank while it runs.
	var arena: BehaviourArena = auto_free(BehaviourArena.new())
	add_child(arena)
	arena.build()
	await arena.settle()
	var barrier := (load(BARRIER) as PackedScene).instantiate()
	barrier.position = Vector3(0.0, 2.0, 0.0)
	arena.add_child(barrier)
	var zombie: AiCharacter = arena.add_dummy(Vector3(1.5, 0.0, 0.0))
	await InputSim.ticks(get_tree(), 10)
	var runner := BehaviourArena.runner_of(zombie)
	assert_int(_chew_tasks(runner, barrier)).is_equal(1)
	# The arena has no director (and no player for one to tier against), so the runner is stepped
	# by hand: a second of chews at 25 a second takes the front plank from 100 to 75.
	for _step in 4:
		runner.tick(0.25)
	assert_int(_chew_tasks(runner, barrier)).is_equal(1)
	assert_float(Health.of(barrier.front_plank()).value).is_equal_approx(75.0, 0.0001)
	barrier.free()


# The chew tasks of `runner` that are about `barrier`: the queued ones and the deferred ones.
static func _chew_tasks(runner: AiTaskRunner, barrier: Barrier) -> int:
	var found := 0
	for task in runner.queued(AiTask.Layer.ROUTINE):
		if task.id == &"chew_barrier" and task.target == barrier:
			found += 1
	for task in runner.deferred():
		if task.id == &"chew_barrier" and task.target == barrier:
			found += 1
	return found
