# VLSIT_SHA2_SHA3_HASH Safety Specification

| Item | Value |
|---|---|
| Version / date | 0.5 / 2026-12-31 |
| Target | ASIL D |
| Source specification | spec/VLSIT_SHA2_SHA3_HASH_HDS.md v0.10 |
| Development | Safety Element out of Context (SEooC) |
| Selected configuration | CFG-2 As built, PARA_ASIL_TARGET = 2 |
| Result | PASS (estimate), score 100.0 |
| Credited mechanisms at integration | SM-11, SM-12, SM-13, SM-14 |
| Evidence level | ESTIMATE |
| Diagrams | vlsit_sha2_sha3_hash_safety.drawio |
| FMEDA workbook | vlsit_sha2_sha3_hash_fmeda.xlsx |
| Safety manual | vlsit_sha2_sha3_hash_safety_manual.md |

> This document supports an ISO 26262:2018 safety case. It is not a certificate, a confirmation review or a functional safety assessment. Failure rates or coverages are assumptions, so the verdict compares configurations and is not sign-off evidence.

## Tóm tắt tiếng Việt (Vietnamese summary)

**Mức mục tiêu ASIL D, RTL v0.8 với `PARA_ASIL_TARGET` = 2. Mọi kết quả là ƯỚC LƯỢNG (ESTIMATE): tỉ lệ hỏng lấy từ số liệu đã công bố của công nghệ khác, độ bao phủ là giả định, kích thước khối lấy từ tổng hợp với thư viện 45 nm miễn phí.**

- RTL hiện tại (CFG-2, không dùng recompute): **ĐẠT**. SPFM permanent 99.2 %, SPFM transient 99.8 %, LFM 97.3 %, PMHF 0.564 FIT.
- Riêng IP, không tính các cơ chế ở mức SoC và phần mềm (SM-11 đến SM-14): **KHÔNG ĐẠT**. SPFM permanent 98.2 %, SPFM transient 98.2 %, LFM 97.3 %, PMHF 0.630 FIT. Không đạt ở: SG-02: SPFM permanent, SPFM transient. Vì vậy AOU-02, AOU-03 và AOU-04 là điều kiện bắt buộc cho bên tích hợp.
- SM-19 dùng 99,9 % cho lỗi lật bit lưu trong FIFO và context memory, kèm quy tắc layout AOU-09 (duyệt ngày 2026-12-29). Nếu không theo quy tắc này và chỉ tính 99 %: **KHÔNG ĐẠT**, PMHF 2.792 FIT.
- SM-19 phải đạt ít nhất 99.8 % độ bao phủ thì cấu hình này mới đạt (đang dùng 99,9 % cho lỗi lật bit lưu).
- Để so sánh, `PARA_ASIL_TARGET` = 0 với mọi tùy chọn: **KHÔNG ĐẠT**. SPFM permanent 65.1 %, SPFM transient 91.8 %, LFM 78.9 %, PMHF 30.982 FIT.
- Rủi ro chính: các bộ so sánh và mã phát hiện lỗi được giả định bao phủ 99 %. Nếu tất cả chỉ đạt 90 %, kết quả là **KHÔNG ĐẠT** (SPFM permanent 92.7 %). Cần fault injection để xác nhận.
- Cấu hình phân tích: đủ 12 thuật toán (SHA-2, SHA-3, SHAKE), 16 context, bus 64 bit. Masking, SRAM cho context và bus 32/128 bit chưa được phân tích.

## 1. Scope and element description

The element is the hash accelerator with `PARA_ASIL_TARGET` = 2, all twelve algorithms (SHA-2, SHA-3 and SHAKE), 16 contexts and a 64-bit data bus. Masking, a context memory in SRAM and the 32-bit and 128-bit buses are not analysed (OI-02). Security properties are not part of this analysis.

Block sizes come from a synthesis of this build with its hierarchy kept (Yosys, free 45 nm library FreePDK45, before placement): about 2340 thousand gate equivalents including the storage bits. A synthesis for the real library gives other absolute sizes.

This analysis describes the RTL below `m_vlsit_sha_top` (38 files, inventory `m_vlsit_sha_top_rtl_inventory.json`). Blocks, sizes and mechanisms come from the RTL; CFG-2 is the design as built.

| Top parameter | Value |
|---|---|
| PARA_EN_SHA224 | 1 |
| PARA_EN_SHA256 | 1 |
| PARA_EN_SHA384 | 1 |
| PARA_EN_SHA512 | 1 |
| PARA_EN_SHA512_224 | 1 |
| PARA_EN_SHA512_256 | 1 |
| PARA_EN_SHA3_224 | 1 |
| PARA_EN_SHA3_256 | 1 |
| PARA_EN_SHA3_384 | 1 |
| PARA_EN_SHA3_512 | 1 |
| PARA_EN_SHAKE128 | 1 |
| PARA_EN_SHAKE256 | 1 |
| PARA_S256_UNR | 2 |
| PARA_S512_UNR | 2 |
| PARA_KEC_UNR | 1 |
| PARA_S256_PIPE | 1 |
| PARA_S512_PIPE | 1 |
| PARA_KEC_PIPE | 1 |
| PARA_CTX_N | 16 |
| PARA_CTX_MEM | 0 |
| PARA_AXI_DW | 64 |
| PARA_AXI_IDW | 4 |
| PARA_AXI_AW | 16 |
| PARA_IN_DEPTH | 64 |
| PARA_OUT_DEPTH | 32 |
| PARA_DMA | 1 |
| PARA_CSR_ASYNC | 0 |
| PARA_ZERO | 1 |
| PARA_FAULT_DUP | 0 |
| PARA_FAULT_PAR | 0 |
| PARA_FAULT_REDO | 0 |
| PARA_MASK | 0 |
| PARA_SEED_SRC | 0 |
| PARA_ALARM | 0 |
| PARA_FAULT_ON | 1 |
| PARA_ASIL_TARGET | 2 |
| LPARA_LVL_B | 1 |
| LPARA_LVL_D | 1 |
| LPARA_FDUP | 1 |
| LPARA_FPAR | 1 |
| LPARA_ALM | 1 |
| LPARA_FON | 1 |
| LPARA_CTX_W | 4 |
| LPARA_WB | 8 |
| LPARA_STRB_W | 8 |
| LPARA_EN_256 | 1 |
| LPARA_EN_512 | 1 |
| LPARA_EN_KEC | 1 |
| LPARA_ALG_MAP | 4095 |
| LPARA_KECW | 1600 |
| LPARA_STW | 1600 |
| LPARA_MB_0 | 64 |
| LPARA_MB_1 | 128 |
| LPARA_MB_2 | 144 |
| LPARA_MB_3 | 144 |
| LPARA_MB_4 | 144 |
| LPARA_MB_5 | 144 |
| LPARA_MAXB | 168 |
| LPARA_AXI_CODE | 1 |
| LPARA_OPT | 46 |
| LPARA_CAP_S256 | 2 |
| LPARA_CAP_S512 | 2 |
| LPARA_CAP_KEC | 1 |
| LPARA_CAP_FON | 1 |
| LPARA_SQW | 4789 |
| LPARA_OPW | 83 |
| LPARA_AXW | 160 |

| Block | Name | Parent | Function | Gates | Flops | Memory bits | Safety related |
|---|---|---|---|---|---|---|---|
| HOST | AXI manager / DMA | - | writes messages, reads digests | - | - | - | external |
| CPU | APB manager (software) | - | configures the IP, polls status | - | - | - | external |
| SYS | System fault manager | - | receives o_alarm and o_irq | - | - | - | external |
| TOP | m_vlsit_sha_top | - | hash IP | - | - | - | yes |
| GLUE | top glue, u_sel | TOP | wiring, event selection | 99 | 0 | 0 | yes |
| RST | u_rst_core, u_rst_apb | TOP | reset release of both clock domains | 22 | 4 | 0 | yes |
| CSR | u_csr | TOP | APB4 registers: control, length, security, self-test, status | 6641 | 494 | 0 | yes |
| AXI | u_axi_sub | TOP | AXI4 subordinate: message and digest windows | 2440 | 193 | 0 | yes |
| INF | u_in_fifo | TOP | FIFO for message words | - | - | - | yes |
| INC | in fifo control | INF | pointers, level, clear, order counters | 29284 | 1329 | 0 | yes |
| INM | in fifo storage | INF | words with check bits | 506416 | 1248 | 79872 | yes |
| OUTF | u_out_fifo | TOP | FIFO for digest words | - | - | - | yes |
| OUTC | out fifo control | OUTF | pointers, level, clear, order counters | 26997 | 1249 | 0 | yes |
| OUTM | out fifo storage | OUTF | words with check bits | 253388 | 1248 | 39936 | yes |
| SEQ | u_seq | TOP | context sequencer, block assembly, padding | 110979 | 5028 | 0 | yes |
| C256 | u_core256 | TOP | SHA-224/256 core | 23674 | 1064 | 0 | yes |
| C512 | u_core512 | TOP | SHA-384/512 core | 48456 | 2120 | 0 | yes |
| KEC | u_keccak | TOP | Keccak-f[1600] core of SHA-3 and SHAKE | 47114 | 1657 | 0 | yes |
| CTX | u_ctxmem | TOP | hash state with check bits | 303031 | 48 | 31200 | yes |
| OUTP | u_outp | TOP | digest word selection | 9504 | 148 | 0 | yes |
| DMA | u_dma | TOP | DMA request handshake | 4427 | 152 | 0 | yes |
| IRQ | u_irq | TOP | raw events, interrupt, alarm flag | 558 | 47 | 0 | yes |
| SEQB | u_seq_b | TOP | duplicate sequencer | 86776 | 4912 | 0 | yes |
| SIG | u_sig, u_sig_b | TOP | compare vectors of both sequencers | 14100 | 0 | 0 | yes |
| C256B | u_core256_b | TOP | duplicate SHA-256 core | 18446 | 1032 | 0 | yes |
| C512B | u_core512_b | TOP | duplicate SHA-512 core | 38159 | 2056 | 0 | yes |
| KECB | u_keccak_b | TOP | duplicate Keccak core | 41274 | 1607 | 0 | yes |
| FLT | u_fault | TOP | compares, fault event, lock, gate, alarm | 32687 | 6 | 0 | yes |
| FLTB | u_fault_b | TOP | second fault logic | 32687 | 6 | 0 | yes |
| OUTPB | u_outp_b | TOP | duplicate digest selection, compare vectors | 9741 | 148 | 0 | yes |
| AXIB | u_axi_sub_b | TOP | duplicate AXI subordinate, compare vectors | 2875 | 193 | 0 | yes |
| FCHK | fifo control check | TOP | second clear controls; the second level and the flag prediction are counted in the FIFO control, which is pessimistic | 5316 | 272 | 0 | yes |
| EDC | u_edc_* | TOP | check bit generators of both FIFOs and of the context memory | 42740 | 0 | 0 | yes |
| CSRB | register copy (planned) | TOP | copy of the safety-relevant fields, compare | 900 | 60 | 0 | yes |
| WDG | result watchdog (planned) | TOP | limits the time without progress of a message | 450 | 34 | 0 | yes |

