//
//  Alignment.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 22/11/26.
//

func hxAlignUp(_ num: UInt64, alignment: UInt64) -> UInt64 {
    precondition(alignment.nonzeroBitCount == 1, "alignment `\(alignment)` is not a power of two!")
    
    return (num + alignment - 1) & ~(alignment - 1)
}

