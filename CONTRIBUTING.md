# Contributing

## What is where

| Path | What it is |
| --- | --- |
| `utils/GenerateVectorizationOps.swift` | The generator. Its op list is the source of the library, of the tests against Highway and of the codegen functions |
| `Sources/Vectorization/Generated/`, `Sources/CVectorizationOps/include/CVectorizationOps.h`, `Sources/CVectorizationOps/SupportedTargets.c` | The generated library |
| `HighwayReference/` | A second package: Highway itself, the generated tests that compare every op with Highway's, and the generated functions whose machine code is compared |
| `HighwayReference/CHighway/`, `Sources/CVectorizationOps/vendor/` | Verbatim copies of Highway, at the commit `highway-version.json` names |
| `Tests/VectorizationTests/` | The hand-written tests of the library |
| `scripts/codegen-allowlist.txt`, `scripts/codegen-reorder-allowlist.txt`, `scripts/codegen-longer-allowlist.txt` | Every known difference from Highway's machine code, with its reason |

Generated and vendored files are never edited by hand. Change the generator or the pin, then run the
tool again. CI does the same and fails if anything differs.

## What you need

- Swift 6.3 or later.
- Bash 4.4 or later for the scripts. macOS ships 3.2: `brew install bash`.
- `git`, `jq` and `rsync` for `scripts/vendor-highway.sh`.

## Changing or adding an op

1. Edit the op list in `utils/GenerateVectorizationOps.swift`.
2. Regenerate, from the repository root:
   ```sh
   swift utils/GenerateVectorizationOps.swift
   ```
3. Run the tests, then compare the machine code, as below.

## Testing

The library's own tests:

```sh
swift test
```

Every op against Highway's, lane for lane. This builds Highway with C++ interoperability and takes
a while:

```sh
swift test --package-path HighwayReference
```

Both build for Highway's static target of the compiler flags, so another target is a matter of
flags, for example `-Xcc -march=x86-64-v3 -Xcc -maes -Xcc -mpclmul` for AVX2. CI runs the targets
the README lists.

An issue that cannot be fixed yet still gets a test, wrapped in `withKnownIssue`.

## Comparing machine code with Highway's

```sh
./scripts/compare-codegen.sh
```

It fails for a function that is not the same as Highway's unless one of the allowlists gives the
reason, and for a listed function that no longer differs. `./scripts/compare-codegen.sh --help`
has the options.

## Updating Highway

1. Set `ref` and `commit` in `highway-version.json`.
2. `./scripts/vendor-highway.sh`
3. Regenerate, test and compare as above.

## Formatting

```sh
./scripts/format.sh
```

It runs `swift format` over the Swift files with the repository's `.swift-format`, and CI checks the
same.

## Pull requests

- Say what changed and how it was tested, and link the issue it closes.
- Include the regenerated files in the same pull request as the generator change.
