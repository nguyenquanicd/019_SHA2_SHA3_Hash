# Clock and reset crossing check of m_vlsit_sha_top - 2026-12-24

*VI: Kiểm tra crossing clock và reset của m_vlsit_sha_top.*

This check supports CDC-001, CDC-003 and CDC-004 of the specification and finding F-03 of `vlsit_impl_2026-12-23.md`. It is a structural check with a script and by reading the RTL. No commercial CDC or RDC tool was available, so it is not a CDC sign-off.

## 1. Result

| Item | Value |
|---|---|
| Design | `m_vlsit_sha_top`, default parameters with `PARA_CSR_ASYNC` = 1 |
| Netlist | `syn/run_syn.sh cdc`, 9360 flops, no latch (checked again on 2026-12-25 after the change of DEC-021; same crossings) |
| Clocks | `i_clk_core` 9264 flops, `i_clk_apb` 96 flops; no other clock and no gated clock |
| Clock crossings | 4 synchronized bits, the held write bundle, the held read data; 0 unknown |
| Reset domains | `i_rst_n_core`, `i_rst_n_apb`, each released by its own 2-stage synchronizer |
| Findings | None in the RTL. One condition for the integrator, ASM-015 |
| Command | `python syn/cdc_check.py <net.json> <Liberty file>` prints `RESULT: PASS (0 unknown crossing group(s))` |
| Test of the check | A second reader planted on the first stage of one synchronizer gives `RESULT: FAIL (1 unknown crossing group(s))` |

With `PARA_CSR_ASYNC` = 0 both ports carry the same clock (section 7.1), so there is no crossing.

## 2. Clock crossings

| Signals | Direction | Kind | Mechanism | RTL |
|---|---|---|---|---|
| `reg_rd_req`, `reg_wr_req` | APB to core | Level, held until the acknowledge | 2-stage synchronizer cell | `rtl/csr/m_vlsit_csr_sha.sv` `u_rd_req_sync`, `u_wr_req_sync` |
| `reg_rd_req_reg_dly`, `reg_wr_req_reg_dly` | core to APB | Level, follows the request | 2-stage synchronizer cell | same file, `u_rd_ack_sync`, `u_wr_ack_sync` |
| `reg_addr`, `reg_wdata`, `reg_wstrb` | APB to core | Bundle | Held from the request to the end of the transfer; used only under `w_wr_en` or `w_rd_en`, the edge of the synchronized request | same file, `p_ff_addr`, `p_ff_wdata`, `w_we_*` |
| `reg_rdata` | core to APB | Bundle | Written once at `w_rd_en`; taken at the falling edge of the synchronized acknowledge | same file, `p_ff_rdata`, `p_ff_rdata_bus` |

The bundle is safe when its data path is shorter than one period of the receiving clock. `sdc/sha_top.sdc` sets this bound. An asynchronous clock group between the two clocks would remove it and must not be added.

The script finds a bundle by its start registers and end registers. That the enable comes from the synchronized bit was read in the RTL, not proved by the script. The regression simulates four clock ratios with three random synchronizer seeds and one synthesis-branch run each (`async_*`, 16 suites, all pass).

## 3. Reset crossings

| Path | Assessment |
|---|---|
| `i_rst_n_core` and `i_rst_n_apb` to the flops | Asynchronous assertion, release through `m_vlsit_rst_sync` in the clock of the domain |
| 171 register pairs from flops with reset to flops without reset inside `i_clk_core` | Data storage (FIFO words, context memory, core data). A reset can write a wrong value there, but the context state, FIFO levels and valid bits are reset, so the value is never used before it is written again (section 7.3) |
| APB side reset alone | The request falls, and the acknowledge follows it. If a write is in progress, address and data are cleared in the same moment and the core side can sample them while they change: a wrong register write is possible |
| Core side reset alone | The acknowledge falls. If a request is open, it is seen as new after the release and the access runs again |

The last two rows need a transfer in progress at the reset. ASM-015 of the specification therefore asks the system to reset one side only while the APB is idle, or to reset both sides. The designer confirmed it on 2026-12-25.

*VI: Hai dòng cuối chỉ xảy ra khi có APB transfer đang chạy lúc reset. ASM-015 yêu cầu hệ thống chỉ reset một phía khi APB đang idle, hoặc reset cả hai phía.*

## 4. Not covered

- No commercial CDC, RDC or timing tool was run.
- Builds with DMA, masking or fault detection were not checked for crossings. Their extra logic uses `i_clk_core` only, as the clock table of `static_checks.py` shows.
- The one-sided reset during a transfer was analysed by reading, not simulated.
