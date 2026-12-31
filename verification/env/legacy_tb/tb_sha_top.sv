// Testbench of the SHA2/SHA3 hash IP m_vlsit_sha_top (verification code, not RTL).
//
// Derived from VLSIT_SHA2_SHA3_HASH_HDS.md (sections 5, 6.3, 6.4, 7.3, 11, 12, 15), FIPS 180-4, FIPS 202,
// ARM IHI0024D (APB4) and ARM IHI0022 (AXI4). The expected digests are in the vector files made by
// scripts/gen_vectors.py from the NIST CAVP vectors and Python hashlib; the RTL is read only for the
// port names, parameters and the observation points of the cross checks (R-023).
//
// The testbench runs a command script (+VEC=<file>), one command per line, see README.md.
//   apbw a d | apbr a | chka a mask val | poll a mask val tmo | waitlvl n tmo | axiw ctx n w... | axir ctx n
//   expect nbytes nwords w... | expb v | expr v | strb h | win b | rwin b | burst v | rburst v | wsize v | rsize v
//   awid v | tag s | cov alg cls | wait n | static protect slverr | pprot v | pstrbw v | pstrbr v | rstc n | rsta n | rstb n
//   axiabort ctx n k | bp 0/1 | stream ctx nwords seed | perf0 | perf1 tag blocks | chkirq v | chkalarm v
//   dmadly n | waitin | waitout | chkdma | end
// Plusargs: +VEC=<file> +CLASSES=<hex> +SEED=<n> +VCD=<file> +NAME=<run name>
`timescale 1ns/1ps

module tb_sha_top;
  parameter integer DW    = 64;
  parameter integer CTXN  = 4;
  parameter [11:0]  ALG   = 12'hFFF;
  parameter integer U256  = 1;
  parameter integer U512  = 1;
  parameter integer UKEC  = 1;
  parameter integer IND   = 64;
  parameter integer OUTD  = 32;
  parameter integer DMA   = 0;
  parameter integer ASYNC = 0;
  parameter real    APBH  = 5.0;    // half period of the APB clock in ns (core clock half period is 5 ns)
  parameter integer ZERO  = 1;
  parameter integer FDUP  = 0;
  parameter integer FPAR  = 0;
  parameter integer FREDO = 0;
  parameter integer ALARM = 0;
  parameter integer FON   = 0;      // PARA_FAULT_ON: 0 here so that the tests select the detection by sha_sec
  parameter integer ASIL  = 0;      // PARA_ASIL_TARGET: 1 and 2 force the duplicate, parity, alarm and always-on options
  parameter integer MASK  = 0;
  parameter integer SEEDSRC = 1;
  localparam integer EDUP = (FDUP != 0 || ASIL != 0) ? 1 : 0;   // options that are really built
  localparam integer EPAR = (FPAR != 0 || ASIL != 0) ? 1 : 0;
  localparam integer EON  = (FON != 0 || ASIL != 0) ? 1 : 0;
  localparam integer CHKW = (ASIL != 0) ? 7 * DW / 32 : DW / 32;  // check bits stored with a FIFO word
  localparam integer WB   = DW / 8;
  localparam integer LWB  = $clog2(WB);
  localparam integer LPSTW = (ALG[11:6] != 0) ? ((MASK != 0) ? 3200 : 1600) : ((ALG[5:2] != 0) ? 512 : 256);

  logic clk = 0, clkapb = 0;
  logic rst_core_n = 0, rst_apb_n = 0;
  always #5 clk = ~clk;
  generate
    if (ASYNC != 0) begin : g_async_clk
      initial begin #1.7; forever #(APBH) clkapb = ~clkapb; end
    end else begin : g_sync_clk
      always #5 clkapb = ~clkapb;
    end
  endgenerate

  // APB
  logic psel = 0, penable = 0, pwrite = 0;
  logic [15:0] paddr = 0;
  logic [31:0] pwdata = 0;
  logic [3:0]  pstrb = 0;
  logic [2:0]  pprot = 0;
  logic        pready, pslverr;
  logic [31:0] prdata;
  logic        protect_en = 0, slverr_en = 1;
  logic        mask_pstrb_rd = 0;
  // AXI
  logic awvalid = 0, awready; logic [3:0] awid = 0; logic [15:0] awaddr = 0; logic [7:0] awlen = 0; logic [2:0] awsize = 0; logic [1:0] awburst = 1;
  logic wvalid = 0, wready; logic [DW-1:0] wdata = 0; logic [DW/8-1:0] wstrb = '1; logic wlast = 0;
  logic bvalid, bready = 1; logic [3:0] bid; logic [1:0] bresp;
  logic arvalid = 0, arready; logic [3:0] arid = 0; logic [15:0] araddr = 0; logic [7:0] arlen = 0; logic [2:0] arsize = 0; logic [1:0] arburst = 1;
  logic rvalid, rready = 1; logic [3:0] rid; logic [DW-1:0] rdata; logic [1:0] rresp; logic rlast;
  logic mask_axi_stim = 0;
  // DMA, entropy, events
  logic dma_in_req, dma_out_req, dma_in_ack = 0, dma_out_ack = 0, ent_req, irq, alarm;
  logic ent_valid = 0;
  logic [31:0] ent_data = 0;
  integer ent_n = 0, ent_dly = 3;
  reg [63:0] ctot_v;
  reg [CTXN*64-1:0] ctot_all;
  // Entropy source model (IF-004): answers a request after ent_dly cycles with a random word
  always @(posedge clk) begin
    ent_valid <= 1'b0;
    if (ent_req && !ent_valid) begin
      ent_n <= ent_n + 1;
      if (ent_n >= ent_dly) begin ent_valid <= 1'b1; ent_data <= $urandom; ent_n <= 0; end
    end else if (!ent_req) ent_n <= 0;
  end

  // Hash of the outputs while they are meaningful (X check by random power-up state, TEST-025): a run with random initial register
  // values shall give the same hash as a run with zero initial values, so no output depends on a register that was never written.
  logic [63:0] outhash = 64'h1234_5678_9ABC_DEF0;
  logic hs = 1'b0;                        // set once both resets have been seen low: outputs are defined from then on (7.3)
  always @(posedge clk) if (!rst_core_n && !rst_apb_n) hs <= 1'b1;
  always @(posedge clk) if (hs) begin
    outhash <= (outhash * 64'd1000003) ^ {awready, arready, wready, bvalid, rvalid & rlast, dma_in_req, dma_out_req, irq, alarm, ent_req,
                                          bvalid ? {bid, bresp} : 6'd0, 8'd0, rvalid ? {rid, rresp, rdata[31:0] ^ rdata[DW-1:DW-32]} : 38'd0};
  end
  integer dbgb = 0;
  initial if ($test$plusargs("DBGB")) dbgb = 1;
  always @(posedge clk) if (dbgb != 0) $display("DBGB %0t aw=%b ar=%b w=%b b=%b rl=%b di=%b do=%b irq=%b al=%b er=%b", $time, awready, arready, wready, bvalid, rvalid & rlast, dma_in_req, dma_out_req, irq, alarm, ent_req);
  logic [63:0] apbhash = 64'h0FED_CBA9_8765_4321;
  always @(posedge clkapb) if (hs) begin
    apbhash <= (apbhash * 64'd1000003) ^ {pready, pslverr, (psel && penable && pready) ? prdata : 32'd0};
  end

  m_vlsit_sha_top #(
    .PARA_EN_SHA224(ALG[0]), .PARA_EN_SHA256(ALG[1]), .PARA_EN_SHA384(ALG[2]), .PARA_EN_SHA512(ALG[3]),
    .PARA_EN_SHA512_224(ALG[4]), .PARA_EN_SHA512_256(ALG[5]), .PARA_EN_SHA3_224(ALG[6]), .PARA_EN_SHA3_256(ALG[7]),
    .PARA_EN_SHA3_384(ALG[8]), .PARA_EN_SHA3_512(ALG[9]), .PARA_EN_SHAKE128(ALG[10]), .PARA_EN_SHAKE256(ALG[11]),
    .PARA_S256_UNR(U256), .PARA_S512_UNR(U512), .PARA_KEC_UNR(UKEC), .PARA_CTX_N(CTXN), .PARA_AXI_DW(DW),
    .PARA_IN_DEPTH(IND), .PARA_OUT_DEPTH(OUTD), .PARA_DMA(DMA), .PARA_CSR_ASYNC(ASYNC), .PARA_ZERO(ZERO),
    .PARA_FAULT_DUP(FDUP), .PARA_FAULT_PAR(FPAR), .PARA_FAULT_REDO(FREDO), .PARA_ALARM(ALARM), .PARA_FAULT_ON(FON),
    .PARA_ASIL_TARGET(ASIL),
    .PARA_MASK(MASK), .PARA_SEED_SRC(MASK != 0 ? SEEDSRC : 0), .PARA_KEC_PIPE(MASK != 0 ? 2 : 1)
  ) dut (
    .i_clk_core(clk), .i_rst_n_core(rst_core_n), .i_clk_apb(clkapb), .i_rst_n_apb(rst_apb_n),
    .i_apb_psel(psel), .i_apb_penable(penable), .i_apb_pwrite(pwrite), .i_apb_paddr(paddr), .i_apb_pwdata(pwdata),
    .i_apb_pstrb(pstrb), .i_apb_pprot(pprot), .o_apb_pready(pready), .o_apb_pslverr(pslverr), .o_apb_prdata(prdata),
    .i_protect_en(protect_en), .i_slverr_en(slverr_en),
    .i_axi_awvalid(awvalid), .o_axi_awready(awready), .i_axi_awid(awid), .i_axi_awaddr(awaddr), .i_axi_awlen(awlen),
    .i_axi_awsize(awsize), .i_axi_awburst(awburst), .i_axi_wvalid(wvalid), .o_axi_wready(wready), .i_axi_wdata(wdata),
    .i_axi_wstrb(wstrb), .i_axi_wlast(wlast), .o_axi_bvalid(bvalid), .i_axi_bready(bready), .o_axi_bid(bid), .o_axi_bresp(bresp),
    .i_axi_arvalid(arvalid), .o_axi_arready(arready), .i_axi_arid(arid), .i_axi_araddr(araddr), .i_axi_arlen(arlen),
    .i_axi_arsize(arsize), .i_axi_arburst(arburst), .o_axi_rvalid(rvalid), .i_axi_rready(rready), .o_axi_rid(rid),
    .o_axi_rdata(rdata), .o_axi_rresp(rresp), .o_axi_rlast(rlast),
    .o_dma_in_req(dma_in_req), .i_dma_in_ack(dma_in_ack), .o_dma_out_req(dma_out_req), .i_dma_out_ack(dma_out_ack),
    .i_ent_valid(ent_valid), .i_ent_data(ent_data), .o_ent_req(ent_req), .o_irq(irq), .o_alarm(alarm)
  );

  // ---------------------------------------------------------------------------------------------
  // Observation points of the checkers (15.3): names only; the checks come from the specification
  logic [CTXN*4-1:0] obs_cst;
  logic [CTXN-1:0]   obs_abs, obs_memz;
  logic [2:0]        obs_starts;
  logic              obs_irq_or, obs_push, obs_core_zero, obs_core_idle, obs_inflight;
  always_comb begin
    for (int k = 0; k < CTXN; k++) begin
      obs_cst[4*k +: 4] = dut.u_seq.reg_cst[k];
      obs_memz[k]       = (dut.u_ctxmem.reg_mem[k] == '0);
    end
    obs_abs     = dut.u_seq.o_ctx_abs;
    obs_starts  = {dut.u_seq.o_kec_start, dut.u_seq.o_c512_start, dut.u_seq.o_c256_start};
    obs_push    = dut.w_in_push_en;
    obs_irq_or  = (|dut.u_irq.o_sts_one) || (|dut.u_irq.o_sts_cdone);
    obs_inflight = dut.u_seq.reg_pf_valid || (dut.u_seq.reg_fsm_be_current_state != 2'b00) || (dut.u_seq.reg_fsm_fe_current_state != 2'b00);
  end
  // digest words (or words of one SHAKE block) that the output FIFO of each context must hold at its done event (DEC-043)
  logic [CTXN-1:0]   obs_out_ok;
  integer            obs_db;
  always_comb begin
    for (int k = 0; k < CTXN; k++) begin
      case (dut.w_ctx_alg[k])
        4'd0, 4'd4, 4'd8:  obs_db = 28;
        4'd1, 4'd5, 4'd9:  obs_db = 32;
        4'd2, 4'd10:       obs_db = 48;
        4'd3, 4'd11:       obs_db = 64;
        4'd12:             obs_db = 168;
        default:           obs_db = 136;
      endcase
      obs_out_ok[k] = (dut.u_out_fifo.reg_lvl[k] * (DW / 8) >= obs_db) || dut.w_out_full[k];
    end
  end
  // FIFO storage (DEC-021): 1 when every entry that was ever written is zero, evaluated after a clear until the next push
  logic [CTXN-1:0]   obs_fz_in = '0, obs_fz_out = '0, obs_fpend_in = '0, obs_fpend_out = '0;
  generate
    for (genvar gk = 0; gk < CTXN; gk++) begin : g_fz
      logic [IND-1:0]  in_wr = '0;
      logic [OUTD-1:0] out_wr = '0;
      always @(posedge clk) begin
        if (dut.u_in_fifo.gen_fifo[gk].u_fifo.w_mem_wr_en)  in_wr[dut.u_in_fifo.gen_fifo[gk].u_fifo.w_mem_wr_addr] <= 1'b1;
        if (dut.u_out_fifo.gen_fifo[gk].u_fifo.w_mem_wr_en) out_wr[dut.u_out_fifo.gen_fifo[gk].u_fifo.w_mem_wr_addr] <= 1'b1;
        if (dut.u_in_fifo.i_clr_ctx[gk]) obs_fpend_in[gk] <= 1'b1; else if (dut.u_in_fifo.w_push_ok[gk]) obs_fpend_in[gk] <= 1'b0;
        if (dut.u_out_fifo.i_clr_ctx[gk]) obs_fpend_out[gk] <= 1'b1; else if (dut.u_out_fifo.w_push_ok[gk]) obs_fpend_out[gk] <= 1'b0;
      end
      always @(negedge clk) begin
        if (obs_fpend_in[gk]) begin
          obs_fz_in[gk] = 1'b1;
          for (int i = 0; i < IND; i++) if (in_wr[i] && dut.u_in_fifo.gen_fifo[gk].u_fifo.u_vlsit_sfifo_mem.gen_array.reg_mem[i] != '0) obs_fz_in[gk] = 1'b0;
        end
        if (obs_fpend_out[gk]) begin
          obs_fz_out[gk] = 1'b1;
          for (int i = 0; i < OUTD; i++) if (out_wr[i] && dut.u_out_fifo.gen_fifo[gk].u_fifo.u_vlsit_sfifo_mem.gen_array.reg_mem[i] != '0) obs_fz_out[gk] = 1'b0;
        end
      end
    end
  endgenerate
  // core registers of the built cores
  logic z256, z512, zkec, i256, i512, ikec;
  generate
    if (ALG[1:0] != 2'b00) begin : g_z256
      always_comb begin z256 = (dut.gen_c256.u_core256.reg_v == '0) && (dut.gen_c256.u_core256.reg_w == '0); i256 = !dut.gen_c256.u_core256.reg_run; end
    end else begin : g_n256
      assign z256 = 1'b1;
      assign i256 = 1'b1;
    end
    if (ALG[5:2] != 4'b0000) begin : g_z512
      always_comb begin z512 = (dut.gen_c512.u_core512.reg_v == '0) && (dut.gen_c512.u_core512.reg_w == '0); i512 = !dut.gen_c512.u_core512.reg_run; end
    end else begin : g_n512
      assign z512 = 1'b1;
      assign i512 = 1'b1;
    end
    if (ALG[11:6] != 6'b000000) begin : g_zkec
      if (MASK == 0) begin : g_plain
        always_comb begin zkec = (dut.gen_kec.u_keccak.reg_st == '0); ikec = !dut.gen_kec.u_keccak.reg_run; end
      end else begin : g_dom
        always_comb begin zkec = (dut.gen_kec_dom.u_keccak.reg_s0 == '0) && (dut.gen_kec_dom.u_keccak.reg_s1 == '0); ikec = !dut.gen_kec_dom.u_keccak.reg_run; end
      end
    end else begin : g_nkec
      assign zkec = 1'b1;
      assign ikec = 1'b1;
    end
  endgenerate
  always_comb begin
    obs_core_zero = z256 && z512 && zkec;
    obs_core_idle = i256 && i512 && ikec;
  end


  // ---------------------------------------------------------------------------------------------
  // Fault injection by force (TEST-020): a bit flip of a core register some cycles after the core starts.
  // Targets: 0 SHA-256 core, 1 SHA-512 core, 2 Keccak core, 3 the duplicate SHA-256 core,
  // 6 SHA-256 message window register, 7 SHA-512 window, 8 context memory word of context 0,
  // 11 assembly buffer, 12 prefetch slot, 13 byte counter of context 0, 14 chaining value of the SHA-256 core,
  // 15 result of the SHA-256 core in its done cycle, 16 byte counter in the duplicate sequencer, 17 unused code of
  // the front end state machine, 18 push flag of context 0 (starts a digest push). 11 to 13, 17 and 18 are in u_seq.
  integer inj_tgt = 0, inj_dly = 0, inj_bit = 0, inj_req = 0;
  integer n_inj = 0, inj_snap = 0;
  reg [7:0] inj_msk = 8'd1;               // command injm: flipped bits of the memory targets 8 to 10, before the shift by inj_bit
  reg [255:0]  inj_v256;
  reg [511:0]  inj_v512;
  reg [1599:0] inj_v1600;
  generate
    if (ALG[1:0] != 2'b00) begin : g_inj256
      always @(inj_req) begin
        if (inj_req != 0 && (inj_tgt == 0 || inj_tgt == 6)) begin
          @(posedge dut.gen_c256.u_core256.reg_run); repeat (inj_dly) @(posedge clk); #1;
          if (inj_tgt == 0) begin
            inj_v256 = dut.gen_c256.u_core256.reg_v ^ (256'd1 << inj_bit);
            force dut.gen_c256.u_core256.reg_v = inj_v256; @(posedge clk); #1; release dut.gen_c256.u_core256.reg_v;
          end else begin
            inj_v512 = dut.gen_c256.u_core256.reg_w ^ (512'd1 << inj_bit);
            force dut.gen_c256.u_core256.reg_w = inj_v512; @(posedge clk); #1; release dut.gen_c256.u_core256.reg_w;
          end
          n_inj = n_inj + 1;
        end
      end
    end
    if (ALG[5:2] != 4'b0000) begin : g_inj512
      always @(inj_req) begin
        if (inj_req != 0 && (inj_tgt == 1 || inj_tgt == 7)) begin
          @(posedge dut.gen_c512.u_core512.reg_run); repeat (inj_dly) @(posedge clk); #1;
          if (inj_tgt == 1) begin
            inj_v512 = dut.gen_c512.u_core512.reg_v ^ (512'd1 << inj_bit);
            force dut.gen_c512.u_core512.reg_v = inj_v512; @(posedge clk); #1; release dut.gen_c512.u_core512.reg_v;
          end else begin
            inj_v1600 = {576'b0, dut.gen_c512.u_core512.reg_w} ^ (1600'd1 << inj_bit);
            force dut.gen_c512.u_core512.reg_w = inj_v1600[1023:0]; @(posedge clk); #1; release dut.gen_c512.u_core512.reg_w;
          end
          n_inj = n_inj + 1;
        end
      end
    end
    if ((ALG[11:6] != 6'b000000) && (MASK == 0)) begin : g_inj_kec
      always @(inj_req) begin
        if (inj_req != 0 && inj_tgt == 2) begin
          @(posedge dut.gen_kec.u_keccak.reg_run); repeat (inj_dly) @(posedge clk); #1;
          inj_v1600 = dut.gen_kec.u_keccak.reg_st ^ (1600'd1 << inj_bit);
          force dut.gen_kec.u_keccak.reg_st = inj_v1600; @(posedge clk); #1; release dut.gen_kec.u_keccak.reg_st;
          n_inj = n_inj + 1;
        end
      end
    end
    if ((ALG[11:6] != 6'b000000) && (MASK != 0)) begin : g_inj_dom
      // masked core: a bit flip of share 0 (target 2)
      always @(inj_req) begin
        if (inj_req != 0 && inj_tgt == 2) begin
          @(posedge dut.gen_kec_dom.u_keccak.reg_run); repeat (inj_dly) @(posedge clk); #1;
          inj_v1600 = dut.gen_kec_dom.u_keccak.reg_s0 ^ (1600'd1 << inj_bit);
          force dut.gen_kec_dom.u_keccak.reg_s0 = inj_v1600; @(posedge clk); #1; release dut.gen_kec_dom.u_keccak.reg_s0;
          n_inj = n_inj + 1;
        end
      end
    end
  endgenerate

  logic [CTXN*64-1:0] inj_ct;
  logic [CTXN-1:0]    inj_cp;
  reg [1343:0]        inj_blk;
  always @(inj_req) begin
    if (inj_req != 0 && inj_tgt == 11) begin
      @(posedge clk); #1; while (dut.u_seq.reg_fsm_fe_current_state != 2'd2) begin @(posedge clk); #1; end
      inj_blk = 1344'(dut.u_seq.reg_fe_blk) ^ (1344'd1 << inj_bit);
      force dut.u_seq.reg_fe_blk = inj_blk[$bits(dut.u_seq.reg_fe_blk)-1:0]; @(posedge clk); #1; release dut.u_seq.reg_fe_blk;
      n_inj = n_inj + 1;
    end
    if (inj_req != 0 && inj_tgt == 12) begin
      @(posedge clk); #1; while (!dut.u_seq.reg_pf_valid) begin @(posedge clk); #1; end
      inj_blk = 1344'(dut.u_seq.reg_pf_blk) ^ (1344'd1 << inj_bit);
      force dut.u_seq.reg_pf_blk = inj_blk[$bits(dut.u_seq.reg_pf_blk)-1:0]; @(posedge clk); #1; release dut.u_seq.reg_pf_blk;
      n_inj = n_inj + 1;
    end
    if (inj_req != 0 && inj_tgt == 13) begin
      repeat (inj_dly) @(posedge clk); #1;
      inj_ct = dut.u_seq.reg_ctot; inj_ct[inj_bit] = ~inj_ct[inj_bit];
      force dut.u_seq.reg_ctot = inj_ct; @(posedge clk); #1; release dut.u_seq.reg_ctot;
      n_inj = n_inj + 1;
    end
    if (inj_req != 0 && inj_tgt == 17) begin
      repeat (inj_dly) @(posedge clk); #1;
      // the forced value is the unused code on purpose, so the enum check of the tool does not apply to this line
      /* verilator lint_off ENUMVALUE */
      force dut.u_seq.reg_fsm_fe_current_state = 2'd3;
      /* verilator lint_on ENUMVALUE */
      @(posedge clk); #1; release dut.u_seq.reg_fsm_fe_current_state;
      n_inj = n_inj + 1;
    end
    if (inj_req != 0 && inj_tgt == 18) begin
      repeat (inj_dly) @(posedge clk); #1;
      inj_cp = dut.u_seq.reg_cpush; inj_cp[0] = ~inj_cp[0];
      force dut.u_seq.reg_cpush = inj_cp; @(posedge clk); #1; release dut.u_seq.reg_cpush;
      n_inj = n_inj + 1;
    end
  end
  generate
    if (ALG[1:0] != 2'b00) begin : g_inj_s0
      always @(inj_req) begin
        if (inj_req != 0 && inj_tgt == 14) begin
          @(posedge dut.gen_c256.u_core256.reg_run); repeat (inj_dly) @(posedge clk); #1;
          inj_v256 = dut.gen_c256.u_core256.reg_s0 ^ (256'd1 << inj_bit);
          force dut.gen_c256.u_core256.reg_s0 = inj_v256; @(posedge clk); #1; release dut.gen_c256.u_core256.reg_s0;
          n_inj = n_inj + 1;
        end
        if (inj_req != 0 && inj_tgt == 15) begin
          @(posedge dut.gen_c256.u_core256.reg_done); #1;
          inj_v256 = dut.gen_c256.u_core256.reg_v ^ (256'd1 << inj_bit);
          force dut.gen_c256.u_core256.reg_v = inj_v256; @(posedge clk); #1; release dut.gen_c256.u_core256.reg_v;
          n_inj = n_inj + 1;
        end
      end
    end
    if (EDUP != 0 && ALG[1:0] != 2'b00) begin : g_inj_b
      logic [CTXN*64-1:0] ct_b;
      always @(inj_req) begin
        if (inj_req != 0 && inj_tgt == 3) begin
          @(posedge dut.gen_lane_b.gen_c256_b.u_core256_b.reg_run); repeat (inj_dly) @(posedge clk); #1;
          inj_v256 = dut.gen_lane_b.gen_c256_b.u_core256_b.reg_v ^ (256'd1 << inj_bit);
          force dut.gen_lane_b.gen_c256_b.u_core256_b.reg_v = inj_v256; @(posedge clk); #1;
          release dut.gen_lane_b.gen_c256_b.u_core256_b.reg_v;
          n_inj = n_inj + 1;
        end
        if (inj_req != 0 && inj_tgt == 16) begin
          repeat (inj_dly) @(posedge clk); #1;
          ct_b = dut.gen_lane_b.u_seq_b.reg_ctot; ct_b[inj_bit] = ~ct_b[inj_bit];
          force dut.gen_lane_b.u_seq_b.reg_ctot = ct_b; @(posedge clk); #1; release dut.gen_lane_b.u_seq_b.reg_ctot;
          n_inj = n_inj + 1;
        end
      end
    end
  endgenerate

  // Targets 40 to 42 (SHA-256, SHA-512, Keccak core): the core and its duplicate report done in different cycles (DEC-061).
  // inj_bit: 0 done flag of the duplicate set early, 1 duplicate three rounds ahead, 2 duplicate three rounds behind,
  // 3 done flag of the first core set early, 4 pulse of one cycle on the done flag of the duplicate.
  generate
    if ((EDUP != 0) && (ALG[1:0] != 2'b00)) begin : g_skew256
      logic [$bits(dut.gen_lane_b.gen_c256_b.u_core256_b.reg_cnt)-1:0] cv;
      always @(inj_req) begin
        if (inj_req != 0 && inj_tgt == 40) begin
          @(posedge dut.gen_c256.u_core256.reg_run); repeat (inj_dly) @(posedge clk); #1;
          case (inj_bit)
            0: begin force dut.gen_lane_b.gen_c256_b.u_core256_b.reg_done = 1'b1; @(posedge clk); #1; release dut.gen_lane_b.gen_c256_b.u_core256_b.reg_done; end
            1: begin cv = dut.gen_lane_b.gen_c256_b.u_core256_b.reg_cnt + 3; force dut.gen_lane_b.gen_c256_b.u_core256_b.reg_cnt = cv; @(posedge clk); #1; release dut.gen_lane_b.gen_c256_b.u_core256_b.reg_cnt; end
            2: begin cv = dut.gen_lane_b.gen_c256_b.u_core256_b.reg_cnt - 3; force dut.gen_lane_b.gen_c256_b.u_core256_b.reg_cnt = cv; @(posedge clk); #1; release dut.gen_lane_b.gen_c256_b.u_core256_b.reg_cnt; end
            3: begin force dut.gen_c256.u_core256.reg_done = 1'b1; @(posedge clk); #1; release dut.gen_c256.u_core256.reg_done; end
            default: begin
              force dut.gen_lane_b.gen_c256_b.u_core256_b.reg_done = 1'b1; @(posedge clk); #1;
              force dut.gen_lane_b.gen_c256_b.u_core256_b.reg_done = 1'b0; @(posedge clk); #1; release dut.gen_lane_b.gen_c256_b.u_core256_b.reg_done;
            end
          endcase
          n_inj = n_inj + 1;
        end
      end
    end
    if ((EDUP != 0) && (ALG[5:2] != 4'b0000)) begin : g_skew512
      logic [$bits(dut.gen_lane_b.gen_c512_b.u_core512_b.reg_cnt)-1:0] cv;
      always @(inj_req) begin
        if (inj_req != 0 && inj_tgt == 41) begin
          @(posedge dut.gen_c512.u_core512.reg_run); repeat (inj_dly) @(posedge clk); #1;
          case (inj_bit)
            0: begin force dut.gen_lane_b.gen_c512_b.u_core512_b.reg_done = 1'b1; @(posedge clk); #1; release dut.gen_lane_b.gen_c512_b.u_core512_b.reg_done; end
            1: begin cv = dut.gen_lane_b.gen_c512_b.u_core512_b.reg_cnt + 3; force dut.gen_lane_b.gen_c512_b.u_core512_b.reg_cnt = cv; @(posedge clk); #1; release dut.gen_lane_b.gen_c512_b.u_core512_b.reg_cnt; end
            2: begin cv = dut.gen_lane_b.gen_c512_b.u_core512_b.reg_cnt - 3; force dut.gen_lane_b.gen_c512_b.u_core512_b.reg_cnt = cv; @(posedge clk); #1; release dut.gen_lane_b.gen_c512_b.u_core512_b.reg_cnt; end
            3: begin force dut.gen_c512.u_core512.reg_done = 1'b1; @(posedge clk); #1; release dut.gen_c512.u_core512.reg_done; end
            default: begin
              force dut.gen_lane_b.gen_c512_b.u_core512_b.reg_done = 1'b1; @(posedge clk); #1;
              force dut.gen_lane_b.gen_c512_b.u_core512_b.reg_done = 1'b0; @(posedge clk); #1; release dut.gen_lane_b.gen_c512_b.u_core512_b.reg_done;
            end
          endcase
          n_inj = n_inj + 1;
        end
      end
    end
    if ((EDUP != 0) && (ALG[11:6] != 6'b000000) && (MASK == 0)) begin : g_skew_kec
      logic [$bits(dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_cnt)-1:0] cv;
      always @(inj_req) begin
        if (inj_req != 0 && inj_tgt == 42) begin
          @(posedge dut.gen_kec.u_keccak.reg_run); repeat (inj_dly) @(posedge clk); #1;
          case (inj_bit)
            0: begin force dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_done = 1'b1; @(posedge clk); #1; release dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_done; end
            1: begin cv = dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_cnt + 3; force dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_cnt = cv; @(posedge clk); #1; release dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_cnt; end
            2: begin cv = dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_cnt - 3; force dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_cnt = cv; @(posedge clk); #1; release dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_cnt; end
            3: begin force dut.gen_kec.u_keccak.reg_done = 1'b1; @(posedge clk); #1; release dut.gen_kec.u_keccak.reg_done; end
            default: begin
              force dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_done = 1'b1; @(posedge clk); #1;
              force dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_done = 1'b0; @(posedge clk); #1; release dut.gen_lane_b.gen_kec_b.u_keccak_b.reg_done;
            end
          endcase
          n_inj = n_inj + 1;
        end
      end
    end
    if ((EDUP != 0) && (ALG[11:6] != 6'b000000) && (MASK != 0)) begin : g_skew_dom
      logic [$bits(dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_cnt)-1:0] cv;
      always @(inj_req) begin
        if (inj_req != 0 && inj_tgt == 42) begin
          @(posedge dut.gen_kec_dom.u_keccak.reg_run); repeat (inj_dly) @(posedge clk); #1;
          case (inj_bit)
            0: begin force dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_done = 1'b1; @(posedge clk); #1; release dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_done; end
            1: begin cv = dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_cnt + 3; force dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_cnt = cv; @(posedge clk); #1; release dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_cnt; end
            2: begin cv = dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_cnt - 3; force dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_cnt = cv; @(posedge clk); #1; release dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_cnt; end
            3: begin force dut.gen_kec_dom.u_keccak.reg_done = 1'b1; @(posedge clk); #1; release dut.gen_kec_dom.u_keccak.reg_done; end
            default: begin
              force dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_done = 1'b1; @(posedge clk); #1;
              force dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_done = 1'b0; @(posedge clk); #1; release dut.gen_lane_b.gen_kec_dom_b.u_keccak_b.reg_done;
            end
          endcase
          n_inj = n_inj + 1;
        end
      end
    end
  endgenerate

  // fault events since the start of the simulation
  integer n_flt = 0;
  always @(posedge clk) if (rst_core_n && dut.w_ev_flt) n_flt = n_flt + 1;

  // Targets of the safety levels (DEC-049 to DEC-053): 19 soft reset acknowledge of the sequencer stuck at 1 for
  // inj_bit * 100 cycles; 20 read pointer of the input FIFO of context 0, inj_bit 0 = one word lost, 1 = one word read
  // again; 22 a store of the state of context 0 that does not reach the memory; 23 word offset of the digest selection;
  // 24 level of the output FIFO; 25 full flag and 26 empty flag of the input FIFO stuck; 27 clear control in a wrong
  // state; 28 beat counter, 29 held word, 30 data output and 31 context of the AXI subordinate.
  integer cyc = 0;
  integer c_diff = -1, c_alm = -1;      // cycle of the first difference of the AXI copies and of the alarm after an injection
  reg inj_wait = 0;
  always @(negedge clk) begin
    if ((c_diff < 0) && (dut.w_axi_sig !== dut.w_axi_sig_b)) c_diff = cyc;
    if ((c_alm < 0) && alarm) c_alm = cyc;
  end
  reg [LPSTW-1:0]     old_mem;
  reg [31:0]          inj_ptr;
  reg [CTXN-1:0][7:0] inj_off;
  reg [CTXN-1:0]      inj_flg;
  reg [DW-1:0]        inj_dat;
  reg [7:0]           inj_c8;
  reg [CTXN-1:0][$clog2(OUTD+1)-1:0] inj_lvl;
  always @(inj_req) begin
    if (inj_req != 0 && inj_tgt == 19) begin
      repeat (inj_dly) @(posedge clk); #1;
      force dut.w_ack_srst = 1'b1; n_inj = n_inj + 1; repeat (inj_bit * 100) @(posedge clk); #1; release dut.w_ack_srst;
    end
    if (inj_req != 0 && inj_tgt == 20) begin
      @(posedge clk); #1; while (dut.u_in_fifo.gen_fifo[0].u_fifo.u_vlsit_sfifo_rd.reg_rptr < inj_dly) begin @(posedge clk); #1; end
      inj_ptr = 32'(dut.u_in_fifo.gen_fifo[0].u_fifo.u_vlsit_sfifo_rd.reg_rptr) + ((inj_bit == 0) ? 32'd1 : 32'hFFFF_FFFF);
      force dut.u_in_fifo.gen_fifo[0].u_fifo.u_vlsit_sfifo_rd.reg_rptr = inj_ptr[$clog2(IND):0]; @(posedge clk); #1;
      release dut.u_in_fifo.gen_fifo[0].u_fifo.u_vlsit_sfifo_rd.reg_rptr;
      n_inj = n_inj + 1;
    end
    if (inj_req != 0 && inj_tgt == 23) begin
      @(posedge clk); #1; while (!dut.w_out_push_en) begin @(posedge clk); #1; end
      repeat (inj_dly) @(posedge clk); #1;
      inj_off = dut.u_outp.reg_off; inj_off[0][inj_bit] = ~inj_off[0][inj_bit];
      force dut.u_outp.reg_off = inj_off; @(posedge clk); #1; release dut.u_outp.reg_off;
      n_inj = n_inj + 1;
    end
    if (inj_req != 0 && inj_tgt == 24) begin
      repeat (inj_dly) @(posedge clk); #1;
      inj_lvl = dut.u_out_fifo.reg_lvl; inj_lvl[0][inj_bit] = ~inj_lvl[0][inj_bit];
      force dut.u_out_fifo.reg_lvl = inj_lvl; @(posedge clk); #1; release dut.u_out_fifo.reg_lvl;
      n_inj = n_inj + 1;
    end
    if (inj_req != 0 && inj_tgt == 25) begin
      repeat (inj_dly) @(posedge clk); #1; inj_flg = '1;
      force dut.u_in_fifo.w_lib_full = inj_flg; repeat (inj_bit) @(posedge clk); #1; release dut.u_in_fifo.w_lib_full;
      n_inj = n_inj + 1;
    end
    if (inj_req != 0 && inj_tgt == 26) begin
      repeat (inj_dly) @(posedge clk); #1; inj_flg = '1;
      force dut.u_in_fifo.w_lib_empty = inj_flg; repeat (inj_bit) @(posedge clk); #1; release dut.u_in_fifo.w_lib_empty;
      n_inj = n_inj + 1;
    end
    if (inj_req != 0 && inj_tgt == 27) begin
      repeat (inj_dly) @(posedge clk); #1;
      /* verilator lint_off ENUMVALUE */
      force dut.u_out_fifo.gen_fifo[0].u_clr.reg_fsm_clr_current_state = 2'd1;
      /* verilator lint_on ENUMVALUE */
      repeat (inj_bit) @(posedge clk); #1; release dut.u_out_fifo.gen_fifo[0].u_clr.reg_fsm_clr_current_state;
      n_inj = n_inj + 1;
    end
    if (inj_req != 0 && (inj_tgt == 28 || inj_tgt == 29 || inj_tgt == 30)) begin
      @(posedge clk); #1; while (!(rvalid && ((inj_tgt != 29) || dut.u_axi_sub.reg_r_hold))) begin @(posedge clk); #1; end
      repeat (inj_dly) @(posedge clk); #1; c_diff = -1; c_alm = -1;
      if (inj_tgt == 28) begin
        inj_c8 = dut.u_axi_sub.reg_r_cnt ^ (8'd1 << inj_bit);
        force dut.u_axi_sub.reg_r_cnt = inj_c8; @(posedge clk); #1; release dut.u_axi_sub.reg_r_cnt;
      end else if (inj_tgt == 29) begin
        inj_dat = dut.u_axi_sub.reg_r_h_data ^ (DW'(1) << inj_bit);
        force dut.u_axi_sub.reg_r_h_data = inj_dat; @(posedge clk); #1; release dut.u_axi_sub.reg_r_h_data;
      end else begin
        inj_dat = dut.o_axi_rdata ^ (DW'(1) << inj_bit);
        force dut.o_axi_rdata = inj_dat; @(posedge clk); #1; release dut.o_axi_rdata;
      end
      n_inj = n_inj + 1;
    end
    // Permanent faults of the outputs of the first AXI subordinate, from the first beat to the end of the read burst (TEST-060)
    if (inj_req != 0 && (inj_tgt == 32 || inj_tgt == 33)) begin
      @(posedge clk); #1; while (!rvalid) begin @(posedge clk); #1; end
      c_diff = -1; c_alm = -1;
      if (inj_tgt == 32) force dut.o_axi_rdata[9] = 1'b1;
      else               force dut.o_axi_rresp = 2'b00;
      while (!(rvalid && rready && rlast)) begin @(posedge clk); #1; end
      @(posedge clk); #1;
      if (inj_tgt == 32) release dut.o_axi_rdata[9];
      else               release dut.o_axi_rresp;
      n_inj = n_inj + 1;
    end
    if (inj_req != 0 && inj_tgt == 31) begin
      @(posedge clk); #1; while (!(wvalid && wready)) begin @(posedge clk); #1; end
      c_diff = -1; c_alm = -1; inj_c8 = 8'(dut.u_axi_sub.reg_w_ctx) ^ 8'd1;
      force dut.u_axi_sub.reg_w_ctx = inj_c8[$bits(dut.u_axi_sub.reg_w_ctx)-1:0]; @(posedge clk); #1; release dut.u_axi_sub.reg_w_ctx;
      n_inj = n_inj + 1;
    end
  end

  // Memory targets: 8 context memory word of context 0, 9 all entries of the input FIFO of context 0,
  // 10 all entries of the output FIFO of context 0. The flip is applied inj_dly cycles after the request.
  reg [3359:0] inj_mem;
  generate
    if (EPAR != 0) begin : g_inj_mem
      reg [$bits(dut.u_ctxmem.reg_par[0])-1:0] old_chk;
      always @(inj_req) begin
        if (inj_req != 0 && inj_tgt == 8) begin
          repeat (inj_dly) @(posedge clk); #1;
          inj_mem = {{(3360-LPSTW){1'b0}}, dut.u_ctxmem.reg_mem[0]} ^ (3360'(inj_msk) << inj_bit);
          force dut.u_ctxmem.reg_mem[0] = inj_mem[LPSTW-1:0]; @(posedge clk); #1; release dut.u_ctxmem.reg_mem[0];
          n_inj = n_inj + 1;
        end
        if (inj_req != 0 && inj_tgt == 22) begin
          @(negedge clk); while (!(dut.w_wra_en && (dut.w_wra_ctx == 0))) @(negedge clk);
          old_mem = dut.u_ctxmem.reg_mem[0]; old_chk = dut.u_ctxmem.reg_par[0]; @(posedge clk); #1;
          force dut.u_ctxmem.reg_mem[0] = old_mem; force dut.u_ctxmem.reg_par[0] = old_chk; @(posedge clk); #1;
          release dut.u_ctxmem.reg_mem[0]; release dut.u_ctxmem.reg_par[0];
          n_inj = n_inj + 1;
        end
      end
      for (genvar gi = 0; gi < IND; gi++) begin : g_in
        reg [DW+CHKW-1:0] w;
        always @(inj_req) begin
          if (inj_req != 0 && inj_tgt == 9) begin
            repeat (inj_dly) @(posedge clk); #1;
            w = dut.u_in_fifo.gen_fifo[0].u_fifo.u_vlsit_sfifo_mem.gen_array.reg_mem[gi] ^ ((DW+CHKW)'(inj_msk) << inj_bit);
            force dut.u_in_fifo.gen_fifo[0].u_fifo.u_vlsit_sfifo_mem.gen_array.reg_mem[gi] = w; @(posedge clk); #1;
            release dut.u_in_fifo.gen_fifo[0].u_fifo.u_vlsit_sfifo_mem.gen_array.reg_mem[gi];
            if (gi == 0) n_inj = n_inj + 1;
          end
        end
      end
      for (genvar go = 0; go < OUTD; go++) begin : g_out
        reg [DW+CHKW-1:0] w;
        always @(inj_req) begin
          if (inj_req != 0 && inj_tgt == 10) begin
            repeat (inj_dly) @(posedge clk); #1;
            w = dut.u_out_fifo.gen_fifo[0].u_fifo.u_vlsit_sfifo_mem.gen_array.reg_mem[go] ^ ((DW+CHKW)'(inj_msk) << inj_bit);
            force dut.u_out_fifo.gen_fifo[0].u_fifo.u_vlsit_sfifo_mem.gen_array.reg_mem[go] = w; @(posedge clk); #1;
            release dut.u_out_fifo.gen_fifo[0].u_fifo.u_vlsit_sfifo_mem.gen_array.reg_mem[go];
            if (go == 0) n_inj = n_inj + 1;
          end
        end
      end
    end
  endgenerate

  // Observation of the masked core (class 10 assertions and the share statistics)
  logic mk_run = 0, mk_s1nz = 0, mk_plain_run = 0, mk_s1z = 0, rnd_chg = 0, mk_start = 0, mk_use = 0, mk_use_seeded = 0;
  real hw_sum [0:1][0:47][0:1];
  real hw_sq  [0:1][0:47][0:1];
  integer hw_n [0:1][0:47];
  integer hwgrp = 2;
  generate
    if ((ALG[11:6] != 6'b000000) && (MASK != 0)) begin : g_mon
      reg [1599:0] rnd_prev;
      integer idx, g, k2;
      initial begin
        for (g = 0; g < 2; g++) for (k2 = 0; k2 < 48; k2++) begin hw_n[g][k2] = 0; hw_sum[g][k2][0] = 0; hw_sum[g][k2][1] = 0; hw_sq[g][k2][0] = 0; hw_sq[g][k2][1] = 0; end
      end
      always @(posedge clk) begin
        mk_run       <= dut.gen_kec_dom.u_keccak.reg_run && dut.w_mask_en && !dut.w_kec_start;
        mk_plain_run <= dut.gen_kec_dom.u_keccak.reg_run && !dut.w_mask_en && !dut.w_kec_start;
        mk_s1nz      <= (dut.gen_kec_dom.u_keccak.reg_s1 != '0);
        mk_s1z       <= (dut.gen_kec_dom.u_keccak.reg_s1 == '0);
        mk_start     <= dut.w_kec_start && dut.w_mask_en;
        mk_use       <= dut.w_mask_en && (dut.w_kec_start || (dut.gen_kec_dom.u_keccak.reg_run && !dut.gen_kec_dom.u_keccak.reg_ph));
        mk_use_seeded <= dut.w_seeded;
        rnd_chg      <= (dut.w_rnd != rnd_prev);
        rnd_prev     <= dut.w_rnd;
        if (dut.gen_kec_dom.u_keccak.reg_run && (hwgrp < 2)) begin
          idx = dut.gen_kec_dom.u_keccak.reg_cnt * 2 + (dut.gen_kec_dom.u_keccak.reg_ph ? 1 : 0);
          hw_n[hwgrp][idx] = hw_n[hwgrp][idx] + 1;
          hw_sum[hwgrp][idx][0] = hw_sum[hwgrp][idx][0] + $countones(dut.gen_kec_dom.u_keccak.reg_s0);
          hw_sq[hwgrp][idx][0]  = hw_sq[hwgrp][idx][0] + $countones(dut.gen_kec_dom.u_keccak.reg_s0) * $countones(dut.gen_kec_dom.u_keccak.reg_s0);
          hw_sum[hwgrp][idx][1] = hw_sum[hwgrp][idx][1] + $countones(dut.gen_kec_dom.u_keccak.reg_s1);
          hw_sq[hwgrp][idx][1]  = hw_sq[hwgrp][idx][1] + $countones(dut.gen_kec_dom.u_keccak.reg_s1) * $countones(dut.gen_kec_dom.u_keccak.reg_s1);
        end
      end
    end
  endgenerate

  sha_checkers #(.DW(DW), .CTXN(CTXN), .DMA(DMA), .FMAX((IND > OUTD) ? IND : OUTD)) u_chk (
    .i_clk(clk), .i_rst_n(rst_core_n), .i_pclk(clkapb), .i_presetn(rst_apb_n),
    .i_psel(psel), .i_penable(penable), .i_pwrite(pwrite), .i_paddr(paddr), .i_pwdata(pwdata), .i_pstrb(pstrb),
    .i_pprot(pprot), .i_pready(pready), .i_pslverr(pslverr), .i_prdata(prdata),
    .i_protect_en(protect_en), .i_slverr_en(slverr_en), .i_mask_apb_pstrb_rd(mask_pstrb_rd),
    .i_awvalid(awvalid), .i_awready(awready), .i_awid(awid), .i_awaddr(awaddr), .i_awlen(awlen), .i_awsize(awsize), .i_awburst(awburst),
    .i_wvalid(wvalid), .i_wready(wready), .i_wdata(wdata), .i_wstrb(wstrb), .i_wlast(wlast),
    .i_bvalid(bvalid), .i_bready(bready), .i_bid(bid), .i_bresp(bresp),
    .i_arvalid(arvalid), .i_arready(arready), .i_arid(arid), .i_araddr(araddr), .i_arlen(arlen), .i_arsize(arsize), .i_arburst(arburst),
    .i_rvalid(rvalid), .i_rready(rready), .i_rid(rid), .i_rdata(rdata), .i_rresp(rresp), .i_rlast(rlast),
    .i_mask_axi_stim(mask_axi_stim),
    .i_ctx_cst(obs_cst), .i_ctx_abs(obs_abs), .i_rd_udf(dut.w_ev_udf), .i_ev_cdone(dut.w_ev_cdone), .i_out_ok(obs_out_ok), .i_push_en(obs_push), .i_core_starts(obs_starts),
    .i_irq(irq), .i_irq_sts_or(obs_irq_or), .i_alarm(alarm),
    .i_dma_in_req(dma_in_req), .i_dma_in_ack(dma_in_ack), .i_dma_out_req(dma_out_req), .i_dma_out_ack(dma_out_ack),
    .i_zero_en(ZERO != 0), .i_fifo_clr(dut.w_clr_ctx), .i_fifo_push({dut.u_out_fifo.w_push_ok, dut.u_in_fifo.w_push_ok}), .i_fifo_zero({obs_fz_out, obs_fz_in}),
    .i_ctx_mem_zero(obs_memz), .i_core_zero(obs_core_zero), .i_core_idle(obs_core_idle), .i_inflight(obs_inflight),
    .i_lock(dut.w_lock), .i_gate(dut.w_gate), .i_ev_flt(dut.w_ev_flt), .i_sec_resp(dut.w_sec_resp | (((EON != 0) && ((EDUP != 0) || (EPAR != 0) || (FREDO != 0))) ? 4'hB : 4'h0)), .i_srst_ack(dut.w_ack_srst),
    .i_mk_run(mk_run), .i_mk_s1nz(mk_s1nz), .i_mk_plain_run(mk_plain_run), .i_mk_s1z(mk_s1z), .i_rnd_chg(rnd_chg),
    .i_mk_start(mk_start), .i_seeded(dut.w_seeded), .i_ev_ent(dut.w_ev_ent), .i_ent_req(ent_req),
    .i_mk_use(mk_use), .i_mk_use_seeded(mk_use_seeded),
    .i_dma_en(dut.w_ctrl_dmaen && (DMA != 0)), .i_dma_burst(dut.w_dmac_burst), .i_dma_tmo(dut.w_dmac_tmo), .i_dma_sel(dut.w_ctrl_ctxsel),
    .i_dma_in_lvl(dut.w_in_lvl), .i_dma_out_lvl(dut.w_out_lvl), .i_dma_out_act(dut.w_out_act), .i_dma_depth(IND),
    .i_dma_push(dut.w_in_push_en), .i_dma_push_ctx(4'(dut.w_in_push_ctx)),
    .i_dma_pop(dut.w_out_pop_en), .i_dma_beat(dut.w_out_beat), .i_dma_pop_ctx(4'(dut.w_out_pop_ctx)),
    .i_dma_wipe(dut.w_ack_srst || dut.w_wipe),
    .i_dma_kill((dut.w_ack_abort || (dut.w_ack_clear && (ZERO != 0))) && !dut.w_lock)
  );

  // ---------------------------------------------------------------------------------------------
  // Models: DMA controller (4-phase responder), random back pressure, cycle counter
  // interaction coverage and progress checks of every block (R-330, R-331)
  reg [3:0] last_rctx = 0;
  sha_inter_cov #(.CTXN(CTXN), .IND(IND), .OUTD(OUTD), .DW(DW), .MASK(MASK), .ASYNC(ASYNC), .RATIO(5.0 / APBH)) u_ic (.clk(clk), .rst_n(rst_core_n), .off((n_inj != 0) || (n_flt != 0)));

  integer dma_dly = 3;
  integer dma_man = 0;                 // 1: the DMA controller model acknowledges only when the script asks (waitin, waitout)
  reg go_in = 0, go_out = 0;
  reg raw_in = 0, raw_out = 0;         // dma_man = 2: the script drives the acknowledges (ackraw)
  integer n_in_req = 0, n_out_req = 0;
  integer bp = 0;
  // review tests (gen_review.py): RREADY held low by rhold, one background burst, RDATA changes of a waiting beat
  integer rhold = 0, bg_busy = 0, n_unst = 0;
  reg [1:0] bg_bresp = 0;
  logic pw = 0; logic [DW-1:0] pd = 0;
  always @(posedge clk) begin
    if (pw && rvalid && (rdata !== pd)) begin n_unst = n_unst + 1; $display("UNSTABLE RDATA %h -> %h while RREADY=0 @%0t", pd, rdata, $time); end
    pw <= rvalid && !rready; pd <= rdata;
  end
  always @(posedge clk) cyc = cyc + 1;
  always begin : p_dma_in
    @(posedge clk);
    if (dma_in_req && !dma_in_ack && (dma_man == 0 || go_in)) begin repeat (dma_dly) @(posedge clk); dma_in_ack <= 1; n_in_req = n_in_req + 1; end
    if (dma_man == 2) dma_in_ack <= raw_in;
    else if (!dma_in_req && dma_in_ack) begin repeat (2) @(posedge clk); dma_in_ack <= 0; end
  end
  always begin : p_dma_out
    @(posedge clk);
    if (dma_out_req && !dma_out_ack && (dma_man == 0 || go_out)) begin repeat (dma_dly) @(posedge clk); dma_out_ack <= 1; n_out_req = n_out_req + 1; end
    if (dma_man == 2) dma_out_ack <= raw_out;
    else if (!dma_out_req && dma_out_ack) begin repeat (2) @(posedge clk); dma_out_ack <= 0; end
  end
  always @(posedge clk) begin
    if (bp != 0) begin bready <= ($urandom % 3) != 0; rready <= ($urandom % 3) != 0; end
    else begin bready <= 1'b1; rready <= (rhold == 0); end
  end

  // ---------------------------------------------------------------------------------------------
  // Scoreboard
  integer sb_pass = 0, sb_fail = 0;
  string  cur_tag = "none";
  task automatic sb(input bit ok, input string what);
    if (ok) sb_pass = sb_pass + 1;
    else begin sb_fail = sb_fail + 1; $display("SB FAIL [%0s] %0s @%0t", cur_tag, what, $time); end
  endtask

  // Both copies of the fault logic reach the same verdict in every cycle (DEC-048). The outputs of the
  // copies are added, so a copy that is connected wrongly is hidden by the other one everywhere else.
  // Not compared: the recompute compare (exists once) and the cycles with a self-test bit set.
  generate
    if (EDUP != 0) begin : g_flt_copies
      logic [17:0] sel_q;              // self-test bits at the last clock edge: the registered sequencer compare depends on them
      logic srst_df = 1'b0;            // the two soft reset acknowledges differed at the last clock edge (target 19)
      always @(posedge clk) begin sel_q <= dut.w_ftst_sel; srst_df <= (dut.w_ack_srst !== dut.w_ack_srst_b); end
      always @(negedge clk) if (rst_core_n && (dut.w_ftst_sel == 18'd0) && (dut.w_ack_srst === dut.w_ack_srst_b) && !srst_df) begin
        if (dut.u_fault.w_mm_dup   !== dut.gen_fault_b.u_fault_b.w_mm_dup)   sb(1'b0, "fault_copies_differ_core_compare");
        if ((sel_q == 18'd0) && (dut.u_fault.reg_mm_seq !== dut.gen_fault_b.u_fault_b.reg_mm_seq)) sb(1'b0, "fault_copies_differ_sequencer_compare");
        if (dut.u_fault.w_par_hit  !== dut.gen_fault_b.u_fault_b.w_par_hit)  sb(1'b0, "fault_copies_differ_parity");
      end
      if (ASIL == 2) begin : g_dup2
        always @(negedge clk) if (rst_core_n && (dut.w_ftst_sel == 18'd0) && (sel_q == 18'd0) && !srst_df && (dut.w_ack_srst === dut.w_ack_srst_b)) begin
          if (dut.u_fault.gen_dup2.reg_mm_outp !== dut.gen_fault_b.u_fault_b.gen_dup2.reg_mm_outp) sb(1'b0, "fault_copies_differ_digest_selection");
          if (dut.u_fault.gen_dup2.reg_mm_axi  !== dut.gen_fault_b.u_fault_b.gen_dup2.reg_mm_axi)  sb(1'b0, "fault_copies_differ_axi");
        end
      end
    end
  endgenerate

  // ---------------------------------------------------------------------------------------------
  // Bus models
  reg [DW-1:0] mem [0:255];
  reg [DW-1:0] rbuf [0:2047];
  integer rn = 0;
  reg [DW/8-1:0] strbv = '1;
  reg winbit = 0, rwinbit = 1;
  reg [1:0] burstv = 1, rburstv = 1;
  integer wsizev = -1, rsizev = -1;
  reg [3:0] awidv = 0;
  reg [1:0] last_bresp = 0;
  reg [1:0] rresp_acc = 0;
  reg [3:0] pstrbw = 4'hF, pstrbr = 4'h0;
  reg [DW/8-1:0] strbl = '1;
  reg strbl_en = 0;
  reg [10:0] woff = 0;                    // command woff: offset of the write bursts inside the message window
  integer strbk = -1;                     // command strbk: beat that gets the strobe of strbl, -1 = the last one
  reg [1:0] rrsp [0:2047];                // response of each word in rbuf

  task automatic apbw(input [15:0] a, input [31:0] d);
    begin
      @(posedge clkapb); #1 psel = 1; pwrite = 1; paddr = a; pwdata = d; pstrb = pstrbw; penable = 0;
      @(posedge clkapb); #1 penable = 1;
      @(posedge clkapb); while (!pready) @(posedge clkapb);
      #1 psel = 0; penable = 0; pwrite = 0; pstrb = 0;
    end
  endtask
  reg slverr_seen = 0;
  task automatic apbr(input [15:0] a, output [31:0] d);
    begin
      @(posedge clkapb); #1 psel = 1; pwrite = 0; paddr = a; pstrb = pstrbr; mask_pstrb_rd = (pstrbr != 0); penable = 0;
      @(posedge clkapb); #1 penable = 1;
      @(posedge clkapb); while (!pready) @(posedge clkapb);
      d = prdata; slverr_seen = pslverr;
      #1 psel = 0; penable = 0; pstrb = 0; mask_pstrb_rd = 0;
    end
  endtask

  task automatic axiw(input [3:0] ctx, input integer n);
    integer i, gap;
    begin
      @(posedge clk);
      if (bp != 0) repeat ($urandom % 3) @(posedge clk);
      #1 awvalid = 1; awaddr = {ctx, winbit, woff}; awid = awidv; awlen = n - 1;
      awsize = (wsizev < 0) ? LWB[2:0] : wsizev[2:0]; awburst = burstv;
      mask_axi_stim = (burstv != 2'b01 && burstv != 2'b00) || (wsizev >= 0);
      @(posedge clk); while (!awready) @(posedge clk);
      #1 awvalid = 0;
      for (i = 0; i < n; i = i + 1) begin
        if (bp != 0) begin gap = $urandom % 3; if (gap != 0) begin #1 wvalid = 0; repeat (gap) @(posedge clk); end end
        #1 wvalid = 1; wdata = mem[i]; wlast = (i == n - 1); wstrb = (strbl_en && i == ((strbk < 0) ? n - 1 : strbk)) ? strbl : strbv;
        @(posedge clk); while (!wready) @(posedge clk);
      end
      #1 wvalid = 0; wlast = 0;
      while (!bvalid) @(posedge clk);
      last_bresp = bresp;
      @(posedge clk);
      mask_axi_stim = 0;
    end
  endtask

  task automatic axir(input [3:0] ctx, input integer n);
    integer i;
    begin
      last_rctx = ctx;
      @(posedge clk);
      #1 arvalid = 1; araddr = {ctx, rwinbit, 11'h000}; arid = awidv; arlen = n - 1;
      arsize = (rsizev < 0) ? LWB[2:0] : rsizev[2:0]; arburst = rburstv;
      mask_axi_stim = (rburstv != 2'b01 && rburstv != 2'b00) || (rsizev >= 0);
      @(posedge clk); while (!arready) @(posedge clk);
      #1 arvalid = 0;
      rresp_acc = 0;
      // A hardware reset ends the burst, so that a background read (axirbg) does not count beats of a later read.
      for (i = 0; i < n; i = i + 1) begin
        @(posedge clk); while (!(rvalid && rready) && rst_core_n) @(posedge clk);
        if (!rst_core_n) i = n;
        else begin
          if (rn < 2048) begin rbuf[rn] = rdata; rrsp[rn] = rresp; end
          rn = rn + 1;
          rresp_acc = rresp_acc | rresp;
        end
      end
      @(posedge clk);
      mask_axi_stim = 0;
    end
  endtask

  // Two read bursts back to back: the second address waits while the first burst is open (AXI stall rules)
  task automatic axir2(input [3:0] ctx, input integer n1, input integer n2);
    integer i;
    begin
      @(posedge clk);
      #1 arvalid = 1; araddr = {ctx, rwinbit, 11'h000}; arid = awidv; arlen = n1 - 1; arsize = LWB[2:0]; arburst = rburstv;
      @(posedge clk); while (!arready) @(posedge clk);
      #1 araddr = {ctx, rwinbit, 11'h000}; arid = awidv + 4'd1; arlen = n2 - 1;      // second address, held until accepted
      rresp_acc = 0;
      for (i = 0; i < n1; i = i + 1) begin
        @(posedge clk); while (!(rvalid && rready)) @(posedge clk);
        if (rn < 2048) rbuf[rn] = rdata;
        rn = rn + 1; rresp_acc = rresp_acc | rresp;
      end
      while (!arready) @(posedge clk);
      #1 arvalid = 0;
      for (i = 0; i < n2; i = i + 1) begin
        @(posedge clk); while (!(rvalid && rready)) @(posedge clk);
        if (rn < 2048) rbuf[rn] = rdata;
        rn = rn + 1; rresp_acc = rresp_acc | rresp;
      end
      @(posedge clk);
    end
  endtask

  // Stream with the pattern of scripts/vec_lib.py: lane j of word i = i * 9E3779B1 + j * 85EBCA6B + seed
  function automatic [DW-1:0] f_pat(input integer idx, input integer seed);
    reg [DW-1:0] w;
    reg [31:0] ln;
    begin
      w = '0;
      for (int j = 0; j < (DW / 32); j++) begin
        ln = 32'(idx) * 32'h9E3779B1 + 32'(j) * 32'h85EBCA6B + 32'(seed);
        w[32*j +: 32] = ln;
      end
      f_pat = w;
    end
  endfunction

  task automatic stream(input [3:0] ctx, input integer nwords, input integer seed);
    integer sent, n, i;
    begin
      sent = 0;
      while (sent < nwords) begin
        n = (nwords - sent > 256) ? 256 : (nwords - sent);
        @(posedge clk);
        #1 awvalid = 1; awaddr = {ctx, 1'b0, 11'h000}; awid = 0; awlen = n - 1; awsize = LWB[2:0]; awburst = 2'b01;
        @(posedge clk); while (!awready) @(posedge clk);
        #1 awvalid = 0;
        for (i = 0; i < n; i = i + 1) begin
          #1 wvalid = 1; wdata = f_pat(sent + i, seed); wlast = (i == n - 1); wstrb = '1;
          @(posedge clk); while (!wready) @(posedge clk);
        end
        #1 wvalid = 0; wlast = 0;
        while (!bvalid) @(posedge clk);
        if (bresp != 2'b00) sb(1'b0, "stream write response not OKAY");
        @(posedge clk);
        sent = sent + n;
      end
    end
  endtask

  task automatic do_reset(input integer which, input integer ncyc);   // 1 core, 2 apb, 3 both
    begin
      #1;
      awvalid = 0; wvalid = 0; arvalid = 0; psel = 0; penable = 0;
      if (which[0]) rst_core_n = 0;
      if (which[1]) rst_apb_n = 0;
      repeat (ncyc) @(posedge clk);
      #1;
      if (which[0]) rst_core_n = 1;
      if (which[1]) rst_apb_n = 1;
      repeat (8) @(posedge clk);
    end
  endtask

  // ---------------------------------------------------------------------------------------------
  // Script interpreter
  // background bursts of the commands axiwbg and axirbg: the script goes on while they run
  task automatic axiwp(input [3:0] ctx, input integer n);
    integer i;
    begin
      @(posedge clk); #1 awvalid = 1; awaddr = {ctx, 1'b0, 11'h000}; awlen = n - 1; awsize = LWB[2:0]; awburst = 2'b01;
      @(posedge clk); while (!awready) @(posedge clk);
      #1 awvalid = 0;
      for (i = 0; i < n; i = i + 1) begin
        #1 wvalid = 1; wdata = f_pat(i, 7); wlast = (i == n - 1); wstrb = '1;
        @(posedge clk); while (!wready) @(posedge clk);
      end
      #1 wvalid = 0; wlast = 0;
      while (!bvalid) @(posedge clk);
      bg_bresp = bresp; @(posedge clk); bg_busy = 0;
    end
  endtask
  task automatic axirp(input [3:0] ctx, input integer n);
    begin axir(ctx, n); bg_busy = 0; end
  endtask
  integer fd, r, nw, i, k, cyc0, cyc1, perf_c0, ctxn, timeout, nbytes, nexp;
  reg [255:0] cmd;
  reg [1023:0] sarg;
  reg [31:0] a32, d32, v32, m32;
  reg [DW-1:0] wv, expw;
  string vecname, runname, vecdir;
  integer cov_n = 0;
  integer errs;
  string  vcdname;

  task automatic run_script(input string fn);
    integer fdl;
    begin
      fdl = $fopen(fn, "r");
      if (fdl == 0) begin $display("TB-ERROR cannot open %0s", fn); sb(1'b0, {"vector file not found: ", fn}); end
      else begin
    while (!$feof(fdl)) begin
      r = $fscanf(fdl, "%s", cmd);
      if (r == 1) begin
        case (cmd)
          "end": begin end
          "include": begin r = $fscanf(fdl, "%s", sarg); run_script({vecdir, "/", $sformatf("%0s", sarg)}); end
          "tag": begin r = $fscanf(fdl, "%s", sarg); cur_tag = $sformatf("%0s", sarg); end
          "apbw": begin r = $fscanf(fdl, "%h %h", a32, d32); apbw(a32[15:0], d32); end
          "apbr": begin r = $fscanf(fdl, "%h", a32); apbr(a32[15:0], v32); $display("APBR %h %h err=%0d", a32, v32, slverr_seen); end
          "chka": begin
            r = $fscanf(fdl, "%h %h %h", a32, m32, d32);
            apbr(a32[15:0], v32);
            // The vectors are shared by all levels: they hold sha_cap0 of level 0, the field asil follows the parameter of the build.
            if (a32 == 32'd0) d32 = d32 | ((32'(ASIL) << 26) & m32);
            sb((v32 & m32) === d32, $sformatf("APB read %h = %h, expected %h under mask %h", a32, v32, d32, m32));
          end
          "chkaif": begin   // register read whose expected value depends on PARA_CSR_ASYNC (value if async, value if tied)
            r = $fscanf(fdl, "%h %h %h %h", a32, m32, d32, v32);
            apbr(a32[15:0], cyc1);
            sb((cyc1 & m32) === (ASYNC != 0 ? d32 : v32), $sformatf("APB read %h = %h, expected %h (PARA_CSR_ASYNC=%0d)", a32, cyc1, (ASYNC != 0 ? d32 : v32), ASYNC));
          end
          "chkerr": begin   // last APB access: PSLVERR expected value
            r = $fscanf(fdl, "%d", ctxn);
            sb(slverr_seen === ctxn[0], $sformatf("PSLVERR = %0d, expected %0d", slverr_seen, ctxn[0]));
          end
          "apbwerr": begin   // write, then PSLVERR expected value
            r = $fscanf(fdl, "%h %h %d", a32, d32, ctxn);
            @(posedge clkapb); #1 psel = 1; pwrite = 1; paddr = a32[15:0]; pwdata = d32; pstrb = pstrbw; penable = 0;
            @(posedge clkapb); #1 penable = 1;
            @(posedge clkapb); while (!pready) @(posedge clkapb);
            slverr_seen = pslverr;
            #1 psel = 0; penable = 0; pwrite = 0; pstrb = 0;
            sb(slverr_seen === ctxn[0], $sformatf("write %h PSLVERR = %0d, expected %0d", a32, slverr_seen, ctxn[0]));
          end
          "poll": begin
            r = $fscanf(fdl, "%h %h %h %d", a32, m32, d32, timeout);
            cyc0 = 0; apbr(a32[15:0], v32);
            while (((v32 & m32) != d32) && cyc0 < timeout) begin apbr(a32[15:0], v32); cyc0 = cyc0 + 1; end
            sb(cyc0 < timeout, $sformatf("poll %h mask %h value %h timeout", a32, m32, d32));
          end
          "waitlvl": begin   // poll sha_lvl.outlvl >= n
            r = $fscanf(fdl, "%d %d", nw, timeout);
            cyc0 = 0; apbr(16'h0064, v32);
            while ((v32[31:16] < nw) && cyc0 < timeout) begin apbr(16'h0064, v32); cyc0 = cyc0 + 1; end
            sb(cyc0 < timeout, $sformatf("outlvl >= %0d timeout", nw));
          end
          "axiw": begin
            r = $fscanf(fdl, "%d %d", ctxn, nw);
            for (i = 0; i < nw; i = i + 1) begin r = $fscanf(fdl, "%h", wv); mem[i] = wv; end
            axiw(ctxn[3:0], nw);
          end
          "axiwx": begin   // write burst of n words of a counting pattern, no data in the script
            r = $fscanf(fdl, "%d %d", ctxn, nw);
            for (i = 0; i < nw; i = i + 1) mem[i] = f_pat(i, 7);
            axiw(ctxn[3:0], nw);
          end
          "axir": begin r = $fscanf(fdl, "%d %d", ctxn, nw); axir(ctxn[3:0], nw); end
          "rclr": begin rn = 0; end
          "axiwbg": begin automatic int c, n; r = $fscanf(fdl, "%d %d", c, n); bg_busy = 1; fork axiwp(c[3:0], n); join_none end
          "axirbg": begin automatic int c, n; r = $fscanf(fdl, "%d %d", c, n); bg_busy = 1; fork axirp(c[3:0], n); join_none end
          "chkbg": begin r = $fscanf(fdl, "%d", ctxn); sb(bg_busy == ctxn, $sformatf("background burst busy = %0d, expected %0d (wvalid=%b wready=%b)", bg_busy, ctxn, wvalid, wready)); end
          "chkbgb": begin r = $fscanf(fdl, "%d", ctxn); sb(bg_bresp === ctxn[1:0], $sformatf("background BRESP = %0d, expected %0d", bg_bresp, ctxn[1:0])); end
          "waitbg": begin cyc0 = 0; while (bg_busy != 0 && cyc0 < 20000) begin @(posedge clk); cyc0 = cyc0 + 1; end sb(cyc0 < 20000, "background burst timeout"); end
          "rhold": begin r = $fscanf(fdl, "%d", rhold); end
          // PB-13: no message data left in the assembly buffer, the slot and the first recompute result
          "chkbuf": begin sb(dut.u_seq.reg_fe_blk === 0 && dut.u_seq.reg_pf_blk === 0 && dut.u_fault.reg_first === 0, $sformatf("message data left: assembly=%b slot=%b first=%b", |dut.u_seq.reg_fe_blk, |dut.u_seq.reg_pf_blk, |dut.u_fault.reg_first)); end
          "chkunst": begin sb(n_unst == 0, $sformatf("RDATA changed %0d time(s) while RVALID=1 and RREADY=0", n_unst)); n_unst = 0; end
          // number of nonzero words read since rclr
          "chknz": begin r = $fscanf(fdl, "%d", nw); errs = 0; for (i = 0; i < rn; i = i + 1) if (rbuf[i] !== '0) errs = errs + 1;
            for (i = 0; i < rn; i = i + 1) if (rbuf[i] !== '0) $display("NZ %h", rbuf[i]);
            sb(errs == nw, $sformatf("digest words delivered = %0d, expected %0d", errs, nw)); rn = 0; end
          "expect": begin
            r = $fscanf(fdl, "%d %d", nbytes, nexp);
            errs = 0;
            for (i = 0; i < nexp; i = i + 1) begin
              r = $fscanf(fdl, "%h", expw);
              wv = (i < rn) ? rbuf[i] : {DW{1'bx}};
              if (i == nexp - 1 && (nbytes % WB) != 0) begin
                for (k = 0; k < WB; k = k + 1)
                  if (k >= (nbytes % WB)) begin wv[8*k +: 8] = 8'h00; expw[8*k +: 8] = 8'h00; end
              end
              if (wv !== expw) errs = errs + 1;
            end
            if ((errs == 0) && (rn >= nexp) && (nexp != 0)) u_ic.credit(int'(last_rctx));
            sb((errs == 0) && (rn == nexp || rn > nexp), $sformatf("digest mismatch: %0d of %0d words differ, %0d words read", errs, nexp, rn));
            rn = 0;
          end
          "expb": begin r = $fscanf(fdl, "%d", ctxn); sb(last_bresp === ctxn[1:0], $sformatf("BRESP = %0d, expected %0d", last_bresp, ctxn[1:0])); end
          "expr": begin r = $fscanf(fdl, "%d", ctxn); sb(rresp_acc === ctxn[1:0], $sformatf("RRESP = %0d, expected %0d", rresp_acc, ctxn[1:0])); end
          "expz": begin   // all words read in the last burst are zero
            r = $fscanf(fdl, "%d", nw);
            errs = 0; for (i = 0; i < rn; i = i + 1) if (rbuf[i] !== '0) errs = errs + 1;
            sb(errs == 0 && rn >= nw, $sformatf("read data not zero: %0d nonzero of %0d", errs, rn));
            rn = 0;
          end
          "strbl": begin r = $fscanf(fdl, "%h", wv); strbl = wv[DW/8-1:0]; strbl_en = 1; end
          "strblo": begin strbl_en = 0; strbk = -1; end
          "strbk": begin r = $fscanf(fdl, "%d", strbk); end
          "woff": begin r = $fscanf(fdl, "%h", a32); woff = a32[10:0]; end
          "chkok": begin   // chkok max n words...: at most max of the words read are OKAY, not zero and different from the digest
            r = $fscanf(fdl, "%d %d", nw, nexp); errs = 0;
            for (i = 0; i < rn; i = i + 1) begin
              expw = '0;
              if (i < nexp) r = $fscanf(fdl, "%h", expw);
              if (rrsp[i] === 2'd0 && rbuf[i] !== '0 && rbuf[i] !== expw) errs = errs + 1;
            end
            sb(errs <= nw && rn >= nexp, $sformatf("wrong words returned as OKAY = %0d, limit %0d (%0d words read)", errs, nw, rn));
          end
          "chkokn": begin   // chkokn lo hi: number of the words read that are OKAY
            r = $fscanf(fdl, "%d %d", nw, k); errs = 0;
            for (i = 0; i < rn; i = i + 1) if (rrsp[i] === 2'd0) errs = errs + 1;
            sb(errs >= nw && errs <= k, $sformatf("words returned as OKAY = %0d, expected %0d to %0d", errs, nw, k));
          end
          "axir2": begin r = $fscanf(fdl, "%d %d %d", ctxn, nw, k); axir2(ctxn[3:0], nw, k); end
          "strb": begin r = $fscanf(fdl, "%h", wv); strbv = wv[DW/8-1:0]; end
          "win": begin r = $fscanf(fdl, "%d", ctxn); winbit = ctxn[0]; end
          "rwin": begin r = $fscanf(fdl, "%d", ctxn); rwinbit = ctxn[0]; end
          "burst": begin r = $fscanf(fdl, "%d", ctxn); burstv = ctxn[1:0]; end
          "rburst": begin r = $fscanf(fdl, "%d", ctxn); rburstv = ctxn[1:0]; end
          "wsize": begin r = $fscanf(fdl, "%d", wsizev); end
          "rsize": begin r = $fscanf(fdl, "%d", rsizev); end
          "awid": begin r = $fscanf(fdl, "%d", ctxn); awidv = ctxn[3:0]; end
          "pprot": begin r = $fscanf(fdl, "%d", ctxn); pprot = ctxn[2:0]; end
          "pstrbw": begin r = $fscanf(fdl, "%h", a32); pstrbw = a32[3:0]; end
          "pstrbr": begin r = $fscanf(fdl, "%h", a32); pstrbr = a32[3:0]; end
          "static": begin r = $fscanf(fdl, "%d %d", ctxn, nw); protect_en = ctxn[0]; slverr_en = nw[0]; end
          "bp": begin r = $fscanf(fdl, "%d", bp); end
          "cov": begin r = $fscanf(fdl, "%d %s", ctxn, sarg); $display("COV alg=%0d cls=%0s ctxn=%0d dw=%0d", ctxn, sarg, CTXN, DW); end
          "trig": begin   // trig s c n: wait until state s of context c begins (sha_inter_cov.sv in_state), then n cycles more
            r = $fscanf(fdl, "%d %d %d", nw, ctxn, k);
            for (i = 0; (i < 3000) && u_ic.in_state(nw, ctxn); i = i + 1) @(posedge clk);
            for (i = 0; (i < 3000) && !u_ic.in_state(nw, ctxn); i = i + 1) @(posedge clk);
            if (i == 3000) $display("TRIG-MISS %0d %0d [%0s] @%0t", nw, ctxn, cur_tag, $time);
            repeat (k) @(posedge clk);
          end
          "wait": begin r = $fscanf(fdl, "%d", nw); repeat (nw) @(posedge clk); end
          "rstc": begin r = $fscanf(fdl, "%d", nw); do_reset(ASYNC != 0 ? 1 : 3, nw); end   // PARA_CSR_ASYNC=0: the two reset ports are tied (spec 7.1)
          "rsta": begin r = $fscanf(fdl, "%d", nw); do_reset(ASYNC != 0 ? 2 : 3, nw); end
          "rstov": begin   // overlapping resets of the two domains (WF-015)
            #1; awvalid = 0; wvalid = 0; arvalid = 0; psel = 0; penable = 0;
            rst_core_n = 0; repeat (2) @(posedge clk); #1 rst_apb_n = 0; repeat (2) @(posedge clk);
            #1 rst_core_n = 1; repeat (3) @(posedge clk); #1 rst_apb_n = 1; repeat (8) @(posedge clk);
          end
          "rstb": begin r = $fscanf(fdl, "%d", nw); do_reset(3, nw); end
          "axiabort": begin   // core reset in the middle of a write burst: aw and k beats, then reset
            r = $fscanf(fdl, "%d %d %d", ctxn, nw, k);
            for (i = 0; i < nw; i = i + 1) mem[i] = f_pat(i, 3);
            @(posedge clk);
            #1 awvalid = 1; awaddr = {ctxn[3:0], 1'b0, 11'h000}; awid = awidv; awlen = nw - 1; awsize = LWB[2:0]; awburst = 2'b01;
            @(posedge clk); while (!awready) @(posedge clk);
            #1 awvalid = 0;
            for (i = 0; i < k; i = i + 1) begin
              #1 wvalid = 1; wdata = mem[i]; wlast = (i == nw - 1); wstrb = '1;
              @(posedge clk); while (!wready) @(posedge clk);
            end
            do_reset(ASYNC != 0 ? 1 : 3, 4);
            #1 wvalid = 0; wlast = 0;
          end
          "stream": begin r = $fscanf(fdl, "%d %d %d", ctxn, nw, k); stream(ctxn[3:0], nw, k); end
          "perf0": begin perf_c0 = cyc; end
          "perf1": begin r = $fscanf(fdl, "%s %d", sarg, nw); $display("PERF %0s cycles=%0d blocks=%0d", sarg, cyc - perf_c0, nw); end
          "chkirq": begin r = $fscanf(fdl, "%d", ctxn); sb(irq === ctxn[0], $sformatf("o_irq = %b, expected %0d", irq, ctxn[0])); end
          "chkalarm": begin r = $fscanf(fdl, "%d", ctxn); sb(alarm === ctxn[0], $sformatf("o_alarm = %b, expected %0d", alarm, ctxn[0])); end
          "dmadly": begin r = $fscanf(fdl, "%d", dma_dly); end
          "ackraw": begin r = $fscanf(fdl, "%d %d", nw, ctxn); raw_in = nw[0]; raw_out = ctxn[0]; repeat (3) @(posedge clk); end
          "dmaman": begin r = $fscanf(fdl, "%d", dma_man); end
          "waitin": begin
            cyc0 = 0; while (!dma_in_req && cyc0 < 20000) begin @(posedge clk); cyc0 = cyc0 + 1; end
            sb(cyc0 < 20000, "DMA input request timeout");
            go_in = 1;
            cyc0 = 0; while ((dma_in_req || !dma_in_ack) && cyc0 < 20000) begin @(posedge clk); cyc0 = cyc0 + 1; end
            go_in = 0; @(posedge clk);
          end
          "waitout": begin
            cyc0 = 0; while (!dma_out_req && cyc0 < 40000) begin @(posedge clk); cyc0 = cyc0 + 1; end
            sb(cyc0 < 40000, "DMA output request timeout");
            go_out = 1;
            cyc0 = 0; while ((dma_out_req || !dma_out_ack) && cyc0 < 20000) begin @(posedge clk); cyc0 = cyc0 + 1; end
            go_out = 0; @(posedge clk);
          end
          "inj": begin   // inj target delay bit: a bit flip of a core register, delay cycles after the core starts
            r = $fscanf(fdl, "%d %d %d", inj_tgt, inj_dly, inj_bit);
            inj_snap = n_inj;
            inj_req = inj_req + 1;
          end
          "injm": begin r = $fscanf(fdl, "%h", a32); inj_msk = a32[7:0]; end
          "chklat": begin r = $fscanf(fdl, "%d", nw); sb(c_diff >= 0 && c_alm >= c_diff && (c_alm - c_diff) <= nw, $sformatf("alarm latency: first difference at cycle %0d, alarm at cycle %0d, limit %0d", c_diff, c_alm, nw)); end
          "chkinj_inc": begin sb(n_inj == inj_snap + 1, $sformatf("injection did not happen: n_inj = %0d, snapshot %0d", n_inj, inj_snap)); end
          "chkflt": begin r = $fscanf(fdl, "%d", ctxn); sb(n_flt == ctxn, $sformatf("fault events = %0d, expected %0d", n_flt, ctxn)); end
          "chkinj": begin r = $fscanf(fdl, "%d", ctxn); sb(n_inj == ctxn, $sformatf("injections done = %0d, expected %0d", n_inj, ctxn)); end
          "ctot": begin
            // TEST-008: presets the byte counter of a context near the limit 2^61 - 1 (the limit itself cannot be shortened)
            r = $fscanf(fdl, "%d %h", nw, ctot_v);
            ctot_all = dut.u_seq.reg_ctot; ctot_all[63:0] = ctot_v;                 // context 0 only
            @(negedge clk); force dut.u_seq.w_ctot_nxt = ctot_all; @(posedge clk); #1; release dut.u_seq.w_ctot_nxt;
          end
          "hwgrp": begin r = $fscanf(fdl, "%d", hwgrp); end
          "hwdump": begin
            for (int gg = 0; gg < 2; gg++)
              for (int kk = 0; kk < 48; kk++)
                $display("HW %0d %0d %0d %0f %0f %0f %0f", gg, kk, hw_n[gg][kk], hw_sum[gg][kk][0], hw_sq[gg][kk][0], hw_sum[gg][kk][1], hw_sq[gg][kk][1]);
          end
          "entdly": begin r = $fscanf(fdl, "%d", ent_dly); end
          "chkfz": begin   // both FIFO storages of a context hold only zero (after a clear, before the next push)
            r = $fscanf(fdl, "%d", ctxn); @(negedge clk); #1;
            sb(obs_fpend_in[ctxn] && obs_fpend_out[ctxn] && obs_fz_in[ctxn] && obs_fz_out[ctxn],
               $sformatf("FIFO storage of context %0d: input cleared=%b zero=%b, output cleared=%b zero=%b", ctxn,
                         obs_fpend_in[ctxn], obs_fz_in[ctxn], obs_fpend_out[ctxn], obs_fz_out[ctxn]));
          end
          "chkcz": begin r = $fscanf(fdl, "%d", ctxn); sb(obs_core_zero === ctxn[0], $sformatf("core registers zero = %b, expected %0d", obs_core_zero, ctxn[0])); end
          "chkreq": begin r = $fscanf(fdl, "%d %d", nw, ctxn); sb(dma_in_req === nw[0] && dma_out_req === ctxn[0], $sformatf("DMA requests in=%b out=%b, expected in=%0d out=%0d", dma_in_req, dma_out_req, nw[0], ctxn[0])); end
          "chkdmaeq": begin r = $fscanf(fdl, "%d %d", nw, ctxn); sb(n_in_req == nw && n_out_req == ctxn, $sformatf("DMA requests in=%0d out=%0d, expected in=%0d out=%0d", n_in_req, n_out_req, nw, ctxn)); end
          "chkdma": begin r = $fscanf(fdl, "%d %d", nw, ctxn); sb(n_in_req >= nw && n_out_req >= ctxn, $sformatf("DMA requests in=%0d out=%0d", n_in_req, n_out_req)); end
          default: begin $display("TB-ERROR unknown command %0s", cmd); sb(1'b0, "unknown command"); end
        endcase
      end
    end
        $fclose(fdl);
      end
    end
  endtask

  initial begin
    if (!$value$plusargs("VEC=%s", vecname)) vecname = "script.txt";
    if (!$value$plusargs("NAME=%s", runname)) runname = "run";
    if (!$value$plusargs("VECDIR=%s", vecdir)) vecdir = ".";
    if ($value$plusargs("SEED=%d", k)) k = $urandom(k);
`ifdef VLSIT_SYNTHESIS
    $display("SIM-BRANCH: synthesis");