## 2. Assumptions and Assumptions of Use

An Assumption of Use with status `open` must be confirmed by the integrator. CFG-2 is credited with SM-11 to SM-14, which are outside the IP. Without them: FAIL (estimate), SPFM permanent 98.2 %, SPFM transient 98.2 %, LFM 97.3 %, PMHF 0.630 FIT. Missed: SG-02: SPFM permanent, SPFM transient.

| ID | Topic | Status | Assumption |
|---|---|---|---|
| AOU-01 | Goals | confirmed | Goals SG-01 and SG-02, FTTI 10 ms and the 10 % share approved by the user on 2026-12-26 as assumptions; the integrator confirms them against the item HARA. |
| AOU-02 | Timeout | open | Software stops waiting for a digest after at most 5 ms (90 % coverage assumed). |
| AOU-03 | Clock, reset | open | The SoC monitors clock and reset of the IP within 0.1 ms with at least 90 % coverage and tests the monitors at power-up. |
| AOU-04 | Read-back | open | Software reads back the configuration after the write and before the digest is used. |
| AOU-05 | Self-test | open | Software runs the self-test of all sha_ftst bits at every power-up. |
| AOU-06 | Build | open | PARA_ASIL_TARGET is 2; synthesis does not merge the duplicates. |
| AOU-07 | Bus | open | The bus outside the IP protects WDATA and RDATA on the way to and from the IP. |
| AOU-08 | Use of the digest | confirmed | Software uses a digest only after it has read sha_irq_raw.flt = 0 after the last beat (decision D-1 of the user, 2026-12-26). |
| AOU-09 | Layout of the stored bits | open | Layout rule for the storage of both FIFOs and of the context memory (flip-flops): two flip-flops of the same code word (32 data bits with their 7 check bits) are not placed as direct neighbours, side by side in one row or facing each other in the next row. The integrator checks it on the placed netlist. An SRAM macro (PARA_CTX_MEM = 1) is not covered by this analysis. Approved by the user on 2026-12-29 together with 99.9 % coverage of SM-19 for upsets of stored bits. |

## 3. Malfunctions

Found with the guide words on the hash function, the result transfer and the completion report.

| ID | Function | Guide word | Malfunction | Effect at the element boundary |
|---|---|---|---|---|
| MF-01 | Hash a message | incorrect | The digest is wrong without an indication. | a wrong message is accepted or a correct one rejected |
| MF-02 | Select algorithm and length | incorrect | The digest belongs to another algorithm or length. | wrong digest |
| MF-03 | Return the digest | incorrect | A lost, repeated, swapped or old word is returned. | wrong digest |
| MF-04 | Deliver the result | missing or late | No digest and no indication. | the consumer waits |

## 4. Safety goals

The goals are assumed goals of a Safety Element out of Context and were approved for this analysis on 2026-12-26. The target level can be selected with `PARA_ASIL_TARGET`: a second document set exists for ASIL B.

| ID | Safety goal | ASIL | Status | Safe state | FTTI (ms) | Malfunctions |
|---|---|---|---|---|---|---|
| SG-01 | The IP shall not return a wrong digest without an indication. | D | assumed | digest read blocked (SLVERR, data 0), IP locked, o_alarm = 1 | 10 | MF-01, MF-02, MF-03 |
| SG-02 | The IP shall not lose or delay a result without an indication. | D | assumed | fault reported, lock until soft reset | 10 | MF-04 |

## 5. Safety requirements

Requirements for mechanisms with the state `absent` describe hardware that this build does not have.

### Functional safety requirements (FSR)

| ID | Requirement | ASIL | Parents | Allocated to | Verification |
|---|---|---|---|---|---|
| FSR-01 | A wrong message word, state or digest word shall be detected before the digest is used. | D | SG-01 | - | - |
| FSR-02 | A wrong algorithm, length or mode shall be detected before the digest is used. | D | SG-01 | - | - |
| FSR-03 | A missing or late result shall be detected within the FTTI. | D | SG-02 | - | - |
| FSR-04 | A fault of a detection mechanism shall be found before a second fault matters. | D | SG-01, SG-02 | - | - |

### Technical safety requirements (TSR)

| ID | Requirement | ASIL | Parents | Allocated to | Verification |
|---|---|---|---|---|---|
| TSR-01 | The hash calculation and its control shall be checked by redundancy. | D | FSR-01 | - | - |
| TSR-02 | Stored words shall carry a code from the write to the read. | D | FSR-01 | - | - |
| TSR-03 | The path from the stored state to the bus shall be checked. | D | FSR-01 | - | - |
| TSR-04 | The configuration shall be checked while a message is active. | D | FSR-02 | - | - |
| TSR-05 | The time of an operation, the clock and the reset shall be monitored. | D | FSR-03 | - | - |
| TSR-06 | A detected fault shall block the digest, lock the IP and raise the alarm. | D | FSR-01, FSR-02, FSR-03 | - | - |
| TSR-07 | Software shall be able to test every detector at power-up. | D | FSR-04 | - | - |

### Hardware safety requirements (HSR)

| ID | Requirement | ASIL | Parents | Allocated to | Verification |
|---|---|---|---|---|---|
| HSR-01 | The IP shall contain duplicate cores and a duplicate sequencer with compare. | D | TSR-01 | SM-01, SM-02 | fault injection |
| HSR-02 | Core registers and sequencer buffers shall carry parity. | D | TSR-01 | SM-03, SM-04 | fault injection |
| HSR-03 | The IP shall support the recompute of each block. | D | TSR-01 | SM-07 | fault injection |
| HSR-04 | Context memory and FIFO words shall carry parity; for ASIL D an error detecting code. | D | TSR-02 | SM-05, SM-06, SM-19 | fault injection |
| HSR-05 | Digest selection, FIFO control and AXI subordinate shall be duplicated and compared. | D | TSR-03 | SM-15, SM-16, SM-17 | fault injection |
| HSR-06 | Safety-relevant register fields shall have a compared copy. | D | TSR-04 | SM-18 | fault injection |
| HSR-07 | A watchdog shall limit the time without progress. | D | TSR-05 | SM-20 | simulation |
| HSR-08 | The reaction shall exist twice and shall be always on. | D | TSR-06 | SM-08, SM-09 | fault injection |
| HSR-09 | Each detector shall have an error injection by sha_ftst. | D | TSR-07 | SM-10 | simulation, one mutant for each disabled checker |

## 6. Safety mechanisms

SM-05 and SM-06 (parity of the memories) exist in the RTL but are not built at this level; SM-19 replaces them. SM-18 and SM-20 are not in the RTL. SM-11 to SM-14 belong to software and SoC. In the route diagrams the span of SM-17 ends at the bus manager because the signals are covered up to the port; the compare itself is inside the IP, and one wrong beat can pass before the alarm (DEC-053).

A pointer error of a FIFO is found by the order number in the code (SM-19), not by a copy of the pointers. The simulation moves the read pointer by one word in both directions and finds the fault (TEST-033).

Parity counts as 60 % in general. Rows for a single upset of a stored bit use 90 %, because one changed bit is always detected; the rest is kept for upsets of neighbouring bits. Fault injection must confirm this.

