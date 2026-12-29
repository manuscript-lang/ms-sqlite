// ms: allow_effect std.fs.*

import (
	Bytes from "@std/bytes.ms",
	temporary from "@std/os/fs.ms",
	path from "@std/os/path.ms",
	expect_contains, expect_equal, expect_error, expect_true from "@std/test/test.ms",

	CheckpointMode, OpenMode, OpenOptions, TransactionMode, open,
	open_memory from "@sqlite/sqlite.ms",
	Value from "@sqlite/value.ms",
)

test "open_memory runs CRUD and typed getters" {
	db := open_memory()?
	expect_true(db.version().length() > 0)?
	db.exec_script("""
		CREATE TABLE users (
			id INTEGER PRIMARY KEY AUTOINCREMENT,
			name TEXT NOT NULL,
			score REAL NOT NULL,
			active INTEGER NOT NULL,
			note TEXT,
			avatar BLOB
		);
	""")?

	avatar := Bytes([0xDE, 0xAD, 0xBE, 0xEF])
	changed := db.execute(
		"INSERT INTO users (name, score, active, note, avatar) VALUES (?, ?, ?, ?, ?)",
		[
			Value.Text("Ada"), Value.Float(98.5), Value.Int(1), Value.Null,
			Value.Blob(avatar)
		],
	)?
	expect_equal(changed, 1)?
	expect_equal(db.changes(), 1)?
	expect_equal(db.last_insert_rowid(), 1)?

	row := db.query_one(
		"SELECT id, name, score, active, note, avatar FROM users WHERE id = ?",
		[Value.Int(1)]
	)?
	expect_equal(row.int("id")?, 1)?
	expect_equal(row.text("name")?, "Ada")?
	expect_equal(row.float("score")?, 98.5)?
	expect_true(row.bool("active")?)?
	expect_true(row.text_or_null("note")? == null)?
	expect_equal(row.blob("avatar")?, Bytes([0xDE, 0xAD, 0xBE, 0xEF]))?
	expect_equal(row[1].text() or "", "Ada")?

	maps := db.query("SELECT id, name FROM users")?.maps()
	expect_equal(maps.length(), 1)?
	expect_equal(maps[0]["name"].text() or "", "Ada")?
}

test "empty text, empty blob, and UTF-8 round-trip without turning into NULL" {
	db := open_memory()?
	db.exec_script("CREATE TABLE data (t TEXT, b BLOB);")?
	void db.execute(
		"INSERT INTO data VALUES (?, ?)", [Value.Text(""), Value.Blob(Bytes())]
	)?
	void db.execute(
		"INSERT INTO data VALUES (?, ?)",
		[Value.Text("héllo 🌍 日本語"), Value.Blob(Bytes([0, 1, 0, 255]))]
	)?

	rows := db.query(
		"SELECT typeof(t) AS tt, t, typeof(b) AS bt, b FROM data ORDER BY rowid"
	)?
	expect_equal(rows.length(), 2)?
	expect_equal(rows[0].text("tt")?, "text")?
	expect_equal(rows[0].text("t")?, "")?
	expect_equal(rows[0].text("bt")?, "blob")?
	expect_equal(rows[0].blob("b")?.length(), 0)?
	expect_equal(rows[1].text("t")?, "héllo 🌍 日本語")?
	expect_equal(rows[1].blob("b")?, Bytes([0, 1, 0, 255]))?
}

test "named parameters support bare, colon, at, and dollar prefixes" {
	db := open_memory()?
	db.exec_script("CREATE TABLE kv (k TEXT PRIMARY KEY, v INTEGER);")?
	void db.execute_named(
		"INSERT INTO kv (k, v) VALUES (:k, @v)",
		{"k": Value.Text("alpha"), "@v": Value.Int(7)}
	)?

	row := db.query_one_named(
		"SELECT k, v FROM kv WHERE k = $key", {"key": Value.Text("alpha")}
	)?
	expect_equal(row.int("v")?, 7)?
}

test "prepared Statement supports reuse, row-by-row step, and safe db-first close" {
	db := open_memory()?
	db.exec_script("CREATE TABLE nums (n INTEGER);")?

	ins := db.prepare("INSERT INTO nums (n) VALUES (?)")?
	expect_equal(ins.parameter_count(), 1)?
	for i in 1..6 {
		void ins.execute([Value.Int(i)])?
	}
	ins.close()?

	sel := db.prepare("SELECT n FROM nums WHERE n >= ? ORDER BY n")?
	expect_equal(sel.column_count(), 1)?
	expect_equal(sel.column_name(0) or "", "n")?
	sel.bind([Value.Int(3)])?

	var collected = List[Int]()
	while sel.step()? {
		collected.append(sel.row()?.int("n")?)
	}
	expect_equal(collected, [3, 4, 5])?

	// Closing db before sel must stay memory-safe (sqlite3_close_v2 + per-Statement
	// Library ref).
	db.close()?
	sel.close()?
}

