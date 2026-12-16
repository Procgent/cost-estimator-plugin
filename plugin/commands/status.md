---
description: Whether the Cost Estimator collector works on this machine (configured, scanner, hooks, turns waiting, last send)
allowed-tools: Bash(sh:*)
---

!`sh "${CLAUDE_PLUGIN_ROOT}/scripts/ce-launch.sh" status "${CLAUDE_PLUGIN_DATA}"`

Show the status above to the user exactly as printed, in a code block. Do not add advice or suggestions; if a line says
something is not set up, repeat that line only.
