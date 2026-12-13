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

unit FireLink.Database.Tools;

interface

uses
  System.Classes, System.SysUtils, System.JSON,

  JRPC.Classes,

  Neon.Core.Attributes,
  Neon.Core.Persistence.JSON.Schema,

  MCPConnect.MCP.Attributes,
  MCPConnect.MCP.Types.Base,
  MCPConnect.MCP.Types.Errors,
  MCPConnect.MCP.Types.Notifications,
  MCPConnect.MCP.Types.Tools,
  MCPConnect.MCP.Response,

  FireLink.Database.Intf;

type
  // The structured results of the tools: what "structuredContent" holds and what the "outputSchema" describes. Members
  // are serialized camelCase, the server's default; the records of FireLink.Database.Intf are reused as they are.

  /// <summary>
  ///   One configured database, as list_databases describes it.
  /// </summary>
  TDatabaseItem = record
    [JsonSchema('description=The name to pass as the database argument of the other tools')]
    Name: string;

    [NeonProperty('type')]
    [JsonSchema('description=The database type: sqlite / firebird / postgres / mysql / mssql / oracle')]
    DBType: string;

    Description: string;

    [JsonSchema('description=What execute_command may do on it: confirm / allow / deny')]
    Writes: string;
  end;

  TDatabaseListResult = record
    Databases: TArray<TDatabaseItem>;
  end;

  /// <summary>
  ///   What execute_query answers. Rows only types the outputSchema: the tool leaves it nil and puts the rows into the
  ///   serialized JSON itself, since the server's Neon configuration has no serializer for JSON values.
  /// </summary>
  TQueryResult = record
    Database: string;

    [JsonSchema('description=The columns of the result in order: name and type')]
    Columns: TArray<TDBQueryColumn>;

    [JsonSchema('description=The rows: one object per row keyed by column name')]
    Rows: TJSONArray;

    RowCount: Integer;

    [JsonSchema('description=True when maxRows cut the result short and more rows exist')]
    Truncated: Boolean;
  end;

  TRelationListResult = record
    Database: string;
    Relations: TArray<TDBRelationInfo>;
  end;

  TTableMetadataResult = record
    Name: string;
    Comment: string;
    Columns: TArray<TDBColumnInfo>;
    PrimaryKey: TArray<string>;
    ForeignKeys: TArray<TDBForeignKey>;
  end;

  TViewMetadataResult = record
    Name: string;
    Comment: string;
    Columns: TArray<TDBColumnInfo>;
  end;

  TIndexListResult = record
    Table: string;
    Indexes: TArray<TDBIndexInfo>;
  end;

  TNameListResult = record
    Database: string;
    Names: TArray<string>;
  end;

  /// <summary>MCP tools for working with the databases configured in
  /// <c>%USERPROFILE%\.FireLink\databases.ini</c>. Depends only on <see cref="IDatabaseManager"/>
  /// and the catalog, never on a specific data-access component.</summary>
  TDatabaseTools = class
  private
    /// <summary>
    ///   The tools/call request being served: its requestState and inputResponses carry the confirmation round trip
    ///   of <c>execute_command</c>.
    /// </summary>
    [Context] FParams: TCallToolRequestParams;

    /// <summary>
    ///   What the client declared it can do, or nil when it declared nothing (a pre-2026 client).
    /// </summary>
    [Context([TContextOption.Optional])] FCapabilities: TMCPDeclaredCapabilities;

    /// <summary>
    ///   The request's progress channel: execute_query reports the rows fetched through it. Silent unless the client
    ///   sent a progressToken.
    /// </summary>
    [Context] FProgress: TMCPProgress;

    /// <summary>
    ///   The request's cancellation: a cancelled request aborts the statement it is running.
    /// </summary>
    [Context] FCancel: TMCPCancellation;

    /// <summary>
    ///   The request's log channel: every statement is logged with its outcome and timing. Silent unless the client
    ///   sent a logLevel.
    /// </summary>
    [Context] FLog: TMCPLog;

    /// <summary>
    ///   Stops at once when the request is already cancelled, otherwise makes a cancellation abort the statement
    ///   AManager is about to run. Pair with <see cref="EndCancellable"/>.
    /// </summary>
    procedure BeginCancellable(const AManager: IDatabaseManager);

    /// <summary>
    ///   Detaches the hook <see cref="BeginCancellable"/> set, so a late cancellation touches nothing.
    /// </summary>
    procedure EndCancellable;

    /// <summary>
    ///   Raises EMCPRequestCancelled when the request was cancelled: called from an exception handler, it turns the
    ///   error an aborted statement raises into an abandoned request, which gets no reply.
    /// </summary>
    procedure CheckCancelled;

    /// <summary>
    ///   Sends AMessage to the client log at ALevel, when the client asked for that level.
    /// </summary>
    procedure Log(ALevel: TMCPLogLevel; const AMessage: string);

    /// <summary>
    ///   A structured answer: AValue as "structuredContent", and AText, the readable rendering, as the content block.
    /// </summary>
    class function Reply<T>(const AValue: T; const AText: string): TMCPResponse<T>; static;

    /// <summary>
    ///   An error answer (isError), which carries no structured content.
    /// </summary>
    class function Failure<T>(const AText: string): TMCPResponse<T>; static;

    /// <summary>
    ///   Whether the client can show an elicitation form, so the user can be asked to confirm a statement.
    /// </summary>
    function CanAskUser: Boolean;

    /// <summary>
    ///   Runs ASQL on ADatabase and reports the rows affected, or the error as text.
    /// </summary>
    function RunCommand(const ADatabase, ASQL: string): string;
  public
    [McpTool('list_databases', 'List the databases configured on this server (from %USERPROFILE%\.FireLink\databases.ini)', 'readonly,idempotent,structured')]
    function ListDatabases: TMCPResponse<TDatabaseListResult>;

    [McpTool('execute_query', 'Run a SELECT query on a configured database and return its columns and rows', 'readonly,structured')]
    function ExecuteQuery(
      [McpParam('database', 'The configured database name (use list_databases to discover them)')] const ADatabase: string;
      [McpParam('sql', 'The SQL SELECT statement to run')] const ASQL: string;
      [McpParam('maxRows', 'Maximum number of rows to return, if you don''t know use 100')] const AMaxRows: string
    ): TMCPResponse<TQueryResult>;

    /// <summary>
    ///   Runs a statement under the database's <c>Writes</c> policy. With <c>confirm</c> and a client that can show
    ///   a form, the first call answers with an elicitation (MRTR) and the statement runs only on the retry that
    ///   carries the user's yes.
    /// </summary>
    [McpTool('execute_command', 'Run a non-query statement (INSERT/UPDATE/DELETE/DDL) on a configured database. Always ask the user for explicit confirmation before running any statement that modifies data or metadata (INSERT, UPDATE, DELETE, ALTER, CREATE, DROP, TRUNCATE, etc.), unless the server asks the user itself', 'destructive')]
    function ExecuteCommand(
      [McpParam('database', 'The configured database name (use list_databases to discover them)')] const ADatabase: string;
      [McpParam('sql', 'The SQL statement to run')] const ASQL: string
    ): TMCPResponse<string>;

    [McpTool('list_tables', 'List the tables of a configured database, each with its comment when available', 'readonly,idempotent,structured')]
    function ListTables(
      [McpParam('database', 'The configured database name (use list_databases to discover them)')] const ADatabase: string
    ): TMCPResponse<TRelationListResult>;

    [McpTool('list_views', 'List the views of a configured database, each with its comment when available', 'readonly,idempotent,structured')]
    function ListViews(
      [McpParam('database', 'The configured database name (use list_databases to discover them)')] const ADatabase: string
    ): TMCPResponse<TRelationListResult>;

    [McpTool('get_table_metadata', 'Get a table''s columns (type, nullability, comment) plus its primary key and foreign keys', 'readonly,idempotent,structured')]
    function GetTableMetadata(
      [McpParam('database', 'The configured database name (use list_databases to discover them)')] const ADatabase: string;
      [McpParam('table', 'The table name (use list_tables to discover them)')] const ATable: string
    ): TMCPResponse<TTableMetadataResult>;

    [McpTool('get_view_metadata', 'Get a view''s columns (type, nullability, comment)', 'readonly,idempotent,structured')]
    function GetViewMetadata(
      [McpParam('database', 'The configured database name (use list_databases to discover them)')] const ADatabase: string;
      [McpParam('view', 'The view name (use list_views to discover them)')] const AView: string
    ): TMCPResponse<TViewMetadataResult>;

    [McpTool('list_indexes', 'List the indexes of a table, each with its columns, uniqueness and comment when available', 'readonly,idempotent,structured')]
    function ListIndexes(
      [McpParam('database', 'The configured database name (use list_databases to discover them)')] const ADatabase: string;
      [McpParam('table', 'The table name (use list_tables to discover them)')] const ATable: string
    ): TMCPResponse<TIndexListResult>;

    [McpTool('list_procedures', 'List the stored procedures/functions of a configured database', 'readonly,idempotent,structured')]
    function ListProcedures(
      [McpParam('database', 'The configured database name (use list_databases to discover them)')] const ADatabase: string
    ): TMCPResponse<TNameListResult>;

    [McpTool('list_triggers', 'List the triggers of a configured database, all of them or filtered by table', 'readonly,idempotent,structured')]
    function ListTriggers(
      [McpParam('database', 'The configured database name (use list_databases to discover them)')] const ADatabase: string;
      [McpParam('table', 'Restrict to triggers of this table; leave empty for all triggers')] const ATable: string
    ): TMCPResponse<TNameListResult>;

    [McpTool('list_packages', 'List the packages of a configured database (Oracle only)', 'readonly,idempotent,structured')]
    function ListPackages(
      [McpParam('database', 'The configured database name (use list_databases to discover them)')] const ADatabase: string
    ): TMCPResponse<TNameListResult>;

    [McpTool('get_source', 'Get the source/DDL of a stored procedure, trigger or package', 'readonly,idempotent')]
    function GetSource(
      [McpParam('database', 'The configured database name (use list_databases to discover them)')] const ADatabase: string;
      [McpParam('objectType', 'One of: procedure, trigger, package')] const AObjectType: string;
      [McpParam('name', 'The name of the object whose source to retrieve')] const AName: string
    ): string;
  end;

