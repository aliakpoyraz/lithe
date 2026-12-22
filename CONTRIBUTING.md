# Contributing

Bug reports, monitor quirks and ideas are as welcome as code. For a report, **Settings →
Report on GitHub** in Lithe fills in most of the form.

## Building

```bash
brew install xcodegen
./build.sh Debug        # → dist/Lithe.app
```

Xcode is required. A build of your own is signed ad hoc, so macOS asks for its
permissions again after every rebuild, and it never updates itself.

## Before a pull request

```bash
./scripts/check-design.sh
for p in Packages/*/; do (cd "$p" && swift test); done
```

- For anything larger than a fix, open an issue first, so nobody works on something that
  will not fit.
- Every string exists in both `en.lproj` and `tr.lproj`. If you do not speak one of them,
  say so in the pull request and leave the English text in both.
- Spacing, type and colour come from `LitheDesign`; the script catches the rest.
- Logic that can be wrong in interesting ways goes in a package as a plain model with
  tests. The system calls around it stay in the app.
- Anything that changes the Mac needs a way back: a timeout, a restore on quit, or a state
  file that the next launch reads.
- An event tap's callback never calls into the window server. It can freeze every display.

[How it works](docs/how-it-works.md) explains what each feature does underneath, and what
was tried and did not work.

By contributing you agree that your work is released under the [MIT license](LICENSE).
