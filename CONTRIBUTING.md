# Contributing

## What is where

| Path | What it is |
| --- | --- |
| `utils/GenerateVectorizationOps.swift` | The generator. Its op list is the source of the library, of the tests against Highway and of the codegen functions |
| `Sources/Vectorization/Generated/`, `Sources/CVectorizationOps/include/CVectorizationOps.h`, `Sources/CVectorizationOps/SupportedTargets.c` | The generated library |
| `HighwayReference/` | A second package: Highway itself, the generated tests that compare every op with Highway's, and the generated functions whose machine code is compared |
| `HighwayReference/CHighway/`, `Sources/CVectorizationOps/vendor/` | Verbatim copies of Highway, at the commit `highway-version.json` names |
| `Tests/VectorizationTests/` | The hand-written tests of the library |
| `scripts/codegen-allowlist.txt` | Every known difference from Highway's machine code, with its reason |
| `scripts/codegen-reorder-allowlist.txt`, `scripts/codegen-longer-allowlist.txt` | The functions that differ only in the order of their instructions, and the ones that are longer than Highway's |

Generated and vendored files are never edited by hand. Change the generator or the pin, then run the
tool again. CI does the same and fails if anything differs.

## What you need

- Swift 6.3 or later.
- Bash 4.4 or later for the scripts. macOS ships 3.2: `brew install bash`.
- `git`, `jq` and `rsync` for `scripts/vendor-highway.sh`.
- On Linux, `llvm-objdump` for `scripts/compare-codegen.sh`.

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

That package has this one's targets too, so the command also runs the library's own tests, and CI
runs both for every target of `.github/workflows/reference-tests.yml`.

Both build for Highway's static target of the compiler flags, so another target is a matter of
flags, for example `-Xcc -march=x86-64-v3 -Xcc -maes -Xcc -mpclmul` for AVX2.
`.github/workflows/reference-tests.yml` has the flags of every target CI runs, and says what else
some of them need.

An issue that cannot be fixed yet still gets a test, wrapped in `withKnownIssue`.

## Comparing machine code with Highway's

```sh
./scripts/compare-codegen.sh
```

It fails for a function that is not the same as Highway's unless `scripts/codegen-allowlist.txt`
gives the reason or, if only the order of its instructions differs,
`scripts/codegen-reorder-allowlist.txt` lists it. A function longer than Highway's must also be in
`scripts/codegen-longer-allowlist.txt`. A listed function that no longer differs that way fails
too. `./scripts/compare-codegen.sh --help` has the options.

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

- Say what changed and how it was tested.
- Include the regenerated files in the same pull request as the generator change.
