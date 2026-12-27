extends SceneTree

## Verifies that a hand can still click after its target is freed, as closing a
## window does, whether the target was only hovered or held by a pinch.
##
## Run with:
##   godot --headless --xr-mode off --path . \
##       --script res://tests/pointer_freed_target_test.gd
##
## --xr-mode off is required: without it a modal OpenXR alert hangs the run.
##
## "no BoneAttachment3D found" is expected: the rig here has no hand model.

const Report := preload("res://tests/support/report.gd")
const HandPointerScript := preload("res://project/interaction/hand_pointer.gd")

var _report := Report.new()
var _tracker := XRControllerTracker.new()
var _pointer: HandPointer


## Builds a controller-mounted pointer whose trigger is driven through `_tracker`,
## so the checks cover the same per-frame path a real hand uses.
func _build_pointer() -> void:
	_tracker.name = "left_hand"
	XRServer.add_tracker(_tracker)
	var controller := XRController3D.new()
	controller.tracker = "left_hand"
	var ray := RayCast3D.new()
	ray.name = "RayCast3D"
	ray.target_position = Vector3(0, 0, -5)
	controller.add_child(ray)
	_pointer = HandPointerScript.new()
	controller.add_child(_pointer)
	root.add_child(controller)


## Places a pointer target in front of the ray, recording its event types in `events`.
func _spawn_target(events: Array) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.add_user_signal("pointer_event")
	body.connect("pointer_event", func(ev): events.append(ev.event_type))
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	body.add_child(shape)
	body.position = Vector3(0, 0, -2)
	root.add_child(body)
	return body


## Lets physics refresh the ray and the pointer process the result.
func _settle() -> void:
	for i in 3:
		await physics_frame
		await process_frame


func _set_trigger(value: float) -> void:
	_tracker.set_input("trigger", value)
	await _settle()


## Checks that a fresh target receives a complete click.
func _check_click_lands(label: String) -> void:
	var events := []
	var target := _spawn_target(events)
	await _settle()
	await _set_trigger(1.0)
	await _set_trigger(0.0)
	_report.check(label, events.has(XRToolsPointerEvent.Type.PRESSED)
			and events.has(XRToolsPointerEvent.Type.RELEASED), str(events))
	target.free()
	await _settle()


func _initialize() -> void:
	_build_pointer()
	await _settle()

	_report.section("setup")
	await _check_click_lands("a click reaches a live target")

	# _check_click_lands freed its target under the ray, so this clicks empty air
	# with a freed hover target.
	_report.section("hovered target freed, then a click in the air")
	await _set_trigger(1.0)
	await _set_trigger(0.0)
	await _check_click_lands("the next click still lands")

	_report.section("target freed mid-pinch")
	var target := _spawn_target([])
	await _settle()
	await _set_trigger(1.0)
	_report.check("the pinch grabs the target", _pointer._locked_target == target)
	target.free()
	await _settle()
	await _set_trigger(0.0)
	await _check_click_lands("the next click still lands")

	XRServer.remove_tracker(_tracker)
	_report.finish(self)
