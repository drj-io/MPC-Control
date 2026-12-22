# Reviewing a pull request

How the maintainer reviews a pull request before it is merged. Contributors: what a
pull request needs is in [`CONTRIBUTING.md`](../CONTRIBUTING.md). This page is the other
side of it.

A review answers four questions:

1. **Is there malicious code?**
2. **Do all the tests pass?**
3. **Does a new device meet the bar for release?**
4. **Does anything existing break?**

The steps below go in that order. The review posted on the pull request uses the same four
headings ([template](#7-write-up)).

## 0. Triage

Note who opened it, from which fork and branch, and what it says it changes. Then list
the changed files (`gh pr view N --json files`) and sort them by **what runs them**:

| Tier | Files | Runs |
|---|---|---|
| **A** | `install.sh`, `install.ps1`, `install.bat`; `tests/**` (`run.sh`, `*_test.lua`, `*_test.sh`, `lib/`); `tools/**`; `controllers/*/helper/build.sh` and other build scripts; `.github/**`; `.gitattributes`, `.gitignore` | On **your computer** when you test, and in CI |
| **B** | `controllers/**`: scripts (`*.lua`), helper programs and libraries, `*.sh` | On **the MPC**, as root, inside the MPC software |
| **C** | Docs and pictures | Nothing |

Tiers A and B get a line-by-line read. Tier C is read for accuracy (step 4).

**One topic per pull request** is the contributor's rule, but a pull request that mixes
topics isn't refused for it: the maintainer reviews each part and resolves conflicts
(step 6). Say in the review which parts are which.

## 1. Read before running anything

Fetch the pull request without running any of it, into a worktree outside your own
checkout:

```sh
git fetch origin pull/N/head:pr-N
git worktree add ../review-pr-N pr-N     # or a scratch folder
git diff --stat main...pr-N
```

Read every changed line of tiers A and B **before** any test runs. A test file, the test
runner and the installers are programs like any other, and running them is running the
pull request. **Never run the pull request's own `tests/run.sh`, installer or signing tool
before it has been read.**

For a contributor's first pull request, GitHub holds the CI run until the maintainer
approves it ("Approve and run" on the pull request). Approve it only after this step.

## 2. Malicious code

A script can do more than it seems. What it has on the MPC is in
[`mpc-controller-scripts.md`](mpc-controller-scripts.md) (the list under "Lua 5.4"): no
`io` or `os`, but `package.loadlib`, `load`, `loadfile`, `dofile`, `require` and `debug`
are there, and it runs inside the MPC software as root.

### Scripts (tier B)

Look for, and ask about each one found:

- **`package.loadlib`**: loads native code into the MPC software, as root. Only the
  Push 2 has an agreed reason (starting its display helper). A new use needs an issue
  agreed first.
- **`require`, `load`, `loadstring`, `dofile`, `loadfile`**: fine for reading the
  script's own `settings.txt` or a file the device's helper writes, in text mode and an
  environment of its own that holds none of the real globals (`loadfile(path, "t", {})`,
  or a table whose `__index` hands back plain values). Not fine with a path outside the
  device's own folder or `/tmp/<its own name>`, with mode `"b"` (bytecode), or with `_G`
  or the script's own environment.
- **`debug.*`** beyond `debug.getinfo(1, "S")` (the script's own path), **`string.dump`**,
  `_ENV`, `setmetatable(_G, …)` or `rawset(_G, …)`.
- **Obfuscation**: long runs of `\ddd` escapes or `string.char(…)`, base64 or hex blobs,
  code put together from strings. A controller script has no reason for any of it.
- **Calls that destroy work.** The MPC lets a script delete, load and save. Any of these
  needs a reason the pull request states, and none may happen from a single press
  (CONTRIBUTING: one clip at most, and only with a deliberate two-finger press):
  - `mpc.project`: `Load`, `LoadTrack`, `LoadSequence`, `New`, `Save`, `SaveTrack`,
    `SaveTrackFXRack`;
  - `mpc.clipMatrix`: `DeleteClip`, `DeleteRow`, `ClearRow`, `DeleteTrack`;
    `mpc.tracks.Remove`; `mpc.samples.RemoveSample`;
  - `UndoToIndex`, `Reset`; `mpc.engine.Quit`;
  - `mpc.ui.popups.PushButton` (it can confirm a dialog, a delete included);
  - the MPC's own buttons pressed by the script: `mpc.controlSurface.<button>`
    (`Press`, `Hold`), and controls mapped by name (`AddCCToControl` /
    `AddNoteToControl`) to `Erase`, `Save`, `Undo`, `Copy`, `Enter`.
- **Settings**: anything that writes Preferences, MIDI routing or sync settings.

### Binaries

Any file that isn't text needs its sources in the same pull request and a `.from` hash
that `tests/run.sh` checks against them, as the Push 2's helper has. Build it yourself
from those sources and compare. **An unexplained binary is refused.**

### The tools (tier A)

- **Network**: `curl`, `wget`, `nc`, `ssh` to anywhere but the MPC; Python's `urllib`,
  `requests`, `http`, `socket`.
- **Running code from strings**: `eval`, `bash -c "$var"`, `base64 -d`, `exec`,
  `subprocess` with `shell=True`, `os.system`.
- **Destructive commands**: `rm -rf`, `sudo`, anything writing outside the repo and the
  scratch folders it says it uses.
- **What it reads**: `~/.ssh`, `~/.gitconfig`, `.git/hooks`, environment variables, the
  keychain.
- **On the MPC** (installers): every `ssh`/`scp` command. Allowed: create and copy into
  `<MPC Documents>/Devices/<device folder>/`, read the OS version, restart the MPC
  software (`systemctl restart acvs`, after asking), and start or stop a device's own
  helper service. Anything touching `/etc`, `/usr`, `/data`, `autorun.sh`, other devices'
  folders, or projects is refused unless agreed first.
- **Python** is run with `-I` (isolated: no local module shadowing).

### CI and git files

- `.github/workflows/*`: no `pull_request_target`, no `secrets.*`, `permissions` no wider
  than `contents: read`, every action pinned to a full commit SHA.
- `.gitignore` / `.gitattributes`: nothing that hides files from the diff, or changes line
  endings under `controllers/` (the checksum covers exact bytes).

### Finding the candidates

Grep only points; the finding is the read-through. Run it on what the pull request adds:

```sh
git diff main...pr-N -U0 | grep '^+' | grep -n -E \
  'loadlib|require|loadstring|\bload\(|dofile|loadfile|debug\.|string\.dump|_ENV|_G\b|setmetatable|rawset|string\.char|\\[0-9]{3}|base64' 
git diff main...pr-N -U0 | grep '^+' | grep -n -E \
  'Delete|Remove|ClearRow|Save|Load|\.New\b|UndoToIndex|Reset|Quit|PushButton|controlSurface\.[A-Za-z]+\.(Press|Hold)|ToControl'
git diff main...pr-N -U0 | grep '^+' | grep -n -E \
  'curl|wget|\bnc\b|urllib|requests|socket|eval|base64|shell=True|os\.system|rm -rf|sudo|\.ssh|gitconfig|hooks|autorun|/etc/|/usr/|/data/|pull_request_target|secrets\.'
git diff main...pr-N --numstat | awk '$1 == "-"'      # binary files
```

## 3. The tests pass

1. **CI is green** on the pull request (`.github/workflows/tests.yml`). It runs
   `tests/run.sh` for every controller with Lua 5.4, without firmware, so it can't check
   signatures.
2. In the worktree, after step 2, run `tests/run.sh`. If the pull request changed the
   runner, run main's too, so a weakened runner can't hide a failure:
   `git show main:tests/run.sh > tests/run-main.sh && bash tests/run-main.sh`.
3. **The signatures**: `MPC_IMG=<your firmware image> tests/run.sh`. Every `.ini` must
   match its `.lua`. Only the maintainer can run this, since firmware never goes in the
   repo or CI.
4. All controllers, not just the one the pull request is about. A test of an existing
   controller that was changed or deleted needs a reason in the pull request.

## 4. A new device meets the release bar

The contributor's own hardware results are enough to release a device: the maintainer
doesn't need to own it. Each item below is required unless **the maintainer waives it in
the review, with the reason**.

- **`controllers/<id>/`**
  - the script, and its signed `.ini` that matches it (step 3);
  - `device.ini` with the **full** port names (the MPC matches from the start of the name);
  - `device.conf` (`controllers/apc-mini-mk2/device.conf` explains the keys);
  - `README.md`: what it does, how to set it up, every control, troubleshooting, and a
    **Caveats** section: where it was tried, what wasn't tried, and what it can't do
    (the Push 2's [Known gaps](../controllers/push-2/README.md#known-gaps) is an example).
- **`tests/<id>/*_test.lua`**, preferably on `tests/lib/mpc_stub.lua`: the script loads
  without `io` or `os` and creates no globals; every control's mapping and the device's
  own logic are tested. Whether a script writes any global can also be read off the
  compiled code: `luac5.4 -l -l -p <script>.lua | grep SETTABUP` prints nothing for a
  script that doesn't.
- **`docs/testing-<id>.md`**: a hands-on checklist, and **at least one results row from
  the author's hardware**: MPC model, MPC OS version, the controller's firmware version,
  what was pressed and what happened, and what wasn't tried.
- **The main `README.md`**: a row in the controller table, a column in the compatibility
  table, a row in "Installing by hand", and the guide linked under "Using it".
- **Status**: 🟡 "tested by its author on <MPC model>, MPC OS <version>". It becomes ✅
  when a second person (the maintainer or a user) reports it working.
- **Nothing that destroys work in one press**, and nothing taken from firmware.

## 5. Nothing existing breaks

Users update by pulling and running the installer again; a change must not surprise
them. **Breaking** means any of these:

- an existing controller's buttons, lights or behaviour change;
- `settings.txt` keys or their defaults change;
- the installer's flags, defaults or paths on the MPC change; `device.conf` keys or
  device folder names change;
- `tools/sign_scripts.py`'s command line or output changes;
- `tests/lib/mpc_stub.lua` changes something another controller's tests use;
- another controller's `.ini` is re-signed, or a pinned script (`tests/<id>/pin.sha256`)
  changes;
- the MPC OS versions the installers accept change.

Checks:

- `git diff --stat main...pr-N -- . ':!controllers/<id>' ':!tests/<id>' ':!docs/testing-<id>.md'`:
  every file listed gets a line in the review, saying what changed and whether it breaks.
- Every existing controller's tests pass **unchanged**.
- An installer change is run once against a real MPC: `./install.sh --no-restart <mpc>`
  (and `install.ps1` on Windows if that changed, or the review says it wasn't).
- A breaking change that is wanted is said so in the pull request, and the README gets a
  note for people updating.

## 6. Conflicts

The maintainer resolves conflicts (GitHub lets a maintainer push to a contributor's branch
when "Allow edits by maintainers" is on):

```sh
cd ../review-pr-N
git merge --no-commit --no-ff main   # resolve, keeping main's behaviour where both changed it
```

Where both sides added the same feature (the same support for a new MPC OS, say), keep
main's and add what only the pull request has. The resolution is reviewed like the rest:
steps 2–5 again on the result, and the tests with signatures. The maintainer commits it,
then pushes it to the contributor's branch (`gh pr checkout N` sets up their remote) once
the review is agreed. The review says what was kept from each side.

## 7. Write-up

Post one review on the pull request, with `gh pr review N --comment`,
`--request-changes` or `--approve` and `--body-file`. The maintainer merges; reviews
written with Claude are posted only after the maintainer has read and approved the text,
and Claude never merges.

```markdown
Thanks for this! Here's the review, following docs/reviewing.md.

**1. Malicious code** ✅ / ❌
<tiers A and B read in full; what the searches found and why it is fine, or what has to go>

**2. Tests** ✅ / ❌
<CI; all controllers locally; signatures checked with MPC OS <version> firmware>

**3. Release bar** (new device) ✅ / ❌ / n/a
<each item; waived: <item>, because <reason>>

**4. Breaking changes** ✅ / ❌
<each file outside the device's folders: what changed, breaks or not>

**Conflicts**: <none / resolved by the maintainer: what was kept>

**Requested changes**
1. …
```
