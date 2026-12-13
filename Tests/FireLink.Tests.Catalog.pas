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

unit FireLink.Tests.Catalog;

interface

uses
  System.SysUtils, System.IOUtils,
  DUnitX.TestFramework,

  FireLink.Tests.Common,
  FireLink.Database.Catalog;

type
  [TestFixture]
  TDatabaseCatalogTest = class
  private
    FHome: TTestHome;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestEnsureConfigFileCreatesTheTemplate;

    [Test]
    procedure TestEnsureConfigFileNeverOverwrites;

    [Test]
    procedure TestTheTemplateConfiguresNoDatabase;

    [Test]
    procedure TestGetNamesListsEverySection;

    [Test]
    procedure TestGetInfoReadsTypeAndDescription;

    [Test]
    [TestCase('Missing', ',Confirm')]
    [TestCase('Confirm', 'confirm,Confirm')]
    [TestCase('ConfirmMixedCase', 'CoNfIrM,Confirm')]
    [TestCase('Allow', 'allow,Allow')]
    [TestCase('Deny', 'deny,Deny')]
    [TestCase('TypoIsDeny', 'alow,Deny')]
    procedure TestWritesPolicy(const AValue, AExpected: string);

    [Test]
    procedure TestOpenRejectsAnUnknownDatabase;

    [Test]
    procedure TestOpenRejectsASectionWithoutType;

    [Test]
    procedure TestOpenRejectsAnUnknownType;

    [Test]
    procedure TestOpenRejectsAPasswordWithoutScheme;

    [Test]
    procedure TestOpenRejectsAnUnknownPasswordScheme;

    [Test]
    procedure TestOpenConnectsToSQLite;

    [Test]
    procedure TestHardenPasswordsSealsPlainPasswords;

    [Test]
    procedure TestHardenPasswordsLeavesOtherSchemesAlone;
  end;

implementation

uses
  System.Rtti, System.TypInfo, System.IniFiles;

procedure TDatabaseCatalogTest.Setup;
begin
  FHome := TTestHome.Create;
end;

procedure TDatabaseCatalogTest.TearDown;
begin
  FreeAndNil(FHome);
end;

procedure TDatabaseCatalogTest.TestEnsureConfigFileCreatesTheTemplate;
begin
  Assert.IsFalse(TFile.Exists(TDatabaseCatalog.ConfigFileName));

  TDatabaseCatalog.EnsureConfigFile;

  Assert.IsTrue(TFile.Exists(TDatabaseCatalog.ConfigFileName));
  Assert.Contains(FHome.ReadIni, 'Writes');
end;

