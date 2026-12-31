# 019 SHA2 SHA3 Hash

## IP overview and status

SHA-2/SHA-3 cryptographic hash engine with optional bus, register, and DMA interfaces.

**Status (2026-12-31):** RTL v0.8 and specification v0.10 are present. All 108 regression suites pass (47 earlier suites, 6 review suites, 9 fault detection suites `fsafe_*`, 30 safety level suites `asil_*`, 8 interaction suites `inter_*`, 3 suites `fault_skew*`, `fault_gate64`, `formal_if64` and 3 suites `axi_rules*`). RTL v0.8 changes four rules (DEC-063 to DEC-066): the rest of a write burst whose message has ended is dropped; `init` of a masked message is rejected while `sha_sts.seeded` = 0, also during a new seed; the DMA burst limit of the input is the smaller of 256 and `PARA_IN_DEPTH`, that of the output is 256; `final` with a tail other than 0 and no word written is rejected. The RTL bugs fixed since v0.6 are listed in `review/vlsit_bug_list_2026-12-29.md`. Verilator lint has no error; the remaining warnings are explained in section 8 of `review/vlsit_impl_2026-12-23.md`. The clock crossings were checked with a script on the netlist (`review/vlsit_cdc_rdc_2026-12-24.md`), not with a commercial tool. A synthesis estimate of 2026-12-30 with a free 45 nm library gives 387 MHz for the default build, 205 MHz for the boot build, 197 MHz for the boot build with every single fault detection option, and 193 and 196 MHz for the ASIL B and ASIL D levels (pre-layout); the boot target needs 446 MHz and is not reached in this estimate. The synthesis estimate was repeated on the RTL of v0.8. The safety figures and `verification/docs/interaction.json` are from the RTL of v0.7 and are still to be repeated. No formal proof, coverage closure or timing sign-off exists. The designer accepted the proposals of `review/open_decisions_2026-12-24.md` on 2026-12-25: with `PARA_ZERO` = 1 a clear now also overwrites the FIFO storage. Still open: the target library, the corner and the core clock.

**Fault detection (2026-12-26):** a digest word that comes from a detected fault is no longer returned as OKAY; the path before the core has parity and a duplicate sequencer; built detection is always on (`PARA_FAULT_ON` = 1); the register `sha_ftst` tests every checker; the fault logic is duplicated. The detection is still built only with `PARA_FAULT_DUP`, `PARA_FAULT_PAR` or `PARA_FAULT_REDO` = 1 (default 0) or with a safety level; all of it makes the boot build 1.8 times as large. Not detected: a fault of the common clock or reset, and a digest that never comes. Decisions DEC-044 to DEC-048 of the specification.

**Safety level (2026-12-26):** the parameter `PARA_ASIL_TARGET` selects the set of safety mechanisms: 0 = none (default), 1 = for a target of ASIL B, 2 = for a target of ASIL D. A level forces the options it needs. The ISO 26262 analysis in `safety/` calculates that level 1 meets the ASIL B metrics (SPFM 98.3 %, LFM 96.4 %, PMHF 0.46 of 10 FIT) and level 2 the ASIL D metrics (SPFM 99.3 %, LFM 96.5 %, PMHF 0.19 of 1 FIT). Level 2 meets them only when the system provides a timeout, a clock monitor, a reset monitor and a read-back of the control registers. These numbers are an **estimate** from published failure rates of other processes and assumed coverage; no fault injection campaign was run and nothing is certified. These numbers are for the SHA-2 build with one context. The builds with all twelve algorithms and 1 or 16 contexts (64-bit bus, `safety/all_algorithms/`) also meet the metrics of their level as estimates; with 16 contexts level 2 reaches PMHF 0.56 of 1 FIT, but only with 99.9 % coverage of the error detecting code for upsets of stored bits (at least 99.8 % is needed) and the layout rule of specification 17.3; with 99 % it fails with 2.79 FIT (DEC-062). Masking is not analysed. **Fixed on 2026-12-27 (REC-10, DEC-055):** the zero padding of a short DMA burst was also returned as OKAY for the empty digest window of another context; it now belongs only to the context of the burst (TEST-038). If the comparators and codes cover only 90 % instead of the assumed 99 %, level 2 misses the ASIL D metrics. At level 2 software uses a digest only after it has read `sha_irq_raw.flt` = 0. Decisions DEC-049 to DEC-054 of the specification.

**Flow repair (2026-11-24):** `rtl/filelist.f` now lists `m_vlsit_rst_sync` and uses `//` comments; `make lint` and `make rule` pass (68 lint warnings, 0 errors); `make verify` runs the Verilator regression through `verification/env/run_regress_ws.py` in a temporary workspace, because the scripts in `verification/env/legacy_scripts` expect the folder layout from before the reorganization. Five suites (main64, dma64, fault_dup64, mask_reg64, perf_u1) reproduce the earlier scoreboard and cycle counts exactly. The RTL itself was not changed; the other suites and the CDC, RDC and synthesis status were not rerun.

