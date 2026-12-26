//
//  PSCI32.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 14/11/26.
//

class HXPSCI32: HXStandardSecureCall {
    func handleStandardSecureCall(_ call: HXSMCCCCall) throws -> HXSMCCCCallResult {
        return switch call.functionNumber {
        case 0x00:
                .values(x0: 0x00010001)
        case 0x08:
                .noReturn(.systemOff)
        case 0x09:
                .noReturn(.systemReset)
        default:
                HXSMCCCCallResultNotSupported
        }
    }
}
