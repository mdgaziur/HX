//
//  UARTPL011.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 14/11/26.
//

import Foundation
import Synchronization
import HXPlatform

private enum UARTRegs: UInt64 {
    // DR - Data Register
    case dr        = 0x000
    // RSR/ECR - Receive Status Register / Error Clear Register
    case rsrecr    = 0x004
    // FR - Flag Register
    case fr        = 0x018
    // ILPR - IrDA Low-Power Counter Register
    case ilpr      = 0x020
    // IBRD - Integer Baud Rate Register
    case ibrd      = 0x024
    // FBRD - Fractional Baud Rate Register
    case fbrd      = 0x028
    // LCR_H - Line Control Register
    case lcrh      = 0x02C
    // CR - Control Register
    case cr        = 0x030
    // IFLS - Interrupt FIFO Level Select Register
    case ifls      = 0x034
    // IMSC - Interrupt Mask Set/Clear Register
    case imsc      = 0x038
    // RIS - Raw Interrupt Status Register
    case ris       = 0x03C
    // MIS - Masked Interrupt Status Register
    case mis       = 0x040
    // ICR - Interrupt Clear Register
    case icr       = 0x044
    // DMACR - DMA Control Register
    case dmacr     = 0x048

    // Peripheral identification registers
    case periphID0 = 0xFE0
    case periphID1 = 0xFE4
    case periphID2 = 0xFE8
    case periphID3 = 0xFEC
    // PrimeCell identification registers
    case pcellID0  = 0xFF0
    case pcellID1  = 0xFF4
    case pcellID2  = 0xFF8
    case pcellID3  = 0xFFC
}

// Matches QEMU's PL011: PeriphID0–3, then PCellID0–3
private let pl011IDs: [UInt64] = [0x11, 0x10, 0x14, 0x00, 0x0D, 0xF0, 0x05, 0xB1]

private struct PL011State {
    var ilpr: UInt32 = 0
    var ibrd: UInt32 = 0
    var fbrd: UInt32 = 0
    var lcrh: UInt32 = 0
    var cr: UInt32 = 0x0301
    var ifls: UInt32 = 0x12
    var imsc: UInt32 = 0
    var ris: UInt32 = 0
    var dmacr: UInt32 = 0
    var rsr: UInt32 = 0
    
    var rx = InlineArray<32, UInt16>(repeating: 0)
    var rxHead = 0
    var rxCount = 0
    
    var fifoEnabled: Bool { lcrh & ( 1 << 4) != 0 }
    var rxDepth: Int { fifoEnabled ? 32 : 1 }
    var irqLevel: Bool { ris & imsc != 0 }
    
    var pendingOverrun = false
    
    var flags: UInt32 {
        var fr: UInt32 = 1 << 7 // TXFE: always empty
        if rxCount == 0 {
            fr |= 1 << 4        // RXFE
        }
        if rxCount == rxDepth {
            fr |= 1 << 6        // RXFF
        }
        return fr
    }
    
    mutating func pushRX(_ entry: UInt16) -> Bool {
        guard rxCount < rxDepth else { return false }
        rx[(rxHead + rxCount) % 32] = entry
        rxCount += 1
        return true
    }
    
    mutating func popRX() -> UInt16? {
        guard rxCount > 0 else { return nil }
        let entry = rx[rxHead]
        rxHead = (rxHead + 1) % 32
        rxCount -= 1
        return entry
    }
    
    mutating func receive(_ byte: UInt8) -> Bool {
        guard cr & 0x1 != 0, cr & (1 << 9) != 0 else { return false }   // UARTEN and RXE
        var entry = UInt16(byte)
        if pendingOverrun { entry |= 1 << 11 }                          // OE on first byte after a loss
        guard pushRX(entry) else {
            pendingOverrun = true
            rsr |= 1 << 3                                               // RSR.OE
            ris |= 1 << 10                                              // RIS.OE
            return false
        }
        pendingOverrun = false
        ris |= 1 << 4                                                   // RSR.RX
        return true
    }
}

