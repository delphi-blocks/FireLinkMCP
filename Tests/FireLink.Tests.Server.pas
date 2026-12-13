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

unit FireLink.Tests.Server;

interface

uses
  System.SysUtils, System.JSON, System.Generics.Collections,
  DUnitX.TestFramework,

  MCPConnect.MCP.Server,
  MCPConnect.MCP.Server.Api,

  FireLink.Tests.Common;

type
  /// <summary>
  ///   The tools behind a real MCPConnect server, called through its transport handler as a client would: what goes
  ///   over the wire, the outputSchema in tools/list and the structuredContent of tools/call, which must match it.
  /// </summary>
  [TestFixture]
  TServerTest = class
  private
    FHome: TTestHome;
    FServer: TMCPServer;

    /// <summary>
    ///   Sends one JSON-RPC request and returns the whole answer. The caller owns it.
    /// </summary>
    function SendRaw(const AMethod, AParams: string): TJSONObject;

    /// <summary>
    ///   Sends one JSON-RPC request and returns the "result" member of the answer. The caller owns it.
    /// </summary>
    function Send(const AMethod, AParams: string): TJSONObject;

    /// <summary>
    ///   The text of the first content of a resources/read.
    /// </summary>
    function ReadResource(const AUri: string): string;

    /// <summary>
    ///   The values a completion/complete suggests, joined by '|'.
    /// </summary>
    function Complete(const ARef, AArgument, AValue: string; const AContext: string = ''): string;

    /// <summary>
    ///   The outputSchema tools/list reports for ATool, or nil. The caller owns it.
    /// </summary>
    function OutputSchemaOf(const ATool: string): TJSONObject;

    /// <summary>
    ///   Calls ATool with AArguments (a JSON object) and checks that the structuredContent it answers with is valid
    ///   against the outputSchema the tool declares. Returns the structuredContent; the caller owns it.
    /// </summary>
    function CallAndValidate(const ATool, AArguments: string): TJSONObject;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    [TestCase('list_databases', 'list_databases')]
    [TestCase('execute_query', 'execute_query')]
    [TestCase('list_tables', 'list_tables')]
    [TestCase('list_views', 'list_views')]
    [TestCase('get_table_metadata', 'get_table_metadata')]
    [TestCase('get_view_metadata', 'get_view_metadata')]
    [TestCase('list_indexes', 'list_indexes')]
    [TestCase('list_procedures', 'list_procedures')]
    [TestCase('list_triggers', 'list_triggers')]
    [TestCase('list_packages', 'list_packages')]
    procedure TestTheToolDeclaresAnOutputSchema(const ATool: string);

    [Test]
    [TestCase('execute_command', 'execute_command')]
    [TestCase('get_source', 'get_source')]
    procedure TestTheToolDeclaresNoOutputSchema(const ATool: string);

    [Test]
    [TestCase('list_databases', 'list_databases|{}', '|')]
    [TestCase('execute_query', 'execute_query|{"database":"db","sql":"SELECT * FROM customers","maxRows":"2"}', '|')]
    [TestCase('list_tables', 'list_tables|{"database":"db"}', '|')]
    [TestCase('list_views', 'list_views|{"database":"db"}', '|')]
    [TestCase('get_table_metadata', 'get_table_metadata|{"database":"db","table":"orders"}', '|')]
    [TestCase('get_view_metadata', 'get_view_metadata|{"database":"db","view":"v_open_orders"}', '|')]
    [TestCase('list_indexes', 'list_indexes|{"database":"db","table":"customers"}', '|')]
    [TestCase('list_triggers', 'list_triggers|{"database":"db","table":""}', '|')]
    procedure TestStructuredContentMatchesTheSchema(const ATool, AArguments: string);

    [Test]
    procedure TestTheTextBlockKeepsTheReadableRendering;

    [Test]
    procedure TestAFailureIsAnErrorWithoutStructure;

    [Test]
    procedure TestTheDatabasesResourceIsListed;

    [Test]
    procedure TestEveryTemplateIsListed;

    [Test]
    procedure TestReadTheDatabases;

    [Test]
    procedure TestReadTheTables;

    [Test]
    procedure TestReadATableHasItsIndexesToo;

    [Test]
    procedure TestReadAView;

    [Test]
    procedure TestReadATriggerSource;

    [Test]
    procedure TestReadingAMissingTableFails;

    [Test]
    procedure TestPlaceholdersAreUrlDecoded;

    [Test]
    procedure TestCompleteTheDatabase;

    [Test]
    procedure TestCompleteATableFromTheChosenDatabase;

    [Test]
    procedure TestCompleteAView;

    [Test]
    procedure TestCompleteWithoutADatabaseSuggestsNothing;

    [Test]
    procedure TestCompleteTheObjectKind;

    [Test]
    procedure TestCompleteAnObjectName;

    [Test]
    procedure TestCompleteAnUnsupportedKindSuggestsNothing;

    [Test]
    procedure TestCompleteThePromptArgument;

    [Test]
    procedure TestThePromptNamesTheDatabase;
  end;

  /// <summary>
  ///   The server exactly as both transports configure it (TServerConfigurator.ConfigureServer): what it tells a
  ///   client about itself.
  /// </summary>
  [TestFixture]
  TConfiguredServerTest = class
  private
    FHome: TTestHome;
    FServer: TMCPServer;

    /// <summary>
    ///   The "instructions" member of the result of AMethod, or '' when there is none.
    /// </summary>
    function InstructionsOf(const AMethod, AParams: string): string;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestDiscoverCarriesTheInstructions;

    [Test]
    procedure TestLegacyInitializeCarriesTheInstructions;

    [Test]
    procedure TestTheInstructionsAreAscii;
  end;

