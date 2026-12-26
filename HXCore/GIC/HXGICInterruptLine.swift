//
//  HXInterruptLine.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 21/11/26.
//

import HXPlatform

final class HXGICInterruptLine: Sendable {
    let intId: UInt32

    init(intId: UInt32) {
        // TODO: ensure gic interrupt range check
        self.intId = intId
    }
    
    func set(_ level: Bool) throws {
        try hvGICSetSPI(intId: intId, level: level)
    }
}
