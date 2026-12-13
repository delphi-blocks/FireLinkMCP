# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

**FireLink MCP** — an MCP (Model Context Protocol) server, written in Delphi, that exposes **local databases** as MCP tools, so an AI client can run SQL and inspect schema (tables, views, columns, keys, indexes, procedures, triggers, packages, DDL) on this machine. Database access goes through **FireDAC**; the MCP plumbing is the **MCPConnect** framework. The server ships as two transports of the same server logic.

## Layout

```
FireLinkMCP/
  CLAUDE.md
  Source/
    FireLink.Config.pas              single point of server configuration
    FireLink.Database.Intf.pas       DB abstraction (no FireDAC)
    FireLink.Database.FireDAC.pas    FireDAC implementation + per-dialect subclasses
    FireLink.Database.Catalog.pas    databases.ini → opened IDatabaseManager
    FireLink.Database.Tools.pas      the [McpTool] surface
    FireLink.Database.Resources.pas  resources, resource templates, prompt, completions
    FireLink.Security.DPAPI.pas      Windows DPAPI protect/unprotect
    FireLinkMCPGroup.groupproj       project group (both transports)
    Stdio/FireLinkMCP.dpr            console transport
    Indy/FireLinkMCPIndy.dpr         VCL/HTTP transport + FireLink.Form.Console
```

