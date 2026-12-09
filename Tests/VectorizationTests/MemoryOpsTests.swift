import CVectorizationOps
import Testing
import Vectorization

private func laneTypes() -> [any SIMDElement.Type] {
    var types: [any SIMDElement.Type] = [
        UInt8.self, UInt16.self, UInt32.self, UInt64.self, Int8.self, Int16.self, Int32.self,
        Int64.self, Float.self, Double.self, BFloat16.self,
    ]
    #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
    types.append(Float16.self)
    #endif
    return types
}

private func expectAlignment<Lane: SIMDElement>(_ type: Lane.Type) {
    typealias H = SIMD<Lane>

    #expect(H.alignment == H.laneCount * MemoryLayout<Lane>.stride, "\(H.self)")
}

private func expectIsAligned<Lane: SIMDElement>(_ type: Lane.Type) {
    typealias H = SIMD<Lane>

    let lanes = H.laneCount
    let memory = UnsafeMutableRawPointer.allocate(
        byteCount: 2 * H.alignment,
        alignment: H.alignment
    )
    defer { unsafe memory.deallocate() }
    let pointer = unsafe UnsafePointer(memory.bindMemory(to: Lane.self, capacity: 2 * lanes))

    #expect(unsafe H.isAligned(pointer), "\(H.self) at lane offset 0")
    for offset in 1..<lanes {
        #expect(unsafe !H.isAligned(pointer + offset), "\(H.self) at lane offset \(offset)")
    }
    #expect(unsafe H.isAligned(pointer + lanes), "\(H.self) at lane offset \(lanes)")

    for offset in 0...lanes {
        let buffer = unsafe UnsafeBufferPointer(start: pointer + offset, count: lanes)
        let isSpanAligned = unsafe H.isAligned(buffer.span)
        let isPointerAligned = unsafe H.isAligned(pointer + offset)

        #expect(isSpanAligned == isPointerAligned, "\(H.self) span at lane offset \(offset)")
    }

    let isEmptySpanAligned = H.isAligned(Span<Lane>())

    #expect(isEmptySpanAligned, "\(H.self) empty span")
}

private func expectLoadFirstOtherwise<Lane: SIMDElement & Equatable>(
    _ type: Lane.Type,
    counts: [Int],
    making make: (Int) -> Lane
) {
    typealias H = SIMD<Lane>

    let laneCount = H.laneCount
    let filler = (0..<laneCount).map { make(100 + $0) }
    let otherwise = load(filler)

    for count in counts + [laneCount - 1, laneCount, laneCount + 1] {
        let source = ContiguousArray((0..<count).map { make($0 % 100 + 1) })
        let expected = Array(source.prefix(laneCount)) + filler.dropFirst(count)
        let fromSpan = lanes(H.loadFirst(from: source.span, otherwise: otherwise))
        let fromPointer = lanes(
            source.withUnsafeBufferPointer {
                unsafe H.loadFirst(from: $0.baseAddress!, count: count, otherwise: otherwise)
            }
        )

        #expect(fromSpan == expected, "\(H.self) span of \(count) elements")
        #expect(fromPointer == expected, "\(H.self) pointer with count \(count)")
    }
}

private func expectHugeCounts<Lane: SIMDNumericElement & Equatable>(
    _ type: Lane.Type,
    making make: (Int) -> Lane
) {
    typealias H = SIMD<Lane>

    let laneCount = H.laneCount
    let source = ContiguousArray((0..<laneCount).map { make($0 + 1) })
    let otherwise = H.repeating(make(100))

    for count in hugeCounts(lanes: laneCount) {
        let mask = H.firstLanes(count: count)
        let loaded = lanes(
            source.withUnsafeBufferPointer {
                unsafe H.loadFirst(from: $0.baseAddress!, count: count)
            }
        )
        let loadedOtherwise = lanes(
            source.withUnsafeBufferPointer {
                unsafe H.loadFirst(from: $0.baseAddress!, count: count, otherwise: otherwise)
            }
        )

        #expect(H.allTrue(mask), "\(H.self) first lanes of \(count)")
        #expect(loaded == Array(source), "\(H.self) load of the first \(count) lanes")
        #expect(
            loadedOtherwise == Array(source),
            "\(H.self) load of the first \(count) lanes with otherwise"
        )
    }
}

