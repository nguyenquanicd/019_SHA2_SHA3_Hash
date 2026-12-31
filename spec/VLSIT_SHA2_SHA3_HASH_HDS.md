---
document_type: asic_ip_design_specification
document_id: "SHA2-SHA3-HASH-SPEC"
title: "SHA2 SHA3 Hash Design Specification"
ip_name: "SHA2 SHA3 Hash"
version: "0.10"
status: "Draft"
language: "SystemVerilog IEEE 1800-2017"
rtl_rules: "VLSIT_RTL_Design_Rule.md"
csr_spec: "VLSIT_SHA2_SHA3_HASH_CSR.xlsx"
---

# SHA2 SHA3 Hash Design Specification

> **Purpose:** Normative design contract for architecture, RTL, verification, DFT, and physical integration of this IP.
>
> Mark inapplicable sections **N/A (clock, reset or static input has no idle value)** with a reason. **TBD** appears only with its technical impact and the decision needed, recorded in [Assumptions, dependencies, and decisions](#20-assumptions-dependencies-and-decisions).
>
> Requirement terms: **shall** = mandatory and testable; **should** = recommended; **may** = optional. Every mandatory requirement has a stable REQ-<AREA>-<NNN> identifier and a verification method.

## Document map

1. [Purpose, scope, and product context](#1-purpose-scope-and-product-context)
2. [Normative references and precedence](#2-normative-references-and-precedence)
3. [Requirements and traceability](#3-requirements-and-traceability)
4. [Features and configurations](#4-features-and-configurations)
5. [Architecture](#5-architecture)
6. [External interfaces and ports](#6-external-interfaces-and-ports)
7. [Clock, reset, and power](#7-clock-reset-and-power)
8. [Parameters and elaboration configurations](#8-parameters-and-elaboration-configurations)
9. [Data representation and arithmetic](#9-data-representation-and-arithmetic)
10. [Detailed functional behavior](#10-detailed-functional-behavior)
11. [Register and programming model (CSR from workbook)](#11-register-and-programming-model)
12. [Error handling and recovery](#12-error-handling-and-recovery)
13. [Performance, power, and area](#13-performance-power-and-area)
14. [RTL implementation contract](#14-rtl-implementation-contract)
15. [Verification specification](#15-verification-specification)
16. [DFT and testability](#16-dft-and-testability)
17. [Physical design and timing integration](#17-physical-design-and-timing-integration)
18. [Security, safety, and reliability](#18-security-safety-and-reliability)
19. [Requirement-to-verification traceability](#19-requirement-to-verification-traceability)
20. [Assumptions, dependencies, and decisions](#20-assumptions-dependencies-and-decisions)
21. [Glossary](#21-glossary)
22. [References used to shape this template](#22-references-used-to-shape-this-template)

## 1. Purpose, scope, and product context

### 1.1 Purpose and scope

The IP computes cryptographic hash digests of byte streams with the SHA-2 family (FIPS 180-4) and the SHA-3 family with the extendable-output functions (FIPS 202). Which algorithms exist in the silicon, how many rounds each core computes per clock cycle, how many messages are in progress at the same time, and which security options are present are chosen by elaboration parameters (section 8), so that each product gets the smallest design that meets its need. Software or an external DMA controller streams the message into an AXI4 window, gives a final command, and reads the digest from a second AXI4 window; a register block on APB4 controls the IP.

**Included:** SHA-224, SHA-256, SHA-384, SHA-512, SHA-512/224, SHA-512/256, SHA3-224, SHA3-256, SHA3-384, SHA3-512, SHAKE128 and SHAKE256 as twelve independent elaboration choices; message padding by the IP; up to 16 interleaved messages with stored state; AXI4 subordinate message and digest windows (32, 64 or 128 bit); APB4 register block built by APB-CSR-Generator; optional external DMA handshake; optional first-order masking of the Keccak core; optional fault detection (duplicate core, parity, recompute); state clearing; interrupts and an alarm output; optional asynchronous clock between the APB register interface and the core.

**Excluded:** keyed constructions built on the hash (HMAC, KMAC, cSHAKE, TupleHash, ParallelHash of NIST SP 800-185, key derivation); public-key signature verification (the IP supplies the digest only); bit-granular messages (the IP accepts whole bytes); SHA-512/t for t other than 224 and 256; SHA-1 and MD5; true random number generation (the masked core takes entropy or a seed from outside); a DMA controller; protection against physical attacks other than the first-order masking of section 18; the key and digest storage of the system.

### 1.2 Deployment assumptions

| Item | Specification |
|---|---|
| Target SoC / product class | Security-sensitive embedded SoC (secure boot ROM, storage controller); see 1.4. ASM-001 |
| Technology / library assumptions | Standard-cell ASIC; technology and library are not chosen. Contexts may use flip-flops or an SRAM macro (`PARA_CTX_MEM`). ASM-002 |
| Operating modes and workload | Streams of bytes up to 2^61 - 1 bytes per message; one to sixteen messages in progress; core clock assumed at 500 MHz for sizing only (ASM-003) |
| Security / privilege context | The AXI4 windows carry no privilege attribute; the APB register block can reject non-secure accesses with `i_protect_en` (11.4). The system decides who may reach each window |
| External dependencies | AXI4 manager or DMA controller, APB4 manager, optional external DMA handshake (4-phase), optional entropy source, clock and reset controller |

### 1.3 Feature summary

| Feature ID | Feature | Required / optional | Configuration condition | Requirements |
|---|---|---|---|---|
| FEAT-001 | SHA-2 family: SHA-224, SHA-256 (64-round, 512-bit block core) and SHA-384, SHA-512, SHA-512/224, SHA-512/256 (80-round, 1024-bit block core) | Optional per algorithm | `PARA_EN_SHA224` ... `PARA_EN_SHA512_256` | REQ-FUNC-001, REQ-FUNC-003 |
| FEAT-002 | SHA-3 family and SHAKE128 / SHAKE256 (Keccak-f[1600], 24 rounds) | Optional per algorithm | `PARA_EN_SHA3_224` ... `PARA_EN_SHAKE256` | REQ-FUNC-001, REQ-FUNC-003, REQ-FUNC-007 |
| FEAT-003 | Algorithm selection at elaboration, with removal of unused logic | Required | At least one `PARA_EN_*` is 1 | REQ-FUNC-002, REQ-PARAM-001 |
| FEAT-004 | Round unrolling and pipeline registers per core | Optional | `PARA_S256_UNR`, `PARA_S512_UNR`, `PARA_KEC_UNR`, `PARA_*_PIPE` | REQ-PERF-001, REQ-PERF-002, REQ-PERF-003 |
| FEAT-005 | Interleaved messages with stored state (contexts) | Required (1 to 16) | `PARA_CTX_N`, `PARA_CTX_MEM` | REQ-FUNC-006 |
| FEAT-006 | AXI4 subordinate message window and digest window | Required | `PARA_AXI_DW` 32 / 64 / 128 | REQ-IF-001, REQ-IF-002 |
| FEAT-007 | IP-side padding of the last block | Required | Always present | REQ-FUNC-004, REQ-FUNC-005 |
| FEAT-008 | External DMA 4-phase handshake | Optional | `PARA_DMA` | REQ-IF-004 |
| FEAT-009 | First-order masking of the Keccak core (2 shares) | Optional | `PARA_MASK`, `PARA_SEED_SRC` | REQ-SEC-003 |
| FEAT-010 | Fault detection: duplicate sequencer and cores, parity, recompute, with responses; always on when built; self-test of every checker | Optional per mechanism | `PARA_FAULT_DUP`, `PARA_FAULT_PAR`, `PARA_FAULT_REDO`, `PARA_FAULT_ON` | REQ-SEC-002 |
| FEAT-011 | Clearing of state, FIFOs and idle core registers | Optional | `PARA_ZERO` | REQ-SEC-001 |
| FEAT-012 | APB4 register block, interrupts, alarm output, asynchronous register clock | Required | `PARA_CSR_ASYNC` | REQ-REG-001, REQ-INT-001, REQ-CLK-001 |
| FEAT-013 | Target safety level of the fault detection: ASIL B or ASIL D set of mechanisms with one parameter | Optional | `PARA_ASIL_TARGET` | REQ-SEC-008 to REQ-SEC-012 |

### 1.4 Real-world applications of the features

The two applications below were named by the user on 2026-11-09 (the classes, "secure boot and firmware signature check" and "integrity of banking storage data"). The named systems, example products and the figures marked ASM are proposals of the author, not user statements, and are recorded in section 20 for confirmation.

| Feature ID | Real-world application (named system, example product) | What the application needs from the feature | Typical values | Consequence if missing or wrong | Requirements | Source |
|---|---|---|---|---|---|---|
| FEAT-001 | Secure-boot ROM of a bank payment terminal SoC that hashes the 4 MiB firmware image with SHA-256 or SHA-384 before it verifies the signature (ECDSA P-256 / P-384) | Standard digest that a signature verifier can consume, computed in a fixed boot time | 4 MiB image, 5 ms limit | A wrong digest rejects good firmware or accepts altered firmware; a digest that is too slow breaks the boot-time budget | REQ-FUNC-003, REQ-PERF-001 | User answer 2026-11-09 (class); ASM-004 (product) |
| FEAT-002 | Integrity tag of ledger blocks in the storage controller of a core-banking data store (SHA3-256 of each 4 KiB block, SHAKE256 for a variable-length checksum) | Newer hash family with no length-extension weakness, and variable output length | 4 KiB blocks, 32 B digest, SHAKE256 output 32 to 64 B | A weaker hash allows a forged block to match its tag; a fixed length output cannot serve the variable tag | REQ-FUNC-003, REQ-FUNC-007 | User answer 2026-11-09 (class); ASM-004 |
| FEAT-003 | One IP serves a boot ROM (SHA-256 and SHA-384 only) and a storage controller (SHA-3 only) from the same source | A product removes the algorithms it never uses to save area | 1 of 12 to 12 of 12 algorithms | A fixed full IP wastes area in every product; an unused core left in a certified boot ROM enlarges the attack surface | REQ-FUNC-002, REQ-PARAM-001 | User answer 2026-11-09 |
| FEAT-004 | Boot ROM that must hash 4 MiB in 5 ms, storage controller that hashes at 8 Gbit/s | Rounds per cycle and pipeline depth chosen from the throughput and the clock | At least 6.71 Gbit/s (boot); at least 8 Gbit/s (storage) | Too few rounds per cycle misses 5 ms; too many waste area | REQ-PERF-001, REQ-PERF-002 | User answer 2026-11-09 (requirement numbers) |
| FEAT-005 | Storage controller that hashes several host streams at once without waiting for each to finish | Interleaved messages whose state is stored while another message runs | 4 to 16 messages | Without stored contexts one slow stream blocks all other streams | REQ-FUNC-006 | User answer 2026-11-09 (contexts by parameter) |
| FEAT-006 | CPU, DMA controller or crypto-engine manager of an AXI4 interconnect writes the message and reads the digest | Standard memory-mapped windows with bursts | 64-bit data, bursts up to 256 beats | A bus the manager cannot use needs an extra adapter that costs area and latency | REQ-IF-001, REQ-IF-002 | User answer 2026-11-09 |
| FEAT-007 | Software that streams a firmware image without knowing the padding rules | The IP adds the 0x80 byte, zeros and the length field | Message length 0 to 2^61 - 1 bytes | Software padding errors give a wrong digest that looks valid | REQ-FUNC-004, REQ-FUNC-005 | User answer 2026-11-09 (padding) |
| FEAT-008 | Boot ROM DMA that copies the image from flash to the IP and the digest to RAM without the CPU | Request and acknowledge handshake with burst size | Bursts of 16 words | Without it the CPU polls the FIFO and cannot meet 5 ms | REQ-IF-004 | User answer 2026-11-09 (DMA) |
| FEAT-009 | SHA-3 based integrity tags over key-dependent data in a payment terminal that sits in a customer-accessible place | Resistance of the Keccak state to first-order power analysis | 2 shares, 1600 fresh bits per round | A key-dependent intermediate state leaks through the power trace | REQ-SEC-003 | User answer 2026-11-09 (masking); ASM-004 |
| FEAT-010 | Payment terminal whose digest check must not be bypassed by a fault injection (voltage glitch) | Detect a corrupted round and refuse the digest | One detected fault leads to gate, lock, clear and alarm within 2 clock cycles of the registered mismatch (OP-011) | A glitch yields a wrong digest that passes the check | REQ-SEC-002 | User answer 2026-11-09 (fault detection) |
| FEAT-011 | Boot ROM that must not leave message words in idle registers when control passes to firmware | Zero state, FIFOs and idle core registers | State cleared within 3 cycles after the read of the last digest word (ASM-005, DEC-021) | Message-dependent data stays in the registers after boot | REQ-SEC-001 | User answer 2026-11-09 (zeroing); ASM-005 |
| FEAT-012 | Boot firmware that programs the IP and waits for completion | Registers, one interrupt, an alarm pin to the security monitor | One `o_irq` and one `o_alarm` output; 9 event types; 19 registers | Without interrupts firmware polls and wastes boot time | REQ-REG-001, REQ-INT-001 | User answer 2026-11-09 (interrupts) |

## 2. Normative references and precedence

### 2.1 Normative references

| Ref ID | Document and revision | Applicable clauses | Authority / notes |
|---|---|---|---|
| REF-001 | NIST FIPS PUB 180-4, Secure Hash Standard (SHS), August 2015 (converted copy `vlsit_sha_nist_fips180_4_secure_hash_standard.md` in the skill `md_doc`) | 1, 2.2, 3.2, 4.1.2 to 4.1.3, 4.2.2 to 4.2.3, 5.1.1 to 5.1.2, 5.3.2 to 5.3.6, 6.2, 6.4, 6.5, 6.6, 6.7 | Algorithm authority of SHA-224, SHA-256, SHA-384, SHA-512, SHA-512/224, SHA-512/256 |
| REF-002 | NIST FIPS PUB 202, SHA-3 Standard: Permutation-Based Hash and Extendable-Output Functions, August 2015 (converted copy `vlsit_sha_nist_fips202_sha3_shake.md`) | 3.2 to 3.4, 4, 5.1, 6.1, 6.2, 6.3, Appendix B.2 | Algorithm authority of SHA-3 and SHAKE. The Appendix A table of FIPS 202 was lost in conversion; the security strengths are read from the PDF (ASM-006) |
| REF-003 | VLSIT RTL Design Rules v2, VLSIT_RTL_Design_Rule.md (`reference/templates` of the skill `vlsit-asic-ip-microspec`) | All applicable rules | Mandatory RTL coding, hierarchy, reset, CDC, and naming baseline |
| REF-004 | IEEE 1800-2017 SystemVerilog | Synthesizable subset | Subject to REF-003 and the selected frontend support |
| REF-005 | VLSIT_SHA2_SHA3_HASH_CSR.xlsx in `csr/` of this folder (made with `vlsit_csr_tool.py` from `csr/sha_regs.json`) | Sheet `ASYNC_CSR` | Sole authority for the register interface, register map, fields, access types, and reset values (Section 11) |
| REF-006 | Arm IHI 0022 Issue H.c, AMBA AXI Protocol Specification (converted copy `vlsit_amba_axi_ihi0022hc.md`) | AXI4 subordinate: channels, burst types, response codes | Protocol authority for the message and digest windows |
| REF-007 | Arm IHI 0024 AMBA APB Protocol Specification, APB4 revision (converted copy in the skill `md_doc`) | APB4 completer | Protocol authority for the register interface |
| REF-008 | APB-CSR-Generator, version 3.5, commit 7230ab2 (`https://github.com/nguyenquanicd/APB-CSR-Generator`) | Register RTL generation | Builds the register block from REF-005 |
| REF-009 | OpenTitan HMAC and KMAC IP documentation (Apache-2.0) | Message FIFO, context save and restore, DOM masking | Design-idea reference only; no code copied (R-012). Evidence of silicon in section 20 (RES-001) |

### 2.2 Source-of-truth and conflict handling

1. REF-001 and REF-002 define the digests. A conflict between this document and them is resolved in favor of REF-001 and REF-002.
2. REF-006 and REF-007 define the AXI4 and APB4 behavior for the profiles of 6.3.
3. This specification defines the IP contract and remains consistent with REF-003.
4. REF-003 is the mandatory RTL coding, hierarchy, reset, CDC, and naming baseline; no local RTL exception.
5. REF-005 is the only place where CSRs are specified. This document names registers and fields but does not restate offsets, widths, types or reset values.
6. The protocol revision, role and optional-signal configuration are fixed in 6.3.
7. Conflicts are resolved through an explicit decision in section 20.

**Naming rule:** the default naming rule of vlsit-rtl-generator (VLSIT_RTL_Design_Rule.md v2, section 2), file `VLSIT_RTL_Design_Rule.md` of the skill `vlsit-asic-ip-microspec`, version v2 (rule R-026); it is not part of this repository. The user did not name another rule (ASM-007).

### 2.3 Compliance declaration

| Standard | Revision / profile | Role implemented | Options | Deviations |
|---|---|---|---|---|
| FIPS 180-4 | August 2015 | Hash function SHA-224/256/384/512/512-224/512-256 on whole bytes | Per-algorithm elaboration | Messages are limited to 2^61 - 1 bytes for all SHA-2 (the SHA-384/512 limit of 2^125 - 1 bytes is not used) (DEC-009) |
| FIPS 202 | August 2015 | SHA3-224/256/384/512, SHAKE128/256 on whole bytes | Per-algorithm elaboration; output length is open for SHAKE | The message suffix bits of FIPS 202 6.1 and 6.2 are added by the IP; bit-granular messages are not supported |
| AMBA AXI4 | IHI 0022 H.c, AXI4 (not AXI3, no AXI5) | Subordinate | INCR and FIXED bursts; AxLOCK, AxCACHE, AxPROT, AxQOS, AxREGION and user signals not implemented | WRAP bursts, narrow transfers and write strobes that are not all ones return SLVERR |
| AMBA APB | IHI 0024 APB4 | Completer (CSR block) | PSTRB, PPROT | Behavior of the generator (11.4) |

## 3. Requirements and traceability

| ID | Requirement using shall/should/may | Source | Applies to | Verification method |
|---|---|---|---|---|
| REQ-FUNC-001 | The IP shall compute SHA-224, SHA-256, SHA-384, SHA-512, SHA-512/224, SHA-512/256, SHA3-224, SHA3-256, SHA3-384, SHA3-512, SHAKE128 and SHAKE256 for every algorithm whose `PARA_EN_*` parameter is 1 | REF-001, REF-002 | All configurations | Simulation against NIST vectors |
| REQ-FUNC-002 | A parameter `PARA_EN_*` equal to 0 shall remove the logic that only that algorithm needs; a core is built only when at least one of its algorithms is enabled | User decision 2026-11-09 | All configurations | Synthesis area check; inspection of hierarchy |
| REQ-FUNC-003 | For every enabled algorithm and for the message lengths 0, 1, rate-1, rate, rate+1 and 2 x rate bytes the digest shall equal the value of REF-001 or REF-002 | REF-001, REF-002 | All configurations | Simulation with an independent model |
| REQ-FUNC-004 | The IP shall add the padding of REF-001 5.1 or REF-002 5.1 and the domain suffix of REF-002 6.1 or 6.2; software shall not write padding bytes | User decision 2026-11-09 | All configurations | Simulation |
| REQ-FUNC-005 | A message of zero bytes (init then final with no word written) shall give the digest of the empty message | REF-001, REF-002 | All configurations | Simulation |
| REQ-FUNC-006 | The IP shall keep `PARA_CTX_N` messages in progress at the same time; words of different messages written in any order shall give the same digests as if each message ran alone | User decision 2026-11-09 | `PARA_CTX_N` > 1 | Simulation with random interleaving |
| REQ-FUNC-007 | For SHAKE128 and SHAKE256 the IP shall return as many output bytes as software reads from the digest window of the context, without a preset length, and the stream shall equal the XOF output of REF-002 | REF-002 6.2 | SHAKE enabled | Simulation |
| REQ-FUNC-008 | The abort command and the soft reset command shall return the selected context, or all contexts, to the free state with no stale words in the FIFOs | Design | All configurations | Simulation |
| REQ-FUNC-009 | A message longer than 2^61 - 1 bytes shall set the length-limit event and the digest shall be discarded | REF-001 5.1.1 | All configurations | Simulation with a shortened limit |
| REQ-IF-001 | The IP shall present an AXI4 subordinate of 32, 64 or 128-bit data with the profile of 6.3 | REF-006 | All configurations | Protocol checker |
| REQ-IF-002 | Each context shall have a message window (write) and a digest window (read) at the addresses of 6.3 | Design | All configurations | Simulation |
| REQ-IF-003 | The IP shall present an APB4 completer for the register block generated from REF-005 | REF-007, REF-008 | All configurations | Protocol checker |
| REQ-IF-004 | When `PARA_DMA` = 1 the IP shall raise `o_dma_in_req` and `o_dma_out_req` with the 4-phase handshake of 6.3 and burst size of `sha_dmac.burst` | Design | `PARA_DMA` = 1 | Simulation |
| REQ-IF-005 | When `PARA_MASK` = 1 and `PARA_SEED_SRC` = 0 the IP shall take mask entropy from `i_ent_data` with `i_ent_valid` and `o_ent_req` | Design | Masked, entropy port | Simulation |
| REQ-CLK-001 | The IP shall run the AXI4 interface, the cores and the register clock on `i_clk_core` and the APB interface on `i_clk_apb`; the two clocks shall be treated as asynchronous when `PARA_CSR_ASYNC` = 1 | Design | All configurations | CDC check, simulation with ratio sweep |
| REQ-RESET-001 | Each reset shall assert asynchronously and release synchronously to its clock; the soft reset command shall not clear the registers of control, security and DMA | REF-003 | All configurations | Reset test, assertions |
| REQ-REG-001 | Every software-visible register shall be defined in REF-005 and its RTL generated by REF-008 | REF-005 | All configurations | Generator test, inspection |
| REQ-PARAM-001 | An illegal combination of parameters (section 8) shall stop elaboration with an error and shall never build a partial design | Design | All configurations | Elaboration test of every illegal case |
| REQ-ERR-001 | Every error of section 12 shall set its event and error record and shall leave the data of other contexts unchanged | Design | All configurations | Simulation error injection |
| REQ-INT-001 | `o_irq` shall be the OR of the masked events of `sha_irq_sts` and shall deassert when the software clears the raw events | Design | All configurations | Simulation |
| REQ-PERF-001 | With `CFG-BOOT` the IP shall hash 4 MiB (4194304 bytes) of SHA-256 or SHA-384 message in at most 5 ms, which is at least 6.71 Gbit/s sustained | User numbers 2026-11-09 | `CFG-BOOT` | Analysis (13) and simulation |
| REQ-PERF-002 | With `CFG-STOR` the IP shall hash at a sustained throughput of at least 8 Gbit/s on one SHA-256 stream or on SHA3-256 | User numbers 2026-11-09 | `CFG-STOR` | Analysis (13) and simulation |
| REQ-PERF-003 | The cycles per block of a core shall follow section 13 within the stated tolerance | Design | All configurations | Simulation cycle count |
| REQ-SEC-001 | When `sha_sec.zero` = 1 the IP shall clear the context state and the core registers after the last digest word of a context is read or after abort, and hold the core registers at zero while idle; the FIFOs of the context are emptied. With `PARA_ZERO` = 1 the used entries of both FIFOs are overwritten with zero at every clear, for either value of `sha_sec.zero` (DEC-021) | User decision 2026-11-09 | `PARA_ZERO` = 1 | Simulation |
| REQ-SEC-002 | When fault detection is enabled and a mismatch is found the IP shall raise the fault event and apply the responses of `sha_sec.resp` | User decision 2026-11-09 | Fault parameters | Fault injection simulation |
| REQ-SEC-004 | While the gate response is active the IP shall return no digest word that comes from a detected fault as OKAY, including the word whose own parity check finds the fault. Exception: a fault of the last output stage of the AXI4 subordinate (DEC-053, DEC-067): at most one wrong digest word as OKAY, and a fault of `o_axi_rresp` itself can hide SLVERR on every beat | User decision 2026-12-26 | Fault parameters | Fault injection simulation |
| REQ-SEC-005 | With `PARA_FAULT_DUP` or `PARA_FAULT_PAR` the IP shall detect a single bit flip of the assembly buffer, the prefetch slot and the context table | User decision 2026-12-26 | Fault parameters | Fault injection simulation |
| REQ-SEC-006 | With `PARA_FAULT_ON` = 1 the built duplicate and parity detections and the gate, lock and alarm responses shall not depend on `sha_sec` | User decision 2026-12-26 | Fault parameters | Fault injection simulation |
| REQ-SEC-007 | Software shall be able to make each fault checker report a fault without a real fault | User decision 2026-12-26 | Fault parameters | Directed simulation |
| REQ-SEC-008 | With `PARA_FAULT_DUP` = 1 a soft reset acknowledge that is stuck in one sequencer shall not hide a fault: event, lock and alarm come | User decision 2026-12-26 | Fault parameters | Fault injection simulation |
| REQ-SEC-009 | With `PARA_ASIL_TARGET` = 1 or 2 the IP shall detect every error of 1, 2 or 3 bits in one 32-bit lane of a FIFO word or state word with its check bits, a FIFO word that is lost, repeated or old, and a state word that was not written | User decision 2026-12-26 | `PARA_ASIL_TARGET` >= 1 | Enumeration of the code, fault injection simulation |
| REQ-SEC-010 | With `PARA_ASIL_TARGET` = 2 a fault of one digest selection shall let no wrong digest word leave as OKAY | User decision 2026-12-26 | `PARA_ASIL_TARGET` = 2 | Fault injection simulation |
| REQ-SEC-011 | With `PARA_ASIL_TARGET` = 2 a stuck full or empty flag, a wrong level and a wrong state of the clear control of a FIFO shall raise the fault event | User decision 2026-12-26 | `PARA_ASIL_TARGET` = 2 | Fault injection simulation |
| REQ-SEC-012 | With `PARA_ASIL_TARGET` = 2 a difference between the two AXI4 subordinates shall raise the alarm within 3 cycles | User decision 2026-12-26 | `PARA_ASIL_TARGET` = 2 | Fault injection simulation |
| REQ-SEC-003 | With `PARA_MASK` = 1 and `sha_ctrl.mask` = 1 the Keccak state shall be held as two shares and no single register shall hold an unmasked intermediate value | User decision 2026-11-09 | `PARA_MASK` = 1 | Inspection, simulation of share recombination |
| REQ-RTL-001 | The RTL shall comply with REF-003 | REF-003 | All configurations | Rule check, lint |
| REQ-VER-001 | Every requirement shall have a test in section 15 | Design | All configurations | Review |
| REQ-DFT-001 | The design shall be scan-insertable with no clock gating cell in the functional path | REF-003 | All configurations | DFT flow |
| REQ-PD-001 | Constraints shall follow section 17 | Design | All configurations | STA |

## 4. Features and configurations

| Configuration ID | Enabled features | Disabled features | Interfaces / widths | Intended use | Verification target |
|---|---|---|---|---|---|
| CFG-BASE | SHA-256, one context, unroll 1 | All other algorithms, DMA, masking, fault detection | AXI 64-bit, APB, `PARA_ZERO` = 1 | Smallest delivered default; reset values of the capability registers | REQ-FUNC-001..005 |
| CFG-BOOT | SHA-224, SHA-256, SHA-384, SHA-512, unroll 2 on both SHA-2 cores, one context, DMA, `PARA_ZERO` = 1 | SHA-3, masking, fault detection | AXI 64-bit | Secure boot ROM (FEAT-001, FEAT-004) | REQ-PERF-001 |
| CFG-STOR | SHA-256, SHA3-256, SHAKE256, SHA-256 unroll 4, Keccak unroll 2, four contexts, DMA, parity and recompute detection (stage 2), `PARA_ZERO` = 1 | SHA-384/512, masking | AXI 64-bit (DEC-019) | Storage controller (FEAT-002, FEAT-005) | REQ-PERF-002 |
| CFG-FULL | All twelve algorithms, 16 contexts, DMA, masked Keccak (unroll 1), all three fault detections, entropy port, asynchronous CSR (stage 2 for masking and fault) | None | AXI 64-bit (DEC-019) | Corner coverage of every option | All requirements |

Each optional feature is **absent** (logic and ports' internal logic removed; the ports stay and are tied off or unused) when its parameter is 0. The port list is static (6.2). Software reads the capability registers (`sha_cap0`, `sha_cap1`) to know what is present; writing a disabled option sets the configuration error event, never a partial action (DEC-041). Illegal combinations are in section 8.

## 5. Architecture

### 5.1 Overview and block responsibilities

The write path is: AXI4 subordinate window, per-context input FIFO, context sequencer (block assembly and padding), core selected by the algorithm, context memory, per-context output FIFO, AXI4 digest window. The sequencer owns the state machine of every context, picks the next context that has a full block, loads its state from the context memory into the idle core, and stores the state back when the block ends. The register block sets the algorithm, selects the context and gives commands.

| Block | Responsibility | Inputs / outputs | Clock/reset domain | State or storage |
|---|---|---|---|---|
| `m_vlsit_sha_top` | Structural wrapper, instances, reset synchronizers | All ports | CLK-CORE, CLK-APB | None |
| `m_vlsit_csr_sha` | Generated APB register block (REF-008) | APB, field ports | CLK-APB and CLK-CORE | CSR flip-flops |
| `m_vlsit_sha_axi_sub` | AXI4 subordinate: decode the window, check burst and strobe, push words, pop digest words, report errors | AXI4, FIFO ports | CLK-CORE | Channel registers |
| `m_vlsit_sha_ctx_fifo` | One FIFO for each context, two instances: the input FIFO (message words) and the output FIFO (digest words); each FIFO is a library `m_vlsit_sfifo_top` with a clear control `m_vlsit_sha_fifo_clr` | Push, pop, level, clear | CLK-CORE | FIFO memory of `PARA_IN_DEPTH` or `PARA_OUT_DEPTH` words per context |
| `m_vlsit_sha_seq` | Context state machines, block assembly, padding, core scheduling, counters, error record | FIFOs, CSR commands, cores | CLK-CORE | Context table, byte and block counters |
| `m_vlsit_sha_pad` | Final-block padding and length field of SHA-2 and Keccak | Message bytes, tail, total length | CLK-CORE | None (combinational) |
| `m_vlsit_sha_core256` | SHA-224 / SHA-256 compression, `PARA_S256_UNR` rounds per cycle | Block, state in | CLK-CORE | Working variables, 64-word schedule |
| `m_vlsit_sha_core512` | SHA-384 / 512 / 512-t compression, `PARA_S512_UNR` rounds per cycle | Block, state in | CLK-CORE | Working variables, 80-word schedule |
| `m_vlsit_sha_keccak` | Keccak-f[1600], `PARA_KEC_UNR` rounds per cycle | Block, state in | CLK-CORE | 1600-bit state |
| `m_vlsit_sha_keccak_dom` | Masked Keccak-f[1600], 2 shares | Block, state shares, random bits | CLK-CORE | 2 x 1600-bit state |
| `m_vlsit_sha_prng` | Random bit source for masking, seeded from the entropy port or the seed words | Seed, entropy | CLK-CORE | PRNG state |
| `m_vlsit_sha_ctxmem` | State of the idle contexts, flip-flops or SRAM macro | Core state | CLK-CORE | `PARA_CTX_N` x state width |
| `m_vlsit_sha_dma` | External DMA request and acknowledge handshake, burst timer | FIFO levels, `o_dma_*` | CLK-CORE | Handshake state, timer |
| `m_vlsit_sha_fault` | Duplicate compare of cores and sequencer, parity flags, recompute compare, responses; built twice with `PARA_FAULT_DUP` | Core and sequencer outputs | CLK-CORE | Fault flags |
| `m_vlsit_sha_seq_sig` | Compare vector of one sequencer: its outputs, with an output that has no meaning in the cycle set to zero | Sequencer outputs | CLK-CORE | None |
| `m_vlsit_sha_axi_sig`, `m_vlsit_sha_outp_sig` | Compare vectors of one AXI4 subordinate and of one digest selection; an output that is not valid is zero (`PARA_ASIL_TARGET` = 2) | Outputs of the block | CLK-CORE | None |
| `m_vlsit_sha_edc` | Check bits of the error detecting code of FIFO words and state words (`PARA_ASIL_TARGET` >= 1, DEC-050) | Data, tag | CLK-CORE | None (combinational) |
| `m_vlsit_sha_irq` | Event capture, `o_irq`, `o_alarm` | Events, CSR | CLK-CORE | None (registers are in the CSR) |
| `m_vlsit_sha_sel` | Selected-context glue: level select, push event of the selected context, configuration event OR, entropy request low | Context select, events | CLK-CORE | None |
| `m_vlsit_rst_sync` | Reset release synchronizer (library) | `i_rst_n_*` | Per domain | 2 flip-flops |

### 5.2 Block diagram

The block diagram below was drawn with draw.io from the hierarchy of 14.2 (source `figures/vlsit_sha_block_diagram.drawio`, spec `figures/sha_diagram_spec.json`). It shows the data path chain and the interfaces; the bus links between the sequencer and the SHA-512 and Keccak cores follow the SHA-256 core bus (sequencer to core: start, block and state; core to sequencer: done and result).

![Block diagram of m_vlsit_sha_top](figures/vlsit_sha_block_diagram.svg)

### 5.3 Transaction and dataflow

1. Software writes `sha_ctrl.algo`, `sha_ctrl.ctxsel` and gives `sha_cmd.init`: the sequencer marks the context absorbing and loads the initial hash value (SHA-2) or clears the Keccak state (SHA-3).
2. Software or the DMA writes message words into the message window of the context. Each accepted word enters the input FIFO of that context.
3. When a context has a complete block (64 bytes for SHA-224/256; 128 bytes for SHA-384/512; the rate for SHA-3) and the core of its algorithm is free, the sequencer loads the context state into the core and feeds the block. The core computes the block, and the new state is stored back.
4. Software writes the length register (`sha_len.tail`) and gives `sha_cmd.final`. The sequencer takes the words still in the FIFO, pads them (REQ-FUNC-004) and processes one or two final blocks.
5. The digest, or for SHAKE the first output block, enters the output FIFO. When all its words are in the FIFO, or the FIFO is full, `sha_irq_raw.cdone` sets the bit of the context (DEC-043). Software or the DMA reads the digest window. For SHAKE each further output block is produced when the FIFO has room.
6. With `sha_sec.zero` = 1 the state memory word, the assembly buffers and the idle core registers of the context are overwritten with zero after the last digest word is read; the FIFOs are emptied, and with `PARA_ZERO` = 1 their used entries are overwritten with zero in the following cycles (DEC-021, section 10.4).

### 5.4 Invariants

- At most one block per core is in progress; a context in a core is exclusively owned by it until the state is stored.
- A context is in exactly one state of 10.1; it accepts message words only in the absorbing state.
- Words of one message leave the input FIFO in the order they entered.
- The digest of a message depends only on that message, never on other contexts.
- `o_irq` equals the OR of `sha_irq_sts`; `o_alarm` is 1 only while a fault response with the alarm bit is active.
- `o_axi_*valid` and data are stable until the ready of the AXI4 handshake.

## 6. External interfaces and ports

### 6.1 Interface inventory

| Interface ID | Type and revision | Role | Direction at IP boundary | Clock domain | Required / optional | Configurations |
|---|---|---|---|---|---|---|
| IF-001 | AMBA AXI4 (IHI 0022 H.c) | Subordinate: message window, digest window | Request in, response out | CLK-CORE | Required | All |
| IF-002 | AMBA APB4 (IHI 0024) | Completer of the CSR block | Request in, response out | CLK-APB | Required | All |
| IF-003 | External DMA, 4-phase request and acknowledge, custom | Request out, acknowledge in, two channels (input, output) | Out and in | CLK-CORE | Optional (`PARA_DMA`) | CFG-BOOT, CFG-STOR, CFG-FULL |
| IF-004 | Entropy input, valid-ready style, custom | Sink of random words | In and out | CLK-CORE | Optional (`PARA_MASK` = 1 and `PARA_SEED_SRC` = 0) | CFG-FULL |
| IF-005 | Interrupt and alarm outputs | Level outputs | Out | CLK-CORE | Required | All |

### 6.2 Complete port list

`PARA_AXI_DW` is 32, 64 or 128; `PARA_AXI_IDW` is the AXI ID width; `PARA_AXI_AW` is the AXI address width (16 or more; the low 16 bits are decoded). The port list is the same for every configuration; the width of an AXI signal follows the parameter. Ports of an absent option are tied off inside and are listed as "unused when" in the last column.

| Port | Direction | Width | Meaning (function) | Clock domain | Signal type | Reset / idle value | Timing / sampling | Configurations |
|---|---|---:|---|---|---|---|---|---|
| i_clk_core | Input | 1 | Clock of the AXI4 interface, cores and register clock | CLK-CORE | clock | N/A (clock, reset or static input has no idle value) | Rising edge | All |
| i_rst_n_core | Input | 1 | Reset of the core domain, active low | async, released synchronously | reset | N/A (clock, reset or static input has no idle value) | Assert async, release sync to i_clk_core | All |
| i_clk_apb | Input | 1 | APB clock | CLK-APB | clock | N/A (clock, reset or static input has no idle value) | Rising edge | All |
| i_rst_n_apb | Input | 1 | Reset of the APB domain, active low | async, released synchronously | reset | N/A (clock, reset or static input has no idle value) | Assert async, release sync to i_clk_apb | All |
| i_apb_psel | Input | 1 | APB select | CLK-APB | level | 0 | Sampled with PENABLE | All |
| i_apb_penable | Input | 1 | APB enable | CLK-APB | level | 0 | APB4 protocol | All |
| i_apb_pwrite | Input | 1 | APB write | CLK-APB | level | 0 | Valid while psel | All |
| i_apb_paddr | Input | 16 | APB address | CLK-APB | data (valid with psel) | 0 | Valid while psel | All |
| i_apb_pwdata | Input | 32 | APB write data | CLK-APB | data (valid with psel and pwrite) | 0 | Valid while psel | All |
| i_apb_pstrb | Input | 4 | APB write strobes | CLK-APB | data (valid with psel and pwrite) | 0 | Valid while psel | All |
| i_apb_pprot | Input | 3 | APB protection | CLK-APB | data (valid with psel) | 0 | Bit 1 used | All |
| o_apb_pready | Output | 1 | APB ready | CLK-APB | level | 0 | APB4 protocol | All |
| o_apb_pslverr | Output | 1 | APB error | CLK-APB | level | 0 | Valid with pready | All |
| o_apb_prdata | Output | 32 | APB read data | CLK-APB | data (valid with pready and read) | 0 | Valid with pready | All |
| i_protect_en | Input | 1 | 1 = non-secure APB access gets PSLVERR | CLK-APB | static | N/A (clock, reset or static input has no idle value) | Constant after reset | All |
| i_slverr_en | Input | 1 | 1 = APB error checks on | CLK-APB | static | N/A (clock, reset or static input has no idle value) | Constant after reset | All |
| i_axi_awvalid | Input | 1 | Write address valid | CLK-CORE | level | 0 | AXI4 handshake | All |
| o_axi_awready | Output | 1 | Write address ready | CLK-CORE | level | 1 (idle, DEC-028) | AXI4 handshake | All |
| i_axi_awid | Input | `PARA_AXI_IDW` | Write ID | CLK-CORE | data (valid with awvalid) | 0 | With awvalid | All |
| i_axi_awaddr | Input | `PARA_AXI_AW` | Write address | CLK-CORE | data (valid with awvalid) | 0 | With awvalid | All |
| i_axi_awlen | Input | 8 | Burst length minus 1 | CLK-CORE | data (valid with awvalid) | 0 | With awvalid | All |
| i_axi_awsize | Input | 3 | Beat size code | CLK-CORE | data (valid with awvalid) | 0 | With awvalid | All |
| i_axi_awburst | Input | 2 | Burst type | CLK-CORE | data (valid with awvalid) | 0 | With awvalid | All |
| i_axi_wvalid | Input | 1 | Write data valid | CLK-CORE | level | 0 | AXI4 handshake | All |
| o_axi_wready | Output | 1 | Write data ready | CLK-CORE | level | 0 | AXI4 handshake | All |
| i_axi_wdata | Input | `PARA_AXI_DW` | Write data | CLK-CORE | data (valid with wvalid) | 0 | With wvalid | All |
| i_axi_wstrb | Input | `PARA_AXI_DW`/8 | Write strobes | CLK-CORE | data (valid with wvalid) | 0 | With wvalid | All |
| i_axi_wlast | Input | 1 | Last write beat | CLK-CORE | data (valid with wvalid) | 0 | With wvalid | All |
| o_axi_bvalid | Output | 1 | Write response valid | CLK-CORE | level | 0 | AXI4 handshake | All |
| i_axi_bready | Input | 1 | Write response ready | CLK-CORE | level | 0 | AXI4 handshake | All |
| o_axi_bid | Output | `PARA_AXI_IDW` | Write response ID | CLK-CORE | data (valid with bvalid) | 0 | With bvalid | All |
| o_axi_bresp | Output | 2 | Write response | CLK-CORE | data (valid with bvalid) | 0 | With bvalid | All |
| i_axi_arvalid | Input | 1 | Read address valid | CLK-CORE | level | 0 | AXI4 handshake | All |
| o_axi_arready | Output | 1 | Read address ready | CLK-CORE | level | 1 (idle, DEC-028) | AXI4 handshake | All |
| i_axi_arid | Input | `PARA_AXI_IDW` | Read ID | CLK-CORE | data (valid with arvalid) | 0 | With arvalid | All |
| i_axi_araddr | Input | `PARA_AXI_AW` | Read address | CLK-CORE | data (valid with arvalid) | 0 | With arvalid | All |
| i_axi_arlen | Input | 8 | Burst length minus 1 | CLK-CORE | data (valid with arvalid) | 0 | With arvalid | All |
| i_axi_arsize | Input | 3 | Beat size code | CLK-CORE | data (valid with arvalid) | 0 | With arvalid | All |
| i_axi_arburst | Input | 2 | Burst type | CLK-CORE | data (valid with arvalid) | 0 | With arvalid | All |
| o_axi_rvalid | Output | 1 | Read data valid | CLK-CORE | level | 0 | AXI4 handshake | All |
| i_axi_rready | Input | 1 | Read data ready | CLK-CORE | level | 0 | AXI4 handshake | All |
| o_axi_rid | Output | `PARA_AXI_IDW` | Read ID | CLK-CORE | data (valid with rvalid) | 0 | With rvalid | All |
| o_axi_rdata | Output | `PARA_AXI_DW` | Read data | CLK-CORE | data (valid with rvalid) | 0 | With rvalid | All |
| o_axi_rresp | Output | 2 | Read response | CLK-CORE | data (valid with rvalid) | 0 | With rvalid | All |
| o_axi_rlast | Output | 1 | Last read beat | CLK-CORE | data (valid with rvalid) | 0 | With rvalid | All |
| o_dma_in_req | Output | 1 | Request to move a burst of message words into the IP | CLK-CORE | level (held until acknowledge) | 0 | 4-phase | `PARA_DMA` = 1; 0 otherwise |
| i_dma_in_ack | Input | 1 | Acknowledge of the input burst | CLK-CORE | level (held until request falls) | 0 | 4-phase; sampled by 2-flop synchronizer if the DMA is asynchronous (integration, ASM-008) | `PARA_DMA` = 1; unused otherwise |
| o_dma_out_req | Output | 1 | Request to read a burst of digest words | CLK-CORE | level (held until acknowledge) | 0 | 4-phase | `PARA_DMA` = 1; 0 otherwise |
| i_dma_out_ack | Input | 1 | Acknowledge of the output burst | CLK-CORE | level (held until request falls) | 0 | 4-phase | `PARA_DMA` = 1; unused otherwise |
| i_ent_valid | Input | 1 | Entropy word valid | CLK-CORE | level | 0 | Sampled with o_ent_req | `PARA_MASK` = 1 and `PARA_SEED_SRC` = 0; unused otherwise |
| i_ent_data | Input | 32 | Entropy word | CLK-CORE | data (valid with i_ent_valid) | 0 | With i_ent_valid | same |
| o_ent_req | Output | 1 | Request for an entropy word | CLK-CORE | level | 0 | Held until valid | same; 0 otherwise |
| o_irq | Output | 1 | Interrupt, OR of the masked events | CLK-CORE | level | 0 | Stays high until cleared | All |
| o_alarm | Output | 1 | Fault alarm, active while a fault response with the alarm bit is active | CLK-CORE | level | 0 | Cleared by soft reset | `PARA_ALARM` = 1; 0 otherwise |

The ports of the register block `m_vlsit_csr_sha` (the field ports `o_sha_*`, `i_sha_*`, `i_hw_*`) are internal to the IP and are connected as in 11.3. Test ports: none (section 16).

### 6.3 Protocol behavior

**AXI4 subordinate profile (REF-006).** Address map of the AXI window (`PARA_AXI_AW` >= 16; only bits [15:0] are decoded and bits above are ignored by the IP):

| Address bits | Meaning |
|---|---|
| [15:12] | Context number, 0 to `PARA_CTX_N` - 1 |
| [11] | 0 = message window (write only), 1 = digest window (read only) |
| [10:0] | Offset inside the window; any value is accepted, FIXED bursts keep it, INCR bursts advance it; the offset does not choose a word (the window is a FIFO port). The IP decodes the start address of a burst once: context and direction hold for all beats, also when an INCR burst runs past offset 0x7FF, and `sha_erra.addr` gives the start address |

| Case | Legal behavior | Illegal / unsupported case | IP response | Requirement IDs |
|---|---|---|---|---|
| Write burst to the message window | INCR or FIXED, size equal to the bus width, `wstrb` all ones on every beat, INCR up to 256 beats, FIXED up to 16 beats (AXI4 A3.4.1) | WRAP burst or the reserved burst code 3, size narrower than the bus, context number >= `PARA_CTX_N`, write to a digest window | All beats are accepted and dropped, `bresp` = SLVERR, error kind 4 (or 3 for the wrong direction) is recorded | REQ-IF-001, REQ-IF-002, REQ-ERR-001 |
| Write beat with a partial strobe in a legal burst | Not allowed | `wstrb` of a beat not all ones | Only this beat is dropped; the other beats of the burst, before and after it, are stored. `bresp` = SLVERR, error kind 4. The message in the context is then not usable: software aborts it and sends the whole message again, it does not repeat the burst (DEC-063) | REQ-IF-001, REQ-ERR-001 |
| Abort, clear, `final`, soft reset or a fault response while a write burst is open | The rest of the burst is accepted, a waiting beat is released | None | Each beat that is accepted after the command took effect is dropped with error kind 1 (kind 4 while the IP is locked) and `bresp` = SLVERR, also when `init` opens the same context again before the burst has ended; when the last beat was accepted before, `bresp` can be OKAY (DEC-063) | REQ-IF-001, REQ-ERR-001 |
| Write to a full input FIFO | The IP holds `wready` low until there is room (backpressure) | `wready` held low longer than the timeout is not detected by the IP | No data is dropped; software should read `sha_lvl.inlvl`. Because there is one write burst at a time, no other context can be written while the beat waits. The wait ends with the next block, except while `sha_ctrl.en` = 0 (DEC-064) | REQ-IF-001 |
| Write to a context that is not absorbing | Not allowed | The beats are accepted and dropped, `bresp` = SLVERR, error kind 1 | Overflow event | REQ-ERR-001 |
| Read burst from the digest window | INCR or FIXED, size equal to the bus width, INCR up to 256 beats, FIXED up to 16 beats (AXI4 A3.4.1) | WRAP burst or the reserved burst code 3, narrow size, read of a message window | `rresp` = SLVERR, data 0, error kind 3 or 4 | REQ-IF-001 |
| Read of an empty output FIFO | Not allowed, except the padding beats of a short DMA burst, read from the context that owns the burst (DEC-022, DEC-055: `rdata` = 0, `rresp` = OKAY, no event) | Read before the done event, of more words than `sha_lvl.outlvl` reports, or of SHAKE output faster than it is squeezed | Each beat without a word: `rdata` = 0, `rresp` = SLVERR, error kind 2, underflow event; no word is lost (DEC-043) | REQ-ERR-001 |
| Outstanding transactions | One write and one read burst at a time; the IP deasserts `awready` and `arready` while a burst is in progress | More outstanding bursts are not accepted | Handshake backpressure | REQ-IF-001 |
| IDs and ordering | `bid` and `rid` return the ID of the burst; no reordering | None | Equal to the request | REQ-IF-001 |
| Reset of in-flight bursts | The burst is abandoned; no response | N/A (clock, reset or static input has no idle value) | Registers return to reset values | REQ-RESET-001 |

**External DMA handshake (IF-003).** A legal `sha_dmac.burst` is 1 to the smaller of 256 and `PARA_IN_DEPTH` for the input channel and 1 to 256 for the output channel; with another value no request rises on that channel. While `sha_ctrl.dmaen` = 1 the configuration event is set for 0 or a value above 256, and for a value above the input limit when the selected context is ABSORBING (DEC-065). Input channel: when `sha_ctrl.dmaen` = 1 and the context in use can take `sha_dmac.burst` words, `o_dma_in_req` rises and stays high until `i_dma_in_ack` rises; then `o_dma_in_req` falls, and the controller lowers `i_dma_in_ack`. The DMA controller then writes the burst to the message window as ordinary AXI4 writes. Output channel: the same with `o_dma_out_req` when the output FIFO holds `sha_dmac.burst` words or when the burst timer `sha_dmac.tmo` expires; a short burst is padded with zero words and `sha_dvld.words` gives the valid count. The burst belongs to the context that was selected when its request rose: only words and reads of this context count for the burst and get its padding, also when software changes `sha_ctrl.ctxsel` before the burst is moved (DEC-055). While an acknowledged burst of one context is open, no request rises on the same channel for another context; the other context waits, and its request rises after the burst is moved (DEC-057). An output burst is open until all its beats, padding included, are read. An input burst is open until all its words are written or its context stops absorbing. One context can have several open bursts. A short burst returns exactly the words that `sha_dvld.words` counts and then zero words, also when new words (SHAKE) come to the FIFO before it is read; these stay in the FIFO for the next burst. No output request rises until the short burst is read, so `sha_dvld.words` stays valid (DEC-059). `sha_cmd.abort` and `sha_cmd.clear` end the open bursts and the request of the selected context only; a soft reset ends all of them (DEC-058). If the DMA controller never moves an acknowledged burst, the channel stays closed for other contexts until one of these commands is given for the context of the burst. A request that is not yet acknowledged is withdrawn (`o_dma_*_req` falls without an acknowledge) when the context is aborted, cleared, finalized or soft-reset (the clear response of a fault included), when its condition no longer holds, or on a hardware reset; the DMA controller shall accept a request that disappears (DEC-031). An acknowledge that rises in the last cycle of the request opens the burst, except in the cycle in which abort, clear or a soft reset ends the request. An acknowledge that rises later belongs to no request: it opens no burst, no words are promised for it, and the controller shall not move data for it (words written anyway follow the ordinary window rules, ERR-001). The controller lowers it as after any other request. A new request rises only while the acknowledge is low. Room promised to the input channel for a message is released when the context stops absorbing. In a burst raised by the timer, `sha_dvld.words` is taken again when the acknowledge rises, so it also counts words that arrived after the request. With `sha_dmac.tmo` = 0 a burst above `PARA_OUT_DEPTH` can never be requested on the output channel; the configuration event reports it when a digest waits (DEC-040).

**End of a message with the input DMA.** The IP does not know the length of the message, so it can request a burst that the message no longer fills. The rules are: (1) the last burst may be shorter than `sha_dmac.burst`; the controller may acknowledge the request for it and write fewer words, or leave the request open and write the words without it. (2) `sha_cmd.final` ends the message: a request that is not acknowledged is withdrawn, and words that were promised by an acknowledge but not written are no longer counted. (3) After `final` no input request rises for this context until the next `init`, so the accounting of the next message starts from zero. Software gives `final` only after the last word was accepted (`sha_byte.cnt`).

**Entropy input (IF-004).** `o_ent_req` rises when the PRNG needs a 32-bit word and falls after `i_ent_valid` has been seen for one cycle with `i_ent_data`; the PRNG takes eight words.

### 6.4 Interrupts and events

All events are bits of `sha_irq_raw` (sticky, write 1 to clear); `o_irq` = OR of `sha_irq_sts` (raw AND enable).

| Signal/event | Polarity | Assert condition | Clear/deassert condition | Mask/priority | Crossing | Reset state |
|---|---|---|---|---|---|---|
| `sha_irq_raw.cdone` bit n | High | Message of context n finished and its whole digest (first output block of SHAKE) is in the output FIFO, or that FIFO is full (DEC-043); once for each message | Software write 1 to the bit | `sha_irq_en.cdone`; no priority | None (core domain) | 0 |
| `sha_irq_raw.ovf` | High | Write to the message window of a context that is not absorbing, dropped; a write to a full FIFO waits and raises no event | Software write 1 | `sha_irq_en.ovf` | None | 0 |
| `sha_irq_raw.udf` | High | Read of an empty output FIFO | Software write 1 | `sha_irq_en.udf` | None | 0 |
| `sha_irq_raw.axi` | High | AXI4 transaction rejected with SLVERR | Software write 1 | `sha_irq_en.axi` | None | 0 |
| `sha_irq_raw.cfg` | High | Rejected command or illegal value | Software write 1 | `sha_irq_en.cfg` | None | 0 |
| `sha_irq_raw.flt` | High | Fault detection mismatch; set again in every cycle while the mismatch lasts (a sequencer mismatch lasts until the soft reset) | Software write 1 (the lock stays until soft reset) | `sha_irq_en.flt` | None | 0 |
| `sha_irq_raw.ent` | High | Masked core needed random bits with no valid seed | Software write 1 | `sha_irq_en.ent` | None | 0 |
| `sha_irq_raw.tmo` | High | DMA burst timeout padded a burst | Software write 1 | `sha_irq_en.tmo` | None | 0 |
| `sha_irq_raw.len` | High | Message longer than 2^61 - 1 bytes | Software write 1 | `sha_irq_en.len` | None | 0 |
| `o_irq` | High | OR of `sha_irq_sts` | Deasserts when all pending enabled events are cleared | Mask by `sha_irq_en` | To the interrupt controller (integrator synchronizes) | 0 |
| `o_alarm` | High | Fault with response bit 3 of `sha_sec.resp`, or any fault when `PARA_FAULT_ON` = 1 | Soft reset command | `sha_sec.resp` | Integrator | 0 |


## 7. Clock, reset, and power

### 7.1 Clock domains

| Domain | Clock port | Edge | Frequency range | Source | Relationship to other clocks | Gating policy |
|---|---|---|---|---|---|---|
| CLK-CORE | i_clk_core | Rising | Sizing assumption 500 MHz maximum (ASM-003); no minimum stated | SoC clock controller | Asynchronous to CLK-APB when `PARA_CSR_ASYNC` = 1 | No clock gating cell in the IP; clock enables only (REQ-DFT-001) |
| CLK-APB | i_clk_apb | Rising | Any frequency; the generated register block works for any ratio when `PARA_CSR_ASYNC` = 1 | SoC clock controller | Same source as CLK-CORE when `PARA_CSR_ASYNC` = 0 (the integrator ties the two ports) | None |

The register clock port `i_clk_reg` of the generated block is connected to `i_clk_core`.

### 7.2 CDC and RDC

| Crossing ID | From → to | Signals | Structure | Reset handling | Constraints / verification |
|---|---|---|---|---|---|
| CDC-001 | CLK-APB ↔ CLK-CORE | APB request and response, register values | The generated `m_vlsit_csr_sha` with `PARA_ASYNCHRONOUS` = `PARA_CSR_ASYNC`, using the library synchronizer adapter `m_vlsit_csr_sync` (R-041) | Each side held in reset by its own reset; both released synchronously. A reset of one side only is safe when no APB transfer is open (ASM-015) | Data path of each crossing limited with `set_max_delay` to one period of the receiving clock, no hold check (EXC-001, `sdc/sha_top.sdc`); structural check of the netlist `syn/cdc_check.py` and review `review/vlsit_cdc_rdc_2026-12-24.md`; simulation with clock ratios 1:1, 1:3 and 7:2 |
| CDC-002 | Outside → CLK-CORE | `i_dma_in_ack`, `i_dma_out_ack`, `i_ent_valid`, `i_ent_data`, `i_axi_*` | None inside the IP: the signals shall be synchronous to `i_clk_core` (ASM-008) | N/A (no such value for this item) | Integration check |
| CDC-003 | Reset release | `i_rst_n_core`, `i_rst_n_apb` | `m_vlsit_rst_sync` per domain, built from the library cells | Asynchronous assertion, synchronous release | Reset test |
| CDC-004 | CLK-CORE → outside | `o_irq`, `o_alarm`, `o_dma_*_req`, `o_ent_req` | None inside; the integrator synchronizes into the receiver clock | N/A (no such value for this item) | Integration check |

### 7.3 Reset domains and sequencing

| Reset ID | Port | Polarity / assertion | Sync or async | Scope | Deassertion | Reset value |
|---|---|---|---|---|---|---|
| RST-CORE | i_rst_n_core | Active-low | Async assertion / synchronized release | All logic of CLK-CORE: AXI4 interface, FIFOs, cores, sequencer, context memory control, CSR register side | Synchronous to i_clk_core through `m_vlsit_rst_sync` | All contexts free, FIFOs empty, registers at the workbook reset values |
| RST-APB | i_rst_n_apb | Active-low | Async assertion / synchronized release | APB side of `m_vlsit_csr_sha` | Synchronous to i_clk_apb | APB idle |
| RST-SOFT | `sha_cmd.srst` | Command, one operation | Synchronous | All contexts, FIFOs, cores, internal flags, error record, lock; not the control, security and DMA registers and not the sticky raw interrupt bits | Ends when the command bit clears | Contexts free |

During reset the AXI4 `BVALID` and `RVALID`, the APB outputs, the DMA requests, `o_irq` and `o_alarm` are 0 (AXI4 IHI0022 A3.1.2 fixes only the valid signals; `o_axi_awready` and `o_axi_arready` are 1 in reset because the idle state is the reset state, DEC-028). A reset applied while a burst is in progress abandons the burst without a response. The context memory and the FIFO memories are not reset (resetless storage): their words are never read before a write because the context state, the FIFO level and the digest-ready state are reset (validity guard). With `PARA_ZERO` = 1 the clearing of 5.3 step 6 additionally removes message-dependent data after a digest read, an abort or a clear, but a reset does not clear the datapath registers of the cores (they are not reset flops): software that needs the core registers cleared after a reset in the middle of a block gives `sha_cmd.srst`, whose zeroing sweep clears them (DEC-030). The FIFO storage also survives a reset; the first clear of a context after a reset, for example this `sha_cmd.srst`, overwrites every entry of its FIFOs (DEC-021). No warm, partial or retention reset is supported.

### 7.4 Power intent (if applicable)

N/A (no such value for this item). The IP has one power domain with no isolation, retention or power-down state; power intent is owned by the SoC.

## 8. Parameters and elaboration configurations

Parameters follow R-045 and the PAR-02 comment format of REF-003 in the RTL; this table gives the contract. All values are `logic [31:0]`.

| Parameter | Purpose | Default | Legal values / range | Dependencies / invalid combinations | Effect |
|---|---|---|---|---|---|
| PARA_EN_SHA224 | Build SHA-224 | 0 | 0, 1 | Needs core256 (built when SHA-224 or SHA-256 is on) | Capability bit 0 of `sha_cap0.alg` |
| PARA_EN_SHA256 | Build SHA-256 | 1 | 0, 1 | same | Bit 1 |
| PARA_EN_SHA384 | Build SHA-384 | 0 | 0, 1 | Needs core512 | Bit 2 |
| PARA_EN_SHA512 | Build SHA-512 | 0 | 0, 1 | same | Bit 3 |
| PARA_EN_SHA512_224 | Build SHA-512/224 | 0 | 0, 1 | same | Bit 4 |
| PARA_EN_SHA512_256 | Build SHA-512/256 | 0 | 0, 1 | same | Bit 5 |
| PARA_EN_SHA3_224 | Build SHA3-224 | 0 | 0, 1 | Needs the Keccak core | Bit 6 |
| PARA_EN_SHA3_256 | Build SHA3-256 | 0 | 0, 1 | same | Bit 7 |
| PARA_EN_SHA3_384 | Build SHA3-384 | 0 | 0, 1 | same | Bit 8 |
| PARA_EN_SHA3_512 | Build SHA3-512 | 0 | 0, 1 | same | Bit 9 |
| PARA_EN_SHAKE128 | Build SHAKE128 | 0 | 0, 1 | same | Bit 10 |
| PARA_EN_SHAKE256 | Build SHAKE256 | 0 | 0, 1 | same | Bit 11 |
| PARA_S256_UNR | SHA-256 rounds per cycle | 1 | Divisors of 64: 1, 2, 4, 8, 16, 32, 64 | Used only if a SHA-224 or SHA-256 is on | `sha_cap1.s256unr`; cycles per block (13) |
| PARA_S512_UNR | SHA-512 rounds per cycle | 1 | Divisors of 80: 1, 2, 4, 5, 8, 10, 16, 20, 40, 80 | Used only if a SHA-384 or SHA-512 type is on | `sha_cap1.s512unr` |
| PARA_KEC_UNR | Keccak rounds per cycle | 1 | Divisors of 24: 1, 2, 3, 4, 6, 8, 12, 24 | Shall be 1 when `PARA_MASK` = 1 (ASM-009) | `sha_cap1.kecunr` |
| PARA_S256_PIPE | Register stages in the SHA-256 round loop | 1 | 1 only in this revision (DEC-019); 2 to 4 reserved | Contexts hide the latency when `PARA_CTX_N` >= this value (13) | Cycles per block, maximum clock |
| PARA_S512_PIPE | Register stages in the SHA-512 round loop | 1 | 1 only in this revision (DEC-019) | same | same |
| PARA_KEC_PIPE | Register stages in the Keccak round loop | 1 | 1 without masking, 2 with masking (DEC-019, DEC-036) | Shall be 2 when `PARA_MASK` = 1 and 1 when `PARA_MASK` = 0 | same |
| PARA_CTX_N | Messages in progress | 1 | 1 to 16 | Context bits of the window address are [15:12] | `sha_cap0.ctxn`; size of FIFOs and context memory |
| PARA_CTX_MEM | Context memory kind | 0 | 0 = flip-flops; 1 = SRAM macro, reserved and illegal in this revision (DEC-016) | The macro flow is not defined (TBD-006) | Area and read latency of a context swap |
| PARA_AXI_DW | AXI data width | 64 | 32, 64, 128 | 128 only when every enabled block and rate is a multiple of 16 bytes: SHA-224, SHA-256, SHA-384, SHA-512, SHA-512/t and SHA3-224, no SHAKE (DEC-019) | `sha_cap0.axiw`, port widths |
| PARA_AXI_IDW | AXI ID width | 4 | 1 to 16 | None | Port widths |
| PARA_AXI_AW | AXI address width | 16 | 16 to 32 | Bits above 15 are ignored | Port width |
| PARA_IN_DEPTH | Input FIFO depth per context, in words | 64 | Power of 2, 4 to 1024 | (`PARA_IN_DEPTH` x `PARA_AXI_DW`/8) shall be at least the largest block of an enabled algorithm plus two words (DEC-019) | `sha_lvl.inlvl` range |
| PARA_OUT_DEPTH | Output FIFO depth per context, in words | 32 | Power of 2, 4 to 1024 | `PARA_OUT_DEPTH` x `PARA_AXI_DW`/8 shall be at least 64 B | `sha_lvl.outlvl` range |
| PARA_DMA | Build the external DMA handshake | 0 | 0, 1 | None | `sha_cap1.dma` |
| PARA_CSR_ASYNC | APB clock differs from core clock | 0 | 0, 1 | When 0 the integrator ties the clocks | `PARA_ASYNCHRONOUS` of the CSR block |
| PARA_ZERO | Build state clearing | 1 | 0, 1 | None | `sha_cap1.zero` |
| PARA_FAULT_DUP | Build the duplicate of the sequencer, the cores and the fault logic | 0 | 0, 1 | Doubles the area of these blocks | `sha_cap1.fdup` |
| PARA_FAULT_PAR | Build parity detection | 0 | 0, 1 | One parity bit per 32 bits of core state, context memory, FIFOs, assembly buffer and prefetch slot; one bit per entry of the context table | `sha_cap1.fpar` |
| PARA_FAULT_REDO | Build recompute detection | 0 | 0, 1 | Halves the throughput when selected | `sha_cap1.fredo` |
| PARA_FAULT_ON | Built duplicate and parity detection and the gate, lock and alarm responses always on; recompute stays selected by `sha_sec.fredo` | 1 | 0 = selected by `sha_sec`, 1 = always on | No effect without `PARA_FAULT_DUP`, `PARA_FAULT_PAR` or `PARA_FAULT_REDO`; the alarm output still needs `PARA_ALARM` = 1 | `sha_cap1.fon` |
| PARA_MASK | Build the masked Keccak core | 0 | 0, 1 | Needs a Keccak algorithm on; `PARA_KEC_UNR` = 1; doubles the Keccak state and context memory | `sha_cap1.mask` |
| PARA_SEED_SRC | Seed source of the mask PRNG | 0 | 0 = entropy port, 1 = seed registers | Shall be 0 when `PARA_MASK` = 0 | `sha_cap1.sdsrc` |
| PARA_ALARM | Drive the alarm output | 0 | 0, 1 | Needs at least one fault parameter | `o_alarm` |
| PARA_ASIL_TARGET | Set of safety mechanisms for a target level (DEC-054) | 0 | 0 = none, 1 = ASIL B, 2 = ASIL D | 1 and 2 build `PARA_FAULT_DUP`, `PARA_FAULT_PAR`, `PARA_ALARM` and `PARA_FAULT_ON` whatever their values are; `PARA_FAULT_REDO` stays free. With `PARA_AXI_DW` = 32 both FIFO depths shall be 64 or less | `sha_cap0.asil`; `sha_cap1` shows the options that are really built |

**Illegal combinations (REQ-PARAM-001).** All `PARA_EN_*` equal to 0; a `PARA_*_UNR` that does not divide the round count; `PARA_S256_PIPE` or `PARA_S512_PIPE` other than 1; `PARA_KEC_PIPE` other than 1 (other than 2 when `PARA_MASK` = 1, DEC-036); `PARA_CTX_N` outside 1 to 16; `PARA_AXI_DW` not 32, 64 or 128; `PARA_AXI_AW` below 16; a FIFO depth that breaks its size rule; `PARA_MASK` or `PARA_SEED_SRC` above 1; `PARA_MASK` = 1 with no Keccak algorithm or with `PARA_KEC_UNR` other than 1; `PARA_SEED_SRC` = 1 with `PARA_MASK` = 0; `PARA_ALARM` = 1 with no fault parameter and `PARA_ASIL_TARGET` = 0; a fault parameter, `PARA_ALARM` or `PARA_FAULT_ON` above 1; `PARA_ASIL_TARGET` above 2; `PARA_ASIL_TARGET` other than 0 with `PARA_AXI_DW` = 32 and a FIFO depth above 64 (DEC-050); `PARA_CTX_MEM` = 1 (DEC-016); and `PARA_AXI_DW` = 128 with a block that is not a multiple of 16 bytes (DEC-019). Every other value is legal (DEC-018: both stages of the RTL are delivered). Each one stops elaboration with an error naming the cause (DEC-017): a `generate if` on the illegal condition instantiates a module whose name states it, `m_vlsit_sha_ERR_` followed by the cause, which does not exist, so elaboration fails with that name. **Example 1:** `PARA_CTX_N` = 17 makes elaboration stop with the unknown module `m_vlsit_sha_ERR_ctx_n_out_of_range`; `PARA_CTX_N` = 16 elaborates. **Example 2:** `PARA_CTX_MEM` = 1 stops with `m_vlsit_sha_ERR_ctx_mem_unsupported`.

| Configuration | Parameter overrides | Features/interfaces | Expected hierarchy | Elaboration/lint/synthesis target |
|---|---|---|---|---|
| CFG-BASE | Defaults (only `PARA_EN_SHA256` = 1) | SHA-256, one context | top, csr, axi_sub, ctx_fifo (two instances: input and output), seq, pad, core256, ctxmem, outp, irq, sel, rst_sync (two instances) | Elaborate, lint, synthesize |
| CFG-BOOT | `PARA_EN_SHA224`, `_SHA256`, `_SHA384`, `_SHA512` = 1; `PARA_S256_UNR` = 2; `PARA_S512_UNR` = 2; `PARA_DMA` = 1 | Secure boot | CFG-BASE plus core512, dma | same |
| CFG-STOR | `PARA_EN_SHA256`, `_SHA3_256`, `_SHAKE256` = 1; `PARA_S256_UNR` = 4; `PARA_KEC_UNR` = 2; `PARA_CTX_N` = 4; `PARA_AXI_DW` = 64 (DEC-019); `PARA_DMA` = 1; `PARA_FAULT_PAR` = 1; `PARA_FAULT_REDO` = 1 | Storage controller | core256, keccak, fault, dma | same |
| CFG-FULL | All `PARA_EN_*` = 1; `PARA_CTX_N` = 16; `PARA_AXI_DW` = 64 (DEC-019); `PARA_DMA`, `PARA_MASK`, `PARA_FAULT_DUP`, `PARA_FAULT_PAR`, `PARA_FAULT_REDO`, `PARA_ALARM`, `PARA_CSR_ASYNC` = 1; `PARA_KEC_PIPE` = 2 | Corner coverage | All blocks including keccak_dom, prng | same |
| CFG-MASK | Masked Keccak with the seed registers: SHA-3 algorithms, `PARA_MASK` = 1, `PARA_SEED_SRC` = 1, `PARA_KEC_PIPE` = 2, two contexts | Software seeding | keccak_dom, prng | Simulate, elaborate, lint |
| CFG-ASILB | All `PARA_EN_*` = 1, `PARA_ASIL_TARGET` = 1 | Set of mechanisms for ASIL B | fault, sequencer and core duplicates, edc | Simulate, elaborate, lint; regression with 32, 64 and 128-bit windows, DMA, 16 contexts, masking with both seed sources and an asynchronous CSR clock |
| CFG-ASILD | As CFG-ASILB with `PARA_ASIL_TARGET` = 2 | Set of mechanisms for ASIL D | CFG-ASILB plus the second AXI4 subordinate and digest selection | as CFG-ASILB |

**What `PARA_ASIL_TARGET` builds:**

| Mechanism | 0 | 1 (ASIL B) | 2 (ASIL D) |
|---|---|---|---|
| Duplicate of the sequencer, the cores and the fault logic | `PARA_FAULT_DUP` | yes | yes |
| Parity in the cores and the sequencer | `PARA_FAULT_PAR` | yes | yes |
| Check of FIFO words and state words | Parity, `PARA_FAULT_PAR` | Error detecting code | Error detecting code |
| Detection always on; alarm output | `PARA_FAULT_ON`; `PARA_ALARM` | yes | yes |
| Duplicate of the digest selection and of the AXI4 subordinate | no | no | yes |
| Control check of the FIFOs | no | no | yes |
| Recompute | `PARA_FAULT_REDO` | `PARA_FAULT_REDO` | `PARA_FAULT_REDO` |

The parameter selects mechanisms; it is not a certificate. The safety analysis in `../safety/` states the assumptions and which mechanisms the system shall add.

## 9. Data representation and arithmetic

**Message bytes.** Message byte i of a stream (i counted from 0) travels in word i / W of the window (W = `PARA_AXI_DW`/8 bytes) in lane i mod W, bits [8 x lane + 7 : 8 x lane] of the data bus (DEC-011). Software writes full words; the last word of a message carries the remaining bytes in its low lanes and `sha_len.tail` gives their count (0 means all W lanes). Legal values are 0 to W - 1; `final` with W or more is rejected, and so is `final` with a value other than 0 when no word was written (ERR-004, DEC-066).

**Digest bytes.** The digest and the SHAKE output are read from the digest window in the byte order of the standard: the first digest byte in lane 0 of the first word. SHA-2 words are big-endian inside the algorithm (REF-001 3.1); the IP does the byte order, so the digest bytes equal the standard's hexadecimal digest read left to right. Keccak lanes are little-endian (REF-002 B.1, the same order as the message).

| Quantity | Width | Encoding / range | Extension / truncation | Overflow / invalid behavior |
|---|---:|---|---|---|
| SHA-224 / 256 block, state, digest | 512 / 256 / 224 or 256 bits | 64-byte block, 8 x 32-bit words, digest bytes 28 or 32 | SHA-224 truncates the state to 224 bits (REF-001 6.3) | N/A (no such value for this item) |
| SHA-384 / 512 / 512-t block, state, digest | 1024 / 512 / 384, 512, 224 or 256 bits | 128-byte block, 8 x 64-bit words, digest bytes 48, 64, 28, 32 | SHA-512/t takes the leftmost t bits (REF-001 6.7); the initial values of 512/224 and 512/256 are those of REF-001 5.3.6 | N/A (no such value for this item) |
| SHA3 / SHAKE block (rate) | 1152, 1088, 832, 576 bits for SHA3-224, 256, 384, 512; 1344 and 1088 for SHAKE128 and SHAKE256 | Rate in bytes 144, 136, 104, 72, 168, 136 | Digest is the first 28, 32, 48, 64 bytes of the squeezed state (REF-002 6.1); SHAKE is unlimited | N/A (no such value for this item) |
| Padding | 1 to 2 blocks added | SHA-2: byte 0x80, zeros, 64-bit (SHA-224/256) or 128-bit (SHA-384/512) big-endian message length in bits; SHA-3: suffix 01 then pad10*1; SHAKE: suffix 1111 then pad10*1 | N/A (no such value for this item) | N/A (no such value for this item) |
| Message length | 61 bits of bytes | 0 to 2^61 - 1 bytes (DEC-009) | The 64-bit counter holds bytes; the bit length is bytes x 8 | A longer message sets the length-limit event and is discarded |
| Counters | 32 bits visible | `sha_blk.cnt`, `sha_byte.cnt`; internal byte counter 64 bits | Visible counters are the low 32 bits | Wrap at the maximum |
| Context number | 4 bits | 0 to `PARA_CTX_N` - 1 | N/A (no such value for this item) | A larger value sets the configuration error event |

Reserved and invalid values: reserved algorithm codes and unbuilt algorithms are rejected with the configuration error event and no state change. Reserved register bits read as 0. Don't-cares are not used on the external interfaces.

## 10. Detailed functional behavior

### 10.1 Modes and state transitions

State of one context (read in `sha_sts.cstate` for the selected context).

| Mode/state | Entry condition | Behavior | Exit condition | Outputs / side effects |
|---|---|---|---|---|
| FREE | Reset, soft reset, abort, last digest word read with `PARA_ZERO`, digest read without it | Context unused; its window rejects writes | `sha_cmd.init` accepted | None |
| ABSORBING | `init` accepted | Message window accepts words; full blocks go to the core | `final` accepted, abort, fault lock | `sha_blk.cnt`, `sha_byte.cnt` count |
| FINALIZING | `final` accepted | Remaining bytes padded and processed (one or two blocks) | Last block stored | Window closed to writes |
| DIGEST_READY | Last block done (SHA-2, SHA-3) or first block done (SHAKE) | Digest pushed into the output FIFO one word per cycle; the done event follows the last word (DEC-043) | Last digest word read, abort | `sha_irq_raw.cdone`; `sha_sts.ready` is 1 from the done event while at least one word is in the output FIFO |
| SQUEEZING | SHAKE only: digest window read past the first block | Next output block produced when the FIFO has room | Abort (mandatory end of every SHAKE message, step S15 of 11.2), clear, soft reset | `sha_sts.ready` is 1 while a word is in the output FIFO; no further done event |
| FAULT (0xF) | A duplicate or recompute compare of a block of this context differed, or its two cores reported done in different cycles (DEC-033, DEC-061) | The result is not stored, the queued work of the context is dropped, no digest and no done event follow, the message window rejects writes and `init` and `final` are rejected. Message words already in the input FIFO stay there until the context is freed, so `sha_sts.idle` can stay 0 until then; other contexts go on | Soft reset or the clear response (resp bit 2). Abort and clear also free the context when the IP is not locked | `sha_irq_raw.flt`, `sha_sts.cstate` = 0xF |
| LOCKED (whole IP, not a value of `cstate`) | Fault with the lock response | All contexts refuse commands and windows | Soft reset command | `sha_sts.locked` |

**Init during the zeroing sweep (DEC-038).** After a soft reset with zeroing every context reads FREE at once, while the state memory is zeroed one context per cycle. An `init` is accepted in this time, and also when it is written together with `srst`: its initial value is written, and the sweep then steps over that context. Software does not have to wait. `sha_sts.idle` and `sha_sts.busy` do not show the sweep.

### 10.2 Operations

| Operation ID | Inputs / preconditions | Processing semantics | Result / completion | Latency / ordering |
|---|---|---|---|---|
| OP-001 | `sha_ctrl.algo`, `sha_ctrl.ctxsel`; context FREE; algorithm built; `sha_sts.seeded` = 1 for a masked message (DEC-064) | `sha_cmd.init`: load the initial hash value or clear the Keccak state; clear counters and FIFOs of the context | Context ABSORBING; `sha_cmd.init` bit clears | 2 core cycles; ordered before the first word |
| OP-002 | Context ABSORBING; AXI4 burst to the message window | Push words in order; assemble blocks | Words in the FIFO; `bresp` OKAY | 1 cycle per accepted beat; backpressure when full |
| OP-003 | All words written; `sha_len.tail` (0 when no word was written, which is the empty message; another value is then rejected, DEC-066) | `sha_cmd.final`: pad the last block (REQ-FUNC-004) and process | Context DIGEST_READY | Block time of 13 for each padded block |
| OP-004 | Context DIGEST_READY; AXI4 read of the digest window | Pop digest words in order | `rdata` words; context FREE after the last word | 1 cycle per beat when the FIFO has data |
| OP-005 | SHAKE context; reads continue | Squeeze: run Keccak-f again and refill the FIFO | More output words | One block time per rate bytes |
| OP-006 | Any state, IP not locked (while locked the command is rejected with the configuration event, DEC-034) | `sha_cmd.abort`: clear the context, FIFOs and state, and its open DMA bursts (DEC-058) | Context FREE | 2 cycles |
| OP-007 | Any state | `sha_cmd.srst`: clear all contexts, cores, internal flags, error record, lock (not the sticky raw interrupt bits) | All FREE | 4 cycles |
| OP-008 | Any state, IP not locked (as OP-006) | `sha_cmd.clear`: zero the state memory, empty the FIFOs of the selected context and overwrite their used entries, keep the algorithm field; end its open DMA bursts (DEC-058) | Context FREE | 3 cycles for the state (ASM-005); FIFO storage N + 9 cycles (10.4) |
| OP-009 | `PARA_MASK` = 1, `PARA_SEED_SRC` = 1; eight `sha_seed` words written (or, with `PARA_SEED_SRC` = 0, eight words taken from the entropy port after every reset) | `sha_cmd.seed`: load the PRNG (with the entropy port the PRNG loads itself) | `sha_sts.seeded` = 1 | about 26 cycles after the last seed word is taken (measured at the entropy port, WF-013: one load cycle, 24 warm-up rounds, then the status bit; the seed command path loads the same way). A seed command that is given while a masked block runs waits for the end of this block, and no new masked block starts before the load (DEC-056): at most about 50 cycles more; `sha_cmd.seed` reads 1 while it waits. A masked context that has work during the warm-up sets `sha_irq_raw.ent` as in ERR-006 |
| OP-010 | `sha_ctrl.dmaen` = 1 | Request, acknowledge, burst moves words | Words in or out without the CPU | 4-phase handshake |
| OP-011 | Fault enabled and mismatch | Apply `sha_sec.resp`: gate, lock, clear, alarm | `sha_irq_raw.flt`; `o_alarm` as selected | The lock is active in the cycle after the mismatch is registered; the gate in the cycle in which it is registered. A digest word whose own parity is wrong gets SLVERR and zero in the same beat (DEC-044). A soft reset command in the same cycle wins |

### 10.3 Cycle-level behavior

**Status of the figures (2026-11-10).** The figures of WF-001 to WF-019 were replaced by the waveforms of the simulation of the RTL (same stems; the simulation dumps are not kept in the repository; the sketches of the design intent are in `figures/spec_sketch/`). The cycle counts in the descriptions below are the intent of the specification phase and differ by 1 to 3 cycles from the figures (for example the AXI address ready is high in the first cycle, and the command bits reach the sequencer one cycle earlier or later); the protocol and requirement rules are checked by the assertions of the testbench (DEC-028). WF-012 (fault response, stage 2a) and WF-013 (entropy port, stage 2b) were simulated and replaced as well. `figures/gen_waveforms.py` makes the sketches and would overwrite the simulated figures; `verification/env/legacy_scripts/wf_tool.py` makes the simulated figures again from the scenarios of `gen_wf.py`. WF-006 was updated on 2026-12-24 for DEC-043.

**Waveform plan (rule R-024).** Proposed and confirmed by the user on 2026-11-09 (option C: the proposed list plus corner cases WF-017 to WF-019). The plan was made from sections 6.3 and 10.2. Each figure has its WaveJSON source beside it in the folder `figures`; notes follow the table.

| Waveform ID | Function / operation | Scenario (success / error / corner) | Signals shown | Figure | Confirmed by user |
|---|---|---|---|---|---|
| WF-001 | OP-001, OP-002 write burst of the message window | Success | `i_axi_aw*`, `i_axi_w*`, `o_axi_b*`, `sha_lvl.inlvl` | ![WF-001](figures/wf_001_axi_write_burst.svg) (source `figures/wf_001_axi_write_burst.json`) | 2026-11-09 |
| WF-002 | OP-002 | Error: partial `wstrb` or WRAP burst, SLVERR | `i_axi_w*`, `o_axi_bresp`, `o_irq` | ![WF-002](figures/wf_002_axi_write_error.svg) (source `figures/wf_002_axi_write_error.json`) | 2026-11-09 |
| WF-003 | OP-002 | Corner: input FIFO full, `o_axi_wready` low | `o_axi_wready`, FIFO level | ![WF-003](figures/wf_003_fifo_full_backpressure.svg) (source `figures/wf_003_fifo_full_backpressure.json`) | 2026-11-09 |
| WF-004 | OP-003 | Success: final, padding, digest ready, `cdone` | `sha_cmd.final`, core busy, `o_irq` | ![WF-004](figures/wf_004_final_digest_ready.svg) (source `figures/wf_004_final_digest_ready.json`) | 2026-11-09 |
| WF-005 | OP-004 | Success: read digest burst | `i_axi_ar*`, `o_axi_r*` | ![WF-005](figures/wf_005_digest_read_burst.svg) (source `figures/wf_005_digest_read_burst.json`) | 2026-11-09 |
| WF-006 | OP-004 | Error: read of an empty digest FIFO | `o_axi_rdata`, `udf` event | ![WF-006](figures/wf_006_read_empty_underflow.svg) (source `figures/wf_006_read_empty_underflow.json`) | 2026-11-09 |
| WF-007 | OP-001 | Success and error: APB init, non-secure access PSLVERR | `i_apb_*`, `o_apb_*` | ![WF-007](figures/wf_007_apb_init_and_nonsecure.svg) (source `figures/wf_007_apb_init_and_nonsecure.json`) | 2026-11-09 |
| WF-008 | OP-002, OP-003 | Corner: two contexts interleaved, state save and restore | Context number, core load and store | ![WF-008](figures/wf_008_two_contexts_interleaved.svg) (source `figures/wf_008_two_contexts_interleaved.json`) | 2026-11-09 |
| WF-009 | OP-005 | Corner: SHAKE squeeze of more than one block | Output FIFO level, core | ![WF-009](figures/wf_009_shake_squeeze.svg) (source `figures/wf_009_shake_squeeze.json`) | 2026-11-09 |
| WF-010 | OP-010 | Success: DMA input 4-phase handshake | `o_dma_in_req`, `i_dma_in_ack` | ![WF-010](figures/wf_010_dma_input_handshake.svg) (source `figures/wf_010_dma_input_handshake.json`) | 2026-11-09 |
| WF-011 | OP-010 | Corner: DMA output timeout, padded burst | `o_dma_out_req`, `sha_dvld.words` | ![WF-011](figures/wf_011_dma_output_timeout.svg) (source `figures/wf_011_dma_output_timeout.json`) | 2026-11-09 |
| WF-012 | OP-011 | Error: fault detected, gate, lock, alarm | `o_alarm`, `sha_sts.locked` | ![WF-012](figures/wf_012_fault_response.svg) (source `figures/wf_012_fault_response.json`) | 2026-11-09 |
| WF-013 | OP-009 | Corner: masked core entropy request | `o_ent_req`, `i_ent_valid` | ![WF-013](figures/wf_013_entropy_request.svg) (source `figures/wf_013_entropy_request.json`) | 2026-11-09 |
| WF-014 | OP-006, OP-007, OP-008 | Corner: abort, soft reset, state clearing | Context state, FIFO levels | ![WF-014](figures/wf_014_abort_zero_reset.svg) (source `figures/wf_014_abort_zero_reset.json`) | 2026-11-09 |
| WF-015 | Reset | Reset assertion and release in both domains | `i_rst_n_*`, outputs | ![WF-015](figures/wf_015_reset_release.svg) (source `figures/wf_015_reset_release.json`) | 2026-11-09 |
| WF-016 | CDC-001 | Corner: APB write with asynchronous clocks, PREADY wait | `i_apb_*`, `o_apb_pready` | ![WF-016](figures/wf_016_apb_async_write.svg) (source `figures/wf_016_apb_async_write.json`) | 2026-11-09 |
| WF-017 | OP-003 | Corner: final command while the core is busy and the input FIFO holds words | Command, core busy, FIFO level | ![WF-017](figures/wf_017_final_with_busy_core.svg) (source `figures/wf_017_final_with_busy_core.json`) | 2026-11-09 |
| WF-018 | OP-003 | Corner: message that needs two padded final blocks | Block kind, core start, event | ![WF-018](figures/wf_018_two_block_padding.svg) (source `figures/wf_018_two_block_padding.json`) | 2026-11-09 |
| WF-019 | OP-001, OP-003 | Corner: context select changed while the core is busy | `sha_ctrl.ctxsel`, level and state read-back | ![WF-019](figures/wf_019_ctxsel_while_busy.svg) (source `figures/wf_019_ctxsel_while_busy.json`) | 2026-11-09 |

**Waveform notes.**

- **WF-001** (Write burst of 4 words to the message window of context 1 (64-bit bus)): Cycle 2: AW handshake. Cycles 3 to 6: four W beats, wstrb all ones, wlast on the fourth. Level counts the words in the input FIFO of context 1.
- **WF-002** (Write burst with a partial write strobe is rejected with SLVERR): Beat 2 has wstrb 0F: both beats are accepted, beat 1 is stored and only beat 2 is dropped (DEC-063), bresp is SLVERR, error kind 4 is recorded and the AXI error event is raised.
- **WF-003** (Input FIFO full: o_axi_wready low until the sequencer pops a word): Example FIFO of 3 words. The FIFO is full in cycles 5 to 7 so wready is low and W3 is held; the pop in cycle 7 frees a place and W3 is accepted in cycle 8. No word is dropped.
- **WF-004** (Final command, padding and digest ready of a short SHA-256 message): Cycles 4 to 8 stand for the 66 cycles of one SHA-256 block at UNR 1 (not to scale). The short message fits in one padded block.
- **WF-005** (Read burst of the 4-word digest from the digest window of context 1): The read data are the 4 digest words in standard byte order; the output FIFO level falls with each beat and the context becomes FREE after the last word.
- **WF-006** (Read of an empty digest window returns zero with SLVERR and raises the underflow event): The read completes with SLVERR and data 0 (DEC-043); error kind 2 is recorded and software learns of it from the underflow event.
- **WF-007** (APB write of the init command, then a non-secure write rejected with PSLVERR): First write (PPROT[1] = 0): accepted, o_sha_cmd_init is raised and cleared by hardware. Second write (PPROT[1] = 1) with i_protect_en and i_slverr_en = 1: PSLVERR, no change. Delays follow the clock ratio (11.4).
- **WF-008** (Two contexts interleaved on one core: state read and written around each block): The core runs a block of context 0, then of context 1, then of context 0 again. The context memory is read before and written after each block. ctxsel changes while the core is busy without disturbing it.
- **WF-009** (SHAKE128 output of more than one block: the next block is squeezed when the FIFO has room): Example numbers: FIFO of 32 words, a block of 21 words. Reads (each pulse stands for a burst of 5 words, not to scale) lower the level; at level 11 the next squeeze starts and the level returns to 32.
- **WF-010** (External DMA input channel: 4-phase request and acknowledge, then the burst is written): req rises, ack rises, req falls, ack falls. The DMA controller then writes the burst of sha_dmac.burst words to the message window as ordinary AXI4 writes.
- **WF-011** (External DMA output channel: timeout pads a short digest burst with zeros): The digest has 3 words, the burst is 4. The timer reaches sha_dmac.tmo = 3, the request is raised, the 4th word is zero padding and sha_dvld.words reports 3.
- **WF-012** (Duplicate-core mismatch: gate, lock and alarm responses): A fault makes core A differ from its duplicate B. The mismatch is registered in cycle 3; the responses (gate, lock, alarm) are active in cycle 4 and the lock stays until the soft reset command.
- **WF-013** (Masked core takes seed words from the entropy port): o_ent_req is held until i_ent_valid; words 3 to 8 are not shown. After the eighth word the PRNG is seeded and the status bit is set.
- **WF-014** (Abort of a context with clearing, then the soft reset command): Abort: the context returns to FREE, its FIFO is emptied and, with sha_sec.zero = 1, the core registers are zeroed within 3 cycles. The soft reset command then clears all contexts.
- **WF-015** (Reset assertion and synchronized release in the core and APB domains): Assertion is asynchronous and immediate; release is synchronized to the clock of the domain. During reset the outputs are 0.
- **WF-016** (APB write with asynchronous clocks (ratio 1:4): PREADY waits for the core domain): i_clk_apb is drawn with a period of 4 cells and i_clk_core with 1 cell. The request crosses to the core domain, the register changes there and PREADY returns after the response crosses back; software waits for PREADY.
- **WF-017** (Final command while the core is busy and the input FIFO still holds words): The command is accepted in cycle 2 and the context becomes FINALIZING at once; the remaining 24 words wait until the core is free in cycle 8, then the padded block starts.
- **WF-018** (Message whose last block leaves no room for the length: two final blocks): sha_len.tail leaves 60 bytes of 64 used. The first final block holds the data and the 0x80 byte; the second holds zeros and the 64-bit length (REQ-FUNC-004).
- **WF-019** (Changing the selected context while the core is busy): Software selects context 1 in cycle 4; the status and level registers then show context 1 (one cycle later) while the core goes on with the block of context 0.

Cycle table of one SHA-256 block with `PARA_S256_UNR` = 1 and `PARA_S256_PIPE` = 1 (formula of 13, measured in simulation, TBD-001):

| Cycle / event | Input condition | State/action | Output condition |
|---|---|---|---|
| t0 | Context has a full block, core free | Sequencer selects the context, starts the load | Core busy |
| t1 | State available from the context memory | Working variables and the first message words loaded | Core busy |
| t2 to t65 | None | One round per cycle, rounds 0 to 63 | Core busy |
| t66 | Round 63 done | Intermediate hash added to the state, state written back | Core free in t67 |

### 10.4 Arbitration, buffering, and throughput

- **Arbitration.** The sequencer chooses the next context for a free core by round robin among the contexts that have a complete block (or a final block); a context is never taken from a core in the middle of a block. A context that waits is served within `PARA_CTX_N` block times (starvation bound).
- **Buffering.** Input FIFO of `PARA_IN_DEPTH` words per context and output FIFO of `PARA_OUT_DEPTH` words per context; simultaneous push and pop are allowed; full means `wready` low; empty means that a read beat gets zero with SLVERR and the underflow event (DEC-043), except the padding of a short DMA burst (DEC-022).
- **Clearing of the FIFOs (DEC-021).** A FIFO is cleared when its context is freed after the last digest word, and on abort, `sha_cmd.clear`, soft reset and the clear response to a fault. With `PARA_ZERO` = 1 the clear overwrites the entries that were written since the last clear, one entry per cycle; the first clear after `i_rst_n_core` overwrites all entries. Meanwhile the FIFO is full and empty for its users. While the context is FREE, a write beat to it is dropped at once with SLVERR and error kind 1, as at any other time (ERR-001). After a new `init` a write beat to this context waits with `wready` low until the overwrite ends, and because the write channel has one order, beats to other contexts behind it wait too. With N entries to overwrite, the storage is zero after N + 9 cycles and the next word is accepted N + 18 cycles after the clear (9 cycles when no entry was used, or with `PARA_ZERO` = 0). `init` is accepted at once. `sha_sts.idle` does not show the overwrite.
- **Cores.** One SHA-256 core, one SHA-512 core and one Keccak core at most, each shared by all contexts. In this revision only one block is in a core at any time, and the sequencer assembles the next block in a prefetch slot while the core runs (DEC-019).
- **Latency hiding.** Loop pipeline stages (`PIPE` > 1) that hide latency with several contexts are not built in this revision (DEC-019); a block takes `R / UNR x PIPE + 2` cycles and the next block is assembled during it.
- **Ordering.** Words and digests of one context keep their order; no order is promised between contexts.

### 10.5 Memories and storage

| Storage ID | Kind | Depth × width | Ports | Read latency | Write mask | Reset/init | ECC/parity | Implementation |
|---|---|---|---|---|---|---|---|---|
| MEM-001 | Input FIFO (per context) | `PARA_IN_DEPTH` x `PARA_AXI_DW` | 1 write, 1 read | 1 cycle (first-word fall-through) | None | Not reset; level reset | Parity when `PARA_FAULT_PAR`; 7 check bits per 32 bits when `PARA_ASIL_TARGET` >= 1 | Reuses the library synchronous FIFO (002_SyncFIFO), inferred |
| MEM-002 | Output FIFO (per context) | `PARA_OUT_DEPTH` x `PARA_AXI_DW` | 1 write, 1 read | 1 cycle | None | Not reset; level reset | Parity when `PARA_FAULT_PAR`; 7 check bits per 32 bits when `PARA_ASIL_TARGET` >= 1 | same |
| MEM-003 | Context memory | `PARA_CTX_N` x 256, 512 or 1600 bits plus 80 bits of control (width of the largest core built; twice the Keccak part when `PARA_MASK`) | 1 read, 1 write | 1 cycle (flip-flops) or macro latency | None | Not reset; context state reset | Parity when `PARA_FAULT_PAR`; 7 check bits per 32 bits when `PARA_ASIL_TARGET` >= 1 | Flip-flops or SRAM macro by `PARA_CTX_MEM` |

The context memory is read when a block starts and written when it ends; both ports are used by the sequencer only, but the two can address the same context in one cycle (the block of a context ends in the cycle in which it is aborted or cleared); the zero write of port B then wins and the result of the block is not written (DEC-026). A context in the FREE state is never read. With `PARA_CTX_MEM` = 1 the macro, wrapper and memory-compiler flow are chosen by the integrator (TBD-006).

**Error detecting code (DEC-050).** With `PARA_ASIL_TARGET` >= 1 each 32-bit lane has 7 check bits. Check bit k is the XOR of the data bits of mask k and of bit k of a tag. The masks of k = 0 to 6 are `0000_1FFF`, `007F_E007`, `1F81_E078`, `E38E_2388`, `6CB2_4C91`, `B554_9522` and `DA69_1A44` (hexadecimal): each data bit is in exactly 3 check bits, and no two data bits have the same 3. The code only detects; it corrects nothing. The tag is not stored on its own:

| Storage | Tag before inversion | Finds |
|---|---|---|
| FIFO word, 32-bit bus | 7-bit order number of the word in its context, XOR the context number in the upper 4 bits | Lost, repeated and old words |
| FIFO word, 64-bit and 128-bit bus | The same with a 14-bit order number; the lanes hold its low and high half in turn | Same |
| State word | {context number, number of the last write modulo 8} | Wrong context, lost write |

All tags are inverted, so an all-zero entry is not a valid first word. Both counters of a FIFO start again at 0 after a clear. The writes of the context memory are counted from the requests of the duplicate sequencer. With a 32-bit bus the order number tells at most 128 words apart, so the depth is limited to 64.

**Control check of the FIFOs (DEC-052).** With `PARA_ASIL_TARGET` = 2 a second clear control and a second level counter run beside those of each FIFO, and the full and empty flags of the library FIFO are predicted: empty follows a pop at once and a push one cycle later, full follows a push at once and a pop one cycle later. The flags are compared in every cycle outside a clear, the rest in every cycle.

## 11. Register and programming model

### 11.1 CSR specification source

The CSR specification of this IP is defined only in the workbook REF-005. This document names registers and fields as written there and does not restate offsets, widths, types or reset values.

| Item | Specification |
|---|---|
| CSR workbook file | `csr/VLSIT_SHA2_SHA3_HASH_CSR.xlsx` in the folder of this specification, built from `csr/sha_regs.json` by `csr/gen_sha_csr_json.py` and `vlsit_csr_tool.py fill --auto-reserved` |
| Sheet used for this IP | `ASYNC_CSR` |
| Workbook revision / date | Revision 1 (`sha_cap0.rev` = 1), 2026-12-26 (fields `sha_cap1.fon` and `sha_cap0.asil` and register `sha_ftst` added) |
| CSR generator | APB-CSR-Generator, version 3.5, commit 7230ab2 (`https://github.com/nguyenquanicd/APB-CSR-Generator`) |
| CSR module name | `m_vlsit_csr_sha` |
| Register prefix | `sha` |
| Asynchronous | 1 in the workbook; the module parameter `PARA_ASYNCHRONOUS` is set from `PARA_CSR_ASYNC` |
| APB clock and register clock | `i_clk_apb` is the APB clock (CLK-APB); `i_clk_reg` is connected to `i_clk_core` (CLK-CORE) |
| Source of `i_protect_en` and `i_slverr_en` | IP input ports of the same names, constant after reset |

Registers: capability (`sha_cap0`, `sha_cap1`), control (`sha_ctrl`), command (`sha_cmd`, type `rwi`), length (`sha_len`), DMA (`sha_dmac`), security (`sha_sec`), self-test of the fault checkers (`sha_ftst`), seed (`sha_seed`, eight write-only words, `PARAMETERIZED` repeat), status (`sha_sts`, `sha_lvl`, `sha_blk`, `sha_byte`, `sha_dvld`), error record (`sha_err`, `sha_erra`), interrupts (`sha_irq_raw`, `sha_irq_en`, `sha_irq_inj`, `sha_irq_sts`). The registers are global; the field `sha_ctrl.ctxsel` selects the context to which the commands, `sha_len` and the read-back registers refer (DEC-012). Software that serves several contexts from several threads shall serialize its accesses to `sha_ctrl.ctxsel` (ASM-010).

### 11.2 Software sequences

```mermaid
flowchart TD
    S01["S01 [M] Read capability"]
    S02["S02 [O] Seed the mask generator"]
    S03["S03 [O] Program security options"]
    S04["S04 [O] Program the DMA burst"]
    S05["S05 [M] Select algorithm and context, enable"]
    S06["S06 [M] Start the message"]
    S07["S07 [M] Write message words"]
    S08["S08 [M] Give length and final"]
    S09["S09 [M] Wait for completion"]
    S10["S10 [M] Read digest"]
    S11["S11 [O] SHAKE: read more output"]
    S12["S12 [M] Clear the done event"]
    S13["S13 [O] Error: read record and abort"]
    S14["S14 [O] Next context: change ctxsel and repeat S06"]
    S15["S15 [M for SHAKE] End the output with abort"]
    S01 -->|"masked, seed registers"| S02
    S01 -->|"no seed step"| S03
    S01 -->|"no seed, no security option"| S04
    S01 -->|"nothing optional"| S05
    S02 --> S03
    S02 -->|"no security option"| S04
    S02 -->|"nothing more optional"| S05
    S03 --> S04
    S03 -->|"no DMA"| S05
    S04 --> S05
    S05 --> S06
    S06 --> S07
    S07 --> S08
    S08 --> S09
    S09 --> S10
    S09 -->|"error event"| S13
    S07 -->|"error event"| S13
    S10 -->|"SHAKE, more output"| S11
    S10 -->|"not SHAKE"| S12
    S10 -->|"SHAKE, output long enough"| S15
    S11 --> S15
    S15 --> S12
    S12 -->|"more messages"| S14
    S13 -->|"retry"| S06
    S14 --> S06
```

| No. | Step | Option (M/O) | Interface | CSR | Description |
|---|---|---|---|---|---|
| S01 | Read capability | M | APB4 read | Read `sha_cap0.alg`, `sha_cap0.ctxn`, `sha_cap0.axiw`, `sha_cap1.*` | Learn which algorithms, contexts, unrolling and options this instance has before programming |
| S02 | Seed the mask generator | O (when `sha_cap1.mask` = 1 and `sha_cap1.sdsrc` = 1) | APB4 write and read | Write eight words to `sha_seed[0]` to `sha_seed[7]`.`wd`; write `sha_cmd.seed` = 1; poll `sha_sts.seeded` until 1 | Give the random generator its seed; with the entropy port software only polls `sha_sts.seeded`. A masked `init` before this point is rejected (DEC-064) |
| S03 | Program security options | O (when a security option is wanted) | APB4 write | Write `sha_sec.zero`, `sha_sec.fault`, `sha_sec.fdup`, `sha_sec.fpar`, `sha_sec.fredo`, `sha_sec.resp` while `sha_sts.idle` = 1 | Select clearing, fault detection and fault responses; only options built in `sha_cap1` may be set. With `sha_cap1.fon` = 1 the fault, duplicate and parity fields and the response bits 0, 1 and 3 have no effect: they are always on |
| S04 | Program the DMA burst | O (when an external DMA moves the data) | APB4 write | Write `sha_dmac.burst`, `sha_dmac.tmo`; write `sha_ctrl.dmaen` = 1 | Match the burst of the IP to the DMA controller |
| S05 | Select algorithm and context, enable | M | APB4 write | Write `sha_ctrl.algo`, `sha_ctrl.ctxsel`, `sha_ctrl.mask` (if wanted), `sha_ctrl.en` = 1 | Choose the algorithm for the next message and the context it runs in |
| S06 | Start the message | M | APB4 write and read | Write `sha_cmd.init` = 1; poll until the bit reads 0 | Load the initial value and clear the counters and the FIFOs of the context |
| S07 | Write message words | M | AXI4 write bursts to the message window of the context, or external DMA | Optional read of `sha_lvl.inlvl` before writing; `sha_byte.cnt` to check progress | Stream the message in whole words; the IP does not need padding bytes |
| S08 | Give length and final | M | APB4 write | Write `sha_len.tail`; write `sha_cmd.final` = 1 | Tell the IP the number of valid bytes of the last word and that the message is complete |
| S09 | Wait for completion | M | APB4 read or interrupt | Wait for `o_irq` with `sha_irq_en.cdone` bit set, or poll `sha_sts.ready` = 1 | The digest can be read; a read before this point gets SLVERR (DEC-043); the interrupt avoids polling |
| S10 | Read digest | M | AXI4 read burst from the digest window of the context, or external DMA | Read of `sha_lvl.outlvl` when the output FIFO is smaller than the digest, otherwise optional; `sha_dvld.words` with DMA | Read the digest bytes in the standard order; read no more words than the FIFO holds |
| S11 | SHAKE: read more output | O (SHAKE) | APB4 read, AXI4 read | Read `sha_lvl.outlvl` before each burst | Read at most the words that the FIFO holds; the IP squeezes the next block when the FIFO has room, and a read that is faster gets SLVERR (DEC-043) |
| S15 | SHAKE: end the output | M (SHAKE) | APB4 write and read | Write `sha_cmd.abort` = 1 for the context; poll until the bit reads 0 | A SHAKE output has no end, so the context stays in SQUEEZING and rejects a new `init` until software aborts it. Do this after the last output word and before S12 |
| S12 | Clear the done event | M | APB4 write | Write 1 to `sha_irq_raw.cdone` bit of the context | Release `o_irq` and prepare the next message |
| S13 | Error: read record and abort | O (on an error event) | APB4 read and write | Read `sha_err.kind`, `sha_err.ctx`, `sha_erra.addr`; write 1 to the raised bit of `sha_irq_raw`; write `sha_cmd.abort` = 1 | Find the cause and bring the context back to FREE |
| S14 | Next context | O (more than one message) | APB4 write | Change `sha_ctrl.ctxsel` and `sha_ctrl.algo`; repeat from S06 | Start another interleaved message while earlier ones are processed |

### 11.3 CSR connection to the design

A software write to an `rwi` field wins over a hardware load of the same field in the same cycle; the command bits of `sha_cmd` are loaded to 0 by hardware when the command is accepted, so the sequencer repeats the load of 0 in the next cycle if a software write coincided. The raw interrupt bits are independent events, and the rule for a collision holds for each bit on its own: a hardware set of a bit wins over a software clear of the same bit, and it never cancels the clear of another bit. The generated block loads the whole `cdone` field at once, so `m_vlsit_sha_irq` delays a set of `cdone` by one cycle when software writes `sha_irq_raw` in that cycle (DEC-042).

| Workbook register.field | Direction at the CSR | Design signal | Clock domain of the signal | Behavior notes |
|---|---|---|---|---|
| `sha_cap0.alg` | status in | LPARA_ALG_MAP derived from the `PARA_EN_*` parameters | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap0.ctxn` | status in | `PARA_CTX_N` | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap0.axiw` | status in | code of `PARA_AXI_DW` | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap0.asil` | status in | `PARA_ASIL_TARGET` | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap0.rev` | status in | constant 1 | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap1.s256unr` | status in | `PARA_S256_UNR` (0 when no SHA-224 or SHA-256) | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap1.s512unr` | status in | `PARA_S512_UNR` (0 when no SHA-512 type) | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap1.kecunr` | status in | `PARA_KEC_UNR` (0 when no SHA-3 type) | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap1.fdup` | status in | 1 when the duplicate is built (`PARA_FAULT_DUP` or `PARA_ASIL_TARGET`) | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap1.fpar` | status in | 1 when the parity detection is built (`PARA_FAULT_PAR` or `PARA_ASIL_TARGET`) | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap1.fredo` | status in | `PARA_FAULT_REDO` | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap1.fon` | status in | `PARA_FAULT_ON`, 1 with `PARA_ASIL_TARGET` (0 when neither duplicate nor parity is built) | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap1.mask` | status in | `PARA_MASK` | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap1.zero` | status in | `PARA_ZERO` | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap1.dma` | status in | `PARA_DMA` | CLK-CORE (register clock) | Constant after elaboration |
| `sha_cap1.sdsrc` | status in | `PARA_SEED_SRC` | CLK-CORE (register clock) | Constant after elaboration |
| `sha_ctrl.en` | control out | Enable of `m_vlsit_sha_seq` | CLK-CORE (register clock) | Static while software does not write it |
| `sha_ctrl.algo` | control out | Algorithm code to `m_vlsit_sha_seq` | CLK-CORE (register clock) | Static while software does not write it |
| `sha_ctrl.ctxsel` | control out | Selected context of `m_vlsit_sha_seq` | CLK-CORE (register clock) | Static while software does not write it |
| `sha_ctrl.mask` | control out | Mask enable to `m_vlsit_sha_keccak_dom` select | CLK-CORE (register clock) | Static while software does not write it |
| `sha_ctrl.dmaen` | control out | Enable of `m_vlsit_sha_dma` | CLK-CORE (register clock) | Static while software does not write it |
| `sha_cmd.init` | hardware load (command) | Command `init` to `m_vlsit_sha_seq` | CLK-CORE (register clock) | one command; hardware loads 0 when the action is accepted or done |
| `sha_cmd.final` | hardware load (command) | Command `final` to `m_vlsit_sha_seq` | CLK-CORE (register clock) | one command; hardware loads 0 when the action is accepted or done |
| `sha_cmd.abort` | hardware load (command) | Command `abort` to `m_vlsit_sha_seq` | CLK-CORE (register clock) | one command; hardware loads 0 when the action is accepted or done |
| `sha_cmd.srst` | hardware load (command) | Command `srst` to `m_vlsit_sha_seq` | CLK-CORE (register clock) | one command; hardware loads 0 when the action is accepted or done |
| `sha_cmd.clear` | hardware load (command) | Command `clear` to `m_vlsit_sha_seq` | CLK-CORE (register clock) | one command; hardware loads 0 when the action is accepted or done |
| `sha_cmd.seed` | hardware load (command) | Command `seed` to `m_vlsit_sha_seq` | CLK-CORE (register clock) | one command; hardware loads 0 when the action is accepted or done |
| `sha_len.tail` | control out | Valid bytes of the last word to `m_vlsit_sha_pad` | CLK-CORE (register clock) | Static while software does not write it |
| `sha_dmac.burst` | control out | Burst size of `m_vlsit_sha_dma` | CLK-CORE (register clock) | Static while software does not write it |
| `sha_dmac.tmo` | control out | Burst timer limit of `m_vlsit_sha_dma` | CLK-CORE (register clock) | Static while software does not write it |
| `sha_sec.zero` | control out | Automatic clearing enable of `m_vlsit_sha_seq` | CLK-CORE (register clock) | Static while software does not write it |
| `sha_sec.fault` | control out | Enable of `m_vlsit_sha_fault` | CLK-CORE (register clock) | Static while software does not write it |
| `sha_sec.fdup` | control out | Select of the duplicate compare | CLK-CORE (register clock) | Static while software does not write it |
| `sha_sec.fpar` | control out | Select of the parity check | CLK-CORE (register clock) | Static while software does not write it |
| `sha_sec.fredo` | control out | Select of the recompute compare | CLK-CORE (register clock) | Static while software does not write it |
| `sha_sec.resp` | control out | Response mask of `m_vlsit_sha_fault` | CLK-CORE (register clock) | Static while software does not write it |
| `sha_ftst.sel` | control out | Self-test inputs of the checkers (DEC-047); bits 12 to 17 have a load only with `PARA_ASIL_TARGET` = 2 | CLK-CORE (register clock) | Level; zero while real messages are hashed |
| `sha_seed.wd` | control out (write-only, hardware clear) | Seed word n to `m_vlsit_sha_prng` | CLK-CORE (register clock) | Held one clock; the IP clears it after use |
| `sha_sts.busy` | status in | Busy flag of `m_vlsit_sha_seq` | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_sts.idle` | status in | Idle flag of `m_vlsit_sha_seq` | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_sts.ready` | status in | Digest-ready flag of the selected context | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_sts.locked` | status in | Lock flag of `m_vlsit_sha_fault` | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_sts.dmaact` | status in | Activity flag of `m_vlsit_sha_dma` | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_sts.seeded` | status in | Seeded flag of `m_vlsit_sha_prng` | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_sts.cstate` | status in | State of the selected context | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_lvl.inlvl` | status in | Level of the input FIFO of the selected context | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_lvl.outlvl` | status in | Level of the output FIFO of the selected context | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_blk.cnt` | status in | Block counter of the selected context | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_byte.cnt` | status in | Byte counter (low 32 bits) of the selected context | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_dvld.words` | status in | Valid-word count of `m_vlsit_sha_dma` | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_err.ctx` | status in | Context of the latest window error | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_err.kind` | status in | Kind of the latest window error | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_err.ovf` | status in | Overflow count | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_err.udf` | status in | Underflow count | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_erra.addr` | status in | AXI address of the latest window error | CLK-CORE (register clock) | Level of the core domain; value of the context chosen by `sha_ctrl.ctxsel` where it is per context |
| `sha_irq_raw.cdone` | hardware set (event) | Event set: context done (one bit per context), from `m_vlsit_sha_irq` | CLK-CORE (register clock) | Set by hardware, cleared by software write 1; a new event wins over a clear |
| `sha_irq_raw.ovf` | hardware set (event) | Event set: window overflow, from `m_vlsit_sha_irq` | CLK-CORE (register clock) | Set by hardware, cleared by software write 1; a new event wins over a clear |
| `sha_irq_raw.udf` | hardware set (event) | Event set: window underflow, from `m_vlsit_sha_irq` | CLK-CORE (register clock) | Set by hardware, cleared by software write 1; a new event wins over a clear |
| `sha_irq_raw.axi` | hardware set (event) | Event set: AXI error, from `m_vlsit_sha_irq` | CLK-CORE (register clock) | Set by hardware, cleared by software write 1; a new event wins over a clear |
| `sha_irq_raw.cfg` | hardware set (event) | Event set: configuration error, from `m_vlsit_sha_irq` | CLK-CORE (register clock) | Set by hardware, cleared by software write 1; a new event wins over a clear |
| `sha_irq_raw.flt` | hardware set (event) | Event set: fault detected, from `m_vlsit_sha_irq` | CLK-CORE (register clock) | Set by hardware, cleared by software write 1; a new event wins over a clear |
| `sha_irq_raw.ent` | hardware set (event) | Event set: entropy starved, from `m_vlsit_sha_irq` | CLK-CORE (register clock) | Set by hardware, cleared by software write 1; a new event wins over a clear |
| `sha_irq_raw.tmo` | hardware set (event) | Event set: DMA timeout, from `m_vlsit_sha_irq` | CLK-CORE (register clock) | Set by hardware, cleared by software write 1; a new event wins over a clear |
| `sha_irq_raw.len` | hardware set (event) | Event set: length limit, from `m_vlsit_sha_irq` | CLK-CORE (register clock) | Set by hardware, cleared by software write 1; a new event wins over a clear |
| `sha_irq_en.cdone` | control out | Enable of context done (one bit per context) | CLK-CORE (register clock) | Software level |
| `sha_irq_en.ovf` | control out | Enable of window overflow | CLK-CORE (register clock) | Software level |
| `sha_irq_en.udf` | control out | Enable of window underflow | CLK-CORE (register clock) | Software level |
| `sha_irq_en.axi` | control out | Enable of AXI error | CLK-CORE (register clock) | Software level |
| `sha_irq_en.cfg` | control out | Enable of configuration error | CLK-CORE (register clock) | Software level |
| `sha_irq_en.flt` | control out | Enable of fault detected | CLK-CORE (register clock) | Software level |
| `sha_irq_en.ent` | control out | Enable of entropy starved | CLK-CORE (register clock) | Software level |
| `sha_irq_en.tmo` | control out | Enable of DMA timeout | CLK-CORE (register clock) | Software level |
| `sha_irq_en.len` | control out | Enable of length limit | CLK-CORE (register clock) | Software level |
| `sha_irq_inj.cdone` | control out | Injection of context done (one bit per context) into the raw register | CLK-CORE (register clock) | A rising edge sets the raw bit once |
| `sha_irq_inj.ovf` | control out | Injection of window overflow into the raw register | CLK-CORE (register clock) | A rising edge sets the raw bit once |
| `sha_irq_inj.udf` | control out | Injection of window underflow into the raw register | CLK-CORE (register clock) | A rising edge sets the raw bit once |
| `sha_irq_inj.axi` | control out | Injection of AXI error into the raw register | CLK-CORE (register clock) | A rising edge sets the raw bit once |
| `sha_irq_inj.cfg` | control out | Injection of configuration error into the raw register | CLK-CORE (register clock) | A rising edge sets the raw bit once |
| `sha_irq_inj.flt` | control out | Injection of fault detected into the raw register | CLK-CORE (register clock) | A rising edge sets the raw bit once |
| `sha_irq_inj.ent` | control out | Injection of entropy starved into the raw register | CLK-CORE (register clock) | A rising edge sets the raw bit once |
| `sha_irq_inj.tmo` | control out | Injection of DMA timeout into the raw register | CLK-CORE (register clock) | A rising edge sets the raw bit once |
| `sha_irq_inj.len` | control out | Injection of length limit into the raw register | CLK-CORE (register clock) | A rising edge sets the raw bit once |
| `sha_irq_sts.cdone` | status in | Pending and enabled context done (one bit per context) to `o_irq` | CLK-CORE (register clock) | raw AND enable |
| `sha_irq_sts.ovf` | status in | Pending and enabled window overflow to `o_irq` | CLK-CORE (register clock) | raw AND enable |
| `sha_irq_sts.udf` | status in | Pending and enabled window underflow to `o_irq` | CLK-CORE (register clock) | raw AND enable |
| `sha_irq_sts.axi` | status in | Pending and enabled AXI error to `o_irq` | CLK-CORE (register clock) | raw AND enable |
| `sha_irq_sts.cfg` | status in | Pending and enabled configuration error to `o_irq` | CLK-CORE (register clock) | raw AND enable |
| `sha_irq_sts.flt` | status in | Pending and enabled fault detected to `o_irq` | CLK-CORE (register clock) | raw AND enable |
| `sha_irq_sts.ent` | status in | Pending and enabled entropy starved to `o_irq` | CLK-CORE (register clock) | raw AND enable |
| `sha_irq_sts.tmo` | status in | Pending and enabled DMA timeout to `o_irq` | CLK-CORE (register clock) | raw AND enable |
| `sha_irq_sts.len` | status in | Pending and enabled length limit to `o_irq` | CLK-CORE (register clock) | raw AND enable |


### 11.4 APB access behavior of the CSR

Behavior of the generated module (APB-CSR-Generator 3.5, workbook with Asynchronous = 1 and Register Event Sideband = 1). The behavior was read from the generator specification; the regression of the IP simulates the generated module in both clock modes (TBD-004).

| Case | Behavior |
|---|---|
| Normal read or write | `PARA_CSR_ASYNC` = 0: 1 wait state. `PARA_CSR_ASYNC` = 1: the access crosses to `i_clk_core` and back; at most ceil(8 x Tcore / Tapb) + 7 wait states, with Tcore and Tapb the periods of the two clocks, while both clocks run and no reset is active (check APB-01) |
| Access that ends with PSLVERR | 0 wait states in both clock modes |
| Write with PSTRB not all ones | PSLVERR and no change when `i_slverr_en` = 1. When 0: OKAY, and only the byte lanes with PSTRB = 1 are written; bits of the other lanes keep their value, a write-1-to-clear bit in them is not cleared and a command bit in them gives no command |
| Address not word aligned | PSLVERR when `i_slverr_en` = 1. When 0: handled as an address that is not a register |
| Aligned address that is not a register | OKAY; read returns 0; write is ignored |
| Non-secure access (PPROT[1] = 1) | PSLVERR and no change when `i_protect_en` = 1 and `i_slverr_en` = 1. When `i_slverr_en` = 0 the access is carried out, so an integration that needs the protection sets both |
| Write-only registers (`sha_seed`) | Reads return 0 without an error; the written words are held until the seed command copies them and are then cleared by the IP |
| Reserved bits | Read as 0; write ignored |
| Reset | Registers take the workbook reset value; asynchronous assertion, release synchronous to the register clock |

## 12. Error handling and recovery

| Error ID | Detection condition | Observable response/status | Interrupt | Clear/recovery | Reset behavior |
|---|---|---|---|---|---|
| ERR-001 | Write to the message window of a context that is not absorbing (a write to a full FIFO of an absorbing context waits with `wready` low and is not an error) | Words dropped, `bresp` SLVERR; `sha_err.kind` = 1; `sha_err.ovf` counts | `sha_irq_raw.ovf` | Write 1 to the raw bit; abort the context if needed | The error record is cleared by reset and soft reset; the raw event bit is a sticky software-visible record that only a hardware reset of the register side or a software write of 1 clears, the soft reset does not clear it (DEC-029) |
| ERR-002 | Read of an empty output FIFO, except the padding of a short DMA burst (DEC-022) | `rdata` 0 and SLVERR for each beat without a word (DEC-043); `sha_err.kind` = 2; `sha_err.udf` counts | `sha_irq_raw.udf` | Write 1 | Cleared by reset |
| ERR-003 | Wrong window direction, bad context number, WRAP or reserved burst code, narrow size, partial `wstrb` (only the beat with the partial strobe is dropped, DEC-063) | SLVERR; `sha_err.kind` = 3 or 4; `sha_erra.addr` gives the address | `sha_irq_raw.axi` | Write 1 | Cleared by reset |
| ERR-004 | Command or value rejected: algorithm not built, context busy or out of range, `sha_len.tail` of W or more (W = `PARA_AXI_DW`/8; checked at `final`) or not 0 when no word was written (DEC-066), masked `init` without a seed (DEC-064, ERR-006), `sha_dmac.burst` 0 or above 256, or above `PARA_IN_DEPTH` while the context is ABSORBING (DEC-065), or above `PARA_OUT_DEPTH` with `sha_dmac.tmo` = 0 while a digest waits for the output channel (DEC-040), an option selected that is not built (DEC-041), `final` while not absorbing, `seed` with `PARA_MASK` = 0 or with the entropy-port source (DEC-025) | No state change | `sha_irq_raw.cfg` | Write 1 | Cleared by reset |
| ERR-005 | Fault detection mismatch (duplicate, parity, recompute) | Responses of `sha_sec.resp`; `sha_sts.locked` when locked; context state 0xF for a core or recompute mismatch, unchanged for a parity or sequencer mismatch | `sha_irq_raw.flt` | Soft reset command | Lock cleared by soft reset |
| ERR-006 | Masked core needs random bits and the PRNG is not seeded or has no entropy | Before the seed: `sha_cmd.init` of a masked message is rejected with `sha_irq_raw.cfg` and `sha_irq_raw.ent`, the context stays FREE (DEC-064). During the load of a new seed: the open masked contexts wait until the source is seeded again (OP-009), no masked block runs; the other contexts go on with the words that are already in their FIFOs, with digest reads and with commands | `sha_irq_raw.ent` | Seed or supply entropy, wait for `sha_sts.seeded` = 1, give `sha_cmd.init` again; write 1 | Cleared by reset |
| ERR-007 | DMA burst timer expired with a short digest | Burst padded with zeros; `sha_dvld.words` valid count | `sha_irq_raw.tmo` | Read `sha_dvld.words`; write 1 | Cleared by reset |
| ERR-008 | Message longer than 2^61 - 1 bytes (a count of exactly 2^61 is judged at `final`, because a partial last word lowers it) | Digest discarded; `sha_err.kind` = 5, `sha_err.ctx` the context, `sha_erra.addr` = 0; context returns to FREE | `sha_irq_raw.len` | Write 1 | Cleared by reset |
| ERR-009 | APB errors (not aligned, partial strobe, non-secure) | PSLVERR by the generated block (11.4) | None | None | None |

Precedence of simultaneous errors: ERR-005 over all others (the lock removes the other work); the others set their own bits at the same time and `sha_err.kind` keeps the lowest number. Retry policy: dropped words are not retried by the IP (software resends the whole message after abort); a rejected command is not queued.

## 13. Performance, power, and area

Time of one block of a core (DEC-006, measured in simulation, TBD-001), with `R` rounds (64, 80 or 24), `UNR` rounds per cycle and `PIPE` loop stages:

$$ T_{blk} = \frac{R}{UNR} \cdot PIPE + 2 \text{ cycles (one context)} \qquad T_{blk} = \frac{R}{UNR} + 2 \text{ cycles (at least } PIPE \text{ contexts ready)} $$

The formulas above hold while the core is slower than the AXI4 window; when the core is faster, one word per cycle on the window sets the time, $T_{blk} = W_{blk} + 4$ cycles with $W_{blk}$ the words of one block (DEC-032). The throughput of a core is the block size divided by $T_{blk}$. At 500 MHz (sizing assumption ASM-003, PIPE = 1):

| Case | Block bits | Cycles per block | Bits per cycle | Throughput at 500 MHz |
|---|---:|---:|---:|---:|
| SHA-256, UNR 1 | 512 | 66 | 7.76 | 3.88 Gbit/s |
| SHA-256, UNR 2 (CFG-BOOT) | 512 | 34 | 15.06 | 7.53 Gbit/s |
| SHA-256, UNR 4 (CFG-STOR) | 512 | 18 | 28.44 | 14.2 Gbit/s |
| SHA-512, UNR 1 | 1024 | 82 | 12.49 | 6.24 Gbit/s |
| SHA-512, UNR 2 (CFG-BOOT) | 1024 | 42 | 24.38 | 12.2 Gbit/s |
| SHA3-256, UNR 1 | 1088 | 26 | 41.85 | 20.9 Gbit/s |
| SHA3-256, UNR 2 (CFG-STOR), 64-bit window | 1088 | 21 | 51.81 | 25.9 Gbit/s |
| SHA3-512, UNR 1 | 576 | 26 | 22.15 | 11.1 Gbit/s |
| SHA3-512, UNR 2 | 576 | 14 | 41.14 | 20.6 Gbit/s |
| SHA3-512, UNR 4, 64-bit window | 576 | 13 | 44.31 | 22.2 Gbit/s |
| SHA3-256 masked, UNR 1, PIPE 2 | 1088 | 50 | 21.76 | 10.9 Gbit/s |

Checks of the user's numbers: 4 MiB of SHA-256 is 65536 blocks plus one padding block, 65537 x 34 = 2,228,258 cycles = 4.46 ms at 500 MHz, below 5 ms (REQ-PERF-001, margin 11 %); with SHA-384, 32769 x 42 = 1,376,298 cycles = 2.75 ms. SHA-256 UNR 2 reaches 7.53 Gbit/s, which is below 8 Gbit/s, so the storage target needs UNR 4 (14.2 Gbit/s) or SHA3-256 (REQ-PERF-002). The AXI4 window at 64-bit and 500 MHz carries 32 Gbit/s, one word per cycle: a SHA3-256 block is 17 words and a SHA3-512 block 9 words, so for a Keccak core faster than the bus the block time is the number of words plus 4 cycles (measured: 21 for SHA3-256 at UNR 2 and 4, 13 for SHA3-512 at UNR 4), and a Keccak unroll above 1 does not help SHA3-256 on a 64-bit window (DEC-032). All other rows of the table were measured and equal the formula. Selecting recompute detection halves the throughput (measured: exactly 2 x the cycles per block of the table); selecting duplicate or parity detection does not change the cycle count. These figures are estimates from the formula and the sizing clock; the hard requirements are the 5 ms and 8 Gbit/s limits at the frequency the integrator achieves (maximum frequency needed: 4 MiB in 5 ms with 65537 x 34 cycles requires at least 446 MHz).

| Metric ID | Metric | Target / limit | Conditions | Measurement method | Hard / goal |
|---|---|---|---|---|---|
| PPA-001 | Maximum frequency | At least 446 MHz for CFG-BOOT (derived above); other configurations not stated | Library, corner and voltage not chosen (TBD-005). Estimate with a free 45 nm library: 205 MHz, target not reached | STA with the SDC of section 17 | Goal until the library is chosen; at risk |
| PPA-002 | Area | Not stated; estimate 0.195 mm2 (CFG-BASE), 0.324 mm2 (CFG-BOOT) and 0.596 mm2 (CFG-BOOT with every fault detection) in a free 45 nm library | Library not chosen | Cell area from synthesis | TBD-005 |
| PPA-003 | Dynamic and leakage power | Not stated | Activity and corner not chosen | Tool power report | TBD-005 |
| PERF-001 | 4 MiB SHA-256 or SHA-384 hash time | At most 5 ms | CFG-BOOT, 500 MHz sizing | Cycle count in simulation, analysis above | Hard (user) |
| PERF-002 | Sustained throughput | At least 8 Gbit/s | CFG-STOR, one SHA-256 or SHA3-256 stream | Cycle count in simulation | Hard (user) |
| PERF-003 | Cycles per block | max(R/UNR x PIPE + 2, words per block + 4), tolerance 2 cycles (50 for the masked Keccak core). With recompute detection the core runs twice: 2 x (R/UNR x PIPE + 2), measured with UNR = 1 and PIPE = 1 | Every configuration | Simulation | Hard |

With `PARA_ZERO` = 1 a new message on the same context waits for the overwrite of the FIFOs (section 10.4). This matters for many short messages on one context: a 64-byte message on a 64-bit window uses 8 entries, so its first word can enter 26 cycles after the last digest read of the message before; with several contexts the overwrite of one context runs while another works.

**Estimate of 2026-12-30 (`syn/run_syn.sh`, RTL v0.8).** Yosys and ABC with the free 45 nm library FreePDK45 (`gscl45nm.lib`, typical corner, 1.1 V), before placement: cell delays with pin loads, no wires, no clock tree.

| Configuration | Slowest register path | Frequency | Cell area | Slowest paths |
|---|---:|---:|---:|---|
| CFG-BASE | 2.59 ns | 387 MHz | 0.195 mm2 | SHA-256 round (2.59 ns) and message schedule (2.57 ns); byte counter of the message (2.48 ns) |
| CFG-BOOT | 4.88 ns | 205 MHz | 0.324 mm2 | Double round of SHA-512 (4.88 ns) and SHA-256 (4.71 ns); byte counter of the message (4.42 ns) |
| CFG-BOOT with `PARA_FAULT_DUP`, `PARA_FAULT_PAR`, `PARA_FAULT_REDO` and `PARA_ALARM` = 1 (`run_syn.sh safe`) | 5.07 ns | 197 MHz | 0.596 mm2 | Double round of SHA-512 with its parity (5.07 ns); compare of the two sequencers (4.79 ns) |
| CFG-BOOT with `PARA_ASIL_TARGET` = 1 (`run_syn.sh asilb`) | 5.18 ns | 193 MHz | 0.618 mm2 | Double round of SHA-512 with its parity (5.18 ns); compare of the two sequencers (5.09 ns) |
| CFG-BOOT with `PARA_ASIL_TARGET` = 2 (`run_syn.sh asild`) | 5.11 ns | 196 MHz | 0.622 mm2 | Double round of SHA-256 with its parity (5.11 ns) and of SHA-512 (5.08 ns); compare of the two sequencers (4.95 ns) |

All fault detection together makes CFG-BOOT 1.8 times as large and about 4 % slower in this estimate. In its netlist the two copies share no flip-flop: 1290 flip-flops of the second sequencer, 1543 and 2567 of the second SHA-256 and SHA-512 core and 21 of the second fault logic exist beside the originals. Another synthesis tool can merge them (section 14.3).

All rows are from the same RTL. Level 1 is 3.7 % and level 2 is 4.3 % larger than the build with all single options, which also contains the recompute that the levels do not force. The new checks are on none of the slowest paths, and the frequencies are equal within the scatter of the estimate. In the level 2 netlist the second digest selection (13 flip-flops), the second AXI4 subordinate (152) and the second clear control and level of the input FIFO (22) and of the output FIFO (20) exist beside the originals.

The estimate moves by up to 10 % between two runs on slightly different RTL, because the mapping is heuristic; the default build with `PARA_CSR_ASYNC` = 1 moved by 23 % (from 2.53 ns to 3.13 ns) in the SHA-256 round, whose RTL did not change. The logic of DEC-063 to DEC-066 is on none of the slowest paths. RTL v0.7 gave 383, 218, 187, 190 and 186 MHz for the five rows. On 2026-12-26, before the changes of v0.7, it gave 368, 217, 193, 189 and 192 MHz for the five rows. On 2026-12-25 it gave 359 MHz and 213 MHz, and before the change of DEC-021 395 MHz and 217 MHz; the FIFO clear control is on none of the slowest paths and adds 21 flip-flops to these builds.

**The boot target has no support from this estimate.** CFG-BOOT needs 446 MHz (2.24 ns) for 4 MiB of SHA-256 in 5 ms; at 205 MHz the time is 10.9 ms, and 6.7 ms with SHA-384. A smaller technology and a synthesis tool that merges adders into carry-save form give shorter paths, but how much is not known. If the estimate stays above 2.24 ns with the real library, the round logic needs carry-save adders or a precomputed sum of the round constant and the message word, and the path from `sha_ctrl.ctxsel` and `i_axi_wstrb` through `o_axi_wready` to the byte counter needs a register. Timing closure is not claimed from this estimate.


## 14. RTL implementation contract

### 14.1 Required coding baseline

The VLSIT RTL Design Rules v2 (REF-003) is the mandatory RTL coding authority. The RTL deliverables shall comply with it and shall have no project-local exceptions (REQ-RTL-001). In short: one synthesizable module per `.sv` file with the module name equal to the file name; the top is a structural wrapper with ANSI ports (`input wire`, `output logic`), parameters, interconnect declarations and named instances only; active-low names end in `_n`; unsigned four-state logic vectors; `always_comb` with defaults and `always_ff` with one clock per process; `PARA_` parameters with the three PAR-02 comments, `LPARA_` derived localparams in the parameter port list; library reset synchronizers and CDC modules; bounded zero-based generate loops with the genvar in the header; named connections; no signed types, packages, interfaces, macros, initial blocks, delays, `casex`, latches or positional connections; the file header with Project, Author, AI Flow, AI Flow Page, Date and Description. Algorithm options are removed with `generate if` on the `PARA_EN_*` parameters, so that the removed logic does not reach synthesis. The register RTL comes from the generator and is never edited (R-039, R-040).

### 14.2 RTL hierarchy

| Module | Responsibility | Parent / instance | Clock/reset domains | Interface |
|---|---|---|---|---|
| `m_vlsit_sha_top` | Structural top: ports, reset synchronizers, instances | Integrator | CLK-CORE, CLK-APB | All ports of 6.2 |
| `m_vlsit_csr_sha` | Generated register block | top / `u_csr` | CLK-APB, CLK-CORE | APB4, field ports |
| `m_vlsit_sha_axi_sub` | AXI4 subordinate and window decode | top / `u_axi` | CLK-CORE | AXI4, FIFO push and pop |
| `m_vlsit_sha_ctx_fifo` | Context FIFOs (generate loop of library FIFOs), instantiated twice | top / `u_in_fifo`, `u_out_fifo` | CLK-CORE | Push, pop, level, clear |
| `m_vlsit_sha_fifo_clr` | Clear control of one FIFO: pointer reset and overwrite of the used entries (DEC-021) | ctx_fifo / `gen_fifo[i].u_clr` | CLK-CORE | Clear, busy, zero write |
| `m_vlsit_sha_seq` | Context state machines, block feed, counters, error record | top / `u_seq` | CLK-CORE | CSR fields, FIFOs, cores |
| `m_vlsit_sha_pad` | Padding logic | seq / `u_pad` | CLK-CORE | Bytes in, padded block out |
| `m_vlsit_sha_core256` | SHA-224/256 compression | top / `u_core256` (generate) | CLK-CORE | Block, state |
| `m_vlsit_sha_core512` | SHA-384/512/512-t compression | top / `u_core512` (generate) | CLK-CORE | Block, state |
| `m_vlsit_sha_keccak` | Keccak-f[1600] | top / `u_keccak` (generate) | CLK-CORE | Block, state |
| `m_vlsit_sha_keccak_dom` | Masked Keccak-f[1600] | top / `u_keccak_dom` (generate) | CLK-CORE | Block, shares, random |
| `m_vlsit_sha_prng` | Mask random generator | top / `u_prng` (generate) | CLK-CORE | Seed, entropy |
| `m_vlsit_sha_ctxmem` | Context memory | top / `u_ctxmem` | CLK-CORE | Read, write |
| `m_vlsit_sha_dma` | DMA handshake and burst timer | top / `u_dma` (generate) | CLK-CORE | Request, ack, levels |
| `m_vlsit_sha_seq_sig` | Compare vector of a sequencer | top / `gen_lane_b.u_sig`, `gen_lane_b.u_sig_b` (generate) | CLK-CORE | Sequencer outputs, vector |
| Duplicates with `PARA_FAULT_DUP` = 1 | Second sequencer and second core of each kind; second fault logic | top / `gen_lane_b.u_seq_b`, `gen_lane_b.gen_*_b`, `gen_fault_b.u_fault_b` | CLK-CORE, same reset as the originals | As the originals |
| Duplicates with `PARA_ASIL_TARGET` = 2 | Second digest selection, second AXI4 subordinate and their compare vectors; second clear control and level of each FIFO | top / `gen_lane_b.gen_outp_b.u_outp_b`, `gen_axi_b.u_axi_sub_b`; ctx_fifo / `gen_ctl` | CLK-CORE, same reset as the originals | As the originals |
| `m_vlsit_sha_axi_sig`, `m_vlsit_sha_outp_sig` | Compare vectors of an AXI4 subordinate and of a digest selection | top / `gen_axi_b.u_axi_sig*`, `gen_outp_b.u_outp_sig*` | CLK-CORE | Outputs, vector |
| `m_vlsit_sha_edc` | Check bits of the error detecting code | ctx_fifo / `gen_edc.u_edc_wr`, `u_edc_rd`; ctxmem / `gen_edc.u_edc_*` | CLK-CORE | Data, tag, check bits |
| `m_vlsit_sha_fault` | Fault detection and responses | top / `u_fault` | CLK-CORE | Core outputs, responses |
| `m_vlsit_sha_irq` | Events and outputs | top / `u_irq` | CLK-CORE | Events, `o_irq`, `o_alarm` |
| `m_vlsit_sha_outp` | Digest word pusher: reads the stored state and writes digest words to the output FIFO | top / `u_outp` | CLK-CORE | Context memory read port, FIFO push |
| `m_vlsit_sha_sel` | Selected-context glue (HIE-02: keeps the top free of logic) | top / `u_sel` | CLK-CORE | Events, selects |
| `m_vlsit_rst_sync` (library) | Reset release | top / `u_rst_core`, `u_rst_apb` | Per domain | Reset |

Each context FIFO is an instance of `m_vlsit_sfifo_top` of `002_SyncFIFO` inside `m_vlsit_sha_ctx_fifo`, which the top instantiates twice as `u_in_fifo` and `u_out_fifo` (DEC-015); the synchronizers reuse the cells of `000_Common` (DEP-001, DEP-002). The top holds no functional logic; state is owned by `m_vlsit_sha_seq`, the cores, the context memory and the FIFOs.

### 14.3 Synthesis assumptions

| Item | Value / source |
|---|---|
| Top / source file list | `m_vlsit_sha_top`; `filelist.f` written by the RTL step |
| Frontend version and options | Not chosen; the project flow (Yosys / Verilator, from the OSS CAD Suite) is used for lint and for the estimate of section 13 (`syn/run_syn.sh`) |
| Parameters/configuration | CFG-BASE, CFG-BOOT, CFG-STOR, CFG-FULL of section 8 |
| Libraries/corners | None chosen (TBD-005); the estimate uses FreePDK45, typical corner |
| Duplicates | The two copies are logically identical, so a synthesis tool may merge them. Register merging, boundary optimization and ungrouping shall be off for `gen_lane_b`, `gen_fault_b`, `gen_axi_b` and `gen_ctl`, and the netlist shall be checked for the flip-flops of both copies (DEC-048) |
| Memory flow | Flip-flops by default; SRAM macro by `PARA_CTX_MEM` = 1 (TBD-006) |
| Lint rule configuration | The rule check and lint of the skill `vlsit-rtl-generator` |

## 15. Verification specification

### 15.1 Scope and strategy

Block-level simulation of the top with a testbench built from this specification and the two NIST standards (never from the RTL, R-023); protocol checkers for AXI4 and APB4; an independent reference model (a software SHA-2 and SHA-3 implementation, plus the NIST example values) for digests; formal checks of the sequencer invariants; CDC check of the register crossing; lint and elaboration checks of the four configurations and of every illegal combination; fault injection by force in simulation. Seeds of random tests are recorded in the logs and are reproducible. Emulation and post-silicon tests are outside this specification.

### 15.2 Requirement-based test plan

| Test ID | Requirements | Scenario / stimulus | Expected result | Test type | Configuration |
|---|---|---|---|---|---|
| TEST-001 | REQ-FUNC-001, REQ-FUNC-003 | Every enabled algorithm, messages of 0, 1, rate-1, rate, rate+1, 2 x rate bytes and the NIST example messages | Digest equals the model and the standard | Directed and random | CFG-BASE, CFG-BOOT, CFG-STOR, CFG-FULL |
| TEST-002 | REQ-FUNC-002 | Elaborate with each `PARA_EN_*` alone; list instances and synthesize | Only the cores and logic of that algorithm exist | Elaboration and synthesis | One-algorithm configurations |
| TEST-003 | REQ-FUNC-004 | Last word with every `sha_len.tail` value, lengths that need a second padding block | Correct padding | Directed | All |
| TEST-004 | REQ-FUNC-005 | Init and final with no word | Digest of the empty message | Directed | All |
| TEST-005 | REQ-FUNC-006 | 2 to 16 messages with random word order and random lengths | Each digest equals the single-message digest | Random | CFG-STOR, CFG-FULL |
| TEST-006 | REQ-FUNC-007 | SHAKE128 and SHAKE256, read 1 to 1000 bytes | Output equals the model prefix | Directed and random | CFG-FULL |
| TEST-007 | REQ-FUNC-008 | Abort and soft reset in each state | Context FREE, FIFOs empty | Directed | All |
| TEST-008 | REQ-FUNC-009 | Preset the byte counter of a context two words below 2^61 (testbench `ctot`; the limit itself is not a parameter) and exceed it | Length-limit event, context freed, digest discarded, context usable again | Directed (`limit64`) | CFG-BASE |
| TEST-009 | REQ-IF-001, REQ-IF-002 | Legal and illegal bursts, backpressure, IDs, 32/64/128-bit widths | At least 20 assertions on AXI4 hold and fire; SLVERR cases as 6.3 | Protocol checker | All widths |
| TEST-010 | REQ-IF-003, REQ-REG-001 | Register access of every case of 11.4; generator test | PSLVERR cases as stated; ports equal the workbook | Protocol checker, generator test | All |
| TEST-011 | REQ-IF-004 | 4-phase handshake, burst size, timeout | Handshake legal; short burst padded | Directed | CFG-BOOT, CFG-STOR |
| TEST-012 | REQ-IF-005, REQ-SEC-003 | Entropy request and seeding: eight words from the port after reset and after a soft reset; seed words and `sha_cmd.seed`; `seed` rejected with the entropy port; a masked message before the seed is rejected with `sha_irq_raw.ent` and `sha_irq_raw.cfg` and works after the seed (ERR-006) | Request and valid per 6.3; `sha_sts.seeded` as in OP-009; digest equal to the reference | Directed (`mask_ent`, `mask_reg`, unit test of the PRNG against a Python model) | CFG-FULL |
| TEST-013 | REQ-CLK-001 | APB and core clock ratios 1:1, 1:3, 7:2 | Registers correct; PREADY waits | Directed, CDC | CFG-FULL |
| TEST-014 | REQ-RESET-001 | Reset in each domain, mid-burst reset, soft reset | Values as 7.3 | Directed | All |
| TEST-015 | REQ-PARAM-001 | Each illegal combination of section 8 | Elaboration error naming the parameter | Elaboration | None built |
| TEST-016 | REQ-ERR-001 | Every ERR of section 12 | Event, record and recovery as stated; other contexts unchanged | Directed | CFG-FULL |
| TEST-026 | REQ-FUNC-006, REQ-FUNC-008, REQ-IF-001, REQ-IF-004, REQ-ERR-001, REQ-INT-001, REQ-SEC-001, REQ-SEC-002 | Interactions of functions that the directed tests avoid: `init` during the zeroing sweep, a fault with a block still queued, a held RDATA beat, a gate or lock that rises during a burst, a DMA message with a short last burst, two contexts that finish together, a masked message without a seed beside another context, a clear of one done bit while another is set | The behavior of the section named in each test; every test has a control case without the trigger | Directed (`review_*` suites, `gen_review.py`) | 64-bit and 32-bit window, with and without zeroing, masking and recompute |
| TEST-027 | REQ-IF-001, REQ-ERR-001, REQ-INT-001 | Digest read before the done event, after the last word, and SHAKE output read faster than it is squeezed (DEC-043) | SLVERR, zero and the underflow event for each beat without a word; the digest that follows is complete; the done event comes with the whole digest in the FIFO | Directed (`DEC043_*` of the `review_*` suites), checkers IP-AXI-11 and X-IRQ-AXI-01 | 64-bit and 32-bit window |
| TEST-017 | REQ-INT-001 | Events, enable, injection, clear | `o_irq` equals the OR | Directed | All |
| TEST-018 | REQ-PERF-001, REQ-PERF-002, REQ-PERF-003 | Count cycles of 4 MiB SHA-256 and SHA-384 on CFG-BOOT and of a long SHA-256 and SHA3-256 stream on CFG-STOR | Cycles within the formula tolerance and under the limits at the stated clock | Simulation | CFG-BOOT, CFG-STOR |
| TEST-019 | REQ-SEC-001 | Read the last digest word, then probe the state memory, the FIFO levels, the assembly buffers and the core registers | State, buffers and core registers zero and the FIFOs empty within 3 cycles; the used entries of both FIFOs zero within the FIFO depth plus 24 cycles, also after abort, clear, soft reset and a reset followed by a soft reset; a message that starts during the overwrite gives the right digest (tests `DEC021_*`) | Directed | CFG-BASE with `PARA_ZERO` |
| TEST-020 | REQ-SEC-002 | Force a bit flip in a core, in the state and in a recompute | Fault event and each response of `sha_sec.resp` | Fault injection | CFG-STOR, CFG-FULL |
| TEST-028 | REQ-SEC-004, REQ-SEC-005 | Flip one bit of the assembly buffer, the prefetch slot, the byte counter, the push flag, the front end state, the chaining value and the result in the done cycle; with the duplicate also of the second sequencer and core; flip the words of the output FIFO before a read with and without back pressure | Fault event, lock and alarm; every beat of the digest read is SLVERR with data 0; the next message after a soft reset is right | Fault injection (`fsafe_par64`, `fsafe_dup64`) | CFG-FULL |
| TEST-029 | REQ-SEC-006 | The same faults with `PARA_FAULT_ON` = 1, `sha_sec` at its reset value and at 0 | As TEST-028 | Fault injection (`fsafe_on64`) | CFG-FULL |
| TEST-030 | REQ-SEC-007 | Set each bit of `sha_ftst.sel` alone and hash a short message | Fault event, gate and alarm for each checker; no event before and after | Directed (`fsafe_on64`); one mutant of the RTL for each disabled checker shall be found. In every suite with `PARA_FAULT_DUP` = 1 the testbench also compares the verdicts of the two copies of the fault logic in every cycle without a self-test bit; a mutant with one wrongly connected compare input shall be found by this check | CFG-FULL |
| TEST-031 | REQ-SEC-006 | The functional suites with the detection always on | No fault event in any suite | Regression (`fsafe_main64`, `fsafe_dma64`, `fsafe_dma32`, `fsafe_ctx16`, `fsafe_mask64`, `fsafe_async64`) | CFG-FULL |
| TEST-032 | REQ-SEC-008 | Force the soft reset acknowledge of the first sequencer to 1 | Fault event, lock and alarm; the alarm stays after the force ends. The test fails on the RTL before DEC-049 | Fault injection (`asil_rec07`) | `PARA_FAULT_DUP`, `PARA_ALARM` = 1 |
| TEST-033 | REQ-SEC-009 | Flip 1, 2 and 3 bits of a word of the input FIFO, of the output FIFO and of the context memory; move the read pointer of the input FIFO by one word forward and backward; suppress one write of the context memory | Fault event, lock and alarm; every beat of the digest read is SLVERR with data 0; the next message after a soft reset is right | Fault injection (`asil_b64`, `asil_b32`, `asil_d64`, `asil_d32`); enumeration of the code | Level 1 and 2 |
| TEST-034 | REQ-SEC-010 | Change the word offset of one digest selection at different words, for SHA-256, SHA-512 and SHA3-512 | As TEST-033 | Fault injection (`asil_d64`, `asil_d32`) | Level 2 |
| TEST-035 | REQ-SEC-011 | Full stuck, empty stuck, two wrong bits of the level, wrong state of the clear control | Fault event, lock and alarm; the next message after a soft reset is right | Fault injection (`asil_d64`, `asil_d32`) | Level 2 |
| TEST-036 | REQ-SEC-012 | Change the read beat counter, the held word, the data output and the write context of the first AXI4 subordinate | As TEST-035; the alarm comes within 3 cycles after the first difference | Fault injection (`asil_d64`, `asil_d32`) | Level 2 |
| TEST-037 | REQ-SEC-007, REQ-SEC-006 | Each bit of `sha_ftst.sel` alone; the functional suites at both levels | A fault event for each bit; no fault event in the functional suites. For each new check one mutant of the RTL without it shall be found | Directed (`asil_b64`, `asil_d64`), regression (`asil_b_*`, `asil_d_*`) | Level 1 and 2 |
| TEST-038 | REQ-IF-004, REQ-ERR-001 | While a zero-padded DMA burst of context 0 is open, read the empty digest window of context 1; once with `sha_ctrl.ctxsel` unchanged and once with it changed to context 1 after the acknowledge. Then read the burst and one word more (DEC-055) | Context 1: SLVERR, zero and the underflow event. Context 0: the whole burst with its padding is OKAY without an underflow event; the word after it gets SLVERR | Directed (`DMA_padding_*` in `dma64`, `dma32`, `dma128` and the suites that use the same files) | `PARA_DMA` = 1, more than one context |
| TEST-039 | REQ-IF-004 | `abort`, `clear` and soft reset for the context of an open burst and for another one, with a full, a padded and two open output bursts, an open input burst and a waiting request (DEC-058) | Only the bursts of the commanded context end; the request of the next message rises; the padding of the other context stays OKAY | Directed with a reference model (`inter_dma64`, `inter_dma32`, `asil_d_inter_dma`; `gen_interact.py`) | `PARA_DMA` = 1, more than one context |
| TEST-040 | REQ-IF-004 | Two contexts with a digest, the second selected before the burst of the first is read; two open bursts of one context, the second one padded; a whole message of the second context, disable and enable beside an open burst (DEC-057) | The second context waits and is then served; every beat of both bursts is OKAY with the right word | As TEST-039 | As TEST-039 |
| TEST-041 | REQ-IF-004 | Input burst with a change of `sha_ctrl.ctxsel` before the words are written; short last burst; `final` and `abort` of the first context (DEC-057) | The other context gets its request after the first burst ends | As TEST-039 | As TEST-039 |
| TEST-042 | REQ-SEC-003 | `sha_cmd.seed` 0 to 63 cycles after the start of masked blocks, and twelve seed commands in a row (DEC-056) | No round uses random bits of a source that is not seeded (MASK-06); each command ends within the limit; digests right; no configuration event | Directed (`inter_seed64`, `inter_seed32`, `asil_d_inter_seed`) | `PARA_MASK` = 1, `PARA_SEED_SRC` = 1 |
| TEST-043 | REQ-IF-004 | Random select, init, write, final, abort, clear, soft reset, acknowledge, read and DMA setup on up to three contexts, four seeds of 700 steps. The expected request pins and data come from a reference written from 6.3 | Both request pins right after every step; data and padding right; no underflow event | Random with a reference model (`inter_dma64`, `inter_dma32`, `inter_dma16c`, `asil_d_inter_dma`) | 2, 4 and 16 contexts, 32-bit and 64-bit window |
| TEST-044 | REQ-IF-004, REQ-FUNC-007 | Short bursts of SHAKE-128 alone, after full bursts and beside a second context; the FIFO is filled again while the burst is read; `abort`, `clear`, soft reset and disable while it is open (DEC-059) | The valid words, then zero words; the next burst goes on with the next word of the SHAKE output; no word is lost | As TEST-039 | As TEST-039 |
| TEST-045 | REQ-IF-004 | One case for each bin of COV-007 that TEST-039 to TEST-044 leave open: the state of the channel is set up, one operation follows, then the context of the open burst is selected again before its burst ends | Both request pins after the operation and after the selection; every word of the open bursts | As TEST-039 | As TEST-039 |
| TEST-046 | REQ-FUNC-006 | Random commands, message words and digest reads on all contexts, two seeds for each bus width; the expected digests come from the Python library `hashlib` | Every digest and every context state | Random with a reference model (suites `inter_blk64` (64-bit bus, 4 contexts) and `inter_blkm32` (32-bit bus, 3 contexts, masking); `gen_blocks.py`) | More than one context |
| TEST-047 | REQ-FUNC-006, REQ-SEC-003 | `init`, `final`, `abort`, `clear`, `seed` and soft reset for the own and for another context while a block is assembled, queued or run; `init` of the context that ran last, 0 to 33 cycles around the start of a block of another context and while that block waits for a new seed (DEC-060) | The digests of all other contexts; a legal `init` is accepted | Directed (suites `inter_blk64` (64-bit bus, 4 contexts) and `inter_blkm32` (32-bit bus, 3 contexts, masking); `gen_blocks.py`) | More than one context |
| TEST-048 | REQ-FUNC-006, REQ-IF-001 | The same commands during an open write burst and an open read burst, with moving and stalled channels | Responses and digests of both contexts | Directed (suites `inter_blk64` (64-bit bus, 4 contexts) and `inter_blkm32` (32-bit bus, 3 contexts, masking); `gen_blocks.py`) | More than one context |
| TEST-049 | REQ-FUNC-006, REQ-SEC-001 | Push, pop and clear of an empty, partly filled, full and clearing FIFO; commands while digest words are pushed or wait for room | Digests of both contexts; time limits of 10.4 | Directed (suites `inter_blk64` (64-bit bus, 4 contexts) and `inter_blkm32` (32-bit bus, 3 contexts, masking); `gen_blocks.py`) | More than one context |
| TEST-050 | REQ-INT-001, REQ-ERR-001 | An event in the same cycle as a write 1 to clear; several command bits in one write; random register accesses against a model built from the register workbook, also with an asynchronous APB clock (`inter_csr_async`) | Register values, events and `o_irq` | Directed and random with a reference model (suites `inter_blk64` (64-bit bus, 4 contexts) and `inter_blkm32` (32-bit bus, 3 contexts, masking); `gen_blocks.py`) | All |
| TEST-051 | REQ-SEC-002 | The core and its duplicate report done in different cycles: done flag of the duplicate early, duplicate ahead, duplicate behind, done flag of the first core early, pulse on the done flag of the duplicate; SHA-256, SHA-512 and SHA3-256 (plain and masked core), one and several blocks, responses 0, 3 and 4, and 11 and 15 on a `PARA_ASIL_TARGET` = 2 build | Fault event, no done event, no digest word, context state 0xF (0 after the clear response), correct digest after the soft reset. With response 0: correct digest of another context, `sha_sts.idle` = 0 while words of the dropped message are left, `abort` frees the context and `idle` returns to 1 | Fault injection (suites `fault_skew64`, `fault_skew_redo64`, `fault_skew_mask64`, `asil_d_skew64`; `gen_fault.py`) | CFG-STOR, CFG-FULL |
| TEST-052 | REQ-IF-003, REQ-ERR-001 | Every PSTRB value on every read-write register, on write-1-to-clear bits and on a command with `i_slverr_en` = 0; `sha_len.tail` = 0, 1, W - 1, W, W + 1 and above | Only the selected byte lanes change; W and above rejected | Directed and random with a reference model (suite `formal_if64`; `gen_blocks.py`) | All |
| TEST-053 | REQ-IF-001, REQ-IF-004 | Withdrawal of a request for each reason of DEC-031, then a late acknowledge, for both channels; abort, clear and soft reset while a read beat waits for RREADY | No request while the acknowledge is high, no burst counted; the waiting beat keeps its data | Directed (suite `formal_if64`; `gen_blocks.py`) | `PARA_DMA` = 1 |
| TEST-054 | REQ-SEC-002 | A fault in one context while a digest of another context waits in the output FIFO; the digest is read after the fault, or the read burst is open when the fault comes; responses 0, 1, 2, 3 and 8 | With gate or lock every beat decided after the fault is SLVERR with data 0, an AXI error is recorded and no word leaves the FIFO; without them the digest is right | Fault injection (suite `fault_gate64`; `gen_fault.py`) | CFG-STOR, CFG-FULL |
| TEST-055 | REQ-IF-001, REQ-ERR-001 | Write bursts with one partial strobe at each position; bursts whose addresses run past offset 0x7FF | SLVERR, kind 4, the good beats stored in order (level and digest); the crossing burst stays in its context with OKAY | Directed (suites `axi_rules64`, `axi_rules32`; `gen_rules.py`) | `PARA_DMA` = 1, CFG-MASK |
| TEST-056 | REQ-IF-001, REQ-ERR-001 | `abort`, `clear` and soft reset while a write burst waits for room; `abort` or `clear` with `init` in the same write and in the next one while up to 250 beats of the old burst are still open | The burst ends with SLVERR, kind 1, nothing stored; no word of the old burst enters the new message, whose digest is right | Directed (same suites) | `PARA_DMA` = 1, CFG-MASK |
| TEST-057 | REQ-IF-001, REQ-SEC-003 | Masked `init` without a seed; the same after the seed; a new seed during a masked message with a write burst of 250 beats; a full FIFO with the core disabled, released by `abort` and by `sha_ctrl.en`; write to a FREE context and after `init` during the FIFO overwrite | Rejected with the events `cfg` and `ent`, context FREE, other contexts and messages without masking work; accepted after the seed; no word lost; both releases work; rejected at once when FREE, stored after `init` | Directed (same suites) | CFG-MASK |
| TEST-058 | REQ-IF-004, REQ-ERR-001 | `sha_dmac.burst` 0, 1, limit - 1, limit, limit + 1, 257 and 511 on the input channel; the input limit, its neighbour, 255, 256 and 257 on the output channel with the timer; input FIFO 64 and 16 deep | Request for the legal values, and the digest with its zero padding; no request and the configuration event for the others; no event while `dmaen` = 0 or, for a size above the input limit, while the context is FREE | Directed (same suites and `axi_rules_in16`) | `PARA_DMA` = 1 |
| TEST-059 | REQ-FUNC-004, REQ-ERR-001 | `final` without a word and every value of `sha_len.tail` from 1 to W, and 255; then the missing words, or `final` with 0; one word with every tail | Rejected with the configuration event, context still ABSORBING; then the right digest and no event | Directed (same suites) | CFG-MASK |
| TEST-060 | REQ-SEC-004, REQ-SEC-012 | Data bit of the read data output stuck at 1, and the read response output stuck at OKAY, for a whole digest read | At most one wrong word as OKAY, SLVERR for the later beats (data fault); no wrong word that is not zero (response fault); alarm within 3 cycles and fault event in both cases | Fault injection (suites `asil_d_axi_out64`, `asil_d_axi_out32`) | CFG-ASILD |
| TEST-061 | REQ-SEC-006, REQ-SEC-003 | The entropy port test of TEST-012 at both safety levels | Digests right, no fault event | Regression (suites `asil_b_ent64`, `asil_d_ent64`) | CFG-ASILB, CFG-ASILD with `PARA_MASK` = 1, `PARA_SEED_SRC` = 0 |
| TEST-021 | REQ-SEC-003 | Masked digests of every SHA-3 and SHAKE algorithm equal the reference for several seeds; share 1 is not zero during a masked block and is zero for an unmasked one; Welch t-test of the Hamming weight of each share in every cycle of a block, fixed message against random messages, with a control run without masking | Digest equal; |t| below 4.5 for both shares in all 48 cycles; the control run exceeds 4.5 (the test can see a leak) | Directed, statistical (`mask_reg`, `mask_stat`, `mask_statctl`, `verification/env/legacy_scripts/mask_stat.py`), inspection | CFG-FULL |
| TEST-022 | REQ-RTL-001 | `vlsit_rtl_check.py`, lint, `vlsit_csr_generate.py verify` | No error | Static | All |
| TEST-023 | REQ-DFT-001 | Scan insertion trial and check for clock gates | No gating cell | Static (`verification/env/legacy_scripts/static_checks.py` checks the clock structure and the absence of gating cells; the scan insertion trial needs a DFT tool and is not done) | All |
| TEST-024 | REQ-PD-001 | Load the SDC of section 17 | Constraints complete | Static (`static_checks.py` checks that every port and clock of the SDC exists in the top module and every clock port has a clock; the load into an STA tool is not done) | All |
| TEST-025 | REQ-RESET-001 | Random power-up state instead of a four-state X check | Same output hash with zero and with random initial values (3 seeds); the control mutant differs | Directed (`verification/env/legacy_scripts/xcheck.py`) | CFG-FULL without masking, `PARA_ZERO` = 0 and 1; the control mutant with 0, because with 1 every FIFO entry is overwritten before its first use |

### 15.3 Assertions and coverage

| Property / coverage ID | Intent | Requirements | Checker / source set | Acceptance criterion |
|---|---|---|---|---|
| SVA-001 / COV-001 | AXI4 valid and payload stable until ready (at least 20 properties on AXI4, 20 on APB4) | REQ-IF-001, REQ-IF-003 | Verification protocol checkers | Pass, every property fires at least once |
| SVA-002 / COV-002 | A context is in exactly one state; a core holds at most one block | REQ-FUNC-006 | Verification | Never violated |
| SVA-003 / COV-003 | `o_irq` equals the OR of the masked events | REQ-INT-001 | Verification | Never violated |
| SVA-004 / COV-004 | Each channel of the DMA handshake follows the 4-phase order | REQ-IF-004 | Verification | Never violated |
| SVA-006 / COV-007 | A DMA request rises in a limited time while its condition holds, and never without it (DMA-01 to DMA-05); cross of 9 operations, the state of each channel and own or other context; for the output channel also hash or SHAKE (COV-009); `abort` or `clear` of another context, then the context of the open burst selected again before its burst is read (COV-010). A bin counts only in the suite that hits it and only when a check observes its consequence; the plan and the results are in `verification/docs/interaction.json` | REQ-IF-004 | Verification | Never violated; every bin that is not excluded with a reason is hit in `inter_dma64` and in `inter_dma32`, each counted alone |
| SVA-007 | Every round of a masked block uses random bits of a seeded source (MASK-06) | REQ-SEC-003 | Verification | Never violated |
| SVA-008 / COV-011 | Progress and event checks SEQ-01 to SEQ-03, FIFO-01, FIFO-02, OUT-01, CSR-01 to CSR-03, PRNG-01 and PRNG-02 (time limits of 10.1, 10.2, 10.4 and 11.3), FLT-01 and FLT-02: the result of a block with a compare mismatch, or whose cores reported done in different cycles, is not written; APB-01: wait states of 11.4; cross of operation, state, own or other context and variant for the blocks `seq`, `axi_sub`, `ctx_fifo`, `outp`, `csr` and `prng`. A bin counts only when a digest compare or a register check that depends on it passed afterwards | REQ-FUNC-006, REQ-IF-001, REQ-INT-001, REQ-SEC-002, REQ-SEC-003 | Verification, functional coverage | Never violated; every bin hit or excluded with a reason |
| SVA-005 / COV-005 | After the last digest word with zeroing, the state memory word and the core registers are zero and the FIFOs are empty in 3 cycles; SVA-005d and SVA-005e: the used FIFO entries are zero within the depth of the deeper FIFO plus 24 cycles after a clear, and before the next word enters (DEC-021) | REQ-SEC-001 | Verification | Never violated |
| COV-006 | Cross of algorithm x length class x context count x window width | REQ-FUNC-001 | Functional coverage | Every bin hit |

X policy: no X on any output after reset; resetless memories are read only after a write (7.3). The simulator of the testbench is two-state, so the check is the random power-up test TEST-025: zero and random initial register and memory values give identical outputs; X pessimism and optimism of a four-state simulator are not checked. Line coverage target: a baseline is measured first and the target is asked of the designer (R-047).

### 15.4 Formal, CDC, and RDC

| Analysis | Scope | Assumptions / constraints | Evaluation method |
|---|---|---|---|
| Formal | Sequencer: state exclusivity, FIFO bounds, command acceptance, lock | Inputs legal per 6.3 | SymbiYosys bounded and unbounded proof |
| CDC / RDC | CDC-001 to CDC-004, reset release | The clocks are asynchronous when `PARA_CSR_ASYNC` = 1 | CDC tool or the structural checks of the skill; simulation with ratio sweep |

## 16. DFT and testability

| Topic | Requirement / decision |
|---|---|
| Scan architecture and scan eligibility | All flip-flops scannable; the SRAM macro (when `PARA_CTX_MEM` = 1) is wrapped by the integrator |
| Scan/test clocks, controls, reset behavior | None in the IP: scan clock, scan enable and test reset are inserted by the SoC DFT flow (the port list has no test port, N/A (not applicable to this item)) |
| Test-mode entry/exit and safe state | Owned by the SoC DFT flow |
| MBIST, memory repair, LBIST | MBIST of the context-memory macro by the integrator when used; the FIFOs are flip-flop or inferred memory; LBIST not supported |
| Test access, wrappers, test points | None |
| Clock-gating test enable | N/A: the IP has no clock gating cell (REQ-DFT-001) |
| ATPG constraints and exclusions | The static ports `i_protect_en` and `i_slverr_en` are tied during scan; the fault-detection mismatch flops are scannable |
| DFT insertion architecture and generated test artifacts | SoC level |

## 17. Physical design and timing integration

### 17.1 Timing constraints and budgets

The SDC of the IP is `sdc/sha_top.sdc`; the contract below is what it contains. The IP owns the clock definitions of its two ports and the exceptions of 17.1.3; the integrator supplies the periods and the I/O delays.

#### 17.1.1 Clock and analysis scenarios

| Clock ID | Port / source object | Primary/generated and master | Period, waveform, phase / ratio | Latency / uncertainty / transition | Clock group / mode | Constraint source |
|---|---|---|---|---|---|---|
| CLK_CORE | `i_clk_core` | Primary | Integrator; sizing 2 ns (ASM-003) | Integrator | Asynchronous to CLK_APB when `PARA_CSR_ASYNC` = 1 | SDC of the IP (`sdc/sha_top.sdc`) |
| CLK_APB | `i_clk_apb` | Primary | Integrator | Integrator | same | same |

Corners, views and modes are chosen by the integrator (TBD-005).

#### 17.1.2 Interface timing budgets

| Interface / port group | Direction | Reference clock | External min / max delay | Input transition / output load | IP timing budget | Mode / condition | Constraint source |
|---|---|---|---|---|---|---|---|
| AXI4 inputs, DMA ack, entropy | Input | CLK_CORE | Planning value: max 60 % of the period, min 0 (ASM-011) | Integrator | 40 % of the period | All | `sdc/sha_top.sdc` |
| AXI4 outputs, requests, `o_irq`, `o_alarm` | Output | CLK_CORE | Planning value: max 60 % of the period, min 0 (ASM-011) | Integrator | 40 % of the period | All | same |
| APB inputs | Input | CLK_APB | Planning value as above | Integrator | 40 % | All | same |
| APB outputs | Output | CLK_APB | Planning value as above | Integrator | 40 % | All | same |
| `i_protect_en`, `i_slverr_en` | Input | None | Static after reset | N/A (not applicable to this item) | N/A (not applicable to this item) | All | EXC-002 |

Max transition, max capacitance, max fanout and driving cell are given by the library flow (TBD-005).

#### 17.1.3 Timing exception inventory

| Exception ID | Type / SDC command | From | Through | To | Value and setup/hold/min/max meaning | Mode / condition | Technical rationale |
|---|---|---|---|---|---|---|---|
| EXC-001a | `set_max_delay` with `-ignore_clock_latency`, and `set_false_path -hold` | `CLK_APB` | None | `CLK_CORE` | Setup: one period of `CLK_CORE`; hold: not checked | `PARA_CSR_ASYNC` = 1 | Request bits and the write address, data and strobes that travel with them. The register side uses the data at least one `CLK_CORE` period after the request flop changes, so the bound keeps the bundle stable (CDC-001) |
| EXC-001b | same | `CLK_CORE` | None | `CLK_APB` | Setup: one period of `CLK_APB`; hold: not checked | `PARA_CSR_ASYNC` = 1 | Acknowledge bits and the read data that travel with them (CDC-001) |
| EXC-002 | `set_false_path` | `i_protect_en`, `i_slverr_en` | None | Registers of the CSR block | Removes the path from timing | All | The ports are constant after reset (6.2) |

No multicycle exception is used. An asynchronous clock group is not used, because it would remove the bound of EXC-001 from the bundled data. The integrator shall not add one between these two clocks. The file `sdc/sha_top.sdc` is the constraint source; the lines below are its core for `PARA_CSR_ASYNC` = 1.

```tcl
create_clock -name CLK_CORE -period <period> [get_ports i_clk_core]
create_clock -name CLK_APB  -period <period> [get_ports i_clk_apb]
set_max_delay <CLK_CORE period> -ignore_clock_latency -from [get_clocks CLK_APB]  -to [get_clocks CLK_CORE]
set_max_delay <CLK_APB period>  -ignore_clock_latency -from [get_clocks CLK_CORE] -to [get_clocks CLK_APB]
set_false_path -hold -from [get_clocks CLK_APB]  -to [get_clocks CLK_CORE]
set_false_path -hold -from [get_clocks CLK_CORE] -to [get_clocks CLK_APB]
set_false_path -from [get_ports {i_protect_en i_slverr_en}]
```

### 17.2 Physical assumptions

| Topic | Requirement / assumption |
|---|---|
| Hard/memory macros and views | Optional SRAM macro for the context memory |
| Floorplan, placement region, pin placement | Not stated |
| Utilization/congestion target | Not stated |
| Power intent, clock/reset trees | One power domain; two clock trees |
| High-fanout controls, physical-only cells | The context select and the core enables fan out to many registers; buffering by the flow |
| ECO/spare cells | Not stated |
| Extraction and timing-analysis corners | Integrator |
| Delivery form: RTL/netlist/hardened layout | Soft RTL; the SoC requirements are those of 17.1, implementation guidance is the rest |

### 17.3 Integration checklist

The system integrator checks each point; the IP cannot check them itself.

| Item | What the system shall provide or decide | Source |
|---|---|---|
| Synchronous inputs | The AXI4, DMA acknowledge and entropy inputs are synchronous to `i_clk_core`; a DMA controller or entropy source of another clock needs its own synchronizer | ASM-008 |
| One-sided reset | With `PARA_CSR_ASYNC` = 1, `i_rst_n_apb` or `i_rst_n_core` alone is asserted only while no APB transfer is open; otherwise both are asserted | ASM-015 |
| Command registers | Drivers on several CPU cores share one lock around `sha_ctrl.ctxsel` and the command registers | ASM-010, DEC-012 |
| Access rights of the windows | The interconnect restricts the AXI4 windows; they have no privilege check | Section 18 |
| Seed | With `PARA_MASK` = 1 the 256-bit seed comes from a true random source | ASM-013, DEP-004 |
| Reseed interval | One seed is used until the next soft reset. The system documentation states how often software gives `sha_cmd.srst` and a new seed; the IP counts nothing and gives no limit | ASM-014 |
| Certification | The random bit source is suitable for a prototype. A product that needs FIPS 140-3 or Common Criteria plans a certified generator and a leakage measurement on silicon | ASM-013 |
| Secret keys | SHA-2 is not masked. A system that must resist power analysis uses HMAC with SHA-3 for secret keys, with `sha_ctrl.mask` = 1 | ASM-012 |
| Reset during a secret message | Software gives `sha_cmd.srst` after the reset to clear the core registers and the FIFO storage | 7.3, DEC-021, DEC-030 |
| Clock target | The library, the corner and the core clock are chosen and CFG-BOOT is synthesized before REQ-PERF-001 is called reachable | TBD-005 |
| Duplicate logic | With `PARA_FAULT_DUP` = 1 or `PARA_ASIL_TARGET` >= 1 synthesis and layout keep both copies (section 14.3) | DEC-048 |
| Clock and reset monitor | Both copies of the duplicated logic use one clock and one reset, so a clock or reset fault hits both in the same way. A system with a safety goal monitors `i_clk_core` and `i_rst_n_core` outside the IP | DEC-048 |
| Self-test of the fault checkers | Software decides when the test of section 18 runs (for example once after each reset) and what it does when a checker stays silent | DEC-047 |
| Use of the digest at level 2 | Software uses a digest only after it has read `sha_irq_raw.flt` = 0 after the last beat of the digest. A fault in the last output stage of the AXI4 subordinate can let one wrong word pass as OKAY; the alarm follows within 3 cycles. With a fault of `o_axi_rresp` the beats after it can be zero words with OKAY, so the response alone is no proof | DEC-053, DEC-067 |
| Safety mechanisms of the system | The analysis in `../safety/` counts on a timeout for the digest, a clock monitor, a reset monitor and a read-back of the control registers. Without them level 2 does not reach the ASIL D metrics | DEC-054 |
| Layout of the stored bits at level 2 | Two flip-flops of the same code word (32 data bits with their 7 check bits) of the input FIFO, the output FIFO or the context memory are not placed as direct neighbours, side by side in one row or facing each other in the next row. The integrator checks it on the placed netlist. With 16 contexts level 2 does not reach the ASIL D metrics without this rule | DEC-062 |
| Missing result | A digest that never comes raises no fault event. Software uses a timeout for the done event | Section 18 |

## 18. Security, safety, and reliability

| Topic | Requirement / rationale | Verification method / expected behavior |
|---|---|---|
| Security boundary and threat assumptions | Required. The IP protects the digest computation against fault injection (glitch) and, optionally, against first-order power analysis of the Keccak state. SHA-2 is not masked: its secrecy rests on the message not being secret (the typical use is a public image or block). The message content of SHA-3 and SHAKE is protected only when `PARA_MASK` = 1 and `sha_ctrl.mask` = 1 (ASM-012) | Inspection, TEST-020, TEST-021 |
| Access control / privilege | Required for registers: `i_protect_en` rejects non-secure APB accesses. The AXI4 windows have no privilege check; the integrator restricts them in the interconnect | TEST-010 |
| Secure clearing / zeroization | Required when `PARA_ZERO` = 1: the state memory word, the assembly buffers (DEC-039) and the idle core registers are zero 3 cycles after the last digest word is read or after abort. The used entries of both FIFOs are overwritten with zero after every clear of a context (N + 9 cycles for N entries, section 10.4, DEC-021). **Known limits:** a hardware reset alone overwrites nothing, so software gives `sha_cmd.srst` after a reset that broke off a secret message (7.3); with `PARA_ZERO` = 0 the FIFOs are only emptied. `sha_cmd.clear` clears one context on demand. Clearing is not a side-channel countermeasure | TEST-019 |
| Information leakage / side channels | Optional masking: two shares, fresh random bits for every non-linear step of a Keccak round, an extra register stage; the PRNG is seeded from the entropy port or from software. Security order: first. No claim about the second order, glitch-extended probing models other than that of the domain-oriented masking, timing or cache channels | Inspection, TEST-012, TEST-021 |
| ECC/parity and fault detection | Optional by three parameters: duplicate of the sequencer, the cores and the fault logic with comparison; parity on the core registers, context memory, FIFOs, assembly buffer, prefetch slot and context table; recompute and compare each block. Responses in `sha_sec.resp`: gate the digest, lock until soft reset, clear all state, drive `o_alarm`. With `PARA_FAULT_ON` = 1 (default) duplicate, parity, gate, lock and alarm need no software. `PARA_ASIL_TARGET` = 1 replaces the parity of FIFOs and context memory by an error detecting code with the order of the words; 2 adds a duplicate of the digest selection and of the AXI4 subordinate and a check of the FIFO control (section 8) | TEST-020, TEST-028, TEST-029, TEST-032 to TEST-037 |
| Self-test of the fault checkers | `sha_ftst.sel` inverts one bit at the input of one checker, so the real path from the checker to the event, lock, gate and alarm works. Sequence: soft reset; write one bit; hash a message of at least one block and read the digest; check `sha_irq_raw.flt`; write 0; soft reset. With `sha_ftst.sel` bit 4 also `sha_sec.fredo` = 1. **Limit:** one bit position of each checker is tested, not every bit; the bit is inverted inside the compare, so the self-test does not show that the compare inputs are connected to the right copy (checked in simulation, TEST-030) | TEST-030 |
| Not covered by the detection | **At every level:** the DMA handshake; the values of the control registers; a result that never comes; a fault of the common clock or reset; the state machines of the interrupt output; with a 32-bit bus and several contexts, a part of the wrong context selections of a FIFO. **Also at level 1:** the word selection of `m_vlsit_sha_outp`; the held beat and the state machines of the AXI4 subordinate; a stuck flag of a FIFO that stops the transfer. **Also at level 0:** the address of the context memory (a wrong context is read or written; the duplicate sequencer finds a wrong address at its output, not in the decoder); the word selection of `m_vlsit_sha_outp`; the held beat and the state machines of the AXI4 subordinate; the DMA handshake; the control registers of the sequencer outside the context table when `PARA_FAULT_DUP` = 0, except the unused state codes; an even number of flips in one parity group; a result that never comes; a fault of the common clock or reset | Inspection |
| Safety goal / integrity level | `PARA_ASIL_TARGET` builds the mechanisms of an analysis for ASIL B or ASIL D as a safety element out of context (`../safety/`). The result is an estimate: the failure rates are published values of other processes, the coverage values are assumptions, no fault injection campaign has measured them, and no level is certified | Analysis in `../safety/` |
| Diagnostics, fail-safe state, recovery | After a fault with lock, all work stops until the soft reset command; `sha_sts.locked`, `sha_irq_raw.flt` and `o_alarm` report it; a digest word that comes from a detected fault is never returned as OKAY when the gate response is on (DEC-044) | TEST-020, TEST-028 |

## 19. Requirement-to-verification traceability

| Requirement ID | RTL module/location | Test/property | Verification method / analysis | Configuration |
|---|---|---|---|---|
| REQ-FUNC-001 | `m_vlsit_sha_core256`, `_core512`, `_keccak`, `m_vlsit_sha_seq` | TEST-001 | Simulation with model | All |
| REQ-FUNC-002 | `m_vlsit_sha_top` generate blocks | TEST-002 | Synthesis | One-algorithm configurations |
| REQ-FUNC-003 | Cores, `m_vlsit_sha_pad` | TEST-001 | Simulation | All |
| REQ-FUNC-004 | `m_vlsit_sha_pad` | TEST-003, TEST-059 | Simulation | All |
| REQ-FUNC-005 | `m_vlsit_sha_seq`, `m_vlsit_sha_pad` | TEST-004 | Simulation | All |
| REQ-FUNC-006 | `m_vlsit_sha_seq`, `m_vlsit_sha_ctxmem` | TEST-005, TEST-046 to TEST-049, SVA-002, SVA-008 | Simulation, formal | CFG-STOR, CFG-FULL |
| REQ-FUNC-007 | `m_vlsit_sha_seq`, `m_vlsit_sha_keccak` | TEST-006, TEST-044 | Simulation | CFG-FULL |
| REQ-FUNC-008 | `m_vlsit_sha_seq` | TEST-007 | Simulation | All |
| REQ-FUNC-009 | `m_vlsit_sha_seq` | TEST-008 | Simulation | CFG-BASE |
| REQ-IF-001 | `m_vlsit_sha_axi_sub` | TEST-009, TEST-053, TEST-055 to TEST-057, TEST-026, TEST-027, TEST-048, SVA-001, SVA-008 | Protocol checker | All |
| REQ-IF-002 | `m_vlsit_sha_axi_sub` | TEST-009 | Simulation | All |
| REQ-IF-003 | `m_vlsit_csr_sha` | TEST-010, TEST-052, SVA-008 | Protocol checker | All |
| REQ-IF-004 | `m_vlsit_sha_dma` | TEST-011, TEST-053, TEST-058, TEST-038 to TEST-041, TEST-043 to TEST-045, SVA-004, SVA-006 | Simulation | CFG-BOOT, CFG-STOR |
| REQ-IF-005 | `m_vlsit_sha_prng` | TEST-012 | Simulation | CFG-FULL |
| REQ-CLK-001 | `m_vlsit_sha_top`, `m_vlsit_csr_sha` | TEST-013 | CDC, simulation | CFG-FULL |
| REQ-RESET-001 | `m_vlsit_sha_top` | TEST-014 | Reset test | All |
| REQ-REG-001 | `m_vlsit_csr_sha` | TEST-010, TEST-022 | Generator test, inspection | All |
| REQ-PARAM-001 | `m_vlsit_sha_top` | TEST-015 | Elaboration | None built |
| REQ-ERR-001 | `m_vlsit_sha_seq`, `m_vlsit_sha_axi_sub` | TEST-016, TEST-026, TEST-027, TEST-050, TEST-055, TEST-056, TEST-058, TEST-059 | Simulation | CFG-FULL |
| REQ-INT-001 | `m_vlsit_sha_irq` | TEST-017, TEST-026, TEST-027, TEST-050, SVA-003, SVA-008 | Simulation | All |
| REQ-PERF-001 | Cores, `m_vlsit_sha_seq` | TEST-018 | Analysis, simulation | CFG-BOOT |
| REQ-PERF-002 | Cores, `m_vlsit_sha_seq` | TEST-018 | Analysis, simulation | CFG-STOR |
| REQ-PERF-003 | Cores | TEST-018 | Simulation | All |
| REQ-SEC-001 | `m_vlsit_sha_seq`, `m_vlsit_sha_ctxmem`, `m_vlsit_sha_fifo_clr` | TEST-019, SVA-005 | Simulation | `PARA_ZERO` = 1 |
| REQ-SEC-002 | `m_vlsit_sha_fault` | TEST-020, TEST-051, TEST-054, SVA-008 | Fault injection | CFG-STOR, CFG-FULL |
| REQ-SEC-004 | `m_vlsit_sha_axi_sub`, `m_vlsit_sha_fault` | TEST-028, TEST-060 | Fault injection | CFG-FULL |
| REQ-SEC-005 | `m_vlsit_sha_seq`, `m_vlsit_sha_seq_sig`, `m_vlsit_sha_fault` | TEST-028 | Fault injection | CFG-FULL |
| REQ-SEC-006 | `m_vlsit_sha_fault` | TEST-029, TEST-031, TEST-061 | Fault injection, regression | CFG-FULL |
| REQ-SEC-007 | `sha_ftst`, all checkers | TEST-030 | Directed | CFG-FULL |
| REQ-SEC-008 | `m_vlsit_sha_top`, `m_vlsit_sha_irq` | TEST-032 | Fault injection | `PARA_FAULT_DUP` = 1 |
| REQ-SEC-009 | `m_vlsit_sha_edc`, `m_vlsit_sha_ctx_fifo`, `m_vlsit_sha_ctxmem` | TEST-033 | Enumeration, fault injection | Level 1 and 2 |
| REQ-SEC-010 | `gen_outp_b`, `m_vlsit_sha_outp_sig`, `m_vlsit_sha_fault` | TEST-034 | Fault injection | Level 2 |
| REQ-SEC-011 | `m_vlsit_sha_ctx_fifo` (`gen_ctl`) | TEST-035 | Fault injection | Level 2 |
| REQ-SEC-012 | `gen_axi_b`, `m_vlsit_sha_axi_sig`, `m_vlsit_sha_fault` | TEST-036, TEST-060 | Fault injection | Level 2 |
| REQ-SEC-003 | `m_vlsit_sha_keccak_dom`, `m_vlsit_sha_prng` | TEST-021, TEST-042, TEST-047, TEST-057, TEST-061, SVA-007, SVA-008 | Inspection, simulation | CFG-FULL |
| REQ-RTL-001 | All | TEST-022 | Rule check, lint | All |
| REQ-VER-001 | N/A (document) | Section 15 | Review | All |
| REQ-DFT-001 | All | TEST-023 | Static | All |
| REQ-PD-001 | SDC | TEST-024 | Static | All |

## 20. Assumptions, dependencies, and decisions

Decisions DEC-001 to DEC-008, DEC-010, DEC-013 and DEC-014 were answered by the user on 2026-11-09 (the question and the option are summarized), DEC-043 on 2026-12-24. On 2026-12-25 the designer accepted every proposal of `review/open_decisions_2026-12-24.md`; DEC-021 was changed with it. Still open: ASM-003 with TBD-005 (the library, the corner and the clock are not named), TBD-006 (SRAM macro flow, needed only if CFG-STOR is built) and the tool runs of TBD-004.

| ID | Type | Assumption / dependency / unresolved decision | Technical impact / version / configuration | Resolution / status |
|---|---|---|---|---|
| DEC-001 | Decision | Twelve algorithms, each with its own `PARA_EN_*`, RTL is generated only for the enabled ones and optimized for the configuration | Sections 4, 8; REQ-FUNC-002 | Decided by user |
| DEC-002 | Decision | A parameter chooses which of the algorithms exist; one or more may coexist; the algorithm of a message is chosen at run time by `sha_ctrl.algo` | `sha_cap0.alg` | Decided by user |
| DEC-003 | Decision | Data interface is AXI4 windows (not AXI4-Stream), subordinate role, FIFO window for the message and a window for the digest | 6.3 | Decided by user |
| DEC-004 | Decision | The IP adds the padding; software gives the byte length of the last word | REQ-FUNC-004 | Decided by user |
| DEC-005 | Decision | Interleaved contexts by `PARA_CTX_N`; context memory flip-flops or SRAM by `PARA_CTX_MEM` | 10.5 | Decided by user |
| DEC-006 | Decision | Per-core `PARA_*_UNR` and `PARA_*_PIPE`; block time formula of section 13 | Section 13; TBD-001 | Decided by user (parameters); formula is the author's |
| DEC-007 | Decision | AXI data width 32, 64 or 128 bit by `PARA_AXI_DW` | Ports, capability | Decided by user |
| DEC-008 | Decision | Zeroing, three fault mechanisms and masking are all optional by parameter, each with a run-time select | Sections 8, 18 | Decided by user |
| DEC-009 | Decision | Message limit of 2^61 - 1 bytes for every algorithm | REQ-FUNC-009; more than the SHA-256 length field allows is never needed | Author choice; confirmed by the designer 2026-12-25 |
| DEC-010 | Decision | Mask randomness from the entropy port or from software seed words, chosen by `PARA_SEED_SRC` | IF-004, `sha_seed` | Decided by user |
| DEC-011 | Decision | Message byte i is in lane i mod W (lane 0 first); digest bytes in standard order, lane 0 first | Section 9 | Author choice; confirmed by the designer 2026-12-25 |
| DEC-012 | Decision | Registers are global; `sha_ctrl.ctxsel` selects the context for commands and read-back; the window address carries the context number | 11.1 | Author choice; confirmed by the designer 2026-12-25 |
| DEC-013 | Decision | The end of a message is the `final` command with `sha_len.tail` | 5.3 | Decided by user (end-of-message option B) |
| DEC-015 | Decision | The input and output FIFOs of each context instantiate the library `m_vlsit_sfifo_top` (both clocks tied to `i_clk_core`), the reset release uses `m_vlsit_rst_sync` and the constants `i_protect_en` and `i_slverr_en` use `m_vlsit_tie` where they are not ports. Asked 2026-11-09, options: A reuse (chosen), B own FIFO. Reason: checked modules, uniform structure | 14.2; REQ-RTL-001 | Confirmed by the designer 2026-11-09 |
| DEC-016 | Decision | `PARA_CTX_MEM` = 0 (flip-flops) only; 1 is an illegal combination until the macro flow is defined. Asked 2026-11-09, options: A flip-flop only (chosen), B library SRAM wrapper. Reason: no macro flow, no guess | 8, 10.5; TBD-006; REQ-PARAM-001, REQ-FUNC-006 | Confirmed by the designer 2026-11-09 |
| DEC-017 | Decision | An illegal parameter combination stops elaboration by a `generate if` that instantiates a non-existent module `m_vlsit_sha_ERR_` followed by the cause. Asked 2026-11-09, options: A missing module (chosen), B `$fatal`. Reason: no simulation-only statement in design RTL | 8; TBD-007; REQ-PARAM-001 | Confirmed by the designer 2026-11-09 |
| DEC-018 | Decision | The RTL is delivered in two stages. Stage 1: SHA-2, unmasked SHA-3 and SHAKE, windows, CSR, DMA, zeroing, interrupts. Stage 2a (delivered 2026-11-10): fault detection (DEC-033 to DEC-035). Stage 2b (delivered 2026-11-10): masking (DOM and PRNG), entropy and seed (DEC-036, DEC-037). Every parameter value of section 8 is legal from stage 2b. Asked 2026-11-09, options: A two stages (chosen), B all at once. Reason: each stage is checked before the next | 8, 14.2; REQ-SEC-002, REQ-SEC-003 | Confirmed by the designer 2026-11-09 |
| DEC-019 | Decision | Stage 1 structure chosen by the author: one block in flight; a prefetch slot assembles the next block during the run; `PARA_S256_PIPE` = `PARA_S512_PIPE` = 1, and `PARA_KEC_PIPE` exactly 1 without masking and exactly 2 with masking; `PARA_AXI_DW` = 128 only with block sizes that are multiples of 16 bytes (SHA-2 and SHA3-224); CFG-STOR and CFG-FULL use 64-bit AXI; input FIFO holds at least a block plus two words. Reason: no carry of partial words between blocks, and the 4 MiB in 5 ms target is met without latency hiding | 8, 10.4, 4; REQ-PERF-001, REQ-FUNC-006 | Author choice; confirmed by the designer 2026-12-25 |
| DEC-020 | Decision | A digest shorter than a whole number of words is zero-padded in its last word; SHAKE output is read in whole words (a rate is a whole number of words) | 9, 10.2; REQ-FUNC-007 | Author choice; confirmed by the designer 2026-12-25 |
| DEC-021 | Decision | With `PARA_ZERO` = 1 the clearing of a FIFO overwrites its used entries with zero through the write port of the library FIFO, between two pointer resets, and blocks the FIFO meanwhile; the library is not changed. The first clear after `i_rst_n_core` overwrites every entry. With `PARA_ZERO` = 0 only the pointers are reset. The context state and core registers are overwritten with zero. Before 2026-12-25 only the pointers were reset for either value | 5.3, 7.3, 10.4, 18; REQ-SEC-001 | Changed by the designer 2026-12-25 (accepted proposal) |
| DEC-022 | Decision | A read of an empty digest window while the DMA output channel is busy returns zero with OKAY and without an underflow event (padding of a short burst). DEC-055 limits this to the context that owns the burst | 6.3, 6.4; REQ-IF-004 | Author choice; confirmed by the designer 2026-12-25 |
| DEC-023 | Decision | One command is executed per cycle in the order soft reset, abort, clear, init, final, seed; a command that cannot be done is acknowledged (its bit clears) and raises the configuration event, a command not yet served stays pending | 11, 12; REQ-ERR-001 | Author choice; confirmed by the designer 2026-12-25 |
| DEC-024 | Decision | The last word of a message is held back from block assembly until the final command gives its valid bytes, so a full block needs one word more than its size in the input FIFO | 8, 10.4; REQ-FUNC-004 | Author choice; confirmed by the designer 2026-12-25 |
| DEC-025 | Decision | `sha_cmd.seed` loads the random bit source from the `sha_seed` words when `PARA_MASK` = 1 and `PARA_SEED_SRC` = 1; with `PARA_MASK` = 0 or the entropy port it is rejected with the configuration event (changed 2026-11-10 with stage 2b) | 11; REQ-IF-005 | Author choice; confirmed by the designer 2026-12-25 |
| DEC-026 | Decision | When a block of a context ends in the cycle in which the context is aborted or cleared with zeroing, the zero write wins and the block result is not written to the context memory. Found by the testbench (SVA-005): the first RTL let the result overwrite the zero | 5.3, 7.3; REQ-SEC-001 | Verification finding, fixed in the RTL; confirmed by the designer 2026-12-25 |
| DEC-027 | Decision | A rejected read (message window, WRAP, narrow size, context out of range) returns SLVERR with data 0 whether the output FIFO is empty or not. Found by the testbench (IP-AXI-09): the first RTL returned OKAY when the FIFO was empty | 6.3; REQ-IF-001 | Verification finding, fixed in the RTL; confirms the text of 6.3 |
| DEC-028 | Decision | In reset only the valid, response, event and request outputs are 0; `o_axi_awready` and `o_axi_arready` are 1 (idle state), as AXI4 allows | 7.3; REQ-RESET-001 | Designer agreed 2026-11-10 (OPEN-01) |
| DEC-029 | Decision | The soft reset clears the error record but not the sticky raw interrupt bits | 6.4, 12 | Designer agreed 2026-11-10 (OPEN-02) |
| DEC-030 | Decision | A reset does not clear the datapath registers of the cores; software uses `sha_cmd.srst` (zeroing sweep) when it needs them cleared. Abort and clear zero the core and cancel the work of the context: the slot item, the front end and the running block (RTL changed 2026-11-10; the init of the context is possible in the next cycle) | 7.3; REQ-SEC-001 | Designer agreed 2026-11-10 (OPEN-03, 05, 06) |
| DEC-031 | Decision | A DMA request that is not acknowledged is withdrawn on abort, clear, final, soft reset (the clear response of a fault included), hardware reset, and when its condition no longer holds. A late acknowledge opens no burst (6.3) | 6.3 | Designer agreed 2026-11-10 (OPEN-07); list completed and late acknowledge added with the plan approved by the user 2026-12-29 |
| DEC-032 | Decision | Cycles per block = max(R/UNR x PIPE + 2, words per block + 4) (PIPE added on 2026-12-30: it is 2 for the masked Keccak core, DEC-036); the SHA3 rows of section 13 are the measured values | 13; REQ-PERF-003 | Designer agreed 2026-11-10 (OPEN-08) |
| DEC-033 | Decision | Fault state: a block whose duplicate or recompute compare differs at its done cycle, or whose two cores report done in different cycles (DEC-061), is not stored; its context goes to the state 0xF (the compare of the done cycle is combinational so that the result is never written); the work of that context still queued is dropped and never leaves the state 0xF; a parity error does not change the context state. The fault event is registered, the responses are active in the next cycle (OP-011) | 12, 5.3; REQ-SEC-002 | Designer agreed 2026-11-10 |
| DEC-034 | Decision | Lock: window accesses get SLVERR (kind 4) and every command except `sha_cmd.srst` is rejected with the configuration event until the soft reset; gate: a read of the digest window gets SLVERR and data 0; a lock or gate that comes during a burst applies from the next beat on, and the burst is always completed; lock and gate stay until `sha_cmd.srst`; the clear response (resp bit 2) frees all contexts and zeroes the memory like a soft reset but keeps the error record and the lock; the alarm output is a flag set by resp bit 3 and cleared by `sha_cmd.srst` | 6.3, 12, 18; REQ-SEC-002 | Designer agreed 2026-11-10 (questions of 2a) |
| DEC-035 | Decision | Mechanisms: duplicate = a second instance of each built core with the same inputs, both required to report done in the same cycle with equal results (DEC-061), enabled by `sha_sec.fdup`; parity = one even-parity bit per 32 bits of the core state registers, the context memory words (checked when a block starts) and the FIFO words (checked when a word is popped), enabled by `sha_sec.fpar`; recompute = every block runs twice in the same core and the second result is compared with the first, throughput halved (measured), enabled by `sha_sec.fredo`. Parity covers flip-flop upsets, not a glitch between registers (the other two do) | 8, 13, 18; REQ-SEC-002 | Designer agreed 2026-11-10 |
| DEC-036 | Decision | Masked Keccak core: two shares, first-order domain-oriented masking (DOM-indep), two cycles per round. Phase 0 applies theta, rho and pi to each share and stores the cross products of chi (one fresh random bit per chi AND gate) in a register; phase 1 completes chi and adds the round constant to share 0. At the start of a block both shares are refreshed with the same random word R and the message block is added to share 0. A block takes 24 x 2 + 2 = 50 cycles. The context memory holds both shares (3200 bits), the digest is the xor of the two halves, the fault duplicate of the masked core receives the same random bits. With `sha_ctrl.mask` = 0 the random bits are 0, share 1 stays 0 and the same core computes the plain function (also 50 cycles). `PARA_KEC_UNR` = 1 and `PARA_KEC_PIPE` = 2 are required | 6.3, 8, 18; REQ-SEC-003 | Decided by user 2026-11-10 (architecture: two shares in the context memory, two cycles per round) |
| DEC-037 | Decision | Random bit source (`m_vlsit_sha_prng`): a free-running Keccak-f[1600] round delivers 1600 bits per cycle. It is seeded with 256 bits (the state is the seed, a one in bit 256 and a one in bit 1599, then 24 warm-up rounds); the seed comes from the eight `sha_seed` words with `sha_cmd.seed` (`PARA_SEED_SRC` = 1) or from eight words taken from the entropy port after reset (`PARA_SEED_SRC` = 0, `o_ent_req` low in reset). The seed is taken once; there is no automatic reseed; the soft reset clears `sha_sts.seeded`. A masked message is opened only with a seed (DEC-064); a masked block that meets a new load waits at the block start until the source is seeded again and raises `sha_irq_raw.ent` (ERR-006). The random bits of the chi step are the refresh word moved by five lanes: the random bits of round 0 are the next state of the source, a public function of R, and at the same bit position its linear part cancelled the mask of share 0 (the Welch test of the first RTL showed |t| = 8.9 for share 0 after round 0; with the move 2.5; control without masking 75.6) | 6.3, 6.4, 18; REQ-SEC-003, ERR-006 | Seed policy and 256-bit seed by user 2026-11-10; the lane move is an author choice, confirmed by the designer 2026-12-25 |
| DEC-038 | Decision | The soft reset command zeroes the state memory with a sweep of one context per cycle, so context k is zero k + 3 cycles after the command; an `init` is accepted during the sweep and the sweep does not write a context that is no longer FREE; the 3-cycle rule of ASM-005 holds for abort, clear and the last digest read of one context. The parity of the context memory is also checked when the output unit reads a state word (`m_vlsit_sha_ctxmem`, port `i_rd1_chk`) | 7.3, 18; REQ-SEC-001, REQ-SEC-002 | Author choice from the measured behavior with 16 contexts; confirmed by the designer 2026-12-25 |
| DEC-039 | Decision | Zeroing also covers the block assembly buffer, the slot of the next block and the first result kept for the recompute compare: each is zeroed when its content has been used and on abort, clear and soft reset | 18; REQ-SEC-001 | Fix of review PB-13, 2026-12-23; confirmed by the designer 2026-12-25 |
| DEC-040 | Decision | `sha_dmac.burst` above `PARA_OUT_DEPTH` (and within the limit of DEC-065) stays legal for the input channel (up to its own limit) and for output bursts raised by the timer; without the timer it raises the configuration event when a digest waits for the output channel | 6.3, 12; REQ-IF-004 | Fix of review PB-08, 2026-12-23; confirmed by the designer 2026-12-25 |
| DEC-041 | Decision | Selecting an option that is not built (`mask`, `dmaen`, `fdup`, `fpar`, `fredo`, resp bit 3) raises the configuration event once and has no other effect; `sha_cmd.clear` with `PARA_ZERO` = 0 is rejected with the same event. `sha_sec.zero` = 1 raises no event because 1 is its reset value | 4, 12; REQ-ERR-001 | Fix of review PB-12, 2026-12-23; confirmed by the designer 2026-12-25 |
| DEC-042 | Decision | A hardware set of `sha_irq_raw.cdone` that meets a software write of `sha_irq_raw` is delayed by one cycle, so neither the set nor the clear of other contexts is lost. The generated register block gives the write event (workbook key Register Event Sideband = 1) | 6.4, 11; REQ-INT-001 | Fix of review PB-10, 2026-12-23; confirmed by the designer 2026-12-25 |
| DEC-043 | Decision | A beat that reads an empty output FIFO gets SLVERR and zero data with the underflow event, except the zero padding of a short DMA burst (DEC-022), which stays OKAY. The done event is raised once for each message, when the whole digest or the first SHAKE block is in the output FIFO, or that FIFO is full. `sha_sts.ready` is 1 from then on while at least one word is in the FIFO. Asked 2026-12-24, options: A SLVERR and zero (chosen), B hold RVALID low, C zero with OKAY as before. Reason: a zero with OKAY looks like a digest, and a held read can block the bus without limit | 5.3, 6.3, 6.4, 10.1, 12; REQ-IF-001, REQ-ERR-001, REQ-INT-001 | Decided by user 2026-12-24 (PB-03 of the specification review) |
| DEC-044 | Decision | A digest word with a parity error that leaves the output FIFO gets SLVERR and zero in its own beat when the gate response is selected; before, the word was returned as OKAY and the gate closed one cycle later. The gate also closes one cycle earlier for every other fault | 6.3, 18; REQ-SEC-004 | The designer asked for the fix and confirmed the details on 2026-12-26 |
| DEC-045 | Decision | The path before the core is protected in two ways. Duplicate: a second sequencer with the same inputs drives the duplicate cores, and the outputs of both sequencers are compared in every cycle; an output without a meaning in the cycle is set to zero before the compare, because it can come from a register without reset. Parity: one bit per 32 bits of the assembly buffer (checked when it is padded) and of the prefetch slot (checked when a core loads it), one bit per entry of the context table (checked in every cycle), and the unused state codes are errors. The parity of the SHA-2 cores now covers the chaining value, and all cores are checked in the done cycle too. This extends DEC-035 | 8, 18; REQ-SEC-005 | The designer asked for the fix and confirmed the details on 2026-12-26 |
| DEC-046 | Decision | `PARA_FAULT_ON` = 1 (default) makes the built duplicate and parity detections and the gate, lock and alarm responses independent of `sha_sec`, so neither missing software nor an upset of an enable bit switches them off. Recompute stays a software choice because it halves the throughput. Without a fault parameter nothing changes | 8, 11, 18; REQ-SEC-006 | The designer asked for the fix and confirmed the details on 2026-12-26 |
| DEC-047 | Decision | Register `sha_ftst`: one bit for each of the 12 checkers inverts one bit at the input of that checker. `sha_irq_inj` stays a test of the interrupt path only | 11, 18; REQ-SEC-007 | The designer asked for the fix and confirmed the details on 2026-12-26 |
| DEC-048 | Decision | With `PARA_FAULT_DUP` = 1 the fault logic exists twice; both see all compares and parity flags, and each alone gives the responses. The outputs of the second one are added inside the first one. The recompute compare exists once. Both copies of the duplicated logic use the same clock and the same synchronized reset: the duplicated logic stays in one clock domain with no synchronizer inside, so the two copies cannot differ by a cycle and raise a false alarm. A fault of the common clock or reset is therefore not detected and needs a monitor outside the IP | 14.3, 17.3, 18 | Single reset: decided by user 2026-12-26. Rest: the designer asked for the fix and confirmed the details on 2026-12-26 |
| DEC-049 | Decision | Each copy of the fault logic takes the soft reset acknowledge of its own sequencer, and the alarm flag clears only when both sequencers acknowledge. Before, a stuck acknowledge of the first sequencer cleared and masked both copies | 6.4, 18; REQ-SEC-008 | Change plan approved by the user 2026-12-26 |
| DEC-050 | Decision | Error detecting code of 7 bits per 32 bits with the order number (FIFO) or the context and write number (context memory) instead of parity at level 1 and 2 (section 10.5). It detects and never corrects. With a 32-bit bus the FIFO depth is at most 64, because the 7-bit order number cannot tell the turns of a deeper FIFO apart | 8, 10.5, 18; REQ-SEC-009 | Change plan approved by the user 2026-12-26 |
| DEC-051 | Decision | A second digest selection at level 2, driven by the duplicate sequencer. The registered compare closes the gate one cycle after the push, and a word can leave the output FIFO two cycles after its push at the earliest | 18; REQ-SEC-010 | Change plan approved by the user 2026-12-26 |
| DEC-052 | Decision | A second clear control and level for each FIFO at level 2, and flags of the library FIFO compared with predicted flags in every cycle. The change plan asked only for a plausibility check over 3 cycles; the exact prediction finds more and needs no counter. The library FIFO is unchanged | 10.5, 18; REQ-SEC-011 | Change plan approved by the user 2026-12-26; exact prediction confirmed by the user 2026-12-26 |
| DEC-053 | Decision | A second AXI4 subordinate at level 2 with a registered compare. One wrong word can pass before the alarm; software checks the fault event after the last beat (17.3). The other option, a register stage in the read channel, costs one cycle for each read burst | 17.3, 18; REQ-SEC-012 | Decided by user 2026-12-26 (D-1 of the change plan) |
| DEC-054 | Decision | `PARA_ASIL_TARGET` forces the options that its level needs, so an incomplete safety build is not possible; `sha_cap1` shows what is built and `sha_cap0.asil` the level | 8, 11, 18 | Decided by user 2026-12-26 (D-2 of the change plan) |
| DEC-055 | Decision | An output burst of the DMA channel belongs to the context that `sha_ctrl.ctxsel` selects when its request rises (until v0.6: when its acknowledge rises). Only reads of this context count as its words and beats, and only they get the zero padding as OKAY; an empty window of another context gives SLVERR also during the burst. Before, the padding flag was used for every context, so such a read returned zero with OKAY | 6.3, 6.4; REQ-IF-004, REQ-ERR-001 | Fix of safety recommendation REC-10, requested by the user 2026-12-27 |
| DEC-056 | Decision | `sha_cmd.seed` waits until the running masked block ends, and a new masked block waits until the seed is loaded. Before, the seed was loaded at once: the state just after the load has 1342 zero bits, so up to 12 rounds of the block used random bits that were not mixed, one of them with 125 ones of 1600 | 6.3, OP-009; REQ-SEC-003 | Bug F-003; plan approved by the user 2026-12-28 |
| DEC-057 | Decision | A DMA channel serves one context at a time: while a burst of one context is open, no request rises for another one. Alternative not taken: counters for each context, no waiting but about 16 times the counters with 16 contexts | 6.3; REQ-IF-004 | Bugs F-002, N-01, N-02; plan approved by the user 2026-12-28 |
| DEC-058 | Decision | `sha_cmd.abort` and `sha_cmd.clear` end the DMA bursts of the selected context only. Before, `clear` ended none (F-001) and `abort` ended those of every context (F-010) | 6.3, OP-006, OP-008; REQ-IF-004 | Bugs F-001, F-010; plan approved by the user 2026-12-28 |
| DEC-059 | Decision | A short output burst returns only the words counted at its acknowledge, then zero words, and no request rises until it is read. Before, words that came to the FIFO after the acknowledge were returned in the place of the padding: in simulation 9 words of a SHAKE output that `sha_dvld.words` did not count | 6.3; REQ-IF-004 | Bug N-03; option A chosen by the user 2026-12-28 |
| DEC-060 | Decision | `sha_cmd.init` is refused for a busy context only when that context itself is in the front end, in the slot or in a core. Before, while a block of another context was loaded into a core the test still used the number of the context that ran last, so a legal `init` of that free context was refused with a configuration event, for one cycle or for as long as the loaded block waited for a new seed | 10.1, OP-001; REQ-FUNC-006 | Bug N-04; plan approved by the user 2026-12-29 |
| DEC-061 | Decision | Done cycle of the duplicate cores: a cycle in which exactly one of the two cores reports done, or both report done with different results, is a mismatch. The sequencer remembers a mismatch seen in any cycle of the run of a block; at the end of that block the result is not stored, no digest and no done event follow, and the context goes to 0xF, whichever core was first. Before, a duplicate that reported done first raised the fault event but the block was stored when both results were equal | 10.1; REQ-SEC-002, DEC-033, DEC-035 | Formal finding 3 of 2026-12-19; plan approved by the user 2026-12-29 |
| DEC-062 | Decision | Safety analysis of level 2: the error detecting code (SM-19) counts with 99.9 % instead of 99 % for upsets of the bits stored in the two FIFOs and in the context memory. Condition: the layout rule of 17.3. The code finds all errors of 1 to 3 bits of a word; published upset data of 65 nm flip-flops give 99.93 %. The value was approved after its effect on the result was known, so the analysis also gives the result with 99 %: 16 contexts then miss the PMHF limit (2.79 of 1 FIT). Level 1 keeps 99 % and needs no layout rule. A context memory in SRAM is not covered | 17.3, 18; REQ-SEC-009 | Approved by the user 2026-12-29 |
| DEC-063 | Decision | Write bursts. (1) Each beat is judged alone: a beat with a partial strobe is dropped, the other beats of the burst are stored; a whole-burst drop would need a burst buffer. Software repeats the message, not the burst. (2) When the context of an open burst stops absorbing (`abort`, `clear`, `final`, soft reset, fault), the rest of this burst is dropped with kind 1, also after a new `init` of the same context. Before, those beats entered the new message without an error of the new message. A burst whose address comes while the context is FREE stores the beats that arrive after `init` | 6.3, 10.3 (WF-002), 12; REQ-IF-001, REQ-ERR-001 | (1) as built, text corrected; (2) RTL change approved by the user 2026-12-30 |
| DEC-064 | Decision | `sha_cmd.init` of a masked message is rejected while `sha_sts.seeded` = 0, so no context waits without end for a seed while a write burst to it holds the one write channel. The wait for a new seed (OP-009) stays; it is limited to about 80 cycles. A full FIFO still holds the write channel for all contexts while software keeps `sha_ctrl.en` = 0; there is no timeout | 6.3, OP-001, ERR-006; REQ-IF-001, REQ-SEC-003 | RTL change approved by the user 2026-12-30 |
| DEC-065 | Decision | Legal `sha_dmac.burst`: 1 to the smaller of 256 and `PARA_IN_DEPTH` for the input channel, 1 to 256 for the output channel (with DEC-040 above `PARA_OUT_DEPTH`). A size above the input limit is an error only while the selected context is ABSORBING. Before, the input limit also closed the output channel | 6.3, ERR-004; REQ-IF-004 | RTL change approved by the user 2026-12-30 |
| DEC-066 | Decision | `final` with `sha_len.tail` other than 0 is rejected when no word was written since `init`: software believes that it has written data, and the digest of the empty message would hide the loss. The empty message uses `sha_len.tail` = 0 | 10.2, 12; REQ-FUNC-004 | RTL change approved by the user 2026-12-30 |
| DEC-067 | Decision | Exception of REQ-SEC-004 at level 2: for a fault of the read data output at most one wrong digest word returns as OKAY, all later beats are SLVERR; for a fault of the read response output SLVERR can be lost on every beat, those beats carry a right word or zero. The event `sha_irq_raw.flt` is set in both cases and is the check that counts (17.3) | REQ-SEC-004, REQ-SEC-012, DEC-053 | User agreed 2026-12-30 (questions of the verification engineer) |
| DEC-014 | Decision | One interrupt output `o_irq` with the events of 6.4, external DMA handshake optional | 6.4 | Decided by user |
| ASM-001 | Assumption | Target is an embedded security SoC | Section 1.2 | Confirmed by the designer 2026-12-25 |
| ASM-002 | Assumption | No technology and library chosen | Section 13, 17 | Open until the flow is chosen |
| ASM-003 | Assumption | Core clock of 500 MHz is a sizing value, not a requirement | Section 13 | Open: proposal accepted 2026-12-25, but the library, the corner and the clock are still to be given (TBD-005) |
| ASM-004 | Assumption | The named systems and example products of 1.4 are proposals | Section 1.4 | Confirmed by the designer 2026-12-25 |
| ASM-005 | Assumption | State clearing of one context completes within 3 clock cycles (the soft reset sweep: k + 3 cycles for context k, DEC-038) | REQ-SEC-001 | Confirmed by the designer 2026-12-25 |
| ASM-006 | Assumption | Security strengths of FIPS 202 are read from the PDF because the table was lost in conversion; the IP does not depend on them | REF-002 | Open |
| ASM-007 | Assumption | Default naming rule A, the user named none | Section 2.2 | Confirmed by the designer 2026-12-25 |
| ASM-008 | Assumption | DMA acknowledge, entropy and AXI inputs are synchronous to `i_clk_core` | CDC-002 | Confirmed by the designer 2026-12-25 |
| ASM-009 | Assumption | Masked Keccak uses `PARA_KEC_UNR` = 1 and `PARA_KEC_PIPE` = 2, no other value, because each unrolled round needs 1600 fresh random bits; elaboration stops otherwise | Section 8 | Confirmed by the designer 2026-12-25; unrolled masking is a later extension |
| ASM-010 | Assumption | Software serializes accesses to `sha_ctrl.ctxsel` | 11.1 | Confirmed by the designer 2026-12-25 |
| ASM-011 | Assumption | Interface budget planning value of 60 % of the period | 17.1.2 | Integrator replaces |
| ASM-012 | Assumption | SHA-2 is not masked; the security statement of section 18 applies to SHA-3 and SHAKE only | Section 18 | Confirmed by the designer 2026-12-25 |
| ASM-013 | Assumption | The random bit source is a keyed permutation generator, not a certified deterministic random bit generator; the 256-bit seed shall come from a true random source of the system (DEP-004). The evidence for the masking is the Hamming-weight statistic of the RTL registers (TEST-021), not a measurement on silicon and not a proof for glitches or for the second order | Section 18 | Confirmed by the designer 2026-12-25 |
| ASM-014 | Assumption | A seed is used until the next soft reset; a long-running system that wants fresh random bits resets softly and seeds again | DEC-037 | Confirmed by the designer 2026-12-25 |
| ASM-015 | Assumption | With `PARA_CSR_ASYNC` = 1 the system asserts `i_rst_n_apb` or `i_rst_n_core` alone only while no APB transfer is open, or it asserts both. An APB reset in the middle of a write can change the address and data in the cycle in which the core side samples them; a core reset in the middle of a write lets the write run after the release | 7.2, 7.3; CDC-001 | Confirmed by the designer 2026-12-25 |
| TBD-001 | Closed | The block-time formula was measured on the stage 1 RTL in a scratch simulation (2026-11-09): 66, 34 and 18 cycles per SHA-256 block at unroll 1, 2 and 4, and 42 for SHA-512 at unroll 2; SHA3-256 at unroll 2 is limited by the bus (21 cycles per block at 64-bit with the scratch driver). The delivered regression measures it in the `perf_*` suites (TEST-018) | Section 13 | Resolved; DEC-032 |
| TBD-002 | Closed | Waveform plan confirmed 2026-11-09 (option C, 19 waveforms); block diagram inserted | Sections 5.2, 10.3 | Resolved |
| TBD-003 | Closed | `PIPE` of each core is not readable in `sha_cap1` and needs no field: it is 1 for both SHA-2 cores, and for Keccak 2 when `sha_cap1.mask` = 1 and 1 otherwise | Section 13 | Closed without a new field by the designer 2026-12-25 |
| TBD-004 | Partly closed | The behavior of the generated register block is simulated in the regression of the IP (`dir_apb_*`), and the constraints of its crossing are in `sdc/sha_top.sdc` (EXC-001). Not done: a run of `sdc/sha_top.sdc` in a timing tool and a run of a commercial CDC tool | 11.4, 17.1.3 | Run both tools at integration |
| TBD-005 | Open | The target library and corner are not chosen. An estimate with a free 45 nm library gives 205 MHz for CFG-BOOT, and 197 MHz with every fault detection built, below the 446 MHz that REQ-PERF-001 needs; power is not estimated | Section 13, 17 | Library required; then synthesize CFG-BOOT before the target is called reachable |
| TBD-006 | Open | The SRAM macro flow for `PARA_CTX_MEM` = 1 is not defined; the value is illegal (DEC-016) | 10.5 | Integrator, then revise DEC-016 |
| TBD-007 | Closed | The elaboration error mechanism is chosen: DEC-017 | Section 8 | Resolved 2026-11-09 |
| DEP-001 | Dependency | `common_rtl/002_SyncFIFO` for the FIFOs | 14.2 | Available (spec and RTL) |
| DEP-002 | Dependency | Library cells `VLSIT_CELL_SYNC_*`, `m_vlsit_rst_sync`, `m_vlsit_tie` of `000_Common` | 14.2 | Available |
| DEP-003 | Dependency | APB-CSR-Generator 3.5 (7230ab2). Version 3.7 gives a hardware update priority over a software write of `rwi` fields such as `sha_cmd`; review that change before using it | 11.1 | Available as submodule (check out this commit) |
| DEP-004 | Dependency | External entropy source or software seed for masking | IF-004 | Integrator |
| RES-001 | Research log | Reference IP: OpenCores `sha_core` (LGPL, no silicon evidence) and `sha3` (FPGA only) excluded; GitHub search found no qualified candidate; OpenTitan HMAC (SHA-256/384/512, context save and restore, 32 x 32-bit message FIFO) and KMAC (SHA-3 and SHAKE, domain-oriented masking, 64-bit x 10 FIFO) are Apache-2.0 and taped out in Earl Grey 1.0.0, used as design ideas only | R-010 to R-012 | Recorded |

## 21. Glossary

| Term / acronym | Definition |
|---|---|
| SHA | Secure Hash Algorithm |
| SHAKE | Extendable-output function of the SHA-3 family; the output length is chosen by the reader |
| XOF | Extendable-output function |
| Keccak-f[1600] | The 1600-bit permutation of 24 rounds used by SHA-3 (steps theta, rho, pi, chi, iota) |
| Rate | Number of message bytes absorbed by one Keccak block |
| Sponge | Construction that absorbs the message into the Keccak state and squeezes the output from it |
| Context | One message in progress with its state, counters and FIFOs |
| Unroll (UNR) | Number of rounds that a core computes in one clock cycle |
| PIPE | Number of register stages in the round loop of a core |
| DOM | Domain-oriented masking, a first-order masking of the non-linear step with two shares and fresh random bits |
| Share | One of the two random parts whose XOR is the secret value |
| Window | Address range of the AXI4 interface used as a FIFO port |
| 4-phase handshake | Request rises, acknowledge rises, request falls, acknowledge falls |
| CSR | Control and status register |
| DMA | Direct memory access controller |
| CDC | Clock domain crossing |

## 22. References used to shape this template

These sources informed the document organization. Add exact licensed/project manuals to [Normative references](#21-normative-references); this template does not replace them.

1. Arm, *Introducing the Arm architecture*: distinguishes architecture specifications, product-specific Technical Reference Manuals (TRMs), and Configuration/Integration Manuals (CIMs), with CIMs aimed at SoC integration.  
   https://developer.arm.com/-/media/Arm%20Developer%20Community/PDF/Learn%20the%20Architecture/Introducing%20the%20Arm%20architecture.pdf
2. Arm, *CoreLink SIE-200 System IP for Embedded Technical Reference Manual*, DDI 0571: functional-description example includes function, port list, bus properties, and read/write timing.  
   https://developer.arm.com/documentation/ddi0571/latest/functional-description/ahb5-to-internal-sram-interface-module
3. Synopsys, *DesignWare DW_axi IP Directory*: lists Databook, Installation Guide, Release Notes, and User Guide as distinct documents.  
   https://www.synopsys.com/dw/ipdir.php?c=DW_axi
4. Synopsys, *Using DW_ahb_dmac in an AXI Subsystem*: references Databook functional-description and integration-considerations chapters; discusses configuration, interface propagation, subsystem connections, clock assumptions, performance/area trade-offs, and integration.  
   https://www.synopsys.com/dw/dwtb/ahb_dmac/ahb_dmac.html
5. Synopsys, *What Is Static Timing Analysis?*: overview of static timing analysis and definitions of false-path and multicycle-path concepts.  
   https://www.synopsys.com/glossary/what-is-static-timing-analysis.html
