class_name Parallel
extends RefCounted
## Runs `count` jobs on worker threads and waits without blocking the frame, reporting
## progress. Where threads are missing (a web export without thread support) it runs the
## jobs on the main thread instead, a few milliseconds per frame.


static func threads_available() -> bool:
	return not OS.has_feature("web") or OS.has_feature("threads")


static func run(tree: SceneTree, count: int, job: Callable, label: String, progress: Callable) -> void:
	if count <= 0:
		return
	if threads_available():
		var id := WorkerThreadPool.add_group_task(job, count, -1, true, label)
		while not WorkerThreadPool.is_group_task_completed(id):
			progress.call(label, WorkerThreadPool.get_group_processed_element_count(id), count)
			await tree.process_frame
		WorkerThreadPool.wait_for_group_task_completion(id)
	else:
		var t0 := Time.get_ticks_msec()
		for i in count:
			job.call(i)
			if Time.get_ticks_msec() - t0 > 40:
				progress.call(label, i + 1, count)
				await tree.process_frame
				t0 = Time.get_ticks_msec()
	progress.call(label, count, count)


## Copies every script variable of `from` into `to`, for one thread to use alone. Godot counts
## the users of an object, a noise or an array on every script call, and threads sharing them
## queue up to change those counts. Noises and arrays are duplicated; other objects stay shared.
static func copy_variables(from: Object, to: Object) -> void:
	for property: Dictionary in from.get_property_list():
		if not (property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var value: Variant = from.get(property.name)
		if value is FastNoiseLite or typeof(value) >= TYPE_ARRAY:
			value = value.duplicate()
		to.set(property.name, value)