| ID | Name | Type | Principle | Alarm | DC RF | DC latent | FDTI + FRTI (ms) | FTTI (ms) | Coverage basis | Confidence |
|---|---|---|---|---|---|---|---|---|---|---|
| SM-01 | Duplicate hash cores | hardware redundancy | A second core of each type runs in the same cycle from the duplicate sequencer; result and done cycle are compared. | lock, gate, o_alarm | 99.00 % | 99.00 % | 0.002 | 10 | ISO 26262-5 Annex D, hardware redundancy with compare: high | literature |
| SM-02 | Duplicate sequencer | hardware redundancy | A second sequencer sees the same inputs; all qualified outputs are compared in every cycle. | lock, gate, o_alarm | 99.00 % | 99.00 % | 0.002 | 10 | ISO 26262-5 Annex D, hardware redundancy with compare: high | literature |
| SM-03 | Core register parity | information redundancy | One parity bit for each 32 bits of the working registers, checked while the core runs and when the result is offered. | lock, gate, o_alarm | 60.00 % | 60.00 % | 0.002 | 10 | ISO 26262-5 Annex D, one-bit redundancy: low | literature |
| SM-04 | Sequencer parity | information redundancy | Parity on assembly buffer, prefetch slot and context table; unused state codes are errors. | lock, gate, o_alarm | 60.00 % | 60.00 % | 0.002 | 10 | ISO 26262-5 Annex D, one-bit redundancy: low | literature |
| SM-05 | Context memory parity | information redundancy | One parity bit for each 32 bits of the hash state. | lock, gate, o_alarm | 60.00 % | 60.00 % | 0.002 | 10 | ISO 26262-5 Annex D, one-bit redundancy: low | literature |
| SM-06 | FIFO word parity | information redundancy | One parity bit for each 32 bits of every FIFO word. | lock, gate, o_alarm | 60.00 % | 60.00 % | 0.002 | 10 | ISO 26262-5 Annex D, one-bit redundancy: low | literature |
| SM-07 | Recompute of each block | time redundancy | Each block runs twice on the same core and the results are compared; software selects it. | lock, gate, o_alarm | 90.00 % | 90.00 % | 0.002 | 10 | ISO 26262-5 Annex D, time redundancy: medium, transient faults only | literature |
| SM-08 | Fault reaction | fault reaction | Registers the fault, locks the IP, blocks the digest read with SLVERR and 0, sets the alarm. | o_alarm, sha_irq_raw.flt, SLVERR | 0.00 % | 0.00 % | 0.002 | n/a | reaction path; takes no coverage of its own | literature |
| SM-09 | Second fault logic | hardware redundancy | A second copy of the compares and of the reaction; each copy alone gives the reaction. | lock, gate, o_alarm | 0.00 % | 90.00 % | 0.002 | n/a | redundant detection logic, tested separately by sha_ftst bits 1 and 3: medium | literature |
| SM-10 | Self-test of the checkers | test by software | At every power-up software sets each bit of sha_ftst.sel, hashes a block and expects the fault event, the lock and the alarm. | missing event found by software | 0.00 % | 60.00 % | 0 | n/a | one bit position of each checker: low | literature |
| SM-11 | Result timeout (at integration, AOU-02) | monitoring | Software limits the time from the final command to the digest. | software error | 90.00 % | 90.00 % | 6 | 10 | timeout: medium | literature |
| SM-12 | Clock monitor (at integration, AOU-03) | monitoring | Detects a stopped or wrong core or APB clock. | system fault manager | 90.00 % | 90.00 % | 1.1 | n/a | clock monitor with independent reference: medium | literature |
| SM-13 | Reset monitor (at integration, AOU-03) | monitoring | Detects an unintended or stuck reset. | system fault manager | 90.00 % | 90.00 % | 1.1 | 10 | reset monitor: medium | literature |
| SM-14 | Register read-back (at integration, AOU-04) | test by software | Software reads sha_ctrl, sha_len and sha_sec after the write and again before it uses the digest. | software error | 90.00 % | 90.00 % | 6 | 10 | read-back of configuration: medium | literature |
| SM-15 | Duplicate digest selection | hardware redundancy | A second output unit, driven by the duplicate sequencer, reads the same state; word, context, push and end events are compared in every cycle. | lock, gate, o_alarm | 99.00 % | 99.00 % | 0.002 | 10 | ISO 26262-5 Annex D, hardware redundancy: high | literature |
| SM-16 | FIFO control check | hardware redundancy | A second clear control and level run beside those of each FIFO; the full and empty flags of the library FIFO are compared with predicted flags. The pointers of the library FIFO are not copied: a pointer error changes the word order, which SM-19 finds. | lock, gate, o_alarm | 99.00 % | 99.00 % | 0.002 | 10 | ISO 26262-5 Annex D, hardware redundancy: high | literature |
| SM-17 | Duplicate AXI subordinate | hardware redundancy | A second subordinate sees the same bus inputs; bus outputs, push and pop are compared, which includes the held read beat. One wrong beat can pass before the alarm (DEC-053). | lock, gate, o_alarm | 99.00 % | 99.00 % | 0.002 | 10 | ISO 26262-5 Annex D, hardware redundancy: high | literature |
| SM-18 | Register copy | hardware redundancy | A copy of the control, length, security and self-test fields is compared in every cycle. | lock, gate, o_alarm | 99.00 % | 99.00 % | 0.002 | 10 | ISO 26262-5 Annex D, compared copy: high | literature |
| SM-19 | Error detecting code | information redundancy | Seven check bits for each 32-bit lane of the FIFO words and of the stored state. The code includes the order number of a FIFO word, and the context and write number of a state word, so a lost, repeated or old word is found too. | lock, gate, o_alarm | 99.00 % | 99.00 % | 0.002 | 10 | ISO 26262-5 Annex D, EDC: high; enumeration: all errors of 1 to 3 bits in a lane found, 1.66 % of the errors of 4 bits missed | literature |
| SM-20 | Result watchdog | monitoring | Counts cycles without progress of an active message and raises the fault. | lock, gate, o_alarm | 90.00 % | 90.00 % | 1.001 | 10 | watchdog: medium | literature |

> **Note:** Mechanisms under `At integration` are implemented outside this element, by the integrator, and are credited in the metrics, score and verdict. The credit is valid only when the integrator fulfils the named Assumption of Use; `Element alone` shows the result without it. Their hardware, failure rate and area are not in this FMEDA.

| ID | Mechanism at integration | Assumption of Use | Text |
|---|---|---|---|
| SM-11 | Result timeout | AOU-02 | Software stops waiting for a digest after at most 5 ms (90 % coverage assumed). |
| SM-12 | Clock monitor | AOU-03 | The SoC monitors clock and reset of the IP within 0.1 ms with at least 90 % coverage and tests the monitors at power-up. |
| SM-13 | Reset monitor | AOU-03 | The SoC monitors clock and reset of the IP within 0.1 ms with at least 90 % coverage and tests the monitors at power-up. |
| SM-14 | Register read-back | AOU-04 | Software reads back the configuration after the write and before the digest is used. |

### Evidence of the coverage

A mechanism that runs only at start-up or on demand gets no credit for transient faults.

| ID | Name | Runs | DC permanent | DC transient | DC latent | Method | Formula or basis | Campaigns | Confidence |
|---|---|---|---|---|---|---|---|---|---|
| SM-01 | Duplicate hash cores | not stated | 99.00 % | 99.00 % | 99.00 % | not stated | ISO 26262-5 Annex D, hardware redundancy with compare: high | FI-01 | literature |
| SM-02 | Duplicate sequencer | not stated | 99.00 % | 99.00 % | 99.00 % | not stated | ISO 26262-5 Annex D, hardware redundancy with compare: high | FI-02 | literature |
| SM-03 | Core register parity | not stated | 60.00 % | 60.00 % | 60.00 % | not stated | ISO 26262-5 Annex D, one-bit redundancy: low | FI-03 | literature |
| SM-04 | Sequencer parity | not stated | 60.00 % | 60.00 % | 60.00 % | not stated | ISO 26262-5 Annex D, one-bit redundancy: low | FI-04 | literature |
| SM-05 | Context memory parity | not stated | 60.00 % | 60.00 % | 60.00 % | not stated | ISO 26262-5 Annex D, one-bit redundancy: low | - | literature |
| SM-06 | FIFO word parity | not stated | 60.00 % | 60.00 % | 60.00 % | not stated | ISO 26262-5 Annex D, one-bit redundancy: low | - | literature |
| SM-07 | Recompute of each block | not stated | 90.00 % | 90.00 % | 90.00 % | not stated | ISO 26262-5 Annex D, time redundancy: medium, transient faults only | - | literature |
| SM-08 | Fault reaction | not stated | 0.00 % | 0.00 % | 0.00 % | not stated | reaction path; takes no coverage of its own | - | literature |
| SM-09 | Second fault logic | not stated | 0.00 % | 0.00 % | 90.00 % | not stated | redundant detection logic, tested separately by sha_ftst bits 1 and 3: medium | - | literature |
| SM-10 | Self-test of the checkers | not stated | 0.00 % | 0.00 % | 60.00 % | not stated | one bit position of each checker: low | FI-07 | literature |
| SM-11 | Result timeout | not stated | 90.00 % | 90.00 % | 90.00 % | not stated | timeout: medium | - | literature |
| SM-12 | Clock monitor | not stated | 90.00 % | 90.00 % | 90.00 % | not stated | clock monitor with independent reference: medium | - | literature |
| SM-13 | Reset monitor | not stated | 90.00 % | 90.00 % | 90.00 % | not stated | reset monitor: medium | - | literature |
| SM-14 | Register read-back | not stated | 90.00 % | 90.00 % | 90.00 % | not stated | read-back of configuration: medium | - | literature |
| SM-15 | Duplicate digest selection | not stated | 99.00 % | 99.00 % | 99.00 % | not stated | ISO 26262-5 Annex D, hardware redundancy: high | FI-08 | literature |
| SM-16 | FIFO control check | not stated | 99.00 % | 99.00 % | 99.00 % | not stated | ISO 26262-5 Annex D, hardware redundancy: high | FI-09 | literature |
| SM-17 | Duplicate AXI subordinate | not stated | 99.00 % | 99.00 % | 99.00 % | not stated | ISO 26262-5 Annex D, hardware redundancy: high | FI-10 | literature |
| SM-18 | Register copy | not stated | 99.00 % | 99.00 % | 99.00 % | not stated | ISO 26262-5 Annex D, compared copy: high | - | literature |
| SM-19 | Error detecting code | not stated | 99.00 % | 99.00 % | 99.00 % | not stated | ISO 26262-5 Annex D, EDC: high; enumeration: all errors of 1 to 3 bits in a lane found, 1.66 % of the errors of 4 bits missed | FI-05, FI-06 | literature |
| SM-20 | Result watchdog | not stated | 90.00 % | 90.00 % | 90.00 % | not stated | watchdog: medium | - | literature |

### Error injection for software tests in silicon

Software uses these controls on the real chip to prove that each mechanism still detects an error and that its alarm arrives. Scope `detector`: the error enters before the check. Scope `alarm`: only the alarm is forced, so the detector stays untested.

