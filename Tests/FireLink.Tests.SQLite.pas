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

unit FireLink.Tests.SQLite;

interface

uses
  System.SysUtils, System.JSON, System.Generics.Collections,
  DUnitX.TestFramework,

  FireLink.Tests.Common,
  FireLink.Database.Intf;

type
  /// <summary>
  ///   The FireDAC manager against a real SQLite file. SQLite is linked statically, so these tests need no server and
  ///   no client library, and they exercise the DB-agnostic metadata path plus the SQLite dialect hooks.
  /// </summary>
  [TestFixture]
  TSQLiteManagerTest = class
  private
    FHome: TTestHome;
    FManager: IDatabaseManager;

    function FindIndex(const AName: string; out AIndex: TDBIndexInfo): Boolean;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestTheFactoryKnowsEveryBackend;

    [Test]
    procedure TestExecuteQueryReturnsRowsAsJson;

    [Test]
    procedure TestExecuteQueryHonoursMaxRows;

    [Test]
    procedure TestExecuteQueryWritesNullAsNull;

    [Test]
    procedure TestExecuteCommandReportsRowsAffected;

    [Test]
    procedure TestABadStatementRaises;

    [Test]
    procedure TestGetRelationsListsTables;

    [Test]
    procedure TestGetRelationsListsViews;

    [Test]
    procedure TestGetColumnsReadsNullability;

    [Test]
    procedure TestGetColumnsOfAView;

    [Test]
    procedure TestPrimaryKey;

    [Test]
    procedure TestForeignKey;

    [Test]
    procedure TestUniqueIndex;

    [Test]
    procedure TestPartialIndexFilter;

    [Test]
    procedure TestExpressionIndex;

    [Test]
    procedure TestTriggerNames;

    [Test]
    procedure TestTriggerNamesFilteredByTable;

    [Test]
    procedure TestTriggerSource;

    [Test]
    procedure TestProceduresAreUnsupported;

    [Test]
    procedure TestQueryReportsItsColumns;

    [Test]
    procedure TestQueryReportsTruncation;

    [Test]
    procedure TestRowsCallbackHearsTheFinalCount;

    [Test]
    procedure TestRowsCallbackReportsEveryHundredRows;

    [Test]
    procedure TestRaisingFromTheRowsCallbackAbandonsTheQuery;

    [Test]
    procedure TestCancelWithNothingRunningIsHarmless;

    [Test]
    procedure TestCancelInterruptsARunningQuery;
  end;

implementation

uses
  System.Classes, System.Diagnostics;

const
  /// <summary>
  ///   A query SQLite needs many seconds for: counting a recursive sequence of a few hundred million numbers.
  /// </summary>
  SLOW_QUERY = 'WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM c WHERE x < 500000000) ' +
    'SELECT COUNT(*) AS n FROM c';

  /// <summary>
  ///   250 rows, enough to cross the 100-row progress step twice.
  /// </summary>
  MANY_ROWS = 'WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM c WHERE x < 250) SELECT x FROM c';

procedure TSQLiteManagerTest.Setup;
begin
  FHome := TTestHome.Create;
  FManager := OpenSQLite(FHome.PathOf('sample.db'));
  CreateSampleSchema(FManager);
end;

procedure TSQLiteManagerTest.TearDown;
begin
  if Assigned(FManager) then
    FManager.Close;
  FManager := nil;
  FreeAndNil(FHome);
end;

function TSQLiteManagerTest.FindIndex(const AName: string; out AIndex: TDBIndexInfo): Boolean;
begin
  Result := False;
  for var LTable in ['customers', 'orders'] do
    for var LIndex in FManager.GetIndexes(LTable) do
      if SameText(LIndex.Name, AName) then
      begin
        AIndex := LIndex;
        Exit(True);
      end;
end;

function RelationNames(const ARelations: TArray<TDBRelationInfo>): string;
begin
  Result := '';
  for var LRelation in ARelations do
    Result := Result + '|' + LRelation.Name.ToLower;
  Result := Result + '|';
end;

procedure TSQLiteManagerTest.TestTheFactoryKnowsEveryBackend;
begin
  for var LKey in ['firebird', 'postgres', 'sqlite', 'mysql', 'mssql', 'oracle'] do
    Assert.IsTrue(TDatabaseFactory.IsRegistered(LKey), LKey + ' is not registered');
end;

procedure TSQLiteManagerTest.TestExecuteQueryReturnsRowsAsJson;
begin
  var LJson := TJSONObject.ParseJSONValue(
    FManager.ExecuteQuery('SELECT id, name FROM customers ORDER BY id', 100).Rows) as TJSONArray;
  try
    Assert.IsNotNull(LJson);
    Assert.AreEqual(3, LJson.Count);
    Assert.AreEqual('Alice', (LJson.Items[0] as TJSONObject).GetValue<string>('name'));
    Assert.AreEqual(3, (LJson.Items[2] as TJSONObject).GetValue<Integer>('id'));
  finally
    LJson.Free;
  end;
