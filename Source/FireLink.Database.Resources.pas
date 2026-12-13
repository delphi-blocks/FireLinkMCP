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

unit FireLink.Database.Resources;

interface

uses
  System.Classes, System.SysUtils,

  MCPConnect.MCP.Attributes,
  MCPConnect.MCP.Types.Completion;

const
  /// <summary>
  ///   The URI templates of the schema resources, shared by the resources and their completions so the two cannot
  ///   drift apart.
  /// </summary>
  URI_DATABASES = 'firelink://databases';
  URI_TABLES = 'firelink://{database}/tables';
  URI_VIEWS = 'firelink://{database}/views';
  URI_TABLE = 'firelink://{database}/tables/{table}';
  URI_VIEW = 'firelink://{database}/views/{view}';
  URI_SOURCE = 'firelink://{database}/source/{kind}/{name}';

  /// <summary>
  ///   The prompt that walks the model through a database, and whose argument completes.
  /// </summary>
  PROMPT_EXPLORE = 'explore_database';

type
  /// <summary>
  ///   The schema of the configured databases as MCP resources: the same readable text the metadata tools answer
  ///   with, addressable by URI so a client can attach it to a conversation. The text is produced by
  ///   <see cref="TDatabaseTools"/>, so a resource and its tool never disagree.
  /// </summary>
  TDatabaseResources = class
  public
    [McpResource('databases', URI_DATABASES, 'text/plain', 'The databases configured on this server')]
    function GetDatabases: string;

    [McpTemplate('tables', URI_TABLES, 'text/plain', 'The tables of a database, each with its comment')]
    function GetTables(
      [McpParam('database', 'The configured database name')] const ADatabase: string
    ): string;

    [McpTemplate('views', URI_VIEWS, 'text/plain', 'The views of a database, each with its comment')]
    function GetViews(
      [McpParam('database', 'The configured database name')] const ADatabase: string
    ): string;

    [McpTemplate('table', URI_TABLE, 'text/plain', 'A table: columns, primary key, foreign keys and indexes')]
    function GetTable(
      [McpParam('database', 'The configured database name')] const ADatabase: string;
      [McpParam('table', 'The table name')] const ATable: string
    ): string;

    [McpTemplate('view', URI_VIEW, 'text/plain', 'A view: its columns')]
    function GetView(
      [McpParam('database', 'The configured database name')] const ADatabase: string;
      [McpParam('view', 'The view name')] const AView: string
    ): string;

    [McpTemplate('source', URI_SOURCE, 'text/plain', 'The DDL of a procedure, trigger or package')]
    function GetSource(
      [McpParam('database', 'The configured database name')] const ADatabase: string;
      [McpParam('kind', 'procedure, trigger or package')] const AKind: string;
      [McpParam('name', 'The object name')] const AName: string
    ): string;
  end;

  /// <summary>
  ///   Prompts that start a conversation about a database.
  /// </summary>
  TDatabasePrompts = class
  public
    [McpPrompt(PROMPT_EXPLORE, 'Explore a database',
      'Asks the model to map out a database: its tables, how they relate, and what the data is about')]
    function ExploreDatabase(
      [McpArgument('database', 'The configured database to explore')] const ADatabase: string
    ): string;
  end;

  /// <summary>
  ///   Suggestions for the placeholders of the resource templates and the argument of the prompt: database names from
  ///   databases.ini, and table, view and object names read from the live schema of the database already chosen.
  ///   A suggestion never fails: anything that goes wrong (a database that does not open, a kind the backend lacks)
  ///   just yields none.
  /// </summary>
  TDatabaseCompletions = class
  public
    [McpCompleteTemplate(URI_TABLES, 'database')]
    function TablesDatabase(const AValue: string): TCompleteResult;

    [McpCompleteTemplate(URI_VIEWS, 'database')]
    function ViewsDatabase(const AValue: string): TCompleteResult;

    [McpCompleteTemplate(URI_TABLE, 'database')]
    function TableDatabase(const AValue: string): TCompleteResult;

    [McpCompleteTemplate(URI_TABLE, 'table')]
    function TableName(const AValue: string; AContext: TMCPCompletionContext): TCompleteResult;

    [McpCompleteTemplate(URI_VIEW, 'database')]
    function ViewDatabase(const AValue: string): TCompleteResult;

    [McpCompleteTemplate(URI_VIEW, 'view')]
    function ViewName(const AValue: string; AContext: TMCPCompletionContext): TCompleteResult;

    [McpCompleteTemplate(URI_SOURCE, 'database')]
    function SourceDatabase(const AValue: string): TCompleteResult;

    [McpCompleteTemplate(URI_SOURCE, 'kind')]
    function SourceKind(const AValue: string): TCompleteResult;

    [McpCompleteTemplate(URI_SOURCE, 'name')]
    function SourceName(const AValue: string; AContext: TMCPCompletionContext): TCompleteResult;

    [McpComplete(PROMPT_EXPLORE, 'database')]
    function ExploreDatabase(const AValue: string): TCompleteResult;
  end;

