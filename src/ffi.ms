// ms: allow_effect ffi

// Dynamic loader and C ABI bindings for libsqlite3 via `@std/c/dl.ms`.
import (
	Bytes from "@std/bytes.ms",
	CChar, CFn, CInt, CIntPtr, ConstPtr, Ptr, bytes_ptr, c_str,
	pointer_to from "@std/c.ms",
	Library, open_library, open_program from "@std/c/dl.ms",
	Os, os from "@std/os/system.ms",
)

// ms: allow MSL143 fetched packages cannot declare extern types for opaque C handles
export type RawHandle = Ptr[Void]

export SQLITE_OK CInt := 0
export SQLITE_ROW CInt := 100
export SQLITE_DONE CInt := 101
export SQLITE_OPEN_READONLY CInt := 1
export SQLITE_OPEN_READWRITE CInt := 2
export SQLITE_OPEN_CREATE CInt := 4
export SQLITE_OPEN_URI CInt := 64
export SQLITE_OPEN_FULLMUTEX CInt := 65536
export SQLITE_INTEGER CInt := 1
export SQLITE_FLOAT CInt := 2
export SQLITE_TEXT CInt := 3
export SQLITE_BLOB CInt := 4
export SQLITE_NULL CInt := 5
// SQLITE_TRANSIENT tells SQLite to copy bound text/blob bytes immediately.
SQLITE_TRANSIENT CIntPtr := -1
export SQLITE_CHECKPOINT_PASSIVE CInt := 0
export SQLITE_CHECKPOINT_FULL CInt := 1
export SQLITE_CHECKPOINT_RESTART CInt := 2
export SQLITE_CHECKPOINT_TRUNCATE CInt := 3
PRIMARY_ERROR_KINDS Map[Int, String] := {
	3: "EACCES", 5: "EBUSY", 6: "EBUSY", 8: "EROFS", 9: "ECANCELED", 10: "EIO",
	11: "EBADMSG", 12: "ENOENT", 13: "ENOSPC", 14: "ENOENT", 18: "EINVAL", 19: "EINVAL",
	20: "EINVAL", 21: "EINVAL", 23: "EACCES", 25: "EINVAL", 26: "EBADMSG"
}

type FnLibVersion = fn() ConstPtr[CChar]
type FnOpenV2 = fn(ConstPtr[CChar], Ptr[RawHandle?], CInt, ConstPtr[CChar]?) CInt
type FnCloseV2 = fn(RawHandle) CInt
type FnFree = fn(Ptr[CChar]) Void
type FnErrMsg = fn(RawHandle) ConstPtr[CChar]
type FnErrStr = fn(CInt) ConstPtr[CChar]
type FnExtendedErrCode = fn(RawHandle) CInt
type FnExtendedResultCodes = fn(RawHandle, CInt) CInt
type FnErrorOffset = fn(RawHandle) CInt
type FnBusyTimeout = fn(RawHandle, CInt) CInt
type FnExec = fn(
	RawHandle, ConstPtr[CChar], RawHandle?, RawHandle?, Ptr[Ptr[CChar]?]
) CInt
type FnPrepareV2 = fn(
	RawHandle, ConstPtr[CChar], CInt, Ptr[RawHandle?], RawHandle?
) CInt
type FnFinalize = fn(RawHandle) CInt
type FnStep = fn(RawHandle) CInt
type FnReset = fn(RawHandle) CInt
type FnClearBindings = fn(RawHandle) CInt
type FnBindNull = fn(RawHandle, CInt) CInt
type FnBindInt64 = fn(RawHandle, CInt, Int64) CInt
type FnBindDouble = fn(RawHandle, CInt, Float64) CInt
type FnBindBytes = fn(RawHandle, CInt, ConstPtr[UInt8], CInt, CIntPtr) CInt
type FnBindParamCount = fn(RawHandle) CInt
type FnBindParamIndex = fn(RawHandle, ConstPtr[CChar]) CInt
type FnColumnCount = fn(RawHandle) CInt
type FnColumnName = fn(RawHandle, CInt) ConstPtr[CChar]?
type FnColumnType = fn(RawHandle, CInt) CInt
type FnColumnInt64 = fn(RawHandle, CInt) Int64
type FnColumnDouble = fn(RawHandle, CInt) Float64
type FnColumnBytesPtr = fn(RawHandle, CInt) ConstPtr[UInt8]?
type FnColumnBytes = fn(RawHandle, CInt) CInt
type FnChanges = fn(RawHandle) CInt
type FnTotalChanges = fn(RawHandle) CInt
type FnLastInsertRowId = fn(RawHandle) Int64
type FnGetAutocommit = fn(RawHandle) CInt
type FnInterrupt = fn(RawHandle) Void
type FnWalCheckpointV2 = fn(RawHandle, ConstPtr[CChar], CInt, Ptr[CInt], Ptr[CInt]) CInt

