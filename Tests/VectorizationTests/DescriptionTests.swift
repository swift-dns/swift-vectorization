import Testing
import Vectorization

private func described(_ type: String, _ lanes: [String]) -> String {
    "\(type)(\(lanes.joined(separator: ", ")))"
}

private func repeated<Element>(_ pattern: [Element], count: Int) -> [Element] {
    (0..<count).map { pattern[$0 % pattern.count] }
}

private func mask<Lane: SIMDNumericElement>(
    of flags: [Bool],
    on: Lane,
    off: Lane
) -> SIMD<Lane>.Mask {
    typealias H = SIMD<Lane>

    let selector = ContiguousArray(flags.map { $0 ? on : off })
    return H.notEqualTo(H.load(from: selector.span), H.zero())
}

private func describe<T: CustomStringConvertible>(_ value: T) -> String {
    value.description
}

private func expectSameDescription<T: CustomStringConvertible>(_ value: T, as expected: String) {
    #expect(describe(value) == expected)
    #expect(String(describing: value) == expected)
    #expect("\(value)" == expected)
}

@Suite("Descriptions")
struct DescriptionTests {
    static let brains = ([1, 2.5, -0.0, -3.5, .infinity, .nan, 0.15625] as [Float]).map {
        BFloat16($0)
    }

    func pattern(count: Int) -> [Bool] {
        (0..<count).map { $0 % 3 != 1 }
    }

