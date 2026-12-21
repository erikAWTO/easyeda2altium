{ Add an LCSC 3D model to the current PcbLib footprint. Needs lcsc_server.py. }

const
  SERVER_URL    = 'http://127.0.0.1:5000';
  MODEL_SUBDIR  = '3D Models';   { next to the .PcbLib }
  ALIGN_TO_PADS = True;          { False: align to footprint origin }
  PAD_TOLERANCE = 0.25;          { mm }

var
  LastError : String;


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


procedure ImportLcsc3DModel;
var
  Lib       : IPCB_Library;
  Board     : IPCB_Board;
  Fp        : IPCB_LibComponent;
  Iter      : IPCB_GroupIterator;
  Prim      : IPCB_Primitive;
  OldBodies : TList;
  Body      : IPCB_ComponentBody;
  Model     : IPCB_Model;
  Http      : Variant;
  Info      : TStringList;
  StepText  : TStringList;
  LcscId, Dir, FilePath, Msg, AlignText : String;
  I, PadCount : Integer;
  PadMinX, PadMaxX, PadMinY, PadMaxY : Double;
  PadW, PadH, EePadW, EePadH : Double;
  TargetX, TargetY : Double;
  R : TCoordRect;
  UsePads : Boolean;
begin
  Lib := PCBServer.GetCurrentPCBLibrary;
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

  LcscId := NormalizeId(InputBox('Import LCSC 3D model',
              'LCSC part number for footprint "' + Fp.Name + '":', ''));
  if LcscId = '' then Exit;

  Http := HttpGet(SERVER_URL + '/info/' + LcscId);
  if VarIsNull(Http) then
  begin
    ShowMessage(LastError);
    Exit;
  end;
  Info := TStringList.Create;
  Info.Text := Http.ResponseText;

  { STEP is ASCII, so ResponseText is fine }
  Http := HttpGet(SERVER_URL + '/step/' + LcscId);
  if VarIsNull(Http) then
  begin
    ShowMessage(LastError);
    Info.Free;
    Exit;
  end;
  StepText := TStringList.Create;
  StepText.Text := Http.ResponseText;
  if (StepText.Count = 0) or (Pos('ISO-10303-21', StepText[0]) <> 1) then
  begin
    ShowMessage('Server did not return a STEP file for ' + LcscId + '.');
    StepText.Free;
    Info.Free;
    Exit;
  end;

  Dir := ExtractFilePath(Board.FileName) + MODEL_SUBDIR + '\';
  ForceDirectories(Dir);
  FilePath := Dir + LcscId + '_' + Info.Values['filename'];
  StepText.SaveToFile(FilePath);
  StepText.Free;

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
  begin
    Prim := OldBodies[I];
    Fp.RemovePCBObject(Prim);
  end;
  OldBodies.Free;

  Body := PCBServer.PCBObjectFactory(eComponentBodyObject, eNoDimension, eCreate_Default);
  Model := Body.ModelFactory_FromFilename(FilePath, False);
  if Model = nil then
  begin
    PCBServer.PostProcess;
    ShowMessage('Altium could not load ' + FilePath);
    Info.Free;
    Exit;
  end;
  Model.SetState(Um(Info, 'rot_x_mdeg'), Um(Info, 'rot_y_mdeg'), Um(Info, 'rot_z_mdeg'),
                 MMsToCoord(Um(Info, 'dz_um')));
  Body.Model := Model;
  Body.SetState_FromModel;
  Body.Layer := eMechanical13;
  Body.BodyProjection := eBoardSide_Top;

  Fp.AddPCBObject(Body);

  { Centre the outline on the target, wherever Altium put the model origin }
  R := Body.BoundingRectangle;
  Body.MoveByXY(Round(TargetX - (R.Left + R.Right) / 2),
                Round(TargetY - (R.Bottom + R.Top) / 2));

  PCBServer.SendMessageToRobots(Fp.I_ObjectAddress, c_Broadcast,
                                PCBM_BoardRegisteration, Body.I_ObjectAddress);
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
