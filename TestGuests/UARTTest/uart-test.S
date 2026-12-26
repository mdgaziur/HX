    .equ UART, 0x09000000

    // expect: compare w2 with a constant, fail with test number n
    .macro expect n, imm
        mov  x28, #\n
        ldr  w9, =\imm
        cmp  w2, w9
        b.ne fail
    .endm

    .section .text.boot, "ax"
    .global _start
_start:
    ldr  x1, =UART

    adr  x0, msg_start
    bl   puts

    // 1: FR with nothing received = TXFE | RXFE
    ldr  w2, [x1, #0x18]
    expect 1, 0x90

    // 2: writing DR sets RIS.TX (bit 5)
    mov  w3, #'.'
    str  w3, [x1, #0x00]
    ldr  w2, [x1, #0x3C]
    and  w2, w2, #0x20
    expect 2, 0x20

    // 3: ICR clears RIS.TX
    mov  w3, #0x20
    str  w3, [x1, #0x44]
    ldr  w2, [x1, #0x3C]
    and  w2, w2, #0x20
    expect 3, 0

    // 4: MIS = RIS & IMSC
    mov  w3, #0x20
    str  w3, [x1, #0x38]        // unmask TX
    mov  w3, #'.'
    str  w3, [x1, #0x00]        // raise TX again
    ldr  w2, [x1, #0x40]
    expect 4, 0x20
    str  wzr, [x1, #0x38]       // mask everything (also tests a store of WZR)
    ldr  w2, [x1, #0x40]
    expect 5, 0

    // 6–10: write all ones, read back only the real register width
    ldr  w3, =0xFFFFFFFF
    str  w3, [x1, #0x24]        // IBRD: 16 bits
    ldr  w2, [x1, #0x24]
    expect 6, 0xFFFF
    str  w3, [x1, #0x28]        // FBRD: 6 bits
    ldr  w2, [x1, #0x28]
    expect 7, 0x3F
    str  w3, [x1, #0x38]        // IMSC: 11 bits
    ldr  w2, [x1, #0x38]
    expect 8, 0x7FF
    str  wzr, [x1, #0x38]
    mov  w3, #0x70              // LCR_H: FEN | 8-bit words
    str  w3, [x1, #0x2C]
    ldr  w2, [x1, #0x2C]
    expect 9, 0x70
    ldr  w2, [x1, #0x18]        // FR unaffected by FIFO enable
    expect 10, 0x90

    // 11–12: ID registers
    ldr  w2, [x1, #0xFE0]
    expect 11, 0x11
    ldr  w2, [x1, #0xFFC]
    expect 12, 0xB1

    // 13–14: empty DR and unknown offset read as zero
    ldr  w2, [x1, #0x00]
    expect 13, 0
    ldr  w2, [x1, #0x08]
    expect 14, 0

    // 15: byte load (size handling)
    ldrb w2, [x1, #0x18]
    expect 15, 0x90

    // 16: sign-extending byte load into X: 0x90 → 0xFFFF_FFFF_FFFF_FF90
    mov  x28, #16
    ldrsb x2, [x1, #0x18]
    mov  x9, #-0x70
    cmp  x2, x9
    b.ne fail

    // 17: sign-extending byte load into W: upper half must be zero
    mov  x28, #17
    ldrsb w2, [x1, #0x18]
    ldr  x9, =0xFFFFFF90
    cmp  x2, x9
    b.ne fail

    // 18: RSR reads zero, ECR write accepted
    str  wzr, [x1, #0x04]
    ldr  w2, [x1, #0x04]
    expect 18, 0

    adr  x0, msg_pass
    bl   puts
    ldr  w0, =0x84000008        // SYSTEM_OFF = pass
    hvc  #0
    b    .

fail:
    adr  x0, msg_fail
    bl   puts
    mov  x5, #10
    udiv x6, x28, x5            // tens digit
    msub x7, x6, x5, x28        // ones digit
    add  w6, w6, #'0'
    add  w7, w7, #'0'
    str  w6, [x1, #0x00]
    str  w7, [x1, #0x00]
    mov  w6, #'\n'
    str  w6, [x1, #0x00]
    ldr  w0, =0x84000009        // SYSTEM_RESET = fail
    hvc  #0
    b    .

msg_fail:  .asciz " FAIL #"

// puts: print NUL-terminated string at x0. Clobbers x0, w3, w4.
puts:
    ldrb w3, [x0], #1           // RAM load; post-increment is fine here
    cbz  w3, 1f
2:  ldr  w4, [x1, #0x18]
    tbnz w4, #5, 2b             // wait while TXFF
    str  w3, [x1, #0x00]
    b    puts
1:  ret

msg_start: .asciz "UART test: "
msg_pass:  .asciz " PASS\n"
msg_fail:  .asciz " FAIL\n"

    .ltorg
