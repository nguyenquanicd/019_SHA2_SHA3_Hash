# VLSIT_SHA2_SHA3_HASH Safety Specification

| Item | Value |
|---|---|
| Version / date | 0.3 / 2026-12-27 |
| Target | ASIL D |
| Source specification | spec/VLSIT_SHA2_SHA3_HASH_HDS.md v0.6 |
| Development | Safety Element out of Context (SEooC) |
| Selected configuration | CFG-2 As built, PARA_ASIL_TARGET = 2 |
| Result | PASS (estimate), score 100.0 |
| Credited mechanisms at integration | SM-11, SM-12, SM-13, SM-14 |
| Evidence level | ESTIMATE |
| Diagrams | vlsit_sha2_sha3_hash_safety.drawio |
| FMEDA workbook | vlsit_sha2_sha3_hash_fmeda.xlsx |

> This document supports an ISO 26262:2018 safety case. It is not a certificate, a confirmation review or a functional safety assessment. Failure rates or coverages are assumptions, so the verdict compares configurations and is not sign-off evidence.

## Tóm tắt tiếng Việt (Vietnamese summary)

**Mức mục tiêu ASIL D, RTL với `PARA_ASIL_TARGET` = 2. Mọi kết quả là ƯỚC LƯỢNG (ESTIMATE): tỉ lệ hỏng, độ bao phủ và kích thước khối là giả định.**

- RTL hiện tại (CFG-2, không dùng recompute): **ĐẠT**. SPFM permanent 99.3 %, SPFM transient 99.3 %, LFM 95.4 %, PMHF 0.106 FIT.
- Cơ chế mới đã có trong RTL: mã phát hiện lỗi (SM-19), bản sao khối chọn digest (SM-15), kiểm tra điều khiển FIFO (SM-16), bản sao khối AXI (SM-17). REC-07 đã sửa: mỗi khối giám sát lỗi dùng tín hiệu soft reset của sequencer riêng.
- Riêng IP, không tính các cơ chế ở mức SoC và phần mềm (SM-11 đến SM-14): **KHÔNG ĐẠT**. SPFM permanent 97.4 %, SPFM transient 98.5 %, LFM 95.5 %, PMHF 0.247 FIT. Vì vậy AOU-02, AOU-03 và AOU-04 là điều kiện bắt buộc cho bên tích hợp.
- Để so sánh, bản an toàn trước thay đổi này (`PARA_ASIL_TARGET` = 0, bật mọi tùy chọn): **KHÔNG ĐẠT**. SPFM permanent 89.4 %, SPFM transient 96.3 %, LFM 92.6 %, PMHF 0.644 FIT.
- Rủi ro chính: các bộ so sánh và mã phát hiện lỗi được giả định bao phủ 99 %. Nếu chỉ đạt 90 %, kết quả là **KHÔNG ĐẠT** (SPFM permanent 95.2 %). Cần fault injection để xác nhận.
- Mã phát hiện lỗi SM-19 phải đạt ít nhất 97.8 % độ bao phủ thì cấu hình này mới đạt (giả định 99 %).
- Cấu hình phân tích: đủ 12 thuật toán (SHA-2, SHA-3, SHAKE), một context, bus 64 bit. Masking và bus 32/128 bit chưa được phân tích.

## 1. Scope and element description

The element is the hash accelerator with `PARA_ASIL_TARGET` = 2, all twelve algorithms (SHA-2, SHA-3 and SHAKE), one context and a 64-bit data bus. Masking and the 32-bit and 128-bit buses are not analysed (OI-02). Security properties are not part of this analysis.

Block sizes are estimates from the RTL text, not synthesis results: about 516 thousand gate equivalents including the storage bits. This build was not synthesized. For the SHA-2 build with one context the same method gave 16 to 18 % more than its netlist. The scan value of the sequencer compare vector (219752 gates) is replaced by a count of its bits, because the scan multiplied the width of the whole vector by its number of terms.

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
| PARA_CTX_N | 1 |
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
| LPARA_CTX_W | 1 |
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
| LPARA_SQW | 4654 |
| LPARA_OPW | 71 |
| LPARA_AXW | 154 |