Shared units live in `Source\`; each transport is a thin `.dpr` in its own subfolder referencing them via `..\`.

## Two transports, one shared core

- **`Source\Stdio\FireLinkMCP.dpr`** — console app, MCP over stdio (`TMCPStdioServer`). This is what an MCP client launches as a subprocess.
- **`Source\Indy\FireLinkMCPIndy.dpr`** — VCL GUI app, MCP over HTTP via Indy (`TMCPIndyServer`); `FireLink.Form.Console.pas` is the form that starts/stops the listener and picks a port. Useful for browser/HTTP testing.

Both call the **single point of configuration**: `TServerConfigurator.ConfigureServer` in `FireLink.Config.pas` — server metadata, the server **instructions** (`SERVER_INSTRUCTIONS`, a multiline literal sent by `server/discover` and the legacy `initialize`: workflow, SQL dialects, identifier case, write rules — what the tool descriptions do not say; keep it ASCII), `[Tools, Resources, Prompts, Completions]` capabilities, icon folder (`<exe dir>\data\icons`), CORS, content writers, `RegisterClass(TDatabaseTools)` and the resources/prompts/completions classes of `FireLink.Database.Resources`, plus the `IMCPLegacyConfig` plugin (see below). It also calls `TDatabaseCatalog.EnsureConfigFile` at startup. Any change there applies to both transports automatically; adding a transport = new `.dpr` that calls `ConfigureServer`. An auth-token plugin block is present but commented out.

### Note on the rename / de-scoping

The Delphi-compilation tools (`list_products`, `compile`) and the `TProduct` unit behind them were **removed** — this server is database-only. One trace is intentionally left: the DPAPI entropy string in `FireLink.Security.DPAPI.pas` is still `'DelphiMCP'`. **Do not change it** — it would invalidate every password already sealed as `dpapi:` in a user's `databases.ini`.

## Database access

Tools: `list_databases`, `execute_query`, `execute_command`, `list_tables` /
`list_views` (each with its comment), `get_table_metadata` (columns: type / nullability / comment,
plus primary key and foreign keys), `get_view_metadata` (columns), `list_indexes` (a table's
indexes: columns with sort, `UNIQUE`/`PRIMARY` flags, functional expression, partial-index filter,
comment), `list_procedures`, `list_triggers` (all or by table), `list_packages` (Oracle),
`get_source` (DDL of a procedure/trigger/package). The design is deliberately decoupled from FireDAC
so a different component (e.g. UniDAC) can be added later:

- `FireLink.Database.Intf.pas` — the abstraction the MCP layer depends on: `IDatabaseManager`
  (`Configure`/`Open`/`Close`/`ExecuteQuery`/`ExecuteCommand`/`GetRelations`/`GetColumns`/
  `GetTableConstraints`/`GetIndexes`/`GetObjectNames`/`GetObjectSource`), the enums `TDBObjectKind`
  (`okProcedure`/`okTrigger`/`okPackage`) and `TRelationKind` (`rkTable`/`rkView`), the structured
  records `TDBRelationInfo` / `TDBColumnInfo` / `TDBForeignKey` / `TDBTableConstraints` /
  `TDBIndexInfo` (the manager
  returns **data**, the tool layer formats the readable text), `TDatabaseManagerBase` (ref-counted),
  and `TDatabaseFactory`, a registry keyed by database-type string → concrete class. **No FireDAC
  dependency.**
- `FireLink.Database.FireDAC.pas` — `TFireDACDatabaseManager` + thin per-DB subclasses
  (`TFirebirdDatabaseManager`, `TPostgresDatabaseManager`, `TSQLiteDatabaseManager`,
  `TMySQLDatabaseManager`, `TMSSQLDatabaseManager`, `TOracleDatabaseManager`). Each fixes its FireDAC
  `DriverID` and overrides the `SQLObjectNames`/`SQLObjectSource` hooks to supply the dialect's
  system-catalog queries for procedures/triggers/packages (base runs them via `RunNameList` /
  `RunSourceText`; an empty hook result means "unsupported for this DB" → a clear error).
  `TFirebirdDatabaseManager` instead **overrides `GetObjectSource`**: the Firebird catalog stores
  only the PSQL body, so it reconstructs the full DDL header — procedure `(params)` / `RETURNS`
  (domain name when the parameter uses one, else a base type rebuilt from `RDB$FIELDS`), and the
  trigger `FOR <table>` / `ACTIVE|INACTIVE BEFORE|AFTER <events> POSITION n` clause (trigger-type
  bitmask decoded, multi-action supported) — then joins it to the body via `ComposeWithAS`.
  Table/view **structure** (relation lists, columns + type + nullability, PK, FK) is read
  **DB-agnostically** from FireDAC metadata: `TFDConnection.GetTableNames` with `tkTable`/`tkView`,
  and `TFDMetaInfoQuery` with `mkTableFields` (via `ObjectName`), `mkPrimaryKeyFields` (via
  `BaseObjectName`), `mkForeignKeys` (via `ObjectName`) + `mkForeignKeyFields` (via
  `BaseObjectName` + `ObjectName`=FK). **Indexes** (`GetIndexes`) are DB-agnostic for the core:
  `mkIndexes` (via `ObjectName`; `INDEX_TYPE` decoded against `TFDPhysIndexKind` =
  `ikNonUnique`/`ikUnique`/`ikPrimaryKey`) + `mkIndexFields` (via `BaseObjectName` + `ObjectName`=index,
  `SORT_ORDER='D'`→`DESC`). FireDAC metadata does **not** expose a functional index's **expression**
  (`mkIndexFields` returns no rows) nor a partial index's **filter**, so those come from dialect
  hooks `SQLIndexExpressions`/`SQLIndexFilters` (default empty): expression via Firebird
  `RDB$EXPRESSION_SOURCE` / PostgreSQL `pg_get_expr(indexprs)` / SQLite `sqlite_master.sql`, filter
  via PostgreSQL `pg_get_expr(indpred)` / SQLite `sqlite_master.sql` (Firebird has no partial
  indexes). The expression is shown only when the index has no plain columns. Column **comments** are a dialect-specific part, added by
  optional `SQLRelationComments`/`SQLColumnComments`/`SQLIndexComments` hooks (default empty = no
  comments); relation/column comments overridden for PostgreSQL/Oracle/MySQL and **index comments**
  for Firebird (`RDB$INDICES`)/PostgreSQL (`obj_description`)/MySQL (`statistics.INDEX_COMMENT`);
  **MSSQL comments** (extended properties) are deferred. **Firebird
  overrides `GetColumns`** to read `RDB$RELATION_FIELDS`+`RDB$FIELDS` directly, so a column shows its
  **domain name** when it uses one (else a base type via `FirebirdBaseType`), with nullability from
  `RDB$NULL_FLAG` and comment from `RDB$DESCRIPTION` in the same query. Its
  `initialization` calls `TDatabaseFactory.Register('firebird', ...)` etc., and its `uses` links all
  the `FireDAC.Phys.*` driver units (SQLite is linked **statically** via
  `FireDAC.Phys.SQLiteWrapper.Stat`, so SQLite needs no `sqlite3.dll`). **This unit must stay in both
  `.dpr` uses clauses** even though nothing references it directly — its `initialization` is what
  populates the factory; drop it and the linker strips the registrations.
- `FireLink.Database.Catalog.pas` — reads `%USERPROFILE%\.FireLink\databases.ini` and turns
  a section into an opened `IDatabaseManager`. Depends only on the Intf unit + `TIniFile`.
  `EnsureConfigFile` (called once from `ConfigureServer` at startup) creates the folder and a
  fully-commented example ini on first run; the `CONFIG_TEMPLATE` const there is the single source of
  truth for that template.
- `FireLink.Database.Tools.pas` — `TDatabaseTools`, the `[McpTool]` surface. Talks only to
  the catalog + `IDatabaseManager`. Every tool except `execute_command` and `get_source` is tagged
  `structured` and returns `TMCPResponse<T>`, where `T` is a result record declared at the top of the unit
  (`TQueryResult`, `TRelationListResult`, `TTableMetadataResult`, ...; the `Intf` records are reused inside
  them). MCPConnect derives the `outputSchema` from `T`; the tool builds the answer itself through `Reply<T>`:
  `structuredContent` = `T` serialized with `TNeonConfiguration.Camel` (the server's default, which the schema
  is generated with), and the content block = the **readable text** formatted here (aligned columns,
  `-- comment`, `Primary key:` / `Foreign keys:` sections, index flags). `execute_query`'s text block stays the
  bare JSON array of rows; its `structuredContent` adds `columns`, `rowCount` and `truncated`. Its `Rows` field
  only types the schema: the Camel config has no serializer for JSON values, so the tool leaves it nil and
  splices the parsed rows into the serialized object. Errors are an `isError` result (`Failure<T>`) with a
  readable `'... FAILED: <msg>'` text and no structured content; never raised, except a cancellation.

**To add a new database backend:** implement `IDatabaseManager` (subclass `TDatabaseManagerBase`),
`TDatabaseFactory.Register('<key>', ...)` it in that unit's `initialization`, add the unit to both
`.dpr` uses clauses, then reference it from an ini section via `Type=<key>`. No MCP/tool code changes.

### Resources, prompt, completions (`FireLink.Database.Resources.pas`)

- `TDatabaseResources` — `firelink://databases` plus the templates `firelink://{database}/tables`, `.../views`,
  `.../tables/{table}` (metadata **and** indexes), `.../views/{view}`, `.../source/{kind}/{name}`. Text/plain. The
  text comes from `TDatabaseTools` itself (`ToolText` reads the answer's text and raises on `isError`, so a bad read
  is a JSON-RPC error), so a resource and its tool never disagree. Placeholders are URL-decoded.
