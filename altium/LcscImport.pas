{ Import LCSC/JLCPCB parts into Altium. Needs lcsc_server.py running.
  Run ImportLcsc and pick what to import. Symbol and footprint go into the
  SchLib/PcbLib of the focused project; a 3D model alone goes onto the
  selected PcbLib footprint. }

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
  LastError : String;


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


function FindProjectDoc(Kind : String) : String;
var
  Project : IProject;
  Doc     : IDocument;
  I       : Integer;
begin
  Result := '';
  Project := GetWorkspace.DM_FocusedProject;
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

procedure ImportPart(LcscId : String; DoSymbol, DoFootprint, Do3D : Boolean);
var
  SchLibPath, PcbLibPath, FpName, Done : String;
  Http : Variant;
  Lines, Info, Recs, F : TStringList;
  I : Integer;
begin
  SchLibPath := FindProjectDoc('SCHLIB');
  PcbLibPath := FindProjectDoc('PCBLIB');
  if DoSymbol and (SchLibPath = '') then
  begin
    ShowMessage('The focused project has no SchLib.');
    Exit;
  end;
  if DoFootprint and (PcbLibPath = '') then
  begin
    ShowMessage('The focused project has no PcbLib.');
    Exit;
  end;

  Http := HttpGet(SERVER_URL + '/part/' + LcscId);
  if VarIsNull(Http) then
  begin
    ShowMessage(LastError);
    Exit;
  end;

  Lines := TStringList.Create;
  Lines.Text := Http.ResponseText;
  Info := TStringList.Create;
  Recs := TStringList.Create;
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

  Done := '';
  FpName := Info.Values['footprint'];
  if DoFootprint then
  begin
    FpName := ImportFootprint(PcbLibPath, LcscId, Info, Recs, Do3D);
    if FpName = '' then
    begin
      Info.Free;
      Recs.Free;
      Exit;
    end;
    Done := 'Footprint: ' + FpName + #13#10;
  end;

  if DoSymbol then
    if ImportSymbol(SchLibPath, FpName, Info, Recs) then
      Done := Done + 'Symbol: ' + Info.Values['name'] + #13#10;

  if Done <> '' then
    ShowMessage('Imported ' + LcscId + #13#10 + Done + 'Save the libraries to keep it.');
  Info.Free;
  Recs.Free;
end;


procedure Import3DToFootprint(LcscId : String);
var
  Lib       : IPCB_Library;
  Board     : IPCB_Board;
  Fp        : IPCB_LibComponent;
  Iter      : IPCB_GroupIterator;
  Prim      : IPCB_Primitive;
  OldBodies : TList;
  Http      : Variant;
  Info      : TStringList;
  PcbLibPath, FilePath, Msg, AlignText : String;
  I, PadCount : Integer;
  PadMinX, PadMaxX, PadMinY, PadMaxY : Double;
  PadW, PadH, EePadW, EePadH : Double;
  TargetX, TargetY : Double;
  UsePads : Boolean;
begin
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

  if UsePads then AlignText := 'pads' else AlignText := 'footprint origin';
  if Msg <> '' then Msg := #13#10#13#10 + Msg;
  ShowMessage('Imported ' + Info.Values['name'] + ' (' + LcscId + ')' + #13#10 +
              'Package: ' + Info.Values['package'] + #13#10 +
              'Height: ' + FormatFloat('0.00', Um(Info, 'height_um')) + ' mm, ' +
              'rotation Z: ' + FormatFloat('0', Um(Info, 'rot_z_mdeg')) + ' deg' + #13#10 +
              'Aligned to: ' + AlignText + Msg);
  Info.Free;
end;


{ --- dialog --------------------------------------------------------------- }

function AddCheck(Form : TForm; Caption : String; Top : Integer) : TCheckBox;
begin
  Result := TCheckBox.Create(Form);
  Result.Parent := Form;
  Result.Left := 12;
  Result.Top := Top;
  Result.Width := 276;
  Result.Caption := Caption;
  Result.Checked := True;
end;


procedure ImportLcsc;
var
  Form   : TForm;
  Lbl    : TLabel;
  Edit   : TEdit;
  CbSym, CbFp, Cb3D : TCheckBox;
  Btn    : TButton;
  LcscId : String;
  DoSym, DoFp, Do3D, Ok : Boolean;
begin
  Form := TForm.Create(nil);
  Form.Caption := 'Import LCSC part';
  Form.BorderStyle := bsDialog;
  Form.Position := poScreenCenter;
  Form.ClientWidth := 300;
  Form.ClientHeight := 196;

  Lbl := TLabel.Create(Form);
  Lbl.Parent := Form;
  Lbl.Left := 12;
  Lbl.Top := 12;
  Lbl.Caption := 'LCSC part number';

  Edit := TEdit.Create(Form);
  Edit.Parent := Form;
  Edit.Left := 12;
  Edit.Top := 30;
  Edit.Width := 276;

  CbSym := AddCheck(Form, 'Symbol', 62);
  CbFp  := AddCheck(Form, 'Footprint', 84);
  Cb3D  := AddCheck(Form, '3D model', 106);

  Lbl := TLabel.Create(Form);
  Lbl.Parent := Form;
  Lbl.Left := 12;
  Lbl.Top := 132;
  Lbl.Caption := '3D model alone goes on the selected PcbLib footprint.';

  Btn := TButton.Create(Form);
  Btn.Parent := Form;
  Btn.Left := 132;
  Btn.Top := 160;
  Btn.Width := 75;
  Btn.Caption := 'Import';
  Btn.ModalResult := mrOk;
  Btn.Default := True;

  Btn := TButton.Create(Form);
  Btn.Parent := Form;
  Btn.Left := 213;
  Btn.Top := 160;
  Btn.Width := 75;
  Btn.Caption := 'Cancel';
  Btn.ModalResult := mrCancel;
  Btn.Cancel := True;

  Form.ActiveControl := Edit;
  Ok := Form.ShowModal = mrOk;
  LcscId := NormalizeId(Edit.Text);
  DoSym := CbSym.Checked;
  DoFp := CbFp.Checked;
  Do3D := Cb3D.Checked;
  Form.Free;

  if not Ok or (LcscId = '') then Exit;
  if DoSym or DoFp then
    ImportPart(LcscId, DoSym, DoFp, Do3D)
  else if Do3D then
    Import3DToFootprint(LcscId)
  else
    ShowMessage('Nothing selected.');
end;
