//
//  HXMask.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 13/11/26.
//

struct HXMask<Storage: FixedWidthInteger & UnsignedInteger,
            Value: FixedWidthInteger & UnsignedInteger> {
    let mask: Storage
    let pos: Int
    
    init(mask: Storage, pos: Int) {
        precondition((mask >> pos).nonzeroBitCount <= Value.bitWidth,
                     "field doesn't fit in \(Value.self)")
        
        self.mask = mask
        self.pos = pos
    }

    func apply(_ value: Storage) -> Value {
        Value(truncatingIfNeeded: (value & mask) >> pos)
    }
}