| ID | Mechanism | State | Scope | Software control | Injected error | Expected reaction | Return to normal | Guard against unintended use | Hardware, evidence or reason |
|---|---|---|---|---|---|---|---|---|---|
| SM-01 | Duplicate hash cores | partial | detector | sha_ftst.sel bit 0 (first), 1 (second fault logic) | inverts bit 0 of the duplicate result before the compare | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_top.sv:1735, m_vlsit_sha_fault.sv:189, m_vlsit_sha_fault.sv:192 |
| SM-02 | Duplicate sequencer | partial | detector | sha_ftst.sel bit 2 (first), 3 (second fault logic) | inverts bit 0 of the duplicate compare vector | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_top.sv:1735, m_vlsit_sha_fault.sv:207 |
| SM-03 | Core register parity | implemented | detector | sha_ftst.sel bit 5 | inverts one computed parity bit | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_core256.sv:322 |
| SM-04 | Sequencer parity | implemented | detector | sha_ftst.sel bit 9, 10, 11 | inverts one computed parity bit of the table, the buffer or the slot | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_seq.sv:1105, m_vlsit_sha_seq.sv:1110, m_vlsit_sha_seq.sv:1112 |
| SM-05 | Context memory parity | implemented | detector | sha_ftst.sel bit 6 | inverts one computed parity bit | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_ctxmem.sv:228 |
| SM-06 | FIFO word parity | implemented | detector | sha_ftst.sel bit 7 (input), 8 (output) | inverts one computed parity bit | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_ctx_fifo.sv:200 |
| SM-07 | Recompute of each block | implemented | detector | sha_ftst.sel bit 4 | inverts one bit of the stored first result | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_fault.sv:247 |
| SM-08 | Fault reaction | not applicable | - | - | - | - | - | - | every self-test of the other mechanisms runs through this path; the test of sha_ftst bits 0 to 17 replaces an own injection |
| SM-09 | Second fault logic | implemented | detector | sha_ftst.sel bit 1, 3 | inverts one bit at the compare of the second copy only | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_top.sv:1799 |
| SM-10 | Self-test of the checkers | not applicable | - | - | - | - | - | - | it is the test itself; its result is read by software |
| SM-11 | Result timeout | by the integrator | - | - | - | software error | - | - | AOU-02 |
| SM-12 | Clock monitor | by the integrator | - | - | - | system fault manager | - | - | AOU-03 |
| SM-13 | Reset monitor | by the integrator | - | - | - | system fault manager | - | - | AOU-03 |
| SM-14 | Register read-back | by the integrator | - | - | - | software error | - | - | AOU-04 |
| SM-15 | Duplicate digest selection | partial | detector | sha_ftst.sel bit 12 (first), 13 (second fault logic) | inverts bit 0 of the duplicate compare vector | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_top.sv:1735, m_vlsit_sha_fault.sv:223 |
| SM-16 | FIFO control check | partial | detector | sha_ftst.sel bit 16 (input), 17 (output) | inverts one bit of the second level before the compare | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_ctx_fifo.sv:371 |
| SM-17 | Duplicate AXI subordinate | partial | detector | sha_ftst.sel bit 14 (first), 15 (second fault logic) | inverts bit 0 of the duplicate compare vector | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_top.sv:1735, m_vlsit_sha_fault.sv:224 |
| SM-18 | Register copy | planned | detector | further bits of sha_ftst.sel | inverts one compared bit before the detector | sha_irq_raw.flt, lock, o_alarm | write 0, soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | counted in the planned block |
| SM-19 | Error detecting code | implemented | detector | sha_ftst.sel bit 6 (context memory), 7 (input FIFO), 8 (output FIFO) | inverts one computed check bit | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_ctx_fifo.sv:192, m_vlsit_sha_ctxmem.sv:228 |
| SM-20 | Result watchdog | planned | detector | further bits of sha_ftst.sel | inverts one compared bit before the detector | sha_irq_raw.flt, lock, o_alarm | write 0, soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | counted in the planned block |

Software test sequence, for each row: bring the element into the state that the guard requires, clear the status, activate the control, wait for the expected reaction within FDTI + FRTI, then return to normal and check that no alarm is left. A missing reaction is a failure of the mechanism.

| ID | Activate | Check | Return to normal |
|---|---|---|---|
| SM-01 | sha_ftst.sel bit 0 (first), 1 (second fault logic) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-02 | sha_ftst.sel bit 2 (first), 3 (second fault logic) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-03 | sha_ftst.sel bit 5 | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-04 | sha_ftst.sel bit 9, 10, 11 | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-05 | sha_ftst.sel bit 6 | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-06 | sha_ftst.sel bit 7 (input), 8 (output) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-07 | sha_ftst.sel bit 4 | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-09 | sha_ftst.sel bit 1, 3 | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-15 | sha_ftst.sel bit 12 (first), 13 (second fault logic) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-16 | sha_ftst.sel bit 16 (input), 17 (output) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-17 | sha_ftst.sel bit 14 (first), 15 (second fault logic) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-18 | further bits of sha_ftst.sel | sha_irq_raw.flt, lock, o_alarm | write 0, soft reset |
| SM-19 | sha_ftst.sel bit 6 (context memory), 7 (input FIFO), 8 (output FIFO) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset |
| SM-20 | further bits of sha_ftst.sel | sha_irq_raw.flt, lock, o_alarm | write 0, soft reset |

### Mechanisms found in the RTL

| ID | Name | State in the RTL | Evidence | Note |
|---|---|---|---|---|
| SM-01 | Duplicate hash cores | implemented | m_vlsit_sha_top.sv:1346, m_vlsit_sha_fault.sv:188, m_vlsit_sha_fault.sv:256, m_vlsit_sha_top.sv:1386, m_vlsit_sha_fault.sv:195 |  |
| SM-02 | Duplicate sequencer | implemented | m_vlsit_sha_top.sv:1146, m_vlsit_sha_fault.sv:207, m_vlsit_sha_fault.sv:256 |  |
| SM-03 | Core register parity | implemented | m_vlsit_sha_core256.sv:300, m_vlsit_sha_core256.sv:321, m_vlsit_sha_top.sv:1820, m_vlsit_sha_keccak.sv:230, m_vlsit_sha_keccak.sv:244 |  |
| SM-04 | Sequencer parity | implemented | m_vlsit_sha_seq.sv:1057, m_vlsit_sha_seq.sv:1098, m_vlsit_sha_top.sv:1820 |  |
| SM-05 | Context memory parity | implemented | m_vlsit_sha_ctxmem.sv:199, m_vlsit_sha_ctxmem.sv:227 | built only with PARA_ASIL_TARGET = 0, so not part of this build; SM-19 replaces it |
| SM-06 | FIFO word parity | implemented | m_vlsit_sha_ctx_fifo.sv:199, m_vlsit_sha_ctx_fifo.sv:222 | built only with PARA_ASIL_TARGET = 0, so not part of this build; SM-19 replaces it |
| SM-07 | Recompute of each block | implemented | m_vlsit_sha_fault.sv:282, m_vlsit_sha_fault.sv:248, m_vlsit_sha_fault.sv:256 | off after reset (sha_sec.fredo = 0); one compare only |
| SM-08 | Fault reaction | implemented | m_vlsit_sha_fault.sv:273, m_vlsit_sha_fault.sv:294, m_vlsit_sha_irq.sv:120 |  |
| SM-09 | Second fault logic | implemented | m_vlsit_sha_top.sv:1765, m_vlsit_sha_top.sv:1736 | each copy takes the soft reset acknowledge of its own sequencer (m_vlsit_sha_top.sv:1704, m_vlsit_sha_top.sv:1768) |
| SM-10 | Self-test of the checkers | implemented | m_vlsit_csr_sha.sv:144, m_vlsit_sha_top.sv:1735, m_vlsit_sha_top.sv:1799 |  |
| SM-11 | Result timeout | external | - |  |
| SM-12 | Clock monitor | external | - |  |
| SM-13 | Reset monitor | external | - |  |
| SM-14 | Register read-back | external | - |  |
| SM-15 | Duplicate digest selection | implemented | m_vlsit_sha_top.sv:1439, m_vlsit_sha_fault.sv:223, m_vlsit_sha_fault.sv:256 |  |
| SM-16 | FIFO control check | implemented | m_vlsit_sha_ctx_fifo.sv:379, m_vlsit_sha_ctx_fifo.sv:367, m_vlsit_sha_top.sv:1821 |  |
| SM-17 | Duplicate AXI subordinate | implemented | m_vlsit_sha_top.sv:801, m_vlsit_sha_fault.sv:224, m_vlsit_sha_fault.sv:256 |  |
| SM-18 | Register copy | absent | - |  |
| SM-19 | Error detecting code | implemented | m_vlsit_sha_ctx_fifo.sv:192, m_vlsit_sha_ctxmem.sv:227, m_vlsit_sha_top.sv:1820 |  |
| SM-20 | Result watchdog | absent | - |  |

### Answers to the findings of the RTL scan

| ID | Answer |
|---|---|
| RF-001 | SM-19 |
| RF-002 | SM-19 |
| RF-003 | SM-19 |
| RF-004 | SM-19 |
| RF-005 | SM-19 |
| RF-006 | SM-19 |
| RF-007 | SM-19 |
| RF-008 | SM-19 |
| RF-009 | SM-19 |
| RF-010 | SM-19 |
| RF-011 | SM-19 |
| RF-012 | SM-19 |
| RF-013 | SM-19 |
| RF-014 | SM-19 |
| RF-015 | SM-19 |
| RF-016 | SM-19 |
| RF-017 | SM-19 |
| RF-018 | SM-19 |
| RF-019 | SM-19 |
| RF-020 | SM-19 |
| RF-021 | SM-19 |
| RF-022 | SM-19 |
| RF-023 | SM-19 |
| RF-024 | SM-19 |
| RF-025 | SM-19 |
| RF-026 | SM-19 |
| RF-027 | SM-19 |
| RF-028 | SM-19 |
| RF-029 | SM-19 |
| RF-030 | SM-19 |
| RF-031 | SM-19 |
| RF-032 | SM-19 |
| RF-033 | none: parity is not used in the duplicate; the compare covers it |
| RF-034 | none: parity is not used in the duplicate; the compare covers it |
| RF-035 | none: parity is not used in the duplicate; the compare covers it |
| RF-036 | none: parity is not used in the duplicate; the compare covers it |
| RF-037 | SM-17: the vector is tested by sha_ftst bits 14 and 15 inside the fault logic |
| RF-038 | SM-19 |
| RF-039 | SM-15: the vector is tested by sha_ftst bits 12 and 13 inside the fault logic |
| RF-040 | SM-02: the vector is tested by sha_ftst bits 2 and 3 inside the fault logic |

### Answers to the mechanism candidates of the RTL scan

| ID | Answer |
|---|---|
| SC-001 | SM-17 |
| SC-002 | SM-19 |
| SC-003 | SM-08 |
| SC-004 | SM-15 |
| SC-005 | SM-02 |
| SC-006 | none: status and enable fields of sha_sec |
| SC-007 | SM-10 through sha_ftst; sha_irq_inj only sets the interrupt bit and is no mechanism |
| SC-008 | none: DMA burst timer, no safety timeout |
| SC-009 | none: sigma functions of SHA-2 |
| SC-010 | SM-03 |
| SC-011 | none: sigma functions of SHA-2 |
| SC-012 | SM-03 |
| SC-013 | SM-16 |
| SC-014 | SM-19 |
| SC-015 | none: parity is built at level 0 only; SM-19 replaces it |
| SC-016 | SM-19 |
| SC-017 | SM-19 |
| SC-018 | none: parity is built at level 0 only; SM-19 replaces it |
| SC-019 | none: burst timer, no safety timeout |
| SC-020 | SM-19 |
| SC-021 | SM-08 |
| SC-022 | SM-06 to SM-03: parity flags are collected here |
| SC-023 | SM-08 |
| SC-024 | SM-08 |
| SC-025 | none: sets the interrupt bit only |
| SC-026 | SM-04 |
| SC-027 | SM-04 |
| SC-028 | SM-04 |
| SC-029 | SM-08 |
| SC-030 | none: elaboration checks of the parameters |
| SC-031 | SM-01 |
| SC-032 | SM-02 |
| SC-033 | none: interrupt test bits; the detector test is SM-10 |
| SC-034 | SM-01 |
| SC-035 | SM-04 |
| SC-036 | none: DMA burst timer |
| SC-037 | SM-08 |

