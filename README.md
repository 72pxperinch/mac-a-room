# Roomy

See what's filling your Mac, then clean it up safely. Roomy works entirely offline.

Roomy measures your home folder and draws it as a map. Every box is coloured by how safe it is to remove:

| Colour | Meaning | Examples |
|---|---|---|
| 🟩 Green | **Safe to remove**: apps rebuild these on their own | App caches, logs, Xcode build files, npm/Gradle caches |
| 🟧 Amber | **Review first**: big things only you can judge | Downloads, iPhone backups, Docker and virtual machine disks, AI models, `node_modules` |
| ⬜ Grey | **Keep**: your files and anything Roomy doesn't recognise | Documents, Photos library, Mail |

You tick what you want gone and Roomy moves it to the Trash. Nothing is deleted straight away. You can put everything back until you empty the Trash, which Roomy can also do for you after asking first.

## The app

**`dist/Roomy.app`** is the finished app. It is a single file you can share with friends: no DMG and no installer.

- Runs on **macOS 13 Ventura or later**.
- Runs on **Apple silicon and Intel** Macs (it is a universal app).
- Is about 4 MB.

See [SHARE-WITH-FRIENDS.md](SHARE-WITH-FRIENDS.md) for how to send it and a message you can paste to your friends.

## Using it

1. Open Roomy and click **Scan Home Folder**. A typical Mac takes 5–30 seconds.
2. **Overview** shows your disk, what Roomy found, and the largest folders and files.
3. **Explore** is the map:
   - Click a box to see what it is and whether it's safe to remove.
   - Double-click a folder to go inside.
   - Right-click a box to add it to your clean-up list.
4. **Clean Up** lists the suggestions with a plain explanation for each:
   - Tick what you want to remove.
   - **Select All Safe** ticks every green suggestion.
5. Click **Move to Trash…** and confirm. Roomy then shows what was moved and offers to empty the Trash.
   - If you change your mind, **Put Everything Back** restores everything.
6. **History** keeps a note of each clean-up and how much space you got back.

To measure something else, such as an external drive or a single project folder, use **Scan a Folder…** (⌘O).

## Permissions

macOS will ask a few questions the first time. All of them are optional.

| Prompt | Why | If you say no |
|---|---|---|
| "Roomy would like to access files in your Desktop / Documents / Downloads folder" | To measure those folders | They aren't counted |
| "Roomy would like to access data from other apps" | To measure other apps' caches in `~/Library/Containers` | Those caches aren't counted |
| "Roomy wants to control Finder" (only when you click **Empty Trash**) | Finder is the safe, official way to empty the Trash | Empty the Trash from the Dock instead |
| **Full Disk Access** (you turn it on yourself in System Settings › Privacy & Security) | Lets Roomy measure protected folders like Mail and Safari | Roomy works fine without it; it just shows which folders it couldn't read |

## Safety

- **Trash first, always.** Roomy only ever moves things to the Trash, the same as dragging them there in Finder. It never deletes anything directly.
- **Asks before acting.** Moving to the Trash and emptying the Trash each need a confirmation click.
- **Protected folders.** Roomy refuses to touch:
  - system folders;
  - your home folder itself and its main folders (Desktop, Documents, Library, …);
  - Keychains;
  - the inside of Photos and Music libraries;
  - anything already in the Trash.
- **Conservative suggestions.** Only well-known caches are marked green. Anything personal or expensive to get back (backups, downloads, virtual machines) is amber, so you decide. Anything Roomy doesn't recognise is grey and never suggested.
- **Running apps.** Roomy warns you when an app that uses a suggested cache is open, and offers to quit it first.
- **Cloud files stay in the cloud.** Scanning never downloads iCloud Drive or other cloud files.
- **Offline and private.**
  - Roomy has no network code, no analytics and no accounts.
  - The only thing it writes is its history note, at `~/Library/Application Support/Roomy/history.json`.

## Building from source

You need Xcode or the Xcode Command Line Tools. Nothing else is required.

```bash
./build.sh            # universal, ad-hoc signed app -> dist/Roomy.app
./build.sh test       # engine tests: scanner sizes are checked against du, plus the classifier and Trash
./build.sh snapshots  # development build that renders screenshots and runs an end-to-end self-test
```

Development-build commands:

```bash
build/snap/Roomy.app/Contents/MacOS/Roomy --snapshot <output-folder>
build/snap/Roomy.app/Contents/MacOS/Roomy --selftest <scratch-folder> <output-folder>
```

- `--snapshot` uses made-up demo data and touches nothing on disk.
- `--selftest` scans a throwaway folder it creates, moves one of its files to the Trash, puts it back, then deletes the folder.

### Layout

| Path | What's there |
|---|---|
| `Sources/Core/` | The engine. It has no UI. |
| `Sources/Core/DiskScanner.swift` | Fast parallel scanner using `getattrlistbulk`. Counts real disk usage and each hard link once. |
| `Sources/Core/Rules.swift`, `Classifier.swift` | What each folder is and how safe it is to remove |
| `Sources/Core/SystemServices.swift` | Disk space, permissions, safety guard, Trash, history |
| `Sources/Core/TreemapLayout.swift` | Squarified treemap layout |
| `Sources/App/` | SwiftUI interface |
| `Tests/main.swift` | Engine tests |
| `Tools/make_icon.swift` | Draws the app icon |
| `Resources/Info.plist` | App metadata and permission texts |

### About signing

The app is signed "ad-hoc". That means it has a valid signature but isn't registered with Apple, because Apple's notarization needs a paid developer account. This is why macOS asks friends to confirm the first time they open it (see the sharing guide).

If you later join the Apple Developer Program, sign with your Developer ID and notarize. The warning then disappears.

### Why "Roomy"?

"CleanMyMac" is the trademark of an existing commercial app. Using an original name keeps your shared app clear of that.