final class UARTPL011: HXMMIODevice & Sendable {
    private let state = Mutex(PL011State())
    private let irq: HXGICInterruptLine
    
    init(irq: HXGICInterruptLine) {
        self.irq = irq
    }
    
    func read(offset: UInt64, size: Int, vcpu: Int) throws -> UInt64 {
        guard let reg = UARTRegs(rawValue: offset) else {
            hxLogGuestError("PL011: read from unknown offset 0x\(String(offset, radix: 16))")
            return 0
        }
        
        let value = try state.withLock { s throws in
            let before = s.irqLevel
            let v: UInt32
            
            switch reg {
            case .dr:
                if let entry = s.popRX() {
                    let flags = UInt32(entry >> 8) & 0xF
                    s.rsr = (s.rsr & (1 << 3)) | flags
                    if s.rxCount == 0 {
                        s.ris &= ~(1 << 4)
                    }
                    v = UInt32(entry)
                } else {
                    v = 0
                }
            case .rsrecr: v = s.rsr
            case .fr: v = s.flags
            case .ilpr: v = s.ilpr
            case .ibrd: v = s.ibrd
            case .fbrd: v = s.fbrd
            case .lcrh: v = s.lcrh
            case .cr: v = s.cr
            case .ifls: v = s.ifls
            case .imsc: v = s.imsc
            case .ris: v = s.ris
            case .mis: v = s.ris & s.imsc
            case .icr: v = 0
            case .dmacr: v = s.dmacr
            case .periphID0, .periphID1, .periphID2, .periphID3,
                    .pcellID0, .pcellID1, .pcellID2, .pcellID3:
                v = UInt32(pl011IDs[Int((offset - 0xFE0) / 4)])
            }
            
            let after = s.irqLevel
            if after != before { try irq.set(after) }
            
            return v
        }
        
        return UInt64(value)
    }
    
    func receive(_ bytes: some Collection<UInt8>) throws -> Int {
        try state.withLock { s throws in
            let before = s.irqLevel
            var accepted = 0
            for b in bytes {
                guard s.rxCount < s.rxDepth, s.receive(b) else { break }
                accepted += 1
            }
            let after = s.irqLevel
            if after != before {
                try irq.set(after)
            }
            
            return accepted
        }
    }
    
    func write(offset: UInt64, size: Int, value: UInt64, vcpu: Int) throws {
        guard let reg = UARTRegs(rawValue: offset) else {
            hxLogGuestError("PL011: write to unknown offset 0x\(^~offset)")
            return
        }
        
        let v = UInt32(truncatingIfNeeded: value)
        let output = try state.withLock { s throws in
            let before = s.irqLevel
            var out: UInt8? = nil
            switch reg {
            case .dr:
                out = UInt8(truncatingIfNeeded: v)
                s.ris |= 1 << 5
            case .rsrecr: s.rsr = 0
            case .ilpr: s.ilpr = v & 0xFF
            case .ibrd: s.ibrd = v & 0xFFFF
            case .fbrd: s.fbrd = v & 0x3F
            case .lcrh:
                if (s.lcrh ^ v) & (1 << 4) != 0 {
                    // FEN changed: flush RX
                    s.rxHead = 0; s.rxCount = 0; s.ris &= ~(1 << 4)
                }
                s.lcrh = v & 0xFF
            case .cr:     s.cr    = v & 0xFFFF
            case .ifls:   s.ifls  = v & 0x3F
            case .imsc:   s.imsc  = v & 0x7FF
            case .icr:    s.ris  &= ~v
            case .dmacr:  s.dmacr = v & 0x7
            case .fr, .ris, .mis,
                    .periphID0, .periphID1, .periphID2, .periphID3,
                    .pcellID0, .pcellID1, .pcellID2, .pcellID3:
                hxLogGuestError("PL011: write to read-only register \(reg)")
            }
            
            let after = s.irqLevel
            if after != before { try irq.set(after) }
            
            return out
        }
        
        if let output {
            FileHandle.standardOutput.write(Data([output]))
        }
    }
}