### Protection of each block (CFG-2)

| Block | State | Protected by | Failure modes without a mechanism |
|---|---|---|---|
| m_vlsit_sha_top/top glue, u_sel | covered | SM-11 | - |
| m_vlsit_sha_top/u_rst_core, u_rst_apb | covered | SM-11, SM-13 | - |
| m_vlsit_sha_top/u_csr | covered | SM-11, SM-14 | - |
| m_vlsit_sha_top/u_axi_sub | covered | SM-11, SM-17 | - |
| m_vlsit_sha_top/u_in_fifo/in fifo control | covered | SM-11, SM-16, SM-19 | - |
| m_vlsit_sha_top/u_in_fifo/in fifo storage | covered | SM-19 | - |
| m_vlsit_sha_top/u_out_fifo/out fifo control | covered | SM-11, SM-16, SM-19 | - |
| m_vlsit_sha_top/u_out_fifo/out fifo storage | covered | SM-19 | - |
| m_vlsit_sha_top/u_seq | covered | SM-02, SM-04, SM-11 | - |
| m_vlsit_sha_top/u_core256 | covered | SM-01, SM-03 | - |
| m_vlsit_sha_top/u_core512 | covered | SM-01, SM-03 | - |
| m_vlsit_sha_top/u_keccak | covered | SM-01, SM-03 | - |
| m_vlsit_sha_top/u_ctxmem | covered | SM-19 | - |
| m_vlsit_sha_top/u_outp | covered | SM-11, SM-15 | - |
| m_vlsit_sha_top/u_dma | partly covered | SM-11 | FM-087, FM-090 |
| m_vlsit_sha_top/u_irq | covered | SM-11 | - |
| m_vlsit_sha_top/u_seq_b | safety mechanism | - | - |
| m_vlsit_sha_top/u_sig, u_sig_b | safety mechanism | - | - |
| m_vlsit_sha_top/u_core256_b | safety mechanism | - | - |
| m_vlsit_sha_top/u_core512_b | safety mechanism | - | - |
| m_vlsit_sha_top/u_keccak_b | safety mechanism | - | - |
| m_vlsit_sha_top/u_fault | safety mechanism | - | - |
| m_vlsit_sha_top/u_fault_b | safety mechanism | - | - |
| m_vlsit_sha_top/u_outp_b | safety mechanism | - | - |
| m_vlsit_sha_top/u_axi_sub_b | safety mechanism | - | - |
| m_vlsit_sha_top/fifo control check | safety mechanism | - | - |
| m_vlsit_sha_top/u_edc_* | safety mechanism | - | - |

### Protection of each data route (CFG-2)

**R1 Message to core**

| From | To | Protected by | Note |
|---|---|---|---|
| AXI manager / DMA | u_axi_sub | UNPROTECTED | bus outside the IP, AOU-07 |
| u_axi_sub | in fifo control | SM-17 |  |
| in fifo control | in fifo storage | SM-19 |  |

**R2 FIFO to core**

| From | To | Protected by | Note |
|---|---|---|---|
| in fifo storage | in fifo control | SM-19 |  |
| in fifo control | u_seq | SM-02 |  |
| u_seq | u_core256 | SM-02, SM-01 |  |

**R3 Core to state**

| From | To | Protected by | Note |
|---|---|---|---|
| u_core256 | u_seq | SM-01 |  |
| u_seq | u_ctxmem | SM-02, SM-19 |  |

**R4 State to digest FIFO**

| From | To | Protected by | Note |
|---|---|---|---|
| u_ctxmem | u_outp | SM-19 |  |
| u_outp | out fifo control | SM-15 |  |
| out fifo control | out fifo storage | SM-19 |  |

**R5 Digest to bus**

| From | To | Protected by | Note |
|---|---|---|---|
| out fifo storage | out fifo control | SM-19 |  |
| out fifo control | u_axi_sub | SM-17 |  |
| u_axi_sub | AXI manager / DMA | SM-17 |  |

**R6 Configuration**

| From | To | Protected by | Note |
|---|---|---|---|
| APB manager (software) | u_csr | SM-14 |  |
| u_csr | u_seq | UNPROTECTED | no active mechanism |

**R7 FIFO to Keccak core**

| From | To | Protected by | Note |
|---|---|---|---|
| in fifo storage | in fifo control | SM-19 |  |
| in fifo control | u_seq | SM-02 |  |
| u_seq | u_keccak | SM-02, SM-01 |  |

**R8 Keccak core to state**

| From | To | Protected by | Note |
|---|---|---|---|
| u_keccak | u_seq | SM-01 |  |
| u_seq | u_ctxmem | SM-02, SM-19 |  |

## 7. Dependent failure analysis

The duplicates share clock, reset, registers and the FIFO word. A layout separation of the duplicates is not proven.

| ID | Class | Initiator | Redundancy | Elements | Coupling | Avoid or control | Mechanisms | Measure checked against the same initiator | Verification | Result |
|---|---|---|---|---|---|---|---|---|---|---|
| DFI-01 | - | Common clock | - | u_seq/u_seq_b, cores, u_fault/u_fault_b | same clock, no delay between the copies | clock monitor outside (AOU-03) | - | - | - | a glitch hits both copies in the same way |
| DFI-02 | - | Common reset | - | both copies | one reset synchronizer (user decision, DEC-048) | reset monitor outside (AOU-03) | - | - | - | accepted by the user |
| DFI-03 | - | Common soft reset | - | u_fault, u_fault_b, alarm flag | each copy takes the acknowledge of its own sequencer; the alarm clears only when both agree | DEC-049, TEST-032 | - | - | - | a wrong soft reset command from the register block hits both |
| DFI-04 | - | Common input | - | u_seq, u_seq_b | register fields, FIFO word, state word | SM-19 for the words; REC-04 for the registers | - | - | - | open for the registers |
| DFI-05 | - | Merging and placement | - | all duplicates | synthesis or layout | no merge, distance between the copies (AOU-06) | - | - | - | to be shown on the netlist |

## 8. FMEDA results

The shares of failure modes follow the flop counts and the logic function of each block and did not change against version 0.3. Version 0.5 repeats the analysis on RTL v0.8 (DEC-063 to DEC-067): new block sizes from synthesis, line numbers and the exception of REQ-SEC-004 (DEC-067); sources of the failure rates and the coverage values are those of version 0.4. New in version 0.4: published failure rates instead of assumed ones, and block sizes from synthesis instead of the RTL text. The rates were fixed before any result was calculated. SM-19 counts as 99.9 % in the rows of upsets of stored bits (FM-037, FM-050, FM-080); this value was approved after its effect was known, and AOU-09 is its condition. A systematic fault of the design is not part of an FMEDA: see REC-10 and REC-11.

Published sources: ISO 26262-11:2018, 4.6.2.1.1; soft error rate of flip-flops, https://www-vlsi.es.kit.ac.jp/thesis/papers/pdfs/TNS_2011_12_yamamoto.pdf ; share of alpha particles and of combinational logic, https://past.date-conference.com/date17/files/proceedings/2014/pdffiles/02.7_1.pdf ; upsets of several flip-flops, https://jaxa.repo.nii.ac.jp/record/4328/files/61889034.pdf .

Limits for ASIL D: SPFM >= 99 %, LFM >= 90 %, PMHF < 1 FIT (10 % share of the item target).

Selected configuration, failure modes ranked by residual failure rate:

| Row | Block | Type | Failure mode | Lambda (FIT) | DC RF | Residual (FIT) |
|---|---|---|---|---|---|---|
| FM-037 | INM | transient | data bit wrong | 130.80638 | 99.90 % | 0.130806 |
| FM-050 | OUTM | transient | data bit wrong | 66.40915 | 99.90 % | 0.066409 |
| FM-058 | SEQ | transient | block bit wrong | 5.14022 | 99.00 % | 0.051402 |
| FM-080 | CTX | transient | state bit wrong | 50.38772 | 99.90 % | 0.050388 |
| FM-059 | SEQ | transient | wrong length, algorithm or state | 4.34942 | 99.00 % | 0.043494 |
| FM-070 | C512 | transient | register bit wrong | 3.95952 | 99.00 % | 0.039595 |
| FM-075 | KEC | transient | register bit wrong | 3.09478 | 99.00 % | 0.030948 |
| FM-090 | DMA | transient | zero word returned as OKAY | 0.02391 | 0.00 % | 0.023907 |
| FM-089 | DMA | transient | request lost | 0.21516 | 90.00 % | 0.021516 |
| FM-065 | C256 | transient | register bit wrong | 1.98723 | 99.00 % | 0.019872 |
| FM-034 | INM | permanent | data bit wrong | 1.65187 | 99.00 % | 0.016519 |
| FM-031 | INC | transient | word lost, repeated or from a wrong row | 1.56769 | 99.00 % | 0.015677 |
| FM-044 | OUTC | transient | word lost, repeated or from a wrong row | 1.47332 | 99.00 % | 0.014733 |
| FM-014 | CSR | transient | done or status wrong | 0.14568 | 90.00 % | 0.014568 |
| FM-077 | CTX | permanent | state bit wrong | 1.00934 | 99.00 % | 0.010093 |

The complete tables are in the workbook.

### Result of each safety goal (CFG-2)

| Goal | Text | ASIL | SPFM perm. | SPFM trans. | LFM | PMHF (FIT) | Limits (SPFM, LFM, PMHF) | Unused allowance | Own modes controlled | Verdict | Failed gates |
|---|---|---|---|---|---|---|---|---|---|---|---|
| SG-01 | The IP shall not return a wrong digest without an indication. | D | 99.24 % | 99.85 % | 97.29 % | 0.5639 | >= 99 %, >= 90 %, < 1 FIT | 24.22 % | 99.23 % | PASS | - |
| SG-02 | The IP shall not lose or delay a result without an indication. | D | 99.75 % | 99.77 % | 99.77 % | 0.0626 | >= 99 %, >= 90 %, < 1 FIT | 75.64 % | 96.98 % | PASS | - |

