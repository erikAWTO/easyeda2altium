# altium-lcsc-3d

Adds the 3D model of an LCSC/JLCPCB part to a footprint in an Altium PcbLib.

`server/` fetches the STEP file and placement from EasyEDA (via easyeda2kicad).
`altium/` is a DelphiScript that calls it.

## Run the server

```
cd server
py -m venv venv
venv\Scripts\pip install -r requirements.txt
venv\Scripts\python lcsc_server.py
```

## Use

Open `altium/LcscImport3D.PrjScr`, select a footprint in a PcbLib, run
`ImportLcsc3DModel` and enter the LCSC number.

The model is aligned to the footprint pads. Set `ALIGN_TO_PADS = False` to
align to the origin. STEP files are saved in `3D Models\` next to the PcbLib.

The Altium script has not been tested yet.