**Review fixes (2026-12-24):** the 17 RTL bugs of `review/vlsit_impl_2026-12-23.md` are fixed and `rtl/filelist.f` is complete. Their tests are in the suites `review_*` (`make verify SUITES="review_dma64 review_dma32 review_redo64 review_min64 review_mask64 review_nozero64"`). `make verify` no longer needs the NIST archives, and the environment variable `VLSIT_MSYS64` names the msys64 folder. Results and limits are in section 7 of the review report.

## Standard directory structure

~~~text
019_SHA2_SHA3_Hash/
├── README.md             Overall IP description and current status
├── LICENSE               Usage terms
├── Makefile              Targets lint, rule and verify
├── spec/                 Specification (HDS); index in spec/README.md
│   ├── csr/              Register map: workbook, JSON and generator script
│   ├── figures/          Block diagram and waveforms
│   └── spec_original/    Original requirement
├── rtl/                  Synthesizable RTL; the sole filelist is filelist.f
│   ├── csr/              Generated register block
│   └── generator/        Scripts that write parts of the RTL
├── safety/               Safety analysis for ASIL B and ASIL D, RTL change plan
├── sdc/                  Timing constraints sha_top.sdc and their name check
├── syn/                  Synthesis estimate, timing and clock/reset crossing scripts
├── verification/
│   ├── docs/             Plans and reports
│   ├── env/              Testbench, checkers, vectors and regression scripts
│   └── tests/            Unit tests
└── review/               Review reports and the list of open decisions
~~~

The shared library `../000_Common` is needed to build the IP.

## Tổng quan IP và trạng thái

SHA-2/SHA-3 cryptographic hash engine with optional bus, register, and DMA interfaces.

**Trạng thái (2026-12-31):** Có RTL v0.8 và đặc tả v0.10. Cả 108 bộ hồi quy đều qua (47 bộ cũ, 6 bộ review, 9 bộ phát hiện lỗi `fsafe_*`, 30 bộ mức an toàn `asil_*`, 8 bộ tương tác `inter_*`, 3 bộ `fault_skew*`, `fault_gate64`, `formal_if64` và 3 bộ `axi_rules*`). RTL v0.8 đổi bốn quy tắc (DEC-063 đến DEC-066): phần còn lại của burst ghi mà thông điệp đã kết thúc bị bỏ; `init` của thông điệp có masking bị từ chối khi `sha_sts.seeded` = 0, kể cả trong lúc nạp seed mới; giới hạn burst DMA ở đầu vào là số nhỏ hơn giữa 256 và `PARA_IN_DEPTH`, ở đầu ra là 256; `final` có tail khác 0 mà chưa ghi từ nào bị từ chối. Các lỗi RTL đã sửa từ v0.6 nằm trong `review/vlsit_bug_list_2026-12-29.md`. Lint Verilator không có lỗi; các cảnh báo còn lại được giải thích ở mục 8 của `review/vlsit_impl_2026-12-23.md`. Crossing clock được kiểm tra bằng script trên netlist (`review/vlsit_cdc_rdc_2026-12-24.md`), không dùng công cụ thương mại. Ước lượng tổng hợp ngày 2026-12-30 với thư viện 45 nm miễn phí cho 387 MHz ở cấu hình mặc định, 205 MHz ở cấu hình boot, 197 MHz ở cấu hình boot có đủ các tùy chọn phát hiện lỗi riêng lẻ, 193 và 196 MHz ở mức ASIL B và ASIL D (trước layout); mục tiêu boot cần 446 MHz nên chưa đạt theo ước lượng này. Ước lượng tổng hợp đã được làm lại trên RTL v0.8. Các số liệu an toàn và `verification/docs/interaction.json` là của RTL v0.7 và còn phải làm lại. Chưa có chứng minh formal, coverage closure hay timing sign-off. Người thiết kế đã chấp nhận các đề xuất trong `review/open_decisions_2026-12-24.md` ngày 2026-12-25: với `PARA_ZERO` = 1, lệnh xóa nay ghi đè cả bộ nhớ FIFO. Còn mở: thư viện đích, corner và tần số core.

**Phát hiện lỗi (2026-12-26):** một word digest sinh ra từ lỗi đã phát hiện không còn được trả về với OKAY; đường dữ liệu trước core có parity và bộ sequencer nhân đôi; cơ chế đã build luôn bật (`PARA_FAULT_ON` = 1); thanh ghi `sha_ftst` kiểm tra từng checker; logic xử lý lỗi được nhân đôi. Cơ chế phát hiện vẫn chỉ được build khi `PARA_FAULT_DUP`, `PARA_FAULT_PAR` hoặc `PARA_FAULT_REDO` = 1 (mặc định 0) hoặc khi chọn mức an toàn; build tất cả làm cấu hình boot lớn gấp 1,8 lần. Không phát hiện được: lỗi của clock hoặc reset chung, và digest không bao giờ đến. Xem các quyết định DEC-044 đến DEC-048 trong đặc tả.

