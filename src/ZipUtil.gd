class_name ZipUtil
extends RefCounted
## 最小 ZIP 读写器（STORE 存储模式 + CRC32）
##
## Godot 4.8 未内置 ZIP 类，本实现自行处理 ZIP 格式：
##   - Local File Header (0x04034b50)
##   - Central Directory Header (0x02014b50)
##   - End of Central Directory (0x06054b50)
## 采用 STORE（不压缩），兼容性最好，游戏与工具都能读。

const SIG_LOCAL := 0x04034b50
const SIG_CENTRAL := 0x02014b50
const SIG_EOCD := 0x06054b50

static var _crc_table: PackedInt32Array = PackedInt32Array()


static func _ensure_table() -> void:
	if _crc_table.size() == 256:
		return
	_crc_table.resize(256)
	for i in range(256):
		var c := i
		for _j in range(8):
			if c & 1:
				c = (c >> 1) ^ 0xEDB88320
			else:
				c >>= 1
		_crc_table[i] = c


## 计算 CRC32
static func crc32(data: PackedByteArray) -> int:
	_ensure_table()
	var crc := -1
	for b in data:
		crc = (crc >> 8) ^ _crc_table[(crc ^ b) & 0xFF]
	return (crc ^ -1) & 0xFFFFFFFF


static func _u16(v: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(2)
	b[0] = v & 0xFF
	b[1] = (v >> 8) & 0xFF
	return b


static func _u32(v: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(4)
	b[0] = v & 0xFF
	b[1] = (v >> 8) & 0xFF
	b[2] = (v >> 16) & 0xFF
	b[3] = (v >> 24) & 0xFF
	return b


## 写 ZIP
## files: { "name/in/zip.txt": PackedByteArray }
static func write_zip(path: String, files: Dictionary) -> bool:
	var out := FileAccess.open(path, FileAccess.WRITE)
	if out == null:
		return false

	var central := PackedByteArray()
	var count := 0

	for name in files.keys():
		var data: PackedByteArray = files[name]
		var offset := out.get_position()
		var crc := crc32(data)
		var name_bytes := String(name).to_utf8_buffer()

		# Local file header
		out.store_buffer(_u32(SIG_LOCAL))
		out.store_buffer(_u16(20))       # version needed
		out.store_buffer(_u16(0))        # flags
		out.store_buffer(_u16(0))        # method: store
		out.store_buffer(_u16(0))        # mod time
		out.store_buffer(_u16(0))        # mod date
		out.store_buffer(_u32(crc))
		out.store_buffer(_u32(data.size()))
		out.store_buffer(_u32(data.size()))
		out.store_buffer(_u16(name_bytes.size()))
		out.store_buffer(_u16(0))        # extra len
		out.store_buffer(name_bytes)
		out.store_buffer(data)

		# Central directory entry
		central.append_array(_u32(SIG_CENTRAL))
		central.append_array(_u16(20))   # version made by
		central.append_array(_u16(20))   # version needed
		central.append_array(_u16(0))    # flags
		central.append_array(_u16(0))    # method
		central.append_array(_u16(0))    # time
		central.append_array(_u16(0))    # date
		central.append_array(_u32(crc))
		central.append_array(_u32(data.size()))
		central.append_array(_u32(data.size()))
		central.append_array(_u16(name_bytes.size()))
		central.append_array(_u16(0))    # extra
		central.append_array(_u16(0))    # comment
		central.append_array(_u16(0))    # disk start
		central.append_array(_u16(0))    # internal attrs
		central.append_array(_u32(0))    # external attrs
		central.append_array(_u32(offset))
		central.append_array(name_bytes)
		count += 1

	var cd_offset := out.get_position()
	out.store_buffer(central)
	var cd_size := central.size()

	# End of central directory
	out.store_buffer(_u32(SIG_EOCD))
	out.store_buffer(_u16(0))            # disk num
	out.store_buffer(_u16(0))            # disk with cd
	out.store_buffer(_u16(count))
	out.store_buffer(_u16(count))
	out.store_buffer(_u32(cd_size))
	out.store_buffer(_u32(cd_offset))
	out.store_buffer(_u16(0))            # comment len

	out.close()
	return true


## 读 ZIP
## 返回 { "name": PackedByteArray }，失败返回空字典
static func read_zip(path: String) -> Dictionary:
	var result := {}
	if not FileAccess.file_exists(path):
		return result
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return result
	var data := f.get_buffer(f.get_length())
	f.close()

	# 从尾部找 EOCD
	var eocd := -1
	var min_pos := maxi(0, data.size() - 65557)
	for i in range(data.size() - 22, min_pos - 1, -1):
		if _read_u32(data, i) == SIG_EOCD:
			eocd = i
			break
	if eocd < 0:
		return result

	var count := _read_u16(data, eocd + 10)
	var cd_offset := _read_u32(data, eocd + 16)

	# 遍历中央目录
	var p := cd_offset
	for _i in range(count):
		if p + 46 > data.size():
			break
		if _read_u32(data, p) != SIG_CENTRAL:
			break
		var method := _read_u16(data, p + 10)
		var comp_size := _read_u32(data, p + 20)
		var name_len := _read_u16(data, p + 28)
		var extra_len := _read_u16(data, p + 30)
		var comment_len := _read_u16(data, p + 32)
		var local_offset := _read_u32(data, p + 42)
		var name := data.slice(p + 46, p + 46 + name_len).get_string_from_utf8()

		# 跳到本地头读数据
		if local_offset + 30 <= data.size() and _read_u32(data, local_offset) == SIG_LOCAL:
			var l_name_len := _read_u16(data, local_offset + 26)
			var l_extra_len := _read_u16(data, local_offset + 28)
			var data_start := local_offset + 30 + l_name_len + l_extra_len
			var raw := data.slice(data_start, data_start + comp_size)
			if method == 0:
				result[name] = raw
			else:
				# 压缩条目：本工具只写 STORE，遇到压缩条目跳过
				push_warning("ZipUtil: 不支持压缩条目 " + name)

		p += 46 + name_len + extra_len + comment_len

	return result


static func _read_u16(d: PackedByteArray, off: int) -> int:
	if off + 1 >= d.size():
		return 0
	return d[off] | (d[off + 1] << 8)


static func _read_u32(d: PackedByteArray, off: int) -> int:
	if off + 3 >= d.size():
		return 0
	return d[off] | (d[off + 1] << 8) | (d[off + 2] << 16) | (d[off + 3] << 24)
