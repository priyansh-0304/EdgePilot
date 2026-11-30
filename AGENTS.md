# EdgePilot agent notes

Read `/Users/Priyansh/Downloads/agent_skills/karpathy-guidelines/SKILL.md` and follow it for all work in
this repository: think before coding, state assumptions, prefer the smallest
change that solves the problem, and touch only what the request requires.

Read `/Users/Priyansh/Downloads/agent_skills/caveman/SKILL.md` and follow its voice rules in chat from
now on, alongside the karpathy guidelines. It stays on until the user says
"stop caveman" or "normal mode". Files, comments, commits and documentation stay
in plain prose.

Project-specific conventions:

- Build and install with `bash Scripts/build-app.sh`. It emits `build/EdgePilot.app`
  and installs to `~/Applications/EdgePilot.app`, quitting any running copy first.
  There is no Xcode dependency; the Swift command-line toolchain is the build path.
- Read runtime diagnostics with
  `/usr/bin/log show --last 5m --info --predicate 'subsystem == "com.edgepilot.local"' --style compact`
  (`log` is a zsh builtin, so the absolute path matters).
- Do not reintroduce the `DisplayServicesGetBrightness` startup getter; it caused a
  SIGSEGV and a cascading corrupt-preferences crash loop.
- Keep `handoff.md` current when behaviour or state changes.
