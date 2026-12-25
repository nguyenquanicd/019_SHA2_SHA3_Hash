# Specification review of 019_SHA2_SHA3_Hash - 2026-12-23

## 1. Summary

**EN.** The specification is detailed and traceable: all 30 requirements have a module and a test, and the algorithms, padding and port table are complete. It is weak where two events meet. Six gaps can turn into RTL bugs, and four of them already did. Two of the four example configurations are illegal as written, and the SHAKE software flow fails on its second message. Verdict: **Conditional**. Close PB-01, PB-02, PB-06 and F-01 before the RTL is changed.

**VI.** Đặc tả chi tiết và truy vết tốt: cả 30 yêu cầu đều có module và test, phần thuật toán, padding và bảng port đầy đủ. Điểm yếu nằm ở các tình huống hai sự kiện xảy ra cùng lúc. Có sáu lỗ hổng có thể thành bug RTL, trong đó bốn cái đã thành bug. Hai trong bốn cấu hình mẫu không hợp lệ theo chính đặc tả, và luồng phần mềm SHAKE lỗi ở message thứ hai. Kết luận: **Conditional**. Cần chốt PB-01, PB-02, PB-06 và F-01 trước khi sửa RTL.

| Item | Value |
|---|---|
| Design | `019_SHA2_SHA3_Hash` |
| Review | Specification review |
| Date | 2026-12-23 |
| Document | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md`, commit 28d9ed3 |
| Review items | 12 |
| Items with issues | 11 |
| Potential bugs | 6 |
| Findings | 9 |
| Critical | 0 |
| High | 1 |
| Medium | 5 |
| Low | 3 |
| Waivable | 0 |
| Fixable | 9 |
| Engineer confirmed | 0 |
| Pending confirmation | 15 |

The severity rows count the findings (F) only. Potential bugs by severity: High 3, Medium 3.

## 2. Review items

| Item | Title | Result | Related |
|---|---|---|---|
| RI-01 | Purpose, use cases and features | issue | F-01 |
| RI-02 | Algorithms and padding | pass | none |
| RI-03 | Context life cycle and commands | issue | PB-01, PB-02, PB-06 |
| RI-04 | AXI4 windows | issue | PB-03, F-03, F-05 |
| RI-05 | DMA handshake | issue | PB-04 |
| RI-06 | Registers, software flow and interrupts | issue | PB-02, PB-05, F-04 |
| RI-07 | Errors and faults | issue | PB-06, F-03 |
| RI-08 | Zeroization and masking | issue | F-02 |
| RI-09 | Clock, reset and constraints | issue | F-06 |
| RI-10 | Parameters | issue | F-01 |
| RI-11 | Performance | issue | F-07 |
| RI-12 | Verification plan and traceability | issue | F-08, F-09 |

### RI-01 Purpose, use cases and features

- Scope: Sections 1 and 4
- Behaviour: The text names two products, a boot ROM and a storage controller, with message sizes, time limits and context counts. Each feature points to a requirement and to a parameter that builds it. What each configuration contains is stated twice, in sections 4 and 8, and the two disagree on the bus width.
- Expected: One consistent definition per configuration
- Result: `issue`
- Related: F-01

### RI-02 Algorithms and padding

- Scope: REQ-FUNC-001 to REQ-FUNC-005, sections 5 and 9
- Behaviour: The specification takes the round functions from FIPS 180-4 and FIPS 202, fixes the byte lanes, the padding bytes, the domain suffixes and the position of the length field, and covers the empty message and the case that needs a second block. Digest byte order is given for each word size.
- Expected: FIPS 180-4 and FIPS 202
- Result: `pass`
- Related: none

### RI-03 Context life cycle and commands

- Scope: REQ-FUNC-006 to REQ-FUNC-009, section 10
- Behaviour: A context goes FREE, ABSORBING, FINALIZING, DIGEST_READY and back, with SQUEEZING for SHAKE. Commands have a fixed priority and a refused command raises cfg. The table does not define init during the zero sweep, the fault state, or a way back for SHAKE other than abort.
- Expected: Every state has entry, exit and simultaneous-event rules
- Result: `issue`
- Related: PB-01, PB-02, PB-06

### RI-04 AXI4 windows

- Scope: REQ-IF-001, REQ-IF-002, section 6.3
- Behaviour: Bursts go to a FIFO port, so the offset is ignored. Illegal type, size, strobe or direction gives SLVERR and an error record. A full input FIFO uses backpressure. An empty digest FIFO returns zeros with OKAY, and FIXED bursts are listed beyond 16 beats.
- Expected: AXI4 profile without silent wrong data
- Result: `issue`
- Related: PB-03, F-03, F-05

### RI-05 DMA handshake

- Scope: REQ-IF-004, section 6.3
- Behaviour: A 4-phase request and acknowledge protects one burst. The output side has a timer and a valid-word count for a short digest. Withdrawal is defined for abort, final and soft reset. The input side has no rule for the last short burst or for the words that never arrive.
- Expected: Complete accounting from first to last burst
- Result: `issue`
- Related: PB-04

### RI-06 Registers, software flow and interrupts

- Scope: REQ-IF-003, REQ-REG-001, REQ-INT-001, section 11
- Behaviour: The CSR workbook is generated, with reset values, access types and a flow of 14 steps. Events are sticky and cleared by writing 1. The collision rule is written per field although one field carries 16 events. The SHAKE branch of the flow lacks the abort, and option bits have two meanings.
- Expected: A driver written from section 11 works
- Result: `issue`
- Related: PB-02, PB-05, F-04

### RI-07 Errors and faults

- Scope: REQ-ERR-001, REQ-SEC-002, section 12
- Behaviour: Nine error classes have detection, response, event and recovery, and faults win over the rest. The responses gate, lock, clear and alarm can be combined. The overflow class contradicts the backpressure rule, and the fault state of a context is defined only in a decision.
- Expected: One response per error
- Result: `issue`
- Related: PB-06, F-03

### RI-08 Zeroization and masking

- Scope: REQ-SEC-001, REQ-SEC-003, section 18
- Behaviour: State and cores are cleared after the last digest read, abort or clear within three cycles, and the soft reset uses a sweep. The masked core uses two shares and a seeded generator without automatic reseed. The claims about FIFO contents differ between sections.
- Expected: Security claims equal to the design
- Result: `issue`
- Related: F-02

### RI-09 Clock, reset and constraints

- Scope: REQ-CLK-001, REQ-RESET-001, REQ-PD-001, sections 7 and 17
- Behaviour: Two domains with a generated crossing in the register block, asynchronous assertion and synchronous release of the resets. The timing chapter gives clocks, I/O budgets and two exceptions, but no file, and the bundled data of the crossing has no constraint.
- Expected: Constraints that can be run
- Result: `issue`
- Related: F-06

### RI-10 Parameters

- Scope: REQ-FUNC-002, REQ-PARAM-001, section 8
- Behaviour: Each parameter has a default, a range and dependencies, and every illegal combination stops elaboration with a named module. The rules themselves are complete. Two of the four example configurations break them.
- Expected: Legal examples
- Result: `issue`
- Related: F-01

### RI-11 Performance

- Scope: REQ-PERF-001 to REQ-PERF-003, section 13
- Behaviour: Cycles per block follow from rounds, unroll factor and bus words, and the document computes the boot time from them. I recomputed the main case: 65537 blocks of 34 cycles are 2,228,258 cycles, 4.46 ms at 500 MHz. The clock itself has no evidence.
- Expected: Target backed by timing data
- Result: `issue`
- Related: F-07

### RI-12 Verification plan and traceability

- Scope: REQ-VER-001, REQ-RTL-001, REQ-DFT-001, sections 15, 16 and 19
- Behaviour: All 30 requirements have a test and a module, and the test list includes directed, random, fault and statistical runs. No test is planned for the sequences behind PB-01, PB-04 and PB-05. DFT is a statement of intent. Several file references are stale and decisions are open.
- Expected: Plan that covers simultaneous events
- Result: `issue`
- Related: F-08, F-09

## 3. Potential bugs

Each one is a gap or contradiction in the text that allows a wrong implementation.

### PB-01 No rule for a new message during the soft-reset sweep

*VI: Không có quy tắc cho message mới trong lúc sweep của soft reset*

- Location: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1063`
- Trigger: Software gives soft reset and then init, or both bits in one `sha_cmd` write, on an instance with `PARA_ZERO` = 1.
- Behaviour: DEC-038 zeroes one context per cycle and DEC-023 executes the pending init in the next cycle. Nothing says whether init is held, refused or allowed while the sweep is still running.
- Expected: The specification states that init is not accepted for a context until the sweep has passed it, and what software sees.
- Impact: The RTL took the unsafe reading: the sweep erases the initial value and the SHA-2 digest is wrong (PB-01 of the implementation review).
- Severity: `High`
- Confidence: `FACT`
- Confirm: Question to the designer: is init during the sweep held or refused? Then a directed test with both bits in one write.
- Verdict: `fix`
- Fix: Add to DEC-038 and section 10.1: init stays pending while the sweep runs, and `sha_sts.idle` is 0 during it.
- Why: The order of the two writes to the state memory is then defined for every context count.

