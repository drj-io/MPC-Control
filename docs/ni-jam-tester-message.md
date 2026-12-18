Hey, thanks for offering to test! The Maschine JAM support is ready. Nobody has tried it on a real JAM yet, so a few things will probably be off, and the first step is a check that tells me what's wrong.

**What it does:** the JAM's 8×8 pads launch your clips in their own colours. The touch strips set volume, pan, sends and Q-Links, or work as the MPC's touch FX, or strum chords. LOCK stores 64 mix snapshots and morphs between them. Everything runs on the MPC, with no computer needed once it's installed. The [JAM guide](https://github.com/drj-io/APC-Control/blob/ni-jam/controllers/ni-jam/README.md) covers it all.

**1. Turn on SSH on the MPC.** Menu → Preferences → Enhancements: enable Enhancements and Developer. Then hold SHIFT + MENU and turn on Developer. This gives anyone on your network full access to the MPC, so turn it off again when you're done.

**2. Download the project.** Go to https://github.com/drj-io/APC-Control/tree/ni-jam, click Code → Download ZIP, and unzip it. Make sure you're on the `ni-jam` branch.

**3. Install.** Save your project first. Then, in a terminal in the unzipped folder:

- Mac: `./install.sh --device ni-jam mpc-xl.local`
- Windows: `install.bat -Device ni-jam`, then type the address when asked. (The Windows installer hasn't been tested yet, so tell me if it trips up.)

If `mpc-xl.local` isn't found, use the MPC's IP address. Let the installer restart the MPC software when it asks.

**4. Plug the JAM straight into the MPC**, not through a hub, because it needs a fair bit of USB power.

**5. Run the probe:**

- Mac: `./install.sh --probe mpc-xl.local`
- Windows: `install.bat -Probe`

It asks you to press a few buttons, slide a strip and say which colours you see. That takes a few minutes. It writes a file called `ni-jam-report-<date>.txt` in that folder. **Please send me that file.** If it finds a button in a different place than I expected, it fixes that on your MPC straight away.

**6. Then play with it.** [This checklist](https://github.com/drj-io/APC-Control/blob/ni-jam/docs/testing-ni-jam.md#with-a-real-jam-the-tester) lists what to try. Tell me what works and what doesn't. Short notes like "pads OK, strip 3 lights wrong" are perfect, and photos of the JAM next to the MPC's screen help a lot with colours.

To remove it: `./install.sh --uninstall --device ni-jam mpc-xl.local` (Windows: `install.bat -Uninstall`), then restart the MPC.

Thanks again, this is a big help!
