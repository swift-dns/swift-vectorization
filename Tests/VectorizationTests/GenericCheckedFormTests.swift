import Testing
import Vectorization

private func inputLanes<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    count: Int
) -> ContiguousArray<Lane> {
    let pattern = lanes(SIMD<Lane>.iota(1))
    return ContiguousArray((0..<count).map { pattern[$0 % pattern.count] })
}

private func lanesPerBlock<Lane: SIMDElement>(_ type: Lane.Type) -> Int {
    SIMD<Lane>.laneCount / SIMD<Lane>.blockCount
}

private func withAlignedLanes<Lane: SIMDNumericElement & Numeric, Result>(
    _ type: Lane.Type,
    count: Int,
    _ body: (Span<Lane>) -> Result
) -> Result {
    let byteCount = SIMD<Lane>.laneCount * MemoryLayout<Lane>.stride
    let table =
        unsafe UnsafeMutableRawBufferPointer
        .allocate(byteCount: count * MemoryLayout<Lane>.stride, alignment: byteCount)
        .initializeMemory(as: Lane.self, fromContentsOf: inputLanes(type, count: count))
    defer { unsafe table.deallocate() }
    return body(unsafe table.span)
}

private func clampingInputs<Source: SIMDElement & FixedWidthInteger>(
    _ type: Source.Type
) -> (SIMD<Source>, SIMD<Source>) {
    func input(seed: UInt64) -> SIMD<Source> {
        let values = ContiguousArray(
            (0..<SIMD<Source>.laneCount).map {
                Source(truncatingIfNeeded: (UInt64($0) &+ seed) &* 0x9E37_79B9_7F4A_7C15)
            }
        )
        return SIMD<Source>.load(from: values.span)
    }

    return (input(seed: 0), input(seed: 1_000))
}

private func genericLoad<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    count: Int
) -> [Lane] {
    let input = inputLanes(type, count: count)
    return lanes(SIMD<Lane>.load(from: input.span))
}

private func expectLoadMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (Span<Lane>) -> SIMD<Lane>
) {
    typealias H = SIMD<Lane>

    for count in [H.laneCount, H.laneCount * 2] {
        let input = inputLanes(type, count: count)

        #expect(
            genericLoad(type, count: count) == lanes(concrete(input.span)),
            "\(H.self) of \(count) lanes"
        )
    }
}

private func genericLoadRepeatingBlock<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    count: Int
) -> [Lane] {
    let input = inputLanes(type, count: count)
    return lanes(SIMD<Lane>.loadRepeatingBlock(from: input.span))
}

private func expectLoadRepeatingBlockMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (Span<Lane>) -> SIMD<Lane>
) {
    typealias H = SIMD<Lane>

    for count in [lanesPerBlock(type), H.laneCount] {
        let input = inputLanes(type, count: count)

        #expect(
            genericLoadRepeatingBlock(type, count: count) == lanes(concrete(input.span)),
            "\(H.self) of \(count) lanes"
        )
    }
}

private func genericLoadAligned<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    droppingFirst offset: Int
) -> [Lane] {
    withAlignedLanes(type, count: SIMD<Lane>.laneCount * 2) { span in
        lanes(SIMD<Lane>.loadAligned(from: span.extracting(droppingFirst: offset)))
    }
}

private func expectLoadAlignedMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (Span<Lane>) -> SIMD<Lane>
) {
    typealias H = SIMD<Lane>

    for offset in [0, H.laneCount] {
        let want = withAlignedLanes(type, count: H.laneCount * 2) { span in
            lanes(concrete(span.extracting(droppingFirst: offset)))
        }

        #expect(
            genericLoadAligned(type, droppingFirst: offset) == want,
            "\(H.self) after dropping \(offset) lanes"
        )
    }
}

private func genericStore<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    count: Int
) -> [Lane] {
    storedLanes(count: count, filledWith: 0) { SIMD<Lane>.store(SIMD<Lane>.iota(1), to: &$0) }
}

private func expectStoreMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (SIMD<Lane>, inout MutableSpan<Lane>) -> Void
) {
    typealias H = SIMD<Lane>

    for count in [H.laneCount, H.laneCount * 2] {
        let want = storedLanes(count: count, filledWith: 0) { concrete(H.iota(1), &$0) }

        #expect(genericStore(type, count: count) == want, "\(H.self) to \(count) lanes")
    }
}

