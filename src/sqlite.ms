// ms: allow_effect ffi

// SQLite database connections, transactions, migrations, and WAL checkpoints.
import (
	CInt from "@std/c.ms",
	Library from "@std/c/dl.ms",

	RawHandle, SQLITE_CHECKPOINT_FULL, SQLITE_CHECKPOINT_PASSIVE,
	SQLITE_CHECKPOINT_RESTART, SQLITE_CHECKPOINT_TRUNCATE, SQLITE_DONE, SQLITE_OK,
	SQLITE_OPEN_CREATE, SQLITE_OPEN_FULLMUTEX, SQLITE_OPEN_READONLY,
	SQLITE_OPEN_READWRITE, SQLITE_OPEN_URI, SQLITE_ROW, SqliteApi,
	load_sqlite from "./ffi.ms",
	Statement, bind_named_values, bind_positional, collect_rows,
	make_statement from "./stmt.ms",
	Row, Rows, Value from "./value.ms",
)

// Access mode for opening a SQLite database.
export enum OpenMode {
	ReadWriteCreate
	ReadWrite
	ReadOnly
}

// Lock acquisition behavior for `Database.transaction`.
export enum TransactionMode {
	Deferred
	Immediate
	Exclusive
}

// Checkpoint strength for `Database.checkpoint`.
export enum CheckpointMode {
	Passive
	Full
	Restart
	Truncate
}

// Frame counts reported by `Database.checkpoint`.
export type CheckpointResult {
	log_frames, checkpointed_frames Int
}

// Options for `open` and `open_memory`. Defaults are tuned for production use: foreign
// keys enabled, a 5-second busy timeout, and WAL mode on writable file databases.
export type OpenOptions {
	mode OpenMode = OpenMode.ReadWriteCreate
	// Enables WAL journal mode and `synchronous = NORMAL` on writable file databases.
	wal Bool = true
	// Enables `PRAGMA foreign_keys = ON`.
	foreign_keys Bool = true
	// Busy timeout in milliseconds; 0 disables retrying on lock contention.
	busy_timeout_ms Int = 5000
	// Allows SQLite URI filenames (`file:...`).
	uri Bool = false
	// Custom path to `libsqlite3`. Leave `null` to auto-load the system library, or
	// pass
	// `""` to resolve symbols from the running program (statically linked apps).
	library_path String?
}

// RAII wrapper for a transient prepared statement used inside one-shot Database calls.
type ScopedStmt {
	api SqliteApi
	raw RawHandle
}

fn move ScopedStmt.close() Void! {
	self.api.finalize_stmt(self.raw)
}

// RAII rollback guard for `Database.transaction`.
type TxGuard {
	api SqliteApi
	db RawHandle
	active Bool
}

fn move TxGuard.close() Void! {
	if self.active and not self.api.autocommit(self.db) {
		void self.api.exec_raw(self.db, "ROLLBACK")
	}
}

// RAII rollback guard for `Database.savepoint`.
type SavepointGuard {
	api SqliteApi
	db RawHandle
	quoted String
	active Bool
}

fn move SavepointGuard.close() Void! {
	if self.active {
		void self.api.exec_raw(self.db, f"ROLLBACK TO SAVEPOINT {self.quoted}")
		void self.api.exec_raw(self.db, f"RELEASE SAVEPOINT {self.quoted}")
	}
}

// An open SQLite database connection. Single-owner; closes automatically at scope end.
export opaque type Database {
	lib Library
	api SqliteApi
	db RawHandle
	resolved_path String?
}

fn open_flags(options &OpenOptions) CInt {
	base := match options.mode {
		OpenMode.ReadWriteCreate => SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
		OpenMode.ReadWrite => SQLITE_OPEN_READWRITE
		OpenMode.ReadOnly => SQLITE_OPEN_READONLY
	}

	with_uri := if options.uri { base | SQLITE_OPEN_URI } else { base }
	return with_uri | SQLITE_OPEN_FULLMUTEX
}

fn is_file_database(path &String) Bool {
	if path.is_empty() or path == ":memory:" { return false }
	if path.contains("mode=memory") { return false }

	return true
}

