## Protobuf v1 subset used by CAMP-Z. Game payload bytes are opaque to the relay.
extends RefCounted

const VERSION := 1
const HELLO := 2
const WELCOME := 3
const CREATE := 4
const CREATED := 5
const JOIN := 6
const JOINED := 7
const LEAVE := 8
const CLOSED := 9
const LIST := 10
const ROOM_LIST := 11
const PLAYER_JOINED := 12
const PLAYER_LEFT := 13
const RELAY := 14
const PING := 15
const PONG := 16
const ERROR := 17
const START := 18
const HOST_CHANGED := 19
const OTHERS := 2
const DIRECT := 3

static func frame(kind: int, body := PackedByteArray()) -> PackedByteArray:
	var result := number(1, VERSION)
	result.append_array(blob(kind, body))
	return result

static func varint(value: int) -> PackedByteArray:
	var result := PackedByteArray()
	while value > 127:
		result.append((value & 127) | 128)
		value >>= 7
	result.append(value)
	return result

static func number(field: int, value: int) -> PackedByteArray:
	var result := varint(field << 3)
	result.append_array(varint(value))
	return result

static func blob(field: int, value: PackedByteArray) -> PackedByteArray:
	var result := varint((field << 3) | 2)
	result.append_array(varint(value.size()))
	result.append_array(value)
	return result

static func string(field: int, value: String) -> PackedByteArray:
	return blob(field, value.to_utf8_buffer())

static func read_varint(data: PackedByteArray, offset: int) -> Vector2i:
	var value := 0
	for shift in range(0, 35, 7):
		if offset >= data.size():
			break
		var byte := data[offset]
		offset += 1
		if shift == 28 and byte > 7:
			break
		value |= (byte & 127) << shift
		if byte < 128:
			return Vector2i(offset, value)
	return Vector2i(-1, 0)

static func parse(data: PackedByteArray, repeated_field := 0) -> Dictionary:
	var result := {}
	var offset := 0
	while offset < data.size():
		var tag := read_varint(data, offset)
		if tag.x < 0 or tag.y < 8:
			return {}
		var field := tag.y >> 3
		offset = tag.x
		match tag.y & 7:
			0:
				var value := read_varint(data, offset)
				if value.x < 0:
					return {}
				result[field] = value.y
				offset = value.x
			2:
				var size := read_varint(data, offset)
				if size.x < 0 or size.y > data.size() - size.x:
					return {}
				var value := data.slice(size.x, size.x + size.y)
				if field == repeated_field:
					if not result.has(field):
						result[field] = []
					result[field].append(value)
				else:
					result[field] = value
				offset = size.x + size.y
			_:
				return {}
	return result

static func bytes(fields: Dictionary, field: int) -> PackedByteArray:
	var value: Variant = fields.get(field)
	return value if value is PackedByteArray else PackedByteArray()

static func text(fields: Dictionary, field: int) -> String:
	return bytes(fields, field).get_string_from_utf8()
