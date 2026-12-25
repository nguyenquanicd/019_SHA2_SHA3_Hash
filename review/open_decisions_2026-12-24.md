# Open author decisions of 019_SHA2_SHA3_Hash - 2026-12-24

*VI: Danh sách các quyết định của tác giả còn chờ người thiết kế xác nhận.*

This list answers finding F-09 of `vlsit_spec_2026-12-23.md`. Every item below was chosen by the author of
`spec/VLSIT_SHA2_SHA3_HASH_HDS.md` (section 20) and was never confirmed by the designer. The RTL already
works as the item says. The column "Proposal" is the reviewer's suggestion, not a decision. The designer
fills the last column with `Confirm`, `Change` or a question.

**Answer of 2026-12-25:** the designer accepted all proposals of this list. The column "Present decision"
stays as it was on 2026-12-24. What followed from the answer:

- DEC-021: changed in the RTL and in specification v0.3 (sections 5.3, 7.3, 10.4, 18 and 20).
- ASM-009, DEC-019 and TBD-003: the texts give the exact rule of `PARA_KEC_PIPE`, and TBD-003 is closed.
- ASM-008, ASM-010, ASM-012, ASM-013, ASM-014 and ASM-015: in the integration checklist, section 17.3.
- **Still open:** ASM-003 and TBD-005. The proposal asks for the target library, the corner and the core
  clock, and these values were not given.

*VI: Ngày 2026-12-25 người thiết kế chấp nhận mọi đề xuất. DEC-021 đã được sửa trong RTL. Còn mở: ASM-003 và
TBD-005, vì chưa có thư viện, corner và tần số đích.*

*VI: RTL hiện đã chạy đúng như từng mục mô tả. Cột "Proposal" chỉ là đề xuất; người thiết kế điền cột cuối.*

## 1. Items that need a real choice

*VI: Các mục cần lựa chọn thật sự.*

| ID | Present decision | Effect on the system | Proposal | Designer |
|---|---|---|---|---|
| DEC-021 | Clearing a FIFO resets its pointers only; the old words stay in the FIFO flops until they are overwritten | No port can read the words, but a scan dump or a physical attack can. If the IP hashes keys (HMAC, key derivation), key words stay in the input FIFO after "zeroization" | Change: overwrite the FIFO storage when `PARA_ZERO` = 1. Cost: a clear port on the FIFO storage and up to `PARA_IN_DEPTH` cycles after each message. Keep it only if the IP never handles secret messages | Change, 2026-12-25 |
| ASM-003, TBD-005 | 500 MHz is a sizing value; no library is chosen | The boot target (4 MiB of SHA-256 in 5 ms) needs at least 446 MHz with two rounds per cycle. The estimate with a free 45 nm library gives 217 MHz, which means about 10 ms | Give the target library, corner and core clock; if it is near 45 nm, change the round logic or relax the target | Proposal accepted; library, corner and clock still to be given, 2026-12-25 |
| ASM-013 | The random bit source is a keyed permutation, not a certified generator; the masking evidence is a simulation statistic | A certification (FIPS 140-3, Common Criteria) will not accept it as it is. The system must supply a true random seed | Confirm for a prototype; plan a certified generator and a leakage measurement for a product | Confirm, 2026-12-25 |
| ASM-014 | One seed is used until the next soft reset | A system that runs for a long time uses one seed for all messages | Confirm, and state a software reseed interval in the integration guide | Confirm, 2026-12-25 |
| TBD-003 | `PIPE` cannot be read in `sha_cap1` | None: `PIPE` follows from the mask capability bit, because it is 2 with masking and 1 without | Close without a new field | Confirm (closed), 2026-12-25 |
| TBD-006, DEC-016 | No SRAM option for the context memory | 16 contexts with SHA-3 need 25,600 flip-flops for the state (51,200 with masking) | Keep closed unless CFG-STOR is really built; then define the macro flow | Confirm (stays closed), 2026-12-25 |

## 2. Items to confirm

*VI: Các mục đề xuất xác nhận như hiện tại.*

