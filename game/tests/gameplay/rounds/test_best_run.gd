# The best run's record: one small `user://` file, read and written through `BestRun`. A missing
# or damaged file reads empty; a store only gets better (a higher round, or the same round with
# more points); an empty path (a harness run's default) stores and reads nothing. Every case uses
# a file of its own (`TempUserFile`), never the game's.
extends GdUnitTestSuite

const STEM := "best_run_test"

var _path := ""


func before_test() -> void:
	_path = TempUserFile.path(STEM)
	TempUserFile.remove(_path)


func after_test() -> void:
	TempUserFile.remove(_path)
	_path = ""


func test_a_missing_file_reads_empty() -> void:
	assert_dict(BestRun.load_best(_path)).is_empty()


func test_a_stored_record_reads_back() -> void:
	assert_bool(BestRun.store_best(3, 250, _path)).is_true()
	assert_dict(BestRun.load_best(_path)).is_equal({"round": 3, "points": 250})


func test_only_a_better_record_is_stored() -> void:
	assert_bool(BestRun.store_best(3, 250, _path)).is_true()
	# A worse round: the record stays.
	assert_bool(BestRun.store_best(2, 900, _path)).is_false()
	# The same round with fewer points: the record stays.
	assert_bool(BestRun.store_best(3, 249, _path)).is_false()
	assert_dict(BestRun.load_best(_path)).is_equal({"round": 3, "points": 250})
	# The same round with more points: it is stored.
	assert_bool(BestRun.store_best(3, 260, _path)).is_true()
	assert_dict(BestRun.load_best(_path)).is_equal({"round": 3, "points": 260})
	# A higher round wins whatever the points.
	assert_bool(BestRun.store_best(4, 0, _path)).is_true()
	assert_dict(BestRun.load_best(_path)).is_equal({"round": 4, "points": 0})


func test_an_empty_path_stores_and_reads_nothing() -> void:
	assert_bool(BestRun.store_best(3, 250, "")).is_false()
	assert_dict(BestRun.load_best("")).is_empty()
	# A harness run's default is the empty path: no file is touched.
	assert_str(BestRun.default_path()).is_equal("")


func test_a_damaged_file_reads_empty() -> void:
	var file := ConfigFile.new()
	file.set_value("best", "round", "not a number")
	file.set_value("best", "points", -5)
	assert_int(file.save(_path)).is_equal(OK)
	assert_dict(BestRun.load_best(_path)).is_empty()


func test_negative_numbers_are_refused() -> void:
	assert_bool(BestRun.store_best(-1, 250, _path)).is_false()
	assert_bool(BestRun.store_best(3, -1, _path)).is_false()
	assert_dict(BestRun.load_best(_path)).is_empty()
