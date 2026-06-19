# Ascon Hardware Accelerator Verification & Firmware Environment

## Overview
This repository contains the functional verification environment and firmware source code for the Ascon multi-mode hardware accelerator (AEAD, HASH, MAC, PRF) integrated into a RISC-V SoC via the Wishbone bus. 

The verification strategy is divided into two main phases:
1.  **Block-level Functional Verification**: A data-driven testbench using pre-calculated test vectors.
2.  **SoC-level Co-verification**: Hardware/Software integration testing using cross-compiled C firmware running on the RISC-V Steel Core.

---

## 1. Firmware Compilation (C to HEX)

To simulate the SoC-level integration, the C firmware (containing the HAL APIs and test routines) must be cross-compiled into machine code (Hex format) to be loaded into the simulation ROM.

### Prerequisites
* **RISC-V GNU Compiler Toolchain**: Ensure `riscv64-unknown-elf-gcc` is installed and added to your system's PATH.

### Compilation Steps
The firmware is written in C, utilizing custom Hardware Abstraction Layer (HAL) APIs (e.g., `ascon_all_aead_encrypt_packet`, `ascon_all_hash_packet`) to interact with the hardware via Memory-Mapped I/O (MMIO).

1.  Navigate to the `/software` directory containing your C source files.
2.  Use the RISC-V GCC toolchain to compile the C code.
3.  Extract the binary/hex format from the compiled ELF file. 


---

## 2. RTL Functional Verification (Block-level Testbench)

The block-level testbench is designed for automated, data-driven verification. It reads test scenarios from an external text file and automatically compares the hardware's output against the expected reference model.

### Test Vector Structure (`vectors.txt`)
The testbench relies on a file named `vectors.txt`. Each line in this file represents a complete test case, formatted as hexadecimal strings with clearly separated fields:

**For AEAD Mode:**
`[Mode] [Key] [Nonce] [Num AD] [AD] [Num PT] [PT] [Expected Tag]`

**For HASH Mode:**
`[Num Data Blocks] [Data] [Expected Hash]`

**For MAC/PRF Mode:**
`[Key] [t_length] [Num Data Blocks] [Data] [Expected Tag/Output]`

### Running the Simulation
The environment is built to run on standard RTL simulators (e.g., ModelSim).
1.  Ensure `vectors.txt` is located in the exact same directory as your simulation project.
2.  The Verilog testbench uses the `$fscanf` and `$feof` system tasks to read `vectors.txt` line by line.
3.  The testbench automatically injects the parameters (Key, Nonce, Data) into the Ascon core, waits for the `valid_out` flag, and compares the generated output with the expected data from the text file.
4.  Simulation results, including PASS/FAIL metrics and functional coverage, will be printed directly to the simulator's terminal transcript.