Each safety goal is judged on its own and the weakest one decides. A goal counts all failure modes of the blocks that can violate it; modes without effect on it are safe faults. `Own modes controlled` leaves these safe faults out: a low value next to a PASS means that the logic of this goal is weak and only small compared with its blocks. `Unused allowance` is the part of the permitted uncovered failure rate that is still free.

### Result of each block (CFG-2)

A block without protection stays visible here, also when the total passes.

| Block | Name | SPFM perm. | SPFM trans. | Residual (FIT) | Part of all residual | Note |
|---|---|---|---|---|---|---|
| INM | in fifo storage | 99.18 % | 99.91 % | 0.153765 | 24.76 % | - |
| SEQ | u_seq | 99.03 % | 99.00 % | 0.102414 | 16.49 % | - |
| OUTM | out fifo storage | 99.18 % | 99.91 % | 0.077893 | 12.54 % | - |
| CTX | u_ctxmem | 99.10 % | 99.91 % | 0.063365 | 10.20 % | - |
| DMA | u_dma | 82.50 % | 84.80 % | 0.047987 | 7.72 % | below the target |
| C512 | u_core512 | 99.00 % | 99.00 % | 0.043283 | 6.96 % | - |
| KEC | u_keccak | 99.00 % | 99.00 % | 0.034136 | 5.49 % | - |
| CSR | u_csr | 93.70 % | 97.23 % | 0.028287 | 4.55 % | below the target |
| C256 | u_core256 | 99.00 % | 99.00 % | 0.021702 | 3.49 % | - |
| INC | in fifo control | 99.15 % | 99.25 % | 0.020420 | 3.28 % | - |
| OUTC | out fifo control | 99.15 % | 99.25 % | 0.019176 | 3.08 % | - |
| IRQ | u_irq | 95.00 % | 96.50 % | 0.003326 | 0.53 % | below the target |
| OUTP | u_outp | 99.00 % | 99.00 % | 0.003224 | 0.51 % | - |
| AXI | u_axi_sub | 99.15 % | 99.70 % | 0.001188 | 0.19 % | - |
| RST | u_rst_core, u_rst_apb | 90.00 % | 90.00 % | 0.000794 | 0.12 % | below the target |
| GLUE | top glue, u_sel | 90.00 % | - | 0.000033 | 0.00 % | below the target |
| SEQB | u_seq_b | 100.00 % | 100.00 % | 0.000000 | 0.00 % | mechanism, counted in the LFM |
| SIG | u_sig, u_sig_b | 100.00 % | - | 0.000000 | 0.00 % | mechanism, counted in the LFM |
| C256B | u_core256_b | 100.00 % | 100.00 % | 0.000000 | 0.00 % | mechanism, counted in the LFM |
| C512B | u_core512_b | 100.00 % | 100.00 % | 0.000000 | 0.00 % | mechanism, counted in the LFM |
| KECB | u_keccak_b | 100.00 % | 100.00 % | 0.000000 | 0.00 % | mechanism, counted in the LFM |
| FLT | u_fault | 100.00 % | 100.00 % | 0.000000 | 0.00 % | mechanism, counted in the LFM |
| FLTB | u_fault_b | 100.00 % | 100.00 % | 0.000000 | 0.00 % | mechanism, counted in the LFM |
| OUTPB | u_outp_b | 100.00 % | 100.00 % | 0.000000 | 0.00 % | mechanism, counted in the LFM |
| AXIB | u_axi_sub_b | 100.00 % | 100.00 % | 0.000000 | 0.00 % | mechanism, counted in the LFM |
| FCHK | fifo control check | 100.00 % | 100.00 % | 0.000000 | 0.00 % | mechanism, counted in the LFM |
| EDC | u_edc_* | 100.00 % | - | 0.000000 | 0.00 % | mechanism, counted in the LFM |

### Sensitivity of the verdict (CFG-2)

Verdict of CFG-2 with other inputs:

| Changed input | SPFM perm. | SPFM trans. | LFM | PMHF (FIT) | Weakest goal | Verdict |
|---|---|---|---|---|---|---|
| As modelled | 99.24 % | 99.77 % | 97.29 % | 0.5639 | SG-01 | PASS |
| Equal shares for all failure modes of a block | 99.34 % | 99.48 % | 95.19 % | 0.5088 | SG-01 | PASS |
| No safe faults | 99.24 % | 99.77 % | 84.88 % | 0.5829 | SG-01 | FAIL |
| All base failure rates doubled | 99.24 % | 99.77 % | 97.29 % | 1.1291 | SG-01 | FAIL |

Coverage of one mechanism that may be lost, as a fraction of its value, while every gate still passes. A mechanism that decides the verdict needs evidence first:

| Mechanism | Name | Coverage that may be lost | Meaning | Coverage method |
|---|---|---|---|---|
| SM-19 | Error detecting code | 0.17 % | DECIDES THE VERDICT | not stated |
| SM-02 | Duplicate sequencer | 4.34 % | DECIDES THE VERDICT | not stated |
| SM-01 | Duplicate hash cores | 4.41 % | DECIDES THE VERDICT | not stated |
| SM-11 | Result timeout | 48.63 % | - | not stated |
| SM-15 | Duplicate digest selection | 66.91 % | - | not stated |
| SM-03 | Core register parity | none is needed | - | not stated |
| SM-04 | Sequencer parity | none is needed | - | not stated |
| SM-08 | Fault reaction | none is needed | - | not stated |
| SM-09 | Second fault logic | none is needed | - | not stated |
| SM-10 | Self-test of the checkers | none is needed | - | not stated |
| SM-12 | Clock monitor | none is needed | - | not stated |
| SM-13 | Reset monitor | none is needed | - | not stated |
| SM-14 | Register read-back | none is needed | - | not stated |
| SM-16 | FIFO control check | none is needed | - | not stated |
| SM-17 | Duplicate AXI subordinate | none is needed | - | not stated |

### Base failure rates

| Item | Value and source |
|---|---|
| Method | published values: reliability handbook model for permanent faults, beam measurements for soft errors |
| Technology | 45 nm bulk CMOS assumed (free library); the flip-flop measurement is 65 nm |
| Mission profile | motor control profile of ISO 26262-11, Figure 16; rate for each operating hour |
| Junction temperature (C) | 58.27, 86.27 and 111.27 (ambient temperature of the profile plus 26.27) |
| Confidence level | not stated by the sources; expected values |
| Soft error conditions | ground level, 1.2 V class core supply, standard package materials; no derating for altitude or voltage |
| Package | not included; belongs to the integrator |
| Scaling to the target conditions | no scaling from 65 nm to 45 nm; FIT/Mbit is counted with 2^20 bits |
| Transients of combinational logic | In the processor of Ebrahimi et al. (DATE 2014, 45 nm) combinational logic gave well below 1 % of all soft errors; no published rate for each gate was found |
| logic_permanent_per_mgate = 3.31 FIT | ISO 26262-11:2018, 4.6.2.1.1 and Table 2 (former IEC TR 62380): 3.4e-6 FIT for each transistor, 4 transistors for each gate, 10 years after 1998, 1.7 FIT for the process; motor control profile, operating hours only (factor 2.91). The process term is charged to this IP in full (upper bound). (literature) |
| memory_permanent_per_mbit = 14.75 FIT | Same model; the storage is built from flip-flops of 4.25 gates (literature) |
| flop_transient_per_mflop = 1966 FIT | R. Yamamoto et al., IEEE Trans. Nucl. Sci., Dec. 2011: 1031 FIT/Mbit, 65 nm bulk D flip-flop, neutron beam, scaled to ground level; doubled for alpha particles after M. Ebrahimi et al., DATE 2014, 45 nm: neutron and alpha rates of similar magnitude (literature) |
| memory_transient_per_mbit = 2062 FIT | R. Yamamoto et al., IEEE Trans. Nucl. Sci., Dec. 2011: 1031 FIT/Mbit, 65 nm bulk D flip-flop, neutron beam, scaled to ground level; doubled for alpha particles after M. Ebrahimi et al., DATE 2014, 45 nm: neutron and alpha rates of similar magnitude. The storage is built from flip-flops. (literature) |
| Rate from the die model | 3.3102 FIT for logic_permanent_per_mgate |

## 9. Safety score of each configuration

As built (CFG-2): PASS (estimate), SPFM permanent 99.2 %, SPFM transient 99.8 %, LFM 97.3 %, PMHF 0.564 FIT. For the IP alone: FAIL (estimate), SPFM permanent 98.2 %, SPFM transient 98.2 %, LFM 97.3 %, PMHF 0.630 FIT. Missed: SG-02: SPFM permanent, SPFM transient.

With recompute (CFG-3): PASS (estimate), SPFM permanent 99.2 %, SPFM transient 99.8 %, LFM 97.3 %, PMHF 0.564 FIT.

Reference, the build without a level and with all options (CFG-1): FAIL (estimate), SPFM permanent 65.1 %, SPFM transient 91.8 %, LFM 78.9 %, PMHF 30.982 FIT.

Sensitivity: with 90 % coverage of every compare and of the code the result is FAIL (estimate), SPFM permanent 92.7 %, transient 92.2 %.

Without the layout rule AOU-09, with 99 % for SM-19 in all rows: FAIL (estimate), SPFM permanent 99.2 %, SPFM transient 99.2 %, LFM 97.3 %, PMHF 2.792 FIT. Missed: SG-01: PMHF.

The build passes as long as SM-19 reaches at least 99.8 % coverage, all other values unchanged; used: 99.9 % for upsets of stored bits, 99 % for all other rows.

| Config | Name | SPFM perm. | SPFM trans. | LFM | PMHF (FIT) | Area | Score | Verdict | Failed gates | Weakest goal | Worst row | At integration | Element alone |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| CFG-0 | No mechanism | 15.32 % | 17.69 % | 82.82 % | 276.0023 | 0.00 % | 22.1 | FAIL (estimate) | SPFM permanent, SPFM transient, LFM, PMHF | SG-01 | FM-037 | - | same |
| CFG-1 | PARA_ASIL_TARGET = 0, all options | 65.05 % | 91.84 % | 78.92 % | 30.9816 | 13.10 % | 31.3 | FAIL (estimate) | SPFM permanent, SPFM transient, LFM, PMHF | SG-01 | FM-037 | SM-11, SM-12, SM-13, SM-14 | FAIL (estimate), 31.3 |
| CFG-2 | As built, PARA_ASIL_TARGET = 2 | 99.24 % | 99.77 % | 97.29 % | 0.5639 | 16.12 % | 100.0 | PASS (estimate) | - | SG-01 | FM-037 | SM-11, SM-12, SM-13, SM-14 | FAIL (estimate), 86.7 |
| CFG-3 | As built with recompute | 99.24 % | 99.77 % | 97.29 % | 0.5639 | 16.12 % | 100.0 | PASS (estimate) | - | SG-01 | FM-037 | SM-11, SM-12, SM-13, SM-14 | FAIL (estimate), 86.7 |
| CFG-4 | Further mechanisms | 99.24 % | 99.77 % | 97.29 % | 0.5594 | 16.18 % | 100.0 | PASS (estimate) | - | SG-01 | FM-037 | SM-11, SM-12, SM-13, SM-14 | FAIL (estimate), 86.7 |

