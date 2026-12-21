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

Open `altium/LcscImport.PrjScr`, then run one of:

- `ImportLcscPart`: adds symbol, footprint and 3D model to the SchLib and PcbLib
  of the focused project (e.g. a library package), linked to each other.
- `ImportLcsc3DModel`: adds only the 3D model to the selected PcbLib footprint,
  aligned to its pads.

STEP files are saved in `3D Models\` next to the PcbLib. Layer and colour
settings are at the top of `LcscImport.pas`.

The Altium script has not been tested yet. Untested parts: multi-unit symbols
(`PartCount`), slotted holes (`HoleWidth`), pin dot/clock symbols.

## Licence of the part data

EasyEDA marks its library data as copyright JLCEDA/EasyEDA, asks for the
source "JLCEDA/EasyEDA Official Library" (https://lceda.cn/, https://easyeda.com)
to be credited, and explicitly allows commercial use only inside JLCEDA/EasyEDA.
Check that this fits how you use the imported parts.
