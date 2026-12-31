# Bug list of the changes after v0.6 (2026-12-29)

Scope: RTL, specification, register workbook and tests of the SHA2 SHA3 Hash IP. Every RTL bug below was reproduced in simulation before the fix. The tests fail on the RTL before the fix and pass on the RTL after it.

## 1. RTL bugs, all fixed

| ID | Severity | Bug | Fix | Decision | Tests |
|---|---|---|---|---|---|
| F-001 | Medium | `sha_cmd.clear` did not end the open DMA bursts of the context | `clear` and `abort` end the bursts of the selected context | DEC-058 | `inter_dma64`, `inter_dma32` |
| F-002, N-01, N-02 | Medium | Bursts of two contexts were mixed on one DMA channel | One context at a time on each channel | DEC-057 | `inter_dma64`, `inter_dma32` |
| F-003 | Medium | A new seed was loaded while a masked block was running, so rounds of this block used badly mixed random bits | The seed waits for the end of the block; a new masked block waits for the seed | DEC-056 | `inter_seed64` and MASK-06 |
| F-010 | Medium | `sha_cmd.abort` ended the DMA bursts of every context | Only the bursts of the selected context end | DEC-058 | `inter_dma64`, `inter_dma32` |
| N-03 | Medium | A short output burst returned words that `sha_dvld.words` did not count | Counted words, then zero words | DEC-059 | `inter_dma64`, `inter_dma32` |
| N-04 | Medium | A legal `init` of a free context was refused while a block of another context was loaded | The test uses the context that is loaded | DEC-060 | `inter_blk64`, `inter_blkm32` |
| FR-1.3 | Low to medium | The duplicate core reported done before the first core: the fault event came, but the block was stored, the done event was set and the context did not go to 0xF. The digest value was right in this case | The sequencer remembers a mismatch in any cycle of the block (`reg_be_mm`) | DEC-061 | `fault_skew64`, `fault_skew_redo64`, `fault_skew_mask64`, `asil_d_skew64` and FLT-02 |

## 2. Formal handoff report of 2026-12-19: result for each item

| Item | Verdict | Action |
|---|---|---|
| 1.1 DMA request withdrawal | RTL right, DEC-031 not complete | Specification 6.3 and DEC-031 completed; TEST-053 |
| 1.2 Late acknowledge | RTL right, not specified | Specification 6.3: a late acknowledge opens no burst; TEST-053 |
| 1.3 Done of the two cores in different cycles | RTL bug | FR-1.3 above |
| 1.4 Limit of `sha_len.tail` | RTL right (0 to W - 1), no number in the specification | Specification 6.3 and ERR-004; TEST-052 |
| 1.5 Limit of PREADY | Not specified | Specification 11.4 gives the limits; they were measured on the RTL first and are now checked in every suite (APB-01) |
| 1.6 PSTRB with `i_slverr_en` = 0 | RTL right (byte lanes), specification wrong (whole word) | Specification 11.4; the old directed test could not tell the two apart and was replaced; TEST-052 |
| 2.1 RDATA changes while the beat waits | Bug of an older RTL, fixed earlier as PB-03 | The testbench of the report fails on the old RTL and passes now; the case is in `formal_if64` |
| 2.2 Meaning of state 0xF | Specification fixed earlier, register workbook not | Description of `sha_sts.cstate` corrected; the register map did not change |

## 3. Why the earlier verification did not find FR-1.3

- Faults were injected into the data of the cores only, never into the time of the done signal.
- The check FLT-01 looked at the done cycle of the first core only.
- The specification said "compared at done" and did not say what happens when the two done signals differ.

## 4. Results

| Check | Result |
|---|---|
| Regression | 101 of 101 suites pass on this RTL. In the full run 97 of 100 passed; the 3 `fault_skew*` suites failed because a new test waited for the wrong status bit. The test was corrected, not the RTL, and the 3 suites pass in the run after it. Suite 101, `fault_gate64`, was added later and passes. The RTL did not change between these runs |
| Tests on the RTL before the fix of FR-1.3 | `fault_skew64`, `fault_skew_redo64`, `fault_skew_mask64` and `asil_d_skew64` fail |
| Lint, 14 configurations | No error and no new warning |
| Rule check | Only findings that were there before: ARI-05 (24), COM-13 (10), HIE-02 (2) |
| Planted bugs | 65 of 68 caught. Not caught: F03 and M11 (equivalent) and K06 (limit of the method), all three accepted by the designer on 2027-01-01, explained in the [mutation report](../verification/docs/legacy_reportsmutation_report.md) |
| Interaction tests | Every planned bin is hit and observed ([interaction.json](../verification/docs/interaction.json)) |
| Toggle coverage | 71.5 % in total; 12 of 20 modules are below 90 % ([coverage report](../verification/docs/legacy_reportscoverage_report.md)). This is not coverage closure |

**Weak test found on the way.** The gate tests of the older fault suites read an empty output FIFO, which is rejected without any gate. They passed even with the gate removed; only one test of `review_dma64` saw it. `fault_gate64` (TEST-054) now reads a digest that waits in the FIFO. The RTL was right.

## 5. Limits

- No formal proof was run by this project. The statements above come from simulation and code reading.
- The synthesis results and the safety figures were made before these RTL changes. Both were repeated on 2026-12-30 (specification 13 and `safety/`).
