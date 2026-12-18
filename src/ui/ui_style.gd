class_name UIStyle
extends RefCounted
## Shared fonts, colours and widget factories.

const ACCENT := Color("ffcb44")
const ACCENT2 := Color("57efd8")
const HOT := Color(1.0, 0.3, 0.35)
const PANEL := Color("08152af2")
const TEXT := Color(0.97, 0.97, 1.0)
const DIM := Color("bfd1e6")

static var _font: FontVariation
static var _font_plain: FontVariation
static var _theme: Theme

static func font() -> FontVariation:
	if _font == null:
		_font = FontVariation.new()
		_font.base_font = ThemeDB.fallback_font
		_font.variation_embolden = 0.62
		_font.variation_transform = Transform2D(Vector2(1, 0), Vector2(-0.09, 1), Vector2.ZERO)
		_font.spacing_glyph = 1
	return _font

static func plain() -> FontVariation:
	if _font_plain == null:
		_font_plain = FontVariation.new()
		_font_plain.base_font = ThemeDB.fallback_font
		_font_plain.variation_embolden = 0.35
	return _font_plain

static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = plain()
	t.default_font_size = 20
	var btn := StyleBoxFlat.new()
	btn.bg_color = Color("122541ee")
	btn.set_corner_radius_all(7)
	btn.set_content_margin_all(9)
	btn.border_color = Color(1, 1, 1, 0.08)
	btn.set_border_width_all(1)
	btn.skew = Vector2(-0.045, 0)
	var hov := btn.duplicate() as StyleBoxFlat
	hov.bg_color = ACCENT
	hov.border_color = Color(1, 1, 1, 0.9)
	var press := hov.duplicate() as StyleBoxFlat
	press.bg_color = Color(1.0, 0.85, 0.3)
	var dis := btn.duplicate() as StyleBoxFlat
	dis.bg_color = Color(0.1, 0.1, 0.12, 0.6)
	for kind in ["Button"]:
		t.set_stylebox("normal", kind, btn)
		t.set_stylebox("hover", kind, hov)
		t.set_stylebox("focus", kind, hov)
		t.set_stylebox("pressed", kind, press)
		t.set_stylebox("disabled", kind, dis)
		t.set_color("font_color", kind, TEXT)
		t.set_color("font_hover_color", kind, Color(0.05, 0.05, 0.1))
		t.set_color("font_focus_color", kind, Color(0.05, 0.05, 0.1))
		t.set_color("font_pressed_color", kind, Color(0.05, 0.05, 0.1))
		t.set_color("font_disabled_color", kind, Color(0.5, 0.5, 0.55))
		t.set_font("font", kind, font())
		t.set_font_size("font_size", kind, 24)
	var panel := StyleBoxFlat.new()
	panel.bg_color = PANEL
	panel.set_corner_radius_all(14)
	panel.set_content_margin_all(16)
	panel.border_color = Color("46617e")
	panel.set_border_width_all(1)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.85))
	t.set_constant("outline_size", "Label", 6)
	var slider := StyleBoxFlat.new()
	slider.bg_color = Color(0.2, 0.22, 0.3)
	slider.set_corner_radius_all(6)
	slider.content_margin_top = 6
	slider.content_margin_bottom = 6
	t.set_stylebox("slider", "HSlider", slider)
	var grab := StyleBoxFlat.new()
	grab.bg_color = ACCENT
	grab.set_corner_radius_all(6)
	grab.content_margin_top = 6
	grab.content_margin_bottom = 6
	t.set_stylebox("grabber_area", "HSlider", grab)
	t.set_stylebox("grabber_area_highlight", "HSlider", grab)
	_theme = t
	return t

## A row of small rounded pips (upgrade levels, ratings): `filled` of `total` lit.
static func pips(filled: int, total: int, color := ACCENT, size := 12.0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	h.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for i in total:
		var p := Panel.new()
		p.custom_minimum_size = Vector2(size, size)
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(int(size / 2.0))
		if i < filled:
			sb.bg_color = color
		else:
			sb.bg_color = Color(1, 1, 1, 0.08)
			sb.set_border_width_all(2)
			sb.border_color = Color(color, 0.55)
		p.add_theme_stylebox_override("panel", sb)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(p)
	return h

static func label(text: String, size := 22, color := TEXT, sporty := false, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", font() if sporty else plain())
	l.add_theme_constant_override("outline_size", maxi(1, size / 16))
	l.add_theme_color_override("font_outline_color", Color("060d1e99"))
	l.add_theme_color_override("font_shadow_color", Color("030918aa"))
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.horizontal_alignment = align
	return l

static func button(text: String, cb: Callable, size := 24) -> Button:
	var b := Button.new()
	b.text = text
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(func(): Sfx.play("click", -6.0); cb.call())
	b.focus_entered.connect(func(): Sfx.play("move", -12.0))
	b.mouse_entered.connect(func(): if not b.disabled: b.grab_focus())
	return b

static func panel() -> PanelContainer:
	return PanelContainer.new()
