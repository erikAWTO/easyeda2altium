# Getting started

![How it fits together](overview.svg)

Three pieces: a small server on your PC, a script in Altium, and an optional
Chrome extension. Altium and the extension both talk to the server.

## 1. Start the server

Needs Python 3.10 or newer. In a terminal, from the repo folder:

```
cd server
py -m venv venv
venv\Scripts\pip install -r requirements.txt
venv\Scripts\python lcsc_server.py
```

Leave it running. Open <http://127.0.0.1:5000> in a browser to check: you
should see "LCSC STEP downloader".

Next time you only need the last line.

## 2. Altium

### Open the script and a library

1. **File » Open...** and pick `altium/LcscImport.PrjScr`. It shows up in the
   Projects panel.
2. Open the library package you want to import into, or make one:
   **File » New » Library » Integrated Library**, then add a Schematic Library
   and a PCB Library to it and save everything.

The script uses the SchLib and PcbLib of the focused project, or the first open
project that has them.

### Run it

**File » Run Script...**, expand `LcscImport.PrjScr` » `LcscImport.pas`, pick
**ImportLcsc** and press OK.

![Import dialog](altium-dialog.png)

*Mockup of the dialog layout; the real one uses your Windows theme.*

1. Type the LCSC number (`C2040` or just `2040`) and press **Look up**
   (or Enter).
2. Check the part details, untick what you don't want.
3. Press **Import**. The status line says what was added.
4. Save the SchLib and PcbLib.

The dialog stays open, so you can do the next part right away.

| You tick | What happens |
|---|---|
| Symbol + Footprint + 3D model | full part, symbol linked to the footprint |
| Footprint (+ 3D model) | footprint only, STEP in `3D Models\` next to the PcbLib |
| 3D model only | model added to the footprint **selected in the PcbLib**, lined up with its pads |
| Symbol only | symbol, linked to the EasyEDA footprint name |

**Save STEP...** saves just the STEP file wherever you like. No library needed.

### One click instead of Run Script (optional)

Make the script always available:
**Preferences » Scripting System » Global Projects » Install from file** and
pick `LcscImport.PrjScr`.

Add a menu entry or toolbar button: right-click the menu bar » **Customize...**
» pick a category » **New...**, then set

- Process: `ScriptingSystem:RunScript`
- Parameters: `ProjectName=C:\path\to\altium\LcscImport.PrjScr|ProcName=LcscImport.pas>ImportLcsc`
- Caption: `Import LCSC part`

and drag the new command onto a menu or toolbar. Menu names are from AD 20-24
and may differ in other versions.

## 3. Chrome extension (optional)

1. Go to `chrome://extensions`.
2. Turn on **Developer mode** (top right).
3. **Load unpacked** and pick the `extension/` folder.
4. Pin it from the puzzle-piece menu so the icon stays in the toolbar.

On a part page you get a card in the bottom right corner:

![Card on an LCSC part page](extension-card.png)

In search results each part gets an **Altium** chip:

![Chips in LCSC search results](extension-chips.png)

**Import to Altium** puts the part in a queue. While the Altium dialog is open
it picks queued parts up within a couple of seconds and looks them up; you
press Import there. **STEP** downloads the model straight to your Downloads
folder.

The toolbar popup shows whether the server is running, whether the Altium
dialog is open, and the queue. You can also type a part number there.

![Extension popup](extension-popup.png)

If the server runs on another port or machine, change it under **Settings**
in the popup.

## Troubleshooting

| Message | Fix |
|---|---|
| Could not reach http://127.0.0.1:5000 / Server offline | Start the server (step 1). |
| not found on EasyEDA, or EasyEDA refused the request | Wrong number, or EasyEDA is rate-limiting after many requests. Wait a few minutes. |
| No open project has a SchLib / PcbLib | Open your library package in Altium. |
| 3D model only does nothing useful | Select the target footprint in the PcbLib first. |
| Dialog doesn't open | Make sure `LcscImport.dfm` is next to `LcscImport.pas`. |
