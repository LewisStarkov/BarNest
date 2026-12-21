# Contributing

BarNest is a small native macOS utility written in Swift. Contributions are welcome.

- Open an issue with the BarNest version, macOS version, Mac architecture, and reproducible steps for a bug.
- Keep changes focused and use the existing Swift code style.
- Run `./test.sh` and `./build.sh` before opening a pull request.
- Include manual reproduction steps for changes to system visibility, permissions, or the popover.

The tests use in-memory menu bar preferences and temporary recovery files. Avoid including personal preferences, app lists, access bookmarks, or recovery journals in issue reports and pull requests.
