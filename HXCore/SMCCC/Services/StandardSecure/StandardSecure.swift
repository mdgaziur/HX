//
//  StandardSecure.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 13/11/26.
//

protocol HXStandardSecureCall {
    func handleStandardSecureCall(_ call: HXSMCCCCall) throws -> HXSMCCCCallResult;
}

struct HXSMCCCStandardSecureService: HXSMCCCService {
    var svcIndex: Int = 4
    
    func handleSMCCCServiceCall(_ call: HXSMCCCCall) throws -> HXSMCCCCallResult {
        return switch call.functionNumber {
        case 0x00...0x1F:
            try HXPSCI32().handleStandardSecureCall(call)
        default:
            HXSMCCCCallResultNotSupported
        }
    }
}
