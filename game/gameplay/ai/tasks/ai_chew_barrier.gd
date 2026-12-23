class_name AiChewBarrier
extends AiTask
## Chews through the plank a boarded barrier holds in front: a zombie within the barrier's
## `chew_range` (on the ground plane) takes `chew_rate` off the front plank's `Health` each
## second, until the plank dies and the next one comes to the chomps.
##
## The barrier assigns it (one per nearby zombie; the id merges, so a zombie holds one), and the
## scan that assigns it is the guard against a second. It ends succeeded when the barrier is gone
## or open, failed blocked when the zombie is no longer adjacent, and it drives no channel: the
## zombie stands and chews. While the chews land, the task says the chew's gnaw at the barrier
## (the run's audio listener): one bite per `BITE_SOUND_EVERY` seconds, the first at once.
## `ROUTINE` lets a fight (a response) take the zombie off it and give the chews back after;
## nothing here interrupts a fight.

## The seconds between two gnaw sounds: the chew clip is a burst of bites about a second long, so
## a gnaw per second keeps the chewing on while the zombie is at the plank.
const BITE_SOUND_EVERY := 1.0

## The clock down to the next gnaw (0: the next chews land the sound's bite).
var _bite_clock := 0.0


func _init() -> void:
	id = &"chew_barrier"
	layer = Layer.ROUTINE
	channels = 0
	interruptible = Interruptible.YES
	reactive = true
	hard_timeout = 0.0
	ends_on_condition = true


func update(delta: float) -> Status:
	var barrier := _living_barrier()
	if barrier == null:
		reason = Reason.TARGET_LOST
		return Status.FAILED
	var plank := barrier.front_plank()
	if not barrier.is_boarded() or plank == null:
		return Status.SUCCEEDED
	var body := character as Node3D
	if body == null:
		reason = Reason.BLOCKED
		return Status.FAILED
	var here := body.global_position - barrier.global_position
	here.y = 0.0
	if here.length() > barrier.chew_range:
		reason = Reason.BLOCKED
		return Status.FAILED
	var health := Health.of(plank)
	if health == null:
		return Status.SUCCEEDED
	health.apply(HitRecord.blow(barrier.chew_rate * delta, body))
	_gnaw(barrier, delta)
	return Status.RUNNING


# The target as a barrier still there to chew: null when the target is gone, freed, out of the
# tree or not a barrier.
func _living_barrier() -> Barrier:
	if target == null or not is_instance_valid(target):
		return null
	var barrier := target as Barrier
	if barrier == null or not barrier.is_inside_tree():
		return null
	return barrier


# One gnaw per bite interval, the first at once: the run's listener — found through the barrier's
# tree, in the group `RunAudio` joins — plays the chew at the barrier. The clock only runs while
# chews land: a task that fails or succeeds sounds nothing more, and the listener stays silent
# outside the run scene.
func _gnaw(barrier: Barrier, delta: float) -> void:
	if _bite_clock > 0.0:
		_bite_clock -= delta
		return
	_bite_clock = BITE_SOUND_EVERY
	var tree := barrier.get_tree()
	if tree == null:
		return
	var audio := tree.get_first_node_in_group(RunAudio.LISTENER_GROUP) as RunAudio
	if audio != null:
		audio.play_chew(barrier.global_position)


func resume() -> Resume:
	if target == null or not is_instance_valid(target):
		return Resume.SUCCEEDED
	var barrier := target as Barrier
	if barrier == null or not barrier.is_boarded():
		return Resume.SUCCEEDED
	return Resume.RESUME


func detail() -> String:
	return "chewing"