export opaque type ErrorOffsetFn {
	call CFn[FnErrorOffset]
}

export opaque type CoreFns {
	libversion CFn[FnLibVersion]
	open_v2 CFn[FnOpenV2]
	close_v2 CFn[FnCloseV2]
	free CFn[FnFree]
	errmsg CFn[FnErrMsg]
	errstr CFn[FnErrStr]
	extended_errcode CFn[FnExtendedErrCode]
	extended_result_codes CFn[FnExtendedResultCodes]
	error_offset ErrorOffsetFn?
}

export opaque type ConnFns {
	busy_timeout CFn[FnBusyTimeout]
	exec CFn[FnExec]
	changes CFn[FnChanges]
	total_changes CFn[FnTotalChanges]
	last_insert_rowid CFn[FnLastInsertRowId]
	get_autocommit CFn[FnGetAutocommit]
	interrupt CFn[FnInterrupt]
	wal_checkpoint_v2 CFn[FnWalCheckpointV2]
}

export opaque type StmtFns {
	prepare_v2 CFn[FnPrepareV2]
	finalize CFn[FnFinalize]
	step CFn[FnStep]
	reset CFn[FnReset]
	clear_bindings CFn[FnClearBindings]
}

export opaque type BindFns {
	null_val CFn[FnBindNull]
	int64 CFn[FnBindInt64]
	double CFn[FnBindDouble]
	text CFn[FnBindBytes]
	blob CFn[FnBindBytes]
	param_count CFn[FnBindParamCount]
	param_index CFn[FnBindParamIndex]
}

export opaque type ColFns {
	count CFn[FnColumnCount]
	name CFn[FnColumnName]
	kind CFn[FnColumnType]
	int64 CFn[FnColumnInt64]
	double CFn[FnColumnDouble]
	text CFn[FnColumnBytesPtr]
	blob CFn[FnColumnBytesPtr]
	bytes CFn[FnColumnBytes]
}

// Function table resolved from a loaded `libsqlite3` shared library.
export opaque type SqliteApi {
	core CoreFns
	conn ConnFns
	stmt StmtFns
	bind BindFns
	col ColFns
}

// A loaded SQLite shared library together with its resolved function table and origin
// path (`null` when loaded from the running program).
export type LoadedSqlite {
	lib Library
	api SqliteApi
	resolved_path String?
}

fn SqliteApi.version_text() String {
	f := self.core.libversion
	return f().decode_utf8() or ""
}

fn SqliteApi.open_db(path &String, flags CInt) RawHandle! {
	cpath := c_str(path)?
	var out RawHandle? = null
	f := self.core.open_v2
	rc := f(cpath.pointer(), pointer_to(out), flags, null)
	handle := out

	if rc != SQLITE_OK {
		if handle != null {
			err := self.db_error(handle, rc)
			void self.close_db(handle)
			return error(err)
		}

		return error(self.code_error(rc))
	}

	if handle == null {
		return error(Error("sqlite: open returned null handle"))
	}

	ext := self.core.extended_result_codes
	void ext(handle, 1)
	return ok(handle)
}

fn SqliteApi.close_db(db RawHandle) CInt {
	f := self.core.close_v2
	return f(db)
}

fn SqliteApi.set_busy_timeout(db RawHandle, ms CInt) CInt {
	f := self.conn.busy_timeout
	return f(db, ms)
}

fn SqliteApi.prepare_stmt(db RawHandle, sql &String) RawHandle! {
	csql := c_str(sql)?
	var out RawHandle? = null
	nbyte := csql.length().to_int_wrapping().to_int32_wrapping() + 1
	f := self.stmt.prepare_v2
	rc := f(db, csql.pointer(), nbyte, pointer_to(out), null)
	if rc != SQLITE_OK { return error(self.db_error(db, rc)) }

	raw := out
	if raw == null {
		return error(Error("sqlite: empty SQL statement", kind: "EINVAL"))
	}

	return ok(raw)
}

fn SqliteApi.finalize_stmt(stmt RawHandle) Void {
	f := self.stmt.finalize
	void f(stmt)
}

fn SqliteApi.step_stmt(stmt RawHandle) CInt {
	f := self.stmt.step
	return f(stmt)
}

fn SqliteApi.reset_stmt(stmt RawHandle) CInt {
	f := self.stmt.reset
	return f(stmt)
}

