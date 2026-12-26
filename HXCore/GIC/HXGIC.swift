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

        try hvGICConfigSetDistributorBase(config: gicConfig, base: HXMemoryMap.gicDistributorBase)
        try hvGICConfigSetRedistributorBase(
            config: gicConfig, base: HXMemoryMap.gicRedistributorBase)
        try hvGICCreate(config: gicConfig)

        distSize = UInt64(try hvGICGetDistributorSize())
        redistSize = UInt64(try hvGICGetRedistributorSize())
    }
}
