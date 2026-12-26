//
//  HXLinuxLoader.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 22/11/26.
//

import Foundation
import HXPlatform

public struct HXLinuxLoader {
    let textOffset: UInt64
    let imageSize: UInt64
    
    public init(_ data: Data) throws {
        guard data.count >= 64 else {
            throw HXLoadError.notAnImage(size: data.count)
        }
        
        func u64(_ o: Int) -> UInt64 {
            data.withUnsafeBytes {
                UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: o, as: UInt64.self))
            }
        }
        let magic = data.withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 0x38, as: UInt32.self))
        }
        guard magic == 0x644D5241 else {
            throw HXLoadError.badMagic(found: magic)
        }
        
        let size = u64(0x10)
        textOffset = size == 0 ? 0x80000 : u64(0x08)
        imageSize = size == 0 ? UInt64(data.count) : size
    }
    
    public func getBootState(ramAddress: HXPlatformIPA) -> HXvCPUBootState {
        let kernelAddr = ramAddress + textOffset
        let dtb = hxAlignUp(kernelAddr + imageSize, alignment: UInt64(2 * hxMIB))
        
        return HXvCPUBootState(pc: kernelAddr, x0: dtb)
    }
}
