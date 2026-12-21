# Chrome Web Store listing

Build with `python store/package.py`: writes `dist/easyeda2altium-<version>.zip` and an
upload kit with everything below (see `UPLOAD.md` for the steps;
bump `version` in `extension/manifest.json` for each upload). Copy the text below into
the Developer Dashboard. Images are in `store/images/`.

## Store listing tab

**Name** (from the manifest): easyeda2altium

**Summary** (from the manifest, 119/132 characters):

> Send LCSC and JLCPCB parts to Altium with one click, or download their STEP 3D models. Needs the easyeda2altium server.

**Category:** Productivity › Developer Tools (or Tools)

**Language:** English

**Description:**

```
Import electronic parts from LCSC and JLCPCB into Altium Designer: schematic symbol, PCB footprint and 3D model.

How it works
• On a part page on lcsc.com or jlcpcb.com you get an "Import to Altium" button.
• In search results each part gets a small "Altium" button.
• Click it and the part is sent to the easyeda2altium import dialog in Altium, where you check it and import it into your libraries.
• The STEP button downloads the part's 3D model directly, no Altium needed.
• The toolbar popup shows the parts waiting for Altium and lets you type a part number.

Requirements
This extension is the browser half of easyeda2altium. It talks only to the easyeda2altium server running on your own computer (http://127.0.0.1:5000) and does nothing without it. Setup takes a few minutes:
https://github.com/erikAWTO/easyeda2altium/blob/master/docs/GUIDE.md

Privacy
No accounts, no tracking, no data sent anywhere except to the server on your own computer. Only LCSC part numbers you click are sent.

easyeda2altium is an independent open source project and is not affiliated with or endorsed by LCSC, JLCPCB, EasyEDA or Altium.
```

**Homepage URL:** https://github.com/erikAWTO/easyeda2altium

**Support URL:** https://github.com/erikAWTO/easyeda2altium/issues

**Screenshots** (1280×800): `store/images/screenshot-1-card.png` … `screenshot-4-altium.png`, in that order.

**Store icon** (128×128): `store/images/store-icon-128.png`

**Small promo tile** (440×280): `store/images/promo-small.png`

`store/images/icon-preview.png` is only for checking the icon; don't upload it.
The icons are drawn by `store/make_icons.py`.

## Privacy practices tab

**Single purpose:**

```
Send LCSC/JLCPCB part numbers from the parts websites to the user's locally running easyeda2altium server, which imports the parts into Altium Designer or provides their STEP 3D model for download.
```

**Permission justifications:**

| Permission | Justification |
|---|---|
| storage | Stores the address of the user's local easyeda2altium server (default http://127.0.0.1:5000), set in the popup. |
| downloads | Downloads a part's STEP 3D model from the local server when the user clicks STEP. |
| Host permission: http://127.0.0.1/*, http://localhost/* | The extension sends the clicked part number to the easyeda2altium server on the user's own computer and reads its queue status. It contacts no other server. |
| Host permission (content script): lcsc.com, jlcpcb.com | Adds the "Import to Altium" and "STEP" buttons to part pages and search results on these parts websites, and reads the LCSC part number from the page URL or links. |

**Are you using remote code?** No. All JavaScript is in the package.

**Data usage:** tick none of the data types. The extension does not collect or transmit user data; the part numbers the user clicks go only to the server on the user's own computer.

Tick all three certifications (no selling data, no unrelated use, no credit-worthiness use).

**Privacy policy URL:** https://github.com/erikAWTO/easyeda2altium/blob/master/store/PRIVACY.md

## Distribution tab

**Visibility:** Unlisted is enough for a team: only people with the link can install it. Public makes it searchable. Private limits it to your Google Workspace domain.

## Notes for the reviewer

Paste into the test instructions field, if the dashboard asks:

```
The extension needs a local companion server, which is open source:
https://github.com/erikAWTO/easyeda2altium

To test without Altium:
1. git clone https://github.com/erikAWTO/easyeda2altium, then in server/:
   python -m venv venv && venv/bin/pip install -r requirements.txt && venv/bin/python lcsc_server.py
2. Open https://www.lcsc.com/product-detail/C2040.html
3. Click STEP in the card at the bottom right: the RP2040 3D model downloads.
4. Click Import to Altium: the part appears in the queue in the toolbar popup.
```
