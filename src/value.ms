// Values, rows, and query results exchanged with SQLite.
import Bytes from "@std/bytes.ms"

// A SQLite parameter or column value.
export enum Value {
	Null
	Int(value Int)
	Float(value Float)
	Text(value String)
	Blob(value Bytes)
}

// Reports whether this value is `Value.Null`.
fn Value.is_null() Bool {
	return match self {
		Value.Null => true
		_ => false
	}
}

// Returns the integer value, or `null` when this value is not `Value.Int`.
fn Value.int() Int? {
	return match self {
		Value.Int(v) => v
		_ => null
	}
}

// Returns the floating-point value (widening `Value.Int`), or `null` for other
// variants.
fn Value.float() Float? {
	return match self {
		Value.Float(v) => v
		Value.Int(v) => v.to_float()
		_ => null
	}
}

// Interprets an integer value as a boolean (0 is false, non-zero is true), or `null`
// for other variants.
fn Value.bool() Bool? {
	return match self {
		Value.Int(v) => v != 0
		_ => null
	}
}

// Returns the text value, or `null` when this value is not `Value.Text`.
fn Value.text() String? {
	return match self {
		Value.Text(v) => v.clone()
		_ => null
	}
}

// Returns the binary value, or `null` when this value is not `Value.Blob`.
fn Value.blob() Bytes? {
	return match self {
		Value.Blob(v) => v.clone()
		_ => null
	}
}

// One row returned by a query, pairing column names with their values.
export type Row {
	columns List[String]
	values List[Value]
}

// The number of columns in this row.
fn Row.length() UInt {
	return self.values.length()
}

// Returns the value at column `index`; `row[index]` is the same read.
fn hold Row.at(index UInt) &Value {
	return self.values[index]
}

// Returns the value of the first column named `name`, or `null` if no column matches.
fn hold Row.column(name &String) &Value? {
	for i in 0..self.columns.length() {
		if self.columns[i] == name { return self.values[i] }
	}
	return null
}

fn hold Row.require_column(name &String) &Value! {
	col := self.column(name)
	if col == null {
		return error(Error(f"sqlite: column {name} not found", kind: "ENOENT"))
	}

	return ok(col)
}

// Reads column `name` as a non-null `Int`.
fn Row.int(name &String) Int! {
	val := self.require_column(name)?
	out := val.int()
	if out == null {
		return error(Error(f"sqlite: column {name} is not an integer", kind: "EINVAL"))
	}

	return ok(out)
}

// Reads column `name` as an optional `Int` (`null` for SQL NULL).
fn Row.int_or_null(name &String) Int?! {
	val := self.require_column(name)?
	if val.is_null() { return ok(null) }

	out := val.int()
	if out == null {
		return error(Error(f"sqlite: column {name} is not an integer", kind: "EINVAL"))
	}

	return ok(out)
}

// Reads column `name` as a non-null `Float` (widening integers).
fn Row.float(name &String) Float! {
	val := self.require_column(name)?
	out := val.float()
	if out == null {
		return error(Error(f"sqlite: column {name} is not a number", kind: "EINVAL"))
	}

	return ok(out)
}

// Reads column `name` as an optional `Float` (`null` for SQL NULL).
fn Row.float_or_null(name &String) Float?! {
	val := self.require_column(name)?
	if val.is_null() { return ok(null) }

	out := val.float()
	if out == null {
		return error(Error(f"sqlite: column {name} is not a number", kind: "EINVAL"))
	}

	return ok(out)
}

// Reads column `name` as a non-null `Bool` (integer 0 is false, non-zero is true).
fn Row.bool(name &String) Bool! {
	val := self.require_column(name)?
	out := val.bool()
	if out == null {
		return error(
			Error(
				f"sqlite: column {name} is not a boolean integer", kind: "EINVAL"
			)
		)
	}

	return ok(out)
}

// Reads column `name` as an optional `Bool` (`null` for SQL NULL).
fn Row.bool_or_null(name &String) Bool?! {
	val := self.require_column(name)?
	if val.is_null() { return ok(null) }

	out := val.bool()
	if out == null {
		return error(
			Error(
				f"sqlite: column {name} is not a boolean integer", kind: "EINVAL"
			)
		)
	}

	return ok(out)
}

// Reads column `name` as a non-null `String`.
fn Row.text(name &String) String! {
	val := self.require_column(name)?
	out := val.text()
	if out == null {
		return error(Error(f"sqlite: column {name} is not text", kind: "EINVAL"))
	}

	return ok(out)
}

// Reads column `name` as an optional `String` (`null` for SQL NULL).
fn Row.text_or_null(name &String) String?! {
	val := self.require_column(name)?
	if val.is_null() { return ok(null) }

	out := val.text()
	if out == null {
		return error(Error(f"sqlite: column {name} is not text", kind: "EINVAL"))
	}

	return ok(out)
}

// Reads column `name` as a non-null `Bytes` blob.
fn Row.blob(name &String) Bytes! {
	val := self.require_column(name)?
	out := val.blob()
	if out == null {
		return error(Error(f"sqlite: column {name} is not a blob", kind: "EINVAL"))
	}

	return ok(out)
}

// Reads column `name` as an optional `Bytes` blob (`null` for SQL NULL).
fn Row.blob_or_null(name &String) Bytes?! {
	val := self.require_column(name)?
	if val.is_null() { return ok(null) }

	out := val.blob()
	if out == null {
		return error(Error(f"sqlite: column {name} is not a blob", kind: "EINVAL"))
	}

	return ok(out)
}

// Returns this row as a column-name map.
fn Row.as_map() Map[String, Value] {
	var out = Map[String, Value]()
	out.reserve(self.columns.length())
	for i in 0..self.columns.length() {
		out.add(self.columns[i].clone(), self.values[i].clone())
	}
	return out
}

// The complete result set of a query.
export type Rows {
	columns List[String]
	rows List[Row]
}

// The number of rows returned.
fn Rows.length() UInt {
	return self.rows.length()
}

// Reports whether no rows were returned.
fn Rows.is_empty() Bool {
	return self.rows.length() == 0
}

// Returns the row at `index`; `rows[index]` is the same read.
fn hold Rows.at(index UInt) &Row {
	return self.rows[index]
}

// Returns the first row, or `null` when the result is empty.
fn Rows.first() Row? {
	if self.rows.is_empty() { return null }
	return self.rows[0].clone()
}

// Returns the single row in this result, or an error (`ENOROWS` or `ETOOMANY`).
fn Rows.one() Row! {
	if self.rows.is_empty() {
		return error(Error("sqlite: query returned no rows", kind: "ENOROWS"))
	}
	if self.rows.length() > 1 {
		return error(Error(
			f"sqlite: query returned {self.rows.length()} rows, expected 1",
			kind: "ETOOMANY"
		))
	}

	return ok(self.rows[0].clone())
}

// Returns every row as a column-name map.
fn Rows.maps() List[Map[String, Value]] {
	var out = List[Map[String, Value]](reserve: self.rows.length())
	for row in self.rows {
		out.append(row.as_map())
	}
	return out
}
