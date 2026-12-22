# EdgePilot agent notes

Read `/Users/Priyansh/Downloads/agent_skills/karpathy-guidelines/SKILL.md` and follow it for all work in
this repository: think before coding, state assumptions, prefer the smallest
change that solves the problem, and touch only what the request requires.

Project-specific conventions:

- Build and install with `bash Scripts/build-app.sh`. It assembles a temporary
  `build/EdgePilot.app`, installs to `/Applications/EdgePilot.app`, then removes
  the temporary bundle, quitting any running copy first.
  There is no Xcode dependency; the Swift command-line toolchain is the build path.
- Run the unit tests with `swift test`.
- Read runtime diagnostics with
  `/usr/bin/log show --last 5m --info --predicate 'subsystem == "com.priyansh.edgepilot"' --style compact`
  (`log` is a zsh builtin, so the absolute path matters).
- Do not reintroduce the `DisplayServicesGetBrightness` startup getter; it caused a
  SIGSEGV and a cascading corrupt-preferences crash loop.
- Keep `handoff.md` current when behaviour or state changes.
