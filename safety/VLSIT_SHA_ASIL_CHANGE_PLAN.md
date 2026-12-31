# VLSIT_SHA2_SHA3_HASH: RTL change plan for ASIL B and ASIL D

| Item | Value |
|---|---|
| Version / date | 0.2 / 2026-12-26 |
| Status | **Approved by the user on 2026-12-26 and implemented.** Sections 1 to 8 are the plan as approved; section 9 has the result |
| Input | Safety analysis in `asil_b/` and `asil_d/`, RTL working tree of 2026-12-26 on top of `e45f755` |
| Scope | Only the repository `019_SHA2_SHA3_Hash` |

## Tóm tắt tiếng Việt

- Thêm một tham số `PARA_ASIL_TARGET`: 0 = như hiện tại, 1 = ASIL B, 2 = ASIL D.
- **ASIL B**: thay parity của FIFO và context memory bằng mã phát hiện lỗi 7 bit cho mỗi 32 bit, có gắn số thứ tự của từ.
- **ASIL D**: như ASIL B, thêm bản sao của khối chọn digest, bản sao của khối AXI và bộ kiểm tra điều khiển FIFO.
- **REC-07** (mọi bản build có `PARA_FAULT_DUP` = 1): khối giám sát lỗi thứ hai dùng tín hiệu soft reset của sequencer thứ hai; cờ alarm chỉ bị xóa khi cả hai cùng xác nhận.
- Diện tích ước lượng tăng thêm so với bản an toàn hiện tại: khoảng 3,6 % (ASIL B) và 8,2 % (ASIL D).
- Người dùng đã duyệt kế hoạch và 3 điểm ở mục 7 ngày 2026-12-26; kết quả ở mục 9.

## 1. What each level builds

| Mechanism | Today (`PARA_ASIL_TARGET` = 0) | 1 = ASIL B | 2 = ASIL D |
|---|---|---|---|
| Duplicate sequencer, cores, fault logic | `PARA_FAULT_DUP` | always | always |
| Parity in cores and sequencer | `PARA_FAULT_PAR` | always | always |
| FIFO and context memory check | parity, `PARA_FAULT_PAR` | **error detecting code** (SM-19) | **error detecting code** (SM-19) |
| Digest word selection | single | single | **duplicate** (SM-15) |
| FIFO control | single | word order only, through the code | **control check** (SM-16) |
| AXI subordinate | single | single | **duplicate** (SM-17) |
| Alarm, always-on detection | `PARA_ALARM`, `PARA_FAULT_ON` | always | always |
| Recompute | `PARA_FAULT_REDO` | `PARA_FAULT_REDO` | `PARA_FAULT_REDO` |

The level forces the options it needs, so an integrator cannot build ASIL B or D with a missing option. Recompute stays free, because both levels pass without it.

Expected result from the analysis (**estimate**, recompute not used):

| Level | SPFM permanent | SPFM transient | LFM | Result | IP alone, without SM-11 to SM-14 |
|---|---|---|---|---|---|
| 1 against ASIL B | 95.9 % | 98.5 % | 95.5 % | pass | pass |
| 2 against ASIL D | 99.2 % | 99.3 % | 95.5 % | pass | fail (96.7 % and 98.1 %): the SoC must provide the timeout, clock and reset monitors and register read-back |

## 2. Changes

### CH-1 REC-07: soft reset must not hide a fault (all builds with `PARA_FAULT_DUP` = 1)

- **Today:** `w_ack_srst` of `u_seq` alone drives `i_srst` of `u_fault`, of `u_fault_b` and of the alarm flag. Stuck at 1, it clears and masks both, although the sequencer compare sees the difference.
- **Change:** `u_fault_b.i_srst` is driven by `o_ack_srst` of `u_seq_b`. The alarm flag in `u_irq` clears only when both acknowledges are 1. Without the duplicate both are the same signal.
- **Behavior without a fault:** unchanged, because both sequencers acknowledge in the same cycle.

### CH-2 Error detecting code (level 1 and 2)

