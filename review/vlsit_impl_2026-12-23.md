# Implementation review of 019_SHA2_SHA3_Hash (m_vlsit_sha_top) - 2026-12-23

## 1. Summary

**EN.** The hash algorithms, padding, register block and port list agree with the specification. The control logic around them does not yet: 3 of the 17 potential bugs are High. A message started right after a soft reset can lose its initial value, a detected fault can be overwritten by the next block, and the input DMA stops after a few messages of uneven length. I found the bugs by reading the RTL. Seven of them, including all three High ones, are now confirmed by directed simulation with passing control cases (PB-01, PB-02, PB-03, PB-05, PB-06, PB-10, PB-16); the other ten are not simulated. Regression: 47 existing suites run in a private copy, 47 passed, 0 failed. Verdict: **Not ready** (weighted score 2.32 of 5, `scorecard.md`; the unassessed market area counts as 0, and without it the score is 2.44 with the same verdict). Fix PB-01, PB-02 and PB-06 before integration.

**VI.** Thuật toán băm, padding, khối thanh ghi và danh sách port khớp đặc tả. Phần logic điều khiển thì chưa: 3 trong 17 bug tiềm tàng ở mức High. Message bắt đầu ngay sau soft reset có thể mất giá trị khởi tạo, fault đã phát hiện có thể bị block kế tiếp ghi đè, và DMA đầu vào dừng sau vài message có độ dài lẻ. Các lỗi tìm được khi đọc RTL. Bảy lỗi, gồm cả ba lỗi High, đã được xác nhận bằng mô phỏng có test đối chứng (PB-01, PB-02, PB-03, PB-05, PB-06, PB-10, PB-16); mười lỗi còn lại chưa mô phỏng. Regression: đã chạy 47 bộ test có sẵn trong bản sao riêng, 47 pass, 0 fail. Kết luận: **Not ready** (điểm 2.32 trên 5). Cần sửa PB-01, PB-02 và PB-06 trước khi tích hợp.

| Item | Value |
|---|---|
| Design | `019_SHA2_SHA3_Hash (m_vlsit_sha_top)` |
| Review | Implementation review |
| Date | 2026-12-23 |
| Revision | commit 28d9ed3; the review changed no file, the fixes made afterwards are in section 7 |
| Review items | 17 |
| Items with issues | 13 |
| Potential bugs | 17 |
| Findings | 6 |
| Critical | 0 |
| High | 1 |
| Medium | 3 |
| Low | 2 |
| Waivable | 0 |
| Fixable | 6 |
| Engineer confirmed | 0 |
| Pending confirmation | 23 |

The severity rows count the findings (F) only. Potential bugs by severity: High 3, Medium 9, Low 5.

## 2. Review items

| Item | Title | Result | Related |
|---|---|---|---|
| RI-01 | SHA-2 compression cores | pass | none |
| RI-02 | Keccak core | pass | none |
| RI-03 | Masked Keccak and random source | issue | PB-17 |
| RI-04 | Padding and message length | issue | PB-11, PB-14 |
| RI-05 | Commands and context state machine | issue | PB-01, PB-16 |
| RI-06 | AXI4 write window | issue | PB-05, PB-15 |
| RI-07 | AXI4 read window | issue | PB-03, PB-04 |
| RI-08 | Digest pusher and context FIFOs | issue | PB-16 |
| RI-09 | DMA handshake | issue | PB-06, PB-07, PB-08, PB-09 |
| RI-10 | Interrupts and error record | issue | PB-10, PB-11 |
| RI-11 | Fault detection and responses | issue | PB-02, PB-04, PB-05 |
| RI-12 | Zeroization | issue | PB-01, PB-13 |
| RI-13 | Register block and APB crossing | pass | none |
| RI-14 | Clock and reset | issue | F-01, F-03 |
| RI-15 | Parameters and elaboration checks | issue | PB-12, F-01 |
| RI-16 | Performance | not-assessable | F-03 |
| RI-17 | Coding rules, DFT and evidence | issue | F-02, F-03, F-04, F-05, F-06 |

### RI-01 SHA-2 compression cores

- Scope: REQ-FUNC-001, REQ-FUNC-003, sections 5 and 9
- RTL: `m_vlsit_sha_core256.sv:242`
- Behaviour: Start loads the block and the chaining value, then each cycle runs UNR rounds and shifts the message schedule. The last cycle adds the working variables to the chaining value and raises done. A clear zeroes the registers and stops the core at once. Constants, rotations and the final addition were read against FIPS 180-4 for both word sizes; core512 has the same structure at line 259.
- Expected: FIPS 180-4 section 6 result for all six SHA-2 types
- Result: `pass`
- Related: none

### RI-02 Keccak core

- Scope: REQ-FUNC-001, REQ-FUNC-007
- RTL: `m_vlsit_sha_keccak.sv:207`
- Behaviour: Start XORs the padded rate block into the stored state. Each cycle applies UNR full rounds (theta, rho, pi, chi, iota) with the round constant taken from the counter, and done rises after 24 rounds. A permutation item for SHAKE uses a zero block, so the state is only permuted. A clear returns the state to zero.
- Expected: FIPS 202 section 3 permutation
- Result: `pass`
- Related: none

### RI-03 Masked Keccak and random source

- Scope: REQ-SEC-003, REQ-IF-005
- RTL: `m_vlsit_sha_keccak_dom.sv:283`
- Behaviour: Linear steps run on each share alone; chi uses domain-oriented masking with a register stage for the refreshed cross terms, so a round takes two cycles. The source takes 256 seed bits, runs 24 warm-up rounds and then sets seeded. A masked block waits in BLOAD until then, and that wait holds the single slot for all contexts.
- Expected: DEC-036, DEC-037 and context independence of section 5.4
- Result: `issue`
- Related: PB-17

### RI-04 Padding and message length

- Scope: REQ-FUNC-004, REQ-FUNC-005, REQ-FUNC-009
- RTL: `m_vlsit_sha_pad.sv:104`
- Behaviour: The unit is combinational. It keeps the valid bytes, adds 0x80 or the SHA-3 or SHAKE suffix, and places the bit length in the last 8 or 16 bytes. When the length does not fit it asks for a second block. An empty message gives a pure padding block. The byte counter of the sequencer is corrected by the tail at final; the limit check runs before that correction and reports no kind.
- Expected: FIPS padding and the length event of ERR-008
- Result: `issue`
- Related: PB-11, PB-14

### RI-05 Commands and context state machine

- Scope: REQ-FUNC-006, REQ-FUNC-008
- RTL: `m_vlsit_sha_seq.sv:409`
- Behaviour: One command is served per cycle in the order srst, abort, clear, init, final, seed. A refused command is acknowledged and raises cfg. Clear has the last assignment in the context table, so it wins over a finishing block. Init tests FREE and busy but not the running zero sweep, which is the hole of PB-01. The self-free test relies on a registered empty flag, see PB-16.
- Expected: Section 10.1 and DEC-023
- Result: `issue`
- Related: PB-01, PB-16

### RI-06 AXI4 write window