implementation

uses
  System.Hash, System.Diagnostics, System.Rtti,

  Neon.Core.Persistence,
  Neon.Core.Persistence.JSON,

  FireLink.Database.Catalog;

const
  DEFAULT_MAX_ROWS = 100;

  /// <summary>
  ///   The logger name the client log shows next to every message of this server.
  /// </summary>
  LOGGER_NAME = 'firelink';

  /// <summary>
  ///   The key the confirmation form of execute_command is filed under; the client answers under the same one.
  /// </summary>
  CONFIRM_KEY = 'run';

  /// <summary>
  ///   How much of a statement the confirmation form shows before it cuts it short.
  /// </summary>
  CONFIRM_SQL_PREVIEW = 2000;

type
  /// <summary>
  ///   What the confirmation round trip of execute_command carries in its requestState: the database and a hash of
  ///   the statement the user was shown. The state is signed and checked against the retry's arguments, so a yes
  ///   given to one statement cannot run another.
  /// </summary>
  TCommandConfirmation = record
    Database: string;
    SQLHash: string;
  end;

var
  /// <summary>
  ///   The key requestStates are signed with. Random per process: a confirmation is good only for the server that
  ///   asked for it, and no secret lives in the source.
  /// </summary>
  GStateSecret: string;

function HashSQL(const ASQL: string): string;
begin
  Result := THashSHA2.GetHashString(ASQL);
