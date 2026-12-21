{ Import LCSC/JLCPCB parts into Altium. Needs lcsc_server.py running.
  Run ImportLcsc (dialog in LcscImport.dfm) and pick what to import.
  Symbol and footprint go into the SchLib/PcbLib of the focused project
  (or the first open project that has one);
  a 3D model alone goes onto the selected PcbLib footprint. }

const
  SERVER_URL     = 'http://127.0.0.1:5000';
  MODEL_SUBDIR   = '3D Models';   { next to the .PcbLib }
  ALIGN_TO_PADS  = True;          { 3D model alone: False aligns to the footprint origin }
  PAD_TOLERANCE  = 0.25;          { mm }

  MECH_3D        = eMechanical13;
  MECH_ASSEMBLY  = eMechanical13; { EasyEDA assembly and document layers }
  MECH_COURTYARD = eMechanical15; { EasyEDA component outline }

  SCH_LINE_COLOR = $000080;
  SCH_FILL_COLOR = $B0FFFF;

var
  LastError  : String;
  PartInfo   : TStringList;   { dialog state }
  PartRecs   : TStringList;
  PartId     : String;
  SchLibName : String;
  PcbLibName : String;
  Imported   : Boolean;       { current part done, next queued part may replace it }
  Busy       : Boolean;


{ --- helpers ------------------------------------------------------------- }

function HttpGet(Url : String) : Variant;
var
  Http : Variant;
begin
  Result := Null;
  LastError := '';
  try
    Http := CreateOleObject('WinHttp.WinHttpRequest.5.1');
    Http.SetTimeouts(5000, 5000, 30000, 120000);
    Http.Open('GET', Url, False);
    Http.Send;
  except
    LastError := 'Could not reach ' + SERVER_URL + '.' + #13#10 +
                 'Is lcsc_server.py running?';
    Exit;
  end;
  if Http.Status <> 200 then
  begin
    LastError := 'Server returned HTTP ' + IntToStr(Http.Status) + #13#10 + Http.ResponseText;
    Exit;
  end;
  Result := Http;
end;


function InfoInt(Info : TStringList; Key : String) : Integer;
begin
  Result := StrToIntDef(Info.Values[Key], 0);
end;


function Um(Info : TStringList; Key : String) : Double;
begin
  Result := InfoInt(Info, Key) / 1000.0;   { um -> mm, mdeg -> deg }
end;


function NormalizeId(S : String) : String;
begin
  Result := UpperCase(Trim(S));
  if (Result <> '') and (Result[1] <> 'C') then
    Result := 'C' + Result;
end;


function SplitBar(S : String) : TStringList;
var
  P : Integer;
begin
  Result := TStringList.Create;
  P := Pos('|', S);
  while P > 0 do
  begin
    Result.Add(Copy(S, 1, P - 1));
    S := Copy(S, P + 1, Length(S));
    P := Pos('|', S);
  end;
  Result.Add(S);
end;


function FI(F : TStringList; I : Integer) : Integer;
begin
  Result := StrToIntDef(F[I], 0);
end;


{ um field -> internal coordinate, relative to Base }
function FC(F : TStringList; I : Integer; Base : Integer) : Integer;
begin
  Result := Base + MMsToCoord(FI(F, I) / 1000.0);
end;


{ Downloads the STEP file. Returns the saved path, or '' on failure. }
function DownloadStep(LcscId, Dir, FileName : String) : String;
var
  Http : Variant;
  StepText : TStringList;
begin
  Result := '';
  Http := HttpGet(SERVER_URL + '/step/' + LcscId);
  if VarIsNull(Http) then Exit;
  { STEP is ASCII, so ResponseText is fine }
  StepText := TStringList.Create;
  StepText.Text := Http.ResponseText;
  if (StepText.Count > 0) and (Pos('ISO-10303-21', StepText[0]) = 1) then
  begin
    ForceDirectories(Dir);
    Result := Dir + FileName;
    StepText.SaveToFile(Result);
  end
  else
    LastError := 'Server did not return a STEP file for ' + LcscId + '.';
  StepText.Free;
end;


{ Adds a STEP body to Fp with its outline centred on TargetX/Y (internal coords).
  Call between PCBServer.PreProcess and PostProcess. }
function AddStepBody(Fp : IPCB_LibComponent; FilePath : String;
                     RotX, RotY, RotZ, DzMM : Double; TargetX, TargetY : Integer) : Boolean;
var
  Body  : IPCB_ComponentBody;
  Model : IPCB_Model;
  R     : TCoordRect;
begin
  Result := False;
  Body := PCBServer.PCBObjectFactory(eComponentBodyObject, eNoDimension, eCreate_Default);
  Model := Body.ModelFactory_FromFilename(FilePath, False);
  if Model = nil then Exit;
  Model.SetState(RotX, RotY, RotZ, MMsToCoord(DzMM));
  Body.Model := Model;
  Body.SetState_FromModel;
  Body.Layer := MECH_3D;
  Body.BodyProjection := eBoardSide_Top;
  Fp.AddPCBObject(Body);

  { Centre the outline on the target, wherever Altium put the model origin }
  R := Body.BoundingRectangle;
  Body.MoveByXY(Round(TargetX - (R.Left + R.Right) / 2),
                Round(TargetY - (R.Bottom + R.Top) / 2));
  PCBServer.SendMessageToRobots(Fp.I_ObjectAddress, c_Broadcast,
                                PCBM_BoardRegisteration, Body.I_ObjectAddress);
  Result := True;