| Block | Name | Parent | Function | Gates | Flops | Memory bits | Safety related |
|---|---|---|---|---|---|---|---|
| HOST | AXI manager / DMA | - | writes messages, reads digests | - | - | - | external |
| CPU | APB manager (software) | - | configures the IP, polls status | - | - | - | external |
| SYS | System fault manager | - | receives o_alarm and o_irq | - | - | - | external |
| TOP | m_vlsit_sha_top | - | hash IP | - | - | - | yes |
| GLUE | top glue, u_sel | TOP | wiring, event selection | 57 | 0 | 0 | yes |
| RST | u_rst_core, u_rst_apb | TOP | reset release of both clock domains | 1086 | 12 | 0 | yes |
| CSR | u_csr | TOP | APB4 registers: control, length, security, self-test, status | 10838 | 494 | 0 | yes |
| AXI | u_axi_sub | TOP | AXI4 subordinate: message and digest windows | 2905 | 219 | 0 | yes |
| INF | u_in_fifo | TOP | FIFO for message words | - | - | - | yes |
| INC | in fifo control | INF | pointers, level, clear, order counters | 5395 | 100 | 0 | yes |
| INM | in fifo storage | INF | words with check bits | 7956 | 78 | 4992 | yes |
| OUTF | u_out_fifo | TOP | FIFO for digest words | - | - | - | yes |
| OUTC | out fifo control | OUTF | pointers, level, clear, order counters | 5248 | 93 | 0 | yes |
| OUTM | out fifo storage | OUTF | words with check bits | 4212 | 78 | 2496 | yes |
| SEQ | u_seq | TOP | context sequencer, block assembly, padding | 62127 | 2957 | 0 | yes |
| C256 | u_core256 | TOP | SHA-224/256 core | 18822 | 1064 | 0 | yes |
| C512 | u_core512 | TOP | SHA-384/512 core | 37398 | 2120 | 0 | yes |
| KEC | u_keccak | TOP | Keccak-f[1600] core of SHA-3 and SHAKE | 28785 | 1657 | 0 | yes |
| CTX | u_ctxmem | TOP | hash state with check bits | 26666 | 1953 | 0 | yes |
| OUTP | u_outp | TOP | digest word selection | 5079 | 10 | 0 | yes |
| DMA | u_dma | TOP | DMA request handshake | 3421 | 145 | 0 | yes |
| IRQ | u_irq | TOP | raw events, interrupt, alarm flag | 620 | 47 | 0 | yes |
| SEQB | u_seq_b | TOP | duplicate sequencer | 62127 | 2957 | 0 | yes |
| SIG | u_sig, u_sig_b | TOP | compare vectors of both sequencers | 13962.0 | 0 | 0 | yes |
| C256B | u_core256_b | TOP | duplicate SHA-256 core | 18822 | 1064 | 0 | yes |
| C512B | u_core512_b | TOP | duplicate SHA-512 core | 37398 | 2120 | 0 | yes |
| KECB | u_keccak_b | TOP | duplicate Keccak core | 28785 | 1657 | 0 | yes |
| FLT | u_fault | TOP | compares, fault event, lock, gate, alarm | 30788 | 1606 | 0 | yes |
| FLTB | u_fault_b | TOP | second fault logic | 30788 | 1606 | 0 | yes |
| OUTPB | u_outp_b | TOP | duplicate digest selection, compare vectors | 5761 | 10 | 0 | yes |
| AXIB | u_axi_sub_b | TOP | duplicate AXI subordinate, compare vectors | 5861 | 219 | 0 | yes |
| FCHK | fifo control check | TOP | second clear controls; the second level and the flag prediction are counted in the FIFO control, which is pessimistic | 380 | 17 | 0 | yes |
| EDC | u_edc_* | TOP | check bit generators of both FIFOs and of the context memory | 15328 | 0 | 0 | yes |
| CSRB | register copy (planned) | TOP | copy of the safety-relevant fields, compare | 900 | 60 | 0 | yes |
| WDG | result watchdog (planned) | TOP | limits the time without progress of a message | 450 | 34 | 0 | yes |