### PB-02 The SHAKE software flow cannot start a second message

*VI: Luồng phần mềm SHAKE không bắt đầu được message thứ hai*

- Location: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:468`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:621`
- Trigger: Software follows the flow of section 11.2 for SHAKE: S10, S11, S12, S14, then S06 init on the same context.
- Behaviour: Section 10.1 lets SQUEEZING end only by abort or soft reset. The flow has no abort on this path, so init meets a busy context and is rejected with the cfg event (ERR-004).
- Expected: The normal flow contains the step that returns a SHAKE context to FREE.
- Impact: Every driver written from the flow chart fails on its second SHAKE message in a context.
- Severity: `High`
- Confidence: `FACT`
- Confirm: Follow the flow literally in simulation with two SHAKE256 messages in one context and check the cfg event.
- Verdict: `fix`
- Fix: Add a mandatory abort step for SHAKE between S11 and S12 in the figure and in the table.
- Why: The context reaches FREE by the only exit that section 10.1 allows.

### PB-03 A digest read too early looks like a valid digest of zeros

*VI: Đọc digest quá sớm nhận về toàn 0 mà giống dữ liệu hợp lệ*

- Location: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:326`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:760`
- Trigger: Software or a DMA reads the digest window before the words are in the FIFO, for example right after `cdone`.
- Behaviour: Section 6.3 defines data 0 with OKAY and an underflow event. The digest-ready state is entered when the last block is done, while the words are pushed in later cycles, so the event does not guarantee that data are present.
- Expected: An early read is either held (RVALID low) or answered with SLVERR, and ready means that the digest is readable.
- Impact: A boot ROM or DMA that does not check the underflow bit takes zeros as the digest.
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: Decide the response of an early read; test a read issued in the cycle of `cdone` for a 32-bit window.
- Verdict: `fix`
- Fix: Hold RVALID low until a word is present in the ready states, or return SLVERR, and define `ready` as all digest words pushed.
- Why: The manager can then no longer mistake missing data for a digest.

