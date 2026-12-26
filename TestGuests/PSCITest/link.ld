ENTRY(_start)

SECTIONS
{
    . = 0x40000000; /* HX load address */
    
    .text : {
        KEEP(*(.text.boot)) /* _start first, so it sits at the load address */
        *(.text*)
    }
    
    .rodata : { *(.rodata*) }
    .data : { *(.data*) }
    .bss : { *(.bss*) *(COMMON) }
    
    /DISCARD/ : { *(.comment*) *(.note*) }
}
