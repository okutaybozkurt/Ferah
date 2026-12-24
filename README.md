<img src="docs/icon.png" width="96" alt="Ferah app icon">

# Ferah

**English** · [Türkçe](README.tr.md)

Clears seven developer caches on your Mac. Touches nothing else.

![Ferah's dashboard: the disk as a ring on the left, the list of caches on the right](docs/list.png)

**[▶ Watch the intro](https://okutaybozkurt.github.io/Ferah/)** (23 seconds, with sound)

## Install

**Download:** open [Ferah.dmg](https://github.com/okutaybozkurt/Ferah/releases/latest/download/Ferah.dmg) and drag Ferah to Applications.

**Terminal:** installs Ferah, or updates it.

```bash
curl -fsSL https://raw.githubusercontent.com/okutaybozkurt/Ferah/main/scripts/install.sh | zsh
```

Needs macOS 26. The app is signed and notarized: Apple scanned it for malware.

You can also [build it yourself or try it with fake files](CONTRIBUTING.md).

## What it clears

| Cache | Location |
|---|---|
| Xcode builds | `~/Library/Developer/Xcode/DerivedData` |
| iPhone support files | `~/Library/Developer/Xcode/iOS DeviceSupport` |
| Spotify | `~/Library/Caches/com.spotify.client` |
| npm | `~/.npm/_cacache` |
| Gradle | `~/.gradle/caches` |
| pip | `~/Library/Caches/pip` |
| uv | `~/.cache/uv` |

## Why Ferah

- **The list is closed.** No setting or download can add another location.
- **It waits for your tools.** While npm, Gradle or Xcode is using its cache, that cache can't be deleted.
- **It is honest about the number.** It points out what you probably don't need any more, and says which space will just fill up again.
- **It tells you first.** For every project you see what goes, what stays and what won't come back.
- **You decide.** Nothing is preselected, and nothing is deleted automatically.
- **The result is measured.** You see free space before and after, not an estimate.
- **It is private.** No network access, no password.

| Confirm | Result | Menu bar |
| :---: | :---: | :---: |
| ![Confirmation screen](docs/confirm.png) | ![Result screen](docs/result.png) | ![Menu bar panel](docs/menu-bar.png) |

## Good to know

- Deletion is permanent. Files skip the Trash.
- Your own files or edits inside a tool's cache folders are deleted with them.
- Ferah is new. An AI model from another vendor reviewed the deletion code nine times and never approved it. The last review reported no loss of unapproved data, only wrong information on screen. Its valid findings were fixed or listed, and the latest fixes have not been reviewed. Read [how deletion works and its limits](docs/safety.md).

[Contributing](CONTRIBUTING.md) · [Report a problem](https://github.com/okutaybozkurt/Ferah/issues) · [MIT license](LICENSE)
