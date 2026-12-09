<p>
    <a href="https://github.com/swift-dns/swift-vectorization/actions/workflows/unit-tests.yml">
        <img
            src="https://img.shields.io/github/actions/workflow/status/swift-dns/swift-vectorization/unit-tests.yml?event=push&style=plastic&logo=github&label=unit-tests&logoColor=%23ccc"
            alt="Unit Tests CI"
        >
    </a>
    <a href="https://swift.org">
        <img
            src="https://design.vapor.codes/images/swift63up.svg"
            alt="Swift 6.3+"
        >
    </a>
</p>

# swift-vectorization

[Highway](https://github.com/google/highway)'s portable SIMD ops for Swift, with no C++ to configure.

Supports `Darwin` (`Apple` platforms), `Linux` (including `Android`), `Windows`, `FreeBSD`, `OpenBSD`[^1], `WASI`, embedded, and more.

[^1]: Swift support for `OpenBSD` is a work-in-progress. This library doesn't have CI for `OpenBSD` yet, so things can be flaky.

**The whole package is a highly work-in-progress.   
I'll tag betas when I've gone through some cleanups and I think it's ready for external testing.**

## Using swift-vectorization

Add the dependency to the target that wants it. No settings are needed, neither in your package nor in the packages that depend on yours:

```diff
dependencies: [
+    .package(url: "https://github.com/swift-dns/swift-vectorization.git", exact: "1.0.0-alpha.13")
],
targets: [
    .target(
        name: "MyLibrary",
+        dependencies: [.product(name: "Vectorization", package: "swift-vectorization")]
    )
]
```

`SIMD<Lane>` is a vector of `Lane` values, with its ops as static functions. `Lane` is any of the eight integer types, `Float16`, `Float`, `Double` and `BFloat16`:

```swift
import Vectorization

func count(of needle: UInt8, in bytes: Span<UInt8>) -> Int {
    let target = SIMD<UInt8>.repeating(needle)
    var count = 0
    var rest = bytes
    while rest.count >= SIMD<UInt8>.laneCount {
        let vector = SIMD<UInt8>.load(from: rest)
        count &+= SIMD<UInt8>.trueCount(SIMD<UInt8>.equalTo(vector, target))
        rest = rest.extracting(droppingFirst: SIMD<UInt8>.laneCount)
    }
    for index in rest.indices where rest[index] == needle {
        count &+= 1
    }
    return count
}
```

`load(from:)` also takes an `UnsafePointer<UInt8>`. On Apple platforms the forms that take a span need macOS 10.15, iOS 13, watchOS 6 or tvOS 13.

Vectors, masks and the narrow shapes print their lanes as the standard library's SIMD types do, so `print(SIMD<Int32>.iota(0))` prints `SIMD<Int32>(0, 1, 2, 3)` on a target with 16-byte vectors.

Protocols on the lane types let a kernel be written once for several of them: `SIMDElement` for all
twelve, `SIMDNumericElement` for all but `BFloat16`, and `SIMDIntegerElement` and `SIMDFloatElement`
for the integer and the floating-point ones. Swift infers the lane type from a `SIMD<Lane>`
argument:

```swift
func squaredLength<Lane: SIMDNumericElement>(_ vector: SIMD<Lane>) -> Lane {
    SIMD<Lane>.sum(SIMD<Lane>.multiplying(vector, vector))
}

let length = squaredLength(SIMD<Float>.repeating(2))
```

Associated types link the lane types: `UnsignedLane` and `SignedLane` on every lane type, `WideLane`
and `NarrowLane` where one of the same kind is twice or half as wide (`BFloat16` has neither), and
`FloatLane` on the integer types with a floating-point type of the same width. So generic code can
widen, clamp, convert, rebind masks and gather. A kernel over `SIMDWidenableIntegerElement`, the
integer types that have an integer `WideLane`, can widen both halves of a vector:

```swift
func widenedSum<Lane: SIMDWidenableIntegerElement>(_ vector: SIMD<Lane>) -> Lane.WideLane {
    let lower = SIMD<Lane.WideLane>.vector(wideningLower: vector)
    let upper = SIMD<Lane.WideLane>.vector(wideningUpper: vector)
    return SIMD<Lane.WideLane>.sum(SIMD<Lane.WideLane>.adding(lower, upper))
}
```

Concrete code, as in the first example, involves no generic dispatch: its ops are declared for each
lane type and call Highway's op directly. In release builds, a generic kernel is as fast as a
concrete one only where Swift specializes it, such as for callers in its own module or when it is
`@inlinable`.

In files that import `Vectorization`, `SIMD` is the library's type and hides the standard library's
`SIMD` protocol, which `Swift.SIMD` still names. The standard library's concrete types, such as
`SIMD16<UInt8>`, are unaffected.

Swift allows one conformance per generic type, so `SIMD<UInt8>` and `SIMD<Int8>` cannot conform
separately to a protocol of yours. Conform `SIMD` once, where `Lane` conforms to a second protocol
of yours that holds the part that differs per lane, and conform the lane types to it.

## Which target you get

The ops are compiled for Highway's static target: the one Highway picks for the same compiler flags,
found by Highway's own target detection. So `laneCount` is what Highway's `Lanes(ScalableTag<T>())`
returns under static dispatch, and `SIMD<Lane>.SIMDType` is as wide as the target's vectors.

| Platform | Target                               | Bytes | Description                                                                                                                 |
| -------- | ------------------------------------ | ----- | --------------------------------------------------------------------------------------------------------------------------- |
| arm64    | NEON, NEON_WITHOUT_AES, NEON_BF16    | 16    | The baseline: NEON on Apple platforms, elsewhere NEON_WITHOUT_AES unless `-march` enables AES.                              |
| arm64    | SVE2_128                             | 16    | With `-Xcc -march=armv9-a+bf16+i8mm -Xcc -msve-vector-bits=128`.                                                            |
| arm64    | SVE_256                              | 32    | With `-Xcc -march=armv8.4-a+sve+bf16+i8mm -Xcc -msve-vector-bits=256`, such as AWS Graviton3.                               |
| arm64    | SVE, SVE2                            | 64    | With `-Xcc -msve-vector-bits=512` and `-Xcc -march=armv8.2-a+sve` (SVE) or `-Xcc -march=armv9-a+bf16+i8mm` (SVE2).          |
| x86_64   | SSE2, SSSE3, SSE4                    | 16    | SSE2 is the baseline, SSSE3 on Apple platforms and Android. SSE4 needs `-Xcc -march=x86-64-v2 -Xcc -maes -Xcc -mpclmul`.    |
| x86_64   | AVX2                                 | 32    | With `-Xcc -march=x86-64-v3 -Xcc -maes -Xcc -mpclmul`, or a CPU such as `-Xcc -march=skylake`.                              |
| x86_64   | AVX3, AVX3_DL, AVX3_ZEN4, AVX3_SPR   | 64    | With AVX-512 flags, such as `-Xcc -march=skylake-avx512` or `-Xcc -march=icelake-server`.                                   |
| Others   | EMU128, or WASM, PPC8, Z14 and so on | 16    | Portable C, which the compiler lowers to the SIMD the platform has, or to scalar code. `targetName` names Highway's target. |

Like Highway, SSE4 and AVX2 also need AES and PCLMUL, so `-Xcc -march=x86-64-v3` alone gives SSSE3,
and SVE2_128 needs BF16 and I8MM, without which the build fails with an error that names them.
A build for which Highway would pick a target the port does not support, such as SVE sized at run
time, AVX10_2 or WASM_EMU256, fails with an error that names the flag to use instead.

Today's Swift toolchains carry clang 21, for which Highway marks its SVE, SVE_256 and SVE2 targets
broken (it lifts that from clang 22), so those builds also need
`-Xcc -DHWY_BROKEN_SVE=0 -Xcc -DHWY_BROKEN_SVE2=0`. Vector lengths of 1024 and 2048 bits fail with
an error, because Swift has no SIMD type of 128 or 256 lanes. A build for one SVE vector length is
only right on CPUs with that length, so `SIMDTarget.isSupported` is false on any other.

Swift's own code generation does not see `-msve-vector-bits`, so SVE builds should also pass
`-Xswiftc -Xllvm -Xswiftc -aarch64-sve-vector-bits-min=N` and
`-Xswiftc -Xllvm -Xswiftc -aarch64-sve-vector-bits-max=N` with the same N, such as 128 for SVE2_128.
Without them the ops are still right, but some of them spend extra instructions on vector lengths
the build cannot have.

Highway can also pick the target at run time with dynamic dispatch. Swift cannot compile one function
for several CPU levels, so the port matches Highway's static dispatch only.

`SIMDTarget.targetName` reports Highway's name for the target, and `SIMDTarget.isEmulated` is true on
EMU128, as Highway's is, where scalar code is faster.

`SIMDTarget` also has Highway's capability macros as constants: `memoryOpsMightFault` is
`HWY_MEM_OPS_MIGHT_FAULT`, `hasNativeFusedMultiplyAdd` is `HWY_NATIVE_FMA`, `hasNativeMasking` is
`HWY_NATIVE_MASK`, `hasNativeBFloat16DotProduct` is `HWY_NATIVE_DOT_BF16`,
`hasNativeWholeInterleave` is `HWY_NATIVE_INTERLEAVE_WHOLE`, `hasNativeStoreFirst` is
`HWY_NATIVE_STORE_N`, `hasNative64BitMultiply` is `HWY_NATIVE_MUL64`,
`hasNativeMultiplyByPowerOf2` is `HWY_NATIVE_MUL_BY_POW2`, `hasNativeFloat16Arithmetic` is
`HWY_HAVE_FLOAT16`, `registerCount` is `HWY_REGISTERS`, `isLittleEndian` is
`HWY_IS_LITTLE_ENDIAN`, `hasNative52BitMultiplyAdd` is `HWY_NATIVE_MULADD52`, which Highway leaves
undefined where it is false, and `streamMultiple` is `HWY_STREAM_MULTIPLE`. They describe the
port's own ops, so on the portable C targets, whose ops follow Highway's EMU128, they take EMU128's
values: `hasNativeFusedMultiplyAdd` is false on PPC8 and Z14, for example, where Highway's own ops
fuse.

`SIMD<Lane>.compressedIsPartition` is Highway's `CompressIsPartition<T>::value`: where it is true,
`compressed` returns the lanes that its mask leaves out after the compacted ones. It describes the
port's own op in the same way, so it is true for every lane type on the portable C targets.

`SIMDTarget.target` is the target the ops were compiled for, as a `SIMDTargetSet`, which has
Highway's bit and name for each of Highway's targets. `SIMDTarget.supportedTargets` is Highway's
`SupportedTargets()`: it mirrors Highway's detection on x86 and arm, and on other architectures,
where Highway also detects the CPU's targets, it reports the compiled baseline.
`SIMDTarget.isSupported` is whether it contains `SIMDTarget.target`. Like Highway's, the detection
reports what the CPU advertises, so under Rosetta, which advertises no AVX, an AVX2 build reports
itself unsupported although it runs.

## How it relates to Highway

Every op reproduces what Highway does on the same target, down to NaN payloads and the results of
out-of-range inputs, so the ops behave like Highway's. `HighwayReference/` holds a copy of Highway
and generated tests that compare every op with Highway's, lane for lane, on NEON, NEON_WITHOUT_AES,
NEON_BF16, SVE2_128, SVE_256 and SVE and SVE2 at 512 bits under QEMU, SSE2, SSSE3, SSE4, AVX2, the
AVX-512 targets under Intel's SDE, and Highway's EMU128.

When an op meets two NaNs with different payloads, as in an addition, a multiplication, a sum, or
an absolute difference, minimum or maximum on SVE, which payload comes out is up to the compiler, in
Highway as in the port.

A mask made from a vector whose lanes are not all zeros or all ones, with `mask(from:)` or
`Mask(raw:)`, behaves in every op as Highway's `MaskFromVec` of the same vector does on the same
target, which Highway leaves to the target. On NEON, SSE2 through AVX2 and EMU128 each op reads the
bits of the mask that Highway's op reads, on the AVX-512 targets only the sign bit of each lane
counts, and on SVE2_128 a lane is true when it is not zero, compared as a number for `SIMD<Float>`,
`SIMD<Double>` and `SIMD<Float16>`, so that `-0.0` is false there.

On the targets without a carry-less multiply instruction, SSE2, SSSE3, NEON_WITHOUT_AES, SVE2_128
without SVE2-AES, and EMU128, Highway's `CLMulLower` and `CLMulUpper` return a wrong upper 64 bits
when both operands have one of the bit groups `0x1111111111111111 << k` (k = 0...3) fully set, as
`~0` does. So do the port's `carrylessMultiplyingLower` and `carrylessMultiplyingUpper` on those
targets and in the portable C of WASM, PPC8, Z14 and so on.

Highway documents the latency of `AESRound`, `AESLastRound`, `AESRoundInv`, `AESLastRoundInv`,
`AESInvMixColumns`, `CLMulLower` and `CLMulUpper` as independent of the input values. The port's
ops promise the same, and `scripts/compare-codegen.sh` fails when one of them compiles to a
conditional branch.

Highway's `MaskedMax`, the maximum that zeroes the lanes its mask leaves out, is `svmax_z` on
SVE2_128, so a selected lane is NaN where either operand is NaN, while `Max` and `MaskedMaxOr`
there, like `MaskedMax` on NEON, return the other operand where one is a quiet NaN. So does the
port's `maximum(_:_:where:)` on float lanes.

Highway's `AllBits0` compares `Float` and `Double` lanes with zero, so a vector of `-0.0` counts as
all clear, except on the AVX-512 targets, AVX3, AVX3_DL, AVX3_ZEN4 and AVX3_SPR, where it tests the
bits. So does the port's `allBitsClear`.

Lanes that Highway leaves as uninitialized memory, such as the tail of an 8-bit `Compress` on x86,
are not compared.

These differences are deliberate:

- `firstLanes(count:)` and the `otherwise:` forms of `loadFirst` on NEON select every lane for any
  count of at least `laneCount`, as Highway's x86 and EMU128 ops do. Highway's NEON `FirstN`, and
  its `LoadNOr` of 8-bit and 16-bit lanes, wrap counts above the lane type's signed maximum.
- On the SVE targets, `firstLanes(count:)`, the pointer forms of `loadFirst`, `storeRepeating` and
  `copy`, the `otherwise:` forms of `loadFirst`, and the `count:` forms of `gather` and `scatter`
  use all 64 bits of the count. Highway's SVE `FirstN`, and its ops that build on it, narrow the
  count to 32 bits, so a count of 2^32 or more selects `count mod 2^32` lanes there.
- The slide ops' `by:` forms trap on lane amounts outside the range Highway defines: `0..<laneCount`
  for `slideUpLanes` and `slideDownLanes` of a vector or of a mask, whose results at `laneCount`
  differ by target in Highway, and `0...laneCount` for their `fillingWith:` forms. The lookup ops'
  `at:` forms trap on indices outside the range Highway defines. The span forms of `lookup8`
  through `lookup64` also trap where `canLookup8` through `canLookup64` is false. The `@unsafe`
  `byUnchecked:`, `atUnchecked:` and `fromUnchecked:` forms, and the lookups' pointer forms, only
  assert it. Above `laneCount`, Highway's NEON slides read their index tables out of bounds, and
  its EMU128 `TableLookupLanes` reads outside the vector.
- `reversed4` and `reversed8` trap where `canReverse4` and `canReverse8` are false, on vectors of
  fewer than 4 or 8 lanes. Highway's NEON and x86 ops abort there, its SVE2_128 ops return zeros,
  and its EMU128 ops read and write outside the vector.
- `SIMD<Float16>` has arithmetic on every target. Where Highway has none for `float16_t` (x86, NEON
  without FP16, and EMU128), the port computes in `Float` and rounds once to `Float16`. Fused ops go
  through `Double`, so every result is correctly rounded.
- `SIMD<Float16>` is not available on Intel macOS, where Swift has no `Float16`.
- `SIMD<BFloat16>` has `tableLookupLanes` and `twoTablesLookupLanes` on every target, done on the
  `UInt16` lanes. Highway does not compile `TableLookupLanes` for `bfloat16_t` on x86, nor
  `TwoTablesLookupLanes` on SSE2.

## What is not wrapped

Every op in Highway's quick reference is wrapped except `Print`.

swift-vectorization wraps Highway's SIMD ops only. The libraries Highway builds on top of them, such as
`vqsort`, `thread_pool`, `image`, `matvec`, `bit_pack`, `btree`, `unroller`, the `iguana` and
`range_coder` codecs, `profiler` and `nanobenchmark`, are out of scope.
