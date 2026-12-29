import (
	open_memory from "@sqlite/sqlite.ms",
	Value from "@sqlite/value.ms",
)

// Runs a query through the package fetched as a third-party git dependency.
fn main() Void! {
	db := open_memory()?
	row := db.query_one("SELECT ? + 1 AS answer", [Value.Int(41)])?
	print(f"{row[0]}")
	db.close()?
	return ok()
}