- `TDatabasePrompts` — `explore_database(database)`.
- `TDatabaseCompletions` — one method per (template, placeholder): MCPConnect takes a single
  `[McpCompleteTemplate]` per method. Database names from the ini; table/view/object names from the live schema of
  the database already in the completion context. Prefix filtering (case-insensitive) is done here, not by
  MCPConnect. A failure suggests nothing (an empty `TArray<string>`, which MCPConnect answers as `values: []`; it
  needs the MCPConnect fix that stopped an empty array from becoming a null result).
- The URI templates and the prompt name are constants (`URI_*`, `PROMPT_EXPLORE`) shared by the resources, the
  completions and the tests.

### Connection config (`%USERPROFILE%\.FireLink\databases.ini`)

Lives in the user's home (outside the repo), located via `GetEnvironmentVariable('USERPROFILE')` +
`CONFIG_FOLDER = '.FireLink'`. Auto-created with commented examples on first server start (see
`EnsureConfigFile` above); existing files are never overwritten. One `[section]` per database (the
section name is the `database` tool argument). Meta keys consumed by the catalog: `Type` (factory key,
required), `Password` (optional), `Description` (optional), `Writes` (optional, see below). Every other key is passed verbatim as a
FireDAC connection parameter.

**Password** is an optional directive whose value **must** carry a scheme prefix, resolved at connect
time by `ResolvePassword` in the catalog and injected into `Params.Password`. `ResolvePassword` also
returns an `out AIsCleartext: Boolean` — True only for `plain:` — which drives the auto-hardening
below:
- `env:VAR_NAME` — password taken from that environment variable (keeps secrets off disk).
- `plain:secret` — literal password in the ini. **On Windows it does not stay plain:** the private
  `SealPassword` rewrites that section's value in place as `dpapi:` (comments/other keys preserved via
  `TIniFile`), and **two paths** call it, so nothing stays in cleartext for long:
  - `TDatabaseCatalog.HardenPasswords` — called from `ConfigureServer` right after `EnsureConfigFile`,
    sweeps **every** section at startup. Idempotent, no-op off Windows or without the file.
  - `TDatabaseCatalog.Open` — at the end, **only after the connection succeeded**, seals that one
    section when `ResolvePassword` flagged the value as cleartext. This is what covers a password
    added to the ini while the server is already running.
