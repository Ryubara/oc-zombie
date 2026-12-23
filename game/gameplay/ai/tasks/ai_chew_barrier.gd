class_name AiChewBarrier
extends AiTask
## Chews through the plank a boarded barrier holds in front: a zombie within the barrier's
## `chew_range` (on the ground plane) takes `chew_rate` off the front plank's `Health` each
## second, until the plank dies and the next one comes to the chomps.
##
## The barrier assigns it (one per nearby zombie; the id merges, so a zombie holds one), and the
## scan that assigns it is the guard against a second. It ends succeeded when the barrier is gone
## or open, failed blocked when the zombie is no longer adjacent, and it drives no channel: the
## zombie stands and chews. The task says no sound of its own: the chews land on the plank's
## health, the barrier watches that health and says the gnaw — a brain script names no group.
## `ROUTINE` lets a fight (a response) take the zombie off it and give the chews back after;
## nothing here interrupts a fight.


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


func resume() -> Resume:
	if target == null or not is_instance_valid(target):
		return Resume.SUCCEEDED
	var barrier := target as Barrier
	if barrier == null or not barrier.is_boarded():
		return Resume.SUCCEEDED
	return Resume.RESUME


func detail() -> String:
	return "chewing"
