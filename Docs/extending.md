# Adding a database backend

The MCP layer depends only on `IDatabaseManager` (in `FireLink.Database.Intf.pas`). A new backend is a class that
implements it, plus one line that registers it under a `Type=` key. No tool, resource or configuration code changes.

There are two ways to do it.

## A FireDAC database (the usual case)

If FireDAC has a driver for the engine, subclass `TFireDACDatabaseManager` in `FireLink.Database.FireDAC.pas`. You get
queries, commands, cancellation, progress and the generic schema reads (tables, views, columns, keys, indexes) for
free. You add only what is specific to the dialect.

1. **Link the driver.** Add its `FireDAC.Phys.*` unit to the uses clause.
2. **Declare a subclass** that sets the driver ID.
3. **Override the hooks** the database supports. Each returns a SQL query against the system catalog, or an empty
   string for "not supported":

   | Hook | Used by |
   |---|---|
   | `SQLObjectNames` | `list_procedures`, `list_triggers`, `list_packages` |
   | `SQLObjectSource` | `get_source` |
   | `SQLRelationComments` | Comments in `list_tables` and `list_views` |
   | `SQLColumnComments` | Column comments in the metadata tools |
   | `SQLIndexComments` | Index comments |
   | `SQLIndexExpressions` | The expression of a functional index |
   | `SQLIndexFilters` | The filter of a partial index |

   Look at `TPostgresDatabaseManager` or `TOracleDatabaseManager` for complete examples, and at the base class for the
   columns each query must return.
4. **Register it** in the unit's `initialization`:

   ```pascal
   TDatabaseFactory.Register('db2', TDB2DatabaseManager);
   ```

5. **Use it** from a `databases.ini` section with `Type=db2`.

When the catalog query alone is not enough, override the higher-level method instead. Firebird overrides
`GetColumns`, to show domains, and `GetObjectSource`, to rebuild the DDL header.

## Another data-access library

To use something other than FireDAC (UniDAC, for example):

1. Create a new unit, for example `FireLink.Database.UniDAC.pas`, with a class derived from `TDatabaseManagerBase`
   that implements every `IDatabaseManager` method.
2. Register its type keys in the unit's `initialization`.
3. Add the unit to **both** `.dpr` uses clauses and both `.dproj` files. Nothing else references it, so without it the
   linker drops the unit and its registrations.

`Cancel` must be safe to call from another thread while a statement runs. `ExecuteQuery` should call its rows callback
as it fetches, so the tool can report progress and stop early.

## Checklist

- [ ] The new class is registered, and the unit is in both programs.
- [ ] Every query from a hook was tried against a real server.
- [ ] Unsupported features return an empty hook, so users get a clear "not supported" error.
- [ ] The tables in [databases.md](databases.md), the `Type` list in `CONFIG_TEMPLATE` (`FireLink.Database.Catalog.pas`)
      and the dialect list in `SERVER_INSTRUCTIONS` (`FireLink.Config.pas`) mention the new type.
- [ ] If the engine can run in-process, as SQLite does, add tests in `Tests\`. Otherwise, document how it was tested.
