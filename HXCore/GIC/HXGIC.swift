//
//  HXGIC.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 3/12/26.
//

import HXPlatform

class HXGIC {
    let gicConfig: HXPlatformGICConfig
    let distSize: UInt64
    let redistSize: UInt64

    init() throws {
        gicConfig = hvGICConfigCreate()

        try hvGICConfigSetDistributorBase(config: gicConfig, base: 0x0800_0000)
        try hvGICConfigSetRedistributorBase(config: gicConfig, base: 0x080A_0000)
        try hvGICCreate(config: gicConfig)
        
        distSize = UInt64(try hvGICGetDistributorSize())
        redistSize = UInt64(try hvGICGetRedistributorSize())
    }
}
