ENTRY(_start)

SECTIONS
{
    . = 0x40000000;          /* must match where HX loads the binary and sets PC */

    .text : {
        KEEP(*(.text.boot))  /* _start first, so it sits at the load address */
        *(.text*)
    }
    .rodata : { *(.rodata*) }
    .data   : { *(.data*) }
    .bss    : { *(.bss*) *(COMMON) }

    /DISCARD/ : { *(.comment) *(.note*) }
}
