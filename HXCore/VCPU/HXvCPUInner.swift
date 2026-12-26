//
//  HXvCPUInner.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 7/11/26.
//

import HXPlatform
import Hypervisor

class HXvCPUInner {
    let id: Int
    let bootState: HXvCPUBootState
    var vcpu: HXPlatformVCPU? = nil
    var exit: HXPlatformVCPUExit? = nil
    
    init(bootState: HXvCPUBootState, id: Int) {
        self.bootState = bootState
        self.id = id
    }
    
    deinit {
        guard let vcpu else { return }
        
        do {
            try hvVCPUDestroy(vcpu: vcpu)
        } catch {
            assertionFailure("HXvCPUInner deinit failed: \(error)")
        }
    }
    
    func create() throws -> HXPlatformVCPU {
        let (vcpu, exit) = try hvVCPUCreate(config: nil)
        self.vcpu = vcpu
        self.exit = exit
        
        try hvVCPUSetReg(vcpu: vcpu, reg: hxPlatformRegPC, value: self.bootState.pc)
        try hvVCPUSetReg(vcpu: vcpu, reg: hxPlatformRegX0, value: self.bootState.x0)
        try hvVCPUSetReg(vcpu: vcpu, reg: hxPlatformRegCPSR, value: 0x3c5)
        try hvVCPUSetSysReg(vcpu: vcpu, reg: HV_SYS_REG_MPIDR_EL1, value: UInt64(id))
        
        return vcpu
    }
    
    func getReg(reg: HXPlatformReg) throws -> UInt64 {
        try hvVCPUGetReg(vcpu: vcpu!, reg: reg)
    }
    
    func getSysReg(reg: HXPlatformSysReg) throws -> UInt64 {
        try hvVCPUGetSysReg(vcpu: vcpu!, reg: reg)
    }
    
    func setReg(reg: HXPlatformReg, value: UInt64) throws {
        try hvVCPUSetReg(vcpu: vcpu!, reg: reg, value: value)
    }
    
    func setSysReg(reg: HXPlatformSysReg, value: UInt64) throws {
        try hvVCPUSetSysReg(vcpu: vcpu!, reg: reg, value: value)
    }
    
    func run() throws -> HXPlatformVMExit {
        try hvVCPURun(vcpu: vcpu!)
        
        return exit!.get_exit_status()
    }
}
