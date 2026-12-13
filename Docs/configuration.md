# Configuration

All configuration lives in one file: `%USERPROFILE%\.FireLink\databases.ini`. It is outside the program folder, so
upgrading FireLink never touches it.

- FireLink creates the file, with commented examples, the first time it starts. An existing file is never overwritten.
- FireLink reads the file on each request, so changes apply without restarting.
- Lines starting with `;` are comments.

## Sections

Each `[section]` is one database. The section name is the name the assistant uses in every request, and the name
`list_databases` shows. Pick something short and meaningful: `sales`, `crm_test`, `localdb`.

## Keys

FireLink consumes four keys itself. Every other key goes to FireDAC as a connection parameter.

| Key | Required | Meaning |
|---|---|---|
| `Type` | Yes | The database type: `sqlite`, `firebird`, `postgres`, `mysql`, `mssql` or `oracle` |
| `Password` | No | The password, with a scheme prefix: `env:`, `plain:` or `dpapi:`. See [Passwords](#passwords). |
| `Description` | No | Free text shown by `list_databases`. It helps the assistant pick the right database. |
| `Writes` | No | What the assistant may change: `confirm` (default), `allow` or `deny`. See [Security](security.md#controlling-writes). |

### Connection parameters

Any other key is passed unchanged to FireDAC: `Server`, `Port`, `Database`, `User_Name`, `Protocol`,
`CharacterSet` and so on. The available keys depend on the database; see the FireDAC documentation for each driver.

One of them has a special meaning:

`VendorLib` is the full path of the database's client library (`fbclient.dll`, `libpq.dll`, `oci.dll`,
`libmysql.dll`, ...). Set it when that DLL is neither on the `PATH` nor next to `FireLinkMCP.exe`.

- It must be a 32-bit DLL, like FireLink.
- FireLink checks that the file exists before connecting.
- It configures the driver, not a single connection, so it applies to every database of the same `Type`.

## Passwords

`Password` is optional: leave it out for SQLite, or for a server that uses Windows authentication. When present, the
value must start with a scheme. A value without one is rejected.

| Scheme | Example | Meaning |
|---|---|---|
| `env:` | `Password=env:PG_SALES_PWD` | Read from the environment variable `PG_SALES_PWD`. Nothing is stored in the file. |
| `plain:` | `Password=plain:my-secret` | Typed in clear. On Windows, FireLink replaces it with a `dpapi:` value automatically. |
| `dpapi:` | `Password=dpapi:AQAAANCMnd8B...` | Encrypted with Windows DPAPI for your user account on this PC. |

You never write a `dpapi:` value yourself. Type `plain:`, and FireLink seals it:

- at the next start, for every section in the file; or
- right after the first successful connection, for a section added while FireLink is running.

The rest of the file, comments included, is left as it is. A sealed password only works for the same Windows user on
the same PC. See [Security](security.md#passwords) for what that means when you move to another machine.

## Examples

The examples below cover each supported type.

### SQLite

```ini
[localdb]
Type=sqlite
Database=C:\data\app.db
Description=Local application database
```

### Firebird

```ini
[employees]
Type=firebird
Server=localhost
Database=C:\db\EMPLOYEE.FDB
User_Name=SYSDBA
Password=env:FB_EMPLOYEES_PWD
Protocol=TCPIP
CharacterSet=UTF8
Description=Firebird sample database
```

### PostgreSQL

```ini
[northwind]
Type=postgres
Server=localhost
Port=5432
Database=northwind
User_Name=postgres
Password=env:PG_MAIN_PWD
Description=Demo Northwind database
```

### Oracle

Oracle takes the **whole** connect identifier in `Database` and ignores `Server`. Use either a TNS alias from
`tnsnames.ora` or an Easy Connect string. Splitting the host and the service across `Server` and `Database` does not
connect.

```ini
[hr]
Type=oracle
Database=//dbhost:1521/ORCLPDB1
User_Name=HR
Password=env:ORA_HR_PWD
VendorLib=C:\instantclient_21_3\oci.dll
Description=Oracle sample schema
```

### MySQL / MariaDB

```ini
[shop]
Type=mysql
Server=localhost
Port=3306
Database=shop
User_Name=reporting
Password=plain:my-secret
```

### SQL Server

```ini
[erp]
Type=mssql
Server=SQLHOST\SQLEXPRESS
Database=ERP
User_Name=reporting
Password=env:ERP_PWD
```

## A read-only setup

For a database the assistant must only read, combine both layers of protection:

```ini
[production]
Type=postgres
Server=db.internal
Database=prod
User_Name=readonly_user
Password=env:PROD_RO_PWD
Writes=deny
Description=Production (read-only)
```

`Writes=deny` makes FireLink refuse every change. A login with read-only rights on the server makes the database
refuse them too, whatever happens in FireLink.
