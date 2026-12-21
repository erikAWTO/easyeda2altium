# Uploading easyeda2altium to the Chrome Web Store

Everything is in this kit. Text to paste is in `LISTING.md`.

## Before you start

- A Chrome Web Store developer account:
  https://chrome.google.com/webstore/devconsole (one-time US$5 registration).
- `PRIVACY.md` must be reachable online. It is, at
  https://github.com/erikAWTO/easyeda2altium/blob/master/store/PRIVACY.md

## Steps

1. **Developer Dashboard » Items » New item.** Upload
   `1-extension/easyeda2altium-<version>.zip`.

2. **Store listing tab**
   - Description, category, language: copy from `LISTING.md`.
   - Store icon: `2-store-icon/store-icon-128.png`.
   - Screenshots: everything in `3-screenshots/`, in file name order.
   - Small promo tile: `4-promo/promo-small.png`.
   - Homepage and support URL: from `LISTING.md`.

3. **Privacy practices tab**
   - Single purpose, the permission reasons and the remote code answer:
     copy from `LISTING.md`.
   - Data usage: tick nothing, then tick the three certifications.
   - Privacy policy URL: from `LISTING.md`.

4. **Distribution tab**
   - Visibility: Unlisted (people with the link), Public, or Private
     (your Google Workspace domain only).
   - Regions: all, unless you want to limit it.

5. **Test instructions**, if asked: copy "Notes for the reviewer" from
   `LISTING.md`.

6. **Submit for review.** It usually takes a few days. You get an email when
   it's approved or rejected.

## Later updates

Raise `version` in `extension/manifest.json`, run `python store/package.py`,
then in the dashboard open the item » Package » Upload new package, and submit
again.
