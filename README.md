<img src="docs/icon.png" width="112" alt="Ferah app icon">

# Ferah

**English** · [Türkçe](README.tr.md)

A small macOS app that frees disk space by clearing seven developer caches, and nothing else. It explains each one before you delete it, and it refuses to delete while the tool that owns the cache is running.

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-blue?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-orange?logo=swift)
![No dependencies](https://img.shields.io/badge/dependencies-none-brightgreen)
![License MIT](https://img.shields.io/badge/license-MIT-green)

<p align="center">
  <a href="docs/launch.mp4?raw=true">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/launch-poster.png">
      <img src="docs/launch.webp" width="100%" alt="Launch video: caches pile up on a ring, the ring becomes the Ferah icon, then the app shows what fills the disk, lets you pick caches, explains what goes and what stays, and shows the space gained">
    </picture>
  </a>
  <br><sub>The real app with made-up data. Click to download it in 1080p (23 seconds, no sound).</sub>
</p>

![Ferah's dashboard: the ring on the left is zoomed in on the cleanable space, the list of caches is on the right](docs/list.png)

The ring shows your whole disk. Click a part of it, or a row below it, and it zooms in to show what is inside. Click a cache there and the list jumps to it.

The interface is in English and Turkish and follows your Mac's language. *Ferah* is Turkish for "spacious".

## Why another cleaner?

There are good cleaners that cover far more ground than this one. If you want an uninstaller, a duplicate finder or dozens of cache types, look at [Mole](https://github.com/tw93/Mole), [ClearDisk](https://github.com/bysiber/cleardisk), [PureMac](https://github.com/momenbasel/PureMac) or [Fresher](https://github.com/AlexSergey/fresher).

Ferah goes the other way. It does one narrow job and puts the effort into not deleting the wrong thing. Its rules answer problems people keep reporting with cleaners: a cache removed while its tool was running, a preview that did not match what was deleted, app data mistaken for a cache, and "freed" space that never showed up.

- **A closed list.** The seven locations are written in one source file. No setting, config file or download can add another. Simulators, Docker and Android emulators can hold real data, so Ferah shows their size and offers no delete button.
- **It refuses instead of warning.** If Xcode, npm, Gradle or any other process is using a cache, that cache cannot be deleted. Ferah looks at running tools and at open files, checks again right before deleting, and keeps checking four times a second while it works. If it cannot find out, it does not delete.
- **Only what you approved.** The confirmation screen measures everything again. Anything added, changed or moved in after that measurement stays, even if it is inside the cache.
- **Three answers before you confirm.** What goes, what stays, and what happens next, including the parts that will not come back.
- **The real result.** After cleaning you see free space measured before and after, the same number `df` reports. If it did not grow, Ferah says so.
- **Unreadable is not zero.** A folder Ferah cannot read says "no access", never "0 GB".
- **Quiet.** No network code, no telemetry, no administrator password, no third-party packages. Nothing is preselected and nothing is ever deleted automatically.

| Before you confirm | After | Menu bar |
| :---: | :---: | :---: |
| ![Confirmation screen listing what goes, what stays and what happens next](docs/confirm.png) | ![Result screen showing measured free space before and after](docs/result.png) | ![The same list in the menu bar panel, in dark mode](docs/menu-bar.png) |

## What it cleans

| Cache | Location |
|---|---|
| Xcode builds, project by project | `~/Library/Developer/Xcode/DerivedData` |
| iPhone support files, version by version | `~/Library/Developer/Xcode/iOS DeviceSupport` |
| Spotify | `~/Library/Caches/com.spotify.client` |
| npm | `~/.npm/_cacache` |
| Gradle | `~/.gradle/caches` |
| pip | `~/Library/Caches/pip` |
| uv | `~/.cache/uv` |

For Xcode, Ferah also shows when you last used each project and marks builds whose project no longer exists.

Ferah can notify you when free space is low and there is enough to clean: by default under 50 GB free with at least 5 GB cleanable, at most once a week.

## How deletion is protected

**Deletion is permanent.** Files do not go to the Trash, because the Trash does not free space. That is why the rest of this list exists.

1. The deletion code does not accept a path. It accepts a target that can only be built from the fixed list in [`Catalog.swift`](FerahCore/Sources/FerahCore/Catalog.swift).
2. Right before deleting, the folder is opened without following a symbolic link at any step, and its real location is compared with the list again. If it moves during deletion, Ferah stops.
3. Links inside a cache are removed as links. What they point to is not touched, and other disks are not entered.
4. Only what the tool itself creates can be deleted, recognized by its name. A folder you put there is listed by name and left alone. Spotify is the exception, see the limits below.
5. You press and hold to confirm. A click is not enough.
6. A development build refuses to delete outside the system's temporary folder.

### Known limits

- A tool you open after deletion has started is noticed within about a quarter of a second. Until then, only cache files you approved are being removed.
- In the pip, uv, npm and Gradle caches, only the entries those tools create are deleted; anything else you put there is listed by name and stays. Inside those entries everything goes, including your own files or local edits. The same is true inside an Xcode build folder and for the whole Spotify cache.
- Finder's `.DS_Store` view files inside a cache are deleted even if Finder wrote them after you approved.
- macOS does not say which files another user's process (such as a system service or something started with `sudo`) has open. Ferah recognizes the tools it knows by their program, but cannot see whether an unknown one is using a cache.
- If you set uv to `UV_LINK_MODE=symlink`, your virtual environments point into the cache and will need reinstalling. uv does not do this by default.
- macOS cannot check a folder's location and delete from it in one step, so a gap of microseconds remains. A malicious program running as you could aim for it, or for the temporary folder the tests use, but such a program could delete your files without Ferah. Ferah protects against accidents, not malware.
- Ferah is new. An AI model from a different vendor reviewed the deletion code five times during development and never approved it. Its valid findings were fixed or are listed above, and the latest fixes have not been reviewed again. The deletion code is short and in one file, [`SafeDeleter.swift`](FerahCore/Sources/FerahCore/SafeDeleter.swift). Please read it.

## Install

You need macOS 26 and Xcode 26.

```bash
git clone https://github.com/okutaybozkurt/Ferah.git
cd Ferah
./scripts/kur.sh
```

The script builds the app, signs it for your Mac and installs it as `/Applications/Ferah.app`. It does not ask for a password. To update, quit Ferah, run `git pull` and run the script again.

To uninstall, turn off "Open at login" in Settings, quit Ferah and move the app to the Trash.

### Try it without risk

```bash
./scripts/dene.sh
```

This opens Ferah on a temporary folder full of fake files. You can select, confirm and delete without touching your real caches.

## Development

```bash
swift test --package-path FerahCore
```

The tests run in a fake home folder inside the system's temporary folder.

```
FerahCore/   Everything except the interface, with its tests
App/         Dashboard, menu bar, screens, notifications
scripts/     kur.sh (install), dene.sh (try with fake files), metinler.sh (sync translations), ikon.swift (draws the icon)
```

### Adding a cache

1. Add a `case` to `CacheKind` in `Catalog.swift` and fill in the definition the compiler asks for: location, what goes, what stays, what happens next, and which tools must be closed.
2. If the tool is not known yet, add it to `ToolMatcher` in `ProcessInspector.swift`.
3. Add the location to the `catalogIsExactlyTheAgreedList` test. It exists so the list cannot grow by accident.

Only add folders whose contents can be downloaded or built again. Code comments are in Turkish; issues and pull requests are welcome in English or Turkish.

### Translations

Text in the code is English, and translations live in `App/Localizable.xcstrings`. To add a language, open that file in Xcode and press +. After changing any text, run `./scripts/metinler.sh` and fill in what is missing; the tests fail while a Turkish translation is missing.

If Ferah deletes or offers to delete something it should not, please [open an issue](https://github.com/okutaybozkurt/Ferah/issues). That is the most important kind of bug here.

## License

[MIT](LICENSE)
