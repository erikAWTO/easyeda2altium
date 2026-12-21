# altium-lcsc-3d

Imports LCSC/JLCPCB parts into Altium: symbol, footprint and 3D model.

![How it fits together](docs/overview.svg)

- `server/` fetches the part from EasyEDA (via easyeda2kicad) and converts it.
- `altium/` is a DelphiScript with an import dialog that calls the server.
- `extension/` is a Chrome extension that adds an Import button to lcsc.com
  and jlcpcb.com.

**Setup and usage, with pictures: [docs/GUIDE.md](docs/GUIDE.md)**

## Quick start

```
cd server
py -m venv venv
venv\Scripts\pip install -r requirements.txt
venv\Scripts\python lcsc_server.py
```

In Altium: open `altium/LcscImport.PrjScr`, then **File » Run Script... »
ImportLcsc**.

## Notes

Chrome Web Store package, listing text and images: `store/` (see `store/LISTING.md`).

Layer and colour settings are at the top of `altium/LcscImport.pas`.

The Altium script has not been tested yet. Untested parts: multi-unit symbols
(`PartCount`), slotted holes (`HoleWidth`), pin dot/clock symbols.

To have the server open the Altium dialog when a part is queued from the
browser and the dialog is closed (experimental, not tested):

```
venv\Scripts\python lcsc_server.py --altium "C:\Program Files\Altium\AD24\X2.EXE" --script C:\path\to\altium\LcscImport.PrjScr
```