fn SqliteApi.clear_stmt_bindings(stmt RawHandle) CInt {
	f := self.stmt.clear_bindings
	return f(stmt)
}

fn SqliteApi.bind_null_at(stmt RawHandle, index CInt) CInt {
	f := self.bind.null_val
	return f(stmt, index)
}

fn SqliteApi.bind_int64_at(stmt RawHandle, index CInt, value Int64) CInt {
	f := self.bind.int64
	return f(stmt, index, value)
}

fn SqliteApi.bind_double_at(stmt RawHandle, index CInt, value Float64) CInt {
	f := self.bind.double
	return f(stmt, index, value)
}

fn SqliteApi.bind_text_at(stmt RawHandle, index CInt, text &String) CInt {
	raw := text.view_bytes()
	f := self.bind.text

	if raw.is_empty() {
		sentinel := Bytes([0])
		return f(stmt, index, bytes_ptr(sentinel), 0, SQLITE_TRANSIENT)
	}

	return f(
		stmt, index, bytes_ptr(raw), raw.length().to_int_wrapping().to_int32_wrapping(),
		SQLITE_TRANSIENT
	)
}

fn SqliteApi.bind_blob_at(stmt RawHandle, index CInt, data &Bytes) CInt {
	f := self.bind.blob

	if data.is_empty() {
		sentinel := Bytes([0])
		return f(stmt, index, bytes_ptr(sentinel), 0, SQLITE_TRANSIENT)
	}

	return f(
		stmt, index, bytes_ptr(data),
		data.length().to_int_wrapping().to_int32_wrapping(), SQLITE_TRANSIENT
	)
}

fn SqliteApi.param_count(stmt RawHandle) CInt {
	f := self.bind.param_count
	return f(stmt)
}

fn SqliteApi.param_index(stmt RawHandle, name &String) CInt! {
	cname := c_str(name)?
	f := self.bind.param_index
	return ok(f(stmt, cname.pointer()))
}

fn SqliteApi.col_count(stmt RawHandle) CInt {
	f := self.col.count
	return f(stmt)
}

fn SqliteApi.col_name(stmt RawHandle, index CInt) String {
	f := self.col.name
	ptr := f(stmt, index)
	if ptr == null { return "" }

	return ptr.decode_utf8() or ""
}

fn SqliteApi.col_type(stmt RawHandle, index CInt) CInt {
	f := self.col.kind
	return f(stmt, index)
}

fn SqliteApi.col_int64(stmt RawHandle, index CInt) Int64 {
	f := self.col.int64
	return f(stmt, index)
}

fn SqliteApi.col_double(stmt RawHandle, index CInt) Float64 {
	f := self.col.double
	return f(stmt, index)
}

fn SqliteApi.col_text_bytes(stmt RawHandle, index CInt) Bytes {
	bytes_fn := self.col.bytes
	nbytes := bytes_fn(stmt, index)
	if nbytes <= 0 { return Bytes() }

	text_fn := self.col.text
	ptr := text_fn(stmt, index)
	if ptr == null { return Bytes() }

	return Bytes(ptr.copy(nbytes.to_int().to_uint64() or 0))
}

fn SqliteApi.col_blob_bytes(stmt RawHandle, index CInt) Bytes {
	bytes_fn := self.col.bytes
	nbytes := bytes_fn(stmt, index)
	if nbytes <= 0 { return Bytes() }

	blob_fn := self.col.blob
	ptr := blob_fn(stmt, index)
	if ptr == null { return Bytes() }

	return Bytes(ptr.copy(nbytes.to_int().to_uint64() or 0))
}

fn SqliteApi.last_changes(db RawHandle) Int {
	f := self.conn.changes
	return f(db).to_int()
}

fn SqliteApi.all_changes(db RawHandle) Int {
	f := self.conn.total_changes
	return f(db).to_int()
}

fn SqliteApi.last_rowid(db RawHandle) Int {
	f := self.conn.last_insert_rowid
	return f(db)
}

fn SqliteApi.autocommit(db RawHandle) Bool {
	f := self.conn.get_autocommit
	return f(db) != 0
}

fn SqliteApi.interrupt_db(db RawHandle) Void {
	f := self.conn.interrupt
	f(db)
}

fn SqliteApi.wal_checkpoint(db RawHandle, schema &String, mode CInt) List[Int]! {
	cschema := c_str(schema)?
	var log_frames CInt = 0
	var ckpt_frames CInt = 0
	f := self.conn.wal_checkpoint_v2
	rc := f(
		db, cschema.pointer(), mode, pointer_to(log_frames), pointer_to(ckpt_frames)
	)
	if rc != SQLITE_OK { return error(self.db_error(db, rc)) }

	return ok([log_frames.to_int(), ckpt_frames.to_int()])
}