- `dpapi:base64` — password sealed with the Windows Data Protection API (`CryptProtectData`, **user
  scope**), Base64-encoded. Implemented in `FireLink.Security.DPAPI.pas`
  (`DPAPIProtect`/`DPAPIUnprotect`/`DPAPIAvailable`, all under `{$IFDEF MSWINDOWS}`; no key lives in
  the exe). The blob is bound to **this Windows user + machine**, so it is not portable to another
  account/PC — copying the ini elsewhere makes `CryptUnprotectData` fail with a clear error. You
  normally never write `dpapi:` by hand: type `plain:` and let the auto-hardening convert it.
- future schemes plug into `ResolvePassword`. A value with no prefix is rejected.

`list_databases` never reads the `Password` directive, so it never exposes secrets.

**Write policy.** `Writes=confirm|allow|deny` (parsed into `TWritePolicy` by the catalog; empty = `confirm`,
an unknown value = `deny`) governs `execute_command` only; `execute_query` is never gated. With `confirm`, when
the client declares `ElicitationForm` (`[Context] TMCPDeclaredCapabilities`), the first call returns an MRTR
input-required result (`TMCPInput.Confirm`) and the statement runs only on the retry that carries a yes. The
`requestState` holds the database + SHA-256 of the SQL, signed with a per-process random secret (`GStateSecret`),
and is checked against the retry's arguments so a yes cannot be replayed on another statement. A client that
cannot show a form (any pre-2026 client, e.g. Claude Code over the legacy handshake) falls back to running the
statement; the tool description still tells the model to ask the user first.

**Progress, cancellation, logging.** `TDatabaseTools` takes `[Context] TMCPProgress`, `TMCPCancellation` and
`TMCPLog`. `execute_query` and `execute_command` hook `TMCPCancellation.OnCancel` to `IDatabaseManager.Cancel`
(thread-safe; FireDAC calls `AbortJob` on the statement it published under a lock) and, in their exception handler,
re-raise as `EMCPRequestCancelled` when the request was cancelled, so an aborted statement gets no reply instead of a
`FAILED` text. `ExecuteQuery` takes an optional `TDBRowsFetched` callback (every 100 rows, then the final count) that
the tool turns into progress with no total and uses to check for cancellation between fetches. Each statement is
logged (logger `firelink`) with its row count and timing; progress and log are sent only when the client asked for
them in the request `_meta`. The `[Context]` fields are tested for nil only because the tests call the tools without a
server.

Tool annotations: `execute_command` is tagged `destructive`, `execute_query` `readonly`, every other tool
`readonly,idempotent`.

## Building

Requires the RAD Studio IDE toolchain (**BDS 37.0 / Delphi 13**, Win32). The only direct dependency
is **MCPConnect**, implementing MCP revision **2026-07-28**, expected as a sibling checkout at
`..\MCPConnect` (i.e. next to this repo). Both `.dproj` files put it on `DCC_UnitSearchPath`
(`..\..\..\MCPConnect\Source` plus its bundled `Libs\{JRPC,Neon,Logify,JWT,WalKey}\Source`); nothing is
vendored and nothing comes from the global IDE library path.

