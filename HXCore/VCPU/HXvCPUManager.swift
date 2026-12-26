//
//  HXvCPUManager.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 13/12/26.
//

import Foundation
import HXPlatform

public enum HXvCPUManagerError: Error {
    case InvalidVCPUID(Int), NoVCPU(Int)
}

public class HXvCPUManager {
    var cpus: [HXvCPU]
    var smcccHandler: HXSMCCCHandler
    var mmio: HXMMIO
    
    init(smcccHandler: HXSMCCCHandler, mmio: HXMMIO) {
        cpus = []
        self.smcccHandler = smcccHandler
        self.mmio = mmio
    }
    
    func addCPU(bootState: HXvCPUBootState, stackSize: Int) {
        cpus.append(
            HXvCPU(
                id: max(cpus.count - 1, 0),
                bootState: bootState,
                stackSize: stackSize,
                smcccHandler: smcccHandler,
                mmio: mmio
            )
        )
    }
    
    func getDTB() -> HXDTBNode {
        var cpuDTBs: [HXDTBNode] = []
        for cpu in self.cpus {
            cpuDTBs.append(HXDTBNode(
                "cpu@\(cpu.id)",
                props: [
                    ("device_type", .string("cpu")),
                    ("compatible", .string("arm,arm-v8")),
                    ("reg", .u32(UInt32(cpu.id))),
                    ("enable-method", .string("psci"))
                ]
            ))
        }
        
        return HXDTBNode(
            "cpus",
            props: [
                ("#address-cells", .u32(1)),
                ("#size-cells", .u32(0))
            ],
            children: cpuDTBs
        )
    }
    
    func start(id: Int) throws {
        guard (0..<cpus.count).contains(id) else {
            throw HXvCPUManagerError.InvalidVCPUID(id)
        }
        
        cpus[id].start()
    }
    
    func wait(id: Int) throws -> HXShutdownReason?  {
        guard (0..<cpus.count).contains(id) else {
            throw HXvCPUManagerError.InvalidVCPUID(id)
        }
        
        return cpus[id].wait()
    }
    
    func shutdownCPU(id: Int, reason: HXShutdownReason) throws {
        guard (0..<cpus.count).contains(id) else {
            throw HXvCPUManagerError.InvalidVCPUID(id)
        }
        
        cpus[id].shutdown(reason: reason)
    }
    
    func shutdownAll(reason: HXShutdownReason) throws {
        for cpu in cpus {
            cpu.shutdown(reason: reason)
        }
    }
}