private func genericAppend<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    capacity: Int
) -> [Lane] {
    let output = ContiguousArray<Lane>(capacity: capacity) {
        SIMD<Lane>.append(SIMD<Lane>.iota(1), to: &$0)
    }
    return Array(output)
}

private func expectAppendMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (SIMD<Lane>, inout OutputSpan<Lane>) -> Void
) {
    typealias H = SIMD<Lane>

    for capacity in [H.laneCount, H.laneCount * 2] {
        let want = ContiguousArray<Lane>(capacity: capacity) { concrete(H.iota(1), &$0) }

        #expect(
            genericAppend(type, capacity: capacity) == Array(want),
            "\(H.self) to a capacity of \(capacity) lanes"
        )
    }
}

private func genericSlideUpLanes<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    by amount: Int
) -> [Lane] {
    lanes(SIMD<Lane>.slideUpLanes(SIMD<Lane>.iota(1), by: amount))
}

private func expectSlideUpLanesMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (SIMD<Lane>, Int) -> SIMD<Lane>
) {
    typealias H = SIMD<Lane>

    for amount in [0, H.laneCount - 1] {
        #expect(
            genericSlideUpLanes(type, by: amount) == lanes(concrete(H.iota(1), amount)),
            "\(H.self) by \(amount)"
        )
    }
}

private func genericLane<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    at index: Int
) -> Lane {
    SIMD<Lane>.lane(SIMD<Lane>.iota(1), at: index)
}

private func expectLaneMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (SIMD<Lane>, Int) -> Lane
) {
    typealias H = SIMD<Lane>

    for index in [0, H.laneCount - 1] {
        #expect(
            genericLane(type, at: index) == concrete(H.iota(1), index),
            "\(H.self) at \(index)"
        )
    }
}

private func genericGet2<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    at index: Int
) -> [Lane] {
    typealias H = SIMD<Lane>

    return lanes(H.get2((H.iota(1), H.iota(2)), at: index))
}

private func expectGet2MatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: ((SIMD<Lane>, SIMD<Lane>), Int) -> SIMD<Lane>
) {
    typealias H = SIMD<Lane>

    for index in [0, 1] {
        #expect(
            genericGet2(type, at: index) == lanes(concrete((H.iota(1), H.iota(2)), index)),
            "\(H.self) at \(index)"
        )
    }
}

private func genericShiftedLeftBytes<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    by bytes: Int
) -> [Lane] {
    lanes(SIMD<Lane>.shiftedLeftBytes(SIMD<Lane>.iota(1), by: bytes))
}

private func expectShiftedLeftBytesMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (SIMD<Lane>, Int) -> SIMD<Lane>
) {
    typealias H = SIMD<Lane>

    for bytes in [0, 16] {
        #expect(
            genericShiftedLeftBytes(type, by: bytes) == lanes(concrete(H.iota(1), bytes)),
            "\(H.self) by \(bytes)"
        )
    }
}

private func genericBroadcastingInBlocks<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    lane: Int
) -> [Lane] {
    lanes(SIMD<Lane>.broadcastingInBlocks(SIMD<Lane>.iota(1), lane: lane))
}

private func expectBroadcastingInBlocksMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (SIMD<Lane>, Int) -> SIMD<Lane>
) {
    typealias H = SIMD<Lane>

    for lane in [0, lanesPerBlock(type) - 1] {
        #expect(
            genericBroadcastingInBlocks(type, lane: lane) == lanes(concrete(H.iota(1), lane)),
            "\(H.self) of lane \(lane)"
        )
    }
}

private func genericShiftedRightLanes<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    by amount: Int
) -> [Lane] {
    lanes(SIMD<Lane>.shiftedRightLanes(SIMD<Lane>.iota(1), by: amount))
}

private func expectShiftedRightLanesMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (SIMD<Lane>, Int) -> SIMD<Lane>
) {
    typealias H = SIMD<Lane>

    for amount in [0, lanesPerBlock(type)] {
        #expect(
            genericShiftedRightLanes(type, by: amount) == lanes(concrete(H.iota(1), amount)),
            "\(H.self) by \(amount)"
        )
    }
}

