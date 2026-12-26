//
//  HXHVCHandler.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 12/11/26.
//

import HXPlatform

// It may seem that we are always returning 64-bit error value regardless of
// SMC32 or SMC64. However, sign-extension results in the returned value always
// being valid regardless of the convention.
enum HXHVCReturn: Int32 {
    case success = 0, notSupported = -1
    
    var registerValue: UInt64 { UInt64(bitPattern: Int64(rawValue)) }
}

let HXSMCCCMaxServices = 64;

let HXSMCCCCallKindMask = HXMask<UInt32, UInt8>(mask: 0x80000000, pos: 31)
let HXSMCCCConventionMask = HXMask<UInt32, UInt8>(mask: 0x40000000, pos: 30)
let HXSMCCCServiceCallMask = HXMask<UInt32, UInt8>(mask: 0x3F000000, pos: 24)
let HXSMCCCMBZMask = HXMask<UInt32, UInt8>(mask: 0x00FF0000, pos: 16)
let HXSMCCCFunctionNumberMask = HXMask<UInt32, UInt16>(mask: 0x0000FFFF, pos: 0)

struct HXSMCCCCall {
    var functionIdentifier: UInt32 { UInt32(truncatingIfNeeded: regs[0]) }
    var functionNumber: UInt16 { HXSMCCCFunctionNumberMask.apply(functionIdentifier) }
    var is32: Bool { HXSMCCCConventionMask.apply(functionIdentifier) == 0 }
    private let regs: [18 of UInt64]
    
    init(_ regs: [18 of UInt64]) {
        self.regs = regs
    }
    
    func arg(_ n: Int) -> UInt64 {
        precondition((1...(is32 ? 7 : 17)).contains(n), "SMCCC argument out of range")
        
        if is32 {
            return regs[n] & 0xFFFFFFFF
        } else {
            return regs[n]
        }
    }
}

enum HXSMCCCNoReturn {
    case cpuOff
    case systemOff
    case systemReset
    
    func mapToHXVMAction() -> HXVMAction {
        switch self {
        case .cpuOff: .parkCPU
        case .systemOff: .shutdown(HXShutdownReason.powerOff)
        case .systemReset: .shutdown(HXShutdownReason.reset)
        }
    }
}

enum HXSMCCCCallResult {
    case values(x0: UInt64, x1: UInt64 = 0, x2: UInt64 = 0, x3: UInt64 = 0)
    case noReturn(HXSMCCCNoReturn)
}

let HXSMCCCCallResultNotSupported = HXSMCCCCallResult.values(x0: UInt64(bitPattern: -1))
let HXSMCCCCallResultNotRequired = HXSMCCCCallResult.values(x0: UInt64(bitPattern: -2))
let HXSMCCCCallResultInvalidParam = HXSMCCCCallResult.values(x0: UInt64(bitPattern: -3))
let HXSMCCCCallResultRateLimited = HXSMCCCCallResult.values(x0: UInt64(bitPattern: -4))
let HXSMCCCCallResultBusy = HXSMCCCCallResult.values(x0: UInt64(bitPattern: -5))

protocol HXSMCCCService: Sendable {
    var svcIndex: Int { get };
    func handleSMCCCServiceCall(_ call: HXSMCCCCall) throws -> HXSMCCCCallResult
}

final class HXSMCCCHandler: Sendable {
    let services: [64 of (any HXSMCCCService)?]
    
    init(services list: [(any HXSMCCCService)?]) {
        var table = [64 of (any HXSMCCCService)?](repeating: nil)
        for s in list {
            guard let s else { continue }
            
            precondition((0..<64).contains(s.svcIndex), "Bad SMCCC owner \(s.svcIndex)")
            precondition(table[s.svcIndex] == nil, "duplicate SMCCC owner \(s.svcIndex)")
            
            table[s.svcIndex] = s
        }
        services = table
    }

    static private func hvcReturnFailure(_ vcpu: HXvCPUInner, retVal: HXHVCReturn) throws -> HXVMAction {
        try vcpu.setReg(reg: hxPlatformRegX0, value: retVal.registerValue)
        return .resume
    }
    
    static private func hvcNotSupported(_ vcpu: HXvCPUInner) throws -> HXVMAction {
        try hvcReturnFailure(vcpu, retVal: HXHVCReturn.notSupported)
    }
    
    static private func createSMCCCCall(vcpu: HXvCPUInner) throws -> HXSMCCCCall {
        var regs = [18 of UInt64](repeating: 0)
        regs[0] = try vcpu.getReg(reg: hxPlatformRegX(0))
        let count = HXSMCCCConventionMask.apply(UInt32(truncatingIfNeeded: regs[0])) == 0 ? 8 : 18
        
        for i in 1..<count {
            regs[i] = try vcpu.getReg(reg: hxPlatformRegX(i))
        }
        
        return HXSMCCCCall(regs)
    }
    
    func handle(vcpu: HXvCPUInner, imm: UInt16) throws -> HXVMAction {
        if imm != 0 {
            print("SMCCC: unsuported imm != 0")
            return try HXSMCCCHandler.hvcReturnFailure(vcpu, retVal: HXHVCReturn.notSupported)
        }

        let functionIdentifier = UInt32(truncatingIfNeeded: try vcpu.getReg(reg: hxPlatformRegX0))
        
        // We only allow fast calls, because yielding calls only make sense in
        // secure world, where hypervisors don't work
        if HXSMCCCCallKindMask.apply(functionIdentifier) == 0 {
            hxLogGuestError("SMCCC: unsuported yielding call")
            return try HXSMCCCHandler.hvcNotSupported(vcpu)
        }
        
        if HXSMCCCMBZMask.apply(functionIdentifier) != 0 {
            hxLogGuestError("SMCCC: MBZ bits set")
            return try HXSMCCCHandler.hvcNotSupported(vcpu)
        }

        let serviceCall = HXSMCCCServiceCallMask.apply(functionIdentifier)
        
        guard let service = services[Int(serviceCall)] else {
            hxLogGuestError("SMCCC: unsupported service call: \(serviceCall)")
            return try HXSMCCCHandler.hvcNotSupported(vcpu)
        }
        
        let call = try HXSMCCCHandler.createSMCCCCall(vcpu: vcpu)
        let result = try service.handleSMCCCServiceCall(call)
    
        switch result {
        case .values(let x0, let x1, let x2, let x3):
            let mask: UInt64 = call.is32 ? 0xFFFF_FFFF: .max
            try vcpu.setReg(reg: hxPlatformRegX0, value: x0 & mask)
            try vcpu.setReg(reg: hxPlatformRegX1, value: x1 & mask)
            try vcpu.setReg(reg: hxPlatformRegX2, value: x2 & mask)
            try vcpu.setReg(reg: hxPlatformRegX3, value: x3 & mask)
            
            return .resume
        case .noReturn(let reason): return reason.mapToHXVMAction()
        }
    }
}