- Scope: REQ-IF-001, REQ-IF-002, REQ-ERR-001
- RTL: `m_vlsit_sha_axi_sub.sv:203`
- Behaviour: AW is taken in IDLE and its legality is latched. Each beat is pushed when the burst is legal, the context absorbs and all strobes are 1; otherwise it is accepted and dropped and BRESP becomes SLVERR. A full FIFO holds wready low. The latch means that a lock raised later is not seen, and only the WRAP code is refused.
- Expected: Section 6.3 and DEC-034
- Result: `issue`
- Related: PB-05, PB-15

### RI-07 AXI4 read window

- Scope: REQ-IF-001, REQ-IF-002
- RTL: `m_vlsit_sha_axi_sub.sv:229`
- Behaviour: AR is taken in IDLE. In RDATA rvalid is always 1 and data come straight from the FIFO; an empty FIFO gives 0 with OKAY and an underflow event. RLAST follows the beat counter and RID is latched. The data path from the FIFO is not held during a wait, and the permission is not checked again after AR.
- Expected: AXI4 A3.2.1 and the gate rule of DEC-034
- Result: `issue`
- Related: PB-03, PB-04

### RI-08 Digest pusher and context FIFOs

- Scope: REQ-FUNC-001, REQ-FUNC-007
- RTL: `m_vlsit_sha_outp.sv:145`
- Behaviour: A round robin picks a context with the push flag and room in its FIFO, builds one word per cycle in the byte order of the standard and flags the last word. SHAKE requests a new permutation after each rate block. A clear resets the offset. The FIFO level and pointers were checked for wrap and simultaneous push and pop. The free of the context can pass the last push by one cycle.
- Expected: Whole digest delivered in order for each context
- Result: `issue`
- Related: PB-16

### RI-09 DMA handshake

- Scope: REQ-IF-004
- RTL: `m_vlsit_sha_dma.sv:102`
- Behaviour: Each channel goes IDLE, REQ, LOW. The input request needs room for the burst beyond the promised words, the output request needs a full burst or the timeout. The acknowledge adds to a promise counter and each word subtracts. Clear returns everything to zero, but nothing else does, so short bursts and unacknowledged requests outlive their message.
- Expected: Section 6.3 IF-003 and DEC-031
- Result: `issue`
- Related: PB-06, PB-07, PB-08, PB-09

### RI-10 Interrupts and error record

- Scope: REQ-INT-001, REQ-ERR-001
- RTL: `m_vlsit_sha_irq.sv:61`
- Behaviour: An event or a rising injection bit sets its raw bit through the hardware load of the CSR field; status is raw and enable, and the interrupt is the OR. Single-bit fields behave as specified. The 16-bit done field is loaded as a whole, so a clear of another bit in that cycle is lost.
- Expected: Section 11.3 behaviour applied per bit
- Result: `issue`
- Related: PB-10, PB-11

### RI-11 Fault detection and responses

- Scope: REQ-SEC-002
- RTL: `m_vlsit_sha_fault.sv:160`
- Behaviour: The duplicate and recompute compare is combinational in the done cycle, so a wrong result is not stored. The event is registered, and lock, gate, wipe and alarm follow one cycle later. Lock and gate stay until soft reset. The fault state in the context table is only protected against storing, not against the next prefetched block.
- Expected: DEC-033 to DEC-035
- Result: `issue`
- Related: PB-02, PB-04, PB-05

### RI-12 Zeroization

- Scope: REQ-SEC-001
- RTL: `m_vlsit_sha_seq.sv:465`
- Behaviour: Abort, clear and self-free write zero to the context through port B, the soft reset sweeps one context per cycle, and the cores are cleared at the end of a block. A finishing block loses against a zero write (line 708). The assembly buffer, the prefetch slot and the first-pass register have no clear.
- Expected: FEAT-011 and ASM-005
- Result: `issue`
- Related: PB-01, PB-13

### RI-13 Register block and APB crossing

- Scope: REQ-IF-003, REQ-REG-001
- RTL: `csr/m_vlsit_csr_sha.sv:554`
- Behaviour: A request toggles into the register domain through the synchronizer, the operation runs once, the acknowledge returns and PREADY pulses. Read data are captured before the acknowledge, so the bundle is stable. Decode, strobe and protection errors were read against section 11.4. The two multiple-driver messages of the structural check are false: the blocks sit in exclusive generate branches.
- Expected: Section 11.4
- Result: `pass`
- Related: none

### RI-14 Clock and reset

- Scope: REQ-CLK-001, REQ-RESET-001
- RTL: `m_vlsit_sha_top.sv:1`
- Behaviour: Each domain has a library reset synchronizer that asserts asynchronously and releases synchronously. Control flops use the asynchronous reset, data registers are resetless and guarded by valid flags. All functional logic is in the core domain. No CDC or RDC tool result exists for the asynchronous build.
- Expected: Section 7 with tool evidence
- Result: `issue`
- Related: F-01, F-03

### RI-15 Parameters and elaboration checks

- Scope: REQ-FUNC-002, REQ-PARAM-001
- RTL: `m_vlsit_sha_top.sv:433`
- Behaviour: All 54 ports and all parameter defaults equal the tables of the specification. Unused cores are removed by generate blocks with tied outputs. Illegal values instantiate a missing module whose name states the cause. Options that are legal but not built are not reported at run time.
- Expected: Sections 4 and 8
- Result: `issue`
- Related: PB-12, F-01

### RI-16 Performance

- Scope: REQ-PERF-001, REQ-PERF-002, REQ-PERF-003
- RTL: `m_vlsit_sha_seq.sv:669`
- Behaviour: The back end loads the next slot item in the cycle after done, so a block costs R/UNR plus 2 cycles while the front end assembles the next one. The cycle formula of section 13 follows from the code. The boot target needs 446 MHz, and no timing result exists, so the time in milliseconds cannot be judged.
- Expected: Section 13 with a timing report
- Result: `not-assessable`
- Related: F-03

### RI-17 Coding rules, DFT and evidence

- Scope: REQ-RTL-001, REQ-VER-001, REQ-DFT-001, REQ-PD-001
- RTL: `m_vlsit_sha_top.sv:17`
- Behaviour: The RTL has one module per file, no latch, no gated clock and one clock per process. Lint has no error. The structural top contains a few assigns for tied outputs. The regression passes where it was run, but its flow does not start from the repository and it avoids several failing sequences.
- Expected: Repeatable flow and complete evidence
- Result: `issue`
- Related: F-02, F-03, F-04, F-05, F-06

## 3. Potential bugs

FACT means that the listed code shows the behaviour; INFERENCE means that it also needs a timing coincidence that I reasoned out. Items with a Simulated line were confirmed by a directed test.

### PB-01 Soft-reset sweep erases the initial value of a new message

*VI: Sweep của soft reset xóa mất giá trị khởi tạo của message mới*

