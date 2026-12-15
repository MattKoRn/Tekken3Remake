extends RefCounted
## Shared native-style add-on presentation. Fonts are the actual converted
## Tekken 3 HUD sheets, not a replacement system font. No imported asset edits.
const PANEL := Color(0.015, 0.015, 0.065, 0.88)
const CARD := Color(0.055, 0.055, 0.145, 0.92)
const ROW := Color(0.10, 0.10, 0.23, 0.94)
const EDGE := Color(0.70, 0.72, 0.80)
const SHADOW := Color(0.12, 0.13, 0.22)
const SELECT := Color(0.125, 0.25, 0.80, 0.90) # options BAR 0xFF4020
const INK := Color.WHITE
const MUTED := Color(0.76, 0.79, 0.87)
const ACCENT := Color(0.76, 0.83, 1.0)
const GOLD := Color(1.0, 0.84, 0.36)

## Native sheets contain ASCII 0x20..0x64; lowercase a-c are infinity
## glyphs. Convert ordinary labels to uppercase and replace unsupported glyphs.
static func safe_text(value: String) -> String:
	var result := ""
	var upper := value.to_upper()
	for i in upper.length():
		var code := upper.unicode_at(i)
		result += String.chr(code) if code >= 32 and code <= 96 else "?"
	return result

## Fitted pixel bounds including the final glyph's full width (not merely
## advances). Empty or tiny cells are safe. Logical pixel aspect is preserved.
static func fit_cell(count: int, advance: int, glyph: Vector2, area: Rect2, pixel: Vector2, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Rect2:
	if count <= 0 or advance <= 0 or glyph.x <= 0.0 or glyph.y <= 0.0 or pixel.x <= 0.0 or pixel.y <= 0.0 or not area.has_area():
		return Rect2(area.position, Vector2.ZERO)
	var natural := Vector2(float(count - 1) * float(advance) + glyph.x, glyph.y) * pixel
	var factor := minf(1.0, minf(area.size.x / natural.x, area.size.y / natural.y))
	var extent := natural * factor
	var left := area.position.x
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		left += (area.size.x - extent.x) * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		left += area.size.x - extent.x
	return Rect2(Vector2(left, area.position.y + (area.size.y - extent.y) * 0.5), extent)

static func draw_cell(item: CanvasItem, hud: HudData, value: String, area: Rect2, pixel: Vector2, font_index: int = 0, palette: int = 6, tint: Color = INK, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	if hud == null:
		return
	var info: HudData.FontInfo = hud.fonts.get(font_index)
	if info == null:
		return
	var shown := safe_text(value)
	var glyph := Vector2(info.width, info.height)
	var bounds := fit_cell(shown.length(), info.advance, glyph, area, pixel, align)
	if not bounds.has_area() or hud.glyphs(font_index, palette) == null:
		return
	var natural_width := float(shown.length() - 1) * float(info.advance) + glyph.x
	var scale_value := Vector2(bounds.size.x / natural_width, bounds.size.y / glyph.y)
	HudText.draw(item, hud, shown, font_index, palette, 0.0, 0.0, HudText.layout(bounds.position, bounds.position + scale_value), tint)

static func bevel(item: CanvasItem, area: Rect2, background: Color, thickness: float = 1.0, edge: Color = EDGE) -> void:
	if not area.has_area():
		return
	var line_size := minf(thickness, minf(area.size.x, area.size.y) * 0.5)
	item.draw_rect(area, background)
	item.draw_rect(Rect2(area.position, Vector2(area.size.x, line_size)), edge)
	item.draw_rect(Rect2(area.position, Vector2(line_size, area.size.y)), edge)
	item.draw_rect(Rect2(Vector2(area.position.x, area.end.y - line_size), Vector2(area.size.x, line_size)), SHADOW)
	item.draw_rect(Rect2(Vector2(area.end.x - line_size, area.position.y), Vector2(line_size, area.size.y)), SHADOW)
