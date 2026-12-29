// ms: allow_effect ffi

// Prepared SQLite statements for repeated execution and streaming row-by-row reads.
import (
	CInt from "@std/c.ms",
	Library from "@std/c/dl.ms",

	RawHandle, SQLITE_BLOB, SQLITE_DONE, SQLITE_FLOAT, SQLITE_INTEGER, SQLITE_NULL,
	SQLITE_OK, SQLITE_ROW, SQLITE_TEXT, SqliteApi, reopen_library from "./ffi.ms",
	Row, Rows, Value from "./value.ms",
)

// Binds one `Value` at 1-based parameter `index`.
export fn bind_value(
	api &SqliteApi, db, stmt RawHandle, index CInt, value &Value
) Void! {
	rc := match value {
		Value.Null => api.bind_null_at(stmt, index)
		Value.Int(v) => api.bind_int64_at(stmt, index, v)
		Value.Float(v) => api.bind_double_at(stmt, index, v)
		Value.Text(v) => api.bind_text_at(stmt, index, v)
		Value.Blob(v) => api.bind_blob_at(stmt, index, v)
	}

	if rc != SQLITE_OK { return error(api.db_error(db, rc)) }
}

// Binds positional `params` (1-based) to `stmt`.
export fn bind_positional(
	api &SqliteApi, db, stmt RawHandle, params &List[Value]
) Void! {
	expected := api.param_count(stmt).to_int()
	if params.length().to_int() != expected {
		return error(Error(
			f"sqlite: expected {expected} parameters, got {params.length()}",
			kind: "EINVAL"
		))
	}

	for i in 0..params.length() {
		bind_value(
			api, db, stmt, (i + 1).to_int_wrapping().to_int32_wrapping(), params[i]
		)?
	}
}

fn find_param_index(api &SqliteApi, stmt RawHandle, name &String) CInt! {
	if name.is_empty() {
		return error(Error("sqlite: empty parameter name", kind: "EINVAL"))
	}

	first := name.view_bytes()[0]

	if first == b':' or first == b'@' or first == b'$' {
		idx := api.param_index(stmt, name)?
		if idx > 0 { return ok(idx) }

		return error(Error(f"sqlite: unknown parameter {name}", kind: "EINVAL"))
	}

	prefixes := [":", "@", "$"]

	for prefix in prefixes {
		idx := api.param_index(stmt, f"{prefix}{name}")?
		if idx > 0 { return ok(idx) }
	}

	return error(Error(f"sqlite: unknown parameter {name}", kind: "EINVAL"))
}

// Binds named `params` (accepting bare `id` or `:id` / `@id` / `$id`) to `stmt`.
export fn bind_named_values(
	api &SqliteApi, db, stmt RawHandle, params &Map[String, Value]
) Void! {
	for entry in params {
		idx := find_param_index(api, stmt, entry.key)?
		bind_value(api, db, stmt, idx, entry.value)?
	}
}

// Reads the column names of `stmt`.
export fn read_column_names(api &SqliteApi, stmt RawHandle) List[String] {
	count := api.col_count(stmt).to_int()
	if count <= 0 { return List[String]() }

	n := count.to_uint64() or 0
	var names = List[String](reserve: n)
	for i in 0..n {
		names.append(api.col_name(stmt, i.to_int_wrapping().to_int32_wrapping()))
	}
	return names
}

fn read_column_value(api &SqliteApi, stmt RawHandle, index CInt) Value! {
	kind := api.col_type(stmt, index)
	if kind == SQLITE_NULL { return ok(Value.Null) }
	if kind == SQLITE_INTEGER { return ok(Value.Int(api.col_int64(stmt, index))) }
	if kind == SQLITE_FLOAT { return ok(Value.Float(api.col_double(stmt, index))) }

	if kind == SQLITE_TEXT {
		bytes := api.col_text_bytes(stmt, index)
		if bytes.length() == 0 { return ok(Value.Text("")) }

		text := ok_or(
			bytes.decode_utf8(),
			Error("sqlite: column text is not valid UTF-8", kind: "EBADMSG")
		)?
		return ok(Value.Text(text))
	}

	if kind == SQLITE_BLOB {
		return ok(Value.Blob(api.col_blob_bytes(stmt, index)))
	}

	return ok(Value.Null)
}

// Reads the current row of a stepped `stmt`.
export fn read_current_row(api &SqliteApi, stmt RawHandle, columns &List[String]) Row! {
	var values = List[Value](reserve: columns.length())
	for i in 0..columns.length() {
		values.append(
			read_column_value(
				api, stmt, i.to_int_wrapping().to_int32_wrapping()
			)?
		)
	}
	return ok(Row(columns: columns.clone(), values: values))
}

