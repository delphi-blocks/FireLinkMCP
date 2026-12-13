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
    ///   Sends one JSON-RPC request and returns the "result" member of the answer. The caller owns it.
    /// </summary>
    function Send(const AMethod, AParams: string): TJSONObject;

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
  end;

implementation

uses
  Neon.Core.Persistence.JSON,
  Neon.Core.Persistence.JSON.Schema,

  MCPConnect.Configuration.MCP,
  MCPConnect.MCP.Types.Base,
  MCPConnect.Transport.Base,

  FireLink.Database.Tools;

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
      .SetCapabilities([TMCPCapability.Tools])
    .BackToMCP
    .Security
      .SetHeaderValidation(TMCPValidationLevel.Off)
      .SetMetaValidation(TMCPValidationLevel.Off)
      .SetOriginPolicy(TMCPOriginPolicy.Off)
    .BackToMCP
    .Tools
      .RegisterClass(TDatabaseTools)
    .BackToMCP
  .ApplyConfig;
end;

procedure TServerTest.TearDown;
begin
  FreeAndNil(FServer);
  FreeAndNil(FHome);
end;

function TServerTest.Send(const AMethod, AParams: string): TJSONObject;
var
  LHandler: TMCPTransportHandler;
  LContent: string;
begin
  var LBody := Format('{"jsonrpc":"2.0","id":1,"method":"%s","params":%s}', [AMethod, AParams]);

  LHandler := TMCPTransportHandler.Create(FServer, TSilentWriter.Create);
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

  var LAnswer := TJSONObject.ParseJSONValue(LContent) as TJSONObject;
  try
    Assert.IsNotNull(LAnswer, 'not a JSON answer: ' + LContent);
    Assert.IsNull(LAnswer.GetValue('error'), 'the server answered with an error: ' + LContent);
    Result := LAnswer.GetValue('result').Clone as TJSONObject;
  finally
    LAnswer.Free;
  end;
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

initialization
  TDUnitX.RegisterTestFixture(TServerTest);

end.