| ID | Present decision | Effect on the system | Proposal | Designer |
|---|---|---|---|---|
| DEC-009 | Message limit 2^61 - 1 bytes for every algorithm | None in practice; it is the limit of the 64-bit length field of SHA-256 | Confirm | Confirm, 2026-12-25 |
| DEC-011 | Message byte i is in lane i mod W; the digest comes in the standard byte order | Software needs no byte swap on a little-endian CPU | Confirm | Confirm, 2026-12-25 |
| DEC-012 | One register set; `sha_ctrl.ctxsel` selects the context | Drivers on several CPU cores need a lock around the command registers (ASM-010) | Confirm | Confirm, 2026-12-25 |
| DEC-019 | One block in flight, `PARA_*_PIPE` = 1 only (2 for the masked Keccak core), 128-bit AXI only for block sizes that are a multiple of 16 bytes | A build with SHA3-256, SHA3-384, SHA3-512 or SHAKE uses a 64-bit or 32-bit window | Confirm | Confirm, 2026-12-25 |
| DEC-020 | Digest and SHAKE output are read in whole words; the last word is padded with zeros | SHA-224 on a 64-bit bus: software ignores the last four bytes | Confirm | Confirm, 2026-12-25 |
| DEC-022 | The padding beats of a short DMA output burst read as zero with OKAY | The DMA controller sees no error; software takes the real length from `sha_dvld.words`. It is the one exception from DEC-043 | Confirm | Confirm, 2026-12-25 |
| DEC-023 | Fixed order of commands; a command that cannot be done is acknowledged and raises the configuration event | Software must check `sha_irq_raw.cfg` after a command | Confirm | Confirm, 2026-12-25 |
| DEC-024 | The last word waits for `final`, so the input FIFO holds one block plus the last word | Smallest legal input FIFO is larger than one block | Confirm | Confirm, 2026-12-25 |
| DEC-025 | `sha_cmd.seed` works only with masking and the register seed | A wrong use is reported, not ignored | Confirm | Confirm, 2026-12-25 |
| DEC-026 | On abort in the cycle in which a block ends, the zero wins | No old state stays in the memory | Confirm | Confirm, 2026-12-25 |
| DEC-027 | A rejected read returns SLVERR with data 0 | Same as DEC-043 | Confirm | Confirm, 2026-12-25 |
| DEC-037 (lane move) | Lane arrangement of the random bit source | None outside the masked core | Confirm | Confirm, 2026-12-25 |
| DEC-038 | The soft reset zeroes one context per cycle; `init` is accepted meanwhile; `sha_sts.idle` does not show the sweep | With 16 contexts the last state is zero 18 cycles after the command | Confirm | Confirm, 2026-12-25 |
| DEC-039 | Zeroing also covers the assembly buffer, the next-block slot and the recompute result | More flops with a synchronous clear | Confirm | Confirm, 2026-12-25 |
| DEC-040 | An output burst above `PARA_OUT_DEPTH` is legal only with the timer | Without the timer software gets the configuration event | Confirm | Confirm, 2026-12-25 |
| DEC-041 | Selecting an option that is not built raises the configuration event once | Software finds a wrong capability assumption at once | Confirm | Confirm, 2026-12-25 |
| DEC-042 | A done bit set in the cycle of a software write of `sha_irq_raw` is delayed by one cycle | No event and no clear is lost; the interrupt can rise one cycle later | Confirm | Confirm, 2026-12-25 |
| ASM-001, ASM-004 | Target is an embedded security SoC; the products in 1.4 are examples | Only the introduction | Confirm or name the real product | Confirm, 2026-12-25 |
| ASM-005 | The state of one context is zero within 3 cycles | Checked by SVA-005 | Confirm | Confirm, 2026-12-25 |
| ASM-007 | Default naming rule A | None | Confirm | Confirm, 2026-12-25 |
| ASM-008 | The AXI, DMA and entropy inputs are synchronous to `i_clk_core` | The system must synchronize a DMA controller or entropy source of another clock | Confirm; list it in the integration checklist | Confirm, 2026-12-25 |
| ASM-009 | The masked Keccak core needs `PARA_KEC_UNR` = 1 and `PARA_KEC_PIPE` = 2 | A masked block takes 50 cycles, about half the speed. The RTL stops elaboration for any other value; ASM-009 says ">= 2" and DEC-019 says "1 only", so both texts should give the exact rule | Confirm the rule of the RTL (exactly 2 with masking, exactly 1 without) | Confirm, 2026-12-25 |
| ASM-010 | Software serializes the use of `sha_ctrl.ctxsel` | See DEC-012 | Confirm | Confirm, 2026-12-25 |
| ASM-012 | SHA-2 is not masked | HMAC-SHA-2 with a secret key has no side-channel protection | Confirm, or use HMAC with SHA-3 for secret keys | Confirm, 2026-12-25 |
| ASM-015 | One-sided reset only while no APB transfer is open | The reset controller must quiesce the APB first, or reset both sides | Confirm; list it in the integration checklist | Confirm, 2026-12-25 |

Not in the list because they have an owner or no effect: ASM-002 (same as TBD-005), ASM-006 (reference
text only), ASM-011 (values of the integrator), TBD-004 (work item; see section 20 of the specification).
