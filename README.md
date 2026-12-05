# sharepoint-artifact

A Claude Code skill that makes HTML pages to the same design standard as claude.ai artifacts, but hosts them on
your own SharePoint / OneDrive for Business instead of claude.ai.

Claude writes the page into a folder the OneDrive app syncs, OneDrive uploads it, and the skill works out the
file's SharePoint URL from the local path. You open the link and share it inside your organisation as usual.
Nothing signs in to Microsoft 365, and Claude never creates share links or changes permissions.

```
Claude Code --saves file--> OneDrive - Org\Artifacts --OneDrive syncs--> SharePoint --you share--> colleagues
```

Full explainer page: [`docs/index.html`](docs/index.html).

## Requirements

- Claude Code on Windows (macOS support is planned)
- The OneDrive app signed in to a work account and syncing
- Optional: the claude-artifacts connector in Claude, so the skill can load the latest artifact design rules

## Install

In a normal (non-admin) PowerShell window:

```powershell
irm https://raw.githubusercontent.com/dotrunghieu96/artifact_via_sharepoint_skill/master/install.ps1 | iex
```

Or copy the `sharepoint-artifact` folder to `%USERPROFILE%\.claude\skills\` by hand. Restart Claude Code, then
type `/sharepoint-artifact` or ask for a page "on SharePoint".

Uninstall: delete `%USERPROFILE%\.claude\skills\sharepoint-artifact`.

## What's here

| Path | What it is |
| --- | --- |
| `sharepoint-artifact/SKILL.md` | The instructions Claude follows |
| `sharepoint-artifact/resolve-url.ps1` | Turns a local path into its SharePoint URL using OneDrive's registry of synced libraries, and waits until OneDrive has uploaded the file (`-NoWait` skips that); `-List` shows every synced library |
| `install.ps1` | Writes the two files above into your skills folder and creates `Artifacts` in your work OneDrive |
| `docs/template.html` | Source of the explainer page |
| `docs/index.html` | The explainer page (generated) |
| `build.ps1` | Regenerates `install.ps1` and `docs/index.html` from the files above |

## Notes

- Team-site libraries work if synced with the library's **Sync** button. "Add shortcut to My files" shortcuts
  don't resolve reliably.
- Some tenants or sites download `.html` files instead of rendering them. Check the first page you put in a new
  library.
- Every create or edit ends with the page's SharePoint link.
- `install.ps1` and `docs/index.html` embed copies of the files in `sharepoint-artifact/`. After changing them,
  run `powershell -ExecutionPolicy Bypass -File build.ps1`. Skill files must stay ASCII.

## License

Apache 2.0, see [LICENSE](LICENSE).
