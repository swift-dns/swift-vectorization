import Testing
import Vectorization

@Suite("Narrow vectors")
struct NarrowVectorTests {
    typealias H = SIMD<UInt8>

    var lanes: Int { H.laneCount }

    func stored(_ vector: H) -> [UInt8] {
        storedLanes(count: lanes, filledWith: 0xFF) { H.store(vector, to: &$0) }
    }

    func stored(_ vector: H.HalfVector) -> [UInt8] {
        storedLanes(count: lanes / 2, filledWith: 0xFF) { H.store(vector, to: &$0) }
    }

    func expectStoresOnlyItsLanes(
        _ count: Int,
        of source: ContiguousArray<UInt8>,
        _ store: (inout MutableSpan<UInt8>) -> Void
    ) {
        let output = storedLanes(count: lanes, filledWith: 0xFF, store)
        #expect(Array(output.prefix(count)) == Array(source.prefix(count)), "\(count) lanes")
        #expect(output.dropFirst(count).allSatisfy { $0 == 0xFF }, "\(count) lanes")
    }

    @Test("A narrow vector loads and stores exactly its own lanes")
    func loadsAndStores() {
        let source = ContiguousArray((0..<lanes).map { UInt8($0) + 1 })

        expectStoresOnlyItsLanes(lanes / 2, of: source) {
            H.store(H.loadHalf(from: source.span), to: &$0)
        }
        expectStoresOnlyItsLanes(lanes / 4, of: source) {
            H.store(H.loadQuarter(from: source.span), to: &$0)
        }
        expectStoresOnlyItsLanes(lanes / 8, of: source) {
            H.store(H.loadEighth(from: source.span), to: &$0)
        }
        expectStoresOnlyItsLanes(16, of: source) {
            H.store(H.loadBlock(from: source.span), to: &$0)
        }
    }

    @Test("A half vector converts to and from its SIMD type")
    func convertsToSIMD() {
        let source = ContiguousArray((0..<lanes).map { UInt8($0) + 1 })
        let half = H.loadHalf(from: source.span)
        let simd = half.simd

        #expect((0..<simd.scalarCount).map { simd[$0] } == Array(source.prefix(lanes / 2)))
        #expect(stored(H.HalfVector(simd)) == Array(source.prefix(lanes / 2)))
    }

    @Test("Halves split a vector and combine into it")
    func splitsAndCombines() {
        let source = ContiguousArray((0..<lanes).map { UInt8($0) + 1 })
        let vector = H.load(from: source.span)
        let lower = H.lowerHalf(vector)
        let upper = H.upperHalf(vector)

        #expect(stored(lower) == Array(source.prefix(lanes / 2)))
        #expect(stored(upper) == Array(source.suffix(lanes / 2)))
        #expect(stored(H.combining(upper, lower)) == Array(source))
        #expect(
            stored(H.combining(lower, upper))
                == Array(source.suffix(lanes / 2) + source.prefix(lanes / 2))
        )
    }

    @Test("Zero extending a half vector zeroes the upper half")
    func zeroExtends() {
        let source = ContiguousArray((0..<lanes).map { UInt8($0) + 1 })
        let lower = H.lowerHalf(H.load(from: source.span))

        #expect(
            stored(H.zeroExtending(lower))
                == Array(source.prefix(lanes / 2)) + Array(repeating: 0, count: lanes / 2)
        )
    }

    @Test("A half vector of 64-bit lanes splits and combines, however many lanes it has")
    func splitsAndCombinesWideLanes() {
        let source = ContiguousArray((0..<SIMD<UInt64>.laneCount).map { UInt64($0) + 1 })
        let vector = SIMD<UInt64>.load(from: source.span)
        let lower = SIMD<UInt64>.lowerHalf(vector)
        let upper = SIMD<UInt64>.upperHalf(vector)
        let half = SIMD<UInt64>.laneCount / 2

        var output = ContiguousArray<UInt64>(repeating: 0, count: half)
        var destination = output.mutableSpan
        SIMD<UInt64>.store(upper, to: &destination)
        #expect(Array(output) == Array(source.suffix(half)))

        output = ContiguousArray(repeating: 0, count: half)
        destination = output.mutableSpan
        SIMD<UInt64>.store(SIMD<UInt64>.HalfVector(lower.simd), to: &destination)
        #expect(Array(output) == Array(source.prefix(half)))
    }

    #if os(macOS) || os(Linux) || os(Windows) || os(FreeBSD) || os(OpenBSD)
    @Test("Checked loads and stores of narrow vectors trap on a span that is too short")
    func checkedSpanOpsTrap() async {
        await #expect(processExitsWith: .failure) {
            let input = ContiguousArray<UInt8>(repeating: 0, count: SIMD<UInt8>.laneCount / 2 - 1)
            _ = SIMD<UInt8>.loadHalf(from: input.span)
        }
        await #expect(processExitsWith: .failure) {
            let input = ContiguousArray<UInt8>(repeating: 0, count: SIMD<UInt8>.laneCount / 4 - 1)
            _ = SIMD<UInt8>.loadQuarter(from: input.span)
        }
        await #expect(processExitsWith: .failure) {
            let input = ContiguousArray<UInt8>(repeating: 0, count: SIMD<UInt8>.laneCount / 8 - 1)
            _ = SIMD<UInt8>.loadEighth(from: input.span)
        }
        await #expect(processExitsWith: .failure) {
            let input = ContiguousArray<UInt8>(repeating: 0, count: 15)
            _ = SIMD<UInt8>.loadBlock(from: input.span)
        }
        await #expect(processExitsWith: .failure) {
            let half = SIMD<UInt8>.lowerHalf(SIMD<UInt8>.zero())
            var output = ContiguousArray<UInt8>(repeating: 0, count: SIMD<UInt8>.laneCount / 2 - 1)
            var destination = output.mutableSpan
            SIMD<UInt8>.store(half, to: &destination)
        }
    }
    #endif
}
