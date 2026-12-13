# Architecture

FireLink is small: a handful of units under `Source\`, shared by two thin programs. The design keeps the MCP layer
independent from FireDAC, so a different data-access library could be added later.

## Layout

```text
Source\
  FireLink.Config.pas              server configuration: the single place both programs call
  FireLink.Database.Intf.pas       the database abstraction: IDatabaseManager and records (no FireDAC)
  FireLink.Database.FireDAC.pas    FireDAC implementation, one subclass per database type
  FireLink.Database.Catalog.pas    databases.ini -> an open IDatabaseManager; passwords; write policy
  FireLink.Database.Tools.pas      the MCP tools
  FireLink.Database.Resources.pas  MCP resources, prompt and completions
  FireLink.Security.DPAPI.pas      Windows DPAPI encrypt/decrypt
  Stdio\FireLinkMCP.dpr            console program: MCP over stdio
  Indy\FireLinkMCPIndy.dpr         VCL program: MCP over HTTP (Indy) + FireLink.Form.Console
Tests\                             DUnitX suite (see building.md)
```

## Layers

```text
 MCP client
     |
 MCPConnect  (TMCPStdioServer / TMCPIndyServer -> TMCPServer)
     |
 FireLink.Config            capabilities, instructions, registrations
     |
 FireLink.Database.Resources  ---- calls ---->  FireLink.Database.Tools
                                                     |
                                    FireLink.Database.Catalog  (databases.ini)
                                                     |
                                    FireLink.Database.Intf     (IDatabaseManager)
                                                     |
                                    FireLink.Database.FireDAC  (one class per Type)
                                                     |
                                                  FireDAC
```

Each layer depends only on the ones below it. The tools know nothing of FireDAC, and the database units know nothing
of MCP.

## The units

### `FireLink.Config`

`TServerConfigurator.ConfigureServer` configures a `TMCPServer`. Both programs call it, so any change applies to both
transports. It sets:

- the name and version;
- the server instructions (`SERVER_INSTRUCTIONS`);
- the capabilities: tools, resources, prompts, completions;
- the content writers and CORS;
- the classes to register;
- the `IMCPLegacyConfig` plugin, which answers the pre-2026 `initialize` handshake.

At startup it also creates `databases.ini` if it is missing and seals any `plain:` password.

### `FireLink.Database.Intf`

The contract the MCP layer depends on:

- **`IDatabaseManager`.** `Configure`, `Open`, `Close`, `ExecuteQuery`, `ExecuteCommand`, `Cancel`, and the schema
  reads: `GetRelations`, `GetColumns`, `GetTableConstraints`, `GetIndexes`, `GetObjectNames`, `GetObjectSource`.
- **Records.** The manager returns data, never formatted text: `TDBRelationInfo`, `TDBColumnInfo`,
  `TDBTableConstraints`, `TDBIndexInfo`, `TDBQueryResult` and the others.
- **`TDatabaseFactory`.** A registry from a `Type=` key to a manager class.

### `FireLink.Database.FireDAC`

`TFireDACDatabaseManager` implements the contract, with one subclass per database type.

- **Generic reads.** The structure (relations, columns, keys, indexes) comes from FireDAC metadata (`GetTableNames`,
  `TFDMetaInfoQuery`), which works on every database.
- **Dialect hooks.** What FireDAC does not expose comes from overridable hooks that return a catalog query; an empty
  hook means "not supported". This covers comments, procedures, triggers, packages, source, index expressions and
  partial-index filters.
- **Firebird** goes further: it reads columns from the system catalog, to show domains, and rebuilds the procedure
  and trigger DDL headers.

The unit's `initialization` registers every type with the factory. This is why it must stay in both programs' uses
clauses even though nothing references it.

### `FireLink.Database.Catalog`

Reads `%USERPROFILE%\.FireLink\databases.ini`.

- **`Open(name)`.** Turns a section into an open manager. The meta keys `Type`, `Password`, `Description` and
  `Writes` are FireLink's own; every other key becomes a FireDAC parameter.
- **Passwords.** Resolves the `env:`, `plain:` and `dpapi:` schemes, and seals `plain:` passwords into `dpapi:`.
- **Write policy.** Parses `Writes` into `TWritePolicy`.
- **First run.** `EnsureConfigFile` writes the commented template on first run. Its `CONFIG_TEMPLATE` constant is the
  single source of that text.

### `FireLink.Database.Tools`

`TDatabaseTools` holds the `[McpTool]` methods.

- **Answers.** Each read tool returns `TMCPResponse<T>`: a result record (the `outputSchema`, sent as
  `structuredContent`) plus readable text formatted in this unit. Errors are `isError` results, never exceptions,
  except a cancellation.
- **`execute_command`** applies the write policy. With `confirm`, it asks through an MRTR input request, and the
  signed `requestState` ties the answer to the statement.
- **Context.** `[Context]` fields give the tools the request, the client's capabilities, and the progress,
  cancellation and log channels.

### `FireLink.Database.Resources`

Resources, the `explore_database` prompt and completions.

- **Resources** call the tools and return their text, so the two never disagree.
- **Completions** read names from the ini and the live schema.

## A request, end to end

`execute_query` on database `sales`:

1. MCPConnect decodes the JSON-RPC call and invokes `TDatabaseTools.ExecuteQuery`, with the `[Context]` fields
   injected.
2. The tool asks the catalog to `Open('sales')`. The catalog reads the section, resolves the password, creates the
   `postgres` manager through the factory, configures it and connects.
3. The tool links the request's cancellation to the manager's `Cancel`, then calls `ExecuteQuery` with a callback
   that reports progress every 100 rows.
4. The manager runs the query with FireDAC and returns a `TDBQueryResult`.
5. The tool logs the statement and its timing, builds the structured answer and the text, and returns them.
6. The manager is reference-counted: it closes when the tool is done with it.

Connections are opened per request. Nothing is cached between calls, so an edit to `databases.ini` takes effect on the
next request.

## Design rules

- **The MCP layer never sees FireDAC types.** New backends plug in behind `IDatabaseManager`; see
  [extending.md](extending.md).
- **Managers return data, and the tools format it.** Text and structured output come from the same records.
- **Passwords never leave the catalog.** No tool reads the `Password` key.
- **The DPAPI entropy string stays `'DelphiMCP'`.** Changing it would make every sealed password unreadable.
