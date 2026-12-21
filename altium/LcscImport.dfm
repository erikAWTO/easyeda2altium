object LcscForm: TLcscForm
  Left = 0
  Top = 0
  BorderIcons = [biSystemMenu]
  BorderStyle = bsDialog
  Caption = 'Import LCSC part'
  ClientHeight = 460
  ClientWidth = 440
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  OnClose = LcscFormClose
  OnShow = LcscFormShow
  PixelsPerInch = 96
  TextHeight = 15
  object LabelId: TLabel
    Left = 16
    Top = 14
    Width = 120
    Height = 15
    Caption = 'LCSC part number'
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clWindowText
    Font.Height = -12
    Font.Name = 'Segoe UI'
    Font.Style = [fsBold]
    ParentFont = False
  end
  object LabelIdHint: TLabel
    Left = 16
    Top = 63
    Width = 300
    Height = 15
    Caption = 'For example C2040, or click Import on lcsc.com'
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clGrayText
    Font.Height = -12
    Font.Name = 'Segoe UI'
    Font.Style = []
    ParentFont = False
  end
  object QueueInfo: TLabel
    Left = 224
    Top = 63
    Width = 200
    Height = 15
    Alignment = taRightJustify
    AutoSize = False
    Caption = ''
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clHotLight
    Font.Height = -12
    Font.Name = 'Segoe UI'
    Font.Style = []
    ParentFont = False
  end
  object EditId: TEdit
    Left = 16
    Top = 34
    Width = 300
    Height = 25
    CharCase = ecUpperCase
    TabOrder = 0
    OnChange = EditIdChange
  end
  object ButtonLookup: TButton
    Left = 324
    Top = 33
    Width = 100
    Height = 27
    Caption = 'Look up'
    Default = True
    TabOrder = 1
    OnClick = ButtonLookupClick
  end
  object GroupPart: TGroupBox
    Left = 16
    Top = 90
    Width = 408
    Height = 176
    Caption = ' Part '
    TabOrder = 2
    object CapName: TLabel
      Left = 14
      Top = 24
      Width = 84
      Height = 15
      AutoSize = False
      Caption = 'Name'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -12
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object CapManufacturer: TLabel
      Left = 14
      Top = 45
      Width = 84
      Height = 15
      AutoSize = False
      Caption = 'Manufacturer'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -12
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object CapMpn: TLabel
      Left = 14
      Top = 66
      Width = 84
      Height = 15
      AutoSize = False
      Caption = 'MPN'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -12
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object CapPackage: TLabel
      Left = 14
      Top = 87
      Width = 84
      Height = 15
      AutoSize = False
      Caption = 'Package'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -12
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object CapDescription: TLabel
      Left = 14
      Top = 108
      Width = 84
      Height = 15
      AutoSize = False
      Caption = 'Description'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -12
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object CapClass: TLabel
      Left = 14
      Top = 129
      Width = 84
      Height = 15
      AutoSize = False
      Caption = 'JLCPCB'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -12
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object CapContents: TLabel
      Left = 14
      Top = 150
      Width = 84
      Height = 15
      AutoSize = False
      Caption = 'Contents'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -12
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
    end
    object ValName: TLabel
      Left = 104
      Top = 24
      Width = 290
      Height = 15
      AutoSize = False
      Caption = '-'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
      ShowAccelChar = False
      ShowHint = True
    end
    object ValManufacturer: TLabel
      Left = 104
      Top = 45
      Width = 290
      Height = 15
      AutoSize = False
      Caption = '-'
      ShowAccelChar = False
      ShowHint = True
    end
    object ValMpn: TLabel
      Left = 104
      Top = 66
      Width = 290
      Height = 15
      AutoSize = False
      Caption = '-'
      ShowAccelChar = False
      ShowHint = True
    end
    object ValPackage: TLabel
      Left = 104
      Top = 87
      Width = 290
      Height = 15
      AutoSize = False
      Caption = '-'
      ShowAccelChar = False
      ShowHint = True
    end
    object ValDescription: TLabel
      Left = 104
      Top = 108
      Width = 290
      Height = 15
      AutoSize = False
      Caption = '-'
      ShowAccelChar = False
      ShowHint = True
    end
    object ValClass: TLabel
      Left = 104
      Top = 129
      Width = 290
      Height = 15
      AutoSize = False
      Caption = '-'
      ShowAccelChar = False
      ShowHint = True
    end
    object ValContents: TLabel
      Left = 104
      Top = 150
      Width = 290
      Height = 15
      AutoSize = False
      Caption = '-'
      ShowAccelChar = False
      ShowHint = True
    end
  end
  object GroupImport: TGroupBox
    Left = 16
    Top = 278
    Width = 408
    Height = 98
    Caption = ' Import '
    TabOrder = 3
    object CheckSymbol: TCheckBox
      Left = 14
      Top = 22
      Width = 86
      Height = 19
      Caption = 'Symbol'
      Checked = True
      State = cbChecked
      TabOrder = 0
      OnClick = CheckClick
    end
    object CheckFootprint: TCheckBox
      Left = 14
      Top = 45
      Width = 86
      Height = 19
      Caption = 'Footprint'
      Checked = True
      State = cbChecked
      TabOrder = 1
      OnClick = CheckClick
    end
    object Check3D: TCheckBox
      Left = 14
      Top = 68
      Width = 86
      Height = 19
      Caption = '3D model'
      Checked = True
      State = cbChecked
      TabOrder = 2
      OnClick = CheckClick
    end
    object HintSymbol: TLabel
      Left = 104
      Top = 24
      Width = 290
      Height = 15
      AutoSize = False
      Caption = '-'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -12
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
      ShowAccelChar = False
    end
    object HintFootprint: TLabel
      Left = 104
      Top = 47
      Width = 290
      Height = 15
      AutoSize = False
      Caption = '-'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -12
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
      ShowAccelChar = False
    end
    object Hint3D: TLabel
      Left = 104
      Top = 70
      Width = 290
      Height = 15
      AutoSize = False
      Caption = '-'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -12
      Font.Name = 'Segoe UI'
      Font.Style = []
      ParentFont = False
      ShowAccelChar = False
    end
  end
  object Status: TLabel
    Left = 16
    Top = 388
    Width = 408
    Height = 15
    AutoSize = False
    Caption = ''
    ShowAccelChar = False
    ShowHint = True
  end
  object ButtonSaveStep: TButton
    Left = 16
    Top = 416
    Width = 100
    Height = 28
    Caption = 'Save STEP...'
    Enabled = False
    TabOrder = 6
    OnClick = ButtonSaveStepClick
  end
  object ButtonImport: TButton
    Left = 244
    Top = 416
    Width = 88
    Height = 28
    Caption = 'Import'
    Enabled = False
    TabOrder = 4
    OnClick = ButtonImportClick
  end
  object ButtonClose: TButton
    Left = 336
    Top = 416
    Width = 88
    Height = 28
    Cancel = True
    Caption = 'Close'
    ModalResult = 2
    TabOrder = 5
  end
  object QueueTimer: TTimer
    Enabled = False
    Interval = 1500
    OnTimer = QueueTimerTimer
    Left = 392
    Top = 8
  end
  object SaveStep: TSaveDialog
    DefaultExt = 'step'
    Filter = 'STEP files (*.step)|*.step|All files (*.*)|*.*'
    Options = [ofOverwritePrompt, ofHideReadOnly, ofEnableSizing]
    Title = 'Save STEP file'
    Left = 360
    Top = 8
  end
end
