# PC15: the desktop has a PDF viewer and LibreOffice

Status: **Approved** (owner, 2026-12-11: "for ade-computer, let's add pdf viewer, libreoffice"). Risk: **medium**
(Ubuntu packages are added to the image, as PC14 did; nothing touches secrets, sign-in or a live system).
Verification: `bash tests/run.sh` (README, "Verification command"). CI's `pull_request` run builds the image
(`ADE_COMPUTER_IMAGE_TESTS=1`, amd64). The reviewer records both.

## Today
The desktop has no PDF viewer and no office suite. A PDF opens only in Brave, and a `.docx`, `.xlsx` or `.pptx`
opens in nothing. `pdftotext` (poppler-utils) is there for agents, but a person has nothing to read a PDF with.

```
# image/packages.txt:49-55
putty
putty-tools
sqlitebrowser
postgresql-client
default-mysql-client
sqlite3
redis-tools
```

## The change
Defaults (the coordinator's): **Atril** is the PDF viewer, because it is Xubuntu's own document viewer and fits XFCE.
**LibreOffice** comes as Writer, Calc and Impress with its GTK 3 look. It does not include Base, which needs Java.

```diff
 sqlite3
 redis-tools
+# a PDF viewer and an office suite (owner, 2026-12-11): Atril (Xubuntu's document viewer) and LibreOffice Writer,
+# Calc and Impress (no Base, so no Java)
+atril
+libreoffice-writer
+libreoffice-calc
+libreoffice-impress
+libreoffice-gtk3
```
- `image/install.sh`: the image gets its own menu entries for these apps, made through `entry`, and hides the
  packages' entries, as it does for the other apps. They are "PDF viewer" (atril), "LibreOffice Writer",
  "LibreOffice Calc" and "LibreOffice Impress".
- In `/etc/xdg/mimeapps.list`, `application/pdf` opens in Atril. The OpenDocument and Microsoft Office types open in
  the matching LibreOffice app: `.odt` and `.docx` in Writer, `.ods` and `.xlsx` in Calc, `.odp` and `.pptx` in
  Impress.
- `image/apps.sh`: `ade-computer-apps` adds a line for "PDF viewer" (atril) and one for "LibreOffice"
  (libreoffice-writer).
- The image grows by LibreOffice's size, about 300 to 400 MB. The builder records the measured size in the PR.
- `.ade/context/computer.md`: the "Inside" list names the two apps.
- `CHANGELOG.md`: an `## Unreleased` entry. `VERSION` stays 0.1.6, because the release (0.1.7) gets its own yes.

## Acceptance criteria
1. **pdf_office_listed** (`tests/test_static.sh`):
   - `atril`, `libreoffice-writer`, `libreoffice-calc`, `libreoffice-impress` and `libreoffice-gtk3` are in the
     `[tools]` section of `image/packages.txt`.
   - Neither `libreoffice` (the whole suite), `libreoffice-base` nor any Java runtime is listed.
2. **The image test, the apps run** (`tests/test_image.sh` `image_desktop_apps`, CI, amd64):
   - `atril --version` prints a version.
   - `soffice --version` prints `LibreOffice` followed by a version.
   - `java` is not on PATH.
   - `ade-computer-apps` lists both apps as installed.
3. **The image test, a document converts** (`tests/test_image.sh`, CI, amd64): as `ade`,
   `soffice --headless --convert-to pdf` turns a small `.txt` into a PDF, and `pdftotext` reads its words back.
4. **The image test, menu and defaults** (`tests/test_image.sh`, CI, amd64):
   - The new `ade-computer-*.desktop` entries pass `desktop-file-validate`, which the existing loop already does.
   - `xdg-mime query default application/pdf` names the Atril entry.
   - `xdg-mime query default` for the `.docx` type names the Writer entry.

## Not in this story
- The release (VERSION 0.1.7, the GHCR image): its own yes.
- An arm64 image run: CI builds amd64. PC12's arm64 check on a Mac is repeated after the release.
- LibreOffice Draw, Math and Base. Opening a PDF from the ADE terminal's Preview in Atril.
- Moving running computers to the new image: the owner's own step after the release.

## Verification (reviewer, 2026-12-12)
Gate: `bash tests/run.sh` on d8de38e (image tests off locally, as every earlier gate), exit 0:

```
ok    test_image.sh: 0 ran, 12 skipped
ok    test_launcher.sh: 19 ran, 2 skipped
ok    test_static.sh: 10 ran, 0 skipped
ok
```

- AC1: `pdf_office_listed` (test_static.sh) runs and passes. It fails if atril, libreoffice-writer/-calc/-impress or
  libreoffice-gtk3 is missing from `[tools]`, or if `libreoffice`, `libreoffice-base` or a Java package is listed.
- AC2-AC4: `image_desktop_apps` (test_image.sh) is skipped locally. Read, not run: it checks the atril and soffice
  versions, no `java` on PATH, a .txt converted to PDF as ade and read back by pdftotext, a valid entry per app with
  its Exec on PATH, the packages' own entries hidden, and `xdg-mime query default` for all 7 MIME types. Each
  assertion fails if the install.sh line it covers is removed. `install_script_alone` also checks the hide lines.
  The record for these is CI on PR #18 (amd64, ADE_COMPUTER_IMAGE_TESTS=1): run 48952372914, pending at the time of
  this entry. The builder ran them on arm64.
- Quick review, no material findings. install.sh entries, hide lines and mimeapps.list match the tests and stay
  within the story. Judgment call confirmed: hiding LibreOffice Draw's and Start Center's menu entries is within the
  story (Impress pulls Draw in; the story says Draw is not offered); it is tested (`hidden libreoffice-draw`,
  `hidden libreoffice-startcenter`). Minor note: mimeapps.list now overwrites with the whole list in one printf; any
  later addition must keep the Brave lines.

### CI (2026-12-12, recorded by the coordinator from the run's log)
Run 48952372914 on PR #18, `ci / verify` (amd64, `ADE_COMPUTER_IMAGE_TESTS=1 bash tests/run.sh`): **pass**, 16m31s.

```
ok    test_image.sh: 12 ran, 0 skipped
ok    test_launcher.sh: 21 ran, 0 skipped
ok    test_static.sh: 10 ran, 0 skipped
ok
```

AC2-AC4 (`image_desktop_apps`) ran and passed. PC15 is **Done**.
