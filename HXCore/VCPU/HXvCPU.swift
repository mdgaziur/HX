//
//  HXvCPU.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 7/11/26.
//

import Foundation
import HXPlatform
import Synchronization

public enum HXvCPUError {
    case creationFailed
    case otherError(error: String)
}

public enum HXGuestError {
    case unmappedAccess(ipa: HXPlatformIPA, isWrite: Bool)
}

public enum HXShutdownReason {
    case powerOff, reset
    case guestError(HXGuestError)
    case hxVCPUError(HXvCPUError)
    case error(code: UInt64)

    public func toNumericReason() -> Int8 {
        return switch self {
        case .powerOff:
            0
        case .reset:
            1
        case .hxVCPUError:
            2
        case .error:
            3
        case .guestError(let error):
            switch error {
            case .unmappedAccess(ipa: _, isWrite: true):
                4
            case .unmappedAccess(ipa: _, isWrite: false):
                5
            }
        }
    }
}

enum HXVMAction {
    case resume, parkCPU, advancePC
    case shutdown(HXShutdownReason)
}

final class HXvCPUResult: Sendable {
    private let code = Mutex<HXShutdownReason?>(nil)
    func set(_ c: HXShutdownReason) {
        code.withLock {
            $0 = c
        }
    }
    var value: HXShutdownReason? {
        code.withLock {
            $0
        }
    }
}

final class HXvCPUHandle: Sendable {
    struct State {
        var vcpu: HXPlatformVCPU?
        var stopReason: HXShutdownReason?
    }

    private let state = Mutex(State())

    func requestShutdown(_ reason: HXShutdownReason) {
        state.withLock { s in
            if s.stopReason == nil {
                s.stopReason = reason
            }

            if let v = s.vcpu {
                var list = [v]
                do {
                    try hvVCPUExit(vcpus: &list)
                } catch {
                    hxLogGuestError(
                        "Failed to shut down vcpu(\(v)): \(error), with reason: \(reason)")
                }
            }
        }
    }

    func attach(_ v: HXPlatformVCPU) {
        state.withLock { $0.vcpu = v }
    }

    func detach() {
        state.withLock { $0.vcpu = nil }
    }

    var stopReason: HXShutdownReason? {
        state.withLock {
            $0.stopReason
        }
    }
}

public struct HXvCPUBootState {
    public let pc: UInt64
    public let x0: UInt64  // DTB address for Linux, 0 for test guests

    public init(pc: UInt64, x0: UInt64) {
        self.pc = pc
        self.x0 = x0
    }
}

class HXvCPU {
    let id: Int
    private let bootState: HXvCPUBootState
    private let done = DispatchSemaphore(value: 0)
    private let thread: Thread
    private let result = HXvCPUResult()
    private let smcccHandler: HXSMCCCHandler
    private let mmio: HXMMIO
    private let currentPlatformvCPU = HXvCPUHandle()

    init(
        id: Int, bootState: HXvCPUBootState, stackSize: Int, smcccHandler: HXSMCCCHandler,
        mmio: HXMMIO
    ) {
        self.id = id
        self.bootState = bootState
        self.smcccHandler = smcccHandler
        self.mmio = mmio

        let id = self.id
        let done = self.done
        let result = self.result
        let smcccHandler = self.smcccHandler
        let mmio = self.mmio
        let currentPlatformvCPU = self.currentPlatformvCPU

        thread = Thread {
            defer {
                currentPlatformvCPU.detach()
                done.signal()
            }

            let vCPUInner = HXvCPUInner(bootState: bootState, id: id)

            do {
                currentPlatformvCPU.attach(try vCPUInner.create())
            } catch {
                hxLogGuestError("vCPU error while creating: \(error)")
                result.set(.hxVCPUError(HXvCPUError.creationFailed))
                return
            }

            do {
                while true {
                    let vmExitReason = try vCPUInner.run()
                    let vmAction: HXVMAction

                    switch vmExitReason {
                    case .mmioAccess(let mmioAccess):
                        vmAction = try mmio.handleMMIO(vcpu: vCPUInner, mmioAccess: mmioAccess)
                    case .cancelled: vmAction = .shutdown(HXShutdownReason.powerOff)
                    case .hypercall(let imm):
                        vmAction = try smcccHandler.handle(vcpu: vCPUInner, imm: imm)
                    case .secureMonitorCall(let imm):
                        let action = try smcccHandler.handle(vcpu: vCPUInner, imm: imm)

                        if case .resume = action {
                            vmAction = .advancePC
                        } else {
                            vmAction = .resume
                        }
                    case .vTimerActivated:
                        vmAction = .resume
                    case .waitForInterrupt, .waitForEvent:
                        vmAction = .advancePC
                    case .systemRegisterAccess(let r):
                        hxLogGuestError("sysreg \(r)")
                        if r.read && r.rt != 31 {
                            try vCPUInner.setReg(reg: hxPlatformRegX(Int(r.rt)), value: 0)
                        }
                        vmAction = .advancePC
                    default:
                        hxLogGuestWarning(
                            "unhandled exit: \(vmExitReason) at PC \(String(try vCPUInner.getReg(reg: hxPlatformRegPC), radix: 16))"
                        )
                        vmAction = .shutdown(HXShutdownReason.error(code: 1))
                    }

                    switch vmAction {
                    case .advancePC:
                        try vCPUInner.setReg(
                            reg: hxPlatformRegPC,
                            value: try vCPUInner.getReg(reg: hxPlatformRegPC) &+ 4)
                    case .resume:
                        continue
                    case .shutdown(let reason):
                        result.set(reason)
                        return
                    default:
                        assertionFailure("Action `\(vmAction)` hasn't been implemented")
                    }
                }
            } catch {
                hxLogGuestError("vCPU error: \(error)")
            }
        }

        thread.name = "HXvCPU-\(id)"
        thread.stackSize = stackSize
        thread.qualityOfService = .userInitiated
    }

    func shutdown(reason: HXShutdownReason) {
        currentPlatformvCPU.requestShutdown(reason)
    }

    func start() {
        thread.start()
    }

    func wait() -> HXShutdownReason? {
        self.done.wait()

        return result.value
    }
}
