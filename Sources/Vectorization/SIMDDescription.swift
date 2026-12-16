/// The lane representations that `_describeLanes` can print.
public enum _SIMDLaneKind: ~Copyable {
    /// Interprets each lane as an unsigned 8-bit integer.
    case unsigned8
    /// Interprets each lane as an unsigned 16-bit integer.
    case unsigned16
    /// Interprets each lane as an unsigned 32-bit integer.
    case unsigned32
    /// Interprets each lane as an unsigned 64-bit integer.
    case unsigned64
    /// Interprets each lane as a signed 8-bit integer.
    case signed8
    /// Interprets each lane as a signed 16-bit integer.
    case signed16
    /// Interprets each lane as a signed 32-bit integer.
    case signed32
    /// Interprets each lane as a signed 64-bit integer.
    case signed64
    /// Interprets each lane as a `Float`.
    case float
    /// Interprets each lane as a `Double`.
    case double
    /// Interprets each lane as a `BFloat16` bit pattern and prints its `Float` value.
    case bfloat16
    /// Prints `true` when the 8-bit lane's sign bit is set, and `false` otherwise.
    case mask8
    /// Prints `true` when the 16-bit lane's sign bit is set, and `false` otherwise.
    case mask16
    /// Prints `true` when the 32-bit lane's sign bit is set, and `false` otherwise.
    case mask32
    /// Prints `true` when the 64-bit lane's sign bit is set, and `false` otherwise.
    case mask64
}

/// Returns the lane values in order, as in `SIMD<Int32>(0, 1, 2, 3)`.
///
/// - Parameters:
///   - name: The type name to print before the opening parenthesis.
///   - lanes: The address of the first lane.
///   - count: The number of lanes to describe.
///   - kind: The type to read at each lane and how to print it.
/// - Returns: The type name followed by the comma-separated lane values in parentheses.
/// - Requires: `count` is nonnegative. For a positive count, `lanes` points to at least
///   `count` initialized values aligned for the type indicated by `kind`.
@export(implementation)
@inline(never)
public func _describeLanes(
    _ name: String,
    _ lanes: UnsafeRawPointer,
    _ count: Int,
    _ kind: borrowing _SIMDLaneKind
) -> String {
    var described = name
    described += "("
    for index in 0..<count {
        if index > 0 {
            described += ", "
        }
        switch kind {
        case .unsigned8:
            described += unsafe UInt64(lanes.load(fromByteOffset: index, as: UInt8.self))
                .description
        case .unsigned16:
            described += unsafe UInt64(lanes.load(fromByteOffset: index * 2, as: UInt16.self))
                .description
        case .unsigned32:
            described += unsafe UInt64(lanes.load(fromByteOffset: index * 4, as: UInt32.self))
                .description
        case .unsigned64:
            described += unsafe lanes.load(fromByteOffset: index * 8, as: UInt64.self).description
        case .signed8:
            described += unsafe Int64(lanes.load(fromByteOffset: index, as: Int8.self)).description
        case .signed16:
            described += unsafe Int64(lanes.load(fromByteOffset: index * 2, as: Int16.self))
                .description
        case .signed32:
            described += unsafe Int64(lanes.load(fromByteOffset: index * 4, as: Int32.self))
                .description
        case .signed64:
            described += unsafe lanes.load(fromByteOffset: index * 8, as: Int64.self).description
        case .float:
            described += unsafe lanes.load(fromByteOffset: index * 4, as: Float.self).description
        case .double:
            described += unsafe lanes.load(fromByteOffset: index * 8, as: Double.self).description
        case .bfloat16:
            described += unsafe Float(
                BFloat16(bitPattern: lanes.load(fromByteOffset: index * 2, as: UInt16.self))
            ).description
        case .mask8:
            described +=
                unsafe lanes.load(fromByteOffset: index, as: Int8.self) < 0 ? "true" : "false"
        case .mask16:
            described +=
                unsafe lanes.load(fromByteOffset: index * 2, as: Int16.self) < 0 ? "true" : "false"
        case .mask32:
            described +=
                unsafe lanes.load(fromByteOffset: index * 4, as: Int32.self) < 0 ? "true" : "false"
        case .mask64:
            described +=
                unsafe lanes.load(fromByteOffset: index * 8, as: Int64.self) < 0 ? "true" : "false"
        }
    }
    described += ")"
    return described
}

#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
/// Returns the `Float16` lane values in order, using each lane's own `description`.
///
/// - Parameters:
///   - name: The type name to print before the opening parenthesis.
///   - lanes: The address of the first `Float16` lane.
///   - count: The number of lanes to describe.
/// - Returns: The type name followed by the comma-separated lane values in parentheses.
/// - Requires: `count` is nonnegative. For a positive count, `lanes` points to at least
///   `count` initialized values aligned for `Float16`.
@available(SwiftStdlib 5.3, *)
@export(implementation)
@inline(never)
public func _describeFloat16Lanes(
    _ name: String,
    _ lanes: UnsafeRawPointer,
    _ count: Int
) -> String {
    var described = name
    described += "("
    for index in 0..<count {
        if index > 0 {
            described += ", "
        }
        described += unsafe lanes.load(fromByteOffset: index * 2, as: Float16.self).description
    }
    described += ")"
    return described
}
#endif