end;

procedure TSQLiteManagerTest.TestExecuteQueryHonoursMaxRows;
begin
  var LJson := TJSONObject.ParseJSONValue(FManager.ExecuteQuery('SELECT * FROM customers', 2).Rows) as TJSONArray;
  try
    Assert.AreEqual(2, LJson.Count);
  finally
    LJson.Free;
  end;
end;

procedure TSQLiteManagerTest.TestExecuteQueryWritesNullAsNull;
begin
  var LJson := TJSONObject.ParseJSONValue(
    FManager.ExecuteQuery('SELECT email FROM customers WHERE id = 3', 10).Rows) as TJSONArray;
  try
    Assert.IsTrue((LJson.Items[0] as TJSONObject).GetValue('email') is TJSONNull);
  finally
    LJson.Free;
  end;
end;

procedure TSQLiteManagerTest.TestExecuteCommandReportsRowsAffected;
begin
  Assert.AreEqual(2, FManager.ExecuteCommand('UPDATE customers SET name = name || ''!'' WHERE id <= 2'));
  Assert.AreEqual(0, FManager.ExecuteCommand('DELETE FROM customers WHERE id = 999'));
end;

procedure TSQLiteManagerTest.TestABadStatementRaises;
begin
  Assert.WillRaise(
    procedure
    begin
      FManager.ExecuteQuery('SELECT * FROM no_such_table', 10);
    end);
end;

procedure TSQLiteManagerTest.TestGetRelationsListsTables;
begin
  var LNames := RelationNames(FManager.GetRelations(rkTable));

  Assert.Contains(LNames, '|customers|');
  Assert.Contains(LNames, '|orders|');
  Assert.DoesNotContain(LNames, '|v_open_orders|');
end;

procedure TSQLiteManagerTest.TestGetRelationsListsViews;
begin
  var LNames := RelationNames(FManager.GetRelations(rkView));

  Assert.Contains(LNames, '|v_open_orders|');
  Assert.DoesNotContain(LNames, '|customers|');
end;

procedure TSQLiteManagerTest.TestGetColumnsReadsNullability;
begin
  var LColumns := FManager.GetColumns(rkTable, 'customers');

  Assert.AreEqual(3, Length(LColumns));
  Assert.AreEqual('name', LColumns[1].Name.ToLower);
  Assert.IsFalse(LColumns[1].Nullable, 'name is NOT NULL');
  Assert.AreEqual('email', LColumns[2].Name.ToLower);
  Assert.IsTrue(LColumns[2].Nullable, 'email is nullable');
  Assert.IsNotEmpty(LColumns[2].DataType);
end;

procedure TSQLiteManagerTest.TestGetColumnsOfAView;
begin
  var LColumns := FManager.GetColumns(rkView, 'v_open_orders');

  Assert.AreEqual(3, Length(LColumns));
  Assert.AreEqual('customer_id', LColumns[1].Name.ToLower);
end;

procedure TSQLiteManagerTest.TestPrimaryKey;
begin
  var LConstraints := FManager.GetTableConstraints('orders');

  Assert.AreEqual(1, Length(LConstraints.PrimaryKey));
  Assert.AreEqual('id', LConstraints.PrimaryKey[0].ToLower);
end;

procedure TSQLiteManagerTest.TestForeignKey;
begin
  var LConstraints := FManager.GetTableConstraints('orders');

  Assert.AreEqual(1, Length(LConstraints.ForeignKeys));
  Assert.AreEqual('customers', LConstraints.ForeignKeys[0].RefTable.ToLower);
  Assert.AreEqual('customer_id', LConstraints.ForeignKeys[0].Columns[0].ToLower);
  Assert.AreEqual('id', LConstraints.ForeignKeys[0].RefColumns[0].ToLower);
end;

procedure TSQLiteManagerTest.TestUniqueIndex;
var
  LIndex: TDBIndexInfo;
begin
  Assert.IsTrue(FindIndex('ux_customers_email', LIndex), 'index not found');
  Assert.IsTrue(LIndex.Unique);
  Assert.IsFalse(LIndex.Primary);
  Assert.AreEqual('email', LIndex.Columns[0].ToLower);
end;

procedure TSQLiteManagerTest.TestPartialIndexFilter;
var
  LIndex: TDBIndexInfo;
begin
  Assert.IsTrue(FindIndex('ix_orders_open', LIndex), 'index not found');
  Assert.IsFalse(LIndex.Unique);
  Assert.Contains(LIndex.Filter, 'status');
  Assert.Contains(LIndex.Filter, 'open');
end;

procedure TSQLiteManagerTest.TestExpressionIndex;
var
  LIndex: TDBIndexInfo;
