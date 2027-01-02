extends SceneTree
## Lays every file of a finished program's pack open for check.py: godot --headless -s setup/check_pack.gd -- PACK.pck FOLDER. Compressed scripts are unpacked, and the names in them, which Godot stores turned over, are written plain.


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var pack := PCKReaderPlain.new()
	var many := pack.lay_open(args[0], args[1])
	print("LAID OPEN %d" % many)
	quit(0 if many > 0 else 1)


class PCKReaderPlain:
	## The list of files of a pack (form 2 to 4 of Godot), and each of them into a folder.
	func lay_open(from: String, to: String) -> int:
		var f := FileAccess.open(from, FileAccess.READ)
		if f == null or f.get_32() != 0x43504447:
			return 0
		var form := f.get_32()
		for i in 3:
			f.get_32()
		var flags := f.get_32()
		var base := f.get_64()
		if form >= 3:
			f.seek(f.get_64())
		else:
			f.seek(f.get_position() + 64)
		var rows := []
		for i in f.get_32():
			var path := f.get_buffer(f.get_32()).get_string_from_utf8()
			var at := f.get_64()
			var size := f.get_64()
			f.get_buffer(16)
			f.get_32()
			rows.append([path, at + (base if flags & 2 or form >= 3 else 0), size])
		for r in rows:
			f.seek(r[1])
			var b := f.get_buffer(r[2])
			if b.slice(0, 4).get_string_from_ascii() == "GDSC":
				var size := b.decode_u32(8)
				b = b.slice(12).decompress(size, FileAccess.COMPRESSION_ZSTD) if size else b.slice(12)
				var plain := b.duplicate()
				for i in plain.size():
					plain[i] = plain[i] ^ 0xb6
				b.append_array(plain)
			var out := to.path_join(r[0].trim_prefix("res://"))
			DirAccess.make_dir_recursive_absolute(out.get_base_dir())
			FileAccess.open(out, FileAccess.WRITE).store_buffer(b)
		return rows.size()
