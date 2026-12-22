CI writes levels.json here before the build (gitignored): every main-path board, made by
`swift run -c release bloomgen export 1 400 App/Resources/Boards/levels.json`.
The app opens a level from this file and falls back to the generator when the file or a level is missing.
