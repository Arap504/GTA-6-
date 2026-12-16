extends Node
## Unified input state fed by the touch widgets, keyboard + mouse (desktop testing) and gamepads.
## Gameplay reads `move`, `look`, `steer`, `throttle`, `brake` and actions via held()/consume().

signal action_pressed(action: String)

var move := Vector2.ZERO        # x = right, y = forward, length <= 1
var look := Vector2.ZERO        # camera delta accumulated since last take_look() (screen px)
var steer := 0.0                # -1 left .. 1 right
var throttle := 0.0
var brake := 0.0
var touch_move := Vector2.ZERO  # written by the on-screen stick
var touch_steer := 0.0
var touch_throttle := 0.0
var touch_brake := 0.0
var air_stick := Vector2.ZERO   # flying: x roll right, y pushed forward (nose down)
var air_up := 0.0               # flying: collective / throttle up
var air_down := 0.0             # flying: collective / throttle down
var yaw := 0.0                  # flying: tail rotor / rudder, -1 left .. 1 right
var touch_up := 0.0
var touch_down := 0.0
var touch_yaw := 0.0
var context := "foot"           # foot / vehicle / air / menu
var using_touch := false
var _held := {}
var _queued := {}
var _mouse_look := false


func _ready() -> void:
	process_priority = -100
	using_touch = OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


func press(a: String) -> void:
	if not _held.get(a, false):
		_queued[a] = true
		action_pressed.emit(a)
	_held[a] = true


func release(a: String) -> void:
	_held[a] = false


func held(a: String) -> bool:
	return _held.get(a, false)


## True once per press.
func consume(a: String) -> bool:
	if _queued.get(a, false):
		_queued[a] = false
		return true
	return false


func clear_queue() -> void:
	_queued.clear()


func take_look() -> Vector2:
	var l := look
	look = Vector2.ZERO
	return l


func release_all() -> void:
	_held.clear()
	_queued.clear()
	touch_move = Vector2.ZERO
	touch_steer = 0.0
	touch_throttle = 0.0
	touch_brake = 0.0
	touch_up = 0.0
	touch_down = 0.0
	touch_yaw = 0.0


const KEYS := {
	KEY_SPACE: "jump", KEY_SHIFT: "sprint", KEY_E: "interact", KEY_F: "enter", KEY_H: "horn",
	KEY_C: "camera", KEY_P: "phone", KEY_M: "map", KEY_ESCAPE: "pause", KEY_L: "lights",
	KEY_Q: "look_back", KEY_R: "radio", KEY_TAB: "weapon", KEY_G: "attack", KEY_CTRL: "crouch",
}


func _input(ev: InputEvent) -> void:
	if ev is InputEventKey and not ev.echo:
		var a: String = KEYS.get(ev.physical_keycode, "")
		if a != "":
			if ev.pressed:
				press(a)
			else:
				release(a)
	elif ev is InputEventMouseButton:
		if ev.button_index == MOUSE_BUTTON_RIGHT:
			_mouse_look = ev.pressed
		elif ev.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			if ev.pressed:
				press("attack")
			else:
				release("attack")
	elif ev is InputEventMouseMotion:
		if _mouse_look or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			look += ev.relative * 0.6
	elif ev is InputEventScreenTouch or ev is InputEventScreenDrag:
		using_touch = true


func _process(_d: float) -> void:
	var k := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		k.y += 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		k.y -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		k.x += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		k.x -= 1.0
	# gamepad
	var pad := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), -Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if pad.length() < 0.15:
		pad = Vector2.ZERO
	var rs := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if rs.length() > 0.15:
		look += rs * 9.0
	move = (k.limit_length(1.0) + pad + touch_move).limit_length(1.0)
	# vehicle axes
	var kt := 1.0 if (Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)) else 0.0
	var kb := 1.0 if (Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)) else 0.0
	var ks := k.x
	throttle = clampf(kt + touch_throttle + maxf(0.0, Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT)), 0.0, 1.0)
	brake = clampf(kb + touch_brake + maxf(0.0, Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)), 0.0, 1.0)
	var tilt := 0.0
	if Settings.steering_mode == 2 and using_touch:
		var g := Input.get_gravity()
		if g.length() > 1.0:
			tilt = clampf(g.y / 4.5, -1.0, 1.0)
	steer = clampf(ks + pad.x + touch_steer + tilt, -1.0, 1.0)
	# flying: WASD / left stick = cyclic or yoke, Shift / Ctrl (triggers) = up / down,
	# Z / X (bumpers) = tail rotor or rudder
	var st := k + pad + touch_move
	air_stick = Vector2(clampf(st.x, -1.0, 1.0), clampf(st.y, -1.0, 1.0))
	air_up = clampf(touch_up + (1.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 0.0) + maxf(0.0, Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT)), 0.0, 1.0)
	air_down = clampf(touch_down + (1.0 if Input.is_physical_key_pressed(KEY_CTRL) else 0.0) + maxf(0.0, Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)), 0.0, 1.0)
	var ky := (1.0 if Input.is_physical_key_pressed(KEY_X) else 0.0) - (1.0 if Input.is_physical_key_pressed(KEY_Z) else 0.0)
	ky += (1.0 if Input.is_joy_button_pressed(0, JOY_BUTTON_RIGHT_SHOULDER) else 0.0) - (1.0 if Input.is_joy_button_pressed(0, JOY_BUTTON_LEFT_SHOULDER) else 0.0)
	yaw = clampf(touch_yaw + ky, -1.0, 1.0)
	for b in [[JOY_BUTTON_A, "jump"], [JOY_BUTTON_Y, "enter"], [JOY_BUTTON_X, "interact"], [JOY_BUTTON_B, "sprint"], [JOY_BUTTON_START, "pause"], [JOY_BUTTON_BACK, "map"]]:
		var down := Input.is_joy_button_pressed(0, b[0])
		var name: String = "pad_" + b[1]
		if down and not _held.get(name, false):
			_held[name] = true
			press(b[1])
		elif not down and _held.get(name, false):
			_held[name] = false
			release(b[1])
