# Clear Desk

Clear Desk is a local macOS file browser with an on-device advisor. Choose a folder, select a file, and ask about it. Clear Desk shows each file in its existing location. You can reveal it in Finder or move it to Trash after confirming.

## Run

On macOS 14 or later, with Swift 6 from Xcode or the Command Line Tools:

```sh
bash scripts/package-app.sh
open "dist/Clear Desk.app"
```

The script builds and locally signs the app. Run `bash scripts/test.sh` to verify the project.

## File Advisor

Choose **Allow Folder Access** to open a folder. Expand folders with their disclosure arrows, or search by name or relative path. Search opens matching branches and keeps their parent folders visible. Empty folders remain in the tree. The browser skips symbolic links and most hidden entries, and shows app bundles and similar packages as a single item. Select a file or folder to ask a question in the advisor. The advisor considers project context, modification time, Spotlight usage when available, and evidence such as exact duplicates.

Clear Desk prefers Gemma 4 when the local Ollama server is running and already has the `gemma4:latest` model. It checks at launch and connects only to `127.0.0.1:11434`. When Gemma is not detected, it uses Apple Intelligence on macOS 26 or later where available. For supported plain-text files, the advisor can read up to 3,000 bytes from the beginning of the selected file when you ask. Turn off **Include a text excerpt when I ask** to use metadata alone. Exact duplicate guidance is also available through **Do I still need it?** when the model is unavailable.

Use **Show in Finder** to see a file in its original folder. Use **Move to Trash** to remove an individual file and confirm the move. The advisor has no file-move controls.

## Cleanup plans

Choose **Make Cleanup Plan** to request a plan for the selected folder and its subfolders. Use **Include the whole scanned folder** to expand a subfolder plan. With a file selected, or with no selection, the plan already covers the whole scan. Ask a question such as “What should I keep?” or give a preference such as “leave installers alone.” The on-device model answers the request, names files to keep when applicable, and proposes removals when requested. Plans consider exact extra copies, verified build output, stale temporary files outside projects, and older installers. Recently used files and older installers are for individual review. Browsing a rebuildable build folder does not make it review-only. The plan uses scan metadata and checks for duplicate copies without reading document excerpts.

Select the proposed items you want to remove and confirm **Move to Trash**. Clear Desk rechecks each approved item before moving it. If the model fails, the app can display scan evidence. User instructions require a successful model plan before items can be selected.

## Demo

1. Click **Try Demo** to open a fresh folder of sample files.
2. Select **Meeting notes.txt** and ask what you would lose if you deleted it.
3. Select **Sample Project/README.md** and ask why its location matters.
4. Select **Travel receipt copy.pdf** and click **Do I still need it?** to see the exact match and which copy the scan designated to keep.
5. Select a regular file or clear the selection and click **Make Cleanup Plan**. Ask to prioritize space and leave installers alone. Check an item, confirm the move, and use **Action History** if you want to restore it.

Clear Desk writes its action history in `~/Library/Application Support/ClearDesk`. Use **Action History** to undo. If macOS blocks direct access to Trash, choose **Reveal in Finder**, use **Put Back** on the selected item, then return to Clear Desk and choose **Check Restore**. The moved item and original folder must still exist and the original name must be free. An abrupt process exit during a move can interrupt the history write.

The [design notes](docs/design.md) describe the project architecture and verification.