end;


function FindDocIn(Project : IProject; Kind : String) : String;
var
  Doc : IDocument;
  I   : Integer;
begin
  Result := '';
  if Project = nil then Exit;
  for I := 0 to Project.DM_LogicalDocumentCount - 1 do
  begin
    Doc := Project.DM_LogicalDocuments(I);
    if UpperCase(Doc.DM_DocumentKind) = Kind then
    begin
      Result := Doc.DM_FullPath;
      Exit;
    end;
  end;
end;


{ The focused project's library, else the first open project that has one
  (so it still works when the script project itself is focused). }
function FindProjectDoc(Kind : String) : String;
var
  Workspace : IWorkspace;
  I         : Integer;
begin
  Workspace := GetWorkspace;
  Result := FindDocIn(Workspace.DM_FocusedProject, Kind);
  for I := 0 to Workspace.DM_ProjectCount - 1 do
  begin
    if Result <> '' then Exit;
    Result := FindDocIn(Workspace.DM_Projects(I), Kind);
  end;
end;


procedure ShowDoc(Kind, Path : String);
var
  ServerDoc : IServerDocument;
begin
  ServerDoc := Client.OpenDocument(Kind, Path);
  if ServerDoc <> nil then
    Client.ShowDocument(ServerDoc);
end;


{ --- footprint ------------------------------------------------------------ }

function FpLayer(Id : Integer) : Integer;
begin
  case Id of
    1:  Result := eTopLayer;
    2:  Result := eBottomLayer;
    3:  Result := eTopOverlay;
    4:  Result := eBottomOverlay;
    5:  Result := eTopPaste;
    6:  Result := eBottomPaste;
    7:  Result := eTopSolder;
    8:  Result := eBottomSolder;
    99: Result := MECH_COURTYARD;
  else
    Result := MECH_ASSEMBLY;   { 12, 13, 14, 15 }
  end;
end;


procedure AddPrim(Fp : IPCB_LibComponent; Prim : IPCB_Primitive);
begin
  Fp.AddPCBObject(Prim);
  PCBServer.SendMessageToRobots(Fp.I_ObjectAddress, c_Broadcast,
                                PCBM_BoardRegisteration, Prim.I_ObjectAddress);
end;


procedure AddRegion(Fp : IPCB_LibComponent; F : TStringList; First, N, Layer, X0, Y0 : Integer);
var
  Region  : IPCB_Region;
  Contour : IPCB_Contour;
  I       : Integer;
begin
  Region := PCBServer.PCBObjectFactory(eRegionObject, eNoDimension, eCreate_Default);
  Contour := PCBServer.PCBContourFactory;
  for I := 0 to N - 1 do
    Contour.AddPoint(FC(F, First + 2 * I, X0), FC(F, First + 2 * I + 1, Y0));
  Region.SetOutlineContour(Contour);
  Region.Layer := Layer;
  AddPrim(Fp, Region);
end;


procedure AddPad(Fp : IPCB_LibComponent; F : TStringList; X0, Y0 : Integer);
var
  Pad : IPCB_Pad;
  Shape, LayerCode : String;
  W, H, Hole, N : Integer;
begin
  { PAD|name|shape|x|y|w|h|rot|layer|hole|slot_len|slot_rot|plated|n|pts... }
  Shape := F[2];
  LayerCode := F[8];
  W := MMsToCoord(FI(F, 5) / 1000.0);
  H := MMsToCoord(FI(F, 6) / 1000.0);
  Hole := MMsToCoord(FI(F, 9) / 1000.0);
  N := FI(F, 13);

  Pad := PCBServer.PCBObjectFactory(ePadObject, eNoDimension, eCreate_Default);
  Pad.Mode := ePadMode_Simple;
  Pad.Name := F[1];
  Pad.X := FC(F, 3, X0);
  Pad.Y := FC(F, 4, Y0);

  if Shape = 'P' then
  begin
    { custom shape: small pad for the connection, regions for the shape }
    if W > H then W := H;
    W := W div 2;
    H := W;
    Pad.TopShape := eRounded;
  end
  else if Shape = 'R' then
    Pad.TopShape := eRectangular
  else
    Pad.TopShape := eRounded;
  Pad.MidShape := Pad.TopShape;
  Pad.BotShape := Pad.TopShape;
  Pad.TopXSize := W;  Pad.TopYSize := H;
  Pad.MidXSize := W;  Pad.MidYSize := H;
  Pad.BotXSize := W;  Pad.BotYSize := H;
  Pad.Rotation := FI(F, 7) / 1000.0;

  if LayerCode = 'M' then
  begin
    Pad.Layer := eMultiLayer;
    Pad.HoleSize := Hole;
    Pad.Plated := FI(F, 12) = 1;
    if FI(F, 10) > 0 then
    begin
      Pad.HoleType := eSlotHole;
      Pad.HoleWidth := MMsToCoord(FI(F, 10) / 1000.0);
      Pad.HoleRotation := FI(F, 11) / 1000.0;
    end;
  end
  else if LayerCode = 'B' then
    Pad.Layer := eBottomLayer
  else
    Pad.Layer := eTopLayer;
  AddPrim(Fp, Pad);

  if (Shape = 'P') and (N >= 3) then
  begin
    if LayerCode = 'B' then
    begin
      AddRegion(Fp, F, 14, N, eBottomLayer, X0, Y0);
      AddRegion(Fp, F, 14, N, eBottomSolder, X0, Y0);
      AddRegion(Fp, F, 14, N, eBottomPaste, X0, Y0);
    end
    else
    begin
      AddRegion(Fp, F, 14, N, eTopLayer, X0, Y0);
      AddRegion(Fp, F, 14, N, eTopSolder, X0, Y0);
      if LayerCode = 'T' then
        AddRegion(Fp, F, 14, N, eTopPaste, X0, Y0);
    end;
  end;