    func expectVectors<Lane: SIMDElement>(
        _ pattern: [Lane],
        printedAs printed: [String],
        named name: String
    ) {
        typealias H = SIMD<Lane>

        let source = ContiguousArray(repeated(pattern, count: H.laneCount))
        let expected = repeated(printed, count: H.laneCount)
        let blockLanes = H.laneCount / H.blockCount

        #expect(
            H.load(from: source.span).description == described("SIMD<\(name)>", expected),
            "\(name) vector"
        )
        #expect(
            H.loadHalf(from: source.span).description
                == described("SIMD<\(name)>.HalfVector", Array(expected.prefix(H.laneCount / 2))),
            "\(name) half vector"
        )
        #expect(
            H.upperHalf(H.load(from: source.span)).description
                == described("SIMD<\(name)>.HalfVector", Array(expected.suffix(H.laneCount / 2))),
            "\(name) upper half vector"
        )
        #expect(
            H.loadBlock(from: source.span).description
                == described("SIMD<\(name)>.BlockVector", Array(expected.prefix(blockLanes))),
            "\(name) block vector"
        )
    }

    func expectQuarterVectors<Lane: SIMDQuarterVectorElement>(
        _ pattern: [Lane],
        printedAs printed: [String],
        named name: String
    ) {
        typealias H = SIMD<Lane>

        let source = ContiguousArray(repeated(pattern, count: H.laneCount))
        let expected = repeated(printed, count: H.laneCount)

        #expect(
            H.loadQuarter(from: source.span).description
                == described(
                    "SIMD<\(name)>.QuarterVector",
                    Array(expected.prefix(H.laneCount / 4))
                ),
            "\(name) quarter vector"
        )
    }

    func expectEighthVectors<Lane: SIMDEighthVectorElement>(
        _ pattern: [Lane],
        printedAs printed: [String],
        named name: String
    ) {
        typealias H = SIMD<Lane>

        let source = ContiguousArray(repeated(pattern, count: H.laneCount))
        let expected = repeated(printed, count: H.laneCount)

        #expect(
            H.loadEighth(from: source.span).description
                == described(
                    "SIMD<\(name)>.EighthVector",
                    Array(expected.prefix(H.laneCount / 8))
                ),
            "\(name) eighth vector"
        )
    }

    func expectMasks<Lane: SIMDNumericElement>(on: Lane, off: Lane, named name: String) {
        typealias H = SIMD<Lane>

        let flags = pattern(count: H.laneCount)
        let printed = flags.map { "\($0)" }
        let mask = mask(of: flags, on: on, off: off)

        #expect(mask.description == described("SIMD<\(name)>.Mask", printed), "\(name) mask")
        #expect(
            H.lowerHalf(mask).description
                == described("SIMD<\(name)>.HalfMask", Array(printed.prefix(H.laneCount / 2))),
            "\(name) lower half mask"
        )
        #expect(
            H.upperHalf(mask).description
                == described("SIMD<\(name)>.HalfMask", Array(printed.suffix(H.laneCount / 2))),
            "\(name) upper half mask"
        )
    }

    @Test("An unsigned integer vector prints its lanes, the maximum included")
    func unsignedIntegerVectors() {
        expectVectors([0, 1, 2, UInt8.max], printedAs: ["0", "1", "2", "255"], named: "UInt8")
        expectVectors([0, 1, 2, UInt16.max], printedAs: ["0", "1", "2", "65535"], named: "UInt16")
        expectVectors(
            [0, 1, 2, UInt32.max],
            printedAs: ["0", "1", "2", "4294967295"],
            named: "UInt32"
        )
        expectVectors(
            [0, 1, 2, UInt64.max],
            printedAs: ["0", "1", "2", "18446744073709551615"],
            named: "UInt64"
        )
    }

    @Test("A signed integer vector prints its lanes, negative numbers included")
    func signedIntegerVectors() {
        expectVectors(
            [Int8.min, -1, 0, 1, Int8.max],
            printedAs: ["-128", "-1", "0", "1", "127"],
            named: "Int8"
        )
        expectVectors(
            [Int16.min, -1, 0, 1, Int16.max],
            printedAs: ["-32768", "-1", "0", "1", "32767"],
            named: "Int16"
        )
        expectVectors(
            [Int32.min, -1, 0, 1, Int32.max],
            printedAs: ["-2147483648", "-1", "0", "1", "2147483647"],
            named: "Int32"
        )
        expectVectors(
            [Int64.min, -1, 0, 1, Int64.max],
            printedAs: ["-9223372036854775808", "-1", "0", "1", "9223372036854775807"],
            named: "Int64"
        )
    }

    @Test(
        "A floating-point vector prints its lanes, a negative zero, a NaN and an infinity included"
    )
    func floatingPointVectors() {
        let printed = ["1.0", "2.5", "-0.0", "nan", "inf", "-1.5"]
        expectVectors(
            [1, 2.5, -0.0, .nan, .infinity, -1.5] as [Float],
            printedAs: printed,
            named: "Float"
        )
        expectVectors(
            [1, 2.5, -0.0, .nan, .infinity, -1.5] as [Double],
            printedAs: printed,
            named: "Double"
        )
    }

    #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
    @Test("A float16 vector prints its lanes, a negative zero, a NaN and an infinity included")
    func float16Vectors() {
        expectVectors(
            [1, 2.5, -0.0, .nan, .infinity, -1.5] as [Float16],
            printedAs: ["1.0", "2.5", "-0.0", "nan", "inf", "-1.5"],
            named: "Float16"
        )
    }
    #endif

    @Test("A bfloat16 vector prints its lanes as the floats they equal")
    func bfloat16Vectors() {
        expectVectors(
            Self.brains,
            printedAs: ["1.0", "2.5", "-0.0", "-3.5", "inf", "nan", "0.15625"],
            named: "BFloat16"
        )
    }

    @Test("A quarter vector prints its lanes")
    func quarterVectors() {
        expectQuarterVectors(
            [0, 1, 2, UInt8.max],
            printedAs: ["0", "1", "2", "255"],
            named: "UInt8"
        )
        expectQuarterVectors(
            [Int16.min, -1, 0, 1, Int16.max],
            printedAs: ["-32768", "-1", "0", "1", "32767"],
            named: "Int16"
        )
        expectQuarterVectors(
            Self.brains,
            printedAs: ["1.0", "2.5", "-0.0", "-3.5", "inf", "nan", "0.15625"],
            named: "BFloat16"
        )
    }

    @Test("An eighth vector prints its lanes")
    func eighthVectors() {
        expectEighthVectors(
            [0, 1, 2, UInt8.max],
            printedAs: ["0", "1", "2", "255"],
            named: "UInt8"
        )
        expectEighthVectors(
            [Int8.min, -1, 0, 1, Int8.max],
            printedAs: ["-128", "-1", "0", "1", "127"],
            named: "Int8"
        )
    }

    @Test("A mask and its halves print true and false for their lanes")
    func masks() {
        expectMasks(on: UInt8(1), off: 0, named: "UInt8")
        expectMasks(on: UInt16(1), off: 0, named: "UInt16")
        expectMasks(on: Int32(-1), off: 0, named: "Int32")
        expectMasks(on: UInt64(1), off: 0, named: "UInt64")
        expectMasks(on: Float(1), off: 0, named: "Float")
        expectMasks(on: Double(1), off: 0, named: "Double")
    }

    #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
    @Test("A float16 mask and its lower half print true and false for their lanes")
    func float16Masks() {
        typealias H = SIMD<Float16>

        let flags = pattern(count: H.laneCount)
        let printed = flags.map { "\($0)" }
        let mask = H.mask(rebinding: mask(of: flags, on: UInt16(1), off: 0))

        #expect(mask.description == described("SIMD<Float16>.Mask", printed))
        #expect(
            H.lowerHalf(mask).description
                == described("SIMD<Float16>.HalfMask", Array(printed.prefix(H.laneCount / 2)))
        )
    }
    #endif

    @Test("A bfloat16 mask and its lower half print true and false for their lanes")
    func bfloat16Masks() {
        typealias H = SIMD<BFloat16>

        let flags = pattern(count: H.laneCount)
        let printed = flags.map { "\($0)" }
        let mask = H.mask(rebinding: mask(of: flags, on: UInt16(1), off: 0))

        #expect(mask.description == described("SIMD<BFloat16>.Mask", printed))
        #expect(
            H.lowerHalf(mask).description
                == described("SIMD<BFloat16>.HalfMask", Array(printed.prefix(H.laneCount / 2)))
        )
    }

    @Test("A quarter mask prints true and false for its lanes")
    func quarterMasks() {
        let words = pattern(count: SIMD<UInt32>.laneCount)
        let quarterOfBytes = SIMD<UInt8>.quarterMask(
            narrowing: mask(of: words, on: UInt32(1), off: 0)
        )
        #expect(
            quarterOfBytes.description
                == described("SIMD<UInt8>.QuarterMask", words.map { "\($0)" })
        )

        let quads = pattern(count: SIMD<UInt64>.laneCount)
        let quarterOfWords = SIMD<UInt16>.quarterMask(
            narrowing: mask(of: quads, on: UInt64(1), off: 0)
        )
        #expect(
            quarterOfWords.description
                == described("SIMD<UInt16>.QuarterMask", quads.map { "\($0)" })
        )
    }

    @Test("An eighth mask prints true and false for its lanes")
    func eighthMasks() {
        let quads = pattern(count: SIMD<UInt64>.laneCount)
        let source = mask(of: quads, on: UInt64(1), off: 0)
        let printed = quads.map { "\($0)" }

        #expect(
            SIMD<UInt8>.eighthMask(narrowing: source).description
                == described("SIMD<UInt8>.EighthMask", printed)
        )
        #expect(
            SIMD<Int8>.eighthMask(narrowing: source).description
                == described("SIMD<Int8>.EighthMask", printed)
        )
    }

    @Test("A description is the same through generic code, String(describing:) and interpolation")
    func isTheSameThroughGenericCode() {
        typealias H = SIMD<Int32>

        let source = ContiguousArray((0..<H.laneCount).map { Int32($0) - 1 })
        let vector = H.load(from: source.span)
        let printed = source.map { "\($0)" }
        let flags = (0..<H.laneCount).map { $0 == 0 }

        expectSameDescription(vector, as: described("SIMD<Int32>", printed))
        expectSameDescription(
            H.lessThan(vector, H.zero()),
            as: described("SIMD<Int32>.Mask", flags.map { "\($0)" })
        )
        expectSameDescription(
            H.lowerHalf(vector),
            as: described("SIMD<Int32>.HalfVector", Array(printed.prefix(H.laneCount / 2)))
        )
    }
}