- **Code:** 7 check bits for each 32-bit lane, every data bit in exactly 3 check bits, at most 14 data bits in one check bit. It is only used to detect, never to correct. Enumeration shows: all 1, 2 and 3 bit errors of a lane are detected; 1.66 % of the 4 bit errors are missed.
- **Depth:** 4 XOR levels for the check bits; the parity of today needs 5 for a 32-bit lane.
- **FIFO:** the wrapper counts the words written and the words read of each context and adds the count to the check bits. A lost, repeated or old word then has a wrong code, although the library FIFO itself is not changed. Width of the count: 7 bits for each lane.
- **Context memory:** the context number and a 3-bit write count are added, so a wrong address and a lost write are found.
- **Check points:** the same as the parity check today, so the reaction is unchanged (word blocked in the same beat, lock, alarm). Self-test bits 6, 7 and 8 of `sha_ftst` move to the new checkers.
- **New limit:** with a 32-bit bus the FIFO depth is at most 64 when a level is selected. A 7-bit count cannot tell the turns of a deeper FIFO apart. A larger depth stops elaboration. 64-bit and 128-bit buses are not limited.
- **Not covered:** with more than one context, a wrong context select in the FIFO is only partly found on a 32-bit bus.

### CH-3 Duplicate digest selection (level 2)

- A second `m_vlsit_sha_outp` gets its push flag, algorithm and clear from the second sequencer. Push, context, read address, word and end events of both are compared in every cycle.
- The compare is registered and closes the gate one cycle after the push. A pushed word can leave the FIFO two cycles after the push at the earliest, so a wrong word is not read as OKAY. The gate response is always on at this level, because the level forces `PARA_FAULT_ON` = 1.

### CH-4 FIFO control check (level 2)

- Second copy of the clear state machine and of the level counter, both compared.
- Plausibility of the library flags: a word may be read only when the level is not 0, and written only when the level is not the depth. A flag that contradicts the level for more than 3 cycles outside a clear is a fault. This finds a stuck flag, which today only stops the IP.

### CH-5 Duplicate AXI subordinate (level 2)

- A second `m_vlsit_sha_axi_sub` with the same inputs. All bus outputs, FIFO push and FIFO pop are compared in every cycle, data only while it is valid. The error record is not compared; it is diagnostic only.
- The compare is registered. A fault in the last output multiplexer can therefore let one wrong word pass as OKAY; the alarm follows 3 cycles after the fault. See decision D-1.

### CH-6 Fault logic, registers and specification

| Item | Change |
|---|---|
| Fault logic | Two more compares (CH-3, CH-5) in both copies, one more error input (CH-4) |
| `sha_ftst.sel` | 12 to 18 bits: 12 and 13 digest selection A and B, 14 and 15 AXI A and B, 16 input FIFO control, 17 output FIFO control |
| `sha_cap0` | New field `asil` in bits 27:26 (0, 1, 2), read only |
| `sha_cap0.rev` | Stays 1: only free bits are used, old software keeps working |
| `sha_cap1` | Reports the options that are really built, including the forced ones |
| Specification | HDS v0.5: parameter, DEC-049 to DEC-054, REQ-SEC-008 to REQ-SEC-012, TEST-032 to TEST-037, integration rules |

## 3. Files

| File | CH | Kind |
|---|---|---|
| `rtl/m_vlsit_sha_edc.sv` | 2 | **new**, combinational check bit generator |
| `rtl/m_vlsit_sha_ctx_fifo.sv` | 2, 4 | changed |
| `rtl/m_vlsit_sha_ctxmem.sv` | 2 | changed (gets a reset for the write count) |
| `rtl/m_vlsit_sha_fault.sv` | 3, 4, 5 | changed |
| `rtl/m_vlsit_sha_irq.sv` | 1 | changed |
| `rtl/m_vlsit_sha_top.sv` | all | changed |
| `rtl/filelist.f` | 2 | changed |
| `rtl/csr/*`, `spec/csr/*` | 6 | regenerated from the workbook description |
| `spec/VLSIT_SHA2_SHA3_HASH_HDS.md`, `README.md` | 6 | changed |
| `syn/run_syn.sh` | - | new configurations `asilb`, `asild` |
| `verification/env/legacy_*` | - | new suites and faults |