end;

function FormatNameList(const ATitle: string; const ANames: TArray<string>): string;
begin
  if Length(ANames) = 0 then
    Result := ATitle + ': none.'
  else
    Result := Format('%s:'#13#10'- %s', [ATitle, string.Join(#13#10'- ', ANames)]);
end;

function ParseObjectKind(const AValue: string): TDBObjectKind;
begin
  if SameText(AValue, 'procedure') then
    Result := okProcedure
  else if SameText(AValue, 'trigger') then
    Result := okTrigger
  else if SameText(AValue, 'package') then
    Result := okPackage
  else
    raise Exception.CreateFmt(
      'Unknown objectType "%s". Use one of: procedure, trigger, package.', [AValue]);
end;

const
  WRITES_NAMES: array [TWritePolicy] of string = ('allow', 'confirm', 'deny');

{ TDatabaseTools }

class function TDatabaseTools.Reply<T>(const AValue: T; const AText: string): TMCPResponse<T>;
begin
  // camelCase, as the server's own Neon configuration: the outputSchema is generated with it
  Result := TMCPResponse<T>.Ready(TCallToolReply.Structured(
    TNeon.ValueToJSON(TValue.From<T>(AValue), TNeonConfiguration.Camel), AText));
end;

class function TDatabaseTools.Failure<T>(const AText: string): TMCPResponse<T>;
begin
  Result := TMCPResponse<T>.Ready(TCallToolReply.Fail(AText));
end;

function TDatabaseTools.ListDatabases: TMCPResponse<TDatabaseListResult>;
var
  LNames: TArray<string>;
  LInfo: TDatabaseInfo;
  LBuilder: TStringBuilder;
  LResult: TDatabaseListResult;
begin
  LNames := TDatabaseCatalog.GetNames();
  if Length(LNames) = 0 then
    Exit(Reply<TDatabaseListResult>(LResult, Format('No database configured. Add a section per database to %s.',
      [TDatabaseCatalog.ConfigFileName()])));

  SetLength(LResult.Databases, Length(LNames));

  LBuilder := TStringBuilder.Create;
  try
    LBuilder.AppendLine('Configured databases. Pass the exact quoted name as the ' +
      '"database" argument of the other tools (execute_query, list_tables, get_table_metadata, ...):');
    LBuilder.AppendLine;
    for var LIndex := 0 to High(LNames) do
    begin
      LInfo := TDatabaseCatalog.GetInfo(LNames[LIndex]);
      LResult.Databases[LIndex].Name := LInfo.Name;
      LResult.Databases[LIndex].DBType := LInfo.DBType;
      LResult.Databases[LIndex].Description := LInfo.Description;
      LResult.Databases[LIndex].Writes := WRITES_NAMES[LInfo.Writes];

      LBuilder.Append('- name="').Append(LInfo.Name).Append('"');
      LBuilder.Append('  type=').Append(LInfo.DBType);
      case LInfo.Writes of
        TWritePolicy.Allow: LBuilder.Append('  writes=allow');
        TWritePolicy.Confirm: LBuilder.Append('  writes=confirm');
        TWritePolicy.Deny: LBuilder.Append('  writes=deny (read-only)');
      end;
      if LInfo.Description <> '' then
        LBuilder.Append('  description=').Append(LInfo.Description);
      LBuilder.AppendLine;
    end;
    Result := Reply<TDatabaseListResult>(LResult, LBuilder.ToString.TrimRight);
  finally
    LBuilder.Free;
  end;
end;

// The [Context] fields are always injected by the server; they are tested for nil only because the tests call the
// tools directly, without one.

procedure TDatabaseTools.BeginCancellable(const AManager: IDatabaseManager);
begin
  if not Assigned(FCancel) then
    Exit;

  FCancel.CheckCancelled;
  var LManager := AManager;
  FCancel.OnCancel :=
    procedure(ACancellation: TMCPCancellation)
    begin
      LManager.Cancel;
    end;
end;

procedure TDatabaseTools.EndCancellable;
begin
  if Assigned(FCancel) then
    FCancel.OnCancel := nil;
end;

procedure TDatabaseTools.CheckCancelled;
begin
  if Assigned(FCancel) then
    FCancel.CheckCancelled;
end;

procedure TDatabaseTools.Log(ALevel: TMCPLogLevel; const AMessage: string);
begin
  if Assigned(FLog) then
    FLog.Log(ALevel, AMessage, LOGGER_NAME);
end;

function TDatabaseTools.ExecuteQuery(const ADatabase, ASQL,
  AMaxRows: string): TMCPResponse<TQueryResult>;
var
  LAnswer: TDBQueryResult;
  LResult: TQueryResult;
begin
  var LRows := 0;
  var LWatch := TStopwatch.StartNew;
  try
    var LMaxRows := StrToIntDef(AMaxRows, DEFAULT_MAX_ROWS);
    if LMaxRows <= 0 then
      LMaxRows := DEFAULT_MAX_ROWS;

    var LManager := TDatabaseCatalog.Open(ADatabase);
    BeginCancellable(LManager);
    try
      LAnswer := LManager.ExecuteQuery(ASQL, LMaxRows,
        procedure(ARows: Integer)
        begin
          LRows := ARows;
          // A cancellation that lands between two fetches is noticed here, without waiting for the end
          CheckCancelled;
          if Assigned(FProgress) then
            // No total: how many rows the query yields is unknown until the fetch ends
            FProgress.Report(ARows);
        end);
    finally
      EndCancellable;
    end;
    Log(TMCPLogLevel.Info, Format('Query on "%s": %d rows in %d ms', [ADatabase, LRows, LWatch.ElapsedMilliseconds]));

    LResult.Database := ADatabase;
    LResult.Columns := LAnswer.Columns;
    LResult.RowCount := LAnswer.RowCount;
    LResult.Truncated := LAnswer.Truncated;
    var LJson := TNeon.ValueToJSON(TValue.From<TQueryResult>(LResult), TNeonConfiguration.Camel) as TJSONObject;
    LJson.RemovePair('rows').Free;
    LJson.AddPair('rows', TJSONObject.ParseJSONValue(LAnswer.Rows));
    // The text block stays the bare JSON array of rows, as it always was
    Result := TMCPResponse<TQueryResult>.Ready(TCallToolReply.Structured(LJson, LAnswer.Rows));
  except
    on E: Exception do
    begin
      CheckCancelled;
      Log(TMCPLogLevel.Error, Format('Query on "%s" failed after %d ms: %s',
        [ADatabase, LWatch.ElapsedMilliseconds, E.Message]));
      Result := Failure<TQueryResult>(Format('Query FAILED on "%s": %s', [ADatabase, E.Message]));
    end;
  end;
end;

function TDatabaseTools.CanAskUser: Boolean;
begin
  Result := Assigned(FCapabilities) and (TMCPClientCapability.ElicitationForm in FCapabilities.Declared);
end;

function TDatabaseTools.ExecuteCommand(const ADatabase, ASQL: string): TMCPResponse<string>;
var
  LConfirmation: TCommandConfirmation;
begin
  var LInfo := TDatabaseCatalog.GetInfo(ADatabase);
  if LInfo.DBType = '' then
    Exit(TMCPResponse<string>.Value(Format('Command FAILED on "%s": no such database is configured.', [ADatabase])));

  case LInfo.Writes of
    TWritePolicy.Allow:
      Exit(TMCPResponse<string>.Value(RunCommand(ADatabase, ASQL)));

    TWritePolicy.Deny:
      Exit(TMCPResponse<string>.Value(Format('Command REFUSED on "%s": the database is configured with Writes=deny ' +
        '(read-only), so this server runs no statement on it.', [ADatabase])));
  end;

  // Writes=confirm, but the client cannot show a form: the tool description asks the model to confirm instead
  if not CanAskUser then
    Exit(TMCPResponse<string>.Value(RunCommand(ADatabase, ASQL)));

  // First round: nothing runs yet. Ask, and carry what was asked about in a signed state
  if FParams.RequestState.GetValueOrDefault.IsEmpty then
  begin
    LConfirmation.Database := ADatabase;
    LConfirmation.SQLHash := HashSQL(ASQL);

    var LPreview := ASQL;
    if Length(LPreview) > CONFIRM_SQL_PREVIEW then
      LPreview := Copy(LPreview, 1, CONFIRM_SQL_PREVIEW) + #13#10'... (' + IntToStr(Length(ASQL)) + ' characters in all)';

    Exit(TMCPResponse<string>.Needs(
      TMCPInput.New(TMCPRequestState.EncodeStruct<TCommandConfirmation>(LConfirmation, GStateSecret))
        .Confirm(CONFIRM_KEY, Format('Run this statement on "%s"?'#13#10#13#10'%s', [ADatabase, LPreview]))));
  end;

  // The retry: the state must be ours, and about this very database and statement
  if not FParams.TryStateAsStruct<TCommandConfirmation>(GStateSecret, LConfirmation) or
    not SameText(LConfirmation.Database, ADatabase) or (LConfirmation.SQLHash <> HashSQL(ASQL)) then
    Exit(TMCPResponse<string>.Ready(TCallToolReply.Fail('This confirmation was given for another statement. ' +
      'Nothing was executed.')));

  if not Assigned(FParams.InputResponses) or not FParams.InputResponses.Confirmed(CONFIRM_KEY) then
    Exit(TMCPResponse<string>.Value(Format('Command NOT executed on "%s": the user did not confirm it.', [ADatabase])));

  Result := TMCPResponse<string>.Value(RunCommand(ADatabase, ASQL));
end;

function TDatabaseTools.RunCommand(const ADatabase, ASQL: string): string;
begin
  var LWatch := TStopwatch.StartNew;
  try
    var LManager := TDatabaseCatalog.Open(ADatabase);
    var LRowsAffected: Integer;
    BeginCancellable(LManager);
    try
      LRowsAffected := LManager.ExecuteCommand(ASQL);
    finally
      EndCancellable;
    end;
    Log(TMCPLogLevel.Info, Format('Command on "%s": %d rows affected in %d ms',
      [ADatabase, LRowsAffected, LWatch.ElapsedMilliseconds]));
    Result := Format('Command succeeded on "%s". Rows affected: %d',
      [ADatabase, LRowsAffected]);
  except
    on E: Exception do
    begin
      CheckCancelled;
      Log(TMCPLogLevel.Error, Format('Command on "%s" failed after %d ms: %s',
        [ADatabase, LWatch.ElapsedMilliseconds, E.Message]));
      Result := Format('Command FAILED on "%s": %s', [ADatabase, E.Message]);
    end;
  end;
end;

/// <summary>Render a table/view list as "- NAME  -- comment" lines.</summary>
function FormatRelationList(const ATitle: string;
  const ARelations: TArray<TDBRelationInfo>): string;
var
  LBuilder: TStringBuilder;
begin
  if Length(ARelations) = 0 then
    Exit(ATitle + ': none.');

  LBuilder := TStringBuilder.Create;
  try
    LBuilder.Append(ATitle).Append(':');
    for var LRelation in ARelations do
    begin
      LBuilder.AppendLine.Append('- ').Append(LRelation.Name);
      if LRelation.Comment <> '' then
        LBuilder.Append('  -- ').Append(LRelation.Comment);
    end;
    Result := LBuilder.ToString;
  finally
    LBuilder.Free;
  end;
end;

/// <summary>Render the columns as aligned "- NAME  TYPE  NULL|NOT NULL  -- comment".</summary>
function FormatColumns(const AColumns: TArray<TDBColumnInfo>): string;
var
  LNameWidth: Integer;
  LTypeWidth: Integer;
  LBuilder: TStringBuilder;
  LLine: string;
begin
  LNameWidth := 0;
  LTypeWidth := 0;
  for var LColumn in AColumns do
  begin
    if LColumn.Name.Length > LNameWidth then
      LNameWidth := LColumn.Name.Length;
    if LColumn.DataType.Length > LTypeWidth then
      LTypeWidth := LColumn.DataType.Length;
  end;

  LBuilder := TStringBuilder.Create;
  try
    LBuilder.Append('Columns:');
    for var LColumn in AColumns do
    begin
      LLine := '- ' + LColumn.Name.PadRight(LNameWidth) + '  ' +
        LColumn.DataType.PadRight(LTypeWidth) + '  ';
      if LColumn.Nullable then
        LLine := LLine + 'NULL'
      else
        LLine := LLine + 'NOT NULL';
      if LColumn.Comment <> '' then
        LLine := LLine + '  -- ' + LColumn.Comment;
      LBuilder.AppendLine.Append(LLine);
    end;
    Result := LBuilder.ToString;
  finally
    LBuilder.Free;
  end;
end;

/// <summary>Render the indexes as
/// "- NAME  [PRIMARY] UNIQUE|INDEX  (cols) | expression  [WHERE filter]  -- comment".</summary>
function FormatIndexes(const ATitle: string;
  const AIndexes: TArray<TDBIndexInfo>): string;
var
  LBuilder: TStringBuilder;
  LNameWidth: Integer;
  LFlags: string;
  LKey: string;
begin
  if Length(AIndexes) = 0 then
    Exit(ATitle + ': none.');

  LNameWidth := 0;
  for var LIndex in AIndexes do
    if LIndex.Name.Length > LNameWidth then
      LNameWidth := LIndex.Name.Length;

  LBuilder := TStringBuilder.Create;
  try
    LBuilder.Append(ATitle).Append(':');
    for var LIndex in AIndexes do
    begin
      LFlags := '';
      if LIndex.Primary then
        LFlags := 'PRIMARY ';
      if LIndex.Unique then
        LFlags := LFlags + 'UNIQUE'
      else
        LFlags := LFlags + 'INDEX';

      // Plain columns when present, otherwise the functional expression.
      if Length(LIndex.Columns) > 0 then
        LKey := '(' + string.Join(', ', LIndex.Columns) + ')'
      else if LIndex.Expression <> '' then
        LKey := LIndex.Expression
      else
        LKey := '()';

      LBuilder.AppendLine.Append('- ').Append(LIndex.Name.PadRight(LNameWidth))
        .Append('  ').Append(LFlags.PadRight(14))
        .Append('  ').Append(LKey);
      if LIndex.Filter <> '' then
        LBuilder.Append(' WHERE ').Append(LIndex.Filter);
      if LIndex.Comment <> '' then
        LBuilder.Append('  -- ').Append(LIndex.Comment);
    end;
    Result := LBuilder.ToString;
  finally
    LBuilder.Free;
  end;
end;

/// <summary>Comment of a specific relation, looked up among the listed ones.</summary>
function RelationComment(const AManager: IDatabaseManager; AKind: TRelationKind;
  const AName: string): string;
begin
  Result := '';
  for var LRelation in AManager.GetRelations(AKind) do
    if SameText(LRelation.Name, AName) then
      Exit(LRelation.Comment);
end;

function TDatabaseTools.ListTables(const ADatabase: string): TMCPResponse<TRelationListResult>;
var
  LResult: TRelationListResult;
begin
  try
    var LManager := TDatabaseCatalog.Open(ADatabase);
    LResult.Database := ADatabase;
    LResult.Relations := LManager.GetRelations(rkTable);
    Result := Reply<TRelationListResult>(LResult,
      FormatRelationList(Format('Tables in %s', [ADatabase]), LResult.Relations));
  except
    on E: Exception do
      Result := Failure<TRelationListResult>(Format('Listing tables FAILED on "%s": %s', [ADatabase, E.Message]));
  end;
end;

function TDatabaseTools.ListViews(const ADatabase: string): TMCPResponse<TRelationListResult>;
var
  LResult: TRelationListResult;
begin
  try
    var LManager := TDatabaseCatalog.Open(ADatabase);
    LResult.Database := ADatabase;
    LResult.Relations := LManager.GetRelations(rkView);
    Result := Reply<TRelationListResult>(LResult,
      FormatRelationList(Format('Views in %s', [ADatabase]), LResult.Relations));
  except
    on E: Exception do
      Result := Failure<TRelationListResult>(Format('Listing views FAILED on "%s": %s', [ADatabase, E.Message]));
  end;
end;

function TDatabaseTools.GetTableMetadata(const ADatabase, ATable: string): TMCPResponse<TTableMetadataResult>;
var
  LBuilder: TStringBuilder;
  LConstraints: TDBTableConstraints;
  LResult: TTableMetadataResult;
begin
  try
    var LManager := TDatabaseCatalog.Open(ADatabase);
    LResult.Columns := LManager.GetColumns(rkTable, ATable);
    if Length(LResult.Columns) = 0 then
      Exit(Failure<TTableMetadataResult>(Format('Table "%s" not found in "%s" (or it has no columns).',
        [ATable, ADatabase])));

    LResult.Name := ATable;
    LResult.Comment := RelationComment(LManager, rkTable, ATable);
    LConstraints := LManager.GetTableConstraints(ATable);
    LResult.PrimaryKey := LConstraints.PrimaryKey;
    LResult.ForeignKeys := LConstraints.ForeignKeys;

    LBuilder := TStringBuilder.Create;
    try
      LBuilder.Append('Table ').Append(ATable);
      if LResult.Comment <> '' then
        LBuilder.AppendLine.Append('Comment: ').Append(LResult.Comment);
      LBuilder.AppendLine.Append(FormatColumns(LResult.Columns));

      if Length(LConstraints.PrimaryKey) > 0 then
        LBuilder.AppendLine.Append('Primary key: ')
          .Append(string.Join(', ', LConstraints.PrimaryKey));

      if Length(LConstraints.ForeignKeys) > 0 then
      begin
        LBuilder.AppendLine.Append('Foreign keys:');
        for var LFK in LConstraints.ForeignKeys do
          LBuilder.AppendLine.Append('- ')
            .Append(string.Join(', ', LFK.Columns))
            .Append(' -> ').Append(LFK.RefTable).Append('(')
            .Append(string.Join(', ', LFK.RefColumns)).Append(')');
      end;
      Result := Reply<TTableMetadataResult>(LResult, LBuilder.ToString);
    finally
      LBuilder.Free;
    end;
  except
    on E: Exception do
      Result := Failure<TTableMetadataResult>(Format('Table metadata FAILED on "%s": %s', [ADatabase, E.Message]));
  end;
end;

function TDatabaseTools.GetViewMetadata(const ADatabase, AView: string): TMCPResponse<TViewMetadataResult>;
var
  LBuilder: TStringBuilder;
  LResult: TViewMetadataResult;
begin
  try
    var LManager := TDatabaseCatalog.Open(ADatabase);
    LResult.Columns := LManager.GetColumns(rkView, AView);
    if Length(LResult.Columns) = 0 then
      Exit(Failure<TViewMetadataResult>(Format('View "%s" not found in "%s" (or it has no columns).',
        [AView, ADatabase])));

    LResult.Name := AView;
    LResult.Comment := RelationComment(LManager, rkView, AView);

    LBuilder := TStringBuilder.Create;
    try
      LBuilder.Append('View ').Append(AView);
      if LResult.Comment <> '' then
        LBuilder.AppendLine.Append('Comment: ').Append(LResult.Comment);
      LBuilder.AppendLine.Append(FormatColumns(LResult.Columns));
      Result := Reply<TViewMetadataResult>(LResult, LBuilder.ToString);
    finally
      LBuilder.Free;
    end;
  except
    on E: Exception do
      Result := Failure<TViewMetadataResult>(Format('View metadata FAILED on "%s": %s', [ADatabase, E.Message]));
  end;
end;

function TDatabaseTools.ListIndexes(const ADatabase, ATable: string): TMCPResponse<TIndexListResult>;
var
  LResult: TIndexListResult;
begin
  try
    var LManager := TDatabaseCatalog.Open(ADatabase);
    LResult.Table := ATable;
    LResult.Indexes := LManager.GetIndexes(ATable);
    Result := Reply<TIndexListResult>(LResult, FormatIndexes(Format('Indexes on %s', [ATable]), LResult.Indexes));
  except
    on E: Exception do
      Result := Failure<TIndexListResult>(Format('Listing indexes FAILED on "%s": %s', [ADatabase, E.Message]));
  end;
end;

/// <summary>
///   The structured and the readable answer of the three list_* tools that list object names.
/// </summary>
function NameList(const ADatabase, ATitle: string; const ANames: TArray<string>; out AText: string): TNameListResult;
begin
  Result.Database := ADatabase;
  Result.Names := ANames;
  AText := FormatNameList(ATitle, ANames);
end;

function TDatabaseTools.ListProcedures(const ADatabase: string): TMCPResponse<TNameListResult>;
var
  LText: string;
begin
  try
    var LManager := TDatabaseCatalog.Open(ADatabase);
    var LResult := NameList(ADatabase, Format('Procedures in %s', [ADatabase]),
      LManager.GetObjectNames(okProcedure, ''), LText);
    Result := Reply<TNameListResult>(LResult, LText);
  except
    on E: Exception do
      Result := Failure<TNameListResult>(Format('Listing procedures FAILED on "%s": %s', [ADatabase, E.Message]));
  end;
end;

function TDatabaseTools.ListTriggers(const ADatabase, ATable: string): TMCPResponse<TNameListResult>;
var
  LTitle: string;
  LText: string;
begin
  try
    var LManager := TDatabaseCatalog.Open(ADatabase);
    if ATable <> '' then
      LTitle := Format('Triggers in %s for table %s', [ADatabase, ATable])
    else
      LTitle := Format('Triggers in %s', [ADatabase]);
    var LResult := NameList(ADatabase, LTitle, LManager.GetObjectNames(okTrigger, ATable), LText);
    Result := Reply<TNameListResult>(LResult, LText);
  except
    on E: Exception do
      Result := Failure<TNameListResult>(Format('Listing triggers FAILED on "%s": %s', [ADatabase, E.Message]));
  end;
end;

function TDatabaseTools.ListPackages(const ADatabase: string): TMCPResponse<TNameListResult>;
var
  LText: string;
begin
  try
    var LManager := TDatabaseCatalog.Open(ADatabase);
    var LResult := NameList(ADatabase, Format('Packages in %s', [ADatabase]),
      LManager.GetObjectNames(okPackage, ''), LText);
    Result := Reply<TNameListResult>(LResult, LText);
  except
    on E: Exception do
      Result := Failure<TNameListResult>(Format('Listing packages FAILED on "%s": %s', [ADatabase, E.Message]));
  end;
end;

function TDatabaseTools.GetSource(const ADatabase, AObjectType,
  AName: string): string;
begin
  try
    var LKind := ParseObjectKind(AObjectType);
    var LManager := TDatabaseCatalog.Open(ADatabase);
    var LSource := LManager.GetObjectSource(LKind, AName);
    if LSource.Trim = '' then
      Result := Format('No source found for %s "%s" in "%s".',
        [AObjectType, AName, ADatabase])
    else
      Result := LSource;
  except
    on E: Exception do
      Result := Format('Get source FAILED on "%s": %s', [ADatabase, E.Message]);
  end;
end;

initialization
  GStateSecret := TGUID.NewGuid.ToString + TGUID.NewGuid.ToString;

end.
