# Clear Desk

Clear Desk is a local macOS utility that helps clear disk space and organize loose files. Give it a folder and a space target, then review the proposed changes and the evidence behind them. Cleanup and file assessments work offline and require no account or API key.

## Run

On macOS 14 or later, with Swift 6 from Xcode or the Command Line Tools:

```sh
bash scripts/package-app.sh
open "dist/Clear Desk.app"
```

The script builds and locally signs the app. Run `bash scripts/test.sh` to verify the project.

## File Advisor

After scanning, open **File Advisor** and search for a file. The assessment uses verified duplicate or generated-output evidence, file names, project context, modification time, and Spotlight’s last-used date when available. Missing usage data is common and stays unknown. The advisor includes organized files, while the cleanup planner continues to exclude them.

On macOS 26 or later with Apple Intelligence enabled and its model ready, ask questions such as “Do I still need this?” or “What should I check before removing it?” Chat uses Apple’s on-device Foundation Model. For supported plain-text files, the advisor can read up to 3,000 bytes from the start of the selected file when you ask. Turn off **Include a text excerpt when I ask** for metadata-only chat. Mention why you saved the file so the advisor can consider your own context. Older Macs and devices without the model still show assessments and evidence.

On launch, choose **Allow Folder Access** to authorize the folder you want to scan. Optional Full Disk Access is managed in macOS System Settings. Select a regular file and use **Move to Trash** to remove it yourself, even if it has no cleanup recommendation. Confirm the move in File Advisor. The list refreshes in place, and Action History records the move. The model has no file-move controls.

## Demo

1. Click **Try Demo**. Clear Desk creates and scans a separate folder of example files.
2. Set a storage goal of **5 MB** and click **Suggest Storage Plan**. Inspect the suggested build output and why it was recognized. The sample also contains an exact duplicate and an installer that requires manual review.
3. Click **Review Changes** and confirm. The app shows what moved and what it kept. Open **Action History** to undo any completed action.
4. Click **Suggest Organization**. Review the destinations for the loose files and apply the plan. For example, a note goes into `Organized/Documents` and the sketch goes into `Organized/Images`.

To work with your own files, choose Downloads, Desktop, or a specific project folder. Scan both Downloads and Desktop separately if you want to organize both.

## How it makes decisions

- **Duplicates** have the same length and SHA-256 digest. Clear Desk keeps a named copy and checks both copies again before moving another.
- **Generated folders** are identified using build or dependency markers and checked again before moving. Dependency trees and build folders with possible personal documents require individual review. Inspect generated folders for local edits before approving them.
- **Installers** may be replaceable. Clear Desk cannot verify that you can download a particular installer again, so it leaves those out of suggested plans.
- **Organization** proposes destinations for loose files at the top level of the scanned folder. Existing files at a destination are kept.

Scans skip symbolic links, most hidden data, and application bundles. The cleanup planner excludes previously organized files. Changes are restricted to the review checklist. Removal means moving an item to macOS Trash. Space estimates are approximate, and Trash still takes disk space until it is emptied independently.

Clear Desk writes its action history in `~/Library/Application Support/ClearDesk`. Use **Action History** to undo. If macOS blocks direct access to Trash, choose **Reveal in Finder**, use **Put Back** on the selected item, then return to Clear Desk and choose **Check Restore**. The moved item and original folder must still exist and the original name must be free. An abrupt process exit during a move can interrupt the history write.

The [design notes](docs/design.md) describe the project architecture and verification.
