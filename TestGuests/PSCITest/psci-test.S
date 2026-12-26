;
//  psci-test.S
//  hx
//
//  Created by MD Gaziur Rahman Noor on 14/11/26.
//

.section .text.boot, "ax"
.global _start

_start:
    // Test 1: PSCI_VERSION -> expected 0x00010001: v1.1
    mov x28, #1
    ldr w0, =0x84000000
    hvc #0
    mov x19, x0
    ldr w1, =0x00010001
    cmp w0, w1
    b.ne fail
    
    // Test 2: unimplemented PSCI function -> NOT_SUPPORTED -1
    mov x28, #2
    ldr w0, =0x8400001F
    hvc #0
    mov x20, x0
    cmn w0, #1
    b.ne fail
    
    // Test 3: yielding call (bit 31 clear) -> router must return -1
    mov x28, #3
    ldr w0, =0x04000000
    hvc #0
    mov x21, x0
    cmn w0, #1
    b.ne fail
    
    // Test 4: non-zero HVC immediate -> router must return -1
    mov x28, #4
    ldr w0, =0x84000000
    hvc #1
    mov x22, x0
    cmn w0, #1
    b.ne fail
    
    // Test 5: MBZ bit 16 set -> router must return -1
    mov x28, #5
    ldr w0, =0x84010000
    hvc #0
    mov x23, x0
    cmn w0, #1
    b.ne fail
    
    // All passed
    mov x28, #0
    ldr w0, =0x84000008
    hvc #0
    b .
    
fail:
    ldr w0, =0x84000009
    hvc #0
    b .
    
    .ltorg