procedure TDatabaseCatalogTest.TestEnsureConfigFileNeverOverwrites;
begin
  FHome.WriteIni('[mine]'#13#10'Type=sqlite'#13#10);

  TDatabaseCatalog.EnsureConfigFile;

  Assert.AreEqual('[mine]'#13#10'Type=sqlite'#13#10, FHome.ReadIni);
end;

procedure TDatabaseCatalogTest.TestTheTemplateConfiguresNoDatabase;
begin
  TDatabaseCatalog.EnsureConfigFile;

  Assert.AreEqual(0, Length(TDatabaseCatalog.GetNames));
end;

procedure TDatabaseCatalogTest.TestGetNamesListsEverySection;
begin
  FHome.WriteIni('[first]'#13#10'Type=sqlite'#13#10'[second]'#13#10'Type=firebird'#13#10);

  var LNames := TDatabaseCatalog.GetNames;

  Assert.AreEqual(2, Length(LNames));
  Assert.AreEqual('first', LNames[0]);
  Assert.AreEqual('second', LNames[1]);
end;

procedure TDatabaseCatalogTest.TestGetInfoReadsTypeAndDescription;
begin
  FHome.WriteIni('[db]'#13#10'Type=postgres'#13#10'Description=The main one'#13#10);

  var LInfo := TDatabaseCatalog.GetInfo('db');

  Assert.AreEqual('db', LInfo.Name);
  Assert.AreEqual('postgres', LInfo.DBType);
  Assert.AreEqual('The main one', LInfo.Description);
end;

procedure TDatabaseCatalogTest.TestWritesPolicy(const AValue, AExpected: string);
begin
  if AValue = '' then
    FHome.WriteIni('[db]'#13#10'Type=sqlite'#13#10)
  else
    FHome.WriteIni('[db]'#13#10'Type=sqlite'#13#10'Writes=' + AValue + #13#10);

  var LInfo := TDatabaseCatalog.GetInfo('db');

  Assert.AreEqual(AExpected, TRttiEnumerationType.GetName<TWritePolicy>(LInfo.Writes));
end;

procedure TDatabaseCatalogTest.TestOpenRejectsAnUnknownDatabase;
begin
  FHome.WriteIni('[db]'#13#10'Type=sqlite'#13#10);

  Assert.WillRaise(
    procedure
    begin
      TDatabaseCatalog.Open('missing');
    end);
end;

procedure TDatabaseCatalogTest.TestOpenRejectsASectionWithoutType;
begin
  FHome.WriteIni('[db]'#13#10'Database=x.db'#13#10);

  Assert.WillRaise(
    procedure
    begin
      TDatabaseCatalog.Open('db');
    end);
end;

procedure TDatabaseCatalogTest.TestOpenRejectsAnUnknownType;
begin
  FHome.WriteIni('[db]'#13#10'Type=nosuchdb'#13#10);

  Assert.WillRaise(
    procedure
    begin
      TDatabaseCatalog.Open('db');
    end);
end;

procedure TDatabaseCatalogTest.TestOpenRejectsAPasswordWithoutScheme;
begin
  FHome.WriteIni('[db]'#13#10'Type=sqlite'#13#10'Database=' + FHome.PathOf('x.db') + #13#10'Password=secret'#13#10);

  Assert.WillRaise(
    procedure
    begin
      TDatabaseCatalog.Open('db');
    end);
end;

procedure TDatabaseCatalogTest.TestOpenRejectsAnUnknownPasswordScheme;
begin
  FHome.WriteIni('[db]'#13#10'Type=sqlite'#13#10'Database=' + FHome.PathOf('x.db') + #13#10'Password=rot13:frperg'#13#10);

  Assert.WillRaise(
    procedure
    begin
      TDatabaseCatalog.Open('db');
    end);
end;

procedure TDatabaseCatalogTest.TestOpenConnectsToSQLite;
begin
  var LFile := FHome.CreateSampleDatabase;
  FHome.WriteIni('[db]'#13#10'Type=sqlite'#13#10'Database=' + LFile + #13#10);

  var LManager := TDatabaseCatalog.Open('db');

  Assert.Contains(LManager.ExecuteQuery('SELECT COUNT(*) AS n FROM customers', 10).Rows, '3');
end;

procedure TDatabaseCatalogTest.TestHardenPasswordsSealsPlainPasswords;
begin
  FHome.WriteIni('; a comment that must survive'#13#10'[db]'#13#10'Type=postgres'#13#10'Password=plain:s3cret'#13#10);

  TDatabaseCatalog.HardenPasswords;

  var LIni := TIniFile.Create(TDatabaseCatalog.ConfigFileName);
  try
    var LPassword := LIni.ReadString('db', 'Password', '');
    Assert.StartsWith('dpapi:', LPassword);
    Assert.DoesNotContain(FHome.ReadIni, 's3cret');
  finally
    LIni.Free;
  end;
  Assert.Contains(FHome.ReadIni, '; a comment that must survive');
end;

procedure TDatabaseCatalogTest.TestHardenPasswordsLeavesOtherSchemesAlone;
begin
  FHome.WriteIni('[db]'#13#10'Type=postgres'#13#10'Password=env:SOME_VAR'#13#10);

  TDatabaseCatalog.HardenPasswords;

  var LIni := TIniFile.Create(TDatabaseCatalog.ConfigFileName);
  try
    Assert.AreEqual('env:SOME_VAR', LIni.ReadString('db', 'Password', ''));
  finally
    LIni.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TDatabaseCatalogTest);

end.
