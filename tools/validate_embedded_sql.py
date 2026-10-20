#!/usr/bin/env python3
"""Compile every multiline SQL statement embedded in user_database.dart."""

from __future__ import annotations

import re
import sqlite3
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "lib" / "src" / "data" / "user_database.dart"


def main() -> None:
    source = SOURCE.read_text(encoding="utf-8")
    statements = re.findall(
        r"_db\.(?:execute|select|prepare)\(\s*'''(.*?)'''",
        source,
        flags=re.DOTALL,
    )
    if not statements:
        raise RuntimeError("No embedded SQL statements were found.")

    with tempfile.NamedTemporaryFile(suffix=".db") as handle:
        connection = sqlite3.connect(handle.name)
        for migration in sorted(
            (ROOT / "database" / "local").glob("[0-9][0-9][0-9]_*.sql")
        ):
            connection.executescript(migration.read_text(encoding="utf-8"))
        compiled = 0
        for statement in statements:
            sql = statement.strip()
            if "$" in sql:
                continue
            parameter_count = sql.count("?")
            try:
                connection.execute("EXPLAIN " + sql, [None] * parameter_count)
            except sqlite3.Error as error:
                raise RuntimeError(f"Embedded SQL failed to compile:\n{sql}\n{error}") from error
            compiled += 1
        print(f"Embedded user-database SQL compiled: {compiled} statements")


if __name__ == "__main__":
    main()
