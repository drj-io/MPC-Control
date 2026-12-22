# Contributing

Fixes, new controllers and test reports are all welcome. This page says how a change
gets in and what it needs.

## How changes get in

- **Contributions come in through a pull request** against `main`: fork the project,
  make the change on a branch of your fork, and open the pull request from there. Only
  the maintainer pushes to `main` directly.
- **One topic per pull request.** A fix and an unrelated feature are two pull requests.
- **For anything large**, such as a new controller or a change to how a controller
  behaves, open an issue first, so the idea can be agreed before the work is done.
- The maintainer reviews and merges (see [How a pull request is reviewed](#how-a-pull-request-is-reviewed)).
  Expect questions about what was tried on a real MPC.
- **Every pull request runs the tests on GitHub** (`.github/workflows/tests.yml`). A first
  pull request's run waits until the maintainer has read it and approves it. GitHub has no
  firmware, so it can't check signatures: the maintainer does that.

A pull request isn't the only way to help. **A report of what happened on your MPC**
(model, MPC OS version, controller, what worked and what didn't) is worth an issue of
its own: most of the compatibility table is still "untested".

## What a pull request needs

1. **The tests pass:** `tests/run.sh` (see [`tests/README.md`](tests/README.md)). They
   run on a computer, with no MPC. They need Lua 5.4, the version the MPC runs: another
   Lua can accept a script that the MPC refuses.
2. **An edited `.lua` is re-signed,** and its `.ini` is in the same pull request. The
   MPC ignores a script whose checksum doesn't match, without saying so. Sign with
   [`tools/sign_scripts.py`](tools/README.md) and your own firmware image, then run
   `MPC_IMG=<your image> tests/run.sh` (or `MPC_BIN=<the MPC program copied off your MPC>`),
   which checks the signature too.
3. **It says what was tried on hardware.** Name the MPC model and OS version, what you
   pressed and what happened, and what you could not try. "Untested on an MPC" is an
   acceptable answer for some changes, as long as it is said.
4. **The docs agree with the change:** the controller's guide
   (`controllers/<id>/README.md`), and its checklist and results (`docs/testing-<id>.md`;
   the APC mini mk2's is [`docs/testing.md`](docs/testing.md)).
   Something learned about the MPC's script interface goes in
   [`docs/mpc-controller-scripts.md`](docs/mpc-controller-scripts.md), with the model,
   OS version and date it was seen on.
5. **New behaviour has a test** in `tests/<id>/`, where the stand-in for the MPC can
   show it.
6. **A breaking change is said so.** Anything that changes how an existing controller
   behaves, its `settings.txt`, the installers' options or paths, the signing tool's
   command line, or the test stand-in that other controllers use (the full list is in
   [`docs/reviewing.md`](docs/reviewing.md#5-nothing-existing-breaks)). Say why, and what
   people updating need to do.
7. **Changes to the installers, tools, tests or CI are explained** in the pull request,
   one line per change. They run on other people's computers, so they get the closest
   read.

## How a pull request is reviewed

The maintainer follows [`docs/reviewing.md`](docs/reviewing.md), and the review on your
pull request has the same four parts:

1. **Malicious code.** Everything that runs (the scripts on the MPC, and the installers,
   tools and tests on a computer) is read line by line before any of it is run. A script
   runs as root inside the MPC software, and can load native code, read files, delete
   clips and tracks, and save projects. Each such use needs a reason.
2. **The tests pass**, on GitHub and on the maintainer's computer, for every controller,
   with the signatures checked against MPC firmware.
3. **A new device meets the release bar** (see [Adding a controller](#adding-a-controller)).
   The maintainer can waive a requirement, and says which and why in the review.
4. **Nothing existing breaks**, or the break is wanted, said, and documented.

When a pull request conflicts with `main`, the maintainer usually resolves it on your
branch ("Allow edits by maintainers") and says what was kept.

## Rules for particular files

- **`controllers/apc-mini-mk2/apcMiniMk2.lua` is pinned.** `tests/apc-mini-mk2/pin.sha256`
  holds the hash of the script that was checked on hardware, and the tests fail if the
  script changes. To change it: re-sign, go through the checklist in `docs/testing.md`
  on an MPC, record the results, then update the pin in the same pull request.
- **The Push 2's helper** (`controllers/push-2/helper/`): after changing anything
  there, run `helper/build.sh` (needs Go, and Zig for the library) and include the built
  files and their `.from` files in the pull request. The tests fail if the built program
  doesn't match its sources. A new Go dependency or font needs its licence notice in
  [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md).
- **Files under `controllers/` are kept byte for byte** (`.gitattributes`), because the
  checksum covers the script's exact bytes. Use LF line endings and don't let an editor
  or git convert them.
- **The installers come as a pair.** A change to `install.sh` needs the same change in
  `install.ps1`, or a note in the pull request that it is missing. Say which you ran.

## Adding a controller

Each controller is one self-contained script in its own folder. It shares no code with
the others, so a change to one can't break another.

1. `controllers/<id>/` with the script, a `device.ini` and a `device.conf`
   (`controllers/apc-mini-mk2/device.conf` explains the keys).
2. Tests in `tests/<id>/`. Start from `tests/push-2/push2_test.lua`.
3. Sign it, then `tests/run.sh <id>`.
4. A guide (`controllers/<id>/README.md`) with a **Caveats** section: where you tried it,
   what you didn't try, and what it can't do. The Push 2's
   [Known gaps](controllers/push-2/README.md#known-gaps) is an example.
5. A hands-on checklist, `docs/testing-<id>.md`, with **at least one results row from your
   own hardware**: the MPC model, MPC OS version and controller firmware version, what you
   pressed and what happened, and what you couldn't try. A MIDI reference in `docs/` helps
   whoever works on it next.
6. Rows in the main [`README.md`](README.md): the controller table, the compatibility
   table, and "Installing by hand".

**The release bar.** Your own hardware results are enough to release a controller: the
maintainer doesn't need to own it. It goes in marked 🟡 "tested by its author on
<MPC model>", and becomes ✅ when a second person reports it working. The maintainer can
waive a requirement above, and says which and why in the review.

[`tests/README.md`](tests/README.md#adding-a-device) has the details.

## What must not be in a pull request

- **Firmware images, or anything taken out of one**, the checksum seed included. They
  are Akai's copyrighted software. `.gitignore` already leaves out `*.img`.
- **Akai's, Ableton's or anyone else's code** without a licence that allows it. Code
  under a licence that fits MIT is fine, with its notice added to
  `THIRD_PARTY_LICENSES.md`.
- **Your own MPC's content:** projects, samples, settings files, or screenshots that
  show them.
- **A control that can destroy work in one press.** The controllers are played live, so
  nothing deletes more than one clip, and that takes a deliberate two-finger press.
- **Binaries without their sources**, such as a native library or a program for the MPC.
  Built files need their sources in the same pull request and a `.from` hash that the
  tests check, as the Push 2's helper has.
- **Obfuscated code**, or code assembled from strings.
- **Network access** from a script, installer, tool or test.
- **Writes on the MPC outside the device's own folder** under `Devices/`, apart from
  restarting the MPC software when the user agrees.
- **`package.loadlib`** (native code inside the MPC software) without an issue agreeing
  it first.

## Licence

The project is under the MIT licence ([`LICENSE`](LICENSE)). By opening a pull request
you agree that your contribution is under the same licence.
