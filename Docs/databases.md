# Supported databases

| Database | `Type=` | Status | Client library |
|---|---|---|---|
| Firebird | `firebird` | Tested | `fbclient.dll` |
| PostgreSQL | `postgres` | Tested (PostgreSQL 15) | `libpq.dll` |
| Oracle | `oracle` | Tested | `oci.dll` (Oracle Instant Client) |
| SQLite | `sqlite` | Tested | None: built in |
| MySQL / MariaDB | `mysql` | Implemented, not yet tested on a live server | `libmysql.dll` |
| SQL Server | `mssql` | Implemented, not yet tested on a live server | Microsoft ODBC driver |

- **Tested** means FireLink has been used against a real server of that type.
- **Implemented** means the code is there and registered: expect queries and the core schema tools to work. The
  database-specific parts (comments, procedure and trigger source) may need adjustments, so report problems.

FireLink is a 32-bit program, so client libraries must be 32-bit too. When a library is not on the `PATH` or next to
the executable, point `VendorLib` at it (see [Configuration](configuration.md#connection-parameters)).

## What each database supports

The table and view lists, columns, primary and foreign keys, and indexes work on every database. The rest depends on
what the database stores:

| Feature | Firebird | PostgreSQL | Oracle | SQLite | MySQL | SQL Server |
|---|---|---|---|---|---|---|
| Table and view comments | Yes | Yes | Yes | No | Yes | Not yet |
| Column comments | Yes | Yes | Yes | No | Yes | Not yet |
| Index comments | Yes | Yes | No | No | Yes | No |
| Expression indexes | Yes | Yes | No | Yes | No | No |
| Partial indexes (filter) | Not in Firebird | Yes | No | Yes | No | No |
| Procedures | Yes | Yes | Yes | Not in SQLite | Yes | Yes |
| Triggers | Yes | Yes | Yes | Yes | Yes | Yes |
| Packages | No | No | Yes | No | No | No |

"No" in the comments, indexes, procedures or packages rows means FireLink does not read that information for this
database yet, or the database has no such feature.

## Notes by database

### Firebird

- Columns show their **domain** name when they use one, otherwise the base type (`VARCHAR(50)`, `NUMERIC(15,2)`).
- `get_source` rebuilds the complete `CREATE` statement: the catalog only stores the body, so FireLink adds the
  parameters, return values, trigger table, timing, events and position.
- Set `CharacterSet` when the database does not use UTF8.
- Unquoted names are stored in upper case.

### PostgreSQL

- Unquoted names are stored in lower case. Quote mixed-case names: `"OrderLines"`.
- Expression and partial indexes show their definition.

### Oracle

- Put the whole connect identifier in `Database`: a TNS alias or an Easy Connect string like
  `//host:1521/SERVICE`. `Server` is ignored.
- Unquoted names are stored in upper case.
- Packages are supported by `list_packages` and `get_source`.

### SQLite

- No installation needed: SQLite is built into FireLink.
- `Database` is the path of the file.
- There are no stored procedures, and no comments.

### MySQL / MariaDB

- MariaDB connects through the same driver.

### SQL Server

- Comments (extended properties) are not read yet.

## Row limits by dialect

The assistant is told which dialect each database uses. For reference, the syntax to limit rows:

| Database | Syntax |
|---|---|
| SQLite, PostgreSQL, MySQL | `SELECT ... LIMIT n` |
| Firebird | `SELECT FIRST n ...` |
| SQL Server | `SELECT TOP n ...` |
| Oracle | `SELECT ... FETCH FIRST n ROWS ONLY` |

## Other databases

FireDAC has drivers for many more engines: InterBase, DB2, SQL Anywhere, Informix, Sybase ASE, Advantage, Teradata,
NexusDB, MS Access, MongoDB and any ODBC source. Supporting one means adding a small backend unit, with no change to
the rest of FireLink. See [Adding a database backend](extending.md).