- Location: `m_vlsit_sha_seq.sv:482`
- Trigger: SHA-2 context k. Software writes `sha_cmd` with srst and init together, or gives srst and then init to context k before the zeroing sweep has reached k (up to 16 cycles with 16 contexts).
- Behaviour: The soft reset sets `reg_swp_act`. `w_do_init` (line 422) does not test it, and init wins write port B (line 484), so the initial hash value is written and the context goes to ABSORBING. The sweep then resumes and writes zero to the same context (line 500). No event is raised.
- Expected: Init is refused or held until the sweep has passed the context, so the digest is the FIPS 180-4 value.
- Impact: Wrong SHA-2 digest reported as good. SHA-3 is not affected because its initial state is zero. The same sweep runs after a wipe response.
- Severity: `High`
- Confidence: `FACT`
- Confirm: Directed test: srst and init in one `sha_cmd` write, then hash "abc" with SHA-256; repeat with 16 contexts, srst, then init of context 15 on the next APB write.
- Verdict: `fix`
- Simulated: Confirmed. SHA-256 of "abc" is wrong in all 4 words, with no cfg event, for srst and init in one write and for init of context 15 on the next APB write (16 contexts). Controls pass: init 40 cycles later, and SHA3-256 with the same single write.
- Fix: Add `~reg_swp_act` to the init acceptance and keep the command pending (no acknowledge) while the sweep runs.
- Why: The initial value can then only be written after the last zero write, so nothing overwrites it.

### PB-02 A detected fault can be overwritten and the digest released

*VI: Fault đã phát hiện có thể bị ghi đè và digest sai vẫn được xuất*

- Location: `m_vlsit_sha_seq.sv:687`
- Trigger: A compare mismatch on block n of a context while block n+1 of the same context, its last one, is already in the prefetch slot, with a response setting that does not clear the contexts (`sha_sec.resp` bit 2 = 0).
- Behaviour: The mismatch sets the state to 0xF (line 805) and drops the result. `w_be_alive` only tests for not FREE, so the prefetched block still runs, from the state before block n. Because it is the last block, line 777 changes 0xF to DIGEST_READY, `cdone` fires and the digest is pushed.
- Expected: DEC-033: the context stays in 0xF and no further block of it is stored or reported until the soft reset.
- Impact: A digest with one block missing is marked ready. It is readable over AXI when gate and lock are both off; with the default response the read is refused, but status and interrupt still report success.
- Severity: `High`
- Confidence: `FACT`
- Confirm: Fault injection in the second-to-last block of a multi-block message with `resp` = 0 and duplicate detection on; check that the state stays 0xF and `cdone` stays 0.
- Verdict: `fix`
- Simulated: Confirmed for `resp` = 0 and for the default 3. After a fault in block 1 of 2 the state reads 3 (DIGEST_READY), the done bit is set and 4 digest words are in the FIFO; with `resp` = 0 they can be read. Controls pass: a fault in the last block stays in 0xF, and no fault gives the right digest.
- Fix: Exclude state 0xF from `w_be_alive`, and drop the slot when its context is in 0xF.
- Why: A context in the fault state can then neither store a result nor leave that state except by a clear.

### PB-03 RDATA can change while RVALID waits for RREADY

*VI: RDATA có thể đổi khi RVALID đang chờ RREADY*

- Location: `m_vlsit_sha_axi_sub.sv:237`
- Trigger: A read burst reaches an empty digest FIFO with `rready` low, and a digest word arrives before `rready` rises.
- Behaviour: `o_axi_rvalid` is 1 for the whole RDATA state, also with an empty FIFO. `o_axi_rdata` is combinational from the empty flag: it shows 0 first and the digest word after the push, inside one waiting beat.
- Expected: AXI4 A3.2.1: once RVALID is high the read payload stays stable until RREADY.
- Impact: Protocol violation at the interconnect. A register slice that samples early can store 0 while the FIFO word is popped, so a digest word is lost.
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: Start a read before `final`, hold `rready` low, release it after the push; assertion AXI-22 of the testbench must fire.
- Verdict: `fix`
- Simulated: Confirmed. RDATA changed once while RVALID = 1 and RREADY = 0, and assertion AXI-22 fired. The control read after the digest is stable.
- Fix: Register the beat (data, response, pop decision) when it is first presented, or hold `rvalid` low while the FIFO is empty.
- Why: The payload is then fixed for the whole wait.

### PB-04 Gate and lock do not stop a read burst already accepted

*VI: Gate và lock không chặn read burst đã được nhận*

- Location: `m_vlsit_sha_axi_sub.sv:382`
- Trigger: A fault with the gate or lock response occurs while a digest read burst is in progress, for example a slow manager reading 8 beats.
- Behaviour: The permission is latched in `reg_r_kind` at the address handshake (line 382) and the beat decode uses only that flop (line 230). The remaining beats still return digest words with OKAY after `i_gate` rises.
- Expected: DEC-034: with gate active a read of the digest window returns SLVERR and data 0.
- Impact: Digest words leave the IP after the alarm condition. A manager that checks only its own burst response sees success.
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: Open an 8-beat read with a stalled `rready`, inject a fault in another context, release `rready`; expect SLVERR on every later beat.
- Verdict: `fix`
- Fix: Use `(reg_r_kind == 0) & ~i_gate & ~i_lock` in the beat decode, latched per beat together with PB-03.
- Why: The response then follows the gate at each new beat instead of at the address only.

### PB-05 A fault lock during a write burst blocks the AXI write channel

*VI: Lock giữa write burst làm treo kênh ghi AXI*

- Location: `m_vlsit_sha_axi_sub.sv:219`
- Trigger: A fault with the lock response, or `sha_ctrl.en` cleared, while a write burst longer than the free FIFO space is in progress.
- Behaviour: `reg_w_kind` stays legal because it was latched at AW. The front end stops taking words (`m_vlsit_sha_seq.sv` line 592), the FIFO fills and `wready` stays low without limit. Only a soft reset over APB releases it.
- Expected: Under lock the beats are accepted and dropped with SLVERR (DEC-034), so the bus never waits for software.
- Impact: The manager and the shared path hang. If the CPU reaches APB through the same stalled path, the system needs a hardware reset.
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: Force a fault in the middle of a 256-beat write with IN_DEPTH = 64 and check that WLAST is accepted and BRESP is SLVERR.
- Verdict: `fix`
- Simulated: Confirmed. 6000 cycles into the test the 256-beat burst is still open with `wready` = 0; it ends only after the soft reset. The control without a fault completes with OKAY.
- Fix: Include `i_lock` in the write beat decode so that beats are drained with SLVERR.
- Why: `wready` then no longer depends on FIFO space while the front end is stopped.

### PB-06 DMA promise counter leaks and the input request stops for good

*VI: Bộ đếm pend_in rò rỉ làm DMA input request dừng hẳn*

- Location: `m_vlsit_sha_dma.sv:172`
- Trigger: DMA input enabled, message length not a multiple of the burst, a controller that acknowledges the request for its short last burst, and several messages without abort or soft reset. Example: depth 64, burst 16, messages of 17 words.
- Behaviour: Each acknowledge adds a full burst to `reg_pend_in`; only pushed words subtract. The short last burst leaves 15. The counter is cleared only by `i_clr` (soft reset, abort, wipe). After 3 messages it holds 45; the first burst of message 4 raises the need above the free space, and the second request never comes.
- Expected: The promise ends with the message, and `o_dma_in_req` rises for every later message (REQ-IF-004).
- Impact: The DMA flow stops in the fourth message of the example, with no error event and no timeout on the input side.
- Severity: `High`
- Confidence: `FACT`
- Confirm: Hash eight 17-word messages with burst 16 through the DMA handshake, without abort between them; message 4 stops at its second request.
- Verdict: `fix`
- Simulated: Confirmed. With 17-word messages the second request of message 4 never comes (20000-cycle limit), and messages 5 to 8 get none. Controls pass: 16-word messages, and 17-word messages whose short burst is not acknowledged.
- Fix: Clear `reg_pend_in` when the selected context leaves ABSORBING (final) and at init.
- Why: No word of a finished message can still arrive, so the promise is zero by definition at that point.

