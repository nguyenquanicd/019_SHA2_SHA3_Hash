/*
 * Project      : VLSIT Common RTL library
 * Author       : Nguyen Quan and Claude Sonnet 5.5 (user)
 * AI Flow      : VLSIT RTL Generator AI Automation Flow
 * AI Flow Page : https://github.com/nguyenquanicd/VLSIT_RTL_Generator_AI_Model
 * Date         : 2026-11-09
 * Description  : AXI4 subordinate of the SHA2 and SHA3 hash IP (REF-006, 6.3). Each context has a
 *                message window (write, address bit 11 = 0) and a digest window (read, address bit
 *                11 = 1); address bits [15:12] select the context. The windows are FIFO ports:
 *                the offset inside a window is ignored. One write burst and one read burst are
 *                handled at a time. A burst is accepted (INCR or FIXED, full-width beats, strobes
 *                all ones); anything else is accepted and dropped with the response SLVERR and an
 *                error record (kind 1 write to a context that does not accept words, 2 read of an
 *                empty digest FIFO, 3 wrong window direction, 4 unsupported burst, size, strobe or
 *                context). A read of an empty digest FIFO returns zero with the response OKAY
 *                (DEC-022: no event while the DMA output channel pads a burst).
 *                When the message that takes the words of a write burst ends before the burst, the
 *                rest of the burst is dropped, also after a new init of the same context (DEC-063).
 *                Decisions: DEC-003, DEC-012, DEC-022, DEC-027, DEC-034, DEC-063.
 */
