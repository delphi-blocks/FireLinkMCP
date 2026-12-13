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

unit FireLink.Config;

interface

uses
  System.SysUtils, System.Classes,
  IdGlobal, IdContext, IdBaseComponent, IdComponent,
  IdCustomTCPServer, IdCustomHTTPServer, IdHTTPServer,

  MCPConnect.MCP.Server,
  MCPConnect.MCP.Server.Api,

  MCPConnect.Configuration.MCP,
  MCPConnect.Configuration.Auth,
  MCPConnect.Configuration.Legacy,

  MCPConnect.Content.Writers.RTL,
  MCPConnect.Content.Writers.VCL;

type
  TServerConfigurator = class
    class procedure ConfigureServer(AServer: TMCPServer);
  end;

implementation

uses
  System.IOUtils,
  FireLink.Database.Catalog,
  FireLink.Database.Tools,
  FireLink.Database.Resources;

{ TServerConfigurator }

class procedure TServerConfigurator.ConfigureServer(AServer: TMCPServer);
var
  LDataPath: string;
begin
  // Create the database config file with commented examples on first run.
  TDatabaseCatalog.EnsureConfigFile();
  // Seal any plaintext password (plain:) into a DPAPI blob (Windows only). The
  // ones added while the server is running are sealed by TDatabaseCatalog.Open.
  TDatabaseCatalog.HardenPasswords();

  LDataPath := TPath.Combine(TPath.GetAppPath, 'data');

  AServer

    .Plugin.Configure<IMCPConfig>
      .Server
        .SetName('firelink-mcp-server')
        .SetVersion('2.0.0')
        .SetCapabilities([TMCPCapability.Tools, TMCPCapability.Resources, TMCPCapability.Prompts,
          TMCPCapability.Completions])

        .RegisterWriter(TMCPImageWriter)
        .RegisterWriter(TMCPPictureWriter)
        .RegisterWriter(TMCPStreamWriter)
        .RegisterWriter(TMCPStringListWriter)
      .BackToMCP

      .Security
        .SetCORS(True)
        .SetAllowedMethods(['POST'])
        .SetAllowedOrigins(['*'])
      .BackToMCP

      .Tools
        .RegisterClass(TDatabaseTools)
      .BackToMCP

      // The schema as resources (firelink://...), a prompt to explore a database, and completions that suggest
      // database, table, view and object names for both
      .Resources
        .RegisterClass(TDatabaseResources)
      .BackToMCP

      .Prompts
        .RegisterClass(TDatabasePrompts)
      .BackToMCP

      .Completions
        .RegisterClass(TDatabaseCompletions)
      .BackToMCP
    .BackToApp

    // MCPConnect speaks MCP 2026-07-28, which has no initialize handshake.
    // Clients still on 2025-06-18 / 2025-11-25 (Claude Code over stdio, by
    // default) open with initialize: this plugin answers it and relaxes the
    // header/_meta validation to Lenient. Results stay shaped as 2026-07-28.
    .Plugin.Configure<IMCPLegacyConfig>
      .SetEnabled(True)
      .SetLogWarning(False)
    .ApplyConfig
  ;
end;

end.
