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

unit FireLink.Tests.Tools;

interface

uses
  System.SysUtils, System.Rtti, System.TypInfo, System.JSON, System.Generics.Collections,
  DUnitX.TestFramework,

  MCPConnect.MCP.Response,
  MCPConnect.MCP.Types.Errors,
  MCPConnect.MCP.Types.Mrtr,
  MCPConnect.MCP.Types.Tools,
  MCPConnect.MCP.Types.Notifications,

  FireLink.Tests.Common,
  FireLink.Database.Tools;

type
  /// <summary>
  ///   The tool surface, called directly on an SQLite database configured through a private databases.ini. The
  ///   [Context] fields the server would inject are set through RTTI, so the tests decide what the client declared
  ///   and what it answered.
  /// </summary>
  [TestFixture]
  TDatabaseToolsTest = class
  private
    FHome: TTestHome;
    FTools: TDatabaseTools;
    FParams: TCallToolRequestParams;
    FCapabilities: TMCPDeclaredCapabilities;

    /// <summary>
    ///   Configures one SQLite database named "db" with the given Writes value ('' leaves the key out).
    /// </summary>
    procedure Configure(const AWrites: string);

    /// <summary>
    ///   Injects the request params and, when ACanElicit, capabilities that declare form elicitation.
    /// </summary>
    procedure InjectContext(ACanElicit: Boolean);

    /// <summary>
    ///   Puts the requestState and the user's answer of a retry into the injected params.
    /// </summary>
    procedure Answer(const AState, AResponseJson: string);

    /// <summary>
    ///   Runs execute_command and returns the payload text; fails the test when the payload is not text.
    /// </summary>
    function CommandText(const ASQL: string): string;

    /// <summary>
    ///   How many customers the sample database holds now.
    /// </summary>
    function CustomerCount: Integer;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestListDatabasesShowsTheWritesPolicy;

    [Test]
    procedure TestListDatabasesNeverShowsThePassword;

    [Test]
    procedure TestExecuteQueryReturnsJson;

    [Test]
    procedure TestExecuteQueryReportsErrorsAsText;

    [Test]
    procedure TestListTablesAndMetadata;

    [Test]
    procedure TestGetSourceRejectsAnUnknownObjectType;

    [Test]
    procedure TestCommandOnAnUnknownDatabase;

    [Test]
    procedure TestDenyRefusesTheStatement;

    [Test]
    procedure TestAllowRunsWithoutAsking;

    [Test]
    procedure TestConfirmFallsBackWhenTheClientCannotAsk;

    [Test]
    procedure TestConfirmAsksFirst;

    [Test]
    procedure TestConfirmRunsOnAYes;

    [Test]
    procedure TestConfirmDoesNotRunOnADecline;

    [Test]
    procedure TestConfirmDoesNotRunOnANo;

    [Test]
    procedure TestAYesCannotRunAnotherStatement;

    [Test]
    procedure TestAYesCannotRunOnAnotherDatabase;

    [Test]
    procedure TestAForgedStateIsRejected;

    [Test]
    procedure TestACancelledRequestRunsNoQuery;

    [Test]
    procedure TestACancelledRequestRunsNoCommand;

    [Test]
    procedure TestQueriesStillAnswerWithoutACancellation;
  end;

implementation

const
  DELETE_CAROL = 'DELETE FROM customers WHERE id = 3';
  ACCEPT_YES = '{"action":"accept","content":{"confirm":true}}';
  ACCEPT_NO = '{"action":"accept","content":{"confirm":false}}';
  DECLINE = '{"action":"decline"}';

procedure TDatabaseToolsTest.Setup;
begin
  FHome := TTestHome.Create;
  FTools := TDatabaseTools.Create;
end;

procedure TDatabaseToolsTest.TearDown;
begin
  FreeAndNil(FTools);
  FreeAndNil(FParams);
  FreeAndNil(FCapabilities);
  FreeAndNil(FHome);
end;