private func expectHugeCountsOfGatherAndScatter<Lane: SIMDGatherableElement & Equatable>(
    _ type: Lane.Type,
    making make: (Int) -> Lane,
    indexing index: (Int) -> Lane.SignedLane
) {
    typealias H = SIMD<Lane>

    let laneCount = H.laneCount
    let source = ContiguousArray((0..<laneCount).map { make($0 + 1) })
    let indices = load((0..<laneCount).map(index))
    let otherwise = H.repeating(make(100))

    for count in hugeCounts(lanes: laneCount) {
        let gathered = lanes(
            source.withUnsafeBufferPointer {
                unsafe H.gather(from: $0.baseAddress!, indices: indices, count: count)
            }
        )
        let gatheredOtherwise = lanes(
            source.withUnsafeBufferPointer {
                unsafe H.gather(
                    from: $0.baseAddress!,
                    indices: indices,
                    count: count,
                    otherwise: otherwise
                )
            }
        )
        var scattered = ContiguousArray(repeating: make(0), count: laneCount)
        scattered.withUnsafeMutableBufferPointer {
            unsafe H.scatter(
                H.load(from: source.span),
                to: $0.baseAddress!,
                indices: indices,
                count: count
            )
        }

        #expect(gathered == Array(source), "\(H.self) gather of the first \(count) lanes")
        #expect(
            gatheredOtherwise == Array(source),
            "\(H.self) gather of the first \(count) lanes with otherwise"
        )
        #expect(Array(scattered) == Array(source), "\(H.self) scatter of the first \(count) lanes")
    }
}

private func expectHugeCountsOfSafeFillAndCopy<Lane: SIMDElement & Equatable>(
    _ type: Lane.Type,
    making make: (Int) -> Lane
) {
    typealias H = SIMD<Lane>

    let laneCount = H.laneCount
    let source = ContiguousArray((0..<laneCount).map { make($0 + 1) })
    let untouched = [Lane](repeating: make(0), count: 4)

    for count in hugeCounts(lanes: laneCount) {
        var filled = ContiguousArray([Lane](repeating: make(0), count: laneCount) + untouched)
        filled.withUnsafeMutableBufferPointer {
            unsafe H.storeRepeating(make(1), count: count, to: $0.baseAddress!)
        }
        var copied = ContiguousArray([Lane](repeating: make(0), count: laneCount) + untouched)
        copied.withUnsafeMutableBufferPointer { target in
            source.withUnsafeBufferPointer {
                unsafe H.copy(count: count, from: $0.baseAddress!, to: target.baseAddress!)
            }
        }

        #expect(
            Array(filled) == [Lane](repeating: make(1), count: laneCount) + untouched,
            "\(H.self) safe fill of \(count) elements"
        )
        #expect(
            Array(copied) == Array(source) + untouched,
            "\(H.self) safe copy of \(count) elements"
        )
    }
}

private func compressMasks(lanes: Int) -> [[Bool]] {
    [
        [Bool](repeating: false, count: lanes),
        [Bool](repeating: true, count: lanes),
        (0..<lanes).map { $0 % 2 == 0 },
        (0..<lanes).map { $0 % 2 == 1 },
        (0..<lanes).map { $0 % 3 == 0 },
        (0..<lanes).map { ($0 * 5 + 1) % 7 < 3 },
        (0..<lanes).map { $0 == 0 },
        (0..<lanes).map { $0 == lanes - 1 },
        (0..<lanes).map { $0 < lanes / 2 },
        (0..<lanes).map { $0 >= lanes / 2 },
    ]
}

