//
//  HXMMIO.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 14/11/26.
//

import Foundation
import HXPlatform

public enum HXMemoryMap {
    static let uart0 = UInt64(0x0900_0000)..<0x0900_1000
    static let uart0IRQ: UInt32 = 32 + 1    // SPI 1 -> INITID 33; DTB: interrupts = <0 1 4>
    static let gicDistributorBase = UInt64(0x0800_0000)
    static let gicRedistributorBase = UInt64(0x080A_0000)
    public static let ramBase = HXPlatformIPA(0x4000_0000)
}

struct HXMMIORegion {
    let range: Range<UInt64>
    let device: any HXMMIODevice
}

protocol HXMMIODevice: Sendable {
    func read(offset: UInt64, size: Int, vcpu: Int) throws -> UInt64
    func write(offset: UInt64, size: Int, value: UInt64, vcpu: Int) throws
}

final class HXMMIO: Sendable {
    let regions: [HXMMIORegion]

    init(regions: [HXMMIORegion], reserved: [Range<UInt64>]) {
        let sorted = regions.sorted { $0.range.lowerBound < $1.range.lowerBound }
        
        for r in sorted {
            precondition(!r.range.isEmpty, "empty MMIO region")
            
            for res in reserved {
                precondition(!r.range.overlaps(res), "MMIO region \(r.range) overlaps \(res)")
            }
        }
        
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            precondition(!a.range.overlaps(b.range), "MMIO regions \(a.range) and \(b.range) overlaps")
        }
        
        self.regions = sorted
    }

    func injectDataAbort(vcpu: HXvCPUInner, va: UInt64, isWrite: Bool) throws -> HXVMAction {
        let pc = try vcpu.getReg(reg: hxPlatformRegPC)
        let cpsr = try vcpu.getReg(reg: hxPlatformRegCPSR)
        let vbar = try vcpu.getSysReg(reg: hxPlatformSysRegVBAREL1)
        
        guard vbar != 0 else {
            return .shutdown(.guestError(.unmappedAccess(ipa: va, isWrite: isWrite)))
        }
        
        
        let fromEL0 = (cpsr >> 2) & 0b11 == 0
        let ec: UInt64 = fromEL0 ? 0x24 : 0x25  // data abort from lower / same EL
        let iss: UInt64 = 0x10 | (isWrite ? 1 << 6 : 0)
        let esr = (ec << 26) | (1 << 25) | iss // IL = 1 (32-bit instruction)
        
        let vectorOffset: UInt64
        switch cpsr & 0b1111 {
        case 0b0101: vectorOffset = 0x200               // from EL1, SP_EL1 (EL1h)
        case 0b0100: vectorOffset = 0x000               // from EL1, SP_EL0 (EL1t)
        default:     vectorOffset = 0x400               // from EL0 (AArch64)
        }
        
        try vcpu.setSysReg(reg: hxPlatformSysRegESREL1, value: esr)
        try vcpu.setSysReg(reg: hxPlatformSysRegFAREL1, value: va)  // faulting *virtual* address
        try vcpu.setSysReg(reg: hxPlatformSysRegELREL1, value: pc)  // faulting instruction
        try vcpu.setSysReg(reg: hxPlatformSysRegSPSREL1, value: cpsr)
        try vcpu.setReg(reg: hxPlatformRegCPSR, value: 0x3C5)    // EL1h, DAIF masked
        try vcpu.setReg(reg: hxPlatformRegPC, value: vbar &+ vectorOffset)
        return .resume
    }

    func handleMMIO(vcpu: HXvCPUInner, mmioAccess: HXPlatformMMIOAccess) throws -> HXVMAction {
        let isWrite: Bool
        if case .write = mmioAccess.wnr { isWrite = true } else { isWrite = false }
        
        guard let region = regions.first(where: { $0.range.contains(mmioAccess.physAddr) }) else {
            return try injectDataAbort(vcpu: vcpu, va: mmioAccess.virtAddr, isWrite: isWrite)
        }
        
        let offset = mmioAccess.physAddr - region.range.lowerBound // safe: addr is inside the region
        if isWrite {
            let value: UInt64
            if mmioAccess.register == 31 {
                value = 0
            } else {
                value = try vcpu.getReg(reg: hxPlatformRegX(Int(mmioAccess.register)))
            }
            let data = value.truncated(toBytes: mmioAccess.accessSize.size)
            
            try region.device.write(offset: offset, size: mmioAccess.accessSize.size, value: data, vcpu: vcpu.id)
        } else {
            let raw = try region.device.read(offset: offset, size: mmioAccess.accessSize.size, vcpu: vcpu.id)
            
            if mmioAccess.register != 31 {
                let value = raw.extended(fromBytes: mmioAccess.accessSize.size,
                                         signed: mmioAccess.signExtend,
                                         to64Bit: mmioAccess.is64Bit)
                
                try vcpu.setReg(reg: hxPlatformRegX(Int(mmioAccess.register)), value: value)
            }
        }
        
        return .advancePC
    }
}
