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
program FireLink.Tests.Framework;

{$IFNDEF TESTINSIGHT}
  {$APPTYPE CONSOLE}
{$ENDIF}

{$STRONGLINKTYPES ON}
uses
  System.SysUtils,
  {$IFDEF TESTINSIGHT}
  TestInsight.DUnitX,
  {$ELSE}
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  {$ENDIF }
  DUnitX.TestFramework,
  FireLink.Security.DPAPI in '..\Source\FireLink.Security.DPAPI.pas',
  FireLink.Database.Intf in '..\Source\FireLink.Database.Intf.pas',
  FireLink.Database.FireDAC in '..\Source\FireLink.Database.FireDAC.pas',
  FireLink.Database.Catalog in '..\Source\FireLink.Database.Catalog.pas',
  FireLink.Database.Tools in '..\Source\FireLink.Database.Tools.pas',
  FireLink.Database.Resources in '..\Source\FireLink.Database.Resources.pas',
  FireLink.Config in '..\Source\FireLink.Config.pas',
  FireLink.Tests.Common in 'FireLink.Tests.Common.pas',
  FireLink.Tests.Catalog in 'FireLink.Tests.Catalog.pas',
  FireLink.Tests.SQLite in 'FireLink.Tests.SQLite.pas',
  FireLink.Tests.Tools in 'FireLink.Tests.Tools.pas',
  FireLink.Tests.Server in 'FireLink.Tests.Server.pas';

var
  LRunner: ITestRunner;
  LResults: IRunResults;
  LLogger: ITestLogger;
  LNUnitLogger: ITestLogger;
begin
{$IFDEF TESTINSIGHT}
  TestInsight.DUnitX.RunRegisteredTests;
  Exit;
{$ENDIF}
  try
    TDUnitX.CheckCommandLine;
    LRunner := TDUnitX.CreateRunner;
    LRunner.UseRTTI := True;

    LLogger := TDUnitXConsoleLogger.Create(True);
    LRunner.AddLogger(LLogger);
    LNUnitLogger := TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile);
    LRunner.AddLogger(LNUnitLogger);
    LRunner.FailsOnNoAsserts := False;

    LResults := LRunner.Execute;
    if not LResults.AllPassed then
      System.ExitCode := EXIT_ERRORS;

    {$IFNDEF CI}
    if TDUnitX.Options.ExitBehavior = TDUnitXExitBehavior.Pause then
    begin
      System.Write('Done.. press <Enter> key to quit.');
      System.Readln;
    end;
    {$ENDIF}
  except
    on E: Exception do
      System.Writeln(E.ClassName, ': ', E.Message);
  end;
end.