## 2. Assumptions and Assumptions of Use

An Assumption of Use with status `open` must be confirmed by the integrator. CFG-2 is credited with SM-11 to SM-14, which are outside the IP. Without them: FAIL (estimate), SPFM permanent 97.4 %, SPFM transient 98.5 %, LFM 95.5 %, PMHF 0.247 FIT.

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

### Error injection for software tests in silicon

Software uses these controls on the real chip to prove that each mechanism still detects an error and that its alarm arrives. Scope `detector`: the error enters before the check. Scope `alarm`: only the alarm is forced, so the detector stays untested.

| ID | Mechanism | State | Scope | Software control | Injected error | Expected reaction | Return to normal | Guard against unintended use | Hardware, evidence or reason |
|---|---|---|---|---|---|---|---|---|---|
| SM-01 | Duplicate hash cores | partial | detector | sha_ftst.sel bit 0 (first), 1 (second fault logic) | inverts bit 0 of the duplicate result before the compare | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_top.sv:1727, m_vlsit_sha_fault.sv:189, m_vlsit_sha_fault.sv:192 |
| SM-02 | Duplicate sequencer | partial | detector | sha_ftst.sel bit 2 (first), 3 (second fault logic) | inverts bit 0 of the duplicate compare vector | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_top.sv:1727, m_vlsit_sha_fault.sv:207 |
| SM-03 | Core register parity | implemented | detector | sha_ftst.sel bit 5 | inverts one computed parity bit | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_core256.sv:322 |
| SM-04 | Sequencer parity | implemented | detector | sha_ftst.sel bit 9, 10, 11 | inverts one computed parity bit of the table, the buffer or the slot | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_seq.sv:1081, m_vlsit_sha_seq.sv:1086, m_vlsit_sha_seq.sv:1088 |
| SM-05 | Context memory parity | implemented | detector | sha_ftst.sel bit 6 | inverts one computed parity bit | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_ctxmem.sv:228 |
| SM-06 | FIFO word parity | implemented | detector | sha_ftst.sel bit 7 (input), 8 (output) | inverts one computed parity bit | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_ctx_fifo.sv:200 |
| SM-07 | Recompute of each block | implemented | detector | sha_ftst.sel bit 4 | inverts one bit of the stored first result | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_fault.sv:247 |
| SM-08 | Fault reaction | not applicable | - | - | - | - | - | - | every self-test of the other mechanisms runs through this path; the test of sha_ftst bits 0 to 17 replaces an own injection |
| SM-09 | Second fault logic | implemented | detector | sha_ftst.sel bit 1, 3 | inverts one bit at the compare of the second copy only | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_top.sv:1791 |
| SM-10 | Self-test of the checkers | not applicable | - | - | - | - | - | - | it is the test itself; its result is read by software |
| SM-11 | Result timeout | by the integrator | - | - | - | software error | - | - | AOU-02 |
| SM-12 | Clock monitor | by the integrator | - | - | - | system fault manager | - | - | AOU-03 |
| SM-13 | Reset monitor | by the integrator | - | - | - | system fault manager | - | - | AOU-03 |
| SM-14 | Register read-back | by the integrator | - | - | - | software error | - | - | AOU-04 |
| SM-15 | Duplicate digest selection | partial | detector | sha_ftst.sel bit 12 (first), 13 (second fault logic) | inverts bit 0 of the duplicate compare vector | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_top.sv:1727, m_vlsit_sha_fault.sv:223 |
| SM-16 | FIFO control check | partial | detector | sha_ftst.sel bit 16 (input), 17 (output) | inverts one bit of the second level before the compare | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_ctx_fifo.sv:371 |
| SM-17 | Duplicate AXI subordinate | partial | detector | sha_ftst.sel bit 14 (first), 15 (second fault logic) | inverts bit 0 of the duplicate compare vector | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported | m_vlsit_sha_top.sv:1727, m_vlsit_sha_fault.sv:224 |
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
| SM-01 | Duplicate hash cores | implemented | m_vlsit_sha_top.sv:1338, m_vlsit_sha_fault.sv:188, m_vlsit_sha_fault.sv:256, m_vlsit_sha_top.sv:1378, m_vlsit_sha_fault.sv:195 |  |
| SM-02 | Duplicate sequencer | implemented | m_vlsit_sha_top.sv:1141, m_vlsit_sha_fault.sv:207, m_vlsit_sha_fault.sv:256 |  |
| SM-03 | Core register parity | implemented | m_vlsit_sha_core256.sv:300, m_vlsit_sha_core256.sv:321, m_vlsit_sha_top.sv:1812, m_vlsit_sha_keccak.sv:230, m_vlsit_sha_keccak.sv:244 |  |
| SM-04 | Sequencer parity | implemented | m_vlsit_sha_seq.sv:1033, m_vlsit_sha_seq.sv:1074, m_vlsit_sha_top.sv:1812 |  |
| SM-05 | Context memory parity | implemented | m_vlsit_sha_ctxmem.sv:199, m_vlsit_sha_ctxmem.sv:227 | built only with PARA_ASIL_TARGET = 0, so not part of this build; SM-19 replaces it |
| SM-06 | FIFO word parity | implemented | m_vlsit_sha_ctx_fifo.sv:199, m_vlsit_sha_ctx_fifo.sv:222 | built only with PARA_ASIL_TARGET = 0, so not part of this build; SM-19 replaces it |
| SM-07 | Recompute of each block | implemented | m_vlsit_sha_fault.sv:282, m_vlsit_sha_fault.sv:248, m_vlsit_sha_fault.sv:256 | off after reset (sha_sec.fredo = 0); one compare only |
| SM-08 | Fault reaction | implemented | m_vlsit_sha_fault.sv:273, m_vlsit_sha_fault.sv:294, m_vlsit_sha_irq.sv:120 |  |
| SM-09 | Second fault logic | implemented | m_vlsit_sha_top.sv:1757, m_vlsit_sha_top.sv:1728 | each copy takes the soft reset acknowledge of its own sequencer (m_vlsit_sha_top.sv:1696, m_vlsit_sha_top.sv:1760) |
| SM-10 | Self-test of the checkers | implemented | m_vlsit_csr_sha.sv:144, m_vlsit_sha_top.sv:1727, m_vlsit_sha_top.sv:1791 |  |
| SM-11 | Result timeout | external | - |  |
| SM-12 | Clock monitor | external | - |  |
| SM-13 | Reset monitor | external | - |  |
| SM-14 | Register read-back | external | - |  |
| SM-15 | Duplicate digest selection | implemented | m_vlsit_sha_top.sv:1431, m_vlsit_sha_fault.sv:223, m_vlsit_sha_fault.sv:256 |  |
| SM-16 | FIFO control check | implemented | m_vlsit_sha_ctx_fifo.sv:379, m_vlsit_sha_ctx_fifo.sv:367, m_vlsit_sha_top.sv:1813 |  |
| SM-17 | Duplicate AXI subordinate | implemented | m_vlsit_sha_top.sv:799, m_vlsit_sha_fault.sv:224, m_vlsit_sha_fault.sv:256 |  |
| SM-18 | Register copy | absent | - |  |
| SM-19 | Error detecting code | implemented | m_vlsit_sha_ctx_fifo.sv:192, m_vlsit_sha_ctxmem.sv:227, m_vlsit_sha_top.sv:1812 |  |
| SM-20 | Result watchdog | absent | - |  |