private func expectCompressedPartitions<Lane: SIMDElement & Hashable>(
    _ type: Lane.Type,
    making make: (Int) -> Lane
) {
    typealias H = SIMD<Lane>

    guard H.compressedIsPartition else { return }

    let laneCount = H.laneCount
    let source = (0..<laneCount).map { make($0 + 1) }
    let vector = load(source)
    let sourceIndices = Dictionary(uniqueKeysWithValues: source.enumerated().map { ($1, $0) })

    func sortedIndices(of compressed: SIMD<Lane>, after count: Int) -> [Int] {
        lanes(compressed).dropFirst(count).map { sourceIndices[$0, default: -1] }.sorted()
    }

    for selected in compressMasks(lanes: laneCount) {
        var bits = ContiguousArray<UInt8>(repeating: 0, count: (laneCount + 7) / 8)
        for lane in selected.indices where selected[lane] {
            bits[lane / 8] |= 1 << UInt8(lane % 8)
        }
        let mask = H.loadMask(from: bits.span)
        let trueLanes = selected.indices.filter { selected[$0] }
        let falseLanes = selected.indices.filter { !selected[$0] }
        let description = "\(H.self) with the lanes \(trueLanes) selected"

        #expect(
            sortedIndices(of: H.compressed(vector, where: mask), after: trueLanes.count)
                == falseLanes,
            "compressed of \(description)"
        )
        #expect(
            sortedIndices(of: H.compressedNot(vector, where: mask), after: falseLanes.count)
                == trueLanes,
            "compressedNot of \(description)"
        )
        #expect(
            sortedIndices(of: H.compressed(vector, bits: bits.span), after: trueLanes.count)
                == falseLanes,
            "compressed by bits of \(description)"
        )
    }
}

@Suite("Memory ops")
struct MemoryOpsTests {
    typealias H = SIMD<Int32>

    var lanes: Int { H.laneCount }

    func stored(_ vector: H) -> [Int32] {
        storedLanes(count: lanes, filledWith: -1) { H.store(vector, to: &$0) }
    }

    @Test("The alignment of the aligned memory ops is the size of a vector of every lane type")
    func alignmentIsTheVectorSize() {
        for type in laneTypes() {
            expectAlignment(type)
        }
    }

    @Test("A pointer or a span is aligned exactly where it starts on a vector boundary")
    func isAlignedAtVectorBoundaries() {
        for type in laneTypes() {
            expectIsAligned(type)
        }
    }

    @Test("An aligned load from a span that is aligned returns the stored lanes")
    func alignedLoadFromAlignedSpan() {
        let memory = UnsafeMutableRawPointer.allocate(
            byteCount: 2 * H.alignment,
            alignment: H.alignment
        )
        defer { unsafe memory.deallocate() }
        let pointer = unsafe memory.bindMemory(to: Int32.self, capacity: 2 * lanes)
        let source = (0..<2 * lanes).map { Int32($0) }
        unsafe pointer.initialize(from: source, count: source.count)

        let alignedOffsets = (0...lanes).filter { offset in
            let buffer = unsafe UnsafeBufferPointer(start: pointer + offset, count: lanes)
            return unsafe H.isAligned(buffer.span)
        }

        #expect(alignedOffsets == [0, lanes])

        for offset in alignedOffsets {
            let buffer = unsafe UnsafeBufferPointer(start: pointer + offset, count: lanes)
            let loaded = unsafe H.loadAligned(from: buffer.span)

            #expect(stored(loaded) == Array(source[offset..<offset + lanes]))
        }
    }

    @Test("A masked load takes the lanes of the mask from memory and the others from otherwise")
    func maskedLoad() {
        let source = ContiguousArray((0..<lanes).map { Int32($0) + 1 })
        let mask = H.firstLanes(count: lanes - 1)
        let zeroed = stored(H.load(from: source.span, where: mask))
        let merged = stored(H.load(from: source.span, where: mask, otherwise: H.repeating(-5)))

        #expect(zeroed == (0..<lanes).map { $0 < lanes - 1 ? Int32($0) + 1 : 0 })
        #expect(merged == (0..<lanes).map { $0 < lanes - 1 ? Int32($0) + 1 : -5 })
    }

    @Test("A load with otherwise takes every lane from memory for any count of 8-bit lanes")
    func loadFirstOtherwiseOfByteLanes() {
        let counts = [15, 16, 17, 127, 128, 200, 255, 256, 300]

        expectLoadFirstOtherwise(UInt8.self, counts: counts) { UInt8(truncatingIfNeeded: $0) }
        expectLoadFirstOtherwise(Int8.self, counts: counts) { Int8(truncatingIfNeeded: $0) }
    }