> **Note:** Mechanisms under `At integration` are implemented outside this element, by the integrator, and are credited in the metrics, score and verdict. The credit is valid only when the integrator fulfils the named Assumption of Use; `Element alone` shows the result without it. Their hardware, failure rate and area are not in this FMEDA.

| ID | Mechanism at integration | Assumption of Use | Text |
|---|---|---|---|
| SM-11 | Result timeout | AOU-02 | Software stops waiting for a digest after at most 5 ms (90 % coverage assumed). |
| SM-12 | Clock monitor | AOU-03 | The SoC monitors clock and reset of the IP within 0.1 ms with at least 90 % coverage and tests the monitors at power-up. |
| SM-13 | Reset monitor | AOU-03 | The SoC monitors clock and reset of the IP within 0.1 ms with at least 90 % coverage and tests the monitors at power-up. |
| SM-14 | Register read-back | AOU-04 | Software reads back the configuration after the write and before the digest is used. |

A configuration passes only when every gate passes. The score ranks configurations and never offsets a failed gate.

| Config | Mechanisms | Note |
|---|---|---|
| CFG-0 | none | reference point |
| CFG-1 | SM-01, SM-02, SM-03, SM-04, SM-08, SM-09, SM-10, SM-05, SM-06, SM-07, SM-11, SM-12, SM-13, SM-14 | reference: the safety build before this change, recompute used |
| CFG-2 | SM-01, SM-02, SM-03, SM-04, SM-08, SM-09, SM-10, SM-19, SM-15, SM-16, SM-17, SM-11, SM-12, SM-13, SM-14 | recompute not used |
| CFG-3 | SM-01, SM-02, SM-03, SM-04, SM-08, SM-09, SM-10, SM-19, SM-15, SM-16, SM-17, SM-07, SM-11, SM-12, SM-13, SM-14 | also PARA_FAULT_REDO = 1 and sha_sec.fredo = 1 |
| CFG-4 | SM-01, SM-02, SM-03, SM-04, SM-08, SM-09, SM-10, SM-19, SM-15, SM-16, SM-17, SM-11, SM-12, SM-13, SM-14, SM-18, SM-20 | register copy and watchdog, not in the RTL |

### Least hardware for ASIL D

Designs that reach every gate:

| Design | Aim | Mechanisms | Area | Latency (cycles) | Unused allowance | Weakest goal | Verdict | Proof |
|---|---|---|---|---|---|---|---|---|
| Selected: CFG-2 | choice of the user | SM-01, SM-02, SM-03, SM-04, SM-08, SM-09, SM-10, SM-19, SM-15, SM-16, SM-17, SM-11, SM-12, SM-13, SM-14 | 16.12 % | 0 | 24.22 % | SG-01 | PASS | - |
| Smallest area | least added area that passes | SM-01, SM-02, SM-08, SM-09, SM-11, SM-15, SM-19 | 15.71 % | 0 | 6.92 % | SG-01 | PASS | proven minimum |
| Balanced | least added area that keeps 25 % of every allowance unused | no set found | - | - | - | - | FAIL | proven: none exists |
| Largest margin | largest margin that was found | SM-01, SM-02, SM-08, SM-09, SM-11, SM-13, SM-14, SM-15, SM-16, SM-17, SM-18, SM-19 | 16.16 % | 0 | 24.46 % | SG-01 | PASS | best found |

The search obeys every gate of every goal, the fault tolerant time, the alarm path, `requires` and `excludes`, the measures against dependent failures, and the limits in `optimize`. It cannot know a reason that is missing in the model: a mechanism that serves availability, debug or a customer requirement belongs in `optimize.must`.

What each mechanism of CFG-2 buys:

| Mechanism | Name | Added kgate | Latency (cycles) | Power | Verification effort | Residual FIT it removes | FIT per kgate | What fails without it |
|---|---|---|---|---|---|---|---|---|
| SM-02 | Duplicate sequencer | 100.88 | - | - | - | 1.424452 | 0.014121 | SPFM permanent, PMHF |
| SM-01 | Duplicate hash cores | 97.88 | - | - | - | 1.628237 | 0.016635 | SPFM permanent, SPFM transient, PMHF |
| SM-19 | Error detecting code | 42.74 | - | - | - | 252.059375 | 5.897505 | SPFM permanent, SPFM transient, PMHF |
| SM-08 | Fault reaction | 32.69 | - | - | - | 0.000000 | 0.000000 | alarm path |
| SM-09 | Second fault logic | 32.69 | - | - | - | 0.000000 | 0.000000 | alarm path |
| SM-15 | Duplicate digest selection | 9.74 | - | - | - | 0.263996 | 0.027102 | SPFM permanent |
| SM-16 | FIFO control check | 5.32 | - | - | - | 0.071776 | 0.013502 | NOT NEEDED by a gate |
| SM-17 | Duplicate AXI subordinate | 2.88 | - | - | - | 0.092616 | 0.032214 | NOT NEEDED by a gate |
| SM-03 | Core register parity | 0.00 | - | - | - | 0.000000 | no gates | NOT NEEDED by a gate |
| SM-04 | Sequencer parity | 0.00 | - | - | - | 0.000000 | no gates | NOT NEEDED by a gate |
| SM-10 | Self-test of the checkers | 0.00 | - | - | - | 0.000000 | no gates | NOT NEEDED by a gate |
| SM-11 | Result timeout | 0.00 | - | - | - | 0.422270 | no gates | SPFM permanent, SPFM transient |
| SM-12 | Clock monitor | 0.00 | - | - | - | 0.000000 | no gates | NOT NEEDED by a gate |
| SM-13 | Reset monitor | 0.00 | - | - | - | 0.000033 | no gates | NOT NEEDED by a gate |
| SM-14 | Register read-back | 0.00 | - | - | - | 0.066081 | no gates | NOT NEEDED by a gate |

## 10. Verification and fault injection plan

No fault injection campaign was run. The regression of the delivered RTL passes (108 of 108 suites, 30 of them for the safety levels), with directed faults for each mechanism (TEST-032 to TEST-037, TEST-051, TEST-054, TEST-060). In the campaign of 2026-12-30 on RTL v0.8, 65 of 68 planted bugs are caught; the three others are explained in the mutation report. Eleven more planted bugs for the rules of DEC-063 to DEC-067 are all caught. For this extension directed faults were simulated in a build with all algorithms, 4 contexts and DMA, at level 1 and level 2 with a 64-bit bus and at level 1 with a 32-bit bus: 7 cases in which the state, the message words or the digest words of context 0 appear in context 1 while both contexts have made the same progress, and 5 cases with one wrong bit in the Keccak core, one of them while SHAKE only squeezes. Each case gave the fault event, the lock, the alarm and no digest word, and the hash after the soft reset was right. These tests are not part of the delivered regression. They prove the function of the mechanisms, not their coverage. The builds with 16 contexts were not simulated with faults.

| ID | Target | Fault model | Level | Mechanism | Faults / fault list | Faults needed | Confidence | Workload | Observation points | Diagnostic points | Window (ms) | Pass criterion | Measured coverage |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| FI-01 | u_core256, u_core512, u_keccak | bit flip and stuck-at | - | SM-01 | - / - | - | - | - | - | - | - | fault event within the detection time and measured coverage not below the FMEDA value | not run |
| FI-02 | u_seq | bit flip and stuck-at | - | SM-02 | - / - | - | - | - | - | - | - | fault event within the detection time and measured coverage not below the FMEDA value | not run |
| FI-03 | cores, build without duplicate | one and two bit flips | - | SM-03 | - / - | - | - | - | - | - | - | fault event within the detection time and measured coverage not below the FMEDA value | not run |
| FI-04 | u_seq buffers, build without duplicate | one and two bit flips | - | SM-04 | - / - | - | - | - | - | - | - | fault event within the detection time and measured coverage not below the FMEDA value | not run |
| FI-05 | u_ctxmem | one to four bit flips, lost write | - | SM-19 | - / - | - | - | - | - | - | - | fault event within the detection time and measured coverage not below the FMEDA value | not run |
| FI-06 | u_in_fifo, u_out_fifo storage and pointers | one to four bit flips, pointer upset | - | SM-19 | - / - | - | - | - | - | - | - | fault event within the detection time and measured coverage not below the FMEDA value | not run |
| FI-07 | u_fault, u_fault_b | stuck-at in the compares | - | SM-10 | - / - | - | - | - | - | - | - | fault event within the detection time and measured coverage not below the FMEDA value | not run |
| FI-08 | u_outp | bit flip and stuck-at | - | SM-15 | - / - | - | - | - | - | - | - | fault event within the detection time and measured coverage not below the FMEDA value | not run |
| FI-09 | u_in_fifo, u_out_fifo control | bit flip and stuck-at | - | SM-16 | - / - | - | - | - | - | - | - | fault event within the detection time and measured coverage not below the FMEDA value | not run |
| FI-10 | u_axi_sub | bit flip and stuck-at | - | SM-17 | - / - | - | - | - | - | - | - | fault event within the detection time and measured coverage not below the FMEDA value | not run |

The coverage counts detected faults against all dangerous faults; safe faults are left out. The model may claim at most the lower bound.

## 11. Open issues

The foundry failure rates replace the published values before any use of the absolute numbers.

| ID | Issue | Owner | Impact |
|---|---|---|---|
| OI-01 | The failure rates are published values for other processes (ISO 26262-11 model, 65 nm flip-flop measurements), not foundry data. | foundry contact | the absolute failure rates are not usable for sign-off |
| OI-02 | The scan covers all twelve algorithms with 16 contexts. Masking (PARA_MASK = 1) and buses of 32 and 128 bits are not analysed; 2 to 15 contexts lie between the two analysed builds. | user | those builds need their own scan |
| OI-03 | The 99.9 % coverage of SM-19 for stored bits rests on published multi-bit upset data of 65 nm flip-flops and on the layout rule AOU-09. No fault injection and no layout exists yet. | integrator | with 99 % coverage the result for many contexts changes, see the configuration section |

