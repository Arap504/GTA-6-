class_name AnimLib
extends RefCounted
## Procedurally keyframed animation clips for CharModel skeletons (generated once, shared).
## Bone axes equal model axes (model faces -Z): +X rotation swings a limb forward,
## +Z raises the right arm sideways (-Z for the left), -X on the hips leans the body forward.

static var _lib: AnimationLibrary
static var _mutex := Mutex.new()

# reference ground speeds for the locomotion clips (m/s at speed_scale 1)
# (measured from the motion-capture clips in assets/anim/mocap.json)
const WALK_SPEED := 1.25
const JOG_SPEED := 2.72
const RUN_SPEED := 3.39
const MOCAP := "res://assets/anim/mocap.json"


static func get_library() -> AnimationLibrary:
	_mutex.lock()
	if _lib == null:
		_lib = _build()
	_mutex.unlock()
	return _lib


static func _q(e: Vector3) -> Quaternion:
	return Basis.from_euler(e * (PI / 180.0)).get_rotation_quaternion()


## fn(t: 0..1) -> Dictionary { bone_name: Vector3 euler degrees, "hips_pos": Vector3 offset }
static func _clip(length: float, loop: bool, steps: int, fn: Callable) -> Animation:
	var a := Animation.new()
	a.length = length
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	var tracks := {}
	for i in steps + 1:
		var t := float(i) / steps
		var pose: Dictionary = fn.call(0.0 if loop and i == steps else t)
		for k in pose:
			var tr: int
			if not tracks.has(k):
				if k == "hips_pos":
					tr = a.add_track(Animation.TYPE_POSITION_3D)
					a.track_set_path(tr, "Skeleton3D:hips")
				else:
					tr = a.add_track(Animation.TYPE_ROTATION_3D)
					a.track_set_path(tr, "Skeleton3D:" + k)
				tracks[k] = tr
			tr = tracks[k]
			if k == "hips_pos":
				a.position_track_insert_key(tr, t * length, Vector3(0, 0.98, 0) + (pose[k] as Vector3))
			else:
				a.rotation_track_insert_key(tr, t * length, _q(pose[k]))
	return a


static func _all_bones_zero() -> Dictionary:
	var d := {}
	for b in CharModel.BONES:
		d[b[0]] = Vector3.ZERO
	d["hips_pos"] = Vector3.ZERO
	return d


static func _gait(t: float, amp: float, knee_amp: float, arm_amp: float, elbow: float, lean: float, bob: float, bounce := 0.0) -> Dictionary:
	var d := _all_bones_zero()
	var w := TAU * t
	for sd: int in [0, 1]:
		var ph: float = w + PI * sd
		var tag := ".R" if sd == 0 else ".L"
		var hip := amp * cos(ph) + amp * 0.15
		# knee: big flexion in swing (leg moving forward), small after contact
		var swing := maxf(0.0, sin(ph + 0.35))
		var stance := maxf(0.0, sin(ph - PI + 0.9)) * 0.25
		var knee := -(knee_amp * swing * swing + knee_amp * stance * 0.5) - 4.0
		var ankle := 12.0 * sin(ph - 0.6) * (amp / 25.0) + 4.0
		d["upper_leg" + tag] = Vector3(hip, 0, 0)
		d["lower_leg" + tag] = Vector3(knee, 0, 0)
		d["foot" + tag] = Vector3(ankle, 0, 0)
		var arm := -arm_amp * cos(ph)
		var side := 6.0 if sd == 0 else -6.0
		d["upper_arm" + tag] = Vector3(arm, 0, side)
		d["lower_arm" + tag] = Vector3(elbow + maxf(0.0, arm) * 0.4, 0, 0)
	d["hips"] = Vector3(-lean * 0.4, 7.0 * cos(w) * (amp / 25.0), 3.0 * sin(w * 2.0) * (amp / 25.0))
	d["spine"] = Vector3(-lean * 0.4, -4.0 * cos(w) * (amp / 25.0), 0)
	d["chest"] = Vector3(-lean * 0.2, -6.0 * cos(w) * (amp / 25.0), 0)
	d["head"] = Vector3(lean * 0.6, 2.0 * cos(w), 0)
	d["hips_pos"] = Vector3(0, -bob * 0.5 * (1.0 + cos(w * 2.0)) + bounce * maxf(0.0, -cos(w * 2.0)), 0)
	return d