### PB-07 DMA request is not withdrawn on final or on a lost condition

*VI: DMA request không được rút khi final hoặc khi điều kiện mất*

- Location: `m_vlsit_sha_dma.sv:126`
- Trigger: The request is high and not acknowledged when software gives `final`, clears `dmaen`, gives `clear` or changes the selected context.
- Behaviour: The REQ state leaves only on the acknowledge or on `i_clr`, and `i_clr` is only soft reset, wipe or abort (m_vlsit_sha_seq.sv line 436). The request stays high after final.
- Expected: Section 6.3 and DEC-031: an unacknowledged request falls on abort, final or soft reset, or when its condition no longer holds.
- Impact: The DMA controller starts a burst for a finished message: its words are dropped with SLVERR and overflow events, or land in the next message.
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: Hold the acknowledge low, give `final`, and check that `o_dma_in_req` falls; the existing test covers abort only.
- Verdict: `fix`
- Fix: In REQ, return to IDLE when the condition is false and no acknowledge is seen.
- Why: The request then follows its condition, which already contains enable and ABSORBING.

### PB-08 Output DMA burst is not checked against the output FIFO depth

*VI: Burst DMA đầu ra không được kiểm tra với độ sâu FIFO đầu ra*

- Location: `m_vlsit_sha_dma.sv:104`
- Trigger: `sha_dmac.burst` larger than `PARA_OUT_DEPTH` but not above `PARA_IN_DEPTH`, for example 64 with the default depths of 64 and 32, and `tmo` = 0.
- Behaviour: `w_burst_ok` compares only with the input depth. The output condition needs `w_avail >= burst`, which a 32-word FIFO never reaches, and with `tmo` = 0 there is no other way to request.
- Expected: An unusable burst raises the configuration event, or the burst rule covers both directions.
- Impact: The digest or SHAKE output is never requested; the DMA transfer waits without any event.
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: SHAKE256 with burst 64 and `tmo` = 0 on default depths: check for a request or a cfg event.
- Verdict: `fix`
- Fix: Compare the burst with both depths, or use a separate legal flag for the output channel.
- Why: Every accepted value can then be satisfied by both FIFOs.

### PB-09 Valid-word count of a timeout burst can be too small

*VI: Số word hợp lệ của burst timeout có thể thiếu*

- Location: `m_vlsit_sha_dma.sv:237`
- Trigger: A digest word enters the output FIFO between the timeout request and the DMA acknowledge, for example with a short `tmo` and two contexts sharing the pusher.
- Behaviour: `reg_dvld` takes the level when the request rises, while `reg_pend_out` takes the level at the acknowledge (line 177). The DMA pops the larger number of words, but `sha_dvld.words` reports the smaller one.
- Expected: `sha_dvld.words` equals the number of valid words in the burst that is read.
- Impact: Software discards valid digest words, or treats a complete digest as short.
- Severity: `Low`
- Confidence: `INFERENCE`
- Confirm: Timeout of 1 cycle with a 32-bit window and interleaved contexts, acknowledge delayed by 20 cycles; compare the count with the popped words.
- Verdict: `fix`
- Fix: Load `reg_dvld` at the acknowledge from the same value as `reg_pend_out`.
- Why: Both counters then describe the same set of words.

### PB-10 Interrupt clear of one context is lost when another finishes

*VI: Lệnh xóa ngắt của một context bị mất khi context khác hoàn thành*

- Location: `m_vlsit_sha_irq.sv:66`
- Trigger: Software writes 1 to the `cdone` bit of context A in the cycle in which context B finishes.
- Behaviour: `o_hw_we_cdone` is one enable for the 16-bit field, and the loaded value is the old raw value with the new bit added. In `csr/m_vlsit_csr_sha.sv` line 949 the hardware load wins, so the clear of A is discarded.
- Expected: A new event wins only over a clear of the same bit; other bits follow the software write.
- Impact: A stale done bit for A. If A is already reused, the handler reads its digest window too early, gets zeros with OKAY, and takes them as the digest.
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: Two contexts: align the W1C write of context 0 with the done event of context 1 and read back bit 0.
- Verdict: `fix`
- Simulated: Confirmed. In a sweep of 91 clear times, exactly one (67 cycles after final) loses the clear of context 0; the other 90 pass.
- Fix: Split `cdone` into one field per context in the CSR source, or give the field a per-bit set input.
- Why: Set and clear are then resolved per bit.

### PB-11 Length error never reports kind 5

*VI: Lỗi độ dài không bao giờ báo kind 5*

- Location: `m_vlsit_sha_seq.sv:455`
- Trigger: A message passes the length limit of 2^61 - 1 bytes and the context is dropped by `w_len_kill`.
- Behaviour: The `len` event is raised and the context is freed, but no path loads the value 5 into the error record; the record is written only by window errors with kinds 1 to 4.
- Expected: ERR-008: `sha_err.kind` = 5 with the length event.
- Impact: Software that decodes the error record finds the wrong cause. The interrupt itself is correct.
- Severity: `Low`
- Confidence: `FACT`
- Confirm: Extend the existing `limit64` suite with a check of `sha_err.kind` after the length event.
- Verdict: `fix`
- Fix: Load kind 5 and the context number on `w_len_kill`.
- Why: The record then has the value that section 12 defines.

### PB-12 Security options that are not built are accepted silently

*VI: Tùy chọn bảo mật không được build vẫn được nhận mà không báo*

- Location: `m_vlsit_sha_seq.sv:426`
- Trigger: Software sets the mask, DMA, duplicate, parity or recompute option on an instance built without it, or gives `clear` with `PARA_ZERO` = 0.
- Behaviour: `w_cfg` only covers rejected commands. A masked init on an unmasked build is accepted with the mask bit forced to 0 (line 803), and `clear` is acknowledged with no action and no event.
- Expected: Section 4: writing a disabled option sets the configuration error event, never a partial action.
- Impact: Firmware believes that masking or fault detection is active when it is not. This is a silent loss of a security feature.
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: On CFG-BASE set `sha_ctrl.mask`, `sha_sec.fdup` and `clear` in turn and check `sha_irq_raw.cfg`.
- Verdict: `fix`
- Fix: Raise `o_ev_cfg` on init with an unbuilt option selected and on `clear` with `PARA_ZERO` = 0.
- Why: Software is told at the moment it relies on the missing option.

### PB-13 Message data stays in buffers after zeroization

*VI: Dữ liệu message còn lại trong buffer sau khi zeroize*

