LLVM := /opt/homebrew/opt/llvm/bin
LLD  := /opt/homebrew/opt/lld/bin

all: build/uart-test.bin

build/%.bin: %.S link.ld
	mkdir -p build
	$(LLVM)/clang --target=aarch64-none-elf -nostdlib -c $< -o build/$*.o
	$(LLD)/ld.lld -T link.ld build/$*.o -o build/$*.elf
	$(LLVM)/llvm-objcopy -O binary build/$*.elf $@

clean:
	rm -rf build

.PHONY: all clean
