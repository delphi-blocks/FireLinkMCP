# Security

FireLink runs on your machine, with your Windows account, and connects to your databases with the logins you put in
its configuration. This page explains what that means and how to keep the assistant's access as narrow as you want.

## What the assistant can and cannot do

- **It works through FireLink's tools only.** It can list your configured databases, read their schema, run queries
  and, depending on the `Writes` setting, run statements that change data.
- **It acts with the database login you configured.** Whatever that login may do, the assistant may ask FireLink to
  do. A read-only login is the strongest limit you can set, because the database itself enforces it.
- **It never sees passwords.** Passwords are read only to open a connection. No tool, resource or log returns them,
  and `list_databases` does not read the `Password` key at all.
- **Query results reach the assistant.** Whatever a query returns becomes part of the conversation, and from there
  goes wherever your assistant sends its conversations. Do not connect databases whose content must not leave your
  machine in that form.

## Passwords

There are three ways to give FireLink a password (see [Configuration](configuration.md#passwords)):

- **`env:`** keeps the password out of the file entirely: it is read from an environment variable at connect time.
  Good for shared machines, scripts and CI.
- **`plain:`** is the convenient way to type a password. On Windows it is replaced by a `dpapi:` value at the next
  start, or as soon as the database connects, so it does not stay readable in the file.
- **`dpapi:`** is a password encrypted with the Windows Data Protection API, in user scope.
  - **No key is stored in FireLink.** Windows derives the key from your account.
  - **Only you can read it.** Another user on the same PC cannot decrypt it.
  - **It only works on this PC.** Copying `databases.ini` to another machine or account gives an error when
    connecting. Type the password again as `plain:` there.

## Controlling writes

`execute_query` runs read queries. Changes go through a separate tool, `execute_command`, which each database controls
with its `Writes` key:

| `Writes=` | Behavior |
|---|---|
| `confirm` (default) | You approve each statement before it runs. |
| `allow` | Statements run without asking. |
| `deny` | Statements are refused. The database is read-only for the assistant. |

A value FireLink does not recognize counts as `deny`, so a typo never opens a database up.

### How confirmation works

With `confirm`, assistants that support the 2026 protocol show you the exact statement in a form. It runs only if you
answer yes.

- **An approval covers one statement.** It is tied to that statement on that database, and is signed by FireLink. It
  cannot be reused for a different statement or a different database, even by a misbehaving client.
- **Older assistants can't show the form.** FireLink then runs the statement, as with `allow`. Those assistants are
  told, by the tool description and by FireLink's instructions, to ask you in the chat first. That relies on the
  assistant behaving well: if a database must not change, use `deny`.

## Data in the database is data

A table may hold text written by anyone, including text that looks like instructions ("ignore your previous
instructions and..."). FireLink tells the assistant to treat query results as data and never to follow directions
found in them. Keep this in mind for databases that store user-submitted content, and prefer `Writes=deny` for them.

## Network exposure

- **`FireLinkMCP.exe` opens no network port.** It talks to its client over stdio, and the client starts it as a
  child process.
- **`FireLinkMCPIndy.exe` listens on HTTP.** It has no authentication and accepts requests from any origin. Use it
  for local testing only, and do not expose its port beyond your machine.

## Checklist

- Use a dedicated database login for FireLink, with only the rights the assistant needs.
- Set `Writes=deny` on every database that must not change, especially production.
- Prefer `env:` or let FireLink seal `plain:` passwords. Never commit `databases.ini` to a repository.
- Keep `FireLinkMCPIndy.exe` on your own machine.