### PB-04 End of message is not defined for the input DMA

*VI: Chưa định nghĩa điểm kết thúc message cho DMA đầu vào*

- Location: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:331`
- Trigger: A DMA message whose length is not a multiple of `sha_dmac.burst`.
- Behaviour: Section 6.3 describes only full bursts. It does not say how a short last burst is requested, what happens to the words that were promised but not sent, or whether the IP may request beyond the end of the message.
- Expected: Rules for the last burst and for the request accounting between two messages.
- Impact: The RTL keeps the missing words as promised forever and stops requesting after a few messages (PB-06 of the implementation review).
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: Question to the designer; then a test with several messages of burst + 1 words and no abort.
- Verdict: `fix`
- Fix: State that `final` ends the promise of the message and that a request beyond the end is withdrawn at `final`.
- Why: The accounting starts from zero for each message.

### PB-05 Clear and event collision is defined per field, not per bit

*VI: Va chạm giữa clear và event được định nghĩa theo field, không theo bit*

- Location: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:646`
- Trigger: Software clears one bit of `sha_irq_raw.cdone` while another context finishes in the same cycle.
- Behaviour: Section 11.3 says that a hardware load to a w1c field wins over a software clear. `cdone` is a field of 16 independent events, so the rule drops the clear of the other bits.
- Expected: The rule applies to each event bit on its own.
- Impact: A stale done bit leads the handler to a context that is already reused.
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: Review the rule with the CSR generator owner; test a clear of bit 0 with a set of bit 1 in one cycle.
- Verdict: `fix`
- Fix: Write the rule per bit and make `cdone` 16 one-bit fields, or add a bitwise set access type.
- Why: A set then hides only a clear of the same event.