procedure TDatabaseToolsTest.Configure(const AWrites: string);
begin
  var LFile := FHome.CreateSampleDatabase;
  var LIni := '[db]'#13#10'Type=sqlite'#13#10'Database=' + LFile + #13#10'Description=Sample'#13#10;
  if AWrites <> '' then
    LIni := LIni + 'Writes=' + AWrites + #13#10;
  // A second database on the same file, to check a confirmation is bound to the database it was given for
  LIni := LIni + '[other]'#13#10'Type=sqlite'#13#10'Database=' + LFile + #13#10;
  FHome.WriteIni(LIni);
end;

procedure TDatabaseToolsTest.InjectContext(ACanElicit: Boolean);
var
  LContext: TRttiContext;
begin
  FParams := TCallToolRequestParams.Create;
  if ACanElicit then
    FCapabilities := TMCPDeclaredCapabilities.Create([TMCPClientCapability.Elicitation,
      TMCPClientCapability.ElicitationForm]);

  var LType := LContext.GetType(TDatabaseTools);
  LType.GetField('FParams').SetValue(FTools, FParams);
  LType.GetField('FCapabilities').SetValue(FTools, FCapabilities);
end;

procedure TDatabaseToolsTest.Answer(const AState, AResponseJson: string);
begin
  FParams.RequestState := AState;
  FParams.InputResponses.Clear;
  if AResponseJson <> '' then
  begin
    var LResponse := TInputResponse.Create;
    LResponse.Raw := TJSONObject.ParseJSONValue(AResponseJson);
    FParams.InputResponses.Add('run', LResponse);
  end;
end;

function TDatabaseToolsTest.CommandText(const ASQL: string): string;
begin
  var LResponse := FTools.ExecuteCommand('db', ASQL);
  try
    Assert.IsTrue(LResponse.Payload.IsType<string>, 'expected a text answer, got ' + string(LResponse.Payload.TypeInfo.Name));
    Result := LResponse.Payload.AsString;
  finally
    LResponse.Free;
  end;
end;

function TDatabaseToolsTest.CustomerCount: Integer;
begin
  var LJson := TJSONObject.ParseJSONValue(
    FTools.ExecuteQuery('db', 'SELECT COUNT(*) AS n FROM customers', '10')) as TJSONArray;
  try
    Result := (LJson.Items[0] as TJSONObject).GetValue<Integer>('n');
  finally
    LJson.Free;
  end;
end;

/// <summary>
///   Runs the first round of a confirmed execute_command and returns the requestState it asked the client to echo.
/// </summary>
function FirstRoundState(ATools: TDatabaseTools; const ADatabase, ASQL: string): string;
begin
  var LResponse := ATools.ExecuteCommand(ADatabase, ASQL);
  try
    Assert.IsTrue(LResponse.Payload.IsObject and (LResponse.Payload.AsObject is TInputRequiredResult),
      'the first round must ask the client');
    Result := (LResponse.Payload.AsObject as TInputRequiredResult).RequestState.GetValueOrDefault;
  finally
    LResponse.Free;
  end;
end;

procedure TDatabaseToolsTest.TestListDatabasesShowsTheWritesPolicy;
begin
  Configure('deny');

  var LText := FTools.ListDatabases;

  Assert.Contains(LText, 'name="db"');
  Assert.Contains(LText, 'writes=deny');
  Assert.Contains(LText, 'description=Sample');
  // [other] has no Writes key, so it defaults to confirm
  Assert.Contains(LText, 'writes=confirm');
end;