// Steps `stmt` until completion and returns all rows.
export fn collect_rows(api &SqliteApi, db, stmt RawHandle) Rows! {
	columns := read_column_names(api, stmt)
	var rows = List[Row]()

	while true {
		rc := api.step_stmt(stmt)

		if rc == SQLITE_ROW {
			rows.append(read_current_row(api, stmt, columns)?)
		} else if rc == SQLITE_DONE {
			return ok(Rows(columns: columns, rows: rows))
		} else {
			return error(api.db_error(db, rc))
		}
	}
}

// A prepared SQLite statement. Single-owner; finalizes automatically when closed or
// dropped.
export opaque type Statement {
	lib Library
	api SqliteApi
	db RawHandle
	stmt RawHandle
	columns List[String]
}

// Creates an owned `Statement` holding its own shared-library reference.
export fn make_statement(
	resolved_path &String?, api SqliteApi, db RawHandle, sql &String
) Statement! {
	lib := reopen_library(resolved_path)?
	raw := api.prepare_stmt(db, sql)?
	columns := read_column_names(api, raw)
	return ok(Statement(lib: lib, api: api, db: db, stmt: raw, columns: columns))
}

// The number of bind parameters in this statement.
fn Statement.parameter_count() UInt {
	return self.api.param_count(self.stmt).to_int().to_uint64() or 0
}

// The number of result columns in this statement.
fn Statement.column_count() UInt {
	return self.columns.length()
}

// The name of result column `index`, or `null` if out of range.
fn Statement.column_name(index UInt) String? {
	if index >= self.columns.length() { return null }
	return self.columns[index].clone()
}

// Binds one value at 1-based parameter `index`.
fn Statement.bind_at(index UInt, value &Value) Void! {
	if index == 0 {
		return error(Error("sqlite: bind index is 1-based", kind: "EINVAL"))
	}
	return bind_value(
		self.api, self.db, self.stmt, index.to_int_wrapping().to_int32_wrapping(), value
	)
}

// Clears previous bindings and binds positional `params`.
fn Statement.bind(params &List[Value]) Void! {
	void self.api.clear_stmt_bindings(self.stmt)
	return bind_positional(self.api, self.db, self.stmt, params)
}

// Clears previous bindings and binds named `params`.
fn Statement.bind_named(params &Map[String, Value]) Void! {
	void self.api.clear_stmt_bindings(self.stmt)
	return bind_named_values(self.api, self.db, self.stmt, params)
}

// Resets the statement to its initial state so it can be stepped again.
fn Statement.reset() Void! {
	rc := self.api.reset_stmt(self.stmt)
	if rc != SQLITE_OK { return error(self.api.db_error(self.db, rc)) }
}

// Clears all bound parameters back to NULL.
fn Statement.clear_bindings() Void! {
	rc := self.api.clear_stmt_bindings(self.stmt)
	if rc != SQLITE_OK { return error(self.api.db_error(self.db, rc)) }
}

// Advances the statement by one step. Returns `true` when a row is ready to read via
// `row()`, or `false` when execution finishes.
fn Statement.step() Bool! {
	rc := self.api.step_stmt(self.stmt)
	if rc == SQLITE_ROW { return ok(true) }
	if rc == SQLITE_DONE { return ok(false) }

	return error(self.api.db_error(self.db, rc))
}

// Reads the current row after `step()` returned `true`.
fn Statement.row() Row! {
	return read_current_row(self.api, self.stmt, self.columns)
}

// Resets, binds `params`, steps to completion, resets again, and returns rows changed.
fn Statement.execute(params &List[Value] = []) Int! {
	void self.api.reset_stmt(self.stmt)
	void self.api.clear_stmt_bindings(self.stmt)
	bind_positional(self.api, self.db, self.stmt, params)?

	rc := self.api.step_stmt(self.stmt)
	void self.api.reset_stmt(self.stmt)
	if rc != SQLITE_DONE and rc != SQLITE_ROW {
		return error(self.api.db_error(self.db, rc))
	}

	return ok(self.api.last_changes(self.db))
}

// Resets, binds `params`, collects every row, and resets the statement.
fn Statement.query(params &List[Value] = []) Rows! {
	void self.api.reset_stmt(self.stmt)
	void self.api.clear_stmt_bindings(self.stmt)
	bind_positional(self.api, self.db, self.stmt, params)?

	result := collect_rows(self.api, self.db, self.stmt)
	void self.api.reset_stmt(self.stmt)
	return result
}

// Resets, binds `params`, and returns the single row (`ENOROWS` or `ETOOMANY`
// otherwise).
fn Statement.query_one(params &List[Value] = []) Row! {
	return self.query(params)?.one()
}

// Finalizes the prepared statement.
fn move Statement.close() Void! {
	self.api.finalize_stmt(self.stmt)
}