fn apply_pragmas(
	api &SqliteApi, db RawHandle, path &String, options &OpenOptions
) Void! {
	if options.busy_timeout_ms > 0 {
		rc := api.set_busy_timeout(db, options.busy_timeout_ms.to_int32_wrapping())
		if rc != SQLITE_OK { return error(api.db_error(db, rc)) }
	}

	if options.foreign_keys {
		api.exec_raw(db, "PRAGMA foreign_keys = ON")?
	}
	if options.wal and options.mode != OpenMode.ReadOnly and is_file_database(path) {
		api.exec_raw(db, "PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL")?
	}
}

// Opens a SQLite database at `path` (or `":memory:"` for an in-memory database).
export fn open(path &String, options OpenOptions = OpenOptions()) Database! {
	loaded := load_sqlite(options.library_path)?
	handle := loaded.api.open_db(path, open_flags(options))?
	db := Database(
		lib: loaded.lib, api: loaded.api, db: handle,
		resolved_path: loaded.resolved_path
	)
	apply_pragmas(db.api, handle, path, options)?
	return ok(db)
}

// Opens a fresh in-memory SQLite database.
export fn open_memory(options OpenOptions = OpenOptions()) Database! {
	return open(":memory:", options)
}

// The runtime SQLite library version string, such as `"3.45.1"`.
fn Database.version() String {
	return self.api.version_text()
}

// Prepares a reusable statement for repeated execution or row-by-row stepping.
fn Database.prepare(sql &String) Statement! {
	return make_statement(self.resolved_path, self.api, self.db, sql)
}

// Executes a single SQL statement with positional parameters and returns rows changed.
fn Database.execute(sql &String, params &List[Value] = []) Int! {
	raw := self.api.prepare_stmt(self.db, sql)?
	stmt := ScopedStmt(self.api, raw)
	bind_positional(self.api, self.db, stmt.raw, params)?

	rc := self.api.step_stmt(stmt.raw)
	if rc != SQLITE_DONE and rc != SQLITE_ROW {
		return error(self.api.db_error(self.db, rc))
	}

	return ok(self.api.last_changes(self.db))
}

// Executes a single SQL statement with named parameters and returns rows changed.
fn Database.execute_named(sql &String, params &Map[String, Value]) Int! {
	raw := self.api.prepare_stmt(self.db, sql)?
	stmt := ScopedStmt(self.api, raw)
	bind_named_values(self.api, self.db, stmt.raw, params)?

	rc := self.api.step_stmt(stmt.raw)
	if rc != SQLITE_DONE and rc != SQLITE_ROW {
		return error(self.api.db_error(self.db, rc))
	}

	return ok(self.api.last_changes(self.db))
}

// Executes a multi-statement SQL script (useful for DDL and pragmas).
fn Database.exec_script(sql &String) Void! {
	return self.api.exec_raw(self.db, sql)
}

// Runs a query with positional parameters and returns all rows.
fn Database.query(sql &String, params &List[Value] = []) Rows! {
	raw := self.api.prepare_stmt(self.db, sql)?
	stmt := ScopedStmt(self.api, raw)
	bind_positional(self.api, self.db, stmt.raw, params)?
	return collect_rows(self.api, self.db, stmt.raw)
}

// Runs a query with named parameters and returns all rows.
fn Database.query_named(sql &String, params &Map[String, Value]) Rows! {
	raw := self.api.prepare_stmt(self.db, sql)?
	stmt := ScopedStmt(self.api, raw)
	bind_named_values(self.api, self.db, stmt.raw, params)?
	return collect_rows(self.api, self.db, stmt.raw)
}

// Runs a query with positional parameters and returns the single row
// (`ENOROWS`/`ETOOMANY`).
fn Database.query_one(sql &String, params &List[Value] = []) Row! {
	return self.query(sql, params)?.one()
}

// Runs a query with named parameters and returns the single row
// (`ENOROWS`/`ETOOMANY`).
fn Database.query_one_named(sql &String, params &Map[String, Value]) Row! {
	return self.query_named(sql, params)?.one()
}

// Runs `body` inside a transaction. Commits on `Ok`; rolls back automatically on error.
fn Database.transaction[T](
	body fn(&Database) T!,
	mode TransactionMode = TransactionMode.Deferred
) T! {
	begin_sql := match mode {
		TransactionMode.Deferred => "BEGIN DEFERRED"
		TransactionMode.Immediate => "BEGIN IMMEDIATE"
		TransactionMode.Exclusive => "BEGIN EXCLUSIVE"
	}

	self.api.exec_raw(self.db, begin_sql)?

	var guard = TxGuard(self.api, self.db, true)
	result := body(self)?
	self.api.exec_raw(self.db, "COMMIT")?
	guard.active = false
	return ok(result)
}

