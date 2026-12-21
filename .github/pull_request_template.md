<!-- See CONTRIBUTING.md. One topic per pull request. -->

## What this changes

## Tried on hardware

<!-- MPC model and MPC OS version, the controller, what you pressed and what happened,
     and what you could not try. "Untested on an MPC" is fine if that is the case. -->

## Checklist

- [ ] `tests/run.sh` passes (with Lua 5.4)
- [ ] An edited `.lua` is re-signed, and its `.ini` is included
- [ ] A change to the Push 2's helper includes the rebuilt files (`helper/build.sh`)
- [ ] The guide and the test checklist agree with the change
- [ ] New device: `docs/testing-<id>.md` has my hardware results (MPC model, MPC OS version, controller firmware) and the guide has a Caveats section
- [ ] No breaking change, or it is described above (what breaks, and what people updating need to do)
- [ ] Changes to the installers, tools, tests or CI are explained above, one line each
- [ ] No firmware image, nothing taken from one, and none of my own MPC's content
