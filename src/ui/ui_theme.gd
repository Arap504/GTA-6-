class_name UiTheme
extends RefCounted
## Premium dark UI theme (fonts, panels, buttons) shared by HUD, phone and menus.

const ACCENT := Color(0.36, 0.78, 1.0)
const ACCENT2 := Color(1.0, 0.72, 0.3)
const MONEY := Color(0.45, 0.92, 0.55)
const DANGER := Color(1.0, 0.34, 0.32)
const PANEL := Color(0.035, 0.04, 0.055, 0.86)
const PANEL_LIGHT := Color(0.09, 0.1, 0.13, 0.92)
const TEXT := Color(0.94, 0.95, 0.97)
const TEXT_DIM := Color(0.62, 0.66, 0.72)

static var _theme: Theme
static var font_body: Font
static var font_semi: Font
static var font_bold: Font
static var font_title: Font


static func get_theme() -> Theme:
	if _theme:
		return _theme
	font_body = load("res://assets/fonts/Inter-Regular.ttf")
	font_semi = load("res://assets/fonts/Inter-SemiBold.ttf")
	font_bold = load("res://assets/fonts/Inter-Bold.ttf")
	font_title = load("res://assets/fonts/Rajdhani-Bold.ttf")
	var t := Theme.new()
	t.default_font = font_body
	t.default_font_size = 22
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.35))
	t.set_font("font", "Button", font_semi)
	t.set_font_size("font_size", "Button", 22)
	t.set_stylebox("normal", "Button", box(Color(1, 1, 1, 0.06), 14, Color(1, 1, 1, 0.12)))
	t.set_stylebox("hover", "Button", box(Color(1, 1, 1, 0.12), 14, Color(1, 1, 1, 0.25)))
	t.set_stylebox("pressed", "Button", box(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.35), 14, ACCENT))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), 14, Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.6)))
	t.set_stylebox("disabled", "Button", box(Color(1, 1, 1, 0.03), 14, Color(1, 1, 1, 0.06)))
	t.set_stylebox("panel", "PanelContainer", box(PANEL, 22, Color(1, 1, 1, 0.07)))
	t.set_stylebox("panel", "Panel", box(PANEL, 22, Color(1, 1, 1, 0.07)))
	var grab := box(ACCENT, 10)
	t.set_stylebox("slider", "HSlider", box(Color(1, 1, 1, 0.12), 6))
	t.set_stylebox("grabber_area", "HSlider", box(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.7), 6))
	t.set_stylebox("grabber_area_highlight", "HSlider", grab)
	t.set_constant("separation", "VBoxContainer", 10)
	t.set_constant("separation", "HBoxContainer", 10)
	t.set_stylebox("panel", "TabContainer", box(Color(0, 0, 0, 0), 0))
	t.set_stylebox("scroll", "VScrollBar", box(Color(1, 1, 1, 0.04), 4))
	t.set_stylebox("grabber", "VScrollBar", box(Color(1, 1, 1, 0.25), 4))
	t.set_stylebox("normal", "LineEdit", box(Color(1, 1, 1, 0.06), 10, Color(1, 1, 1, 0.15)))
	t.set_color("font_color", "CheckButton", TEXT)
	_theme = t
	return t


static func box(c: Color, radius := 12, border := Color(0, 0, 0, 0), bw := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(radius)
	if border.a > 0.0:
		s.border_color = border
		s.set_border_width_all(bw)
	s.content_margin_left = 18
	s.content_margin_right = 18
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	s.anti_aliasing = true
	return s


static func label(text: String, size := 22, color := TEXT, font: Font = null) -> Label:
	get_theme()
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if font:
		l.add_theme_font_override("font", font)
	return l


static func icon(name: String) -> Texture2D:
	var path := "res://assets/icons/%s.svg" % name
	if not ResourceLoader.exists(path):
		push_warning("missing icon: " + name)
		path = "res://assets/icons/circle-help.svg"
	return load(path)