### Answers to the findings of the RTL scan

| ID | Answer |
|---|---|
| RF-001 | SM-19 |
| RF-002 | SM-19 |
| RF-003 | none: parity is not used in the duplicate; the compare covers it |
| RF-004 | none: parity is not used in the duplicate; the compare covers it |
| RF-005 | none: parity is not used in the duplicate; the compare covers it |
| RF-006 | none: parity is not used in the duplicate; the compare covers it |
| RF-007 | SM-17: the vector is tested by sha_ftst bits 14 and 15 inside the fault logic |
| RF-008 | SM-19 |
| RF-009 | SM-15: the vector is tested by sha_ftst bits 12 and 13 inside the fault logic |
| RF-010 | SM-02: the vector is tested by sha_ftst bits 2 and 3 inside the fault logic |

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

| ID | Initiator | Elements | Coupling mechanism | Measure | Residual |
|---|---|---|---|---|---|
| DFI-01 | Common clock | u_seq/u_seq_b, cores, u_fault/u_fault_b | same clock, no delay between the copies | clock monitor outside (AOU-03) | a glitch hits both copies in the same way |
| DFI-02 | Common reset | both copies | one reset synchronizer (user decision, DEC-048) | reset monitor outside (AOU-03) | accepted by the user |
| DFI-03 | Common soft reset | u_fault, u_fault_b, alarm flag | each copy takes the acknowledge of its own sequencer; the alarm clears only when both agree | DEC-049, TEST-032 | a wrong soft reset command from the register block hits both |
| DFI-04 | Common input | u_seq, u_seq_b | register fields, FIFO word, state word | SM-19 for the words; REC-04 for the registers | open for the registers |
| DFI-05 | Merging and placement | all duplicates | synthesis or layout | no merge, distance between the copies (AOU-06) | to be shown on the netlist |