end;


procedure AddFootprintRecord(Fp : IPCB_LibComponent; F : TStringList; X0, Y0 : Integer);
var
  Track : IPCB_Track;
  Arc   : IPCB_Arc;
  Kind  : String;
begin
  Kind := F[0];
  if Kind = 'PAD' then
    AddPad(Fp, F, X0, Y0)
  else if Kind = 'LINE' then
  begin
    { LINE|layer|width|x1|y1|x2|y2 }
    Track := PCBServer.PCBObjectFactory(eTrackObject, eNoDimension, eCreate_Default);
    Track.Layer := FpLayer(FI(F, 1));
    Track.Width := MMsToCoord(FI(F, 2) / 1000.0);
    Track.X1 := FC(F, 3, X0);  Track.Y1 := FC(F, 4, Y0);
    Track.X2 := FC(F, 5, X0);  Track.Y2 := FC(F, 6, Y0);
    AddPrim(Fp, Track);
  end
  else if Kind = 'ARC' then
  begin
    { ARC|layer|width|cx|cy|r|start|end }
    Arc := PCBServer.PCBObjectFactory(eArcObject, eNoDimension, eCreate_Default);
    Arc.Layer := FpLayer(FI(F, 1));
    Arc.LineWidth := MMsToCoord(FI(F, 2) / 1000.0);
    Arc.XCenter := FC(F, 3, X0);
    Arc.YCenter := FC(F, 4, Y0);
    Arc.Radius := MMsToCoord(FI(F, 5) / 1000.0);
    Arc.StartAngle := FI(F, 6) / 1000.0;
    Arc.EndAngle := FI(F, 7) / 1000.0;
    AddPrim(Fp, Arc);
  end
  else if Kind = 'REGION' then
    { REGION|layer|n|pts... }
    AddRegion(Fp, F, 3, FI(F, 2), FpLayer(FI(F, 1)), X0, Y0);
end;


{ Returns the footprint name used, or '' if the import was cancelled. }
function ImportFootprint(PcbLibPath, LcscId : String; Info, Recs : TStringList;
                         With3D : Boolean) : String;
var
  Lib      : IPCB_Library;
  Board    : IPCB_Board;
  Fp, Old  : IPCB_LibComponent;
  F        : TStringList;
  I, X0, Y0, Answer : Integer;
  FpName, StepPath : String;
begin
  Result := '';
  FpName := Info.Values['footprint'];
  ShowDoc('PCBLIB', PcbLibPath);
  Lib := PCBServer.GetCurrentPCBLibrary;
  if Lib = nil then
  begin
    ShowMessage('Could not open ' + PcbLibPath);
    Exit;
  end;
  Board := Lib.Board;

  Old := Lib.GetComponentByName(FpName);
  if Old <> nil then
  begin
    Answer := MessageDlg('Footprint "' + FpName + '" already exists.' + #13#10 +
                         'Yes: replace it.  No: keep it and link the symbol to it.',
                         mtConfirmation, mbYesNoCancel, 0);
    if Answer = mrCancel then Exit;
    Result := FpName;
    if Answer = mrNo then Exit;
    Lib.RemoveComponent(Old);
  end;

  StepPath := '';
  for I := 0 to Recs.Count - 1 do
    if With3D and (Pos('MODEL|', Recs[I]) = 1) then
    begin
      StepPath := DownloadStep(LcscId, ExtractFilePath(Board.FileName) + MODEL_SUBDIR + '\',
                               LcscId + '_' + FpName + '.step');
      if StepPath = '' then
        ShowMessage('3D model skipped: ' + LastError);
    end;

  Fp := PCBServer.CreatePCBLibComp;
  Fp.Name := FpName;
  Fp.Description := Info.Values['description'];
  Lib.RegisterComponent(Fp);
  X0 := Board.XOrigin;
  Y0 := Board.YOrigin;

  PCBServer.PreProcess;
  for I := 0 to Recs.Count - 1 do
  begin
    F := SplitBar(Recs[I]);
    if (F[0] = 'MODEL') and (StepPath <> '') then
    begin
      { MODEL|cx|cy|rot_x|rot_y|rot_z|dz }
      if not AddStepBody(Fp, StepPath, FI(F, 3) / 1000.0, FI(F, 4) / 1000.0, FI(F, 5) / 1000.0,
                         FI(F, 6) / 1000.0, FC(F, 1, X0), FC(F, 2, Y0)) then
        ShowMessage('Altium could not load ' + StepPath);
    end
    else
      AddFootprintRecord(Fp, F, X0, Y0);
    F.Free;
  end;
  PCBServer.PostProcess;

  Lib.SetState_CurrentComponent(Fp);
  Board.ViewManager_FullUpdate;
  Result := FpName;
