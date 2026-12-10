# Clear Desk

Clear Desk scans a user-selected folder and opens a file list and advisor side by side. The file list retains paths relative to the selected folder. The app requests a scan without organization suggestions and presents file advice only in response to a question.

The scanner verifies exact duplicates with SHA-256 and identifies generated project folders using build artifacts and manifests. The advisor combines relevant scan evidence, Spotlight usage when available, and an optional bounded text excerpt. The model uses the selected file and question as context on the Mac.

File actions come from the user interface. Clear Desk rechecks the identity and scope of a file before sending it to macOS Trash. It records completed moves so Action History can restore them. Undo also supports entries created by earlier versions that moved files into organized subfolders.

Verification covers the advisor scan, project paths, excerpt limits, symlinks, duplicate survivors, changed files, collisions, Trash, and restoration. The demo creates a disposable folder with sample files.
