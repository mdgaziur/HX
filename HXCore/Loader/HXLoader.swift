//
//  HXLoader.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 22/11/26.
//

enum HXLoadError: Error, CustomStringConvertible {
    /// File is shorter than the 64-byte arm64 Image header.
    case notAnImage(size: Int)
    /// Header magic at 0x38 isn't "ARM\x64" (e.g. a gzipped Image.gz).
    case badMagic(found: UInt32)
    /// A file was empty.
    case emptyFile(what: String)
    /// The DTB exceeds the 2 MB limit from booting.rst.
    case dtbTooLarge(size: Int)
    /// An image doesn't fit in guest RAM at its chosen address.
    case doesNotFit(what: String, address: UInt64, size: UInt64, ramEnd: UInt64)

    var description: String {
        func hex(_ v: UInt64) -> String { "0x" + String(v, radix: 16) }
        switch self {
        case .notAnImage(let size):
            return "not an arm64 Image: file is only \(size) bytes (header needs 64)"
        case .badMagic(let found):
            return "not an arm64 Image: bad magic \(hex(UInt64(found))) at 0x38 "
                + "(expected 0x644d5241 \"ARM\\x64\"; is it Image.gz?)"
        case .emptyFile(let what):
            return "\(what) is empty"
        case .dtbTooLarge(let size):
            return "DTB is \(size) bytes; the boot protocol allows at most 2 MiB"
        case .doesNotFit(let what, let address, let size, let ramEnd):
            return
                "\(what) (\(size) bytes at \(hex(address))) does not fit in RAM ending at \(hex(ramEnd)); "
                + "try a larger --ram"
        }
    }
}