end;


{ --- symbol --------------------------------------------------------------- }

function Rot(Deg : Integer) : Integer;
begin
  case Deg of
    90:  Result := eRotate90;
    180: Result := eRotate180;
    270: Result := eRotate270;
  else
    Result := eRotate0;
  end;
end;


function PinType(S : String) : Integer;
begin
  if S = 'input' then Result := eElectricInput
  else if S = 'output' then Result := eElectricOutput
  else if S = 'io' then Result := eElectricIO
  else if S = 'power' then Result := eElectricPower
  else Result := eElectricPassive;
end;


function MilPoint(F : TStringList; I : Integer) : TLocation;
begin
  Result := Point(MilsToCoord(FI(F, I)), MilsToCoord(FI(F, I + 1)));
end;


procedure AddSchObj(Comp : ISch_Component; Obj : ISch_GraphicalObject; F : TStringList);
begin
  Obj.OwnerPartId := FI(F, 1);
  Obj.OwnerPartDisplayMode := 0;
  Comp.AddSchObject(Obj);
end;


procedure AddSymbolRecord(Comp : ISch_Component; F : TStringList);
var
  Kind : String;
  Pin  : ISch_Pin;
  Rect : ISch_Rectangle;
  Poly : ISch_Polyline;
  Ell  : ISch_Ellipse;
  Lbl  : ISch_Label;
  I, N : Integer;
begin
  Kind := F[0];
  if Kind = 'PIN' then
  begin
    { PIN|unit|number|name|x|y|length|orientation|type|dot|clock }
    Pin := SchServer.SchObjectFactory(ePin, eCreate_Default);
    Pin.Designator := F[2];
    Pin.Name := F[3];
    Pin.Location := MilPoint(F, 4);
    Pin.PinLength := MilsToCoord(FI(F, 6));
    Pin.Orientation := Rot(FI(F, 7));
    Pin.Electrical := PinType(F[8]);
    if FI(F, 9) = 1 then Pin.Symbol_OuterEdge := eDot;
    if FI(F, 10) = 1 then Pin.Symbol_InnerEdge := eClock;
    AddSchObj(Comp, Pin, F);
  end
  else if Kind = 'RECT' then
  begin
    { RECT|unit|x1|y1|x2|y2 }
    Rect := SchServer.SchObjectFactory(eRectangle, eCreate_Default);
    Rect.Location := MilPoint(F, 2);
    Rect.Corner := MilPoint(F, 4);
    Rect.LineWidth := eSmall;
    Rect.Color := SCH_LINE_COLOR;
    Rect.AreaColor := SCH_FILL_COLOR;
    Rect.IsSolid := True;
    AddSchObj(Comp, Rect, F);
  end
  else if Kind = 'POLY' then
  begin
    { POLY|unit|closed|filled|n|pts... }
    N := FI(F, 4);
    if FI(F, 2) = 1 then
    begin
      Poly := SchServer.SchObjectFactory(ePolygon, eCreate_Default);
      Poly.IsSolid := FI(F, 3) = 1;
      Poly.AreaColor := SCH_LINE_COLOR;
    end
    else
      Poly := SchServer.SchObjectFactory(ePolyline, eCreate_Default);
    Poly.LineWidth := eSmall;
    Poly.Color := SCH_LINE_COLOR;
    Poly.VerticesCount := N;
    for I := 0 to N - 1 do
      Poly.Vertex[I + 1] := MilPoint(F, 5 + 2 * I);
    AddSchObj(Comp, Poly, F);
  end
  else if Kind = 'ELLIPSE' then
  begin
    { ELLIPSE|unit|cx|cy|rx|ry|filled }
    Ell := SchServer.SchObjectFactory(eEllipse, eCreate_Default);
    Ell.Location := MilPoint(F, 2);
    Ell.Radius := MilsToCoord(FI(F, 4));
    Ell.SecondaryRadius := MilsToCoord(FI(F, 5));
    Ell.IsSolid := FI(F, 6) = 1;
    Ell.Color := SCH_LINE_COLOR;
    Ell.AreaColor := SCH_LINE_COLOR;
    Ell.LineWidth := eSmall;
    AddSchObj(Comp, Ell, F);
  end
  else if Kind = 'TEXT' then
  begin
    { TEXT|unit|x|y|rotation|size|text }
    Lbl := SchServer.SchObjectFactory(eLabel, eCreate_Default);
    Lbl.Location := MilPoint(F, 2);
    Lbl.Orientation := Rot(FI(F, 4));
    Lbl.Text := F[6];
    Lbl.Color := SCH_LINE_COLOR;
    AddSchObj(Comp, Lbl, F);
  end;