private func genericBroadcasting<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    lane: Int
) -> [Lane] {
    lanes(SIMD<Lane>.broadcasting(SIMD<Lane>.iota(1), lane: lane))
}

private func expectBroadcastingMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (SIMD<Lane>, Int) -> SIMD<Lane>
) {
    typealias H = SIMD<Lane>

    for lane in [0, H.laneCount - 1] {
        #expect(
            genericBroadcasting(type, lane: lane) == lanes(concrete(H.iota(1), lane)),
            "\(H.self) of lane \(lane)"
        )
    }
}

private func genericSlideUpBlocks<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    by blocks: Int
) -> [Lane] {
    lanes(SIMD<Lane>.slideUpBlocks(SIMD<Lane>.iota(1), by: blocks))
}

private func expectSlideUpBlocksMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (SIMD<Lane>, Int) -> SIMD<Lane>
) {
    typealias H = SIMD<Lane>

    for blocks in [0, H.blockCount - 1] {
        #expect(
            genericSlideUpBlocks(type, by: blocks) == lanes(concrete(H.iota(1), blocks)),
            "\(H.self) by \(blocks)"
        )
    }
}

private func genericClampingToSigned<
    Lane: SIMDElement,
    Source: SIMDWideIntegerElement & FixedWidthInteger
>(
    _ type: Lane.Type,
    from source: Source.Type,
    shiftedRightBy bits: Int
) -> [Lane] where Source.NarrowLane.SignedLane == Lane {
    let (a, b) = clampingInputs(source)
    return lanes(SIMD<Lane>.vector(clamping: a, b, shiftedRightBy: bits))
}

private func expectClampingToSignedMatchesConcrete<
    Lane: SIMDElement & Equatable,
    Source: SIMDWideIntegerElement & FixedWidthInteger
>(
    _ type: Lane.Type,
    from source: Source.Type,
    _ concrete: (SIMD<Source>, SIMD<Source>, Int) -> SIMD<Lane>
) where Source.NarrowLane.SignedLane == Lane {
    let (a, b) = clampingInputs(source)

    for bits in [0, Source.bitWidth - 1] {
        #expect(
            genericClampingToSigned(type, from: source, shiftedRightBy: bits)
                == lanes(concrete(a, b, bits)),
            "\(Source.self) to \(Lane.self) by \(bits)"
        )
    }
}

private func genericClampingToUnsigned<
    Lane: SIMDElement,
    Source: SIMDWideIntegerElement & FixedWidthInteger
>(
    _ type: Lane.Type,
    from source: Source.Type,
    shiftedRightBy bits: Int
) -> [Lane] where Source.NarrowLane.UnsignedLane == Lane {
    let (a, b) = clampingInputs(source)
    return lanes(SIMD<Lane>.vector(clamping: a, b, shiftedRightBy: bits))
}

private func expectClampingToUnsignedMatchesConcrete<
    Lane: SIMDElement & Equatable,
    Source: SIMDWideIntegerElement & FixedWidthInteger
>(
    _ type: Lane.Type,
    from source: Source.Type,
    _ concrete: (SIMD<Source>, SIMD<Source>, Int) -> SIMD<Lane>
) where Source.NarrowLane.UnsignedLane == Lane {
    let (a, b) = clampingInputs(source)

    for bits in [0, Source.bitWidth - 1] {
        #expect(
            genericClampingToUnsigned(type, from: source, shiftedRightBy: bits)
                == lanes(concrete(a, b, bits)),
            "\(Source.self) to \(Lane.self) by \(bits)"
        )
    }
}

private func genericShuffledPer4Lanes<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ i3: Int,
    _ i2: Int,
    _ i1: Int,
    _ i0: Int
) -> [Lane] {
    lanes(SIMD<Lane>.shuffledPer4Lanes(SIMD<Lane>.iota(1), i3, i2, i1, i0))
}