- Location: `m_vlsit_sha_seq.sv:931`
- Trigger: Any message with `sha_sec.zero` = 1, followed by digest read, abort, clear or soft reset.
- Behaviour: `reg_fe_blk` (line 931) and `reg_pf_blk` (line 938) have no clear path, so the last assembled block, up to 168 message bytes, stays. The first-pass state in `m_vlsit_sha_fault.sv` line 173 stays as well when recompute is built.
- Expected: FEAT-011: message words do not remain in idle registers after the digest is read.
- Impact: Message or key-dependent data survives the zeroization that firmware requested, and scan or a fault attack can recover it.
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: Hash a known pattern with zeroing on, read the digest, then probe the three registers for non-zero values.
- Verdict: `fix`
- Fix: Zero both block buffers on `w_do_srst`, on a clear of their context and when a block has been consumed; zero `reg_first` after the compare.
- Why: These are the only message-holding registers without a clear path that I found, apart from the FIFO memories excluded by DEC-021.

### PB-14 Length limit ignores the tail correction

*VI: Giới hạn độ dài không tính phần hiệu chỉnh tail*

- Location: `m_vlsit_sha_seq.sv:763`
- Trigger: A message within one bus word of 2^61 bytes, whose last word is partial.
- Behaviour: The counter grows by a full word per push and is corrected only at `final`. The push of the last partial word already reaches 2^61, so the context is dropped before the correction.
- Expected: REQ-FUNC-009: a message of up to 2^61 - 1 bytes is legal.
- Impact: No practical impact: at 32 Gbit/s such a message takes more than 18 years.
- Severity: `Low`
- Confidence: `FACT`
- Confirm: Use the counter preset of the `limit64` suite with a partial last word at the limit.
- Verdict: `none`

### PB-15 Reserved AxBURST value is accepted as a legal burst

*VI: Giá trị AxBURST dành riêng được coi là burst hợp lệ*