static func _build() -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	lib.add_animation("idle", _clip(4.0, true, 16, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["chest"] = Vector3(1.5 * sin(w * 2.0), 0, 0)
		d["hips"] = Vector3(0, 0, 1.5 * sin(w))
		d["spine"] = Vector3(0, 0, -1.0 * sin(w))
		d["upper_arm.R"] = Vector3(2.0 * sin(w), 0, 7.0)
		d["upper_arm.L"] = Vector3(2.0 * sin(w + 1.0), 0, -7.0)
		d["lower_arm.R"] = Vector3(10.0, 0, 0)
		d["lower_arm.L"] = Vector3(10.0, 0, 0)
		d["upper_leg.R"] = Vector3(2.0, 0, 1.5 + 1.5 * sin(w))
		d["upper_leg.L"] = Vector3(-1.0, 0, -1.5 + 1.5 * sin(w))
		d["lower_leg.R"] = Vector3(-3.0, 0, 0)
		d["head"] = Vector3(-2.0, 12.0 * sin(w) * smoothstep(0.3, 0.7, 0.5 + 0.5 * sin(w * 0.5)), 0)
		d["hips_pos"] = Vector3(0, -0.005, 0)
		return d))
	lib.add_animation("walk", _clip(1.0, true, 16, func(t: float) -> Dictionary:
		return _gait(t, 24.0, 58.0, 16.0, 14.0, 3.0, 0.028)))
	lib.add_animation("jog", _clip(0.72, true, 16, func(t: float) -> Dictionary:
		return _gait(t, 36.0, 95.0, 30.0, 70.0, 9.0, 0.045, 0.02)))
	lib.add_animation("run", _clip(0.6, true, 16, func(t: float) -> Dictionary:
		return _gait(t, 46.0, 115.0, 46.0, 85.0, 15.0, 0.055, 0.035)))
	lib.add_animation("jump", _clip(0.45, false, 6, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var k := sin(t * PI * 0.5)
		d["upper_leg.R"] = Vector3(35.0 * k, 0, 0)
		d["lower_leg.R"] = Vector3(-60.0 * k, 0, 0)
		d["upper_leg.L"] = Vector3(10.0 * k, 0, 0)
		d["lower_leg.L"] = Vector3(-25.0 * k, 0, 0)
		d["upper_arm.R"] = Vector3(40.0 * k, 0, 25.0 * k)
		d["upper_arm.L"] = Vector3(20.0 * k, 0, -25.0 * k)
		d["lower_arm.R"] = Vector3(40.0, 0, 0)
		d["lower_arm.L"] = Vector3(40.0, 0, 0)
		d["hips"] = Vector3(-6.0 * k, 0, 0)
		return d))
	lib.add_animation("fall", _clip(1.2, true, 8, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["upper_arm.R"] = Vector3(30.0 + 10.0 * sin(w * 2.0), 0, 55.0)
		d["upper_arm.L"] = Vector3(30.0 + 10.0 * sin(w * 2.0 + 1.0), 0, -55.0)
		d["lower_arm.R"] = Vector3(30.0, 0, 0)
		d["lower_arm.L"] = Vector3(30.0, 0, 0)
		d["upper_leg.R"] = Vector3(25.0 + 8.0 * sin(w * 2.0), 0, 4.0)
		d["upper_leg.L"] = Vector3(5.0 - 8.0 * sin(w * 2.0), 0, -4.0)
		d["lower_leg.R"] = Vector3(-45.0, 0, 0)
		d["lower_leg.L"] = Vector3(-30.0, 0, 0)
		return d))
	lib.add_animation("land", _clip(0.35, false, 6, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var k := sin(t * PI)
		d["upper_leg.R"] = Vector3(45.0 * k, 0, 0)
		d["upper_leg.L"] = Vector3(45.0 * k, 0, 0)
		d["lower_leg.R"] = Vector3(-80.0 * k, 0, 0)
		d["lower_leg.L"] = Vector3(-80.0 * k, 0, 0)
		d["foot.R"] = Vector3(35.0 * k, 0, 0)
		d["foot.L"] = Vector3(35.0 * k, 0, 0)
		d["hips"] = Vector3(-15.0 * k, 0, 0)
		d["upper_arm.R"] = Vector3(20.0 * k, 0, 15.0)
		d["upper_arm.L"] = Vector3(20.0 * k, 0, -15.0)
		d["hips_pos"] = Vector3(0, -0.22 * k, 0)
		return d))
	lib.add_animation("swim", _clip(1.5, true, 12, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		var s := sin(w)
		var c := cos(w)
		d["hips"] = Vector3(-72.0, 0, 0)
		d["head"] = Vector3(45.0, 0, 0)
		d["neck"] = Vector3(20.0, 0, 0)
		# breaststroke: sweep arms out and back, then recover forward
		var sweep := 0.5 + 0.5 * s
		d["upper_arm.R"] = Vector3(150.0 - 60.0 * sweep, 0, 20.0 + 50.0 * sweep)
		d["upper_arm.L"] = Vector3(150.0 - 60.0 * sweep, 0, -20.0 - 50.0 * sweep)
		d["lower_arm.R"] = Vector3(20.0 + 50.0 * maxf(0.0, c), 0, 0)
		d["lower_arm.L"] = Vector3(20.0 + 50.0 * maxf(0.0, c), 0, 0)
		var kick := 0.5 + 0.5 * cos(w + 1.2)
		d["upper_leg.R"] = Vector3(25.0 * kick, 0, 18.0 * kick)
		d["upper_leg.L"] = Vector3(25.0 * kick, 0, -18.0 * kick)
		d["lower_leg.R"] = Vector3(-90.0 * kick, 0, 0)
		d["lower_leg.L"] = Vector3(-90.0 * kick, 0, 0)
		d["hips_pos"] = Vector3(0, -0.55, 0.35)
		return d))
	lib.add_animation("tread", _clip(2.0, true, 10, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["upper_arm.R"] = Vector3(20.0, 0, 45.0 + 15.0 * sin(w * 2.0))
		d["upper_arm.L"] = Vector3(20.0, 0, -45.0 - 15.0 * sin(w * 2.0))
		d["lower_arm.R"] = Vector3(30.0, 0, 0)
		d["lower_arm.L"] = Vector3(30.0, 0, 0)
		d["upper_leg.R"] = Vector3(30.0 * sin(w), 0, 5.0)
		d["upper_leg.L"] = Vector3(-30.0 * sin(w), 0, -5.0)
		d["lower_leg.R"] = Vector3(-40.0, 0, 0)
		d["lower_leg.L"] = Vector3(-40.0, 0, 0)
		d["hips_pos"] = Vector3(0, -0.02 * sin(w * 2.0), 0)
		return d))
	lib.add_animation("sit", _clip(4.0, true, 8, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["upper_leg.R"] = Vector3(88.0, 0, 4.0)
		d["upper_leg.L"] = Vector3(88.0, 0, -4.0)
		d["lower_leg.R"] = Vector3(-85.0, 0, 0)
		d["lower_leg.L"] = Vector3(-85.0, 0, 0)
		d["upper_arm.R"] = Vector3(25.0, 0, 6.0)
		d["upper_arm.L"] = Vector3(25.0, 0, -6.0)
		d["lower_arm.R"] = Vector3(45.0, 0, 0)
		d["lower_arm.L"] = Vector3(45.0, 0, 0)
		d["chest"] = Vector3(1.5 * sin(w * 2.0), 0, 0)
		d["head"] = Vector3(-4.0, 8.0 * sin(w), 0)
		d["hips_pos"] = Vector3(0, -0.47, 0.05)
		return d))
	lib.add_animation("drive", _clip(4.0, true, 4, func(_t: float) -> Dictionary:
		var d := _all_bones_zero()
		d["hips"] = Vector3(8.0, 0, 0)
		d["upper_leg.R"] = Vector3(86.0, 0, 3.0)
		d["upper_leg.L"] = Vector3(88.0, 0, -6.0)
		d["lower_leg.R"] = Vector3(-34.0, 0, 0)
		d["lower_leg.L"] = Vector3(-30.0, 0, 0)
		# hands on the rim at "ten to two" (solved against the cars' steering wheel placement)
		d["upper_arm.R"] = Vector3(38.0, 30.0, 24.0)
		d["upper_arm.L"] = Vector3(38.0, -30.0, -24.0)
		d["lower_arm.R"] = Vector3(46.0, 0, 0)
		d["lower_arm.L"] = Vector3(46.0, 0, 0)
		d["hips_pos"] = Vector3(0, -0.5, 0.06)
		return d))
	lib.add_animation("ride", _clip(4.0, true, 4, func(_t: float) -> Dictionary:
		var d := _all_bones_zero()
		d["hips"] = Vector3(-25.0, 0, 0)
		d["upper_leg.R"] = Vector3(85.0, 0, 12.0)
		d["upper_leg.L"] = Vector3(85.0, 0, -12.0)
		d["lower_leg.R"] = Vector3(-95.0, 0, 0)
		d["lower_leg.L"] = Vector3(-95.0, 0, 0)
		d["upper_arm.R"] = Vector3(55.0, 0, 18.0)
		d["upper_arm.L"] = Vector3(55.0, 0, -18.0)
		d["lower_arm.R"] = Vector3(25.0, 0, 0)
		d["lower_arm.L"] = Vector3(25.0, 0, 0)
		d["head"] = Vector3(20.0, 0, 0)
		d["hips_pos"] = Vector3(0, -0.28, 0.0)
		return d))
	lib.add_animation("phone_talk", _clip(3.0, true, 8, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["upper_arm.R"] = Vector3(25.0, 0, 20.0)
		d["lower_arm.R"] = Vector3(150.0, 0, 0)
		d["hand.R"] = Vector3(0, 0, -20.0)
		d["upper_arm.L"] = Vector3(6.0 * sin(w), 0, -8.0)
		d["lower_arm.L"] = Vector3(20.0 + 15.0 * maxf(0.0, sin(w * 2.0)), 0, 0)
		d["head"] = Vector3(-3.0, 10.0 * sin(w), 6.0)
		d["hips"] = Vector3(0, 0, 2.0 * sin(w))
		d["upper_leg.R"] = Vector3(3.0, 0, 2.0)
		return d))
	lib.add_animation("phone_text", _clip(3.0, true, 6, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["upper_arm.R"] = Vector3(18.0, 0, 8.0)
		d["upper_arm.L"] = Vector3(18.0, 0, -8.0)
		d["lower_arm.R"] = Vector3(95.0 + 3.0 * sin(w * 4.0), 0, -12.0)
		d["lower_arm.L"] = Vector3(95.0 + 3.0 * sin(w * 4.0 + 1.0), 0, 12.0)
		d["head"] = Vector3(-24.0, 0, 0)
		d["neck"] = Vector3(-8.0, 0, 0)
		return d))
	# walking while looking at a phone held in both hands
	lib.add_animation("walk_phone", _clip(1.1, true, 16, func(t: float) -> Dictionary:
		var d := _gait(t, 20.0, 50.0, 0.0, 0.0, 2.0, 0.022)
		var w := TAU * t
		d["upper_arm.R"] = Vector3(18.0, 0, 8.0)
		d["upper_arm.L"] = Vector3(18.0, 0, -8.0)
		d["lower_arm.R"] = Vector3(95.0 + 2.0 * sin(w * 2.0), 0, -12.0)
		d["lower_arm.L"] = Vector3(95.0 + 2.0 * sin(w * 2.0), 0, 12.0)
		d["head"] = Vector3(-22.0, 0, 0)
		d["neck"] = Vector3(-6.0, 0, 0)
		return d))
	lib.add_animation("talk", _clip(4.0, true, 16, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["upper_arm.R"] = Vector3(18.0 + 14.0 * maxf(0.0, sin(w * 2.0)), 0, 10.0)
		d["lower_arm.R"] = Vector3(55.0 + 30.0 * maxf(0.0, sin(w * 2.0 + 0.5)), 0, 0)
		d["upper_arm.L"] = Vector3(12.0 + 10.0 * maxf(0.0, sin(w * 3.0 + 2.0)), 0, -10.0)
		d["lower_arm.L"] = Vector3(40.0 + 25.0 * maxf(0.0, sin(w * 3.0 + 2.5)), 0, 0)
		d["head"] = Vector3(-3.0 + 4.0 * sin(w * 4.0), 8.0 * sin(w), 0)
		d["chest"] = Vector3(0, 4.0 * sin(w), 0)
		return d))
	lib.add_animation("wave", _clip(1.6, true, 12, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["upper_arm.R"] = Vector3(10.0, 0, 150.0)
		d["lower_arm.R"] = Vector3(20.0, 0, 0)
		d["hand.R"] = Vector3(0, 0, 25.0 * sin(w * 2.0))
		d["upper_arm.L"] = Vector3(0, 0, -7.0)
		d["head"] = Vector3(4.0, 0, 0)
		return d))
	lib.add_animation("dance", _clip(1.9, true, 16, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		var b := absf(sin(w * 2.0))
		d["hips_pos"] = Vector3(0.05 * sin(w), -0.07 * b, 0)
		d["hips"] = Vector3(-4.0, 14.0 * sin(w), 6.0 * sin(w))
		d["spine"] = Vector3(4.0 * b, -8.0 * sin(w), -5.0 * sin(w))
		d["chest"] = Vector3(0, -6.0 * sin(w), 0)
		d["head"] = Vector3(-6.0 * b + 3.0, 10.0 * sin(w), 0)
		d["upper_leg.R"] = Vector3(18.0 * b * maxf(0.0, sin(w)) + 6.0, 0, 5.0)
		d["lower_leg.R"] = Vector3(-30.0 * b * maxf(0.0, sin(w)) - 8.0, 0, 0)
		d["upper_leg.L"] = Vector3(18.0 * b * maxf(0.0, -sin(w)) + 6.0, 0, -5.0)
		d["lower_leg.L"] = Vector3(-30.0 * b * maxf(0.0, -sin(w)) - 8.0, 0, 0)
		d["upper_arm.R"] = Vector3(40.0 + 50.0 * maxf(0.0, sin(w)), 0, 30.0 + 40.0 * b)
		d["lower_arm.R"] = Vector3(70.0 + 20.0 * b, 0, 0)
		d["upper_arm.L"] = Vector3(40.0 + 50.0 * maxf(0.0, -sin(w)), 0, -30.0 - 40.0 * b)
		d["lower_arm.L"] = Vector3(70.0 + 20.0 * b, 0, 0)
		return d))
	lib.add_animation("work", _clip(2.4, true, 12, func(t: float) -> Dictionary:
		# standing at a counter or a bench, hands busy in front
		var d := _all_bones_zero()
		var w := TAU * t
		d["spine"] = Vector3(-8.0, 0, 0)
		d["chest"] = Vector3(-6.0, 4.0 * sin(w), 0)
		d["head"] = Vector3(-16.0, 6.0 * sin(w * 0.5), 0)
		d["upper_arm.R"] = Vector3(38.0 + 6.0 * sin(w * 2.0), 0, 10.0)
		d["lower_arm.R"] = Vector3(62.0 + 10.0 * sin(w * 2.0 + 1.0), 0, 0)
		d["upper_arm.L"] = Vector3(36.0 + 6.0 * sin(w * 2.0 + 2.0), 0, -10.0)
		d["lower_arm.L"] = Vector3(64.0 + 10.0 * sin(w * 2.0 + 3.0), 0, 0)
		d["hand.R"] = Vector3(0, 0, 12.0 * sin(w * 4.0))
		return d))
	lib.add_animation("lie", _clip(4.0, true, 4, func(t: float) -> Dictionary:
		# lying on the back (beds, sun loungers): the root is the pelvis on the surface
		var d := _all_bones_zero()
		var w := TAU * t
		d["hips"] = Vector3(90.0, 0, 0)
		d["hips_pos"] = Vector3(0, -0.86, 0.0)
		d["chest"] = Vector3(1.5 * sin(w), 0, 0)
		d["head"] = Vector3(18.0, 0, 0)
		d["upper_arm.R"] = Vector3(-10.0, 0, 14.0)
		d["upper_arm.L"] = Vector3(-10.0, 0, -14.0)
		d["lower_arm.R"] = Vector3(20.0, 0, 0)
		d["lower_arm.L"] = Vector3(20.0, 0, 0)
		return d))
	lib.add_animation("cower", _clip(1.0, true, 8, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["hips"] = Vector3(-30.0, 0, 0)
		d["upper_leg.R"] = Vector3(75.0, 0, 8.0)
		d["upper_leg.L"] = Vector3(75.0, 0, -8.0)
		d["lower_leg.R"] = Vector3(-120.0, 0, 0)
		d["lower_leg.L"] = Vector3(-120.0, 0, 0)
		d["foot.R"] = Vector3(40.0, 0, 0)
		d["foot.L"] = Vector3(40.0, 0, 0)
		d["upper_arm.R"] = Vector3(120.0, 0, 30.0 + 3.0 * sin(w * 6.0))
		d["upper_arm.L"] = Vector3(120.0, 0, -30.0 - 3.0 * sin(w * 6.0))
		d["lower_arm.R"] = Vector3(120.0, 0, 0)
		d["lower_arm.L"] = Vector3(120.0, 0, 0)
		d["head"] = Vector3(-30.0, 0, 0)
		d["hips_pos"] = Vector3(0, -0.45, 0.15)
		return d))
	lib.add_animation("hands_up", _clip(2.0, true, 6, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["upper_arm.R"] = Vector3(0, 0, 160.0 + 3.0 * sin(w))
		d["upper_arm.L"] = Vector3(0, 0, -160.0 - 3.0 * sin(w))
		d["lower_arm.R"] = Vector3(15.0, 0, 0)
		d["lower_arm.L"] = Vector3(15.0, 0, 0)
		d["head"] = Vector3(-6.0, 0, 0)
		return d))
	lib.add_animation("punch", _clip(0.5, false, 8, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var k := sin(clampf(t * 1.6, 0.0, 1.0) * PI)
		d["upper_arm.R"] = Vector3(20.0 + 70.0 * k, 0, 10.0)
		d["lower_arm.R"] = Vector3(110.0 - 100.0 * k, 0, 0)
		d["upper_arm.L"] = Vector3(40.0, 0, -15.0)
		d["lower_arm.L"] = Vector3(110.0, 0, 0)
		d["chest"] = Vector3(0, -25.0 * k, 0)
		d["hips"] = Vector3(-5.0, -10.0 * k, 0)
		d["upper_leg.R"] = Vector3(-10.0, 0, 3.0)
		d["upper_leg.L"] = Vector3(20.0, 0, -3.0)
		d["lower_leg.L"] = Vector3(-15.0, 0, 0)
		return d))
	lib.add_animation("knocked", _clip(2.0, true, 4, func(_t: float) -> Dictionary:
		var d := _all_bones_zero()
		d["hips"] = Vector3(88.0, 0, 0)
		d["upper_arm.R"] = Vector3(-20.0, 0, 70.0)
		d["upper_arm.L"] = Vector3(-10.0, 0, -55.0)
		d["lower_arm.R"] = Vector3(30.0, 0, 0)
		d["upper_leg.R"] = Vector3(10.0, 0, 8.0)
		d["upper_leg.L"] = Vector3(25.0, 0, -6.0)
		d["lower_leg.L"] = Vector3(-35.0, 0, 0)
		d["head"] = Vector3(0, 30.0, 0)
		d["hips_pos"] = Vector3(0, -0.84, 0.0)
		return d))
	# two-handed aim straight ahead (officers with a pistol or taser)
	lib.add_animation("aim", _clip(2.0, true, 4, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["hips"] = Vector3(0, -12.0, 0)
		d["spine"] = Vector3(-2.0, 4.0, 0)
		d["chest"] = Vector3(0.6 * sin(w), 6.0, 0)
		d["upper_arm.R"] = Vector3(84.0, 0, -6.0)
		d["lower_arm.R"] = Vector3(6.0, 0, 0)
		d["upper_arm.L"] = Vector3(78.0, 0, 30.0)
		d["lower_arm.L"] = Vector3(24.0, 0, 0)
		d["head"] = Vector3(2.0, 4.0, 0)
		d["upper_leg.R"] = Vector3(-6.0, 0, 5.0)
		d["upper_leg.L"] = Vector3(10.0, 0, -5.0)
		d["lower_leg.R"] = Vector3(-6.0, 0, 0)
		d["lower_leg.L"] = Vector3(-10.0, 0, 0)
		return d))
	lib.add_animation("lean", _clip(5.0, true, 8, func(t: float) -> Dictionary:
		var d := _all_bones_zero()
		var w := TAU * t
		d["hips"] = Vector3(4.0, 0, 3.0)
		d["upper_leg.R"] = Vector3(8.0, 0, 0)
		d["upper_leg.L"] = Vector3(-6.0, 0, -6.0)
		d["lower_leg.R"] = Vector3(-14.0, 0, 0)
		d["upper_arm.R"] = Vector3(-15.0, 0, 18.0)
		d["upper_arm.L"] = Vector3(-15.0, 0, -18.0)
		d["lower_arm.R"] = Vector3(40.0, 0, 0)
		d["lower_arm.L"] = Vector3(40.0, 0, 0)
		d["head"] = Vector3(-2.0, 15.0 * sin(w), 0)
		d["chest"] = Vector3(1.5 * sin(w * 2.0), 0, 0)
		return d))
	_load_mocap(lib)
	return lib