    @Test("A load with otherwise takes every lane from memory for any count of 16-bit lanes")
    func loadFirstOtherwiseOfShortLanes() {
        let counts = [7, 8, 9, 32_767, 32_768, 40_000, 65_536, 70_000]

        expectLoadFirstOtherwise(UInt16.self, counts: counts) { UInt16(truncatingIfNeeded: $0) }
        expectLoadFirstOtherwise(Int16.self, counts: counts) { Int16(truncatingIfNeeded: $0) }
        expectLoadFirstOtherwise(BFloat16.self, counts: counts) { BFloat16(Float($0)) }
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        expectLoadFirstOtherwise(Float16.self, counts: counts) { Float16($0) }
        #endif
    }

    @Test("A mask and a load of the first lanes select every lane for a count of 2^32 or more")
    func firstLanesOfHugeCounts() {
        expectHugeCounts(UInt8.self) { UInt8(truncatingIfNeeded: $0) }
        expectHugeCounts(UInt16.self) { UInt16(truncatingIfNeeded: $0) }
        expectHugeCounts(UInt32.self) { UInt32(truncatingIfNeeded: $0) }
        expectHugeCounts(UInt64.self) { UInt64(truncatingIfNeeded: $0) }
    }

    @Test("A gather and a scatter of the first lanes use every lane for a count of 2^32 or more")
    func gatherAndScatterOfHugeCounts() {
        expectHugeCountsOfGatherAndScatter(
            UInt32.self,
            making: { UInt32(truncatingIfNeeded: $0) },
            indexing: { Int32(truncatingIfNeeded: $0) }
        )
        expectHugeCountsOfGatherAndScatter(
            UInt64.self,
            making: { UInt64(truncatingIfNeeded: $0) },
            indexing: { Int64(truncatingIfNeeded: $0) }
        )
    }

    @Test(
        "A safe fill and a safe copy of a count of 2^32 or more store a whole vector",
        .enabled(
            if: SIMDTargetSet.sveTargets.contains(SIMDTarget.target),
            "The elements past the first lanes may or may not be stored, depending on the target"
        )
    )
    func safeFillAndCopyOfHugeCounts() {
        expectHugeCountsOfSafeFillAndCopy(UInt8.self) { UInt8(truncatingIfNeeded: $0) }
        expectHugeCountsOfSafeFillAndCopy(UInt16.self) { UInt16(truncatingIfNeeded: $0) }
        expectHugeCountsOfSafeFillAndCopy(UInt32.self) { UInt32(truncatingIfNeeded: $0) }
        expectHugeCountsOfSafeFillAndCopy(UInt64.self) { UInt64(truncatingIfNeeded: $0) }
    }

    @Test("A blended store only writes the lanes of the mask")
    func blendedStore() {
        var output = ContiguousArray<Int32>(repeating: 7, count: lanes)
        var destination = output.mutableSpan
        H.store(H.iota(1), to: &destination, where: H.firstLanes(count: 2))

        #expect(Array(output) == (0..<lanes).map { $0 < 2 ? Int32($0) + 1 : 7 })
    }

    @Test("A gather and a scatter go through the indices")
    func gatherAndScatter() {
        let source = ContiguousArray((0..<lanes).map { Int32($0) * 10 })
        let reversed = H.subtracting(H.repeating(Int32(lanes - 1)), H.iota(0))
        let gathered = H.gather(from: source.span, indices: reversed)

        #expect(stored(gathered) == source.reversed())

        var output = ContiguousArray<Int32>(repeating: -1, count: lanes)
        var destination = output.mutableSpan
        H.scatter(gathered, to: &destination, indices: reversed)

        #expect(output == source)
    }

    @Test("A gather and a scatter reach the last lane of the span by index and by byte offset")
    func gatherAndScatterReachLastLane() {
        let source = ContiguousArray((0..<lanes).map { Int32($0) * 10 })
        let last = Int32(lanes - 1)
        let byIndex = H.gather(from: source.span, indices: H.repeating(last))
        let byOffset = H.gather(from: source.span, byteOffsets: H.repeating(last * 4))

        #expect(stored(byIndex) == [Int32](repeating: last * 10, count: lanes))
        #expect(stored(byOffset) == [Int32](repeating: last * 10, count: lanes))

        var output = ContiguousArray<Int32>(repeating: -1, count: lanes)
        var destination = output.mutableSpan
        H.scatter(H.repeating(5), to: &destination, indices: H.repeating(last))

        #expect(Array(output) == (0..<lanes).map { $0 == lanes - 1 ? 5 : -1 })
    }