end;


procedure AddParam(Comp : ISch_Component; Name, Value : String);
var
  Param : ISch_Parameter;
begin
  if Value = '' then Exit;
  Param := SchServer.SchObjectFactory(eParameter, eCreate_Default);
  Param.Name := Name;
  Param.Text := Value;
  Param.IsHidden := True;
  Comp.AddSchObject(Param);
end;


function FindSchComponent(SchLib : ISch_Lib; Name : String) : ISch_Component;
var
  Iter : ISch_Iterator;
  Comp : ISch_Component;
begin
  Result := nil;
  Iter := SchLib.SchLibIterator_Create;
  Iter.AddFilter_ObjectSet(MkSet(eSchComponent));
  Comp := Iter.FirstSchObject;
  while Comp <> nil do
  begin
    if Comp.LibReference = Name then
    begin
      Result := Comp;
      Break;
    end;
    Comp := Iter.NextSchObject;
  end;
  SchLib.SchIterator_Destroy(Iter);
end;


function ImportSymbol(SchLibPath, FpName : String; Info, Recs : TStringList) : Boolean;
var
  SchLib : ISch_Lib;
  Comp, Old : ISch_Component;
  Impl   : ISch_Implementation;
  F      : TStringList;
  I, Units : Integer;
  Name   : String;
begin
  Result := False;
  Name := Info.Values['name'];
  ShowDoc('SCHLIB', SchLibPath);
  SchLib := SchServer.GetCurrentSchDocument;
  if (SchLib = nil) or (SchLib.ObjectID <> eSchLib) then
  begin
    ShowMessage('Could not open ' + SchLibPath);
    Exit;
  end;

  Old := FindSchComponent(SchLib, Name);
  if Old <> nil then
  begin
    if MessageDlg('Symbol "' + Name + '" already exists. Replace it?',
                  mtConfirmation, mbYesNo, 0) <> mrYes then Exit;
    SchLib.RemoveSchComponent(Old);
  end;

  SchServer.ProcessControl.PreProcess(SchLib, '');

  Comp := SchServer.SchObjectFactory(eSchComponent, eCreate_Default);
  Comp.CurrentPartID := 1;
  Comp.DisplayMode := 0;
  Comp.LibReference := Name;
  Comp.ComponentDescription := Info.Values['description'];
  Comp.Designator.Text := Info.Values['prefix'] + '?';
  Comp.Comment.Text := Info.Values['mpn'];
  Units := InfoInt(Info, 'units');
  if Units > 1 then
    Comp.PartCount := Units;

  for I := 0 to Recs.Count - 1 do
  begin
    F := SplitBar(Recs[I]);
    AddSymbolRecord(Comp, F);
    F.Free;
  end;

  AddParam(Comp, 'LCSC Part', Info.Values['lcsc']);
  AddParam(Comp, 'Manufacturer', Info.Values['manufacturer']);
  AddParam(Comp, 'Manufacturer Part', Info.Values['mpn']);
  AddParam(Comp, 'JLCPCB Part Class', Info.Values['jlc_class']);
  AddParam(Comp, 'Datasheet', Info.Values['datasheet']);

  if FpName <> '' then
  begin
    Impl := Comp.AddSchImplementation;
    Impl.ClearAllDatafileLinks;
    Impl.Description := 'Footprint';
    Impl.ModelName := FpName;
    Impl.ModelType := 'PCBLIB';
    Impl.AddDataFileLink(FpName, '', 'PCBLIB');
    Impl.IsCurrent := True;
  end;

  SchLib.AddSchComponent(Comp);
  SchServer.RobotManager.SendMessage(nil, c_BroadCast, SCHM_PrimitiveRegistration, Comp.I_ObjectAddress);
  SchLib.CurrentSchComponent := Comp;
  SchServer.ProcessControl.PostProcess(SchLib, '');
  SchLib.GraphicallyInvalidate;
  Result := True;
end;


{ --- entry points --------------------------------------------------------- }

procedure ParsePart(Text : String; Info, Recs : TStringList);
var
  Lines, F : TStringList;
  I : Integer;
begin
  Info.Clear;
  Recs.Clear;
  Lines := TStringList.Create;
  Lines.Text := Text;
  for I := 0 to Lines.Count - 1 do
  begin
    if Pos('INFO|', Lines[I]) = 1 then
    begin
      F := SplitBar(Lines[I]);
      Info.Values[F[1]] := F[2];
      F.Free;
    end
    else if Lines[I] <> '' then
      Recs.Add(Lines[I]);
  end;
  Lines.Free;
end;


{ Returns a short summary, or '' if nothing was imported. }
function ImportPart(LcscId : String; Info, Recs : TStringList;
                    DoSymbol, DoFootprint, Do3D : Boolean) : String;
var
  SchLibPath, PcbLibPath, FpName : String;