## Walk, jog, run, jump, fall and land from motion capture (tools/anim/bvh_retarget.py):
## real gait with pelvis and shoulder twist instead of the keyframed sine cycles.
static func _load_mocap(lib: AnimationLibrary) -> void:
	if not FileAccess.file_exists(MOCAP):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(MOCAP))
	if not (data is Dictionary):
		return
	for nm: String in data:
		var c: Dictionary = data[nm]
		var a := Animation.new()
		var length: float = c["length"]
		var loop: bool = c["loop"]
		a.length = length
		a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
		var hp: Array = c["hips_pos"]
		var n := hp.size()
		var step := length / float(n if loop else maxi(n - 1, 1))
		var tracks: Dictionary = c["tracks"]
		for bn: String in tracks:
			var tr := a.add_track(Animation.TYPE_ROTATION_3D)
			a.track_set_path(tr, "Skeleton3D:" + bn)
			var keys: Array = tracks[bn]
			for k in keys.size():
				var q: Array = keys[k]
				a.rotation_track_insert_key(tr, k * step, Quaternion(q[0], q[1], q[2], q[3]).normalized())
		var tp := a.add_track(Animation.TYPE_POSITION_3D)
		a.track_set_path(tp, "Skeleton3D:hips")
		for k in n:
			var p: Array = hp[k]
			a.position_track_insert_key(tp, k * step, Vector3(p[0], p[1], p[2]))
		if lib.has_animation(nm):
			lib.remove_animation(nm)
		lib.add_animation(nm, a)
