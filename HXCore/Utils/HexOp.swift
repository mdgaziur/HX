//
//  HexOp.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 23/11/26.
//

prefix operator ^~
prefix operator ^~~

extension BinaryInteger {
    static prefix func ^~ (value: Self) -> String {
        let neg = value < 0
        
        var str = String(value, radix: 16)
        if neg {
            str = String(str.dropFirst())
        }
        
        return (neg ? "-" : "") + "0x" + str
    }

    static prefix func ^~~ (value: Self) -> String {
        return String(value, radix: 16)
    }
}
