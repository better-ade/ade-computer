# PC17: Go, Rust, Java and Python in the image

Status: **Approved** (owner, 2026-12-14: "can we also add go and rust", "and java", "and python"). Risk: **medium** (pinned
downloads in the image, as PC16; nothing touches secrets, sign-in or a live system).
Verification: `bash tests/run.sh`. CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64).

## Today
The image has Node, Bun and Ubuntu's `python3` without `pip` or `venv`. A project in Go, Rust or Java needs its tools
installed by hand in every new computer.

## The change
| Language | What | From |
|---|---|---|
| Go | 1.27.5 | go.dev |
| Rust | 1.100.1: rustc, cargo, clippy, rustfmt | static.rust-lang.org, the standalone build |
| Java | Temurin JDK 25.0.5.1+2, the current long-term release | Eclipse Adoptium's GitHub release |
| Python | Ubuntu's 3.12, now with pip, venv and headers | apt |

Also from apt: `build-essential`, `pkg-config`, `libssl-dev` (Rust links with a C compiler; cgo and many crates need one).
Each download is checked against its publisher's sha256 for amd64 and arm64, goes into its own folder in `/opt`, and is
linked into `/usr/local/bin`; on a plain machine a program already there stays. In the image `JAVA_HOME` is set and
`~/go/bin` and `~/.cargo/bin` are last on PATH. This replaces PC15's check that `java` is not on PATH; LibreOffice still
comes without Base and no Java comes from apt.

Not included: rustup (it fetches toolchains that are not pinned), Maven, Gradle.

## Acceptance criteria
1. Go, Rust and Java are pinned with a sha256 per architecture, and the packages above are listed (`languages_listed`,
   `static_pins`, `pins_current`).
2. As the user `ade`, with no extra setup, a small program in each language compiles and runs, at the pinned versions
   (`image_tools`; with no network and without Docker's image, `install_script_alone`).
3. `JAVA_HOME` has a working Java and `~/go/bin` is on PATH (`image_tools`).
4. A second `install.sh --tools` run downloads nothing (`install_script_alone`).
5. The README lists the languages (`languages_listed`).

## Verification record
CI run 49207644062 (amd64, image tests on) is green on 21b1161: test_image 13, test_launcher 22, test_schedules 9 and
test_static 12 ran, 0 skipped.