`timescale 1ns/1ps

module m_vlsit_sha_axi_sub #(
  // Parameter Description: AXI data width.
  // Parameter values: 32, 64 or 128; default is 64.
  // Parameter unit: bit
  parameter logic [31:0] PARA_AXI_DW = 64,
  // Parameter Description: AXI ID width.
  // Parameter values: 1 to 16; default is 4.
  // Parameter unit: bit
  parameter logic [31:0] PARA_AXI_IDW = 4,
  // Parameter Description: AXI address width; only bits [15:0] are decoded.
  // Parameter values: 16 to 32; default is 16.
  // Parameter unit: bit
  parameter logic [31:0] PARA_AXI_AW = 16,
  // Parameter Description: number of contexts.
  // Parameter values: 1 to 16; default is 1.
  // Parameter unit: count
  parameter logic [31:0] PARA_CTX_N = 1,
  localparam logic [31:0] LPARA_CTX_W = (PARA_CTX_N > 1) ? $clog2(PARA_CTX_N) : 1,
  localparam logic [31:0] LPARA_STRB_W = PARA_AXI_DW / 8,
  localparam logic [31:0] LPARA_SIZE = $clog2(PARA_AXI_DW / 8),
  localparam logic [31:0] LPARA_RESP_OKAY = 32'd0,
  localparam logic [31:0] LPARA_RESP_SLVERR = 32'd2,
  localparam logic [31:0] LPARA_KIND_OVF = 32'd1,
  localparam logic [31:0] LPARA_KIND_UDF = 32'd2,
  localparam logic [31:0] LPARA_KIND_DIR = 32'd3,
  localparam logic [31:0] LPARA_KIND_BAD = 32'd4,
  localparam logic [31:0] LPARA_KIND_LEN = 32'd5
) (
  // Clock and reset
  input  wire                     i_clk_core,
  input  wire                     i_rst_n_core,

  // AXI4 write address channel
  input  wire                     i_axi_awvalid,
  output logic                    o_axi_awready,
  input  wire  [PARA_AXI_IDW-1:0] i_axi_awid,
  input  wire  [PARA_AXI_AW-1:0]  i_axi_awaddr,
  input  wire  [7:0]              i_axi_awlen,
  input  wire  [2:0]              i_axi_awsize,
  input  wire  [1:0]              i_axi_awburst,

  // AXI4 write data channel
  input  wire                     i_axi_wvalid,
  output logic                    o_axi_wready,
  input  wire  [PARA_AXI_DW-1:0]  i_axi_wdata,
  input  wire  [LPARA_STRB_W-1:0] i_axi_wstrb,
  input  wire                     i_axi_wlast,

  // AXI4 write response channel
  output logic                    o_axi_bvalid,
  input  wire                     i_axi_bready,
  output logic [PARA_AXI_IDW-1:0] o_axi_bid,
  output logic [1:0]              o_axi_bresp,

  // AXI4 read address channel
  input  wire                     i_axi_arvalid,
  output logic                    o_axi_arready,
  input  wire  [PARA_AXI_IDW-1:0] i_axi_arid,
  input  wire  [PARA_AXI_AW-1:0]  i_axi_araddr,
  input  wire  [7:0]              i_axi_arlen,
  input  wire  [2:0]              i_axi_arsize,
  input  wire  [1:0]              i_axi_arburst,

  // AXI4 read data channel
  output logic                    o_axi_rvalid,
  input  wire                     i_axi_rready,
  output logic [PARA_AXI_IDW-1:0] o_axi_rid,
  output logic [PARA_AXI_DW-1:0]  o_axi_rdata,
  output logic [1:0]              o_axi_rresp,
  output logic                    o_axi_rlast,

  // Input FIFO push and context state
  output logic                    o_in_push_en,
  output logic [LPARA_CTX_W-1:0]  o_in_push_ctx,
  output logic [PARA_AXI_DW-1:0]  o_in_push_data,
  input  wire  [PARA_CTX_N-1:0]   i_in_full,
  input  wire  [PARA_CTX_N-1:0]   i_ctx_abs,

  // Output FIFO pop and DMA padding
  output logic                    o_out_pop_en,
  output logic [LPARA_CTX_W-1:0]  o_out_pop_ctx,
  input  wire  [PARA_AXI_DW-1:0]  i_out_pop_data,
  input  wire  [PARA_CTX_N-1:0]   i_out_empty,
  input  wire                     i_pad_ok,
  input  wire                     i_pad_end,
  input  wire  [LPARA_CTX_W-1:0]  i_pad_ctx,
  output logic                    o_out_beat,

  // Fault responses (DEC-034): lock rejects every window access, gate rejects digest reads. The
  // word popped in this cycle has a parity error and the gate response is selected (DEC-044)
  input  wire                     i_lock,
  input  wire                     i_gate,
  input  wire                     i_pop_bad,

  // Message length error of the sequencer, for the error record (ERR-008)
  input  wire                     i_ev_len,
  input  wire  [LPARA_CTX_W-1:0]  i_len_ctx,

  // Events and error record
  input  wire                     i_srst,
  output logic                    o_ev_ovf,
  output logic                    o_ev_udf,
  output logic                    o_ev_axi,
  output logic [4:0]              o_err_ctx,
  output logic [3:0]              o_err_kind,
  output logic [7:0]              o_err_ovf,
  output logic [7:0]              o_err_udf,
  output logic [31:0]             o_err_addr
);

  // FSM states of the write channel: IDLE accepts an address, DATA takes the beats up to
  // WLAST, RESP returns the response. Encoding 3 recovers to IDLE.
  typedef enum logic [1:0] {
    ENUM_ST_IDLE = 2'b00,
    ENUM_ST_DATA = 2'b01,
    ENUM_ST_RESP = 2'b10
  } wr_state_type_def;

  // FSM states of the read channel: IDLE accepts an address, DATA returns the beats.
  typedef enum logic {
    ENUM_ST_RIDLE = 1'b0,
    ENUM_ST_RDATA = 1'b1
  } rd_state_type_def;

  // Internal signal declarations
  wr_state_type_def reg_fsm_wr_current_state;
  wr_state_type_def w_fsm_wr_nxt_state;
  rd_state_type_def reg_fsm_rd_current_state;
  rd_state_type_def w_fsm_rd_nxt_state;

  logic [PARA_AXI_IDW-1:0] reg_w_id;
  logic [LPARA_CTX_W-1:0]  reg_w_ctx;
  logic [3:0]              reg_w_kind;
  logic                    reg_w_bad;
  logic                    reg_w_live;
  logic                    reg_w_dead;
  logic [31:0]             reg_w_addr;
  logic [PARA_AXI_IDW-1:0] reg_r_id;
  logic [LPARA_CTX_W-1:0]  reg_r_ctx;
  logic [3:0]              reg_r_kind;
  logic [7:0]              reg_r_cnt;
  logic [31:0]             reg_r_addr;

  logic                    w_aw_hit;
  logic                    w_ar_hit;
  logic                    w_aw_ctx_ok;
  logic                    w_ar_ctx_ok;
  logic [3:0]              w_aw_kind;
  logic [3:0]              w_ar_kind;
  logic                    w_aw_abs;
  logic                    w_w_abs;
  logic                    w_w_full;
  logic                    w_w_accept;
  logic                    w_w_strb_ok;
  logic [3:0]              w_w_ev_kind;
  logic [3:0]              w_w_kind;
  logic                    w_r_ok;
  logic                    w_r_late;
  logic [3:0]              w_ev_wkind;
  logic [3:0]              w_ev_rkind;
  logic                    w_r_new;
  logic                    w_r_udf;
  logic                    w_r_bad;
  logic [PARA_AXI_DW-1:0]  w_r_data;
  logic                    reg_r_hold;
  logic                    reg_r_h_bad;
  logic                    reg_r_h_late;
  logic                    reg_r_h_udf;
  logic [PARA_AXI_DW-1:0]  reg_r_h_data;
  logic                    w_r_empty;
  logic                    w_r_beat;
  logic [3:0]              w_r_ev_kind;
  logic [3:0]              w_ev_kind;
  logic [LPARA_CTX_W-1:0]  w_ev_ctx;
  logic [31:0]             w_ev_addr;
  logic [7:0]              w_ovf_nxt;
  logic [7:0]              w_udf_nxt;
  logic [3:0]              reg_err_kind;
  logic [4:0]              reg_err_ctx;
  logic [31:0]             reg_err_addr;
  logic [7:0]              reg_err_ovf;
  logic [7:0]              reg_err_udf;

  // Address handshakes and the decode of the two address channels: context range, burst type
  // and size, and the window direction (bit 11: 0 message window, 1 digest window). FIXED (0) and
  // INCR (1) are accepted; WRAP (2) and the reserved code (3) are rejected.
  always_comb begin : p_com_addr
    w_aw_hit    = i_axi_awvalid & o_axi_awready;
    w_ar_hit    = i_axi_arvalid & o_axi_arready;
    w_aw_ctx_ok = ({1'b0, i_axi_awaddr[15:12]} < PARA_CTX_N[4:0]);
    w_ar_ctx_ok = ({1'b0, i_axi_araddr[15:12]} < PARA_CTX_N[4:0]);
    w_aw_abs    = 1'b0;
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      if (i_axi_awaddr[12 +: LPARA_CTX_W] == LPARA_CTX_W'(idx))
        w_aw_abs = i_ctx_abs[idx];
    end
    w_aw_kind   = 4'd0;
    w_ar_kind   = 4'd0;
    if (i_lock || !w_aw_ctx_ok || (i_axi_awburst > 2'b01) || (i_axi_awsize != LPARA_SIZE[2:0]))
      w_aw_kind = LPARA_KIND_BAD[3:0];
    else if (i_axi_awaddr[11])
      w_aw_kind = LPARA_KIND_DIR[3:0];
    if (i_lock || i_gate || !w_ar_ctx_ok || (i_axi_arburst > 2'b01) || (i_axi_arsize != LPARA_SIZE[2:0]))
      w_ar_kind = LPARA_KIND_BAD[3:0];
    else if (!i_axi_araddr[11])
      w_ar_kind = LPARA_KIND_DIR[3:0];
  end

  // Write beat decode: the beat is stored when the burst is legal, the context accepts words
  // and all strobes are 1; it is dropped otherwise, and the event kind says why. A lock that comes
  // during a burst rejects the rest of it, so the bus never waits for a stopped IP (DEC-034). A
  // burst whose message has ended stays rejected when the context is opened again (DEC-063).
  always_comb begin : p_com_wbeat
    w_w_abs     = 1'b0;
    w_w_full    = 1'b0;
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      if (reg_w_ctx == LPARA_CTX_W'(idx)) begin
        w_w_abs  = i_ctx_abs[idx];
        w_w_full = i_in_full[idx];
      end
    end
    w_w_strb_ok = (i_axi_wstrb == {LPARA_STRB_W{1'b1}});
    w_w_kind    = ((reg_w_kind == 4'd0) && i_lock) ? LPARA_KIND_BAD[3:0] : reg_w_kind;
    w_w_ev_kind = 4'd0;
    casez ({(w_w_kind != 4'd0), (~w_w_abs | reg_w_dead), ~w_w_strb_ok})
      3'b1??:  w_w_ev_kind = w_w_kind;
      3'b01?:  w_w_ev_kind = LPARA_KIND_OVF[3:0];
      3'b001:  w_w_ev_kind = LPARA_KIND_BAD[3:0];
      default: w_w_ev_kind = 4'd0;
    endcase
    o_axi_wready   = (reg_fsm_wr_current_state == ENUM_ST_DATA) & ((w_w_ev_kind != 4'd0) | ~w_w_full);
    w_w_accept     = (reg_fsm_wr_current_state == ENUM_ST_DATA) & i_axi_wvalid
                  & ((w_w_ev_kind != 4'd0) | ~w_w_full);
    o_in_push_en   = w_w_accept & (w_w_ev_kind == 4'd0);
    o_in_push_ctx  = reg_w_ctx;
    o_in_push_data = i_axi_wdata;
  end

  // Read beat decode: data of the digest FIFO when the burst is legal and the FIFO has a word;
  // zero with SLVERR for an empty FIFO (DEC-043), except the zero padding of a short DMA burst,
  // which is OKAY (DEC-022) and takes no word that came to the FIFO later (DEC-059); zero with
  // SLVERR for an illegal burst, and from the next beat on when a gate or lock comes during the
  // burst (DEC-034). The beat is decided and its word is popped in the first cycle; when the
  // manager is not ready the beat is held in registers, so it does not change while RVALID waits
  // (AXI4 A3.2.1).
  always_comb begin : p_com_rbeat
    w_r_late  = (reg_r_kind == 4'd0) & (i_lock | i_gate);
    w_r_ok    = (reg_r_kind == 4'd0) & ~w_r_late;
    w_r_empty = 1'b1;
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      if (reg_r_ctx == LPARA_CTX_W'(idx))
        w_r_empty = i_out_empty[idx] | (i_pad_end & (reg_r_ctx == i_pad_ctx));
    end
    w_r_new       = (reg_fsm_rd_current_state == ENUM_ST_RDATA) & ~reg_r_hold;
    w_r_beat      = (reg_fsm_rd_current_state == ENUM_ST_RDATA) & i_axi_rready;
    w_r_udf       = w_r_ok & w_r_empty & ~(i_pad_ok & (reg_r_ctx == i_pad_ctx));
    o_axi_rvalid  = (reg_fsm_rd_current_state == ENUM_ST_RDATA);
    o_axi_rid     = reg_r_id;
    o_axi_rlast   = (reg_r_cnt == 8'd0);
    o_axi_rdata   = reg_r_hold ? reg_r_h_data : w_r_data;
    o_axi_rresp   = (reg_r_hold ? reg_r_h_bad : w_r_bad) ? LPARA_RESP_SLVERR[1:0] : LPARA_RESP_OKAY[1:0];
    o_out_pop_en  = w_r_new & w_r_ok & ~w_r_empty;
    o_out_pop_ctx = reg_r_ctx;
    o_out_beat    = w_r_beat;
    w_r_ev_kind   = 4'd0;
    if (w_r_beat && (reg_r_hold ? reg_r_h_udf : w_r_udf))
      w_r_ev_kind = LPARA_KIND_UDF[3:0];
    else if (w_r_beat && (reg_r_hold ? reg_r_h_late : w_r_late))
      w_r_ev_kind = LPARA_KIND_BAD[3:0];
  end

  // Data and response of a new beat. The gate flag is set one cycle after a parity error of the
  // popped word, too late for that word, so the word itself is replaced by zero with SLVERR.
  always_comb begin : p_com_rdata
    w_r_bad  = ~w_r_ok | w_r_udf | i_pop_bad;
    w_r_data = (w_r_ok && !w_r_empty && !i_pop_bad) ? i_out_pop_data : '0;
  end

  // Write channel FSM, next state: IDLE to DATA on an accepted address, DATA to RESP on the last
  // beat, RESP to IDLE when the response is taken.
  always_comb begin : p_com_fsm_wr
    w_fsm_wr_nxt_state = reg_fsm_wr_current_state;
    case (reg_fsm_wr_current_state)
      ENUM_ST_IDLE: begin
        if (w_aw_hit)
          w_fsm_wr_nxt_state = ENUM_ST_DATA;
      end
      ENUM_ST_DATA: begin
        if (w_w_accept && i_axi_wlast)
          w_fsm_wr_nxt_state = ENUM_ST_RESP;
      end
      ENUM_ST_RESP: begin
        if (i_axi_bready)
          w_fsm_wr_nxt_state = ENUM_ST_IDLE;
      end
      default: w_fsm_wr_nxt_state = ENUM_ST_IDLE;
    endcase
    o_axi_awready = (reg_fsm_wr_current_state == ENUM_ST_IDLE);
    o_axi_bvalid  = (reg_fsm_wr_current_state == ENUM_ST_RESP);
    o_axi_bid     = reg_w_id;
    o_axi_bresp   = reg_w_bad ? LPARA_RESP_SLVERR[1:0] : LPARA_RESP_OKAY[1:0];
  end

  // Read channel FSM, next state: IDLE to DATA on an accepted address, DATA to IDLE after the
  // last beat is taken.
  always_comb begin : p_com_fsm_rd
    w_fsm_rd_nxt_state = reg_fsm_rd_current_state;
    case (reg_fsm_rd_current_state)
      ENUM_ST_RIDLE: begin
        if (w_ar_hit)
          w_fsm_rd_nxt_state = ENUM_ST_RDATA;
      end
      ENUM_ST_RDATA: begin
        if (w_r_beat && (reg_r_cnt == 8'd0))
          w_fsm_rd_nxt_state = ENUM_ST_RIDLE;
      end
      default: w_fsm_rd_nxt_state = ENUM_ST_RIDLE;
    endcase
    o_axi_arready = (reg_fsm_rd_current_state == ENUM_ST_RIDLE);
  end

  // Event selection: the kind with the lowest number wins when two events fall in one cycle; the
  // write side wins a tie. Events: the rejected write beat, the rejected read address, the read of
  // an empty digest FIFO, the read beat rejected by a late gate or lock, and the length error.
  // An address and a data beat of the read side never fall in one cycle, so they share one kind.
  always_comb begin : p_com_event
    w_ev_kind  = 4'd0;
    w_ev_ctx   = reg_w_ctx;
    w_ev_addr  = reg_w_addr;
    w_ev_wkind = w_w_accept ? w_w_ev_kind : 4'd0;
    w_ev_rkind = w_ar_hit ? w_ar_kind : w_r_ev_kind;
    o_ev_ovf   = (w_ev_wkind == LPARA_KIND_OVF[3:0]);
    o_ev_udf   = (w_ev_rkind == LPARA_KIND_UDF[3:0]);
    o_ev_axi   = ((w_ev_wkind != 4'd0) & ~o_ev_ovf) | ((w_ev_rkind != 4'd0) & ~o_ev_udf);
    if ((w_ev_rkind != 4'd0) && ((w_ev_wkind == 4'd0) || (w_ev_rkind < w_ev_wkind))) begin
      w_ev_kind = w_ev_rkind;
      w_ev_ctx  = w_ar_hit ? i_axi_araddr[12 +: LPARA_CTX_W] : reg_r_ctx;
      w_ev_addr = w_ar_hit ? 32'(i_axi_araddr) : reg_r_addr;
    end else if ((w_ev_wkind == 4'd0) && i_ev_len) begin
      w_ev_kind = LPARA_KIND_LEN[3:0];
      w_ev_ctx  = i_len_ctx;
      w_ev_addr = 32'd0;
    end else
      w_ev_kind = w_ev_wkind;
    w_ovf_nxt = reg_err_ovf + {7'b0, (reg_err_ovf != 8'hFF) & o_ev_ovf};
    w_udf_nxt = reg_err_udf + {7'b0, (reg_err_udf != 8'hFF) & o_ev_udf};
  end

  // FSM state registers: control state, reset to IDLE.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_fsm_wr
    if (!i_rst_n_core)
      reg_fsm_wr_current_state <= ENUM_ST_IDLE;
    else
      reg_fsm_wr_current_state <= w_fsm_wr_nxt_state;
  end

  // Read FSM state register.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_fsm_rd
    if (!i_rst_n_core)
      reg_fsm_rd_current_state <= ENUM_ST_RIDLE;
    else
      reg_fsm_rd_current_state <= w_fsm_rd_nxt_state;
  end

  // Write burst registers: captured with the address, the bad flag collects the rejected beats.
  // The live flag says that the context has accepted words since the address, the dead flag that
  // it stopped after that, so the message of this burst is gone (DEC-063).
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_wr
    if (!i_rst_n_core) begin
      reg_w_id   <= '0;
      reg_w_ctx  <= '0;
      reg_w_kind <= 4'd0;
      reg_w_bad  <= 1'b0;
      reg_w_live <= 1'b0;
      reg_w_dead <= 1'b0;
      reg_w_addr <= 32'd0;
    end else begin
      if (w_aw_hit) begin
        reg_w_id   <= i_axi_awid;
        reg_w_ctx  <= i_axi_awaddr[12 +: LPARA_CTX_W];
        reg_w_kind <= w_aw_kind;
        reg_w_bad  <= 1'b0;
        reg_w_live <= w_aw_abs;
        reg_w_dead <= 1'b0;
        reg_w_addr <= 32'(i_axi_awaddr);
      end else begin
        if (w_w_accept && (w_w_ev_kind != 4'd0))
          reg_w_bad <= 1'b1;
        if (w_w_abs)
          reg_w_live <= 1'b1;
        else if (reg_w_live)
          reg_w_dead <= 1'b1;
      end
    end
  end

  // Read burst registers: captured with the address, the counter holds the beats left minus one.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_rd
    if (!i_rst_n_core) begin
      reg_r_id   <= '0;
      reg_r_ctx  <= '0;
      reg_r_kind <= 4'd0;
      reg_r_cnt  <= 8'd0;
      reg_r_addr <= 32'd0;
    end else begin
      if (w_ar_hit) begin
        reg_r_id   <= i_axi_arid;
        reg_r_ctx  <= i_axi_araddr[12 +: LPARA_CTX_W];
        reg_r_kind <= w_ar_kind;
        reg_r_cnt  <= i_axi_arlen;
        reg_r_addr <= 32'(i_axi_araddr);
      end else if (w_r_beat && (reg_r_cnt != 8'd0)) begin
        reg_r_cnt <= reg_r_cnt - 8'd1;
      end
    end
  end

  // Held read beat: loaded when a new beat is not taken at once, zeroed when the beat is taken so
  // that no digest word stays in the register.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_rhold
    if (!i_rst_n_core) begin
      reg_r_hold   <= 1'b0;
      reg_r_h_bad  <= 1'b0;
      reg_r_h_late <= 1'b0;
      reg_r_h_udf  <= 1'b0;
      reg_r_h_data <= '0;
    end else if (w_r_beat) begin
      reg_r_hold   <= 1'b0;
      reg_r_h_bad  <= 1'b0;
      reg_r_h_late <= 1'b0;
      reg_r_h_udf  <= 1'b0;
      reg_r_h_data <= '0;
    end else if (w_r_new) begin
      reg_r_hold   <= 1'b1;
      reg_r_h_bad  <= w_r_bad;
      reg_r_h_late <= w_r_late;
      reg_r_h_udf  <= w_r_udf;
      reg_r_h_data <= w_r_data;
    end
  end

  // Error record: the latest event kind, context and address, and the saturating counters of
  // dropped writes and empty reads. The soft reset command clears the record.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_err
    if (!i_rst_n_core) begin
      reg_err_kind <= 4'd0;
      reg_err_ctx  <= 5'd0;
      reg_err_addr <= 32'd0;
      reg_err_ovf  <= 8'd0;
      reg_err_udf  <= 8'd0;
    end else begin
      if (i_srst) begin
        reg_err_kind <= 4'd0;
        reg_err_ctx  <= 5'd0;
        reg_err_addr <= 32'd0;
        reg_err_ovf  <= 8'd0;
        reg_err_udf  <= 8'd0;
      end else begin
        reg_err_ovf <= w_ovf_nxt;
        reg_err_udf <= w_udf_nxt;
        if (w_ev_kind != 4'd0) begin
          reg_err_kind <= w_ev_kind;
          reg_err_ctx  <= 5'(w_ev_ctx);
          reg_err_addr <= w_ev_addr;
        end
      end
    end
  end

  // Error record outputs: the registers of the record.
  assign o_err_kind = reg_err_kind;
  assign o_err_ctx  = reg_err_ctx;
  assign o_err_addr = reg_err_addr;
  assign o_err_ovf  = reg_err_ovf;
  assign o_err_udf  = reg_err_udf;

endmodule