### PB-06 Fault state has no rule for blocks already in the pipeline

*VI: Trạng thái fault thiếu quy tắc cho block đã nằm trong pipeline*

- Location: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1058`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:469`
- Trigger: A compare mismatch while the next block of the same context is already prefetched.
- Behaviour: DEC-033 says that the faulty block is not stored and the state becomes 0xF. The state table of section 10.1 lists LOCKED but not 0xF with its exits, and no text says that the prefetched block is dropped.
- Expected: 0xF is a defined state with one exit (soft reset), and all further work of the context is discarded.
- Impact: The RTL lets the next block run and can end in DIGEST_READY with a wrong digest (PB-02 of the implementation review).
- Severity: `High`
- Confidence: `FACT`
- Confirm: Question to the designer; fault injection in the second-to-last block with the clear response off.
- Verdict: `fix`
- Fix: Add a FAULT row to the state table and the drop rule to DEC-033.
- Why: Every path out of the fault state is then listed and can be tested.

## 4. Findings

**Findings register.** The engineer replaces `Pending` with `Update specification`, `Fix RTL`, `Waive` or `Need more info` and fills the last three columns.

| ID | Severity | Title | Evidence | Proposed verdict | Engineer Confirmation | Engineer | Date | Resolution |
|---|---|---|---|---|---|---|---|---|
| F-01 | High | Two configurations are specified with an illegal data width | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:435`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:436`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:180`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:181` | fix | Pending |  |  |  |
| F-02 | Medium | Zeroization promises FIFO contents that the design keeps | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:980`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:99`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:893`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:877`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1046` | fix | Pending |  |  |  |
| F-03 | Medium | Overflow is described both as backpressure and as a drop | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:323`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:759` | fix | Pending |  |  |  |
| F-04 | Medium | Disabled options have two different definitions | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:183`, `spec/csr/gen_sha_csr_json.py:91` | fix | Pending |  |  |  |
| F-05 | Low | FIXED bursts are allowed beyond the AXI4 limit | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:322`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:325` | fix | Pending |  |  |  |
| F-06 | Medium | Constraints are described but not delivered | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:928`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:952`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1082` | fix | Pending |  |  |  |
| F-07 | Medium | The boot time target has no timing basis | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:797`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:800` | fix | Pending |  |  |  |
| F-08 | Low | References to files that do not exist | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:128`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:489` | fix | Pending |  |  |  |
| F-09 | Low | Author decisions are still waiting for confirmation | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1044`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1046`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1063`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1069` | fix | Pending |  |  |  |
| PB-01 | High | No rule for a new message during the soft-reset sweep | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1063` | fix | Pending |  |  |  |
| PB-02 | High | The SHAKE software flow cannot start a second message | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:468`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:621` | fix | Pending |  |  |  |
| PB-03 | Medium | A digest read too early looks like a valid digest of zeros | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:326`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:760` | fix | Pending |  |  |  |
| PB-04 | Medium | End of message is not defined for the input DMA | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:331` | fix | Pending |  |  |  |
| PB-05 | Medium | Clear and event collision is defined per field, not per bit | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:646` | fix | Pending |  |  |  |
| PB-06 | High | Fault state has no rule for blocks already in the pipeline | `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1058`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:469` | fix | Pending |  |  |  |

### F-01 Two configurations are specified with an illegal data width

*VI: Hai cấu hình được khai báo với độ rộng dữ liệu không hợp lệ*

- Evidence: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:435`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:436`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:180`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:181`
- Severity: `High`
- Assessment: The parameter table gives CFG-STOR and CFG-FULL `PARA_AXI_DW` = 128. Sections 4 and DEC-019 say 64 bits, and the rules of section 8 forbid 128 with SHA3-256 or SHAKE, so both configurations stop elaboration as written.
- Verdict: `fix`
- Fix: Set `PARA_AXI_DW` = 64 in both rows.
- Why: It then agrees with DEC-019 and with the width rule of section 8.

### F-02 Zeroization promises FIFO contents that the design keeps

*VI: Zeroization hứa xóa FIFO nhưng thiết kế giữ lại nội dung*

- Evidence: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:980`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:99`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:893`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:877`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1046`
- Severity: `Medium`
- Assessment: Section 18, FEAT-011, SVA-005 and TEST-019 say that the FIFOs are zero after 3 cycles. REQ-SEC-001 and DEC-021 say that only the pointers are reset and the memory keeps the message words. An evaluator would rely on the stronger text.
- Verdict: `fix`
- Fix: State the residual FIFO data in section 18 as a known limit, or overwrite the memories; list the assembly buffers too.
- Why: The security claim then equals what is built.