private func expectShuffledPer4LanesMatchesConcrete<Lane: SIMDNumericElement & Numeric>(
    _ type: Lane.Type,
    _ concrete: (SIMD<Lane>, Int, Int, Int, Int) -> SIMD<Lane>
) {
    typealias H = SIMD<Lane>

    let shuffles = [
        (0, 0, 0, 0), (3, 3, 3, 3), (3, 2, 1, 0), (0, 1, 2, 3), (1, 0, 3, 2), (2, 3, 0, 1),
    ]
    for (i3, i2, i1, i0) in shuffles {
        #expect(
            genericShuffledPer4Lanes(type, i3, i2, i1, i0)
                == lanes(concrete(H.iota(1), i3, i2, i1, i0)),
            "\(H.self) shuffled by \(i3), \(i2), \(i1), \(i0)"
        )
    }
}

@Suite("Generic checked forms")
struct GenericCheckedFormTests {
    @Test("Generic loads from a span of a vector or more lanes match the concrete ones")
    func loadMatchesConcrete() {
        expectLoadMatchesConcrete(UInt8.self) { SIMD<UInt8>.load(from: $0) }
        expectLoadMatchesConcrete(UInt16.self) { SIMD<UInt16>.load(from: $0) }
        expectLoadMatchesConcrete(UInt32.self) { SIMD<UInt32>.load(from: $0) }
        expectLoadMatchesConcrete(UInt64.self) { SIMD<UInt64>.load(from: $0) }
        expectLoadMatchesConcrete(Float.self) { SIMD<Float>.load(from: $0) }
        expectLoadMatchesConcrete(Double.self) { SIMD<Double>.load(from: $0) }
    }

    @Test("Generic block loads from a span of a block or more lanes match the concrete ones")
    func loadRepeatingBlockMatchesConcrete() {
        expectLoadRepeatingBlockMatchesConcrete(UInt8.self) {
            SIMD<UInt8>.loadRepeatingBlock(from: $0)
        }
        expectLoadRepeatingBlockMatchesConcrete(UInt16.self) {
            SIMD<UInt16>.loadRepeatingBlock(from: $0)
        }
        expectLoadRepeatingBlockMatchesConcrete(UInt32.self) {
            SIMD<UInt32>.loadRepeatingBlock(from: $0)
        }
        expectLoadRepeatingBlockMatchesConcrete(UInt64.self) {
            SIMD<UInt64>.loadRepeatingBlock(from: $0)
        }
        expectLoadRepeatingBlockMatchesConcrete(Float.self) {
            SIMD<Float>.loadRepeatingBlock(from: $0)
        }
        expectLoadRepeatingBlockMatchesConcrete(Double.self) {
            SIMD<Double>.loadRepeatingBlock(from: $0)
        }
    }

    @Test("Generic aligned loads from aligned spans match the concrete ones")
    func loadAlignedMatchesConcrete() {
        expectLoadAlignedMatchesConcrete(UInt8.self) { SIMD<UInt8>.loadAligned(from: $0) }
        expectLoadAlignedMatchesConcrete(UInt16.self) { SIMD<UInt16>.loadAligned(from: $0) }
        expectLoadAlignedMatchesConcrete(UInt32.self) { SIMD<UInt32>.loadAligned(from: $0) }
        expectLoadAlignedMatchesConcrete(UInt64.self) { SIMD<UInt64>.loadAligned(from: $0) }
        expectLoadAlignedMatchesConcrete(Float.self) { SIMD<Float>.loadAligned(from: $0) }
        expectLoadAlignedMatchesConcrete(Double.self) { SIMD<Double>.loadAligned(from: $0) }
    }

    @Test("Generic stores to a mutable span of a vector or more lanes match the concrete ones")
    func storeMatchesConcrete() {
        expectStoreMatchesConcrete(UInt8.self) { SIMD<UInt8>.store($0, to: &$1) }
        expectStoreMatchesConcrete(UInt16.self) { SIMD<UInt16>.store($0, to: &$1) }
        expectStoreMatchesConcrete(UInt32.self) { SIMD<UInt32>.store($0, to: &$1) }
        expectStoreMatchesConcrete(UInt64.self) { SIMD<UInt64>.store($0, to: &$1) }
        expectStoreMatchesConcrete(Float.self) { SIMD<Float>.store($0, to: &$1) }
        expectStoreMatchesConcrete(Double.self) { SIMD<Double>.store($0, to: &$1) }
    }

