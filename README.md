# ms-sqlite

SQLite 3 package for Manuscript.

Pure Manuscript source — loads `libsqlite3` at run time via `@std/c/dl.ms`, so the Manuscript compiler and standard library need no built-in knowledge of SQLite.

## Requirements

A `libsqlite3` shared library on the host (or pass a custom path via `OpenOptions(library_path: ...)`):

- **Linux:** `libsqlite3.so.0` or `libsqlite3.so` (e.g. `apt install libsqlite3-0`)
- **macOS:** `/usr/lib/libsqlite3.dylib` (preinstalled with macOS)
- **Windows:** `winsqlite3.dll` (preinstalled in `System32` on Windows 10/11/Server) or `sqlite3.dll`

Passing `OpenOptions(library_path: "")` resolves SQLite symbols from the running executable instead (`open_program()`), for applications that statically link `libsqlite3`.

## Install

Add `ms-sqlite` to a Manuscript project with `ms add` (`--allow` accepts the package's `ffi` effect):

```sh
ms add https://github.com/manuscript-lang/ms-sqlite.git --sha <40-character commit> --as @sqlite --allow
```

This adds to `ms.toml`:

```toml
[dependencies]
"@sqlite" = { url = "https://github.com/manuscript-lang/ms-sqlite.git", sha = "<40-character commit>" }

[effects]
"@sqlite" = ["ffi"]
```

## Quick start

```manuscript
import (
	open, open_memory from "@sqlite/sqlite.ms",
	Value from "@sqlite/value.ms",
)

fn main() Void! {
	db := open_memory()?
	db.exec_script("""
		CREATE TABLE users (
			id INTEGER PRIMARY KEY AUTOINCREMENT,
			name TEXT NOT NULL,
			score REAL NOT NULL
		);
	""")?

	void db.execute(
		"INSERT INTO users (name, score) VALUES (?, ?)",
		[Value.Text("Ada"), Value.Float(98.5)],
	)?

	row := db.query_one("SELECT id, name, score FROM users WHERE id = ?", [Value.Int(1)])?
	print(f"{row.text("name")?}: {row.float("score")?}")
	db.close()?
	return ok()
}
```

## Defaults and API

`open(path)` configures sensible defaults automatically:

- `PRAGMA foreign_keys = ON`
- `PRAGMA busy_timeout = 5000`
- `PRAGMA journal_mode = WAL` and `PRAGMA synchronous = NORMAL` on writable file databases
- Extended SQLite error codes mapped to Manuscript `Error.kind` (`EEXIST`, `EINVAL`, `EBUSY`, `EROFS`, `EACCES`, `ENOENT`, `ENOSPC`, `EBADMSG`, `ENOROWS`, `ETOOMANY`)

Override any default with `OpenOptions`:

```manuscript
db := open("app.db", OpenOptions(
	mode: OpenMode.ReadOnly,
	wal: false,
	busy_timeout_ms: 1000,
))?
```

### Transactions, savepoints, and migrations

```manuscript
// Automatic COMMIT on Ok, automatic ROLLBACK on error.
void db.write_transaction[Void](tx => {
	void tx.execute("INSERT INTO accounts (id, balance) VALUES (?, ?)", [Value.Int(1), Value.Int(100)])?
	return ok()
})?

// Schema migrations tracked with PRAGMA user_version (1-based).
applied := db.migrate([
	"CREATE TABLE items (id INTEGER PRIMARY KEY, name TEXT NOT NULL);",
	"ALTER TABLE items ADD COLUMN qty INTEGER NOT NULL DEFAULT 0;",
])?
```

### Prepared statements

Use `db.prepare(sql)` to lift the hood for repeated execution or streaming row-by-row reads:

```manuscript
stmt := db.prepare("SELECT id, name FROM users WHERE score >= ? ORDER BY id")?
stmt.bind([Value.Float(90.0)])?
while stmt.step()? {
	row := stmt.row()?
	print(row.text("name")?)
}
stmt.close()?
```

## Tests

```sh
ms check --deny-warnings
ms test
MS=ms bash tests/consumer/run.sh
```
