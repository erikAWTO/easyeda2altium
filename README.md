# altium-lcsc-3d

Imports LCSC/JLCPCB parts into Altium: symbol, footprint and 3D model.

`server/` fetches the part from EasyEDA (via easyeda2kicad) and converts it.
`altium/` is a DelphiScript that calls it.

## Run the server

```
cd server
py -m venv venv
venv\Scripts\pip install -r requirements.txt
venv\Scripts\python lcsc_server.py
```

## Use

Open `altium/LcscImport.PrjScr` and run `ImportLcsc`. Enter the LCSC number
and tick what to import:

- Symbol and footprint go into the SchLib and PcbLib of the focused project
  (e.g. a library package). The symbol is linked to the footprint by name.
- The 3D model goes on the imported footprint. If only "3D model" is ticked,
  it goes on the footprint selected in the PcbLib, aligned to its pads.

STEP files are saved in `3D Models\` next to the PcbLib. Layer and colour
settings are at the top of `LcscImport.pas`.

The Altium script has not been tested yet. Untested parts: multi-unit symbols
(`PartCount`), slotted holes (`HoleWidth`), pin dot/clock symbols.