test "transactions commit, roll back on error, and support nested savepoints" {
	db := open_memory()?
	db.exec_script("CREATE TABLE log (msg TEXT);")?

	count := db.transaction(
		tx => {
			expect_true(tx.is_in_transaction())?
			void tx.execute("INSERT INTO log VALUES (?)", [Value.Text("kept")])?

			sp_err := expect_error(
				tx.savepoint[Void](
					"inner",
					sp => {
						void sp.execute(
							"INSERT INTO log VALUES (?)", [Value.Text("rolled-back")]
						)?
						return error(Error("abort savepoint"))
					}
				)
			)?
			expect_contains(sp_err.message, "abort savepoint")?
			return ok(tx.query_one("SELECT count(*) AS c FROM log")?.int("c")?)
		},
		mode: TransactionMode.Immediate,
	)?

	expect_equal(count, 1)?
	expect_true(not db.is_in_transaction())?

	tx_err := expect_error(
		db.write_transaction[Void](
			tx => {
				void tx.execute("INSERT INTO log VALUES (?)", [Value.Text("never")])?
				return error(Error("abort tx"))
			}
		)
	)?
	expect_contains(tx_err.message, "abort tx")?
	expect_true(not db.is_in_transaction())?
	expect_equal(db.query_one("SELECT count(*) AS c FROM log")?.int("c")?, 1)?
}

test "migrate applies scripts once and advances user_version" {
	db := open_memory()?
	migrations := [
		"CREATE TABLE items (id INTEGER PRIMARY KEY, name TEXT NOT NULL);",
		"ALTER TABLE items ADD COLUMN qty INTEGER NOT NULL DEFAULT 0;"
	]
	expect_equal(db.user_version()?, 0)?
	expect_equal(db.migrate(migrations)?, 2)?
	expect_equal(db.user_version()?, 2)?
	expect_equal(db.migrate(migrations)?, 0)?
	void db.execute(
		"INSERT INTO items (name, qty) VALUES (?, ?)",
		[Value.Text("bolt"), Value.Int(10)]
	)?
	expect_equal(db.query_one("SELECT qty FROM items")?.int("qty")?, 10)?
}

test "file-backed WAL database, checkpoint, and read-only reopen" {
	dir := temporary("ms-sqlite-")?
	db_path := path(dir.path()).join(["app.db"]).text
	writer := open(db_path)?
	journal := writer.query_one("PRAGMA journal_mode")? [0].text() or ""
	expect_equal(journal, "wal")?
	writer.exec_script("CREATE TABLE notes (id INTEGER PRIMARY KEY, body TEXT);")?
	void writer.execute(
		"INSERT INTO notes (body) VALUES (?)", [Value.Text("persisted")]
	)?

	ckpt := writer.checkpoint(mode: CheckpointMode.Truncate)?
	expect_true(ckpt.log_frames >= 0)?
	writer.close()?

	reader := open(db_path, OpenOptions(mode: OpenMode.ReadOnly))?
	expect_equal(reader.query_one("SELECT body FROM notes")?.text("body")?, "persisted")?

	ro_err := expect_error(
		reader.execute(
			"INSERT INTO notes (body) VALUES (?)", [Value.Text("fail")]
		)
	)?
	expect_equal(ro_err.kind, "EROFS")?
	reader.close()?
}

test "errors report kinds, syntax offset, and bad library path" {
	db := open_memory()?
	db.exec_script("CREATE TABLE uniq (id INTEGER PRIMARY KEY);")?
	void db.execute("INSERT INTO uniq VALUES (1)")?

	dup := expect_error(db.execute("INSERT INTO uniq VALUES (1)"))?
	expect_equal(dup.kind, "EEXIST")?

	none := expect_error(db.query_one("SELECT id FROM uniq WHERE id = 999"))?
	expect_equal(none.kind, "ENOROWS")?
	void db.execute("INSERT INTO uniq VALUES (2)")?

	many := expect_error(db.query_one("SELECT id FROM uniq"))?
	expect_equal(many.kind, "ETOOMANY")?

	syn := expect_error(db.query("SELECT FROM uniq"))?
	expect_contains(syn.message, "syntax error")?

	bad_lib := expect_error(
		open_memory(OpenOptions(library_path: "/no/such/libsqlite3.so"))
	)?
	expect_true(bad_lib.message.length() > 0)?
}
