public enum _SIMDLaneKind: ~Copyable {
    case unsigned8
    case unsigned16
    case unsigned32
    case unsigned64
    case signed8
    case signed16
    case signed32
    case signed64
    case float
    case double
    case bfloat16
    case mask8
    case mask16
    case mask32
    case mask64
}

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