Not changed: both cores, Keccak, sequencer, padding, digest selection, AXI subordinate and DMA modules (the duplicates are second instances), and every library cell and FIFO of other repositories.

## 4. Effect

| Item | Effect |
|---|---|
| `PARA_ASIL_TARGET` = 0 | Same function and same cycles; CH-1 is the only logic change. The wider `sha_ftst` and the new capability field exist in every build |
| Throughput and latency | Unchanged at every level |
| Area (estimate of the analysis, against the as-built safe configuration) | Level 1: +13 000 gates, about +3.6 %. Level 2: +29 700 gates, about +8.2 % |
| Frequency | The slowest path today is inside the SHA-512 core (5.18 ns, FreePDK45) and is not touched. The digest read path gets the new check; synthesis has to confirm that it does not become the slowest |
| Clock and reset | One clock and one reset for all copies, no synchronizer inside, no latch |

## 5. Verification

| Test | Content |
|---|---|
| Unchanged behavior | All 62 suites with `PARA_ASIL_TARGET` = 0 |
| Function per level | The main, DMA, 16-context, masked and asynchronous register suites with level 1 and 2; bus widths 32, 64 and 128 |
| TEST-032 (CH-1) | `o_ack_srst` of the first sequencer forced to 1, then a fault: alarm and lock must come. The same test must fail on the RTL of today |
| TEST-033 (CH-2) | 1, 2 and 3 flips in FIFO and context memory; pointer moved, word lost, word repeated; context write lost |
| TEST-034 (CH-3) | Wrong offset and wrong byte in one digest selection: no wrong word read as OKAY |
| TEST-035 (CH-4) | Stuck full, stuck empty, wrong level, clear state machine stopped |
| TEST-036 (CH-5) | Faults in state, beat counter, held word and outputs of one subordinate: alarm within 3 cycles after the first difference |
| TEST-037 | Each of the 18 self-test bits raises a fault; none of them set raises none |
| Mutants | One switched-off checker for each new check; each must be caught by its own self-test |
| Static | Lint in every changed parameter branch, rule checker, clock crossing check, illegal parameter values |
| Synthesis | Levels 1 and 2 on FreePDK45; netlist check that all copies are kept |
| Safety | New RTL scan, measured or updated sizes, both analyses calculated again. The result is reported even if a target is missed |

## 6. Not in this plan

- Second register copy (REC-04) and watchdog (REC-06): not needed to pass with the conditions of section 1.
- DMA padding flag (REC-09) and a self-test of every compared bit (REC-08): remain open recommendations.
- A fault injection campaign that measures the coverage. The coverage values stay assumptions until it is done.

## 7. Decisions

| ID | Question | Proposal | Alternative |
|---|---|---|---|
| D-1 | CH-5: may one wrong word pass before the alarm? | Yes, with a new integration rule: software uses the digest only after it has read `sha_irq_raw.flt` = 0 after the last beat. No extra cycle, no slower bus path | A register stage on the read channel blocks the word itself: one more cycle for each read burst and one more change in the bus timing |
| D-2 | Must a level override the single fault parameters? | Yes, the level forces them | An illegal combination stops elaboration, so the integrator sets every parameter |
| D-3 | CH-2: depth limit of 64 with a 32-bit bus | Accept, elaboration stops above it | A separate count field in the FIFO: no limit, up to 4 more bits for each word |

## 8. Order of work after the approval

1. Specification v0.5 and register description, then the generated register block.
2. CH-1 with its failing test first.
3. CH-2, then the level 1 suites.
4. CH-3, CH-4, CH-5, then the level 2 suites.
5. Complete regression, mutants, lint, crossings, synthesis.
6. New safety analysis and report. Commit only when it is asked for.