    @Test("Generic appends to an output span with room for a vector match the concrete ones")
    func appendMatchesConcrete() {
        expectAppendMatchesConcrete(UInt8.self) { SIMD<UInt8>.append($0, to: &$1) }
        expectAppendMatchesConcrete(UInt16.self) { SIMD<UInt16>.append($0, to: &$1) }
        expectAppendMatchesConcrete(UInt32.self) { SIMD<UInt32>.append($0, to: &$1) }
        expectAppendMatchesConcrete(UInt64.self) { SIMD<UInt64>.append($0, to: &$1) }
        expectAppendMatchesConcrete(Float.self) { SIMD<Float>.append($0, to: &$1) }
        expectAppendMatchesConcrete(Double.self) { SIMD<Double>.append($0, to: &$1) }
    }

    @Test("Generic lane slides by 0 and by all lanes but one match the concrete ones")
    func slideUpLanesMatchesConcrete() {
        expectSlideUpLanesMatchesConcrete(UInt8.self) { SIMD<UInt8>.slideUpLanes($0, by: $1) }
        expectSlideUpLanesMatchesConcrete(UInt16.self) { SIMD<UInt16>.slideUpLanes($0, by: $1) }
        expectSlideUpLanesMatchesConcrete(UInt32.self) { SIMD<UInt32>.slideUpLanes($0, by: $1) }
        expectSlideUpLanesMatchesConcrete(UInt64.self) { SIMD<UInt64>.slideUpLanes($0, by: $1) }
        expectSlideUpLanesMatchesConcrete(Float.self) { SIMD<Float>.slideUpLanes($0, by: $1) }
        expectSlideUpLanesMatchesConcrete(Double.self) { SIMD<Double>.slideUpLanes($0, by: $1) }
    }

    @Test("Generic lane reads of the first and the last lane match the concrete ones")
    func laneMatchesConcrete() {
        expectLaneMatchesConcrete(UInt8.self) { SIMD<UInt8>.lane($0, at: $1) }
        expectLaneMatchesConcrete(UInt16.self) { SIMD<UInt16>.lane($0, at: $1) }
        expectLaneMatchesConcrete(UInt32.self) { SIMD<UInt32>.lane($0, at: $1) }
        expectLaneMatchesConcrete(UInt64.self) { SIMD<UInt64>.lane($0, at: $1) }
        expectLaneMatchesConcrete(Float.self) { SIMD<Float>.lane($0, at: $1) }
        expectLaneMatchesConcrete(Double.self) { SIMD<Double>.lane($0, at: $1) }
    }

    @Test("Generic tuple reads of the first and the last element match the concrete ones")
    func get2MatchesConcrete() {
        expectGet2MatchesConcrete(UInt8.self) { SIMD<UInt8>.get2($0, at: $1) }
        expectGet2MatchesConcrete(UInt16.self) { SIMD<UInt16>.get2($0, at: $1) }
        expectGet2MatchesConcrete(UInt32.self) { SIMD<UInt32>.get2($0, at: $1) }
        expectGet2MatchesConcrete(UInt64.self) { SIMD<UInt64>.get2($0, at: $1) }
        expectGet2MatchesConcrete(Float.self) { SIMD<Float>.get2($0, at: $1) }
        expectGet2MatchesConcrete(Double.self) { SIMD<Double>.get2($0, at: $1) }
    }

    @Test("Generic byte shifts by 0 and by a whole block match the concrete ones")
    func shiftedLeftBytesMatchesConcrete() {
        expectShiftedLeftBytesMatchesConcrete(UInt8.self) {
            SIMD<UInt8>.shiftedLeftBytes($0, by: $1)
        }
        expectShiftedLeftBytesMatchesConcrete(UInt16.self) {
            SIMD<UInt16>.shiftedLeftBytes($0, by: $1)
        }
        expectShiftedLeftBytesMatchesConcrete(UInt32.self) {
            SIMD<UInt32>.shiftedLeftBytes($0, by: $1)
        }
        expectShiftedLeftBytesMatchesConcrete(UInt64.self) {
            SIMD<UInt64>.shiftedLeftBytes($0, by: $1)
        }
        expectShiftedLeftBytesMatchesConcrete(Float.self) {
            SIMD<Float>.shiftedLeftBytes($0, by: $1)
        }
        expectShiftedLeftBytesMatchesConcrete(Double.self) {
            SIMD<Double>.shiftedLeftBytes($0, by: $1)
        }
    }