`else
    if (!$value$plusargs("AFIFO_MSYNC_SEED=%d", k)) k = 1;
    $display("SIM-BRANCH: metastable seed=%0d", k);
`endif
    if ($value$plusargs("VCD=%s", vcdname)) begin
      $dumpfile(vcdname);
      $dumpvars(0, tb_sha_top.dut);
      $dumpvars(0, tb_sha_top.clk);
    end
    $display("TB-CONFIG name=%0s DW=%0d CTXN=%0d ALG=%03h U256=%0d U512=%0d UKEC=%0d DMA=%0d ASYNC=%0d APBH=%0f ZERO=%0d",
             runname, DW, CTXN, ALG, U256, U512, UKEC, DMA, ASYNC, APBH, ZERO);
    #50; rst_core_n = 1; rst_apb_n = 1;
    repeat (40) @(posedge clk);
    run_script(vecname);
    repeat (20) @(posedge clk);
    $display("OUTHASH core=%016x apb=%016x", outhash, apbhash);
    $display("TB-RESULT name=%0s scoreboard pass=%0d fail=%0d cycles=%0d", runname, sb_pass, sb_fail, cyc);
    r = u_chk.report(1);
    r = r + u_ic.report();
    if (sb_fail != 0 || r != 0) $display("TB FAIL");
    else $display("TB PASS");
    $finish;
  end

  integer tmo_ns = 400000000;
  initial begin
    if ($value$plusargs("TIMEOUT_NS=%d", tmo_ns)) ;
    #(tmo_ns);
    $display("TB-ERROR global timeout at script tag %0s", cur_tag);
    sb(1'b0, "global timeout");
    r = u_chk.report(1);
    $display("TB FAIL");
    $finish;
  end
endmodule