/// <summary>
///   The members of ACandidates that start with APrefix, ignoring case, sorted. All of them for an empty prefix.
/// </summary>
function MatchingPrefix(const ACandidates: TArray<string>; const APrefix: string): TArray<string>;

implementation

uses
  System.NetEncoding, System.Generics.Collections,

  MCPConnect.MCP.Response,
  MCPConnect.MCP.Types.Base,
  MCPConnect.MCP.Types.Tools,

  FireLink.Database.Intf,
  FireLink.Database.Catalog,
  FireLink.Database.Tools;

const
  OBJECT_KINDS: TArray<string> = ['procedure', 'trigger', 'package'];

/// <summary>
///   A template placeholder as the user meant it: values arrive percent-encoded in the URI.
/// </summary>
function Decoded(const AValue: string): string;
begin
  Result := TNetEncoding.URL.Decode(AValue);
end;

/// <summary>
///   The text of a tool answer. Frees the answer, and raises with its text when it is an error, so a resource that
///   cannot be read fails the read instead of passing the error off as content.
/// </summary>
function ToolText(AResponse: TMCPResponse): string;
begin
  try
    var LResult := AResponse.Payload.AsObject as TCallToolResult;
    var LText := '';
    if LResult.Content.Count > 0 then
      LText := (LResult.Content[0] as TTextContent).Text;
    if LResult.IsError.GetValueOrDefault then
      raise Exception.Create(LText);
    Result := LText;
  finally
    AResponse.Free;
  end;
end;

function MatchingPrefix(const ACandidates: TArray<string>; const APrefix: string): TArray<string>;
begin
  var LList := TList<string>.Create;
  try
    for var LCandidate in ACandidates do
      if LCandidate.StartsWith(APrefix, True) then
        LList.Add(LCandidate);
    LList.Sort;
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function DatabaseNames(const APrefix: string): TArray<string>;
begin
  try
    Result := MatchingPrefix(TDatabaseCatalog.GetNames, APrefix);
  except
    Result := [];
  end;
end;

function RelationNames(const ADatabase: string; AKind: TRelationKind; const APrefix: string): TArray<string>;
var
  LNames: TArray<string>;
begin
  Result := [];
  if ADatabase = '' then
    Exit;
  try
    var LManager := TDatabaseCatalog.Open(ADatabase);
    for var LRelation in LManager.GetRelations(AKind) do
      LNames := LNames + [LRelation.Name];
    Result := MatchingPrefix(LNames, APrefix);
  except
    Result := [];
  end;
end;

/// <summary>
///   An already resolved argument of a completion request; empty when the client sent no context.
/// </summary>
function ContextValue(AContext: TMCPCompletionContext; const AName: string): string;
begin
  if Assigned(AContext) then
    Result := Decoded(AContext.ArgumentValue(AName))
  else
    Result := '';
end;

/// <summary>
///   AValues as a completion answer. A ready result rather than a bare array: MCPConnect answers an empty array with a
///   null result instead of an empty list of values.
/// </summary>
function Suggest(const AValues: TArray<string>): TCompleteResult;
begin
  Result := TCompleteResult.Create;
  Result.SetValues(AValues);
end;

function ObjectNames(const ADatabase, AKindText, APrefix: string): TArray<string>;
var
  LKind: TDBObjectKind;
begin
  Result := [];
  if SameText(AKindText, 'procedure') then
    LKind := okProcedure
  else if SameText(AKindText, 'trigger') then
    LKind := okTrigger
  else if SameText(AKindText, 'package') then
    LKind := okPackage
  else
    Exit;

  if ADatabase = '' then
    Exit;
  try
    var LManager := TDatabaseCatalog.Open(ADatabase);
    Result := MatchingPrefix(LManager.GetObjectNames(LKind, ''), APrefix);
  except
    // A kind the backend does not have (packages outside Oracle, procedures in SQLite) suggests nothing
    Result := [];
  end;
end;

{ TDatabaseResources }