## 8. FMEDA results

The shares of failure modes follow the flop counts and the logic function of each block and are those of the SHA-2 analysis (version 0.2). The Keccak core uses the same rows as the SHA-2 cores. The rates and the coverage values did not change. A systematic fault of the design is not part of an FMEDA.

Limits for ASIL D: SPFM >= 99 %, LFM >= 90 %, PMHF < 1 FIT (10 % share of the item target).

Selected configuration, failure modes ranked by residual failure rate:

| Row | Block | Type | Failure mode | Lambda (FIT) | DC RF | Residual (FIT) |
|---|---|---|---|---|---|---|
| FM-037 | INM | transient | data bit wrong | 2.07758 | 99.00 % | 0.020776 |
| FM-058 | SEQ | transient | block bit wrong | 1.31587 | 99.00 % | 0.013159 |
| FM-050 | OUTM | transient | data bit wrong | 1.05478 | 99.00 % | 0.010548 |
| FM-070 | C512 | transient | register bit wrong | 1.00700 | 99.00 % | 0.010070 |
| FM-080 | CTX | transient | state bit wrong | 0.80073 | 99.00 % | 0.008007 |
| FM-075 | KEC | transient | register bit wrong | 0.78707 | 99.00 % | 0.007871 |
| FM-090 | DMA | transient | zero word returned as OKAY | 0.00580 | 0.00 % | 0.005800 |
| FM-089 | DMA | transient | request lost | 0.05220 | 90.00 % | 0.005220 |
| FM-065 | C256 | transient | register bit wrong | 0.50540 | 99.00 % | 0.005054 |
| FM-014 | CSR | transient | done or status wrong | 0.03705 | 90.00 % | 0.003705 |
| FM-013 | CSR | transient | command lost | 0.01482 | 90.00 % | 0.001482 |
| FM-011 | CSR | transient | wrong algorithm, length or mode | 0.01235 | 90.00 % | 0.001235 |
| FM-095 | IRQ | transient | event lost | 0.00822 | 90.00 % | 0.000822 |
| FM-059 | SEQ | transient | wrong length, algorithm or state | 0.07393 | 99.00 % | 0.000739 |
| FM-060 | SEQ | transient | wrong step or context | 0.07393 | 99.00 % | 0.000739 |