procedure TDatabaseToolsTest.TestListDatabasesNeverShowsThePassword;
begin
  FHome.WriteIni('[db]'#13#10'Type=postgres'#13#10'Password=env:TOP_SECRET_VAR'#13#10);

  Assert.DoesNotContain(FTools.ListDatabases, 'TOP_SECRET_VAR');
end;

procedure TDatabaseToolsTest.TestExecuteQueryReturnsJson;
begin
  Configure('');

  Assert.AreEqual(3, CustomerCount);
end;

procedure TDatabaseToolsTest.TestExecuteQueryReportsErrorsAsText;
begin
  Configure('');

  Assert.StartsWith('Query FAILED on "db"', FTools.ExecuteQuery('db', 'SELECT * FROM nothing_here', ''));
end;

procedure TDatabaseToolsTest.TestListTablesAndMetadata;
begin
  Configure('');

  Assert.Contains(FTools.ListTables('db'), 'customers');
  Assert.Contains(FTools.ListViews('db'), 'v_open_orders');

  var LMetadata := FTools.GetTableMetadata('db', 'orders');
  Assert.Contains(LMetadata, 'customer_id');
  Assert.Contains(LMetadata, 'Primary key');
  Assert.Contains(LMetadata, 'customers');
end;

procedure TDatabaseToolsTest.TestGetSourceRejectsAnUnknownObjectType;
begin
  Configure('');

  Assert.Contains(FTools.GetSource('db', 'function', 'x'), 'Unknown objectType');
end;

procedure TDatabaseToolsTest.TestCommandOnAnUnknownDatabase;
begin
  Configure('allow');
  InjectContext(True);

  var LResponse := FTools.ExecuteCommand('missing', DELETE_CAROL);
  try
    Assert.Contains(LResponse.Payload.AsString, 'no such database');
  finally
    LResponse.Free;
  end;
end;

procedure TDatabaseToolsTest.TestDenyRefusesTheStatement;
begin
  Configure('deny');
  InjectContext(True);

  Assert.StartsWith('Command REFUSED', CommandText(DELETE_CAROL));
  Assert.AreEqual(3, CustomerCount);
end;

procedure TDatabaseToolsTest.TestAllowRunsWithoutAsking;
begin
  Configure('allow');
  InjectContext(True);

  Assert.Contains(CommandText(DELETE_CAROL), 'Rows affected: 1');
  Assert.AreEqual(2, CustomerCount);
end;

procedure TDatabaseToolsTest.TestConfirmFallsBackWhenTheClientCannotAsk;
begin
  Configure('confirm');
  InjectContext(False);

  Assert.Contains(CommandText(DELETE_CAROL), 'Rows affected: 1');
  Assert.AreEqual(2, CustomerCount);
end;

procedure TDatabaseToolsTest.TestConfirmAsksFirst;
begin
  Configure('confirm');
  InjectContext(True);

  var LResponse := FTools.ExecuteCommand('db', DELETE_CAROL);
  try
    Assert.IsTrue(LResponse.Payload.AsObject is TInputRequiredResult);
    var LInput := LResponse.Payload.AsObject as TInputRequiredResult;
    Assert.IsNotEmpty(LInput.RequestState.GetValueOrDefault);
    Assert.IsTrue(LInput.InputRequests.ContainsKey('run'));
  finally
    LResponse.Free;
  end;
  Assert.AreEqual(3, CustomerCount, 'nothing may run before the user answers');
end;

procedure TDatabaseToolsTest.TestConfirmRunsOnAYes;
begin
  Configure('confirm');
  InjectContext(True);
  var LState := FirstRoundState(FTools, 'db', DELETE_CAROL);

  Answer(LState, ACCEPT_YES);

  Assert.Contains(CommandText(DELETE_CAROL), 'Rows affected: 1');
  Assert.AreEqual(2, CustomerCount);
end;

procedure TDatabaseToolsTest.TestConfirmDoesNotRunOnADecline;
begin
  Configure('confirm');
  InjectContext(True);
  var LState := FirstRoundState(FTools, 'db', DELETE_CAROL);

  Answer(LState, DECLINE);

  Assert.Contains(CommandText(DELETE_CAROL), 'NOT executed');
  Assert.AreEqual(3, CustomerCount);
end;

procedure TDatabaseToolsTest.TestConfirmDoesNotRunOnANo;
begin
  Configure('confirm');
  InjectContext(True);
  var LState := FirstRoundState(FTools, 'db', DELETE_CAROL);

  Answer(LState, ACCEPT_NO);

  Assert.Contains(CommandText(DELETE_CAROL), 'NOT executed');
  Assert.AreEqual(3, CustomerCount);
end;

procedure TDatabaseToolsTest.TestAYesCannotRunAnotherStatement;
begin
  Configure('confirm');
  InjectContext(True);
  var LState := FirstRoundState(FTools, 'db', 'DELETE FROM customers WHERE id = 999');

  Answer(LState, ACCEPT_YES);

  var LResponse := FTools.ExecuteCommand('db', 'DELETE FROM customers');
  try
    Assert.IsTrue(LResponse.Payload.AsObject is TCallToolResult);
    Assert.IsTrue((LResponse.Payload.AsObject as TCallToolResult).IsError.GetValueOrDefault);
  finally
    LResponse.Free;
  end;
  Assert.AreEqual(3, CustomerCount);
end;

procedure TDatabaseToolsTest.TestAYesCannotRunOnAnotherDatabase;
begin
  Configure('confirm');
  InjectContext(True);
  var LState := FirstRoundState(FTools, 'other', DELETE_CAROL);

  Answer(LState, ACCEPT_YES);

  var LResponse := FTools.ExecuteCommand('db', DELETE_CAROL);
  try
    Assert.IsTrue(LResponse.Payload.AsObject is TCallToolResult);
  finally
    LResponse.Free;
  end;
  Assert.AreEqual(3, CustomerCount);
end;

procedure TDatabaseToolsTest.TestAForgedStateIsRejected;
begin
  Configure('confirm');
  InjectContext(True);

  Answer('{"Database":"db","SQLHash":"whatever"}', ACCEPT_YES);

  var LResponse := FTools.ExecuteCommand('db', DELETE_CAROL);
  try
    Assert.IsTrue(LResponse.Payload.AsObject is TCallToolResult);
  finally
    LResponse.Free;
  end;
  Assert.AreEqual(3, CustomerCount);
end;

procedure TDatabaseToolsTest.TestACancelledRequestRunsNoQuery;
var
  LContext: TRttiContext;
begin
  Configure('');
  var LCancel := TMCPCancellation.Create;
  try
    LCancel.Cancel('client went away');
    LContext.GetType(TDatabaseTools).GetField('FCancel').SetValue(FTools, LCancel);

    Assert.WillRaise(
      procedure
      begin
        FTools.ExecuteQuery('db', 'SELECT * FROM customers', '10');
      end, EMCPRequestCancelled);
  finally
    LContext.GetType(TDatabaseTools).GetField('FCancel').SetValue(FTools, TValue.From<TMCPCancellation>(nil));
    LCancel.Free;
  end;
end;

procedure TDatabaseToolsTest.TestACancelledRequestRunsNoCommand;
var
  LContext: TRttiContext;
begin
  Configure('allow');
  var LCancel := TMCPCancellation.Create;
  try
    LCancel.Cancel;
    LContext.GetType(TDatabaseTools).GetField('FCancel').SetValue(FTools, LCancel);

    Assert.WillRaise(
      procedure
      begin
        FTools.ExecuteCommand('db', DELETE_CAROL).Free;
      end, EMCPRequestCancelled);
  finally
    LContext.GetType(TDatabaseTools).GetField('FCancel').SetValue(FTools, TValue.From<TMCPCancellation>(nil));
    LCancel.Free;
  end;
  Assert.AreEqual(3, CustomerCount, 'a cancelled request must not run its statement');
end;

procedure TDatabaseToolsTest.TestQueriesStillAnswerWithoutACancellation;
var
  LContext: TRttiContext;
begin
  Configure('');
  var LCancel := TMCPCancellation.Create;
  try
    LContext.GetType(TDatabaseTools).GetField('FCancel').SetValue(FTools, LCancel);

    Assert.AreEqual(3, CustomerCount);
    Assert.IsFalse(Assigned(LCancel.OnCancel), 'the hook must be detached once the statement is over');
  finally
    LContext.GetType(TDatabaseTools).GetField('FCancel').SetValue(FTools, TValue.From<TMCPCancellation>(nil));
    LCancel.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TDatabaseToolsTest);

end.