    @Test("Generic block broadcasts of the first and last lane of a block match the concrete ones")
    func broadcastingInBlocksMatchesConcrete() {
        expectBroadcastingInBlocksMatchesConcrete(UInt8.self) {
            SIMD<UInt8>.broadcastingInBlocks($0, lane: $1)
        }
        expectBroadcastingInBlocksMatchesConcrete(UInt16.self) {
            SIMD<UInt16>.broadcastingInBlocks($0, lane: $1)
        }
        expectBroadcastingInBlocksMatchesConcrete(UInt32.self) {
            SIMD<UInt32>.broadcastingInBlocks($0, lane: $1)
        }
        expectBroadcastingInBlocksMatchesConcrete(UInt64.self) {
            SIMD<UInt64>.broadcastingInBlocks($0, lane: $1)
        }
        expectBroadcastingInBlocksMatchesConcrete(Float.self) {
            SIMD<Float>.broadcastingInBlocks($0, lane: $1)
        }
        expectBroadcastingInBlocksMatchesConcrete(Double.self) {
            SIMD<Double>.broadcastingInBlocks($0, lane: $1)
        }
    }

    @Test("Generic lane shifts by 0 and by all lanes of a block match the concrete ones")
    func shiftedRightLanesMatchesConcrete() {
        expectShiftedRightLanesMatchesConcrete(UInt8.self) {
            SIMD<UInt8>.shiftedRightLanes($0, by: $1)
        }
        expectShiftedRightLanesMatchesConcrete(UInt16.self) {
            SIMD<UInt16>.shiftedRightLanes($0, by: $1)
        }
        expectShiftedRightLanesMatchesConcrete(UInt32.self) {
            SIMD<UInt32>.shiftedRightLanes($0, by: $1)
        }
        expectShiftedRightLanesMatchesConcrete(UInt64.self) {
            SIMD<UInt64>.shiftedRightLanes($0, by: $1)
        }
        expectShiftedRightLanesMatchesConcrete(Float.self) {
            SIMD<Float>.shiftedRightLanes($0, by: $1)
        }
        expectShiftedRightLanesMatchesConcrete(Double.self) {
            SIMD<Double>.shiftedRightLanes($0, by: $1)
        }
    }

    @Test("Generic broadcasts of the first and the last lane match the concrete ones")
    func broadcastingMatchesConcrete() {
        expectBroadcastingMatchesConcrete(UInt8.self) { SIMD<UInt8>.broadcasting($0, lane: $1) }
        expectBroadcastingMatchesConcrete(UInt16.self) { SIMD<UInt16>.broadcasting($0, lane: $1) }
        expectBroadcastingMatchesConcrete(UInt32.self) { SIMD<UInt32>.broadcasting($0, lane: $1) }
        expectBroadcastingMatchesConcrete(UInt64.self) { SIMD<UInt64>.broadcasting($0, lane: $1) }
        expectBroadcastingMatchesConcrete(Float.self) { SIMD<Float>.broadcasting($0, lane: $1) }
        expectBroadcastingMatchesConcrete(Double.self) { SIMD<Double>.broadcasting($0, lane: $1) }
    }

    @Test("Generic block slides by 0 and by all but one block match the concrete ones")
    func slideUpBlocksMatchesConcrete() {
        expectSlideUpBlocksMatchesConcrete(UInt8.self) { SIMD<UInt8>.slideUpBlocks($0, by: $1) }
        expectSlideUpBlocksMatchesConcrete(UInt16.self) { SIMD<UInt16>.slideUpBlocks($0, by: $1) }
        expectSlideUpBlocksMatchesConcrete(UInt32.self) { SIMD<UInt32>.slideUpBlocks($0, by: $1) }
        expectSlideUpBlocksMatchesConcrete(UInt64.self) { SIMD<UInt64>.slideUpBlocks($0, by: $1) }
        expectSlideUpBlocksMatchesConcrete(Float.self) { SIMD<Float>.slideUpBlocks($0, by: $1) }
        expectSlideUpBlocksMatchesConcrete(Double.self) { SIMD<Double>.slideUpBlocks($0, by: $1) }
    }