The complete tables are in the workbook.

## 9. Safety score of each configuration

As built (CFG-2): PASS (estimate), SPFM permanent 99.3 %, SPFM transient 99.3 %, LFM 95.4 %, PMHF 0.106 FIT. For the IP alone: FAIL (estimate), SPFM permanent 97.4 %, SPFM transient 98.5 %, LFM 95.5 %, PMHF 0.247 FIT.

With recompute (CFG-3): PASS (estimate), SPFM permanent 99.3 %, SPFM transient 99.3 %, LFM 95.4 %, PMHF 0.106 FIT.

Reference, the build without a level and with all options (CFG-1): FAIL (estimate), SPFM permanent 89.4 %, SPFM transient 96.3 %, LFM 92.6 %, PMHF 0.644 FIT.

Sensitivity: with 90 % instead of 99 % coverage of every compare and of the code the as-built result is FAIL (estimate), SPFM permanent 95.2 %, transient 94.5 %.

The build passes as long as the code of the memories (SM-19) reaches at least 97.8 % coverage, all other values unchanged; 99 % is assumed.

| Config | Name | SPFM perm. | SPFM trans. | LFM | PMHF (FIT) | Area | Score | Verdict | Failed gates | Worst row | At integration | Element alone |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| CFG-0 | No mechanism | 8.08 % | 12.67 % | 70.21 % | 8.5667 | 0.00 % | 20.5 | FAIL (estimate) | SPFM permanent, SPFM transient, LFM, PMHF | FM-037 | - | same |
| CFG-1 | PARA_ASIL_TARGET = 0, all options | 89.38 % | 96.33 % | 92.57 % | 0.6437 | 83.85 % | 72.8 | FAIL (estimate) | SPFM permanent, SPFM transient | FM-037 | SM-11, SM-12, SM-13, SM-14 | FAIL (estimate), 72.3 |
| CFG-2 | As built, PARA_ASIL_TARGET = 2 | 99.27 % | 99.33 % | 95.44 % | 0.1062 | 94.14 % | 100.0 | PASS (estimate) | - | FM-037 | SM-11, SM-12, SM-13, SM-14 | FAIL (estimate), 81.4 |
| CFG-3 | As built with recompute | 99.27 % | 99.33 % | 95.44 % | 0.1062 | 94.14 % | 100.0 | PASS (estimate) | - | FM-037 | SM-11, SM-12, SM-13, SM-14 | FAIL (estimate), 81.4 |
| CFG-4 | Further mechanisms | 99.28 % | 99.34 % | 95.43 % | 0.1049 | 94.65 % | 100.0 | PASS (estimate) | - | FM-037 | SM-11, SM-12, SM-13, SM-14 | FAIL (estimate), 82.2 |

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

## 10. Verification and fault injection plan

No fault injection campaign was run. The regression of the delivered RTL passes (85 of 85 suites). For this extension directed faults were simulated in a build with all algorithms, 4 contexts and DMA, at level 1 and level 2 with a 64-bit bus and at level 1 with a 32-bit bus: 7 cases in which the state, the message words or the digest words of context 0 appear in context 1 while both contexts have made the same progress, and 5 cases with one wrong bit in the Keccak core, one of them while SHAKE only squeezes. Each case gave the fault event, the lock, the alarm and no digest word, and the hash after the soft reset was right. These tests are not part of the delivered regression. They prove the function of the mechanisms, not their coverage. The builds with 16 contexts were not simulated with faults.