MCPConnect 2026 renamed the server classes: `TMCPServer` (`MCPConnect.MCP.Server`),
`TMCPStdioServer` / `TMCPIndyServer`, reached through `.MCPServer`. Enums are scoped
(`TMCPCapability.Tools`). Because 2026-07-28 drops the `initialize` handshake and Claude Code over
stdio still opens with it by default, `ConfigureServer` enables `IMCPLegacyConfig` — **keep it on**,
or pre-2026 clients get *Method Not Found* on their first message.

Build the whole group or a single project with MSBuild:

```powershell
# set BDS to the IDE root first, e.g. Delphi 13:
$env:BDS = "C:\Program Files (x86)\Embarcadero\Studio\37.0"
msbuild Source\FireLinkMCPGroup.groupproj  /t:Build /p:config=Debug /p:platform=Win32
msbuild Source\Indy\FireLinkMCPIndy.dproj  /t:Build /p:config=Debug /p:platform=Win32
msbuild Source\Stdio\FireLinkMCP.dproj     /t:Build /p:config=Debug /p:platform=Win32
```

### Tests

DUnitX suite in `Tests\FireLink.Tests.Framework.dproj` (exe built into `Tests\Bin`; build with `DCC_Define=CI` so
it does not wait for Enter). It needs no database server: SQLite is linked statically, so the tests run against
temporary `.db` files.

- `FireLink.Tests.Common` — `TTestHome` points `USERPROFILE` at a fresh temp folder for one test, so the catalog
  reads a `databases.ini` of the test's own (never the user's); `CreateSampleSchema` builds the shared SQLite schema.
- `FireLink.Tests.Catalog` — config template, sections, `Writes=` parsing, `Open` errors, DPAPI hardening.
- `FireLink.Tests.SQLite` — the FireDAC manager: queries, rows affected, relations, columns, PK/FK, indexes
  (unique, partial filter, expression), triggers.
- `FireLink.Tests.Server` — a real `TMCPServer` with `TDatabaseTools` and the resources/prompts/completions
  (list, read, URL-decoding, every completion, the prompt), driven through `TMCPTransportHandler`:
  every structured tool lists an `outputSchema`, and each `structuredContent` validates against it
  (`TNeon.ValidateJSON`). Needs `MCPConnect.MCP.Server.Api` in its uses, or tools/list is "method not found".
- `FireLink.Tests.Server` also has `TConfiguredServerTest`, which builds the server through the real
  `ConfigureServer` and checks the instructions reach both handshakes.
- `FireLink.Tests.Tools` — `TDatabaseTools` called directly; the `[Context]` fields are injected through RTTI to
  drive the `execute_command` confirmation round trip (ask, yes, no, decline, replay on another statement or database,
  forged state).

A new test unit goes in both the `.dpr` uses clause and the `.dproj` `DCCReference` list.

### Dogfooding

A Delphi MCP server is registered with this Claude Code session as the `delphi-server` plugin — an **older build** that still exposes `compile` / `list_products` / `goto_definition` alongside the database tools. You can use it to compile this project instead of shelling out to MSBuild; just don't take its tool list as the current shape of this codebase.

## Conventions

Every `.pas`/`.dpr` starts with the standard 80-column comment box: project name, `Copyright (c) 2026 - present  Delphi Building Blocks`, the repo URL, and `SPDX-License-Identifier: MIT`. Copy it verbatim from any existing unit when adding a file. The licence is **MIT** — `LICENSE` in the root is the authoritative text, and no source file carries an `All rights reserved.` line.

Delphi/Object Pascal code must follow the team style guide — **invoke the `delphi-basic:delphi-conventions` skill** before writing or reviewing any `.pas`/`.dpr`/`.dpk`/`.inc` code. Existing code already reflects it: `T`-prefixed types, `F`-prefixed fields, `A`-prefixed params, `L`-prefixed locals, inline `var` declarations, XML-doc `///` comments on public APIs. Commit messages: use `delphi-basic:write-commit-message-it` (Italian) or `-en` (English).