    @Test("Generic clamping demotions shift by 0 and by all but one bit like the concrete ones")
    func clampingMatchesConcrete() {
        expectClampingToSignedMatchesConcrete(Int8.self, from: Int16.self) {
            SIMD<Int8>.vector(clamping: $0, $1, shiftedRightBy: $2)
        }
        expectClampingToSignedMatchesConcrete(Int16.self, from: Int32.self) {
            SIMD<Int16>.vector(clamping: $0, $1, shiftedRightBy: $2)
        }
        expectClampingToSignedMatchesConcrete(Int32.self, from: Int64.self) {
            SIMD<Int32>.vector(clamping: $0, $1, shiftedRightBy: $2)
        }
        expectClampingToSignedMatchesConcrete(Int8.self, from: UInt16.self) {
            SIMD<Int8>.vector(clamping: $0, $1, shiftedRightBy: $2)
        }
        expectClampingToUnsignedMatchesConcrete(UInt8.self, from: Int16.self) {
            SIMD<UInt8>.vector(clamping: $0, $1, shiftedRightBy: $2)
        }
        expectClampingToUnsignedMatchesConcrete(UInt16.self, from: Int32.self) {
            SIMD<UInt16>.vector(clamping: $0, $1, shiftedRightBy: $2)
        }
        expectClampingToUnsignedMatchesConcrete(UInt32.self, from: Int64.self) {
            SIMD<UInt32>.vector(clamping: $0, $1, shiftedRightBy: $2)
        }
        expectClampingToUnsignedMatchesConcrete(UInt16.self, from: UInt32.self) {
            SIMD<UInt16>.vector(clamping: $0, $1, shiftedRightBy: $2)
        }
    }

    @Test("Generic shuffles per 4 lanes by indices from 0 to 3 match the concrete ones")
    func shuffledPer4LanesMatchesConcrete() {
        expectShuffledPer4LanesMatchesConcrete(UInt8.self) {
            SIMD<UInt8>.shuffledPer4Lanes($0, $1, $2, $3, $4)
        }
        expectShuffledPer4LanesMatchesConcrete(UInt16.self) {
            SIMD<UInt16>.shuffledPer4Lanes($0, $1, $2, $3, $4)
        }
        expectShuffledPer4LanesMatchesConcrete(UInt32.self) {
            SIMD<UInt32>.shuffledPer4Lanes($0, $1, $2, $3, $4)
        }
        expectShuffledPer4LanesMatchesConcrete(UInt64.self) {
            SIMD<UInt64>.shuffledPer4Lanes($0, $1, $2, $3, $4)
        }
        expectShuffledPer4LanesMatchesConcrete(Float.self) {
            SIMD<Float>.shuffledPer4Lanes($0, $1, $2, $3, $4)
        }
        expectShuffledPer4LanesMatchesConcrete(Double.self) {
            SIMD<Double>.shuffledPer4Lanes($0, $1, $2, $3, $4)
        }
    }