begin
  Result := '';
  SchLibPath := FindProjectDoc('SCHLIB');
  PcbLibPath := FindProjectDoc('PCBLIB');
  if DoSymbol and (SchLibPath = '') then
  begin
    ShowMessage('No open project has a SchLib.');
    Exit;
  end;
  if DoFootprint and (PcbLibPath = '') then
  begin
    ShowMessage('No open project has a PcbLib.');
    Exit;
  end;

  FpName := Info.Values['footprint'];
  if DoFootprint then
  begin
    FpName := ImportFootprint(PcbLibPath, LcscId, Info, Recs, Do3D);
    if FpName = '' then Exit;
    Result := 'footprint';
  end;

  if DoSymbol then
    if ImportSymbol(SchLibPath, FpName, Info, Recs) then
    begin
      if Result <> '' then Result := Result + ' and ';
      Result := Result + 'symbol';
    end;
end;


{ Returns a short summary, or '' if nothing was imported. }
function Import3DToFootprint(LcscId : String) : String;
var
  Lib       : IPCB_Library;
  Board     : IPCB_Board;
  Fp        : IPCB_LibComponent;
  Iter      : IPCB_GroupIterator;
  Prim      : IPCB_Primitive;
  OldBodies : TList;
  Http      : Variant;
  Info      : TStringList;
  PcbLibPath, FilePath, Msg : String;
  I, PadCount : Integer;
  PadMinX, PadMaxX, PadMinY, PadMaxY : Double;
  PadW, PadH, EePadW, EePadH : Double;
  TargetX, TargetY : Double;
  UsePads : Boolean;
begin
  Result := '';
  Lib := PCBServer.GetCurrentPCBLibrary;
  if Lib = nil then
  begin
    PcbLibPath := FindProjectDoc('PCBLIB');
    if PcbLibPath <> '' then
    begin
      ShowDoc('PCBLIB', PcbLibPath);
      Lib := PCBServer.GetCurrentPCBLibrary;
    end;
  end;
  if Lib = nil then
  begin
    ShowMessage('Open a PCB library (.PcbLib) and select a footprint first.');
    Exit;
  end;
  Board := Lib.Board;
  Fp := Lib.CurrentComponent;
  if Fp = nil then
  begin
    ShowMessage('No footprint selected.');
    Exit;
  end;
  if Board.FileName = '' then
  begin
    ShowMessage('Save the library first (the STEP file is stored next to it).');
    Exit;
  end;

  Http := HttpGet(SERVER_URL + '/info/' + LcscId);
  if VarIsNull(Http) then
  begin
    ShowMessage(LastError);
    Exit;
  end;
  Info := TStringList.Create;
  Info.Text := Http.ResponseText;

  FilePath := DownloadStep(LcscId, ExtractFilePath(Board.FileName) + MODEL_SUBDIR + '\',
                           LcscId + '_' + Info.Values['filename']);
  if FilePath = '' then
  begin
    ShowMessage(LastError);
    Info.Free;
    Exit;
  end;

  PadCount := 0;
  PadMinX := 0; PadMaxX := 0; PadMinY := 0; PadMaxY := 0;
  OldBodies := TList.Create;
  Iter := Fp.GroupIterator_Create;
  Iter.AddFilter_ObjectSet(MkSet(ePadObject, eComponentBodyObject));
  Prim := Iter.FirstPCBObject;
  while Prim <> nil do
  begin
    if Prim.ObjectId = ePadObject then
    begin
      if PadCount = 0 then
      begin
        PadMinX := Prim.X; PadMaxX := Prim.X;
        PadMinY := Prim.Y; PadMaxY := Prim.Y;
      end
      else
      begin
        if Prim.X < PadMinX then PadMinX := Prim.X;
        if Prim.X > PadMaxX then PadMaxX := Prim.X;
        if Prim.Y < PadMinY then PadMinY := Prim.Y;
        if Prim.Y > PadMaxY then PadMaxY := Prim.Y;
      end;
      Inc(PadCount);
    end
    else
      OldBodies.Add(Prim);
    Prim := Iter.NextPCBObject;
  end;
  Fp.GroupIterator_Destroy(Iter);

  if OldBodies.Count > 0 then
    if MessageDlg('Footprint "' + Fp.Name + '" already has ' + IntToStr(OldBodies.Count) +
                  ' 3D body/bodies. Remove?', mtConfirmation, mbYesNo, 0) <> mrYes then
      OldBodies.Clear;

  { Target for the model centre, internal coords }
  UsePads := ALIGN_TO_PADS and (PadCount > 0) and (InfoInt(Info, 'pad_count') > 0);
  Msg := '';
  if UsePads then
  begin
    TargetX := (PadMinX + PadMaxX) / 2 + MMsToCoord(Um(Info, 'center_x_um') - Um(Info, 'pad_cx_um'));
    TargetY := (PadMinY + PadMaxY) / 2 + MMsToCoord(Um(Info, 'center_y_um') - Um(Info, 'pad_cy_um'));

    PadW := CoordToMMs(PadMaxX - PadMinX);
    PadH := CoordToMMs(PadMaxY - PadMinY);
    EePadW := Um(Info, 'pad_w_um');
    EePadH := Um(Info, 'pad_h_um');
    if (Abs(PadW - EePadW) > PAD_TOLERANCE) or (Abs(PadH - EePadH) > PAD_TOLERANCE) then
    begin
      if (Abs(PadW - EePadH) <= PAD_TOLERANCE) and (Abs(PadH - EePadW) <= PAD_TOLERANCE) then
        Msg := 'Footprint is rotated 90 deg vs EasyEDA. Fix the body Z rotation.'
      else
        Msg := 'Pad span ' + FormatFloat('0.00', PadW) + ' x ' + FormatFloat('0.00', PadH) +
               ' mm, EasyEDA has ' + FormatFloat('0.00', EePadW) + ' x ' + FormatFloat('0.00', EePadH) +
               ' mm. Check the model position.';
    end;
  end
  else
  begin
    TargetX := Board.XOrigin + MMsToCoord(Um(Info, 'center_x_um'));
    TargetY := Board.YOrigin + MMsToCoord(Um(Info, 'center_y_um'));
  end;

  PCBServer.PreProcess;
  for I := 0 to OldBodies.Count - 1 do
    Fp.RemovePCBObject(OldBodies[I]);
  OldBodies.Free;

  if not AddStepBody(Fp, FilePath, Um(Info, 'rot_x_mdeg'), Um(Info, 'rot_y_mdeg'),
                     Um(Info, 'rot_z_mdeg'), Um(Info, 'dz_um'),
                     Round(TargetX), Round(TargetY)) then
  begin
    PCBServer.PostProcess;
    ShowMessage('Altium could not load ' + FilePath);
    Info.Free;
    Exit;
  end;
  PCBServer.PostProcess;
  Board.ViewManager_FullUpdate;

  if Msg <> '' then ShowMessage(Msg);
  Result := '3D model on ' + Fp.Name;
  Info.Free;