implementation

uses
  Neon.Core.Persistence.JSON,
  Neon.Core.Persistence.JSON.Schema,

  MCPConnect.Configuration.MCP,
  MCPConnect.MCP.Types.Base,
  MCPConnect.Transport.Base,

  FireLink.Config,

  FireLink.Database.Tools,
  FireLink.Database.Resources;

type
  /// <summary>
  ///   A response writer that streams nothing: these tests read the whole answer at the end.
  /// </summary>
  TSilentWriter = class(TMCPTransportWriter)
  public
    procedure Write(const AValue: string); override;
    function Connected: Boolean; override;
    function SupportsStreaming: Boolean; override;
  end;

procedure TSilentWriter.Write(const AValue: string);
begin
end;

function TSilentWriter.Connected: Boolean;
begin
  Result := True;
end;

function TSilentWriter.SupportsStreaming: Boolean;
begin
  Result := False;
end;

{ TServerTest }

procedure TServerTest.Setup;
begin
  FHome := TTestHome.Create;
  var LFile := FHome.CreateSampleDatabase;
  FHome.WriteIni('[db]'#13#10'Type=sqlite'#13#10'Database=' + LFile + #13#10'Description=Sample'#13#10);

  FServer := TMCPServer.Create(nil);
  FServer.Plugin.Configure<IMCPConfig>
    .Server
      .SetName('firelink-test')
      .SetVersion('1.0.0')
      .SetCapabilities([TMCPCapability.Tools, TMCPCapability.Resources, TMCPCapability.Prompts,
        TMCPCapability.Completions])
    .BackToMCP
    .Security
      .SetHeaderValidation(TMCPValidationLevel.Off)
      .SetMetaValidation(TMCPValidationLevel.Off)
      .SetOriginPolicy(TMCPOriginPolicy.Off)
    .BackToMCP
    .Tools
      .RegisterClass(TDatabaseTools)
    .BackToMCP
    .Resources
      .RegisterClass(TDatabaseResources)
    .BackToMCP
    .Prompts
      .RegisterClass(TDatabasePrompts)
    .BackToMCP
    .Completions
      .RegisterClass(TDatabaseCompletions)
    .BackToMCP
  .ApplyConfig;
end;

procedure TServerTest.TearDown;
begin
  FreeAndNil(FServer);
  FreeAndNil(FHome);
end;

function TServerTest.Send(const AMethod, AParams: string): TJSONObject;
begin
  var LAnswer := SendRaw(AMethod, AParams);
  try
    Assert.IsNull(LAnswer.GetValue('error'), 'the server answered with an error: ' + LAnswer.ToJSON);
    Result := LAnswer.GetValue('result').Clone as TJSONObject;
  finally
    LAnswer.Free;
  end;
end;

/// <summary>
///   Posts one JSON-RPC request to AServer as an HTTP client would and returns the whole answer. The caller owns it.
/// </summary>
function PostRequest(AServer: TMCPServer; const AMethod, AParams: string): TJSONObject;
var
  LHandler: TMCPTransportHandler;
  LContent: string;
begin
  var LBody := Format('{"jsonrpc":"2.0","id":1,"method":"%s","params":%s}', [AMethod, AParams]);

  LHandler := TMCPTransportHandler.Create(AServer, TSilentWriter.Create);
  try
    LHandler.ProcessRequest(
      procedure(ARequest: TMCPTransportRequest)
      begin
        ARequest.Url := '/';
        ARequest.Command := 'POST';
        ARequest.Protocol := TTransportProtocol.StreamableHTTP;
        ARequest.Accept := 'application/json';
        ARequest.Content := LBody;
      end,
      procedure(AResponse: TMCPTransportResponse)
      begin
        LContent := AResponse.Content;
      end);
  finally
    LHandler.Free;
  end;

  Result := TJSONObject.ParseJSONValue(LContent) as TJSONObject;
  Assert.IsNotNull(Result, 'not a JSON answer: ' + LContent);
end;

function TServerTest.SendRaw(const AMethod, AParams: string): TJSONObject;
begin
  Result := PostRequest(FServer, AMethod, AParams);
end;

function TServerTest.ReadResource(const AUri: string): string;
begin
  var LResult := Send('resources/read', Format('{"uri":"%s"}', [AUri]));
  try
    Result := LResult.GetValue<TJSONArray>('contents').Items[0].GetValue<string>('text');
  finally
    LResult.Free;
  end;
end;

function TServerTest.Complete(const ARef, AArgument, AValue, AContext: string): string;
begin
  var LParams := Format('{"ref":%s,"argument":{"name":"%s","value":"%s"}', [ARef, AArgument, AValue]);
  if AContext <> '' then
    LParams := LParams + ',"context":{"arguments":' + AContext + '}';
  LParams := LParams + '}';

  var LResult := Send('completion/complete', LParams);
  try
    Result := '';
    var LValues := LResult.FindValue('completion.values');
    Assert.IsTrue(LValues is TJSONArray, 'completion.values is not an array: ' + LResult.ToJSON);
    for var LValue in TJSONArray(LValues) do
    begin
      if Result <> '' then
        Result := Result + '|';
      Result := Result + LValue.Value;
    end;
  finally
    LResult.Free;
  end;
end;

/// <summary>
///   A completion reference to a resource template, as JSON.
/// </summary>
function TemplateRef(const AUri: string): string;
begin
  Result := Format('{"type":"ref/resource","uri":"%s"}', [AUri]);
end;

function TServerTest.OutputSchemaOf(const ATool: string): TJSONObject;
begin
  Result := nil;
  var LList := Send('tools/list', '{}');
  try
    for var LTool in LList.GetValue<TJSONArray>('tools') do
      if LTool.GetValue<string>('name') = ATool then
      begin
        var LSchema := (LTool as TJSONObject).GetValue('outputSchema');
        if Assigned(LSchema) then
          Result := LSchema.Clone as TJSONObject;
        Exit;
      end;
    Assert.Fail('tools/list does not list ' + ATool);
  finally
    LList.Free;
  end;
end;

function TServerTest.CallAndValidate(const ATool, AArguments: string): TJSONObject;
begin
  var LSchema := OutputSchemaOf(ATool);
  try
    Assert.IsNotNull(LSchema, ATool + ' declares no outputSchema');

    var LResult := Send('tools/call', Format('{"name":"%s","arguments":%s}', [ATool, AArguments]));
    try
      Assert.IsFalse(LResult.GetValue<Boolean>('isError', False), ATool + ' failed: ' + LResult.ToJSON);
      var LStructured := LResult.GetValue('structuredContent');
      Assert.IsNotNull(LStructured, ATool + ' answered without structuredContent');

      var LValidation := TNeon.ValidateJSON(LStructured, LSchema);
      var LErrors := '';
      for var LError in LValidation.Errors do
        LErrors := LErrors + sLineBreak + LError.Path + ': ' + LError.Message;
      Assert.IsTrue(LValidation.IsValid, ATool + ' does not match its outputSchema:' + LErrors);

      Result := LStructured.Clone as TJSONObject;
    finally
      LResult.Free;
    end;
  finally
    LSchema.Free;
  end;
end;

procedure TServerTest.TestTheToolDeclaresAnOutputSchema(const ATool: string);
begin
  var LSchema := OutputSchemaOf(ATool);
  try
    Assert.IsNotNull(LSchema);
    Assert.AreEqual('object', LSchema.GetValue<string>('type', ''));
  finally
    LSchema.Free;
  end;
end;

procedure TServerTest.TestTheToolDeclaresNoOutputSchema(const ATool: string);
begin
  var LSchema := OutputSchemaOf(ATool);
  Assert.IsNull(LSchema);
end;

procedure TServerTest.TestStructuredContentMatchesTheSchema(const ATool, AArguments: string);
begin
  CallAndValidate(ATool, AArguments).Free;
end;

procedure TServerTest.TestTheTextBlockKeepsTheReadableRendering;
begin
  var LResult := Send('tools/call', '{"name":"get_table_metadata","arguments":{"database":"db","table":"orders"}}');
  try
    var LText := LResult.GetValue<TJSONArray>('content').Items[0].GetValue<string>('text');
    Assert.StartsWith('Table orders', LText);
    Assert.Contains(LText, 'Foreign keys:');
  finally
    LResult.Free;
  end;
end;

procedure TServerTest.TestAFailureIsAnErrorWithoutStructure;
begin
  var LResult := Send('tools/call', '{"name":"list_tables","arguments":{"database":"missing"}}');
  try
    Assert.IsTrue(LResult.GetValue<Boolean>('isError', False));
    Assert.IsNull(LResult.GetValue('structuredContent'));
  finally
    LResult.Free;
  end;
end;

procedure TServerTest.TestTheDatabasesResourceIsListed;
begin
  var LResult := Send('resources/list', '{}');
  try
    Assert.Contains(LResult.ToJSON, URI_DATABASES);
  finally
    LResult.Free;
  end;
end;

procedure TServerTest.TestEveryTemplateIsListed;
begin
  var LResult := Send('resources/templates/list', '{}');
  try
    var LJson := LResult.ToJSON;
    for var LUri in [URI_TABLES, URI_VIEWS, URI_TABLE, URI_VIEW, URI_SOURCE] do
      Assert.Contains(LJson, LUri);
  finally
    LResult.Free;
  end;
end;

procedure TServerTest.TestReadTheDatabases;
begin
  Assert.Contains(ReadResource(URI_DATABASES), 'name="db"');
end;

procedure TServerTest.TestReadTheTables;
begin
  var LText := ReadResource('firelink://db/tables');
  Assert.Contains(LText, 'customers');
  Assert.Contains(LText, 'orders');
end;

procedure TServerTest.TestReadATableHasItsIndexesToo;
begin
  var LText := ReadResource('firelink://db/tables/customers');
  Assert.StartsWith('Table customers', LText);
  Assert.Contains(LText, 'Indexes on customers');
  Assert.Contains(LText, 'ux_customers_email');
end;

procedure TServerTest.TestReadAView;
begin
  Assert.StartsWith('View v_open_orders', ReadResource('firelink://db/views/v_open_orders'));
end;

procedure TServerTest.TestReadATriggerSource;
begin
  Assert.Contains(ReadResource('firelink://db/source/trigger/trg_orders_ai').ToUpper, 'CREATE TRIGGER');
end;

procedure TServerTest.TestReadingAMissingTableFails;
begin
  var LAnswer := SendRaw('resources/read', '{"uri":"firelink://db/tables/nothing_here"}');
  try
    Assert.IsNotNull(LAnswer.GetValue('error'), 'reading a missing table must fail: ' + LAnswer.ToJSON);
  finally
    LAnswer.Free;
  end;
end;

procedure TServerTest.TestPlaceholdersAreUrlDecoded;
begin
  // %64%62 is "db"
  Assert.Contains(ReadResource('firelink://%64%62/tables'), 'customers');
end;

procedure TServerTest.TestCompleteTheDatabase;
begin
  Assert.AreEqual('db', Complete(TemplateRef(URI_TABLES), 'database', 'D'));
  Assert.AreEqual('', Complete(TemplateRef(URI_TABLES), 'database', 'x'));
end;

procedure TServerTest.TestCompleteATableFromTheChosenDatabase;
begin
  Assert.AreEqual('customers', Complete(TemplateRef(URI_TABLE), 'table', 'cu', '{"database":"db"}'));
  Assert.AreEqual('customers|orders', Complete(TemplateRef(URI_TABLE), 'table', '', '{"database":"db"}'));
end;

procedure TServerTest.TestCompleteAView;
begin
  Assert.AreEqual('v_open_orders', Complete(TemplateRef(URI_VIEW), 'view', 'v', '{"database":"db"}'));
end;

procedure TServerTest.TestCompleteWithoutADatabaseSuggestsNothing;
begin
  Assert.AreEqual('', Complete(TemplateRef(URI_TABLE), 'table', 'cu'));
  Assert.AreEqual('', Complete(TemplateRef(URI_TABLE), 'table', 'cu', '{"database":"missing"}'));
end;

procedure TServerTest.TestCompleteTheObjectKind;
begin
  Assert.AreEqual('trigger', Complete(TemplateRef(URI_SOURCE), 'kind', 'tr'));
  Assert.AreEqual('package|procedure|trigger', Complete(TemplateRef(URI_SOURCE), 'kind', ''));
end;

procedure TServerTest.TestCompleteAnObjectName;
begin
  Assert.AreEqual('trg_orders_ai',
    Complete(TemplateRef(URI_SOURCE), 'name', 'trg', '{"database":"db","kind":"trigger"}'));
end;

procedure TServerTest.TestCompleteAnUnsupportedKindSuggestsNothing;
begin
  // SQLite has no stored procedures: the backend raises, the completion stays quiet
  Assert.AreEqual('', Complete(TemplateRef(URI_SOURCE), 'name', '', '{"database":"db","kind":"procedure"}'));
end;

procedure TServerTest.TestCompleteThePromptArgument;
begin
  Assert.AreEqual('db', Complete(Format('{"type":"ref/prompt","name":"%s"}', [PROMPT_EXPLORE]), 'database', 'd'));
end;

procedure TServerTest.TestThePromptNamesTheDatabase;
begin
  var LResult := Send('prompts/get', Format('{"name":"%s","arguments":{"database":"db"}}', [PROMPT_EXPLORE]));
  try
    var LJson := LResult.ToJSON;
    Assert.Contains(LJson, '\"db\"');
    Assert.Contains(LJson, 'list_tables');
  finally
    LResult.Free;
  end;
end;

{ TConfiguredServerTest }

procedure TConfiguredServerTest.Setup;
begin
  // ConfigureServer creates and hardens databases.ini: in a private home, never the user's
  FHome := TTestHome.Create;
  FServer := TMCPServer.Create(nil);
  TServerConfigurator.ConfigureServer(FServer);
end;

procedure TConfiguredServerTest.TearDown;
begin
  FreeAndNil(FServer);
  FreeAndNil(FHome);
end;

function TConfiguredServerTest.InstructionsOf(const AMethod, AParams: string): string;
begin
  var LAnswer := PostRequest(FServer, AMethod, AParams);
  try
    Assert.IsNull(LAnswer.GetValue('error'), AMethod + ' failed: ' + LAnswer.ToJSON);
    Result := LAnswer.GetValue<string>('result.instructions', '');
  finally
    LAnswer.Free;
  end;
end;

procedure TConfiguredServerTest.TestDiscoverCarriesTheInstructions;
begin
  var LText := InstructionsOf('server/discover', '{}');

  Assert.StartsWith('FireLink gives you SQL access', LText);
  Assert.Contains(LText, 'list_databases');
  Assert.Contains(LText, 'writes=deny');
end;

procedure TConfiguredServerTest.TestLegacyInitializeCarriesTheInstructions;
begin
  // What Claude Code sends over stdio: the pre-2026 handshake, answered by the legacy plugin
  var LText := InstructionsOf('initialize',
    '{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"test","version":"1.0"}}');

  Assert.StartsWith('FireLink gives you SQL access', LText);
end;

procedure TConfiguredServerTest.TestTheInstructionsAreAscii;
begin
  var LText := InstructionsOf('server/discover', '{}');

  for var LIndex := 1 to LText.Length do
    Assert.IsTrue(Ord(LText[LIndex]) < 128, Format('non-ASCII character at %d: the literal would not survive ' +
      'the ANSI code page', [LIndex]));
  // The multiline literal strips the source indentation: the text starts at column one
  Assert.IsFalse(LText.Contains(sLineBreak + '    -'), 'the source indentation leaked into the text');
end;

initialization
  TDUnitX.RegisterTestFixture(TServerTest);
  TDUnitX.RegisterTestFixture(TConfiguredServerTest);

end.