    #if os(macOS) || os(Linux) || os(Windows) || os(FreeBSD) || os(OpenBSD)
    @Test("Generic checked loads trap on a span with fewer lanes than a vector")
    func loadTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericLoad(UInt32.self, count: SIMD<UInt32>.laneCount - 1)
        }
    }

    @Test("Generic checked block loads trap on a span with fewer lanes than a block")
    func loadRepeatingBlockTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericLoadRepeatingBlock(UInt8.self, count: lanesPerBlock(UInt8.self) - 1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericLoadRepeatingBlock(UInt64.self, count: lanesPerBlock(UInt64.self) - 1)
        }
    }

    @Test("Generic checked aligned loads trap on a span that is misaligned in either direction")
    func loadAlignedTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericLoadAligned(UInt8.self, droppingFirst: 1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericLoadAligned(UInt16.self, droppingFirst: SIMD<UInt16>.laneCount - 1)
        }
    }

    @Test("Generic checked stores trap on a mutable span with fewer lanes than a vector")
    func storeTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericStore(UInt16.self, count: SIMD<UInt16>.laneCount - 1)
        }
    }

    @Test("Generic checked appends trap on an output span without room for a vector")
    func appendTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericAppend(UInt64.self, capacity: SIMD<UInt64>.laneCount - 1)
        }
    }

    @Test("Generic checked lane slides trap on an amount outside 0..<laneCount")
    func slideUpLanesTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericSlideUpLanes(UInt8.self, by: -1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericSlideUpLanes(Float.self, by: SIMD<Float>.laneCount)
        }
    }

    @Test("Generic checked lane reads trap on an index outside 0..<laneCount")
    func laneTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericLane(UInt32.self, at: -1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericLane(Double.self, at: SIMD<Double>.laneCount)
        }
    }

    @Test("Generic checked tuple reads trap on an index outside 0..<2")
    func get2Traps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericGet2(UInt16.self, at: -1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericGet2(UInt64.self, at: 2)
        }
    }

    @Test("Generic checked byte shifts trap on a byte count outside 0...16")
    func shiftedLeftBytesTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericShiftedLeftBytes(UInt8.self, by: -1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericShiftedLeftBytes(UInt32.self, by: 17)
        }
    }

    @Test("Generic checked block broadcasts trap on a lane outside the block")
    func broadcastingInBlocksTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericBroadcastingInBlocks(UInt8.self, lane: -1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericBroadcastingInBlocks(UInt8.self, lane: lanesPerBlock(UInt8.self))
        }
        await #expect(processExitsWith: .failure) {
            _ = genericBroadcastingInBlocks(UInt64.self, lane: -1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericBroadcastingInBlocks(UInt64.self, lane: lanesPerBlock(UInt64.self))
        }
    }

    @Test("Generic checked lane shifts trap on an amount outside 0...lanes of a block")
    func shiftedRightLanesTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericShiftedRightLanes(UInt8.self, by: -1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericShiftedRightLanes(UInt8.self, by: lanesPerBlock(UInt8.self) + 1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericShiftedRightLanes(UInt64.self, by: -1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericShiftedRightLanes(UInt64.self, by: lanesPerBlock(UInt64.self) + 1)
        }
    }

    @Test("Generic checked broadcasts trap on a lane outside 0..<laneCount")
    func broadcastingTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericBroadcasting(UInt16.self, lane: -1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericBroadcasting(Float.self, lane: SIMD<Float>.laneCount)
        }
    }

    @Test("Generic checked block slides trap on an amount outside 0..<blockCount")
    func slideUpBlocksTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericSlideUpBlocks(UInt64.self, by: -1)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericSlideUpBlocks(UInt8.self, by: SIMD<UInt8>.blockCount)
        }
    }

    @Test("Generic checked clamping demotions trap on a shift outside 0..<bits of a source lane")
    func clampingTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericClampingToSigned(Int8.self, from: Int16.self, shiftedRightBy: -1)
        }
        await #expect(processExitsWith: .failure) {
            let bits = Int16.bitWidth
            _ = genericClampingToSigned(Int8.self, from: Int16.self, shiftedRightBy: bits)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericClampingToSigned(Int32.self, from: Int64.self, shiftedRightBy: -1)
        }
        await #expect(processExitsWith: .failure) {
            let bits = Int64.bitWidth
            _ = genericClampingToSigned(Int32.self, from: Int64.self, shiftedRightBy: bits)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericClampingToUnsigned(UInt8.self, from: Int16.self, shiftedRightBy: -1)
        }
        await #expect(processExitsWith: .failure) {
            let bits = Int64.bitWidth
            _ = genericClampingToUnsigned(UInt32.self, from: Int64.self, shiftedRightBy: bits)
        }
    }

    @Test("Generic checked shuffles per 4 lanes trap on an index outside 0...3")
    func shuffledPer4LanesTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = genericShuffledPer4Lanes(UInt16.self, -1, 0, 0, 0)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericShuffledPer4Lanes(UInt32.self, 0, 4, 0, 0)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericShuffledPer4Lanes(UInt16.self, 0, 0, -1, 0)
        }
        await #expect(processExitsWith: .failure) {
            _ = genericShuffledPer4Lanes(UInt32.self, 0, 0, 0, 4)
        }
    }
    #endif
}
