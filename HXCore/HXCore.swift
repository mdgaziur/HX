//
//  HXCore.swift
//  HXCore
//
//  Created by MD Gaziur Rahman Noor on 7/11/26.
//

import Foundation
import HXPlatform
import Hypervisor

public class HXCore {
    let bootState: HXvCPUBootState
    let ram: HXHostMemory
    let cpuManager: HXvCPUManager
    let smcccHandler: HXSMCCCHandler
    let mmio: HXMMIO
    let gic: HXGIC
    let uartPL011: UARTPL011

    public init(hostMemorySize: Int, bootState: HXvCPUBootState) throws {
        try hvVMCreate(config: nil)

        self.bootState = bootState
        ram = try HXHostMemory(request: hostMemorySize)

        // ------------------ SMCCC Handler ------------------
        var services = [(any HXSMCCCService)?](repeating: nil, count: 64)

        let standardSecureService = HXSMCCCStandardSecureService()
        services[standardSecureService.svcIndex] = standardSecureService

        smcccHandler = HXSMCCCHandler(services: services)

        // ---------------------------------------------------

        // -------------------      GIC     ------------------
        gic = try HXGIC()

        // ------------------- MMIO Handler ------------------
        let uartPL011InterruptLine = HXGICInterruptLine(
            intId: HXMemoryMap.uart0IRQ
        )
        uartPL011 = UARTPL011(irq: uartPL011InterruptLine)

        self.mmio = HXMMIO(
            regions: [
                HXMMIORegion(range: HXMemoryMap.uart0, device: uartPL011)
            ],
            reserved: [
                HXMemoryMap.ramBase..<HXMemoryMap.ramBase + UInt64(ram.size),
                HXMemoryMap.gicDistributorBase..<HXMemoryMap.gicDistributorBase
                    + gic.distSize,
                HXMemoryMap.gicRedistributorBase..<HXMemoryMap
                    .gicRedistributorBase + gic.distSize,
            ]
        )

        // ---------------------------------------------------

        try hvVMMap(
            ram.base,
            ipa: HXMemoryMap.ramBase,
            size: ram.size,
            flags: HXPlatformMemoryFlags(
                HV_MEMORY_READ | HV_MEMORY_WRITE | HV_MEMORY_EXEC
            )
        )
        cpuManager = HXvCPUManager(smcccHandler: smcccHandler, mmio: mmio)
        cpuManager.addCPU(bootState: bootState, stackSize: 1 * hxPlatformMIB)

        // -------------------      DTB     ------------------
        let dtb = HXDTBNode(
            "",
            props: [
                ("compatible", .string("hx,virt")),
                ("#address-cells", .u32(2)),
                ("#size-cells", .u32(2)),
                ("interrupt-parent", .refs([.ref("gic")])),
            ],
            children: [
                HXDTBNode(
                    "chosen",
                    props: [
                        (
                            "bootargs",
                            .string(
                                "earlycon=pl011,\(^~HXMemoryMap.uart0.lowerBound) console=ttyAMA0"
                            )
                        ),
                        (
                            "stdout-path",
                            .string("/pl011@\(^~~HXMemoryMap.uart0.lowerBound)")
                        ),
                    ],
                ),
                HXDTBNode(
                    "memory@\(^~~HXMemoryMap.ramBase)",
                    props: [
                        ("device_type", .string("memory")),
                        (
                            "reg",
                            .cells(
                                [
                                    UInt32(HXMemoryMap.ramBase >> 32),
                                    UInt32(
                                        truncatingIfNeeded: HXMemoryMap.ramBase
                                    ),
                                    UInt32(ram.size >> 32),
                                    UInt32(truncatingIfNeeded: ram.size),
                                ]
                            )
                        ),
                    ]
                ),
                HXDTBNode(
                    "psci",
                    props: [
                        (
                            "compatible",
                            .strings(["arm,psci-1.0", "arm,psci-0.2"])
                        ),
                        ("method", .string("hvc")),
                    ]
                ),
                cpuManager.getDTB(),
                HXDTBNode(
                    "interrupt-controller@\(^~~HXMemoryMap.gicDistributorBase)",
                    label: "gic",
                    props: [
                        ("compatible", .string("arm,gic-v3")),
                        ("#interrupt-cells", .u32(3)),
                        ("interrupt-controller", .empty),
                        (
                            "reg",
                            .cells([
                                // TODO: account redistSize * vCPUs
                                UInt32(HXMemoryMap.gicDistributorBase >> 32),
                                UInt32(
                                    truncatingIfNeeded: HXMemoryMap
                                        .gicDistributorBase
                                ),
                                UInt32(gic.distSize >> 32),
                                UInt32(truncatingIfNeeded: gic.distSize),
                                UInt32(HXMemoryMap.gicRedistributorBase >> 32),
                                UInt32(
                                    truncatingIfNeeded: HXMemoryMap
                                        .gicRedistributorBase
                                ),
                                UInt32(gic.redistSize >> 32),
                                UInt32(truncatingIfNeeded: gic.redistSize),
                            ])
                        ),
                    ]
                ),
                HXDTBNode(
                    "timer",
                    props: [
                        ("compatible", .string("arm,armv8-timer")),
                        (
                            "interrupts",
                            .cells([
                                1, 13, 4,
                                1, 14, 4,
                                1, 11, 4,
                                1, 10, 4,
                            ])
                        ),
                    ]
                ),
                HXDTBNode(
                    "clock-24m",
                    label: "apb_clk",
                    props: [
                        ("compatible", .string("fixed-clock")),
                        ("#clock-cells", .u32(0)),
                        ("clock-frequency", .u32(2400_0000)),
                        ("clock-output-names", .string("apb_pclk")),
                    ]
                ),
                HXDTBNode(
                    "pl011@\(^~~HXMemoryMap.uart0.lowerBound)",
                    props: [
                        ("compatible", .strings(["arm,pl011", "arm,primecell"])),
                        (
                            "reg",
                            .cells([
                                UInt32(HXMemoryMap.uart0.lowerBound >> 32),
                                UInt32(
                                    truncatingIfNeeded: HXMemoryMap.uart0
                                        .lowerBound
                                ),
                                UInt32(HXMemoryMap.uart0.count >> 32),
                                UInt32(
                                    truncatingIfNeeded: HXMemoryMap.uart0.count
                                ),
                            ])
                        ),
                        ("interrupts", .cells([0, 1, 4])),
                        ("clocks", .refs([.ref("apb_clk"), .ref("apb_clk")])),
                        ("clock-names", .strings(["uartclk", "apb_pclk"])),
                    ]
                ),
            ]
        )
        let dtb_serializer = try HXDTBSerializer(dtbRoot: dtb, bootCPU: 0)
        let dtb_serialized = dtb_serializer.serialize()
        try Data(dtb_serialized).write(to: URL(filePath: "./hx-generated.dtb"))
        try copyToMemory(offset: Int(bootState.x0 - HXMemoryMap.ramBase), data: dtb_serialized)
    }

    deinit {
        do {
            try hvVMDestroy()
        } catch {
            assertionFailure("Failed to destroy VM: \(error)")
        }
    }

    public func consoleReceive(_ bytes: some Collection<UInt8>) throws -> Int {
        try uartPL011.receive(bytes)
    }

    public func copyToMemory(offset: Int, data: some ContiguousBytes) throws {
        try ram.copyToMemory(offset: offset, data: data)
    }

    public func start() {
        do {
            try cpuManager.start(id: 0)
        } catch {
            hxLogGuestError(
                "cpu manager threw exception \(error), but cpu 0 should be initialized!"
            )
            fatalError()
        }
    }

    public func wait() -> HXShutdownReason? {
        do {
            return try cpuManager.wait(id: 0)
        } catch {
            hxLogGuestError(
                "cpu manager threw exception \(error), but cpu 0 should be initialized!"
            )
            fatalError()
        }
    }

    public func requestShutdown(reason: HXShutdownReason) throws {
        hxLogGuestInfo("Shutdown requested for guest...")
        try cpuManager.shutdownAll(reason: reason)
    }
}
