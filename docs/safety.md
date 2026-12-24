[Türkçe](tr/safety.md)

# How Ferah protects your files

**Deletion is permanent.** Files do not go to the Trash, because the Trash does not free space. That is why the rest of this list exists.

1. The deletion code does not accept a path. It accepts a target that can only be built from the fixed list in [`Catalog.swift`](../FerahCore/Sources/FerahCore/Catalog.swift).
2. Right before deleting, the folder is opened without following a symbolic link at any step, and its real location is compared with the list again. If it moves during deletion, Ferah stops.
3. Links inside a cache are removed as links. What they point to is not touched, and other disks are not entered.
4. Only what the tool itself creates can be deleted, recognized by its name and by whether it is a file or a folder. Anything else is listed by name and left alone. Spotify is the exception, see the limits below.
5. Exactly what you confirm is deleted. While the confirmation screen measures your selection, Ferah notes every file. Once the sizes are on screen, a file that is added or changed stays, and so does a folder that is added, moved, renamed or replaced. Items that were waiting for an app to quit are measured again when you press **Check Again**, because the app was still writing to them.
6. You press and hold to confirm. A click is not enough. With VoiceOver, which cannot hold, one deliberate action confirms.
7. A development build refuses to delete outside the system's temporary folder.

## Known limits

- A tool you open after deletion has started is noticed within about a quarter of a second. Until then, only cache files you approved are being removed.
- In the pip, uv, npm and Gradle caches, only entries with the names those tools use are deleted; anything else is listed by name and stays. Ferah cannot tell if you made a folder with exactly such a name yourself. Inside those entries everything goes, including your own files or local edits. The same is true inside an Xcode build folder and for the whole Spotify cache.
- Finder's `.DS_Store` view files inside a cache are deleted even if Finder wrote them after you approved.
- macOS does not say which files another user's process (such as a system service or something started with `sudo`) has open. Ferah recognizes the tools it knows by their program, but cannot see whether an unknown one is using a cache.
- A program that runs pip inside itself, without calling the `pip` command, is noticed only while it has a file in the cache open. Clearing the cache at that moment can make that install fail.
- If the same file has names in two folders you selected separately, the second one may stay, because deleting the first changes it.
- If you set uv to `UV_LINK_MODE=symlink`, your virtual environments point into the cache and will need reinstalling. uv does not do this by default.
- macOS cannot check a folder's location and delete from it in one step, so a gap of microseconds remains. A malicious program running as you could aim for it, or for the temporary folder the tests use, but such a program could delete your files without Ferah. Ferah protects against accidents, not malware.
- Ferah is new. An AI model from a different vendor reviewed the deletion code nine times and never approved it. The last review reported no loss of unapproved data, only wrong information on screen. Its valid findings were fixed or are listed above, and the latest fixes have not been reviewed again. The deletion code is short and in one file, [`SafeDeleter.swift`](../FerahCore/Sources/FerahCore/SafeDeleter.swift). Please read it.

## What the numbers mean

- 1 GB is 1024³ bytes. The numbers match `du -sh` and `df -h`. Finder counts in thousands, so it shows the same folder about 7 percent larger.
- "Last used" is Xcode's own record. Other tools do not keep one, so they show "Last changed": the date of the newest file.
- The space you gain can be smaller than the size deleted: another app may have used some in the meantime, a Time Machine backup may be holding on to it, or a copy of the files may live elsewhere (uv shares installed packages with its cache).
