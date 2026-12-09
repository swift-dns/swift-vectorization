import Testing
import Vectorization

extension SIMDTargetSet {
    static let avx3Targets: SIMDTargetSet = [.avx3, .avx3DL, .avx3ZEN4, .avx3SPR]
    static let sveTargets: SIMDTargetSet = [.sve2Fixed128, .sveFixed256, .sve, .sve2]
}

func hugeCounts(lanes: Int) -> [Int] {
    var counts: [Int] = []
    #if _pointerBitWidth(_64)
    counts += [1 << 32, (1 << 32) + 1, (1 << 32) + lanes]
    #endif
    return counts + [Int.max]
}

func load<Lane: SIMDElement>(_ lanes: [Lane]) -> SIMD<Lane> {
    SIMD<Lane>.load(from: ContiguousArray(lanes).span)
}

func lanes<Lane: SIMDElement>(_ vector: SIMD<Lane>) -> [Lane] {
    let output = ContiguousArray<Lane>(capacity: SIMD<Lane>.laneCount) { output in
        SIMD<Lane>.append(vector, to: &output)
    }
    return Array(output)
}

func storedLanes<Lane>(
    count: Int,
    filledWith filler: Lane,
    _ store: (inout MutableSpan<Lane>) -> Void
) -> [Lane] {
    var output = ContiguousArray<Lane>(repeating: filler, count: count)
    var destination = output.mutableSpan
    store(&destination)
    return Array(output)
}

func expectAllBitsClearOfNegativeZero<Lane: SIMDNumericElement & BinaryFloatingPoint>(
    _ type: Lane.Type,
    isClear: Bool
) {
    typealias H = SIMD<Lane>

    #expect(H.allBitsClear(H.repeating(-0.0)) == isClear, "\(H.self) of negative zeros")
    for lane in 0..<H.laneCount {
        var lanes = ContiguousArray(repeating: Lane(0), count: H.laneCount)
        lanes[lane] = -0.0
        #expect(
            H.allBitsClear(H.load(from: lanes.span)) == isClear,
            "\(H.self) with a negative zero in lane \(lane)"
        )
    }
}
