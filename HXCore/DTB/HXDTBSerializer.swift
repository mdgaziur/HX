//
//  HXDTBBuilder.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 13/12/26.
//

// This is a version 17 implementation of DTB FDT

private struct FDTReserveEntry {
    var address: UInt64
    var size: UInt64

    func toBytes(_ out: inout [UInt8]) {
        out.appendBE64(address)
        out.appendBE64(size)
    }
}

private let FDTReserveEntryTerminate = FDTReserveEntry(address: 0, size: 0)

// FDT constants
private let FDT_BEGIN_NODE: UInt32 = 0x0000_0001
private let FDT_END_NODE: UInt32 = 0x0000_0002
private let FDT_PROP: UInt32 = 0x0000_0003
private let FDT_NOP: UInt32 = 0x0000_0004
private let FDT_END: UInt32 = 0x0000_0009

typealias HXDTBNodeProp = (String, HXDTBNodePropValue)

struct HXDTBNode {
    var name: String
    var label: String?
    var props: [HXDTBNodeProp]
    var children: [HXDTBNode]

    init(
        _ name: String,
        label: String? = nil,
        props: [HXDTBNodeProp] = [],
        children: [HXDTBNode] = []
    ) {
        self.name = name
        self.props = props
        self.children = children
        self.label = label
    }
}

enum HXDTBRef {
    case ref(String)
    case value(UInt32)
}

enum HXDTBNodePropValue {
    case empty
    case u32(UInt32)
    case cells([UInt32])
    case u64(UInt64)
    case string(String)
    case strings([String])
    case refs([HXDTBRef])

    var encoded: [UInt8] {
        var out: [UInt8] = []
        switch self {
        case .empty: break
        case .u32(let v): out.appendBE32(v)
        case .cells(let cs): for c in cs { out.appendBE32(c) }
        case .refs(let rs):
            preconditionFailure(
                "unresolved reference in DTB \(rs): call resolvePHandles before serializing")
        case .u64(let v): out.appendBE64(v)
        case .string(let s):
            out += Array(s.utf8)
            out.append(0)
        case .strings(let ss):
            for s in ss {
                out += s.utf8
                out.append(0)
            }
        }

        return out
    }
}

enum HXDTBBuilderError: Error {
    case duplicateLabel(String)
    case unknownLabel(String)
}

func resolvePHandles(dtbRoot: HXDTBNode) throws -> HXDTBNode {
    var phandles: [String: UInt32] = [:]
    func collect(_ n: HXDTBNode) throws {
        if let label = n.label {
            guard phandles[label] == nil else {
                throw HXDTBBuilderError.duplicateLabel(label)
            }
            phandles[label] = UInt32(phandles.count + 1)
        }

        try n.children.forEach(collect)
    }

    try collect(dtbRoot)

    func rewrite(_ n: HXDTBNode) throws -> HXDTBNode {
        var out = n

        out.props = try n.props.map { (name, value) in
            guard case .refs(let cells) = value else {
                return (name, value)
            }

            let numbers = try cells.map { cell -> UInt32 in
                switch cell {
                case .value(let v):
                    return v
                case .ref(let label):
                    guard let p = phandles[label] else {
                        throw HXDTBBuilderError.unknownLabel(label)
                    }
                    return p
                }
            }

            return (name, .cells(numbers))
        }

        if let label = n.label {
            out.props.append(("phandle", .u32(phandles[label]!)))
        }
        out.children = try n.children.map(rewrite)

        return out
    }

    return try rewrite(dtbRoot)
}

class HXDTBSerializer {
    private var stringBytes: [UInt8] = []
    private var stringOffsets: [String: UInt32] = [:]
    private var structure: [UInt8] = []
    private var dtbRoot: HXDTBNode
    private var bootCPU: UInt32

    init(dtbRoot: HXDTBNode, bootCPU: UInt32) throws {
        self.dtbRoot = try resolvePHandles(dtbRoot: dtbRoot)
        stringBytes = []
        stringOffsets = [:]
        structure = []
        self.bootCPU = bootCPU
    }

    private func stringOffset(_ s: String) -> UInt32 {
        if let offset = stringOffsets[s] { return offset }
        let offset = UInt32(stringBytes.count)
        stringBytes += s.utf8
        stringBytes.append(0)
        stringOffsets[s] = offset
        return offset
    }

    private func serializeStructure(node: HXDTBNode) {
        structure.appendBE32(FDT_BEGIN_NODE)
        structure += node.name.utf8
        structure.append(0)
        structure.padTo4()

        for (name, value) in node.props {
            let data = value.encoded
            structure.appendBE32(FDT_PROP)
            structure.appendBE32(UInt32(data.count))
            structure.appendBE32(stringOffset(name))
            structure += data
            structure.padTo4()
        }

        for child in node.children {
            serializeStructure(node: child)
        }
        structure.appendBE32(FDT_END_NODE)
    }

    func serialize() -> [UInt8] {
        serializeStructure(node: dtbRoot)
        structure.appendBE32(FDT_END)

        let headerSize: UInt32 = 40
        let rsvmapOffset = headerSize
        let structOffset = rsvmapOffset + 16
        let stringsOffset = structOffset + UInt32(structure.count)
        let totalSize = stringsOffset + UInt32(stringBytes.count)

        var out: [UInt8] = []
        out.reserveCapacity(Int(totalSize))
        out.appendBE32(0xD00D_FEED)
        out.appendBE32(totalSize)
        out.appendBE32(structOffset)
        out.appendBE32(stringsOffset)
        out.appendBE32(rsvmapOffset)
        out.appendBE32(17)
        out.appendBE32(16)
        out.appendBE32(bootCPU)
        out.appendBE32(UInt32(stringBytes.count))
        out.appendBE32(UInt32(structure.count))
        FDTReserveEntryTerminate.toBytes(&out)
        out += structure
        out += stringBytes

        return out
    }
}

func serializeDTB(dtbRoot: HXDTBNode) throws -> [UInt8] {
    var out: [UInt8] = []

    // Reserve Entries
    FDTReserveEntryTerminate.toBytes(&out)

    return out
}

extension Array where Element == UInt8 {
    fileprivate mutating func appendBE32(_ v: UInt32) {
        append(UInt8(truncatingIfNeeded: v >> 24))
        append(UInt8(truncatingIfNeeded: v >> 16))
        append(UInt8(truncatingIfNeeded: v >> 8))
        append(UInt8(truncatingIfNeeded: v))
    }

    fileprivate mutating func appendBE64(_ v: UInt64) {
        appendBE32(UInt32(truncatingIfNeeded: v >> 32))
        appendBE32(UInt32(truncatingIfNeeded: v))
    }

    fileprivate mutating func padTo4() {
        while count % 4 != 0 {
            append(0)
        }
    }
}
