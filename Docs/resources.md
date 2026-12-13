# Resources, completion and prompts

Besides tools, FireLink offers three MCP features that assistants show in their own way, typically as an "attach" or
"@" menu and a list of prompts.

## Resources

A resource is a piece of read-only text the client can attach to a conversation. FireLink exposes your schema as
resources:

| URI | Content |
|---|---|
| `firelink://databases` | The configured databases |
| `firelink://{database}/tables` | The tables, each with its comment |
| `firelink://{database}/views` | The views, each with its comment |
| `firelink://{database}/tables/{table}` | One table: columns, primary key, foreign keys **and** indexes |
| `firelink://{database}/views/{view}` | One view: its columns |
| `firelink://{database}/source/{kind}/{name}` | The DDL of a `procedure`, `trigger` or `package` |

- **Same text as the tools.** A resource holds exactly the text of the matching tool. The table resource combines
  `get_table_metadata` and `list_indexes`.
- **Errors.** Reading something that does not exist, such as a missing table, gives an error instead of empty
  content.
- **Special characters in names.** Names with spaces or other special characters are URL-encoded in the URI:
  `firelink://sales/tables/order%20lines`.

Attaching a table gives the assistant its structure before it writes a single query, which saves round trips and
mistakes.

## Completion

While you fill in a resource URI or a prompt argument, clients that support completion suggest values as you type:

| Placeholder | Suggestions |
|---|---|
| `{database}` | The section names in `databases.ini` |
| `{table}`, `{view}` | The tables or views of the database already chosen |
| `{kind}` | `procedure`, `trigger`, `package` |
| `{name}` | The objects of that kind in the database already chosen |

- **Matching.** Suggestions match the start of what you typed, ignoring case.
- **No database chosen.** Table, view and object names are read live from the database, so they need the database
  to be chosen first. Until then, or when the database cannot be reached, the list is empty.

## Prompts

### `explore_database`

| Argument | Meaning |
|---|---|
| `database` | The database to explore. It completes like `{database}` above. |

The prompt asks the assistant to map out the database using the read tools only:

- the tables and views;
- how they relate through their keys;
- what the main tables hold.

It is a good first step with a database you do not know. It never changes anything.
