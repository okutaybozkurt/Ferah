# Contributing

Issues and pull requests are welcome in English or Turkish. Code comments are in Turkish.

```bash
swift test --package-path FerahCore
```

The tests run in a fake home folder inside the system's temporary folder.

```
FerahCore/   Everything except the interface, with its tests
App/         Dashboard, menu bar, screens, notifications
scripts/     kur.sh (install), dene.sh (try with fake files), metinler.sh (sync translations), ikon.swift (draws the icon)
```

## Adding a cache

1. Add a `case` to `CacheKind` in `Catalog.swift` and fill in the definition the compiler asks for: location, what goes, what stays, what happens next, and which tools must be closed.
2. If the tool is not known yet, add it to `ToolMatcher` in `ProcessInspector.swift`.
3. Add the location to the `catalogIsExactlyTheAgreedList` test. It exists so the list cannot grow by accident.

Only add folders whose contents can be downloaded or built again.

## Translations

Text in the code is English, and translations live in `App/Localizable.xcstrings`. To add a language, open that file in Xcode and press +. After changing any text, run `./scripts/metinler.sh` and fill in what is missing; the tests fail while a Turkish translation is missing.

If Ferah deletes or offers to delete something it should not, please [open an issue](https://github.com/okutaybozkurt/Ferah/issues). That is the most important kind of bug here.
