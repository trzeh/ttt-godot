# Zamiana narysowanych linii na PNG (base64) i z powrotem.
extends RefCounted

const Protocol = preload("res://scripts/net/protocol.gd")
const SOURCE_SIZE := Vector2(915.0, 732.0)
const BRUSH_RADIUS := 1


# Rysujemy linie bezpośrednio do obrazka, bez zrzutu ekranu, więc wynik
# nie zależy od rozdzielczości okna ani od animacji popupu.
static func encode(lines: Array) -> String:
	var size := Protocol.AVATAR_SIZE
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var scale := size / SOURCE_SIZE.x
	var offset := Vector2(0.0, (size - SOURCE_SIZE.y * scale) / 2.0)

	for line in lines:
		for i in range(1, line.size()):
			var from: Vector2 = line[i - 1] * scale + offset
			var to: Vector2 = line[i] * scale + offset
			var steps := maxi(1, ceili(from.distance_to(to)))
			for step in steps + 1:
				_stamp(img, Vector2i(from.lerp(to, float(step) / steps)))

	return Marshalls.raw_to_base64(img.save_png_to_buffer())


static func decode(data: String) -> Texture2D:
	if not _is_avatar_png(data):
		return null
	var img := Image.new()
	if img.load_png_from_buffer(Marshalls.base64_to_raw(data)) != OK:
		return null
	return ImageTexture.create_from_image(img)


# Dane przychodzą od innych graczy, więc przyjmujemy tylko PNG o ustalonym
# rozmiarze (ogromny obrazek mógłby zawiesić grę).
static func _is_avatar_png(data: String) -> bool:
	if data.length() < 32 or data.length() > 60000 or data.length() % 4 != 0:
		return false
	if RegEx.create_from_string("^[A-Za-z0-9+/]+={0,2}\\z").search(data) == null:
		return false
	var header := Marshalls.base64_to_raw(data.left(32))
	# Sygnatura PNG, a po niej nagłówek IHDR o długości 13.
	if header.slice(0, 16) != PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82]):
		return false
	# Szerokość i wysokość to liczby big-endian na bajtach 16-23.
	var size := PackedByteArray([0, 0, 0, Protocol.AVATAR_SIZE])
	return header.slice(16, 20) == size and header.slice(20, 24) == size


static func _stamp(img: Image, center: Vector2i) -> void:
	for x in range(center.x - BRUSH_RADIUS, center.x + BRUSH_RADIUS + 1):
		for y in range(center.y - BRUSH_RADIUS, center.y + BRUSH_RADIUS + 1):
			if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
				img.set_pixel(x, y, Color.BLACK)
