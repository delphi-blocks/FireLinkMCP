# Getting started

This page takes you from download to a first answer about one of your databases.

## 1. Install

1. Download `FireLinkMCP.exe` from the [latest release](https://github.com/delphi-blocks/FireLinkMCP/releases).
2. Put it in a folder of your choice, for example `C:\Tools\FireLinkMCP\`.

FireLink is a single executable with no installer. SQLite support is built in. Other databases need their usual
client library; see [Supported databases](databases.md).

## 2. Connect your assistant

FireLink works with any MCP client: Claude Code, Claude Desktop, Cursor, Windsurf, Continue and others. The client
launches FireLink itself, so you only need to tell it where the executable is. The configuration block is the same in
every client; only the file it goes in differs.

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

For **Claude Code**, put it in `.mcp.json` at the root of a project, or in `%USERPROFILE%\.claude\settings.json` to
use FireLink everywhere. Restart the client afterwards.

## 3. Add a database

On its first start, FireLink creates `%USERPROFILE%\.FireLink\databases.ini`. The file is fully commented and holds
an example for each database type, all disabled.

Add a section for your database. The section name is the name the assistant uses for it. The quickest test is a SQLite
file:

```ini
[localdb]
Type=sqlite
Database=C:\data\app.db
Description=My application's local database
```

For a database server, add the connection keys and a password:

```ini
[sales]
Type=postgres
Server=localhost
Port=5432
Database=sales
User_Name=reporting
Password=plain:my-secret
Description=Sales data (read-only login)
Writes=deny
```

The `plain:` password does not stay readable: FireLink encrypts it in place the next time it starts. See
[Configuration](configuration.md) for every key and [Security](security.md) for the password options.

FireLink reads the file on every request, so a new section works without restarting the client.

## 4. Ask

Try questions like these:

- "Which databases can you see?"
- "What tables are in sales, and how do they relate?"
- "How many orders did we get last month, by region?"
- "Show me the source of the trigger on the invoices table."

The assistant looks up the real table and column names before writing a query, and writes SQL in the dialect of
each database.

If the assistant is asked to change data, what happens depends on the database's `Writes` setting. By default you are
asked to approve each statement. See [Security](security.md).

## Running over HTTP

`FireLinkMCPIndy.exe` is the same server over HTTP instead of stdio. It opens a small window where you choose the
port (8080 by default) and start or stop the listener. Use it to test FireLink from a browser or an HTTP MCP client;
for everyday use with a desktop assistant, use `FireLinkMCP.exe`.