function TDatabaseResources.GetDatabases: string;
begin
  var LTools := TDatabaseTools.Create;
  try
    Result := ToolText(LTools.ListDatabases);
  finally
    LTools.Free;
  end;
end;

function TDatabaseResources.GetTables(const ADatabase: string): string;
begin
  var LTools := TDatabaseTools.Create;
  try
    Result := ToolText(LTools.ListTables(Decoded(ADatabase)));
  finally
    LTools.Free;
  end;
end;

function TDatabaseResources.GetViews(const ADatabase: string): string;
begin
  var LTools := TDatabaseTools.Create;
  try
    Result := ToolText(LTools.ListViews(Decoded(ADatabase)));
  finally
    LTools.Free;
  end;
end;

function TDatabaseResources.GetTable(const ADatabase, ATable: string): string;
begin
  var LTools := TDatabaseTools.Create;
  try
    // One resource holds what a model needs to write a query against the table: its shape and its indexes
    Result := ToolText(LTools.GetTableMetadata(Decoded(ADatabase), Decoded(ATable))) + sLineBreak + sLineBreak +
      ToolText(LTools.ListIndexes(Decoded(ADatabase), Decoded(ATable)));
  finally
    LTools.Free;
  end;
end;

function TDatabaseResources.GetView(const ADatabase, AView: string): string;
begin
  var LTools := TDatabaseTools.Create;
  try
    Result := ToolText(LTools.GetViewMetadata(Decoded(ADatabase), Decoded(AView)));
  finally
    LTools.Free;
  end;
end;

function TDatabaseResources.GetSource(const ADatabase, AKind, AName: string): string;
begin
  var LTools := TDatabaseTools.Create;
  try
    Result := LTools.GetSource(Decoded(ADatabase), Decoded(AKind), Decoded(AName));
    // get_source answers in text whatever happens: a failure is told apart by its wording
    if Result.StartsWith('Get source FAILED') or Result.StartsWith('No source found') then
      raise Exception.Create(Result);
  finally
    LTools.Free;
  end;
end;

{ TDatabasePrompts }

function TDatabasePrompts.ExploreDatabase(const ADatabase: string): string;
begin
  Result := Format(
    'Explore the database "%0:s" through the FireLink tools and give me a map of it. ' +
    'Start with list_tables and list_views. For the tables that matter, read get_table_metadata and list_indexes, ' +
    'and follow the foreign keys to explain how the tables relate. Use execute_query only for small samples ' +
    '(SELECT with maxRows of 5 or so) when the names alone do not tell what a table holds. Never run ' +
    'execute_command. Finish with a short overview: the main entities, how they connect, and anything unusual.',
    [ADatabase]);
end;

{ TDatabaseCompletions }

function TDatabaseCompletions.TablesDatabase(const AValue: string): TCompleteResult;
begin
  Result := Suggest(DatabaseNames(AValue));
end;

function TDatabaseCompletions.ViewsDatabase(const AValue: string): TCompleteResult;
begin
  Result := Suggest(DatabaseNames(AValue));
end;

function TDatabaseCompletions.TableDatabase(const AValue: string): TCompleteResult;
begin
  Result := Suggest(DatabaseNames(AValue));
end;

function TDatabaseCompletions.TableName(const AValue: string; AContext: TMCPCompletionContext): TCompleteResult;
begin
  Result := Suggest(RelationNames(ContextValue(AContext, 'database'), rkTable, AValue));
end;

function TDatabaseCompletions.ViewDatabase(const AValue: string): TCompleteResult;
begin
  Result := Suggest(DatabaseNames(AValue));
end;

function TDatabaseCompletions.ViewName(const AValue: string; AContext: TMCPCompletionContext): TCompleteResult;
begin
  Result := Suggest(RelationNames(ContextValue(AContext, 'database'), rkView, AValue));
end;

function TDatabaseCompletions.SourceDatabase(const AValue: string): TCompleteResult;
begin
  Result := Suggest(DatabaseNames(AValue));
end;

function TDatabaseCompletions.SourceKind(const AValue: string): TCompleteResult;
begin
  Result := Suggest(MatchingPrefix(OBJECT_KINDS, AValue));
end;

function TDatabaseCompletions.SourceName(const AValue: string; AContext: TMCPCompletionContext): TCompleteResult;
begin
  Result := Suggest(ObjectNames(ContextValue(AContext, 'database'), ContextValue(AContext, 'kind'), AValue));
end;

function TDatabaseCompletions.ExploreDatabase(const AValue: string): TCompleteResult;
begin
  Result := Suggest(DatabaseNames(AValue));
end;

end.
