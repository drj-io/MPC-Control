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
- The maintainer reviews and merges. Expect questions about what was tried on a real
  MPC.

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
   (`controllers/<id>/README.md`), and its checklist and results
   ([`docs/testing.md`](docs/testing.md), [`docs/testing-push-2.md`](docs/testing-push-2.md)).
   Something learned about the MPC's script interface goes in
   [`docs/mpc-controller-scripts.md`](docs/mpc-controller-scripts.md), with the model,
   OS version and date it was seen on.
5. **New behaviour has a test** in `tests/<id>/`, where the stand-in for the MPC can
   show it.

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
4. A guide (`controllers/<id>/README.md`), a MIDI reference and a hands-on checklist in
   `docs/`, and a row in the tables of the main [`README.md`](README.md).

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

## Licence

The project is under the MIT licence ([`LICENSE`](LICENSE)). By opening a pull request
you agree that your contribution is under the same licence.