end;


{ --- dialog (LcscImport.dfm) ------------------------------------------------ }

procedure SetStatus(Text : String; Color : TColor);
begin
  LcscForm.Status.Font.Color := Color;
  LcscForm.Status.Caption := Text;
  LcscForm.Status.Hint := Text;
end;


procedure SetValue(Lbl : TLabel; Text : String);
begin
  if Text = '' then Text := '-';
  Lbl.Caption := Text;
  Lbl.Hint := Text;
end;


procedure ClearPart;
begin
  PartId := '';
  Imported := False;
  SetValue(LcscForm.ValName, '');
  SetValue(LcscForm.ValManufacturer, '');
  SetValue(LcscForm.ValMpn, '');
  SetValue(LcscForm.ValPackage, '');
  SetValue(LcscForm.ValDescription, '');
  SetValue(LcscForm.ValClass, '');
  SetValue(LcscForm.ValContents, '');
end;


function HasModel : Boolean;
var
  I : Integer;
begin
  Result := False;
  for I := 0 to PartRecs.Count - 1 do
    if Pos('MODEL|', PartRecs[I]) = 1 then
    begin
      Result := True;
      Exit;
    end;
end;


procedure UpdateOptions;
var
  F : TLcscForm;
  Looked : Boolean;
begin
  F := LcscForm;
  Looked := PartId <> '';

  F.CheckSymbol.Enabled := SchLibName <> '';
  if SchLibName <> '' then F.HintSymbol.Caption := 'into ' + SchLibName
  else F.HintSymbol.Caption := 'no SchLib in any open project';

  F.CheckFootprint.Enabled := PcbLibName <> '';
  if PcbLibName <> '' then F.HintFootprint.Caption := 'into ' + PcbLibName
  else F.HintFootprint.Caption := 'no PcbLib in any open project';

  F.Check3D.Enabled := not Looked or HasModel;
  if Looked and not HasModel then
    F.Hint3D.Caption := 'this part has no 3D model'
  else if F.CheckFootprint.Checked and F.CheckFootprint.Enabled then
    F.Hint3D.Caption := 'on the imported footprint'
  else
    F.Hint3D.Caption := 'on the footprint selected in the PcbLib';

  F.ButtonImport.Enabled := Looked and (
    (F.CheckSymbol.Checked and F.CheckSymbol.Enabled) or
    (F.CheckFootprint.Checked and F.CheckFootprint.Enabled) or
    (F.Check3D.Checked and F.Check3D.Enabled));
  F.ButtonSaveStep.Enabled := Looked and HasModel;
  F.ButtonImport.Default := Looked;
  F.ButtonLookup.Default := not Looked;
end;


procedure TLcscForm.LcscFormShow(Sender : TObject);
begin
  if PartInfo = nil then PartInfo := TStringList.Create;
  if PartRecs = nil then PartRecs := TStringList.Create;
  SchLibName := ExtractFileName(FindProjectDoc('SCHLIB'));
  PcbLibName := ExtractFileName(FindProjectDoc('PCBLIB'));
  ClearPart;
  Busy := False;
  SetStatus('', clWindowText);
  UpdateOptions;
  EditId.SetFocus;
  QueueTimer.Enabled := True;
  QueueTimerTimer(nil);
end;


procedure TLcscForm.LcscFormClose(Sender : TObject; var Action : TCloseAction);
begin
  QueueTimer.Enabled := False;
end;


procedure TLcscForm.EditIdChange(Sender : TObject);
begin
  if PartId <> '' then
  begin
    ClearPart;
    SetStatus('', clWindowText);
    UpdateOptions;
  end;
end;


