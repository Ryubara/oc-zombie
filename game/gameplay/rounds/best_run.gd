class_name BestRun
extends RefCounted
## The run's best record: the highest round reached and the points held when the run ended,
## kept in one small `user://` file so the game-over screen can show it across runs. A small
## service rather than an autoload: the settings autoload's pattern (a harness run keeps its
## file out) with the game's own words — `core/` holds no game words, and only the game-over
## watch and the screen read this.
##
## The record is (round, points): the round reached first, the points at the run's end breaking
## a tie. A store that only gets better: `store_best` writes only when the record beats the one
## on disk. An empty path stores and reads nothing (a harness run's default), and a missing or
## damaged file reads back empty.

const DEFAULT_PATH := "user://best_run.cfg"
## What a harness run gets instead: no file (the settings service's guard, reused).
const HARNESS_PATH := ""

const SECTION := "best"
const ROUND_KEY := "round"
const POINTS_KEY := "points"


## Where the record lives: the player's file, unless this is a harness run (GdUnit, a capture,
## `GDS_NO_USER_FILES`), which keeps it in memory — the settings service's own guard.
static func default_path() -> String:
	return HARNESS_PATH if SettingsService.is_harness_run() else DEFAULT_PATH


## The best record at `path`: `{"round": int, "points": int}`, or empty when there is none (an
## empty path, a missing file, a damaged entry).
static func load_best(path: String) -> Dictionary:
	if path.is_empty():
		return {}
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return {}
	var reached := int(file.get_value(SECTION, ROUND_KEY, 0))
	var points := int(file.get_value(SECTION, POINTS_KEY, 0))
	if reached < 0 or points < 0:
		return {}
	return {"round": reached, "points": points}


## Stores `reached` and `points` as the best when they beat the record at `path`; true when it
## wrote. A record that does not beat the one on disk writes nothing (the best stays); an empty
## path writes nothing.
static func store_best(reached: int, points: int, path: String) -> bool:
	if path.is_empty() or reached < 0 or points < 0:
		return false
	var best := load_best(path)
	if not best.is_empty():
		var was_round := int(best["round"])
		if reached < was_round or (reached == was_round and points <= int(best["points"])):
			return false
	var file := ConfigFile.new()
	file.set_value(SECTION, ROUND_KEY, reached)
	file.set_value(SECTION, POINTS_KEY, points)
	return file.save(path) == OK