## 12. Improvement recommendations

Recommendations with the state `done` are part of this RTL. The others are open; each needs a separate approval.

The effect is that of the recommendation alone, added to CFG-2.

| ID | Priority | Finding | Change | Mechanisms | Blocks | Effect | Alternative | Verification | Status |
|---|---|---|---|---|---|---|---|---|---|
| REC-10 | must | (Implemented in this RTL.) The DMA padding flag was not bound to a context: while a short DMA burst of one context was open, a read of the empty digest window of another context returned zero with OKAY instead of SLVERR. It was a systematic fault of the design, and both subordinates of level 2 agreed on it. | The DMA block keeps the context of the burst (m_vlsit_sha_dma.sv:311) and each subordinate accepts the padding only for this context (m_vlsit_sha_axi_sub.sv:278). DEC-055. | - | u_dma, u_axi_sub | not visible in the metrics | integration rule: no other context is read while a DMA output burst is open | TEST-038 fails on the RTL before the change and passes after it | done |
| REC-11 | must | (Implemented in this RTL.) When a core and its duplicate reported done in different cycles, the fault event came, but the block was stored and the done event was set. It was a systematic fault of the design; the digest value was right in this case. | The sequencer remembers a mismatch in any cycle of the block and drops the block (reg_be_mm in m_vlsit_sha_seq.sv). DEC-061. | SM-01 | u_seq | not visible in the metrics | compare the done signals only | TEST-051 (fault_skew64 and three more suites) | done |
| REC-01 | should | (Implemented in this RTL.) The digest word selection exists once (m_vlsit_sha_outp.sv); parity is removed before it and added after it, so a wrong word gets a valid parity bit. | Add a second output unit and compare word, context, push and done. | SM-15 | u_outp | not visible in the metrics | carry the lane parity of the context memory through the selection (byte-swapped words need byte parity) | fault injection in u_outp | done |
| REC-02 | should | (Implemented in this RTL.) FIFO pointers and levels exist once and the parity does not contain the address; a lost or repeated word reaches both sequencers. | Add compared copies of pointers, level and clear control of both FIFOs. | SM-16 | in fifo control, out fifo control | not visible in the metrics | sequence bit stored with each word | fault injection in the FIFO control | done |
| REC-03 | should | (Implemented in this RTL.) The AXI subordinate exists once; the held read beat has no code after the FIFO parity check (m_vlsit_sha_axi_sub.sv:460). | Duplicate the subordinate and compare its outputs. | SM-17 | u_axi_sub | not visible in the metrics | end-to-end code on WDATA and RDATA; needs new bus signals | fault injection in u_axi_sub | done |
| REC-04 | should | Algorithm, tail length and mode are single flops read by both sequencers, so both agree on a wrong value. | Add a compared copy of the safety-relevant fields. | SM-18 | u_csr | 0.5639 -> 0.5594 FIT, score 100.0 -> 100.0, area 16.16 % | software read-back only (SM-14) | fault injection in the registers | proposed |
| REC-05 | should | (Implemented in this RTL.) One parity bit for each 32 bits misses every even number of wrong bits and a wrong address. | Use an error detecting code with the address for ASIL D. | SM-19 | in fifo storage, out fifo storage, u_ctxmem | not visible in the metrics | one parity bit for each byte | fault injection with one and two flips | done |
| REC-07 | should | (Implemented in this RTL.) The soft reset acknowledge of the first sequencer alone cleared and masked both fault logics and the alarm flag, although the sequencers are compared. | Connect the second fault logic to the soft reset acknowledge of the second sequencer, and clear the alarm flag only when both agree. | SM-09 | u_fault, u_fault_b, u_irq | not visible in the metrics | do not mask the sequencer compare with the soft reset | force o_ack_srst of u_seq to 1 and expect the alarm | done |
| REC-08 | should | The self-test inverts one bit of each checker; the other bits of the wide compares are not tested. | Add a position field to sha_ftst and step through the compare groups. | SM-01, SM-02 | u_fault, u_fault_b | not visible in the metrics | logic built-in self-test at power-up | one mutant for each compare group | proposed |
| REC-09 | should | The DMA padding flag exists once; when a fault sets it and the digest FIFO is empty, a read returns zero words as OKAY (m_vlsit_sha_axi_sub.sv:278). | Duplicate the padding flag and the beat counter behind it and compare them. | - | u_dma | not visible in the metrics | build without DMA (PARA_DMA = 0), or software compares the number of valid words with the digest length | fault injection in reg_pad and reg_left | proposed |
| REC-06 | could | A digest that never comes raises no fault inside the IP. | Add a watchdog on progress. | SM-20 | u_seq | 0.5639 -> 0.5639 FIT, score 100.0 -> 100.0, area 16.14 % | software timeout only (SM-11) | simulation with a stopped state machine | proposed |

### Effect of further mechanisms

Start: CFG-2 As built, PARA_ASIL_TARGET = 2

| SPFM perm. | SPFM trans. | LFM | PMHF (FIT) | Area | Score | Failed gates |
|---|---|---|---|---|---|---|
| 99.24 % | 99.77 % | 97.29 % | 0.5639 | 16.12 % | 100.0 | none |

Each further mechanism alone:

| Add | Name | SPFM perm. | SPFM trans. | LFM | PMHF (FIT) | Area | Score | Failed gates |
|---|---|---|---|---|---|---|---|---|
| SM-18 | Register copy | 99.24 % | 99.77 % | 97.29 % | 0.5594 | 16.16 % | 100.0 | none |
| SM-05 | Context memory parity | 99.24 % | 99.77 % | 97.29 % | 0.5639 | 16.12 % | 100.0 | none |
| SM-06 | FIFO word parity | 99.24 % | 99.77 % | 97.29 % | 0.5639 | 16.12 % | 100.0 | none |
| SM-07 | Recompute of each block | 99.24 % | 99.77 % | 97.29 % | 0.5639 | 16.12 % | 100.0 | none |
| SM-20 | Result watchdog | 99.24 % | 99.77 % | 97.29 % | 0.5639 | 16.14 % | 100.0 | none |

CFG-2 reaches every gate (estimate).

Largest residual failure modes that remain at the end of the path:

| Row | Block | Type | Failure mode | DC RF | Residual (FIT) |
|---|---|---|---|---|---|
| FM-037 | in fifo storage | transient | data bit wrong | 99.90 % | 0.130806 |
| FM-050 | out fifo storage | transient | data bit wrong | 99.90 % | 0.066409 |
| FM-058 | u_seq | transient | block bit wrong | 99.00 % | 0.051402 |
| FM-080 | u_ctxmem | transient | state bit wrong | 99.90 % | 0.050388 |
| FM-059 | u_seq | transient | wrong length, algorithm or state | 99.00 % | 0.043494 |
| FM-070 | u_core512 | transient | register bit wrong | 99.00 % | 0.039595 |
| FM-075 | u_keccak | transient | register bit wrong | 99.00 % | 0.030948 |
| FM-090 | u_dma | transient | zero word returned as OKAY | 0.00 % | 0.023907 |

## 13. Systematic faults and freedom from interference

Random hardware metrics say nothing about design errors. These activities control them:

| Activity | Status | Evidence or reason | Owner |
|---|---|---|---|
| Requirements are traced to design and tests | NOT STATED | - | - |
| Robust design principles are kept: synchronous, modular, defined after reset | NOT STATED | - | - |
| RTL coding rules are checked | NOT STATED | - | - |
| Lint is clean or every finding is explained | NOT STATED | - | - |
| Clock domain crossings are reviewed | NOT STATED | - | - |
| Reset domain crossings are reviewed | NOT STATED | - | - |
| Third-party macros are validated and used within their constraints | NOT STATED | - | - |
| Functional verification covers every requirement | NOT STATED | - | - |
| Code and functional coverage are closed | NOT STATED | - | - |
| Timing constraints and timing are reviewed | NOT STATED | - | - |
| Netlist is equivalent to the RTL, safety logic is not optimised away | NOT STATED | - | - |
| Production test and its isolation in operation are reviewed | NOT STATED | - | - |
| Equivalence, timing and clock crossings are checked again after test insertion and after layout | NOT STATED | - | - |
| Physical independence is checked in the layout | NOT STATED | - | - |
| Voltage drop, electromigration and crosstalk are signed off | NOT STATED | - | - |
| Design rules and layout against schematic are clean | NOT STATED | - | - |
| Manufacturing test coverage and screening of early failures are defined | NOT STATED | - | - |
| Characterisation, error injection and qualification are done on silicon | NOT STATED | - | - |
| Versions of specification, RTL, model and evidence are recorded | NOT STATED | - | - |
| Confidence in the tools is assessed | NOT STATED | - | - |

## 14. Abbreviations

| Term | Meaning |
|---|---|
| ASIL | Automotive Safety Integrity Level |
| SM | Safety Mechanism |
| SG | Safety Goal |
| FSR / TSR / HSR | Functional / Technical / Hardware Safety Requirement |
| SEooC | Safety Element out of Context |
| FTTI | Fault Tolerant Time Interval |
| FDTI / FRTI | Fault Detection / Fault Reaction Time Interval |
| DC | Diagnostic Coverage |
| SPFM / LFM | Single-Point / Latent Fault Metric |
| PMHF | Probabilistic Metric for random Hardware Failures |
| FIT | Failures In Time, 1 per 1e9 hours |
| DFA | Dependent Failure Analysis |
| FMEDA | Failure Modes, Effects and Diagnostic Analysis |
| ALARM | output o_alarm of the IP |
| AXI | Advanced eXtensible Interface, data port |
| APB | Advanced Peripheral Bus, register port |
| CSR | Control and Status Register |
| CTX | context memory (running hash state) |
| DMA | Direct Memory Access request logic |
| EDC | Error Detecting Code |
| FIFO | First In, First Out buffer |
| IRQ | interrupt logic |
| SEQ | sequencer (padding, block and state control) |
| SHA | Secure Hash Algorithm |
| SLVERR | AXI error response |
| WDG | watchdog |
| FM | failure mode (row of the FMEDA) |
| MF | malfunction |
| OI | open issue |
| REC | recommendation |
