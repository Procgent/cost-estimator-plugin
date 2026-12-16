# Cost Estimator plugin for Claude Code

This plugin links each Claude Code turn to the ticket it worked on, for your company's AI Cost Estimator dashboard. It
holds no program of its own: on first use it downloads the Cost Estimator scanner from your company's dashboard, checks
it against the SHA-256 pinned in `plugin/scanner.lock`, and runs it after every answer.

## What leaves a laptop

Ticket keys, how each turn was linked to its ticket, model names and token counts, under a keyed hash of the developer
that only your company can reverse. Prompts, code, file paths and branch names stay on the laptop. The upload token in
the setup value can upload turns and download the scanner, and nothing else.

## Set up every laptop at once (admins)

Copy the settings block from your dashboard (Data, Coding-agent collector). It has your setup value filled in and looks
like this:

```json
{
  "extraKnownMarketplaces": {
    "cost-estimator": { "source": { "source": "github", "repo": "Procgent/cost-estimator-plugin" }, "autoUpdate": true }
  },
  "enabledPlugins": { "cost-estimator@cost-estimator": true },
  "pluginConfigs": { "cost-estimator@cost-estimator": { "options": { "collector_code": "<setup value>" } } },
  "cleanupPeriodDays": 30
}
```

Put it in Claude Code's managed settings, in one of these places:

| Where | How |
|---|---|
| Claude for Teams or Enterprise | claude.ai, Organization settings, Claude Code, Managed settings (Owner role) |
| Device management (MDM) | macOS: a configuration profile for the `com.anthropic.claudecode` domain, with the same keys. Windows: the whole JSON as a string value named `Settings` under `HKLM\SOFTWARE\Policies\ClaudeCode` |
| A file on each laptop | macOS: `/Library/Application Support/ClaudeCode/managed-settings.json`. Linux and WSL: `/etc/claude-code/managed-settings.json`. Windows: `C:\Program Files\ClaudeCode\managed-settings.json` |

Claude Code applies only one managed source per laptop: the admin console first, then device management, then the
file. If your company already uses one of them, add these keys there.

Each developer's next Claude Code session installs the plugin without asking anything. The first session downloads the
scanner in the background; from then on every answer is collected. Developers cannot turn off a plugin enabled in
managed settings.

Handle the setup value like a password: it holds an upload token and your company key. In `pluginConfigs`, only the
plugin's own hooks receive it, not the commands Claude runs.

## Set it up on one laptop (developers)

In Claude Code:

```
/plugin marketplace add Procgent/cost-estimator-plugin
/plugin install cost-estimator@cost-estimator
```

Then paste the setup value your admin gave you when asked (it is masked and kept in the system keychain). If you are
not asked, run `/plugin configure cost-estimator@cost-estimator`.

## Check that it works

- In Claude Code, run `/cost-estimator:status` after the first answer. It shows whether the plugin's hooks have the
  setup value and where it came from (for example `yes (plugin option, as the last hook saw it)`), the pinned scanner
  version, whether the scanner is downloaded, and when the last hook ran. Claude Code gives the setup value to the
  plugin's hooks only, so the command reports what the last hook saw.
- `/status` lists `Enterprise managed settings` when your company's settings reached the laptop. `/plugin` lists
  `cost-estimator`.
- In the dashboard, Data, Coding-agent collector shows turns a few minutes after the first answer.
- On the laptop, the plugin keeps its log at `~/.claude/plugins/data/cost-estimator-cost-estimator/launcher.log`
  (`%USERPROFILE%\.claude\plugins\data\cost-estimator-cost-estimator\launcher.log` on Windows).

## Updates

A new scanner version is released by changing `plugin/scanner.lock` here. With `autoUpdate` on, Claude Code picks up
the new plugin version in the background during a session and loads it at the next start (or after `/reload-plugins`); the plugin then downloads
the new scanner. To update on your own schedule instead, pin the marketplace to a commit with
`"source": { "source": "github", "repo": "Procgent/cost-estimator-plugin", "sha": "<commit>" }` and set `autoUpdate`
to `false`.

## Remove it

- **Company-wide:** set `"cost-estimator@cost-estimator": false` in `enabledPlugins`, or remove the block from managed
  settings. Laptops stop collecting at their next session.
- **One laptop, installed by the developer:** `/plugin uninstall cost-estimator@cost-estimator`, then
  `/plugin marketplace remove cost-estimator`. Claude Code deletes the plugin's data folder, which holds the
  downloaded scanner and the log.
- Turns that were waiting to be sent are in `~/.cost-estimator` on the laptop; delete that folder to remove them too.

## Requirements

| System | Needs |
|---|---|
| Windows (x64) | Git for Windows, so that Claude Code runs hooks in Git Bash, and `curl` (included) |
| macOS (Apple silicon or Intel) | `curl` and `shasum` (included) |
| Linux (x64 or Arm 64) | `curl` and `sha256sum` |

All systems need git with `user.email` set, because the collector reads git to link turns to tickets, and about 250 MB
free for two scanner versions. No administrator rights are needed on the laptop.

## Security

- The scanner runs only when its SHA-256 matches `plugin/scanner.lock`. A download that does not match is deleted and
  nothing runs; the plugin tries again at most once an hour.
- The pinned hashes live in this repository, separate from the server the scanner is downloaded from.
- The plugin is plain text: `hooks/hooks.json`, `scripts/ce-launch.sh`, `commands/status.md` and `scanner.lock`.

## Licence

See [LICENSE](LICENSE).