| ID | Target | Fault model | Mechanism | Pass criterion |
|---|---|---|---|---|
| FI-01 | u_core256, u_core512, u_keccak | bit flip and stuck-at | SM-01 | fault event within the detection time and measured coverage not below the FMEDA value |
| FI-02 | u_seq | bit flip and stuck-at | SM-02 | fault event within the detection time and measured coverage not below the FMEDA value |
| FI-03 | cores, build without duplicate | one and two bit flips | SM-03 | fault event within the detection time and measured coverage not below the FMEDA value |
| FI-04 | u_seq buffers, build without duplicate | one and two bit flips | SM-04 | fault event within the detection time and measured coverage not below the FMEDA value |
| FI-05 | u_ctxmem | one to four bit flips, lost write | SM-19 | fault event within the detection time and measured coverage not below the FMEDA value |
| FI-06 | u_in_fifo, u_out_fifo storage and pointers | one to four bit flips, pointer upset | SM-19 | fault event within the detection time and measured coverage not below the FMEDA value |
| FI-07 | u_fault, u_fault_b | stuck-at in the compares | SM-10 | fault event within the detection time and measured coverage not below the FMEDA value |
| FI-08 | u_outp | bit flip and stuck-at | SM-15 | fault event within the detection time and measured coverage not below the FMEDA value |
| FI-09 | u_in_fifo, u_out_fifo control | bit flip and stuck-at | SM-16 | fault event within the detection time and measured coverage not below the FMEDA value |
| FI-10 | u_axi_sub | bit flip and stuck-at | SM-17 | fault event within the detection time and measured coverage not below the FMEDA value |

## 11. Open issues

The foundry failure rates replace the assumed values before any use of the absolute numbers.

| ID | Issue | Owner | Impact |
|---|---|---|---|
| OI-01 | All failure rates are assumptions. | foundry contact | absolute failure rates are not usable for sign-off |
| OI-02 | The scan covers all twelve algorithms with one context. Masking (PARA_MASK = 1) and buses of 32 and 128 bits are not analysed; 2 to 15 contexts lie between the two analysed builds. | user | those builds need their own scan |

## 12. Improvement recommendations

Recommendations with the state `done` are part of this RTL. The others are open; each needs a separate approval.

The effect is that of the recommendation alone, added to CFG-2.

| ID | Priority | Finding | Change | Mechanisms | Blocks | Effect | Alternative | Verification | Status |
|---|---|---|---|---|---|---|---|---|---|
| REC-01 | should | (Implemented in this RTL.) The digest word selection exists once (m_vlsit_sha_outp.sv); parity is removed before it and added after it, so a wrong word gets a valid parity bit. | Add a second output unit and compare word, context, push and done. | SM-15 | u_outp | not visible in the metrics | carry the lane parity of the context memory through the selection (byte-swapped words need byte parity) | fault injection in u_outp | done |
| REC-02 | should | (Implemented in this RTL.) FIFO pointers and levels exist once and the parity does not contain the address; a lost or repeated word reaches both sequencers. | Add compared copies of pointers, level and clear control of both FIFOs. | SM-16 | in fifo control, out fifo control | not visible in the metrics | sequence bit stored with each word | fault injection in the FIFO control | done |
| REC-03 | should | (Implemented in this RTL.) The AXI subordinate exists once; the held read beat has no code after the FIFO parity check (m_vlsit_sha_axi_sub.sv:436). | Duplicate the subordinate and compare its outputs. | SM-17 | u_axi_sub | not visible in the metrics | end-to-end code on WDATA and RDATA; needs new bus signals | fault injection in u_axi_sub | done |
| REC-04 | should | Algorithm, tail length and mode are single flops read by both sequencers, so both agree on a wrong value. | Add a compared copy of the safety-relevant fields. | SM-18 | u_csr | 0.1062 -> 0.1049 FIT, score 100.0 -> 100.0, area 94.48 % | software read-back only (SM-14) | fault injection in the registers | proposed |
| REC-05 | should | (Implemented in this RTL.) One parity bit for each 32 bits misses every even number of wrong bits and a wrong address. | Use an error detecting code with the address for ASIL D. | SM-19 | in fifo storage, out fifo storage, u_ctxmem | not visible in the metrics | one parity bit for each byte | fault injection with one and two flips | done |
| REC-07 | should | (Implemented in this RTL.) The soft reset acknowledge of the first sequencer alone cleared and masked both fault logics and the alarm flag, although the sequencers are compared. | Connect the second fault logic to the soft reset acknowledge of the second sequencer, and clear the alarm flag only when both agree. | SM-09 | u_fault, u_fault_b, u_irq | not visible in the metrics | do not mask the sequencer compare with the soft reset | force o_ack_srst of u_seq to 1 and expect the alarm | done |
| REC-08 | should | The self-test inverts one bit of each checker; the other bits of the wide compares are not tested. | Add a position field to sha_ftst and step through the compare groups. | SM-01, SM-02 | u_fault, u_fault_b | not visible in the metrics | logic built-in self-test at power-up | one mutant for each compare group | proposed |
| REC-09 | should | The DMA padding flag exists once; when a fault sets it and the digest FIFO is empty, a read returns zero words as OKAY (m_vlsit_sha_axi_sub.sv:265). | Duplicate the padding flag and the beat counter behind it and compare them. | - | u_dma | not visible in the metrics | build without DMA (PARA_DMA = 0), or software compares the number of valid words with the digest length | fault injection in reg_pad and reg_left | proposed |
| REC-06 | could | A digest that never comes raises no fault inside the IP. | Add a watchdog on progress. | SM-20 | u_seq | 0.1062 -> 0.1062 FIT, score 100.0 -> 100.0, area 94.31 % | software timeout only (SM-11) | simulation with a stopped state machine | proposed |

