# Tools

These are the tools FireLink offers an assistant. You normally don't call them yourself: the assistant picks them to
answer your questions. This page shows what each does, so you know what to ask for and what to expect.

Every tool except `list_databases` takes a `database` argument: a section name from `databases.ini`.

## Answers

- **Text.** Every tool answers with readable text: aligned columns, comments after `--`, and sections for keys.
- **Structured data.** All the tools except `execute_command` and `get_source` also return the same answer as typed
  JSON (`structuredContent`), described by an `outputSchema`. Assistants that use it read exact values instead of
  parsing text.
- **Errors.** A failure is an error result whose text names the operation, the database and the database's own
  message, for example `Query FAILED on "sales": ...`.

## Annotations

Each tool tells the client what kind of action it is, so the client can decide how much to ask you:

| Annotation | Tools |
|---|---|
| Read-only and idempotent | Every tool except the two below |
| Read-only | `execute_query` |
| Destructive | `execute_command` |

## Discovering databases

### `list_databases`

The configured databases, with their type, description and write policy. Passwords are never read.

## Running SQL

### `execute_query`

Runs a query (`SELECT`, `WITH ...`) and returns its rows.

| Argument | Meaning |
|---|---|
| `database` | The database |
| `sql` | The query |
| `maxRows` | The most rows to return. The assistant is told to use 100 when unsure. |

- **Text.** The rows as a JSON array.
- **Structured.** The column names and types, the rows, the row count, and `truncated`: true when the query had
  more rows than `maxRows`.
- **Long queries.** A client that asks for progress sees the number of rows fetched so far. Cancelling the request
  aborts the query on the database.

### `execute_command`

Runs a statement that is not a query: `INSERT`, `UPDATE`, `DELETE`, DDL.

| Argument | Meaning |
|---|---|
| `database` | The database |
| `sql` | One statement |

- **Answer.** The number of rows affected.
- **Write policy.** The database's `Writes` setting decides whether you are asked first, whether the statement runs
  without asking, or whether it is refused. See [Security](security.md#controlling-writes).
- **Commit.** Each call commits on its own; there is no transaction spanning several calls.
- **Cancelling** the request aborts the statement.

## Exploring the schema

| Tool | Arguments | Returns |
|---|---|---|
| `list_tables` | `database` | The tables, each with its comment |
| `list_views` | `database` | The views, each with its comment |
| `get_table_metadata` | `database`, `table` | Columns (type, nullability, comment), primary key, foreign keys |
| `get_view_metadata` | `database`, `view` | Columns (type, nullability, comment) |
| `list_indexes` | `database`, `table` | Indexes: columns and sort order, `UNIQUE` / `PRIMARY`, expression, filter, comment |

Notes:

- **Comments** appear where the database supports them. See [Supported databases](databases.md).
- **Firebird domains.** On Firebird, a column's type is its domain name when it uses one.
- **Expression indexes** (on `lower(name)`, for example) show the expression. **Partial indexes** (`WHERE ...`)
  show their filter.

## Stored code

| Tool | Arguments | Returns |
|---|---|---|
| `list_procedures` | `database` | Stored procedures and functions |
| `list_triggers` | `database`, `table` (optional) | All triggers, or those of one table |
| `list_packages` | `database` | Packages (Oracle only) |
| `get_source` | `database`, `objectType`, `name` | The DDL of a `procedure`, `trigger` or `package` |

- **Firebird source.** On Firebird, `get_source` rebuilds the full header around the stored body: parameters and
  return values, or the trigger's table, timing, events and position.
- **Unsupported objects.** Asking for an object type a database does not have, such as packages outside Oracle, gives
  a clear "not supported" error.