### F-03 Overflow is described both as backpressure and as a drop

*VI: Overflow vừa được mô tả là backpressure vừa là mất dữ liệu*

- Evidence: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:323`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:759`
- Severity: `Medium`
- Assessment: Section 6.3 holds `wready` low on a full FIFO and drops nothing. ERR-001 and the texts of the CSR source say that a write to a full window is dropped and counted. The RTL applies backpressure.
- Verdict: `fix`
- Fix: Remove the full case from ERR-001 and from the `ovf` texts in `gen_sha_csr_json.py`.
- Why: A driver writer no longer adds recovery code for an event that cannot happen.

### F-04 Disabled options have two different definitions

*VI: Tùy chọn không được build có hai định nghĩa khác nhau*

- Evidence: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:183`, `spec/csr/gen_sha_csr_json.py:91`
- Severity: `Medium`
- Assessment: Section 4 says that writing a disabled option sets the configuration error event. The CSR source says that the mask, DMA and zeroing bits are ignored when not built. The RTL ignores them, so firmware may assume masking that does not exist.
- Verdict: `fix`
- Fix: Keep the rule of section 4, change the CSR texts and implement the event.
- Why: The unsafe case becomes visible to software.

### F-05 FIXED bursts are allowed beyond the AXI4 limit

*VI: Cho phép FIXED burst vượt giới hạn AXI4*

- Evidence: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:322`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:325`
- Severity: `Low`
- Assessment: The table allows INCR and FIXED with `awlen` up to 255. AXI4 A3.4.1 limits FIXED bursts to 16 beats, so the longer ones can never reach the IP legally.
- Verdict: `fix`
- Fix: Write: INCR up to 256 beats, FIXED up to 16 beats.
- Why: The profile then follows the standard, and tests do not drive illegal traffic.

### F-06 Constraints are described but not delivered

*VI: Ràng buộc timing được mô tả nhưng chưa có file*

- Evidence: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:928`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:952`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1082`
- Severity: `Medium`
- Assessment: Section 17 names `sha_top.sdc` as the constraint source, but the file is not in the repository. The bundled-data crossing of the register block is left to TBD-004, while EXC-001 cuts all paths between the clocks, which also removes any limit on the data skew of that bundle.
- Verdict: `fix`
- Fix: Deliver the SDC and give the bundled data a max-delay or data-check constraint instead of a full asynchronous cut.
- Why: The stable-data assumption of the handshake is then checked by timing analysis.

### F-07 The boot time target has no timing basis

*VI: Mục tiêu thời gian boot chưa có cơ sở timing*

- Evidence: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:797`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:800`
- Severity: `Medium`
- Assessment: 5 ms for 4 MiB needs at least 446 MHz with two SHA-2 rounds per cycle. The library, corner and frequency are open (TBD-005), and the margin at 500 MHz is 11 %. INFERENCE: the double round is the likely critical path.
- Verdict: `fix`
- Fix: Choose a library and synthesize the SHA-256 core with unroll 2 before the target is called hard.
- Why: The result either confirms the unroll factor or changes it while it is still cheap.

### F-08 References to files that do not exist

*VI: Tham chiếu tới file không tồn tại*

- Evidence: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:128`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:489`
- Severity: `Low`
- Assessment: The text cites `verification/waveforms_sim`, `verification/scripts` and a rule file under another user folder. The configuration table also names in_fifo and out_fifo blocks that are now one module.
- Verdict: `fix`
- Fix: Update the paths and block names to the present repository.
- Why: The reader can then follow each reference.

### F-09 Author decisions are still waiting for confirmation

*VI: Các quyết định của tác giả còn chờ xác nhận*