- Location: `m_vlsit_sha_axi_sub.sv:190`
- Trigger: A manager drives AWBURST or ARBURST = 2'b11, for example because of a corrupted or faulty bridge.
- Behaviour: The check compares only with WRAP (2'b10), on lines 190 and 194, so the reserved code is handled like INCR and returns OKAY.
- Expected: Section 6.3 lists INCR and FIXED as the only legal burst types.
- Impact: A protocol error of the manager goes unnoticed. The data path itself is not affected, because the offset is ignored.
- Severity: `Low`
- Confidence: `FACT`
- Confirm: Directed write and read with burst code 3; expect SLVERR and error kind 4.
- Verdict: `fix`
- Fix: Test `burst[1]` instead of equality with WRAP.
- Why: Bit 1 is set for exactly the two codes that are not supported.

### PB-16 The last digest word can be cleared before it is read

*VI: Word cuối của digest có thể bị xóa trước khi được đọc*

- Location: `m_vlsit_sha_seq.sv:456`
- Trigger: A reader drains the digest while it is still being pushed, and the round robin gives one cycle to another context between the last two words. The reader pops word N-1 at the edge that pushes word N.
- Behaviour: `cpdone` is set at that edge, while the FIFO empty flag still uses the old write pointer (`m_vlsit_sfifo_rd.sv` line 152) and reads 1. The free condition is true in the next cycle and clears the FIFO with word N inside.
- Expected: The context is freed only after the last word has been popped.
- Impact: The last beat returns 0 with OKAY: a wrong digest. The window is one cycle, but `cdone` fires before the words are pushed, so an early reader is possible.
- Severity: `Medium`
- Confidence: `FACT`
- Confirm: Two contexts finishing together, `rready` high and the read opened before the digest; sweep the start by single cycles. A cover property on free with a non-zero real level also shows it.
- Verdict: `fix`
- Simulated: Confirmed (32-bit window, SHA-512 in context 0, SHA-256 in context 1, SHA-256 unroll 8). A continuous read of context 0 gets words 1 to 15 correctly and never gets word 16. With one context all 16 words arrive.
- Fix: Delay the free by one cycle, or require the level counter of the FIFO wrapper to be 0.
- Why: The level counter includes the pushed word, so the condition is false until that word is popped.

### PB-17 An unseeded masked block stops every context

*VI: Một block masked chưa có seed làm dừng mọi context*

- Location: `m_vlsit_sha_seq.sv:666`
- Trigger: Masked build with an unmasked and a masked message active, and the random source not seeded.
- Behaviour: The back end waits in BLOAD with the masked item in the single prefetch slot. No other item can enter, so SHA-2 and unmasked Keccak contexts also stop until the seed arrives.
- Expected: ERR-006 says only that no masked block runs; section 5.4 says that contexts are independent.
- Impact: A missing seed in one driver blocks all users of the IP. The `ent` event is raised, so the cause is visible.
- Severity: `Low`
- Confidence: `FACT`
- Confirm: Start a masked message without a seed, then a SHA-256 message in another context; check whether it completes.
- Verdict: `none`

## 4. Findings

**Findings register.** The engineer replaces `Pending` with `Fix RTL`, `Update document`, `Waive` or `Need more info` and fills the last three columns.

| ID | Severity | Title | Evidence | Proposed verdict | Engineer Confirmation | Engineer | Date | Resolution |
|---|---|---|---|---|---|---|---|---|
| F-01 | Medium | CFG-FULL cannot be built from the RTL file list | `rtl/csr/m_vlsit_csr_sync.sv:33`, `rtl/filelist.f:1` | fix | Pending |  |  |  |
| F-02 | High | The documented verification flow does not run from the repository | `verification/env/run_regress_ws.py:37`, `verification/env/legacy_tb/sha_checkers.sv:138`, `Makefile:3` | fix | Pending |  |  |  |
| F-03 | Medium | No CDC, RDC, SDC or synthesis evidence | `README.md:21` | fix | Pending |  |  |  |
| F-04 | Low | Lint is free of errors but not of warnings | `rtl/m_vlsit_sha_top.sv:175`, `rtl/m_vlsit_sha_outp.sv:118`, `rtl/csr/m_vlsit_csr_sha.sv:1215` | fix | Pending |  |  |  |
| F-05 | Medium | The regression avoids the scenarios that fail on reading | `verification/env/legacy_scripts/gen_directed.py:39` | fix | Pending |  |  |  |
| F-06 | Low | Header of the top module describes an older stage | `rtl/m_vlsit_sha_top.sv:17` | fix | Pending |  |  |  |
| PB-01 | High | Soft-reset sweep erases the initial value of a new message | `m_vlsit_sha_seq.sv:482` | fix | Pending |  |  |  |
| PB-02 | High | A detected fault can be overwritten and the digest released | `m_vlsit_sha_seq.sv:687` | fix | Pending |  |  |  |
| PB-03 | Medium | RDATA can change while RVALID waits for RREADY | `m_vlsit_sha_axi_sub.sv:237` | fix | Pending |  |  |  |
| PB-04 | Medium | Gate and lock do not stop a read burst already accepted | `m_vlsit_sha_axi_sub.sv:382` | fix | Pending |  |  |  |
| PB-05 | Medium | A fault lock during a write burst blocks the AXI write channel | `m_vlsit_sha_axi_sub.sv:219` | fix | Pending |  |  |  |
| PB-06 | High | DMA promise counter leaks and the input request stops for good | `m_vlsit_sha_dma.sv:172` | fix | Pending |  |  |  |
| PB-07 | Medium | DMA request is not withdrawn on final or on a lost condition | `m_vlsit_sha_dma.sv:126` | fix | Pending |  |  |  |
| PB-08 | Medium | Output DMA burst is not checked against the output FIFO depth | `m_vlsit_sha_dma.sv:104` | fix | Pending |  |  |  |
| PB-09 | Low | Valid-word count of a timeout burst can be too small | `m_vlsit_sha_dma.sv:237` | fix | Pending |  |  |  |
| PB-10 | Medium | Interrupt clear of one context is lost when another finishes | `m_vlsit_sha_irq.sv:66` | fix | Pending |  |  |  |
| PB-11 | Low | Length error never reports kind 5 | `m_vlsit_sha_seq.sv:455` | fix | Pending |  |  |  |
| PB-12 | Medium | Security options that are not built are accepted silently | `m_vlsit_sha_seq.sv:426` | fix | Pending |  |  |  |
| PB-13 | Medium | Message data stays in buffers after zeroization | `m_vlsit_sha_seq.sv:931` | fix | Pending |  |  |  |
| PB-14 | Low | Length limit ignores the tail correction | `m_vlsit_sha_seq.sv:763` | none | Pending |  |  |  |
| PB-15 | Low | Reserved AxBURST value is accepted as a legal burst | `m_vlsit_sha_axi_sub.sv:190` | fix | Pending |  |  |  |
| PB-16 | Medium | The last digest word can be cleared before it is read | `m_vlsit_sha_seq.sv:456` | fix | Pending |  |  |  |
| PB-17 | Low | An unseeded masked block stops every context | `m_vlsit_sha_seq.sv:666` | none | Pending |  |  |  |

### F-01 CFG-FULL cannot be built from the RTL file list

*VI: rtl/filelist.f không đủ file cho cấu hình CSR bất đồng bộ*

- Evidence: `rtl/csr/m_vlsit_csr_sync.sv:33`, `rtl/filelist.f:1`
- Severity: `Medium`
- Assessment: With `PARA_CSR_ASYNC` = 1 Verilator stops with MODMISSING for `m_vlsit_afifo_cell_sync`. The file list calls itself the union of all profiles, but the library synchronizer and its cells are not in it. All 16 asynchronous-clock suites failed to compile for this reason; they could run only after I added the files to the copied list. The project summary reports these suites as passing, so the list must have changed since. A synthesis build (`VLSIT_SYNTHESIS`) also needs the 2-flop synchronizer and tie cells, unless the vendor library supplies them.
- Verdict: `fix`
- Fix: Add `m_vlsit_afifo_cell_sync.sv` and the `VLSIT_CELL_SYNC_*` cells of 000_Common to `rtl/filelist.f`.
- Why: Every module that the asynchronous build instantiates is then listed.

### F-02 The documented verification flow does not run from the repository

*VI: Luồng verify trong tài liệu không chạy được từ repo*

- Evidence: `verification/env/run_regress_ws.py:37`, `verification/env/legacy_tb/sha_checkers.sv:138`, `Makefile:3`
- Severity: `High`
- Assessment: The script copies `models/legacy_ref_nist`, which is not in the repository. The Makefile and `simlib.py` name tools under another user folder. On Verilator 5.055 the checker also fails to compile, because two signals are used before their declaration. I could run the suites only in a patched private copy.
- Verdict: `fix`
- Fix: Commit or remove the reference model dependency, take tool paths from variables, and move the declarations of `wr_gate_l` and `rd_gate_l` above line 138.
- Why: Each of the three stops the flow on its own; the suites ran once they were patched.

### F-03 No CDC, RDC, SDC or synthesis evidence

*VI: Không có bằng chứng CDC, RDC, SDC và tổng hợp*

- Evidence: `README.md:21`
- Severity: `Medium`
- Assessment: The README lists `lint/ cdc/ rdc/ sdc/ syn/`, but none of them is tracked. The specification needs CDC-001 to CDC-004 and an SDC file. The maximum frequency of 446 MHz for the boot target therefore has no support, and the asynchronous CSR crossing was only read and simulated.
- Verdict: `fix`
- Fix: Deliver `sha_top.sdc`, run CDC and RDC on the asynchronous build and synthesize CFG-BOOT with a named library; correct the README until then.
- Why: These are the checks that sections 15.4 and 17 name for REQ-CLK-001, REQ-PD-001 and REQ-PERF-001.

### F-04 Lint is free of errors but not of warnings

*VI: Lint không có lỗi nhưng còn cảnh báo*

- Evidence: `rtl/m_vlsit_sha_top.sv:175`, `rtl/m_vlsit_sha_outp.sv:118`, `rtl/csr/m_vlsit_csr_sha.sv:1215`
- Severity: `Low`
- Assessment: Verilator 5.055 with -Wall gives 75 warnings on the default build and no latch, no multiple driver and no case warning. 17 are width truncations from 32-bit parameters used as conditions, 8 are out-of-range constant indexes in the generated CSR. I found no functional error behind them.
- Verdict: `fix`
- Fix: Compare parameters with zero explicitly, size the sum in `f_dbyte`, and fix the index in the CSR generator.
- Why: The warnings disappear at the source instead of being waived, which keeps a new real warning visible.

### F-05 The regression avoids the scenarios that fail on reading

*VI: Bộ test né đúng các tình huống có lỗi*

- Evidence: `verification/env/legacy_scripts/gen_directed.py:39`
- Severity: `Medium`
- Assessment: Every soft reset in the directed tests is followed by a 30-cycle wait, every DMA message ends with an abort, and request withdrawal is tested for abort only. PB-01, PB-06 and PB-07 are therefore out of reach, although all suites pass and the assertions are never violated.
- Verdict: `fix`
- Fix: Add the directed tests named in the Confirm lines of section 3, PB-01, PB-02 and PB-06 first.
- Why: Each one drives the exact sequence that the present tests exclude.

### F-06 Header of the top module describes an older stage

*VI: Header của module top mô tả giai đoạn cũ*

- Evidence: `rtl/m_vlsit_sha_top.sv:17`
- Severity: `Low`
- Assessment: The header says that the masking parameters must be 0 and line 254 says that the entropy port is not used, but the masked core and the entropy input are built and tested.
- Verdict: `fix`
- Fix: Update the header and the port comment to stage 2b.
- Why: The integrator reads this header first and would otherwise leave the masking off.

## 5. Actions

| Action | Owner | Blocks sign-off |
|---|---|---|
| Add the seven confirming tests to the regression; write tests for the other ten bugs | Verification | Yes |
| Fix PB-01, PB-02 and PB-06 | RTL | Yes |
| Fix the Medium bugs of the AXI, DMA, interrupt and security paths | RTL | Yes |
| Make the regression run from the repository (F-02) and complete the file list (F-01) | Verification, RTL | Yes |
| Deliver SDC, CDC, RDC and synthesis evidence (F-03) | Implementation | Yes |
| Decide the specification points of `vlsit_spec_2026-12-23.md` | Specification | Yes |

### Existing suites run for this review

47 existing suites run in a private copy, 47 passed, 0 failed. They ran on Verilator 5.055 in a private copy with these changes: the tool path, one warning turned off (F-02), fewer build threads, and the missing library files added to the file list for the second run (F-01).

| Suite | Result | Checks passed | Cycles |
|---|---|---|---|
| main64 | PASS | 14865 | 1040480 |
| main32 | PASS | 15964 | 1204986 |
| main128 | PASS | 6211 | 699707 |
| dma64 | PASS | 1022 | 33569 |
| fault_dup64 | PASS | 231 | 44053 |
| fault_par64 | PASS | 254 | 50614 |
| fault_redo64 | PASS | 181 | 36456 |
| fault_all64 | PASS | 237 | 50783 |
| dma32 | PASS | 138 | 4188 |
| async_r1_1_synth | PASS | 1356 | 79450 |
| async_r1_1_seed1 | PASS | 1356 | 79450 |
| async_r1_1_seed2 | PASS | 1356 | 79450 |
| async_r1_1_seed3 | PASS | 1356 | 79450 |
| async_r1_3_synth | PASS | 1356 | 115808 |
| async_r1_3_seed1 | PASS | 1356 | 124493 |
| async_r1_3_seed2 | PASS | 1356 | 124187 |
| async_r1_3_seed3 | PASS | 1356 | 123758 |
| async_r7_2_synth | PASS | 1356 | 127924 |
| async_r7_2_seed1 | PASS | 1356 | 127938 |
| async_r7_2_seed2 | PASS | 1356 | 128075 |
| async_r7_2_seed3 | PASS | 1356 | 128138 |
| async_r2_7_synth | PASS | 1356 | 64538 |
| async_r2_7_seed1 | PASS | 1356 | 64557 |
| async_r2_7_seed2 | PASS | 1356 | 64508 |
| async_r2_7_seed3 | PASS | 1356 | 64561 |
| dma128 | PASS | 61 | 3537 |
| perf_u1 | PASS | 40 | 33056 |
| perf_u2 | PASS | 40 | 18610 |
| perf_u4 | PASS | 40 | 12572 |
| dirctx1 | PASS | 3023 | 118529 |
| dirctx2 | PASS | 3036 | 118725 |
| dirctx16 | PASS | 3106 | 119472 |
| ctx1 | PASS | 540 | 17157 |
| ctx2 | PASS | 576 | 19671 |
| ctx8 | PASS | 674 | 26794 |
| limit64 | PASS | 44 | 1367 |
| ctx16 | PASS | 773 | 34495 |
| perf_mask | PASS | 21 | 16632 |
| perf_redo | PASS | 40 | 65452 |
| mask_reg64 | PASS | 593 | 19499 |
| boot | PASS | 10 | 3604762 |
| mask_reg32 | PASS | 666 | 23598 |
| mask_ent64 | PASS | 38 | 1254 |
| mask_stat64 | PASS | 1501 | 39442 |
| mask_statctl64 | PASS | 1501 | 39442 |
| mask_fault64 | PASS | 120 | 21952 |
| main64_mask | PASS | 14865 | 1235100 |

### Audit of the review

| Sampled finding | Judgement | Basis |
|---|---|---|
| PB-13 | tp | Both buffers are written only by the pop and the put; no clear exists |
| PB-11 | tp | The error record is loaded only in the AXI block, with kinds 1 to 4 |
| PB-07 | tp | The clear input of the DMA block is soft reset, wipe or abort only |

Sample of 3 of 23 findings drawn by the gate script: no false positive. False negatives were not measured.

## 6. Limits

- At the time of the review seven potential bugs were confirmed by simulation and ten were not; section 7 gives the state after the fixes. The tests were approved by the user on 2026-12-23 and ran on an unmodified copy of the RTL (two builds, 19 tests: 9 bug tests fail, 10 controls pass). The testbench copy got background bursts, a RREADY hold and an RDATA monitor. The tests are not in the repository.
- `strict4ph_dma64` was left out: the project keeps it as a test that is expected to fail (OPEN-07).
- CDC, RDC, timing, area, power and DFT could not be judged, because there are no tool results or constraints.
- First-order security of the masked core was read, not measured; the statistical suites check Hamming weights only.
- The separate script that compares ports gave a false list of missing ports. The comparison was redone by a direct script: 54 of 54 ports and all parameter defaults agree.
- Mutation, coverage and unit results of the project are earlier claims and were not repeated.

## 7. Fixes applied after the review

The user approved fixing all bugs on 2026-12-23. Sections 1 to 6 describe commit 28d9ed3; this section describes the branch `fix/sha-review-pb01-pb17`. The register in section 4 stays with the engineer.

| ID | Change | Modules | Bug tests on the old RTL | Bug tests on the fixed RTL |
|---|---|---|---|---|
| PB-01 | The sweep skips a context that is no longer FREE. This replaces the fix proposed in section 3: holding the init could start the wrong context when software changes `ctxsel` meanwhile. | seq | 2 of 2 fail | 2 of 2 pass |
| PB-02 | A block of a context in state 0xF is dropped. | seq | 2 of 2 fail | 2 of 2 pass |
| PB-03 | The beat is decided and its word popped in the first cycle; a waiting beat is held in registers. No added latency. A beat presented before the digest is ready returns 0 with the underflow event, as 6.3 says. | axi_sub | 1 of 1 fail | 1 of 1 pass |
| PB-04 | Gate and lock are tested for every new beat; the rejected beats give SLVERR and error kind 4. A beat already waiting on the bus is not changed, because AXI4 forbids it. | axi_sub | 1 of 1 fail | 1 of 1 pass |
| PB-05 | A write burst that meets the lock is drained with SLVERR. | axi_sub | 1 of 1 fail | 1 of 1 pass |
| PB-06 | The input promise ends when the context stops absorbing. | dma | 1 of 1 fail | 1 of 1 pass |
| PB-07 | A request without an acknowledge is withdrawn when its condition ends; a new one waits for a low acknowledge. | dma | 3 of 3 fail | 3 of 3 pass |
| PB-08 | Burst above `PARA_OUT_DEPTH` with `tmo` = 0 raises the configuration event when a digest waits (DEC-040). | dma | 1 of 1 fail | 1 of 1 pass |
| PB-09 | `sha_dvld.words` and the promise are taken from the same count at the acknowledge. | dma | 1 of 1 fail | 1 of 1 pass |
| PB-10 | A `cdone` set that meets a software write waits one cycle. The register block was regenerated with its write event output (generator 3.5, DEC-042); the register map is unchanged. | irq, csr | 1 of 1 fail | 1 of 1 pass |
| PB-11 | The length error writes kind 5, its context and address 0. | axi_sub, seq | 1 of 1 fail | 1 of 1 pass |
| PB-12 | Selecting an option that is not built raises the configuration event once (DEC-041). | sel, irq, seq | 1 of 1 fail | 1 of 1 pass |
| PB-13 | The assembly buffer, the slot and the first recompute result are zeroed after use and on abort, clear and soft reset (DEC-039). | seq, fault | 2 of 2 fail | 2 of 2 pass |
| PB-14 | A count of exactly 2^61 is judged at `final`. | seq | 1 of 1 fail | 1 of 1 pass |
| PB-15 | Burst code 3 is rejected like WRAP. | axi_sub | 1 of 1 fail | 1 of 1 pass |
| PB-16 | A context frees itself one cycle later, when the empty flag of the FIFO is valid. | seq | 1 of 1 fail | 1 of 1 pass |
| PB-17 | A masked context waits in the front end until the seed is there; other contexts go on. | seq | 1 of 1 fail | 1 of 1 pass |

Control and neighbour tests on the fixed RTL: 23 of 23 pass. F-01: `rtl/filelist.f` now lists the missing library files and the design elaborates from the list alone. Lint: no new warning in 4 configurations (75, 63, 65, 60 before; 72, 61, 63, 58 after).

Existing regression on the fixed RTL: 47 suites run, 46 pass, 1 fail. Failed: `fault_redo64`.

`fault_redo64` failed in the first run: the testbench global timeout fired at simulation time 0, before any stimulus, and no check ran. The cause was not found. Without any change of the RTL or testbench the suite then passed in 9 of 9 runs on 3 new builds (181 checks, 36456 cycles, the same as on the old RTL), one of them through the normal regression flow. So all 47 suites have a passing run on the fixed RTL. The five fault suites also pass with the original, unadapted checkers.

Limits of the fixes:

- The checkers 69, 72, 74 and 75 of `sha_checkers.sv` were changed with the fixes: they now know a lock or gate that comes during a burst, and burst code 3.
- F-03 to F-06 were handled later; see section 8.
- The specification was updated with the fixes (sections 4, 6.3, 12, 20: DEC-033, DEC-034, DEC-038 and the new DEC-039 to DEC-042).
- CDC, timing, area, coverage and mutation were not run on the fixed RTL.

Tests added to the repository on 2026-12-24:

- The 45 tests are written by `verification/env/legacy_scripts/gen_review.py` and run as six `review_*` suites of `run_regress.py`. With the project's own runner, exactly the 22 bug tests fail on the RTL of commit 28d9ed3 (with the complete file list) and all 45 pass on the fixed RTL.
- Of F-02, the script side is fixed: the runner copies `000_Common/rtl_cells`, goes on without the NIST archives, returns an error code when a suite fails, and takes the msys64 folder from `VLSIT_MSYS64`; the two late declarations in the checker file were moved up. The tool paths of the `Makefile` are still defaults of another PC and must be given on the command line.
- The first commit of the fixes (3dc2f20) needs these changes: its file list names cells that the runner of that commit does not copy, so `make verify` cannot build there.
- Full regression from the repository with the final testbench and checkers: 47 existing suites, 47 pass, 0 fail. The first run was cut off from outside after 39 suites, all of them passed; the other 8 ran afterwards on the same inputs.

## 8. Changes for F-03 to F-06

*VI: Các thay đổi cho F-03 đến F-06.*

Made on 2026-12-24 on branch `fix/sha-review-findings`, which starts at commit a2a9e02.

| ID | Change | State |
|---|---|---|
| F-03 | `sdc/sha_top.sdc` and its name check are delivered. `syn/run_syn.sh` synthesizes the IP with a free 45 nm library: 395 MHz for the default build and 217 MHz for CFG-BOOT, which needs 446 MHz, so the boot target is not supported by this estimate. `syn/cdc_check.py` finds no unknown clock crossing in the build with two clocks (`vlsit_cdc_rdc_2026-12-24.md`). The README is corrected. | See the limits below |
| F-04 | Parameters are compared with zero, widths are explicit, and the seed register count limit in the register source is 8 instead of 16, which removes the out-of-range indexes. Verilator -Wall warnings before and after: default 72 and 48, DMA with faults 61 and 36, no zeroing 63 and 38, masked 58 and 33; no error. All width and index classes are gone. | Fixed; the rest is listed below |
| F-05 | The tests of section 7 cover the three scenarios of the finding. 8 more tests cover the early read of the digest (DEC-043). | Fixed |
| F-06 | The header and the port comments of the top module describe the built options. | Fixed |

DEC-043 (decided by the user, PB-03 of the specification review) changed the RTL: `m_vlsit_sha_axi_sub` answers a beat without data with SLVERR, and `m_vlsit_sha_seq` raises the done event and `ready` when the digest words can be read.

Evidence:

- Full regression on the changed RTL: 47 existing suites and 6 review suites with 53 tests, 53 suites in total, all pass with no scoreboard and no assertion failure. Two header comments were rewrapped after the runs; no code changed.
- The early-read tests fail on the RTL of commit a2a9e02 and pass on the changed RTL.
- The 19 waveforms of the specification were simulated again. 16 are the same; WF-005, WF-006 and WF-009 were replaced.
- The rule checker reports 34 errors, the same rules and counts as before the change (24 ARI-05, 10 COM-13).

Checkers changed: 72 expects SLVERR and zero for an empty read, and the new checker 107 tests that the digest is in the FIFO at the done event.

Lint warnings that remain, with the reason: outputs left open on purpose (PINCONNECTEMPTY), signals and parameters used only by options that are not built (UNUSEDSIGNAL, UNUSEDPARAM), comparisons that are constant for one parameter value (UNSIGNED), and two classes inside the shared library `000_Common`, which this IP does not own (BLKSEQ, SYNCASYNCNET).

Limits:

- No commercial CDC, RDC or timing tool was available. The crossing check is a script on the synthesized netlist, and the SDC was checked for names and coverage only.
- The timing numbers are estimates before placement with a free 45 nm library at the typical corner; they are no sign-off.
- Coverage and mutation were not measured again.

## 9. Change of DEC-021 (FIFO storage)

*VI: Thay đổi DEC-021: ghi đè bộ nhớ FIFO khi xóa.*

Made on 2026-12-25 on branch `fix/sha-open-decisions`, which starts at commit 9da2acf, after the designer accepted the proposal of `open_decisions_2026-12-24.md`. With `PARA_ZERO` = 1 every clear of a context overwrites the used entries of its two FIFOs with zero. The new module `m_vlsit_sha_fifo_clr` does it through the write port; the library FIFO is unchanged. The next word of the context is accepted N + 18 cycles after the clear for N used entries.

Evidence:

- Full regression: 53 suites pass, 47 existing and 6 review suites with 67 tests, no scoreboard and no assertion failure.
- 14 new tests (`DEC021_*`) and two new checkers (108: storage zero in time, 109: storage zero before the next word). The suites review_dma64 and review_dma32 fail on the RTL of commit 9da2acf and pass on the changed RTL.
- The first version did not cover words that were in the FIFOs at a hardware reset; the checkers found it. The first clear after a reset now overwrites every entry.
- The 19 waveforms were simulated again and are the same.
- Verilator -Wall warnings: default 47, DMA with faults 35, no zeroing 37, masked 32, one less than before in each build; no error. Rule checker: the same 34 errors (24 ARI-05, 10 COM-13).
- Crossing check: PASS, 9360 flops, no unknown crossing. Constraint name check: PASS.
- Synthesis estimate: 359 MHz for the default build and 213 MHz for CFG-BOOT, before the change 395 and 217 MHz. The new logic is on none of the slowest paths; the difference comes from the mapping. The boot target stays without support.

The limits of section 8 apply.