    @Test("The index limit of a gather counts the indices or byte offsets that select a lane")
    func gatherIndexLimit() {
        let limits32 = [
            (0, 1), (4, 1), (Int.max, 1), (0, 4), (1, 4), (4, 4), (1 << 29, 4), ((1 << 29) + 1, 4),
            (Int.max, 4),
        ].map { UInt64(UInt(bitPattern: SIMD<Int32>.indexLimit(count: $0.0, stride: $0.1))) }
        let limits64 = [(0, 1), (4, 1), (Int.max, 1), (4, 8), ((1 << 28) + 1, 8), (1 << 29, 8)]
            .map { UInt64(UInt(bitPattern: SIMD<Int64>.indexLimit(count: $0.0, stride: $0.1))) }

        let expected32: [UInt64] = [
            0, 4, Swift.min(UInt64(Int.max), 1 << 31), 0, 1, 13, (1 << 31) - 3, 1 << 31, 1 << 31,
        ]
        let expected64: [UInt64] = [0, 4, UInt64(Int.max), 25, (1 << 31) + 1, (1 << 32) - 7]

        #expect(limits32 == expected32)
        #expect(limits64 == expected64)
    }

    @Test("A masked gather leaves out the lanes of a mask that select nothing in the span")
    func maskedGather() {
        let source = ContiguousArray<Int32>(repeating: 3, count: lanes)
        let indices = H.iota(0)
        let outOfRange = H.adding(indices, H.repeating(Int32(lanes)))
        let mask = H.firstLanes(count: 0)
        let gathered = H.gather(
            from: source.span,
            indices: outOfRange,
            where: mask,
            otherwise: H.repeating(9)
        )

        #expect(stored(gathered) == [Int32](repeating: 9, count: lanes))
    }