**Mức an toàn (2026-12-26):** tham số `PARA_ASIL_TARGET` chọn bộ cơ chế an toàn: 0 = không có (mặc định), 1 = cho mục tiêu ASIL B, 2 = cho mục tiêu ASIL D. Mỗi mức tự bật các tùy chọn nó cần. Phân tích ISO 26262 trong `safety/` tính ra mức 1 đạt các chỉ số ASIL B (SPFM 98,3 %, LFM 96,4 %, PMHF 0,46 trên 10 FIT) và mức 2 đạt các chỉ số ASIL D (SPFM 99,3 %, LFM 96,5 %, PMHF 0,19 trên 1 FIT). Mức 2 chỉ đạt khi hệ thống có timeout, giám sát clock, giám sát reset và đọc lại thanh ghi điều khiển. Đây là **ước lượng** từ tỷ lệ hỏng đã công bố của công nghệ khác và độ phủ giả định; chưa chạy chiến dịch tiêm lỗi và chưa có chứng nhận. Các số này là của bản SHA-2 với một context. Bản đủ 12 thuật toán với 1 hoặc 16 context (bus 64 bit, `safety/all_algorithms/`) cũng đạt các chỉ số của mức tương ứng theo ước lượng; với 16 context, mức 2 đạt PMHF 0,56 trên 1 FIT, nhưng chỉ khi mã phát hiện lỗi phủ 99,9 % lỗi lật bit lưu (cần ít nhất 99,8 %) và tuân theo quy tắc layout ở mục 17.3 của đặc tả; với 99 % thì không đạt, PMHF 2,79 FIT (DEC-062). Masking chưa được phân tích. **Đã sửa ngày 2026-12-27 (REC-10, DEC-055):** phần đệm 0 của burst DMA ngắn trước đây cũng được trả về với OKAY cho cửa sổ digest rỗng của context khác; nay chỉ thuộc về context của burst đó (TEST-038). Nếu các bộ so sánh và mã phát hiện lỗi chỉ bao phủ 90 % thay vì 99 % như giả định, mức 2 không đạt các chỉ số ASIL D. Ở mức 2, phần mềm chỉ dùng digest sau khi đọc `sha_irq_raw.flt` = 0. Xem các quyết định DEC-049 đến DEC-054 trong đặc tả.

**Sửa luồng kiểm tra (2026-11-24):** `rtl/filelist.f` nay có `m_vlsit_rst_sync` và dùng chú thích `//`; `make lint` và `make rule` qua (68 cảnh báo lint, 0 lỗi); `make verify` chạy hồi quy Verilator qua `verification/env/run_regress_ws.py` trong một workspace tạm, vì script trong `verification/env/legacy_scripts` cần cấu trúc thư mục trước khi sắp xếp lại. Năm bộ (main64, dma64, fault_dup64, mask_reg64, perf_u1) cho kết quả scoreboard và số chu kỳ giống hệt lần trước. RTL không bị sửa; các bộ còn lại, CDC, RDC và tổng hợp chưa chạy lại.

**Sửa lỗi sau review (2026-12-24):** đã sửa 17 lỗi RTL trong `review/vlsit_impl_2026-12-23.md` và bổ sung đủ file cho `rtl/filelist.f`. 45 test của các lỗi này nằm trong các bộ `review_*`. `make verify` không còn cần file nén NIST; biến môi trường `VLSIT_MSYS64` chỉ thư mục msys64. Kết quả và giới hạn ở mục 7 của báo cáo review.

## Cấu trúc thư mục chuẩn

~~~text
019_SHA2_SHA3_Hash/
├── README.md             Mô tả IP và trạng thái
├── LICENSE               Điều khoản sử dụng
├── Makefile              Các target lint, rule và verify
├── spec/                 Đặc tả (HDS); chỉ mục trong spec/README.md
│   ├── csr/              Bản đồ thanh ghi: workbook, JSON và script sinh
│   ├── figures/          Sơ đồ khối và waveform
│   └── spec_original/    Yêu cầu gốc
├── rtl/                  RTL tổng hợp được; filelist duy nhất là filelist.f
│   ├── csr/              Khối thanh ghi được sinh tự động
│   └── generator/        Script sinh một phần RTL
├── safety/               Phân tích an toàn cho ASIL B và ASIL D, kế hoạch sửa RTL
├── sdc/                  Ràng buộc timing sha_top.sdc và script kiểm tra tên
├── syn/                  Script ước lượng tổng hợp, timing và crossing clock/reset
├── verification/
│   ├── docs/             Kế hoạch và báo cáo
│   ├── env/              Testbench, checker, vector và script hồi quy
│   └── tests/            Unit test
└── review/               Báo cáo review và danh sách quyết định còn mở
~~~