// Runs `body` inside an `IMMEDIATE` write transaction to avoid mid-transaction lock
// upgrades.
fn Database.write_transaction[T](body fn(&Database) T!) T! {
	return self.transaction(body, mode: TransactionMode.Immediate)
}

fn quote_ident(name &String) String! {
	if name.is_empty() {
		return error(Error("sqlite: empty identifier", kind: "EINVAL"))
	}
	if name.view_bytes().index_of_byte(0) != null {
		return error(Error("sqlite: identifier contains NUL byte", kind: "EINVAL"))
	}

	escaped := name.replace("\"", "\"\"")
	return ok(f"\"{escaped}\"")
}

// Runs `body` inside a named savepoint, rolling back only that savepoint on error.
fn Database.savepoint[T](name &String, body fn(&Database) T!) T! {
	quoted := quote_ident(name)?
	self.api.exec_raw(self.db, f"SAVEPOINT {quoted}")?

	var guard = SavepointGuard(self.api, self.db, quoted, true)
	result := body(self)?
	self.api.exec_raw(self.db, f"RELEASE SAVEPOINT {guard.quoted}")?
	guard.active = false
	return ok(result)
}

// Reads `PRAGMA user_version`.
fn Database.user_version() Int! {
	row := self.query_one("PRAGMA user_version")?
	return ok(row[0].int() or 0)
}

// Sets `PRAGMA user_version`.
fn Database.set_user_version(version Int) Void! {
	if version < 0 {
		return error(Error("sqlite: user_version must be non-negative", kind: "EINVAL"))
	}
	return self.exec_script(f"PRAGMA user_version = {version}")
}

// Applies each unapplied migration script in order (1-based against `PRAGMA
// user_version`), each inside its own `IMMEDIATE` transaction. Returns the number of
// migrations applied.
fn Database.migrate(migrations &List[String]) Int! {
	var current = self.user_version()?
	var applied = 0

	for i in 0..migrations.length() {
		target := (i + 1).to_int_wrapping()
		if target <= current { continue }

		script := migrations[i].clone()

		void self.write_transaction[Void](
			db => {
				db.exec_script(script)?
				db.set_user_version(target)?
				return ok()
			}
		)?

		current = target
		applied += 1
	}

	return ok(applied)
}

// Rows inserted, updated, or deleted by the most recent statement.
fn Database.changes() Int {
	return self.api.last_changes(self.db)
}

// Total rows modified since this connection was opened.
fn Database.total_changes() Int {
	return self.api.all_changes(self.db)
}

// The rowid of the most recent successful `INSERT` on this connection.
fn Database.last_insert_rowid() Int {
	return self.api.last_rowid(self.db)
}

// Reports whether this connection is currently inside an explicit transaction.
fn Database.is_in_transaction() Bool {
	return not self.api.autocommit(self.db)
}

// Updates the busy timeout in milliseconds.
fn Database.set_busy_timeout(ms Int) Void! {
	if ms < 0 {
		return error(Error("sqlite: busy_timeout must be non-negative", kind: "EINVAL"))
	}

	rc := self.api.set_busy_timeout(self.db, ms.to_int32_wrapping())
	if rc != SQLITE_OK { return error(self.api.db_error(self.db, rc)) }
}

// Runs a WAL checkpoint on `schema` (default `"main"`).
fn Database.checkpoint(
	mode CheckpointMode = CheckpointMode.Passive, schema &String = "main"
) CheckpointResult! {
	code := match mode {
		CheckpointMode.Passive => SQLITE_CHECKPOINT_PASSIVE
		CheckpointMode.Full => SQLITE_CHECKPOINT_FULL
		CheckpointMode.Restart => SQLITE_CHECKPOINT_RESTART
		CheckpointMode.Truncate => SQLITE_CHECKPOINT_TRUNCATE
	}

	counts := self.api.wal_checkpoint(self.db, schema, code)?
	return ok(CheckpointResult(log_frames: counts[0], checkpointed_frames: counts[1]))
}

// Signals SQLite to interrupt any pending operation on this connection.
fn Database.interrupt() Void {
	self.api.interrupt_db(self.db)
}

// Closes the database connection.
fn move Database.close() Void! {
	rc := self.api.close_db(self.db)
	if rc != SQLITE_OK { return error(self.api.code_error(rc)) }
}