### Effect of further mechanisms

Start: CFG-2 As built, PARA_ASIL_TARGET = 2

| SPFM perm. | SPFM trans. | LFM | PMHF (FIT) | Area | Score | Failed gates |
|---|---|---|---|---|---|---|
| 99.27 % | 99.33 % | 95.44 % | 0.1062 | 94.14 % | 100.0 | none |

Each further mechanism alone:

| Add | Name | SPFM perm. | SPFM trans. | LFM | PMHF (FIT) | Area | Score | Failed gates |
|---|---|---|---|---|---|---|---|---|
| SM-18 | Register copy | 99.28 % | 99.34 % | 95.45 % | 0.1049 | 94.48 % | 100.0 | none |
| SM-05 | Context memory parity | 99.27 % | 99.33 % | 95.44 % | 0.1062 | 94.14 % | 100.0 | none |
| SM-06 | FIFO word parity | 99.27 % | 99.33 % | 95.44 % | 0.1062 | 94.14 % | 100.0 | none |
| SM-07 | Recompute of each block | 99.27 % | 99.33 % | 95.44 % | 0.1062 | 94.14 % | 100.0 | none |
| SM-20 | Result watchdog | 99.27 % | 99.33 % | 95.42 % | 0.1062 | 94.31 % | 100.0 | none |

CFG-2 reaches every gate (estimate).

Largest residual failure modes that remain at the end of the path:

| Row | Block | Type | Failure mode | DC RF | Residual (FIT) |
|---|---|---|---|---|---|
| FM-037 | in fifo storage | transient | data bit wrong | 99.00 % | 0.020776 |
| FM-058 | u_seq | transient | block bit wrong | 99.00 % | 0.013159 |
| FM-050 | out fifo storage | transient | data bit wrong | 99.00 % | 0.010548 |
| FM-070 | u_core512 | transient | register bit wrong | 99.00 % | 0.010070 |
| FM-080 | u_ctxmem | transient | state bit wrong | 99.00 % | 0.008007 |
| FM-075 | u_keccak | transient | register bit wrong | 99.00 % | 0.007871 |
| FM-090 | u_dma | transient | zero word returned as OKAY | 0.00 % | 0.005800 |
| FM-089 | u_dma | transient | request lost | 90.00 % | 0.005220 |

## 13. Abbreviations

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