fn SqliteApi.read_error_offset(db RawHandle) Int {
	holder := self.core.error_offset
	if holder == null { return -1 }

	f := holder.call
	return f(db).to_int()
}

// Builds a Manuscript `Error` from a SQLite connection handle and result code.
fn SqliteApi.db_error(db RawHandle, code CInt) Error {
	msg_fn := self.core.errmsg
	ext_fn := self.core.extended_errcode
	raw := msg_fn(db).decode_utf8() or "sqlite3 error"
	ext := ext_fn(db)
	final_code := if ext != 0 { ext } else { code }
	offset := self.read_error_offset(db)
	msg := if offset >= 0 { f"{raw} (at byte offset {offset})" } else { raw }
	return Error(msg, kind: sqlite_error_kind(final_code))
}

// Builds a Manuscript `Error` when no database handle is available.
fn SqliteApi.code_error(code CInt) Error {
	str_fn := self.core.errstr
	raw := str_fn(code).decode_utf8() or f"sqlite3 error {code}"
	return Error(raw, kind: sqlite_error_kind(code))
}

// Executes a SQL script with `sqlite3_exec`, freeing any SQLite-allocated error
// message.
fn SqliteApi.exec_raw(db RawHandle, sql &String) Void! {
	csql := c_str(sql)?
	var out_err Ptr[CChar]? = null
	exec_fn := self.conn.exec
	free_fn := self.core.free
	rc := exec_fn(db, csql.pointer(), null, null, pointer_to(out_err))
	errmsg := out_err

	if rc == SQLITE_OK {
		if errmsg != null { free_fn(errmsg) }
		return ok()
	}

	var msg = ""

	if errmsg != null {
		msg = errmsg.as_const().decode_utf8() or ""
		free_fn(errmsg)
	}

	if msg.is_empty() { return error(self.db_error(db, rc)) }

	ext_fn := self.core.extended_errcode
	ext := ext_fn(db)
	final_code := if ext != 0 { ext } else { rc }
	offset := self.read_error_offset(db)
	full := if offset >= 0 { f"{msg} (at byte offset {offset})" } else { msg }
	return error(Error(full, kind: sqlite_error_kind(final_code)))
}

fn default_library_names() List[String] {
	return match os() {
		Os.Linux => ["libsqlite3.so.0", "libsqlite3.so"]
		Os.Macos => ["libsqlite3.dylib", "/usr/lib/libsqlite3.dylib"]
		Os.Windows => ["sqlite3.dll", "winsqlite3.dll"]
		Os.Other => ["libsqlite3.so.0", "libsqlite3.so"]
	}
}

fn resolve_error_offset(lib &Library) ErrorOffsetFn? {
	if f := lib.symbol[FnErrorOffset]("sqlite3_error_offset") {
		return ErrorOffsetFn(call: f)
	}
	return null
}

fn resolve_core(lib &Library) CoreFns! {
	return ok(CoreFns(
		libversion: lib.symbol[FnLibVersion]("sqlite3_libversion")?,
		open_v2: lib.symbol[FnOpenV2]("sqlite3_open_v2")?,
		close_v2: lib.symbol[FnCloseV2]("sqlite3_close_v2")?,
		free: lib.symbol[FnFree]("sqlite3_free")?,
		errmsg: lib.symbol[FnErrMsg]("sqlite3_errmsg")?,
		errstr: lib.symbol[FnErrStr]("sqlite3_errstr")?,
		extended_errcode: lib.symbol[FnExtendedErrCode](
			"sqlite3_extended_errcode"
		)?,
		extended_result_codes: lib.symbol[FnExtendedResultCodes](
			"sqlite3_extended_result_codes"
		)?,
		error_offset: resolve_error_offset(lib),
	))
}

fn resolve_conn(lib &Library) ConnFns! {
	return ok(ConnFns(
		busy_timeout: lib.symbol[FnBusyTimeout]("sqlite3_busy_timeout")?,
		exec: lib.symbol[FnExec]("sqlite3_exec")?,
		changes: lib.symbol[FnChanges]("sqlite3_changes")?,
		total_changes: lib.symbol[FnTotalChanges]("sqlite3_total_changes")?,
		last_insert_rowid: lib.symbol[FnLastInsertRowId]("sqlite3_last_insert_rowid")?,
		get_autocommit: lib.symbol[FnGetAutocommit]("sqlite3_get_autocommit")?,
		interrupt: lib.symbol[FnInterrupt]("sqlite3_interrupt")?,
		wal_checkpoint_v2: lib.symbol[FnWalCheckpointV2]("sqlite3_wal_checkpoint_v2")?
	))
}

