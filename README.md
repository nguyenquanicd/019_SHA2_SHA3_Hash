# 019 SHA2 SHA3 Hash

## IP overview and status

SHA-2/SHA-3 cryptographic hash engine with optional bus, register, and DMA interfaces.

**Status (2026-12-25):** RTL and specification v0.3 are present. All 53 regression suites pass (47 earlier suites and 6 review suites with 67 tests). Verilator lint has no error; the remaining warnings are explained in section 8 of `review/vlsit_impl_2026-12-23.md`. The clock crossings were checked with a script on the netlist (`review/vlsit_cdc_rdc_2026-12-24.md`), not with a commercial tool. A synthesis estimate with a free 45 nm library gives 359 MHz for the default build and 213 MHz for the boot build; the boot target needs 446 MHz and is not reached in this estimate. No formal proof, coverage closure or timing sign-off exists. The designer accepted the proposals of `review/open_decisions_2026-12-24.md` on 2026-12-25: with `PARA_ZERO` = 1 a clear now also overwrites the FIFO storage. Still open: the target library, the corner and the core clock.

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

**Trạng thái (2026-12-25):** Có RTL và đặc tả v0.3. Cả 53 bộ hồi quy đều qua (47 bộ cũ và 6 bộ review với 67 test). Lint Verilator không có lỗi; các cảnh báo còn lại được giải thích ở mục 8 của `review/vlsit_impl_2026-12-23.md`. Crossing clock được kiểm tra bằng script trên netlist (`review/vlsit_cdc_rdc_2026-12-24.md`), không dùng công cụ thương mại. Ước lượng tổng hợp với thư viện 45 nm miễn phí cho 359 MHz ở cấu hình mặc định và 213 MHz ở cấu hình boot; mục tiêu boot cần 446 MHz nên chưa đạt theo ước lượng này. Chưa có chứng minh formal, coverage closure hay timing sign-off. Người thiết kế đã chấp nhận các đề xuất trong `review/open_decisions_2026-12-24.md` ngày 2026-12-25: với `PARA_ZERO` = 1, lệnh xóa nay ghi đè cả bộ nhớ FIFO. Còn mở: thư viện đích, corner và tần số core.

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
├── sdc/                  Ràng buộc timing sha_top.sdc và script kiểm tra tên
├── syn/                  Script ước lượng tổng hợp, timing và crossing clock/reset
├── verification/
│   ├── docs/             Kế hoạch và báo cáo
│   ├── env/              Testbench, checker, vector và script hồi quy
│   └── tests/            Unit test
└── review/               Báo cáo review và danh sách quyết định còn mở
~~~

