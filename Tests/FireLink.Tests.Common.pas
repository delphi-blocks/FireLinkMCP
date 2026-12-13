{******************************************************************************}
{                                                                              }
{  FireLink MCP Server                                                         }
{                                                                              }
{  Copyright (c) 2026 - present  Delphi Building Blocks                        }
{                                                                              }
{  https://github.com/delphi-blocks/FireLinkMCP                                }
{                                                                              }
{  SPDX-License-Identifier: MIT                                                }
{                                                                              }
{******************************************************************************}

unit FireLink.Tests.Common;

interface

uses
  System.SysUtils, System.IOUtils,

  FireLink.Database.Intf;

type
  /// <summary>
  ///   A private home folder for one test: <c>USERPROFILE</c> points at a fresh temporary folder for as long as the
  ///   object lives, so the catalog reads and writes a <c>databases.ini</c> of the test's own and never the user's.
  /// </summary>
  TTestHome = class
  private
    FFolder: string;
    FSavedProfile: string;
  public
    constructor Create;
    destructor Destroy; override;

    /// <summary>
    ///   Writes AContent as <c>.FireLink\databases.ini</c> under the temporary home.
    /// </summary>
    procedure WriteIni(const AContent: string);

    /// <summary>
    ///   The current text of <c>.FireLink\databases.ini</c>.
    /// </summary>
    function ReadIni: string;

    /// <summary>
    ///   Creates the sample SQLite database (see <see cref="CreateSampleSchema"/>) under the temporary home and
    ///   returns its full path.
    /// </summary>
    function CreateSampleDatabase(const AFileName: string = 'sample.db'): string;

    /// <summary>
    ///   The full path of a file inside the temporary home.
    /// </summary>
    function PathOf(const AFileName: string): string;

    property Folder: string read FFolder;
  end;

/// <summary>
///   An opened SQLite manager on AFileName, created through the factory exactly as the catalog would.
/// </summary>
function OpenSQLite(const AFileName: string): IDatabaseManager;

/// <summary>
///   Builds the schema every SQLite test works on: two tables joined by a foreign key, a unique index, a partial
///   index, an expression index, a view and a trigger, plus three customers.
/// </summary>
procedure CreateSampleSchema(const AManager: IDatabaseManager);

implementation

uses
  System.Classes,
  Winapi.Windows;

const
  PROFILE_VAR = 'USERPROFILE';

{ TTestHome }

constructor TTestHome.Create;
begin
  inherited Create;
  FFolder := TPath.Combine(TPath.GetTempPath, 'FireLinkTests_' + TGUID.NewGuid.ToString.Trim(['{', '}']));
  TDirectory.CreateDirectory(FFolder);

  FSavedProfile := GetEnvironmentVariable(PROFILE_VAR);
  SetEnvironmentVariable(PROFILE_VAR, PChar(FFolder));
end;

destructor TTestHome.Destroy;
begin
  SetEnvironmentVariable(PROFILE_VAR, PChar(FSavedProfile));
  try
    TDirectory.Delete(FFolder, True);
  except
    // A file still held open (an SQLite handle not yet released) must not fail the test that owned it
  end;
  inherited;
end;

function TTestHome.PathOf(const AFileName: string): string;
begin
  Result := TPath.Combine(FFolder, AFileName);
end;

procedure TTestHome.WriteIni(const AContent: string);
begin
  var LFolder := TPath.Combine(FFolder, '.FireLink');
  TDirectory.CreateDirectory(LFolder);
  TFile.WriteAllText(TPath.Combine(LFolder, 'databases.ini'), AContent, TEncoding.ANSI);
end;

function TTestHome.ReadIni: string;
begin
  Result := TFile.ReadAllText(TPath.Combine(TPath.Combine(FFolder, '.FireLink'), 'databases.ini'));
end;

function TTestHome.CreateSampleDatabase(const AFileName: string): string;
begin
  Result := PathOf(AFileName);
  var LManager := OpenSQLite(Result);
  CreateSampleSchema(LManager);
  LManager.Close;
end;

function OpenSQLite(const AFileName: string): IDatabaseManager;
var
  LParams: TStringList;
begin
  LParams := TStringList.Create;
  try
    LParams.Values['Database'] := AFileName;
    Result := TDatabaseFactory.CreateFor('sqlite');
    Result.Configure('test', LParams);
    Result.Open;
  finally
    LParams.Free;
  end;
end;

procedure CreateSampleSchema(const AManager: IDatabaseManager);
const
  DDL: array [0 .. 10] of string = (
    'CREATE TABLE customers (id INTEGER PRIMARY KEY, name TEXT NOT NULL, email TEXT)',
    'CREATE TABLE orders (id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES customers(id), ' +
      'total REAL, status TEXT)',
    'CREATE UNIQUE INDEX ux_customers_email ON customers(email)',
    'CREATE INDEX ix_orders_open ON orders(customer_id) WHERE status = ''open''',
    'CREATE INDEX ix_customers_lower_name ON customers(lower(name))',
    'CREATE VIEW v_open_orders AS SELECT id, customer_id, total FROM orders WHERE status = ''open''',
    'CREATE TRIGGER trg_orders_ai AFTER INSERT ON orders BEGIN SELECT 1; END',
    'INSERT INTO customers (id, name, email) VALUES (1, ''Alice'', ''alice@example.com'')',
    'INSERT INTO customers (id, name, email) VALUES (2, ''Bob'', ''bob@example.com'')',
    'INSERT INTO customers (id, name, email) VALUES (3, ''Carol'', NULL)',
    'INSERT INTO orders (id, customer_id, total, status) VALUES (1, 1, 10.5, ''open'')'
  );
begin
  for var LStatement in DDL do
    AManager.ExecuteCommand(LStatement);
end;

end.