## 9. Result of the implementation

| Item | Planned | Result |
|---|---|---|
| Decisions D-1, D-2, D-3 | Proposals | Accepted: DEC-053, DEC-054, DEC-050 of the specification |
| CH-4, flags of the FIFO | Fault after a contradiction of more than 3 cycles | **Different from the plan:** the flags are predicted exactly and compared in every cycle (DEC-052). It finds more and needs no counter |
| Regression | All suites | 85 of 85 pass: 62 at level 0 and 23 safety level suites. The first run failed two checks in 12 suites, because the old test vectors expected 0 in the new field `sha_cap0.asil`. The testbench was corrected and these suites were run again; the RTL was not changed for it |
| Mutants | Each caught | 14 of 14 caught. Three were first written wrongly (one was not applied, two reported every word as an error) and were corrected and run again |
| Area, FreePDK45, pre-layout | About +3.6 % and +8.2 % | +3.0 % (0.616 mm2) and +4.3 % (0.624 mm2) against 0.598 mm2. The reference also contains the recompute, which the levels do not force |
| Frequency, same condition | Not lower | 189 and 192 MHz against 193 MHz |
| ASIL B, level 1 (estimate) | SPFM 95.9 / 98.5 %, LFM 95.5 % | SPFM 97.4 / 98.9 %, LFM 95.7 %, PMHF 0.13 FIT: pass, also for the IP alone |
| ASIL D, level 2 (estimate) | SPFM 99.2 / 99.3 %, LFM 95.5 % | SPFM 99.2 / 99.2 %, LFM 95.7 %, PMHF 0.09 FIT: pass; the IP alone fails and needs SM-11 to SM-14 from the system |

Added on 2026-12-27: the analysis of all twelve algorithms with 1 and with 16 contexts, in `all_algorithms/`. It found REC-10, a missing context check of the DMA padding flag, which was fixed on the same day (DEC-055).

Repeated on 2026-12-31 for RTL v0.8, with published failure rates and block sizes from synthesis (**estimate**, recompute not used). The results are those of RTL v0.7 within 0.2 points. Correction: up to that version the table named the first build of each level "2 contexts, SHA-256 and SHA3-256"; the analysed build has one context and the SHA-2 algorithms. It replaces the results of the two ASIL rows above:

| Build | SPFM permanent / transient | LFM | PMHF | Result | IP alone, without SM-11 to SM-14 |
|---|---|---|---|---|---|
| ASIL B, 1 context, SHA-2 algorithms | 98.3 % / 99.1 % | 96.4 % | 0.462 of 10 FIT | pass | pass |
| ASIL B, 1 context, all algorithms | 98.3 % / 99.1 % | 95.1 % | 0.529 of 10 FIT | pass | pass |
| ASIL B, 16 contexts, all algorithms | 98.8 % / 99.1 % | 97.3 % | 3.14 of 10 FIT | pass | pass |
| ASIL D, 1 context, SHA-2 algorithms | 99.3 % / 99.6 % | 96.3 % | 0.191 of 1 FIT | pass | fail |
| ASIL D, 1 context, all algorithms | 99.4 % / 99.6 % | 95.0 % | 0.233 of 1 FIT | pass | fail |
| ASIL D, 16 contexts, all algorithms | 99.2 % / 99.8 % | 97.3 % | 0.564 of 1 FIT | pass | fail |

At level 2 the error detecting code counts with 99.9 % for upsets of stored bits, under the layout rule of specification 17.3 (DEC-062). With 99 % the 16-context build fails (PMHF 2.79 FIT); the two others still pass. If every compare and code reaches only 90 %, all level 2 builds and the 16-context build of level 1 fail. In the analysis of 2026-12-27 the 16-context build of level 1 missed SG-02 for the IP alone (SPFM permanent 89.9 %, limit 90 %) and the documents did not say so; with the new sizes and rates it is 94.4 %.

Not done: an analysis of masking, a fault injection campaign, foundry failure rates, layout timing, a commercial clock crossing tool.