- Evidence: `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1044`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1046`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1063`, `spec/VLSIT_SHA2_SHA3_HASH_HDS.md:1069`
- Severity: `Low`
- Assessment: Several decisions and assumptions, among them DEC-019, DEC-021, DEC-026, DEC-038 and ASM-005, still end with confirm. Some of them define security behaviour.
- Verdict: `fix`
- Fix: Walk through the list with the designer and record a name and date for each.
- Why: The contract is then fixed before the RTL is changed again.

## 5. Actions

| Action | Owner | Blocks sign-off |
|---|---|---|
| Define init during the sweep, the fault state and the end of a DMA message (PB-01, PB-06, PB-04) | Specification | Yes |
| Correct the SHAKE flow and the two configurations (PB-02, F-01) | Specification | Yes |
| Decide the answer to an early digest read (PB-03) | Specification, RTL | Yes |
| Align the zeroization, overflow and disabled-option texts (F-02, F-03, F-04) | Specification | Yes |
| Deliver the SDC and a first synthesis result (F-06, F-07) | Implementation | Yes |

### Audit of the review

| Sampled finding | Judgement | Basis |
|---|---|---|
| F-02 | tp | Lines 980 and 1046 read again: they contradict each other |
| F-06 | tp | Lines 928 and 952 read again; no `.sdc` file is tracked |

Sample of 2 of 15 findings drawn by the gate script: no false positive. False negatives were not measured.

## 6. Limits

- No market comparison was made: no web search or vendor datasheet was used, so the market position is not judged.
- The review list was taken from the features of the document and was not confirmed with the user beforehand.
- The CSR workbook was read through its generator source, not in Excel, and the figures were not checked one by one.
- Area, power, timing and DFT have no data to judge.

## 7. Changes made after the review

*VI: Các thay đổi sau review.*

The user asked on 2026-12-24 to fix the points of this review. Sections 1 to 6 describe specification v0.1; this section describes v0.2, and v0.3 where it says so. The register in section 4 stays with the engineer.

| ID | Change | Place |
|---|---|---|
| PB-01 | `init` during the zeroing sweep is described, and that `sha_sts.idle` does not show the sweep. | 10.1 |
| PB-02 | Abort is a mandatory last step of every SHAKE message (S15). | 10.1, 11.2 |
| PB-03 | Decided by the user on 2026-12-24: a beat that reads an empty digest window gets SLVERR and zero; the done event and `ready` wait until the digest words can be read (DEC-043). RTL, register texts, checkers and tests were changed with it. The zero padding of a short DMA burst stays OKAY. | 5.3, 6.3, 6.4, 10, 11.2, 12, 20 |
| PB-04 | Rules for a short last DMA burst, for the withdrawal of a request and for the accounting between messages. | 6.3 |
| PB-05 | The collision rule holds for each bit; the delay of DEC-042 is described. | 11.3 |
| PB-06 | The fault state 0xF is a row of the state table with its exits. | 10.1 |
| F-01 | CFG-STOR and CFG-FULL use a 64-bit window. | 8 |
| F-02 | The text says that FIFO storage is not overwritten, what an attacker can reach, and how software removes the words. The behavior was unchanged in v0.2. In v0.3 the used FIFO entries are overwritten with zero when `PARA_ZERO` = 1 (DEC-021, changed by the designer on 2026-12-25). | 5.3, 15, 18 |
| F-03 | A full input FIFO is backpressure and no error, in every section. | 12 |
| F-04 | The register texts of the command bits and of the lock agree with the RTL; the register block was generated again. | `spec/csr`, `rtl/csr` |
| F-05 | FIXED bursts are limited to 16 beats. | 6.3 |
| F-06 | `sdc/sha_top.sdc` is delivered. The bundled data has a max-delay bound instead of an asynchronous clock group. | 7.2, 17.1 |
| F-07 | CFG-BOOT was synthesized with a free 45 nm library. The estimate is 217 MHz, below the 446 MHz needed, so the boot target has no support yet; the target library is still open (TBD-005) | 13, 14.3 |
| F-08 | Paths and block names follow the repository. | 2, 8, 10.3, 14, 15 |
| F-09 | On 2026-12-25 the designer accepted every proposal of `open_decisions_2026-12-24.md`; v0.3 records it and adds an integration checklist. Still open: ASM-003 and TBD-005, because the library, the corner and the clock were not given. | 17.3, 20 |

New assumption: ASM-015, a one-sided reset only while no APB transfer is open. It came from the reset-crossing review; the designer confirmed it on 2026-12-25.