fn resolve_stmt(lib &Library) StmtFns! {
	return ok(StmtFns(
		prepare_v2: lib.symbol[FnPrepareV2]("sqlite3_prepare_v2")?,
		finalize: lib.symbol[FnFinalize]("sqlite3_finalize")?,
		step: lib.symbol[FnStep]("sqlite3_step")?,
		reset: lib.symbol[FnReset]("sqlite3_reset")?,
		clear_bindings: lib.symbol[FnClearBindings]("sqlite3_clear_bindings")?
	))
}

fn resolve_bind(lib &Library) BindFns! {
	return ok(BindFns(
		null_val: lib.symbol[FnBindNull]("sqlite3_bind_null")?,
		int64: lib.symbol[FnBindInt64]("sqlite3_bind_int64")?,
		double: lib.symbol[FnBindDouble]("sqlite3_bind_double")?,
		text: lib.symbol[FnBindBytes]("sqlite3_bind_text")?,
		blob: lib.symbol[FnBindBytes]("sqlite3_bind_blob")?,
		param_count: lib.symbol[FnBindParamCount]("sqlite3_bind_parameter_count")?,
		param_index: lib.symbol[FnBindParamIndex]("sqlite3_bind_parameter_index")?
	))
}

fn resolve_col(lib &Library) ColFns! {
	return ok(ColFns(
		count: lib.symbol[FnColumnCount]("sqlite3_column_count")?,
		name: lib.symbol[FnColumnName]("sqlite3_column_name")?,
		kind: lib.symbol[FnColumnType]("sqlite3_column_type")?,
		int64: lib.symbol[FnColumnInt64]("sqlite3_column_int64")?,
		double: lib.symbol[FnColumnDouble]("sqlite3_column_double")?,
		text: lib.symbol[FnColumnBytesPtr]("sqlite3_column_text")?,
		blob: lib.symbol[FnColumnBytesPtr]("sqlite3_column_blob")?,
		bytes: lib.symbol[FnColumnBytes]("sqlite3_column_bytes")?
	))
}

fn resolve_api(lib &Library) SqliteApi! {
	return ok(SqliteApi(
		core: resolve_core(lib)?, conn: resolve_conn(lib)?, stmt: resolve_stmt(lib)?,
		bind: resolve_bind(lib)?, col: resolve_col(lib)?
	))
}

// Opens a handle to the same SQLite library (`null` opens the running program).
export fn reopen_library(resolved_path &String?) Library! {
	if resolved_path == null { return open_program() }
	return open_library(resolved_path)
}

fn try_load_program() LoadedSqlite? {
	if lib := open_program() {
		if api := resolve_api(lib) {
			return LoadedSqlite(lib: lib, api: api, resolved_path: null)
		}
	}
	return null
}

fn load_explicit(library_path &String) LoadedSqlite! {
	if library_path.is_empty() {
		lib := open_program()?
		api := resolve_api(lib)?
		return ok(LoadedSqlite(lib: lib, api: api, resolved_path: null))
	}

	lib := open_library(library_path)?
	api := resolve_api(lib)?
	return ok(LoadedSqlite(lib: lib, api: api, resolved_path: library_path.clone()))
}

// Loads `libsqlite3` according to `library_path`: `null` tries the host's default
// library names then the running program; `""` loads from the running program; any
// other string opens that exact library path.
export fn load_sqlite(library_path &String?) LoadedSqlite! {
	if library_path != null { return load_explicit(library_path) }

	candidates := default_library_names()
	var last_err = ""

	for name in candidates {
		opened := open_library(name)

		if opened.is_error() {
			last_err = opened.err().message.clone()
			continue
		}

		lib := opened?
		api := resolve_api(lib)?
		return ok(LoadedSqlite(lib: lib, api: api, resolved_path: name.clone()))
	}

	from_program := try_load_program()
	if from_program != null { return ok(from_program) }

	tried := candidates.join(", ")
	return error(Error(
		f"could not load libsqlite3 (tried {tried}; last error: {last_err}); install sqlite3 or pass OpenOptions(library_path: ...)",
		kind: "ENOENT",
	))
}

// Maps a SQLite extended or primary result code to a Manuscript `Error.kind`.
export fn sqlite_error_kind(code CInt) String {
	if code == 2067 or code == 1555 { return "EEXIST" }

	primary := code.to_int() & 255
	return PRIMARY_ERROR_KINDS.get_or(primary, "").clone()
}