begin
  Assert.IsTrue(FindIndex('ix_customers_lower_name', LIndex), 'index not found');
  Assert.Contains(LIndex.Expression.ToLower, 'lower(name)');
end;

procedure TSQLiteManagerTest.TestTriggerNames;
begin
  var LNames := FManager.GetObjectNames(okTrigger, '');

  Assert.AreEqual(1, Length(LNames));
  Assert.AreEqual('trg_orders_ai', LNames[0]);
end;

procedure TSQLiteManagerTest.TestTriggerNamesFilteredByTable;
begin
  Assert.AreEqual(1, Length(FManager.GetObjectNames(okTrigger, 'orders')));
  Assert.AreEqual(0, Length(FManager.GetObjectNames(okTrigger, 'customers')));
end;

procedure TSQLiteManagerTest.TestTriggerSource;
begin
  var LSource := FManager.GetObjectSource(okTrigger, 'trg_orders_ai');

  Assert.Contains(LSource.ToUpper, 'CREATE TRIGGER');
  Assert.Contains(LSource, 'trg_orders_ai');
end;

procedure TSQLiteManagerTest.TestProceduresAreUnsupported;
begin
  Assert.WillRaise(
    procedure
    begin
      FManager.GetObjectNames(okProcedure, '');
    end);
end;

procedure TSQLiteManagerTest.TestQueryReportsItsColumns;
begin
  var LResult := FManager.ExecuteQuery('SELECT id, name, email FROM customers', 100);

  Assert.AreEqual(3, Length(LResult.Columns));
  Assert.AreEqual('id', LResult.Columns[0].Name);
  Assert.AreEqual('email', LResult.Columns[2].Name);
  Assert.IsNotEmpty(LResult.Columns[1].DataType);
  Assert.AreEqual(3, LResult.RowCount);
end;

procedure TSQLiteManagerTest.TestQueryReportsTruncation;
begin
  Assert.IsTrue(FManager.ExecuteQuery('SELECT * FROM customers', 2).Truncated, 'cut at 2 of 3 rows');
  Assert.IsFalse(FManager.ExecuteQuery('SELECT * FROM customers', 3).Truncated, 'exactly 3 of 3 rows');
  Assert.IsFalse(FManager.ExecuteQuery('SELECT * FROM customers', 100).Truncated);
end;

procedure TSQLiteManagerTest.TestRowsCallbackHearsTheFinalCount;
begin
  var LLast := -1;

  FManager.ExecuteQuery('SELECT * FROM customers', 100,
    procedure(ARows: Integer)
    begin
      LLast := ARows;
    end);

  Assert.AreEqual(3, LLast);
end;

procedure TSQLiteManagerTest.TestRowsCallbackReportsEveryHundredRows;
begin
  var LCalls := '';

  FManager.ExecuteQuery(MANY_ROWS, 1000,
    procedure(ARows: Integer)
    begin
      LCalls := LCalls + IntToStr(ARows) + ' ';
    end);

  Assert.AreEqual('100 200 250 ', LCalls);
end;

procedure TSQLiteManagerTest.TestRaisingFromTheRowsCallbackAbandonsTheQuery;
begin
  Assert.WillRaise(
    procedure
    begin
      FManager.ExecuteQuery(MANY_ROWS, 1000,
        procedure(ARows: Integer)
        begin
          raise EAbort.Create('stop');
        end);
    end, EAbort);
end;

procedure TSQLiteManagerTest.TestCancelWithNothingRunningIsHarmless;
begin
  FManager.Cancel;

  Assert.Contains(FManager.ExecuteQuery('SELECT COUNT(*) AS n FROM customers', 10).Rows, '3');
end;

procedure TSQLiteManagerTest.TestCancelInterruptsARunningQuery;
begin
  var LManager := FManager;
  var LCanceller := TThread.CreateAnonymousThread(
    procedure
    begin
      TThread.Sleep(300);
      LManager.Cancel;
    end);
  LCanceller.FreeOnTerminate := False;
  try
    var LWatch := TStopwatch.StartNew;
    LCanceller.Start;

    Assert.WillRaiseAny(
      procedure
      begin
        FManager.ExecuteQuery(SLOW_QUERY, 10);
      end);

    Assert.IsTrue(LWatch.ElapsedMilliseconds < 5000,
      Format('the query ran %d ms: the cancel did not interrupt it', [LWatch.ElapsedMilliseconds]));
  finally
    LCanceller.WaitFor;
    LCanceller.Free;
  end;

  // The connection stays usable after an interrupted statement
  Assert.Contains(FManager.ExecuteQuery('SELECT COUNT(*) AS n FROM customers', 10).Rows, '3');
end;

initialization
  TDUnitX.RegisterTestFixture(TSQLiteManagerTest);

end.
