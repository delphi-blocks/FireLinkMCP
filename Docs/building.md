# Building and testing

## Requirements

- **RAD Studio / Delphi 13** (BDS 37.0), Win32 target.
- **[MCPConnect](https://github.com/delphi-blocks/MCPConnect)**, checked out **next to** this repository:

  ```text
  <any folder>\
    FireLinkMCP\    this repository
    MCPConnect\     MCPConnect (revision 2026-07-28)
  ```

  MCPConnect brings its own `Libs` (JRPC, Neon, Logify, JWT, WalKey). The projects find everything through their unit
  search path, so nothing has to be added to the IDE library path.

## Build

From the IDE, open `Source\FireLinkMCPGroup.groupproj` and build both projects.

From the command line:

```powershell
$env:BDS = "C:\Program Files (x86)\Embarcadero\Studio\37.0"
msbuild Source\FireLinkMCPGroup.groupproj /t:Build /p:config=Debug /p:platform=Win32
```

To build one program only:

```powershell
msbuild Source\Stdio\FireLinkMCP.dproj    /t:Build /p:config=Release /p:platform=Win32
msbuild Source\Indy\FireLinkMCPIndy.dproj /t:Build /p:config=Release /p:platform=Win32
```

The `.res` files are not in the repository. The IDE generates the project resources, and `FireLink_version.res` is
compiled from `Source\FireLink_version.rc`, which holds the version number.

## Test

The DUnitX suite is `Tests\FireLink.Tests.Framework.dproj`. It needs no database server: SQLite is linked into the
executable, and each test works on temporary files.

```powershell
msbuild Tests\FireLink.Tests.Framework.dproj /t:Build /p:config=Debug /p:platform=Win32 /p:DCC_Define=CI
Tests\Bin\FireLink.Tests.Framework.exe --exitbehavior:Continue
```

`CI` stops the runner from waiting for Enter at the end. To run one fixture or test, use
`--run:FireLink.Tests.Server.TServerTest` or a full test name.

| Unit | Covers |
|---|---|
| `FireLink.Tests.Catalog` | The config template, sections, `Writes=`, `Open` errors, password sealing |
| `FireLink.Tests.SQLite` | The FireDAC manager: queries, commands, schema reads, indexes, triggers, progress, cancellation |
| `FireLink.Tests.Tools` | The tools called directly, including the confirmation round trip of `execute_command` |
| `FireLink.Tests.Server` | A real MCP server: output schemas, resources, completions, the prompt, the server instructions |
| `FireLink.Tests.Common` | Shared helpers: a private `USERPROFILE` per test, and the sample schema |

The tests never touch your own `databases.ini`: `TTestHome` points `USERPROFILE` at a temporary folder for each test.

### Adding a test unit

Add it to both the `.dpr` uses clause and the `.dproj` `DCCReference` list. A unit that talks to the server through
JSON-RPC also needs `MCPConnect.MCP.Server.Api` in its uses clause. Without it, the API classes are not linked and
every method answers "method not found".

## Conventions

- **Header.** Every source file starts with the standard comment box (project, copyright, repository URL,
  `SPDX-License-Identifier: MIT`). Copy it from an existing unit.
- **Style.** Follow the team style: `T`/`F`/`A`/`L` prefixes, inline `var`, XML-doc comments on public members.
- **Encoding.** Keep source files ASCII or UTF-8, with CRLF line endings. Keep string literals ASCII, the server
  instructions included.
