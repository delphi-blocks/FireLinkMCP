# FireLink MCP documentation

FireLink is an [MCP](https://modelcontextprotocol.io) server that gives an AI assistant access to the databases on
your machine. The assistant can run SQL and explore the schema: tables, views, columns, keys, indexes, procedures,
triggers and packages. The data never leaves your computer except as the answers you see in the conversation.

It is written in Delphi and uses FireDAC for database access and
[MCPConnect](https://github.com/delphi-blocks/MCPConnect) for the protocol. It speaks MCP revision 2026-07-28 and
still answers clients built for earlier revisions.

## For users

| Page | Read it to |
|---|---|
| [Getting started](getting-started.md) | Install FireLink, connect your assistant and ask your first question |
| [Configuration](configuration.md) | Add databases to `databases.ini`: every key, with an example for each database type |
| [Security](security.md) | Understand how passwords are stored, how writes are controlled, and how to limit what the assistant can do |
| [Tools](tools.md) | Look up every tool the assistant can call, with its arguments and answer |
| [Resources, completion and prompts](resources.md) | Attach your schema to a conversation and use the ready-made prompt |
| [Supported databases](databases.md) | See which databases are supported and what is specific to each |
| [Troubleshooting](troubleshooting.md) | Fix the common errors |
| [What's new](whats-new-2026.md) | Read what changed in the 2026 release |

## For developers

| Page | Read it to |
|---|---|
| [Architecture](architecture.md) | Learn how the code is organized and how a request flows through it |
| [Adding a database backend](extending.md) | Support a new database engine |
| [Building and testing](building.md) | Build both executables and run the test suite |
| [Porting to MCPConnect 2026](porting-2026-developer.md) | Read the technical changes of the 2026 port |
| [MCP 2026 improvements](mcp-2026-improvements.md) | Read the original plan, with the reasoning behind each feature |

## At a glance

```text
 AI client (Claude Code, Claude Desktop, Cursor, ...)
        |  MCP over stdio  (FireLinkMCP.exe)
        |  or HTTP         (FireLinkMCPIndy.exe)
        v
 FireLink  --- reads --->  %USERPROFILE%\.FireLink\databases.ini
        |
        v  FireDAC
 Firebird | PostgreSQL | Oracle | SQLite | MySQL | SQL Server
```
