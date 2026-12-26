//
//  main.swift
//  HXCLI
//
//  Created by MD Gaziur Rahman Noor on 7/11/26.
//

import ArgumentParser
import Foundation
import HXCore
import HXPlatform

// Same operator from HXCore: returns Hex representation
prefix operator ^~

extension BinaryInteger {
    static prefix func ^~ (value: Self) -> String {
        return "0x" + String(value, radix: 16)
    }
}

struct HexAddress: ExpressibleByArgument {
    let value: UInt64
    
    init(_ value: UInt64) { self.value = value }
    
    init?(argument: String) {
        guard let value = UInt64(String(argument.trimmingPrefix("0x")), radix: 16) else {
            return nil
        }
        
        self.value = value
    }
    
    var defaultValueDescription: String { "0x" + String(value, radix: 16) }
}


struct ByteSize: ExpressibleByArgument {
    let value: UInt64

    init(_ value: UInt64) { self.value = value }

    init?(argument: String) {
        var text = argument.uppercased()

        // Allow an optional trailing "B" ("64MB" == "64M").
        if text.hasSuffix("B") { text.removeLast() }

        let shift: UInt64
        switch text.last {
        case "K": shift = 10
        case "M": shift = 20
        case "G": shift = 30
        case "T": shift = 40
        default:  shift = 0
        }
        if shift != 0 { text.removeLast() }

        guard !text.isEmpty, let number = UInt64(text) else { return nil }

        let (bytes, overflow) = number.multipliedReportingOverflow(by: 1 << shift)
        guard !overflow else { return nil }

        value = bytes
    }

    var defaultValueDescription: String {
        let units: [(UInt64, String)] = [(40, "T"), (30, "G"), (20, "M"), (10, "K")]
        for (shift, suffix) in units where value != 0 && value % (1 << shift) == 0 {
            return "\(value >> shift)\(suffix)"
        }
        return "\(value)"
    }
}

@main
struct HX: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "hx",
        abstract: "Run a guest under the HX hypervisor."
    )
    
    @Option(help: "Flat binary to load.")
    var guest: String?
    
    @Option(help: "Linux arm64 Image(uncompressed).")
    var kernel: String?
    
    @Option(help: "Guest ram size, e.g. 64M or 1G.")
    var ram: ByteSize = ByteSize(UInt64(512 * hxMIB))
    
    @Option(help: "Number of CPUs")
    var cpus: Int = 1
    
    @Flag(help: "Disable reboot")
    var noReboot = false
    
    func validate() throws {
        if kernel != nil && guest != nil {
            throw ValidationError("Only one of --kernel and --guest can be set.")
        }
        
        if kernel == nil && guest == nil {
            throw ValidationError("At least one of --kernel and --guest must be set.")
        }
        
        guard (1...8).contains(cpus) else {
            throw ValidationError("--cpus must be between 1 and 8.")
        }
        
        guard ram.value % 0x4000 == 0 else {
            throw ValidationError("--ram must be a multiple of 16K.")
        }
    }
    
    private func openFile(url: String) throws -> Data {
        let bytes: Data
        let url = URL(filePath: url)
        
        do {
            bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw ValidationError("cannot read from '\(url)': \(error.localizedDescription)")
        }
        
        return bytes
    }
    
    func run() throws {
        var original = termios()
        let isTTY = isatty(STDIN_FILENO) != 0
        if isTTY {
            tcgetattr(STDIN_FILENO, &original)
            var raw = original
            raw.c_lflag &= ~tcflag_t(ICANON | ECHO | ISIG | IEXTEN)
            raw.c_iflag &= ~tcflag_t(ICRNL | IXON)
            tcsetattr(STDIN_FILENO, TCSANOW, &raw)
        }
        defer {
            if isTTY {
                tcsetattr(STDIN_FILENO, TCSANOW, &original)
            }
        }
        
        let bytes: Data
        let bootState: HXvCPUBootState
        let ramBase = HXMemoryMap.ramBase
        
        if let guest {
            bytes = try openFile(url: guest)
            bootState = HXvCPUBootState(pc: ramBase, x0: 0x0)
        } else if let kernel {
            bytes = try openFile(url: kernel)
            let kernelLoader = try HXLinuxLoader(bytes)
            bootState = kernelLoader.getBootState(ramAddress: ramBase)
        } else {
            fatalError("bug in HX.validate(): both guest and kernel are nil")
        }
        
        var exitRequested = false
        while true {            
            if exitRequested {
                throw ExitCode(0)
            }

            let hxCore = try HXCore(hostMemorySize: Int(ram.value), bootState: bootState)
            
            let inputQueue = DispatchQueue(label: "hx.stdin")
            var pending: [UInt8] = []
            var sawEscape = false

            let source = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: inputQueue)
            source.setEventHandler {
                var buf = [UInt8](repeating: 0, count: 256)
                let n = read(STDIN_FILENO, &buf, buf.count)
                guard n > 0 else {
                    source.cancel();
                    return
                }
                
                for byte in buf.prefix(n) {
                    if sawEscape {
                        sawEscape = false
                        if byte == UInt8(ascii: "x") {
                            do {
                                try hxCore.requestShutdown(reason: .powerOff)
                            } catch {
                                print("HXCLI: Failed to request shutdown: \(error)")
                            }
                            exitRequested = true
                            return
                        }
                        if byte == 0x01 {
                            pending.append(0x01)
                        }
                        continue
                    }
                    
                    if byte == 0x01 {
                        sawEscape = true
                        continue
                    }
                    pending.append(byte)
                }
                
                do {
                    let taken = try hxCore.consoleReceive(pending)
                    pending.removeFirst(taken)
                } catch {
                    print("console input: \(error)")
                    do {
                        try hxCore.requestShutdown(reason: .powerOff)
                    } catch {
                        print("HXCLI: Failed to request shutdown: \(error)")
                    }
                    exitRequested = true
                }
            }
            source.resume()
            
            print("copying guest... offset: \(^~Int(bootState.pc - ramBase)) pc: \(^~bootState.pc)")
            try hxCore.copyToMemory(offset: Int(bootState.pc - ramBase), data: bytes)
            
            print("Starting HX guest...")
            hxCore.start()
            
            print("Waiting for return code...")
            let exitReason = hxCore.wait()
            source.cancel()
            
            guard let exitReason else {
                print("ERROR: unknown guest exit (did it even run?)")
                throw ExitCode(Int32(HXShutdownReason.error(code: 1).toNumericReason()))
            }
            
            if case .reset = exitReason, !noReboot {
                print("Guest requested restart, continuing...")
                continue
            }
            
            print("Guest exited with reason: \(exitReason)")
            throw ExitCode(Int32(exitReason.toNumericReason()))
        }
    }
}
