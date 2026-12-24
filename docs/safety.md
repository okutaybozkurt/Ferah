[Türkçe](tr/safety.md)

# How Ferah protects your files

**Deletion is permanent.** Files do not go to the Trash, because the Trash does not free space. That is why the rest of this list exists.

1. The deletion code does not accept a path. It accepts a target that can only be built from the fixed list in [`Catalog.swift`](../FerahCore/Sources/FerahCore/Catalog.swift).
2. Right before deleting, the folder is opened without following a symbolic link at any step, and its real location is compared with the list again. If it moves during deletion, Ferah stops.
3. Links inside a cache are removed as links. What they point to is not touched, and other disks are not entered.
4. Only what the tool itself creates can be deleted, recognized by its name. A folder you put there is listed by name and left alone. Spotify is the exception, see the limits below.
5. You press and hold to confirm. A click is not enough.
6. A development build refuses to delete outside the system's temporary folder.

## Known limits

- A tool you open after deletion has started is noticed within about a quarter of a second. Until then, only cache files you approved are being removed.
- In the pip, uv, npm and Gradle caches, only the entries those tools create are deleted; anything else you put there is listed by name and stays. Inside those entries everything goes, including your own files or local edits. The same is true inside an Xcode build folder and for the whole Spotify cache.
- Finder's `.DS_Store` view files inside a cache are deleted even if Finder wrote them after you approved.
- macOS does not say which files another user's process (such as a system service or something started with `sudo`) has open. Ferah recognizes the tools it knows by their program, but cannot see whether an unknown one is using a cache.
- If you set uv to `UV_LINK_MODE=symlink`, your virtual environments point into the cache and will need reinstalling. uv does not do this by default.
- macOS cannot check a folder's location and delete from it in one step, so a gap of microseconds remains. A malicious program running as you could aim for it, or for the temporary folder the tests use, but such a program could delete your files without Ferah. Ferah protects against accidents, not malware.
- Ferah is new. An AI model from a different vendor reviewed the deletion code five times during development and never approved it. Its valid findings were fixed or are listed above, and the latest fixes have not been reviewed again. The deletion code is short and in one file, [`SafeDeleter.swift`](../FerahCore/Sources/FerahCore/SafeDeleter.swift). Please read it.