procedure TLcscForm.CheckClick(Sender : TObject);
begin
  UpdateOptions;
end;


procedure DoLookup(Id : String);
var
  F : TLcscForm;
  Contents : String;
  Http : Variant;
  I, Pins : Integer;
begin
  F := LcscForm;
  if Id = '' then Exit;
  ClearPart;
  UpdateOptions;
  SetStatus('Looking up ' + Id + '...', clGrayText);
  Screen.Cursor := crHourGlass;
  Application.ProcessMessages;
  try
    Http := HttpGet(SERVER_URL + '/part/' + Id);
  finally
    Screen.Cursor := crDefault;
  end;
  if VarIsNull(Http) then
  begin
    SetStatus(LastError, clRed);
    Exit;
  end;

  ParsePart(Http.ResponseText, PartInfo, PartRecs);
  PartId := Id;

  Pins := 0;
  for I := 0 to PartRecs.Count - 1 do
    if Pos('PIN|', PartRecs[I]) = 1 then Inc(Pins);
  Contents := IntToStr(Pins) + ' pins';
  if InfoInt(PartInfo, 'units') > 1 then
    Contents := Contents + ', ' + PartInfo.Values['units'] + ' units';
  if HasModel then Contents := Contents + ', 3D model'
  else Contents := Contents + ', no 3D model';

  SetValue(F.ValName, PartInfo.Values['name']);
  SetValue(F.ValManufacturer, PartInfo.Values['manufacturer']);
  SetValue(F.ValMpn, PartInfo.Values['mpn']);
  SetValue(F.ValPackage, PartInfo.Values['footprint']);
  SetValue(F.ValDescription, PartInfo.Values['description']);
  SetValue(F.ValClass, PartInfo.Values['jlc_class']);
  SetValue(F.ValContents, Contents);
  SetStatus('', clWindowText);
  UpdateOptions;
  if F.ButtonImport.Enabled then F.ButtonImport.SetFocus;
end;


procedure TLcscForm.ButtonLookupClick(Sender : TObject);
begin
  if Busy then Exit;
  Busy := True;
  try
    DoLookup(NormalizeId(EditId.Text));
  finally
    Busy := False;
  end;
end;


procedure TLcscForm.ButtonImportClick(Sender : TObject);
var
  DoSym, DoFp, Do3D : Boolean;
  Done : String;
begin
  if (PartId = '') or Busy then Exit;
  Busy := True;
  DoSym := CheckSymbol.Checked and CheckSymbol.Enabled;
  DoFp := CheckFootprint.Checked and CheckFootprint.Enabled;
  Do3D := Check3D.Checked and Check3D.Enabled;

  SetStatus('Importing ' + PartId + '...', clGrayText);
  Screen.Cursor := crHourGlass;
  Application.ProcessMessages;
  try
    if DoSym or DoFp then
      Done := ImportPart(PartId, PartInfo, PartRecs, DoSym, DoFp, Do3D)
    else
      Done := Import3DToFootprint(PartId);
  finally
    Screen.Cursor := crDefault;
    Busy := False;
  end;

  if Done = '' then
    SetStatus('Nothing imported', clRed)
  else
  begin
    SetStatus('Imported ' + Done, clGreen);
    Imported := True;
    EditId.SelectAll;
    EditId.SetFocus;
  end;
end;


procedure TLcscForm.ButtonSaveStepClick(Sender : TObject);
var
  Path : String;
begin
  if (PartId = '') or Busy then Exit;
  SaveStep.FileName := PartId + '_' + PartInfo.Values['footprint'] + '.step';
  if not SaveStep.Execute then Exit;
  Busy := True;
  Screen.Cursor := crHourGlass;
  try
    Path := DownloadStep(PartId, ExtractFilePath(SaveStep.FileName),
                         ExtractFileName(SaveStep.FileName));
  finally
    Screen.Cursor := crDefault;
    Busy := False;
  end;
  if Path = '' then
    SetStatus(LastError, clRed)
  else
    SetStatus('Saved ' + ExtractFileName(Path), clGreen);
end;


{ Picks up parts queued from the browser extension. }
procedure TLcscForm.QueueTimerTimer(Sender : TObject);
var
  Http : Variant;
  Id, Err : String;
  Waiting : Integer;
begin
  if Busy then Exit;
  Busy := True;
  Err := LastError;
  try
    if (PartId = '') or Imported then
    begin
      Http := HttpGet(SERVER_URL + '/queue/next');
      if not VarIsNull(Http) then
      begin
        Id := Trim(Http.ResponseText);
        if Id <> '' then
        begin
          EditId.Text := Id;
          DoLookup(Id);
        end;
      end;
    end;

    Waiting := 0;
    Http := HttpGet(SERVER_URL + '/queue/next?peek=1');
    if not VarIsNull(Http) then
      Waiting := StrToIntDef(Trim(Http.ResponseText), 0);
    if Waiting > 0 then
      QueueInfo.Caption := IntToStr(Waiting) + ' more from browser'
    else
      QueueInfo.Caption := '';
  finally
    LastError := Err;
    Busy := False;
  end;
end;


procedure ImportLcsc;
begin
  LcscForm.ShowModal;
end;
