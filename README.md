# FireLink MCP

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./Docs/firelink-long-dark.svg">
  <img alt="FireLink Logo" src="./Docs/firelink-long.svg">
</picture>


An [MCP](https://modelcontextprotocol.io) server, written in Delphi, that exposes your **local databases** to an AI client. Point it at a database and the assistant can query it and explore its structure — without you pasting schemas into a chat window, and without the data ever leaving your machine.

Database access goes through **FireDAC**; the MCP protocol layer is handled by the [MCPConnect](https://github.com/delphi-blocks/MCPConnect) framework. FireLink speaks MCP revision **2026-07-28** and still answers clients on the earlier 2025-06-18 and 2025-11-25 revisions.

<p align="center">
  <a href="Docs/index.md"><img alt="Read the documentation" src="https://img.shields.io/badge/%F0%9F%93%96%20Read%20the-documentation-E8590C?style=for-the-badge"></a>
</p>

## What it does

- **Runs SQL** — both read queries (results come back as JSON) and write commands. Each database chooses what write commands may do (`Writes=` in the config file): ask the user to confirm each statement in a form shown by the MCP client (the default), run without asking, or refuse them all. Beyond that, the assistant can do whatever the configured user account can do, so give it a restricted login if that matters to you.
- **Explores schema** — tables and views with their comments, columns with type, nullability and comments, primary and foreign keys, and indexes (including unique/primary flags, functional expressions and partial-index filters).
- **Reads stored code** — lists procedures, triggers and packages, and returns their DDL source.
- **Serves several databases at once** — each one is a named section in a config file, and every request names the database it targets.
- **Keeps passwords out of cleartext** — a password typed into the config file is automatically sealed with the Windows Data Protection API (bound to your user and machine), or can be read from an environment variable instead. No key is stored in the executable.

Two executables ship the same server logic over different transports: a **console app** speaking MCP over stdio (what an MCP client launches as a subprocess) and a **VCL app** serving MCP over HTTP via Indy, useful for browser testing.

## Tools

Every tool except `list_databases` takes a `database` argument: the name of a section in the config file.

All the read tools also return **structured output**: an `outputSchema` in the tool list, and the same answer as typed JSON in `structuredContent`, next to the readable text. `execute_query`'s structured answer adds the column names and types, the row count, and whether `maxRows` cut the result short. A failure comes back as an error result (`isError`) with the message as text.

| Tool | Arguments | What it returns |
|---|---|---|
| `list_databases` | — | The configured databases, with their type and description (never passwords) |
| `execute_query` | `database`, `sql`, `maxRows` | The rows of a `SELECT`, as JSON, plus its columns and whether it was truncated |
| `execute_command` | `database`, `sql` | The result of a non-query statement (`INSERT`/`UPDATE`/`DELETE`/DDL) |
| `list_tables` | `database` | The tables, each with its comment |
| `list_views` | `database` | The views, each with its comment |
| `get_table_metadata` | `database`, `table` | Columns (type, nullability, comment), primary key and foreign keys |
| `get_view_metadata` | `database`, `view` | Columns (type, nullability, comment) |
| `list_indexes` | `database`, `table` | Indexes with columns and sort order, `UNIQUE`/`PRIMARY` flags, functional expression, partial-index filter, comment |
| `list_procedures` | `database` | Stored procedures/functions |
| `list_triggers` | `database`, `table` (optional) | Triggers, all of them or those of one table |
| `list_packages` | `database` | Packages (Oracle only) |
| `get_source` | `database`, `objectType`, `name` | DDL of a `procedure`, `trigger` or `package` |

## Resources and completion

The schema is also exposed as MCP **resources**, so a client can attach it to a conversation instead of calling a tool:

| URI | Content |
|---|---|
| `firelink://databases` | The configured databases |
| `firelink://{database}/tables` | The tables, each with its comment |
| `firelink://{database}/views` | The views, each with its comment |
| `firelink://{database}/tables/{table}` | Columns, primary key, foreign keys and indexes of a table |
| `firelink://{database}/views/{view}` | Columns of a view |
| `firelink://{database}/source/{kind}/{name}` | DDL of a `procedure`, `trigger` or `package` |

Clients that support **completion** get suggestions while filling in these templates: database names from the config file, and table, view and object names read from the database already chosen. A prompt, `explore_database`, asks the model to map out a database through the read tools; its `database` argument completes too.

## Supported databases

FireDAC can talk to far more engines than this server currently wires up, and being wired up is not the same as having been exercised against a real server. The three levels:

| Database | Status | Notes |
|---|---|---|
| Firebird | ✅ Tested | Reads columns from the system catalog, so a column shows its **domain** name; reconstructs full procedure/trigger DDL headers |
| PostgreSQL | ✅ Tested | Verified against PostgreSQL 15 |
| Oracle | ✅ Tested | The whole connect identifier goes in `Database` (TNS alias or Easy Connect); `Server` is ignored |
| SQLite | ✅ Tested | Linked statically — no `sqlite3.dll` needed |
| MySQL | ⚙️ Implemented | MariaDB should work through the same driver |
| SQL Server | ⚙️ Implemented | Comments (extended properties) not implemented |
| InterBase, DB2, SQL Anywhere, Informix, Sybase ASE, Advantage, Teradata, NexusDB, MS Access, MongoDB, any ODBC source | ○ Possible via FireDAC | No manager yet — see below |

- **✅ Tested** — used against a live database during development.
- **⚙️ Implemented** — a database manager exists and is registered, but it has not been run against a real server. Expect the core to work and the dialect-specific catalog queries to need a look.
- **○ Possible via FireDAC** — FireDAC has a driver, but this server has no manager for it yet.

Adding one is deliberately cheap: the MCP layer depends on an abstraction (`IDatabaseManager`) with no FireDAC types in it. Subclass `TDatabaseManagerBase`, register the new type key in the unit's `initialization`, and reference it from the config file. No MCP or tool code changes.

## Installation

FireLink uses the stdio transport, so it works with any MCP-compatible client — Claude Code, Claude Desktop, Cursor, Windsurf, Continue, and others. The setup is the same everywhere: point your client at the executable and let MCP handle the rest.

1. Download `FireLinkMCP.exe` from the [latest release](https://github.com/delphi-blocks/FireLinkMCP/releases) and place it in a folder of your choice (e.g. `C:\Tools\FireLinkMCP\`).

2. Register the server in your client's MCP configuration. The exact file location varies by client, but the JSON block is the same. For Claude Code, add it to `.mcp.json` in your project root or to `%USERPROFILE%\.claude\settings.json` for global access:

```json
{
  "mcpServers": {
    "firelink": {
      "command": "C:\\Tools\\FireLinkMCP\\FireLinkMCP.exe",
      "args": []
    }
  }
}
```

3. Restart your client. On first run FireLink creates a commented example configuration at `%USERPROFILE%\.FireLink\databases.ini` — edit it to add your database connections, then restart the client again.

## Configuration

Connections live in `%USERPROFILE%\.FireLink\databases.ini`, outside the repository. The file is created with fully commented examples on first run — read it, it documents every key. In short: one `[section]` per database (the section name is what requests refer to), a required `Type`, an optional `Password` carrying an explicit scheme (`env:`, `plain:`, `dpapi:`), an optional `Writes` policy (`confirm`, `allow`, `deny`), and every other key passed straight to FireDAC as a connection parameter.

You never write a `dpapi:` value by hand: type the password as `plain:` and the server seals it in place at the next start, or as soon as that database connects if it was added while the server was running. The MCP client never sees it — passwords are read only to open a connection, and no tool returns them.

`Writes=confirm`, the default, relies on elicitation from MCP 2026-07-28: the client shows the statement and the user approves or rejects it before anything runs. A client that cannot show such a form runs the statement as with `allow`, and the assistant is only told to ask first. Use `deny` for a database that must stay read-only, whatever the client.

One key is handled specially: `VendorLib` takes the full path to the DBMS client library (`libpq.dll`, `oci.dll`, `fbclient.dll`, …) for when that DLL is not on the `PATH` nor next to the executable. It must match the server's bitness.

## Building

Requires the RAD Studio IDE toolchain (**BDS 37.0 / Delphi 13**, Win32). The only direct dependency is [MCPConnect](https://github.com/delphi-blocks/MCPConnect) (MCP revision 2026-07-28). It must be checked out **next to this repository**, as `..\MCPConnect`. Its own `Libs` folder supplies JRPC, Neon, Logify, JWT and WalKey. Both projects find these through their unit search path, so nothing has to be added to the IDE library path:

```text
<any folder>\
  FireLinkMCP\    this repository
  MCPConnect\     https://github.com/delphi-blocks/MCPConnect
```

Then build:

```powershell
$env:BDS = "C:\Program Files (x86)\Embarcadero\Studio\37.0"
msbuild Source\FireLinkMCPGroup.groupproj /t:Build /p:config=Debug /p:platform=Win32
```

## License

MIT — see [LICENSE](LICENSE). Copyright (c) 2026 - present, Delphi Building Blocks.