    @Test(
        "The index checks of masked gathers and scatters reject an index outside the span in a used lane"
    )
    func maskedIndexChecksOfNonCanonicalMasks() {
        typealias U = SIMD<UInt32>
        typealias D = SIMD<Double>
        let scattersBySignBit = SIMDTargetSet.avx3Targets.contains(SIMDTarget.target)
        let gathersBySignBit = scattersBySignBit || SIMDTarget.target == .avx2
        let indices32 = SIMD<Int32>.load(
            from: ContiguousArray((0..<U.laneCount).map { $0 == U.laneCount - 1 ? 64 : 0 }).span
        )
        let indices64 = SIMD<Int64>.load(
            from: ContiguousArray((0..<D.laneCount).map { $0 == D.laneCount - 1 ? 64 : 0 }).span
        )

        for bits: UInt64 in [0, 1, 0x7FFF_FFFF, 0x8000_0000, 0x8000_0000_0000_0000, ~0] {
            let low = UInt32(truncatingIfNeeded: bits)
            let lanes32 = ContiguousArray((0..<U.laneCount).map { $0 < U.laneCount - 1 ? ~0 : low })
            let lanes64 = ContiguousArray(
                (0..<D.laneCount).map { Double(bitPattern: $0 == D.laneCount - 1 ? bits : ~0) }
            )
            let mask32 = U.mask(from: U.load(from: lanes32.span))
            let mask64 = D.mask(from: D.load(from: lanes64.span))
            let lane32 = U.lane(U.vector(from: mask32), at: U.laneCount - 1)
            let lane64 = D.lane(D.vector(from: mask64), at: D.laneCount - 1).bitPattern
            let isUsed32 = { (bySignBit: Bool) in bySignBit ? lane32 >> 31 != 0 : lane32 != 0 }
            let isUsed64 = { (bySignBit: Bool) in bySignBit ? lane64 >> 63 != 0 : lane64 != 0 }

            #expect(
                cvectorization_ops_gather_indices_within_where_u32(indices32.raw, 65, mask32.raw)
            )
            #expect(cvectorization_ops_indices_within_where_u32(indices32.raw, 65, mask32.raw))
            #expect(
                cvectorization_ops_gather_indices_within_where_f64(indices64.raw, 65, mask64.raw)
            )
            #expect(cvectorization_ops_indices_within_where_f64(indices64.raw, 65, mask64.raw))
            #expect(
                cvectorization_ops_gather_indices_within_where_u32(indices32.raw, 64, mask32.raw)
                    == !isUsed32(gathersBySignBit)
            )
            #expect(
                cvectorization_ops_indices_within_where_u32(indices32.raw, 64, mask32.raw)
                    == !isUsed32(scattersBySignBit)
            )
            #expect(
                cvectorization_ops_gather_indices_within_where_f64(indices64.raw, 64, mask64.raw)
                    == !isUsed64(gathersBySignBit)
            )
            #expect(
                cvectorization_ops_indices_within_where_f64(indices64.raw, 64, mask64.raw)
                    == !isUsed64(scattersBySignBit)
            )
        }
    }

    @Test("A compress store writes the lanes of the mask, from the start")
    func compressStore() {
        let mask = H.firstLanes(count: lanes - 1)
        var output = ContiguousArray<Int32>(repeating: -1, count: lanes)
        var destination = output.mutableSpan
        let count = H.storeCompressedBlended(H.iota(1), where: mask, to: &destination)

        #expect(count == lanes - 1)
        #expect(Array(output) == (0..<lanes).map { $0 < lanes - 1 ? Int32($0) + 1 : -1 })
    }

    @Test("A compress is a partition where compressedIsPartition is true")
    func compressedPartitions() {
        expectCompressedPartitions(UInt8.self) { UInt8(truncatingIfNeeded: $0) }
        expectCompressedPartitions(UInt16.self) { UInt16(truncatingIfNeeded: $0) }
        expectCompressedPartitions(UInt32.self) { UInt32(truncatingIfNeeded: $0) }
        expectCompressedPartitions(UInt64.self) { UInt64(truncatingIfNeeded: $0) }
        expectCompressedPartitions(Int8.self) { Int8(truncatingIfNeeded: $0) }
        expectCompressedPartitions(Int16.self) { Int16(truncatingIfNeeded: $0) }
        expectCompressedPartitions(Int32.self) { Int32(truncatingIfNeeded: $0) }
        expectCompressedPartitions(Int64.self) { Int64(truncatingIfNeeded: $0) }
        expectCompressedPartitions(Float.self) { Float($0) }
        expectCompressedPartitions(Double.self) { Double($0) }
        expectCompressedPartitions(BFloat16.self) { BFloat16(Float($0)) }
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        expectCompressedPartitions(Float16.self) { Float16($0) }
        #endif
    }

    @Test("A safe fill and a safe copy stop at the end of the shortest span")
    func safeFillAndCopy() {
        var filled = ContiguousArray<Int32>(repeating: 0, count: 2)
        var destination = filled.mutableSpan
        H.storeRepeating(4, to: &destination)

        #expect(Array(filled) == [4, 4])

        let source = ContiguousArray((0..<lanes).map { Int32($0) + 1 })
        var copied = ContiguousArray<Int32>(repeating: 0, count: 2)
        var copy = copied.mutableSpan
        H.copy(from: source.span, to: &copy)

        #expect(Array(copied) == [1, 2])
    }

    @Test("A truncating store keeps the low bits of the lanes")
    func truncatingStore() {
        var output = ContiguousArray<UInt8>(repeating: 0, count: SIMD<UInt32>.laneCount)
        var destination = output.mutableSpan
        SIMD<UInt32>.storeTruncating(SIMD<UInt32>.repeating(0x1234_56AB), to: &destination)

        #expect(Array(output) == [UInt8](repeating: 0xAB, count: SIMD<UInt32>.laneCount))
    }

    @Test("Indices loaded from memory select lanes")
    func loadedIndices() {
        let reversed = ContiguousArray((0..<lanes).map { Int32(lanes - 1 - $0) })
        let source = ContiguousArray((0..<lanes).map { Int32($0) + 100 })
        let loaded = H.loadIndices(from: reversed.span)
        let permuted = H.tableLookupLanes(H.load(from: source.span), at: loaded)

        #expect(stored(permuted) == source.reversed())
    }
}
