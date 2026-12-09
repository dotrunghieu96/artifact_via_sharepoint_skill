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

- Claude Code on Windows, on macOS, or in WSL on Windows (plain Linux is not supported)
- The OneDrive app signed in to a work account and syncing
- Optional: the claude-artifacts connector in Claude, so the skill can load the latest artifact design rules

## Install

It installs as a Claude Code plugin: Claude Code fetches it from this repo, and no script runs during install.
In Claude Code, type:

```
/plugin install sharepoint-artifact --marketplace dotrunghieu96/artifact_via_sharepoint_skill
```

On Claude Code older than 2.1.275, use two commands:

```
/plugin marketplace add dotrunghieu96/artifact_via_sharepoint_skill
/plugin install sharepoint-artifact@artifact-via-sharepoint
```

Restart Claude Code, then type `/sharepoint-artifact:sharepoint-artifact` or ask for a page "on SharePoint". Claude creates the
`Artifacts` folder in your work OneDrive the first time it saves a page.

Uninstall: `/plugin uninstall sharepoint-artifact@artifact-via-sharepoint`.

Without plugins, copy `skills/sharepoint-artifact` to `~/.claude/skills/` by hand. On Windows, if you downloaded
the zip, run `Get-ChildItem -Recurse <folder> | Unblock-File` once so PowerShell will run `resolve-url.ps1`.

## What the scripts do

Read them before installing: they are short, and the [explainer page](docs/index.html) shows them in full.

- They only read OneDrive's own settings (the Windows registry, or OneDrive for Mac's settings files) to map a
  local folder to its SharePoint address, then wait for OneDrive to finish uploading.
- No network calls, no sign-in, no tokens. They never create share links or change permissions.
- They write nothing except, when an accented folder name was typed in a different Unicode form, moving the page
  into the real synced folder and removing the empty lookalike folder.
- On Windows, Claude runs `resolve-url.ps1` with `-ExecutionPolicy RemoteSigned` for that one process. In WSL it
  uses `Bypass`, because Windows treats files under `\\wsl.localhost` as remote and RemoteSigned refuses them.

For IT admins: the marketplace can be allow-listed in Claude Code's managed settings. Each release carries
`SHA256SUMS` and a signed build-provenance attestation; see [SECURITY.md](SECURITY.md) to check them.

## What's here

| Path | What it is |
| --- | --- |
| `.claude-plugin/` | Plugin and marketplace manifests |
| `skills/sharepoint-artifact/SKILL.md` | The instructions Claude follows |
| `skills/sharepoint-artifact/resolve-url.ps1` | Turns a local path into its SharePoint URL using OneDrive's registry of synced libraries, and waits until OneDrive has uploaded the file (`-NoWait` skips that); `-List` shows every synced library |
| `skills/sharepoint-artifact/resolve-url.sh` | macOS and WSL front end, same options as the PowerShell script. In WSL it converts paths and calls `resolve-url.ps1` through `powershell.exe`; on macOS it runs `resolve-url-mac.js` |
| `skills/sharepoint-artifact/resolve-url-mac.js` | macOS resolver (JavaScript for Automation, run by the built-in `osascript`): reads OneDrive for Mac's settings to map `~/Library/CloudStorage` folders to their web addresses, and waits for the upload using OneDrive's sync database |
| `docs/template.html` | Source of the explainer page |
| `docs/index.html` | The explainer page (generated) |
| `build.ps1` | Regenerates `docs/index.html` from the files above |

## Notes

- Team-site libraries work if synced with the library's **Sync** button. "Add shortcut to My files" shortcuts
  don't resolve reliably. On macOS they appear under `~/Library/CloudStorage/OneDrive-SharedLibraries-<Org>/`.
- macOS needs the current OneDrive app (the one that keeps its folders in `~/Library/CloudStorage`) with setup
  finished: signing in alone doesn't create the folders.
- Some tenants or sites download `.html` files instead of rendering them. Check the first page you put in a new
  library.
- Every create or edit ends with the page's SharePoint link.
- `docs/index.html` embeds copies of the files in `skills/sharepoint-artifact/`. After changing them, run
  `powershell -ExecutionPolicy RemoteSigned -File build.ps1`, and bump `version` in `.claude-plugin/plugin.json`
  so installed copies update. Tag `v<version>` to publish a release.

## License

MIT, see [LICENSE](LICENSE).
