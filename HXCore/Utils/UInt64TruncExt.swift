//
//  TruncateUInt64.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 15/11/26.
//

extension UInt64 {
    func truncated(toBytes bytes: Int) -> UInt64 {
        bytes >= 8 ? self : self & ((1 << UInt64(bytes * 8)) - 1)
    }
    
    func extended(fromBytes bytes: Int, signed: Bool, to64Bit: Bool) -> UInt64 {
        var v = truncated(toBytes: bytes)
        if signed && bytes < 8 {
            let shift = UInt64(64 - bytes * 8)
            v = UInt64(bitPattern: Int64(bitPattern: v << shift) >> shift)
        }
        return to64Bit ? v : v & 0xFFFF_FFFF
    }
}
