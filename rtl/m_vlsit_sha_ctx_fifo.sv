/*
 * Project      : VLSIT Common RTL library
 * Author       : Nguyen Quan and Claude Sonnet 5.5 (user)
 * AI Flow      : VLSIT RTL Generator AI Automation Flow
 * AI Flow Page : https://github.com/nguyenquanicd/VLSIT_RTL_Generator_AI_Model
 * Date         : 2026-11-09
 * Description  : One FIFO for each context, built from the library synchronous FIFO
 *                m_vlsit_sfifo_top with both clocks tied to i_clk_core (DEC-015). It serves as
 *                the input FIFO (message words) and as the output FIFO (digest words); the two
 *                uses are two instances of this module. One push and one pop per cycle can
 *                address different contexts. The pop data is the show-ahead word of the FIFO
 *                of the pop context. A clear request of a context empties its FIFO; with PARA_ZERO
 *                = 1 the entries that held a word are also overwritten with zero, and the FIFO is
 *                blocked (full and empty) meanwhile (m_vlsit_sha_fifo_clr, DEC-021). The level of
 *                the context addressed by i_lvl_ctx is counted here.
 *                With PARA_EDC = 1 each word is stored with an error detecting code that includes
 *                its order number and its context, so a lost, repeated or old word is found when it
 *                is popped. With PARA_CTL = 1 the clear control and the level exist twice and the
 *                full and empty flags of the library FIFO are compared with predicted flags.
 *                Decisions: DEC-015, DEC-021, DEC-050, DEC-052.
 */
`timescale 1ns/1ps

module m_vlsit_sha_ctx_fifo #(
  // Parameter Description: number of contexts, one FIFO each.
  // Parameter values: 1 to 16; default is 1.
  // Parameter unit: count
  parameter logic [31:0] PARA_CTX_N = 1,
  // Parameter Description: depth of each FIFO.
  // Parameter values: power of 2 from 4 to 1024; default is 64.
  // Parameter unit: word
  parameter logic [31:0] PARA_FIFO_DEPTH = 64,
  // Parameter Description: width of a word.
  // Parameter values: 32, 64 or 128; default is 64.
  // Parameter unit: bit
  parameter logic [31:0] PARA_FIFO_W = 64,
  // Parameter Description: one parity bit per 32 bits of a word is stored with it (DEC-035).
  // Parameter values: 0 or 1; default is 0.
  // Parameter unit: flag
  parameter logic [31:0] PARA_PAR = 0,
  // Parameter Description: 7 check bits per 32 bits of a word replace the parity bit (DEC-050).
  // Parameter values: 0 or 1; default is 0. A 32-bit word needs a depth of 64 or less.
  // Parameter unit: flag
  parameter logic [31:0] PARA_EDC = 0,
  // Parameter Description: second copy of the control and check of the FIFO flags (DEC-052).
  // Parameter values: 0 or 1; default is 0.
  // Parameter unit: flag
  parameter logic [31:0] PARA_CTL = 0,
  // Parameter Description: 1 = a clear request also overwrites the used entries with zero.
  // Parameter values: 0 or 1; default is 1.
  // Parameter unit: flag
  parameter logic [31:0] PARA_ZERO = 1,
  localparam logic [31:0] LPARA_LANE = PARA_FIFO_W / 32,
  localparam logic [31:0] LPARA_EDC_W = 7 * LPARA_LANE,
  localparam logic [31:0] LPARA_ORD_W = (LPARA_LANE > 1) ? 32'd14 : 32'd7,
  localparam logic [31:0] LPARA_NP = (PARA_EDC != 32'd0) ? LPARA_EDC_W : ((PARA_PAR != 32'd0) ? LPARA_LANE : 32'd0),
  localparam logic [31:0] LPARA_MEM_W = PARA_FIFO_W + LPARA_NP,
  localparam logic [31:0] LPARA_CTX_W = (PARA_CTX_N > 1) ? $clog2(PARA_CTX_N) : 1,
  localparam logic [31:0] LPARA_LVL_W = $clog2(PARA_FIFO_DEPTH + 1)
) (
  // Clock and reset
  input  wire                    i_clk_core,
  input  wire                    i_rst_n_core,

  // Push port
  input  wire                    i_push_en,
  input  wire  [LPARA_CTX_W-1:0] i_push_ctx,
  input  wire  [PARA_FIFO_W-1:0] i_push_data,
  output logic [PARA_CTX_N-1:0]  o_full,

  // Pop port
  input  wire                    i_pop_en,
  input  wire  [LPARA_CTX_W-1:0] i_pop_ctx,
  output logic [PARA_FIFO_W-1:0] o_pop_data,
  output logic [PARA_CTX_N-1:0]  o_empty,

  // Clear request of each context (one cycle) and level of the selected context
  input  wire  [PARA_CTX_N-1:0]  i_clr_ctx,
  input  wire  [LPARA_CTX_W-1:0] i_lvl_ctx,
  output logic [15:0]            o_lvl,

  // Self-test of the word check (inverts one computed parity or check bit) and the error of the
  // word that is popped (one-cycle level)
  input  wire                    i_tst,
  output logic                   o_par_err,

  // Self-test of the control check (inverts one level bit) and the registered control error
  input  wire                    i_tst_ctl,
  output logic                   o_ctl_err
);

  // Internal signal declarations
  logic [PARA_CTX_N-1:0]  w_wr_en;
  logic [PARA_CTX_N-1:0]  w_rd_en;
  logic [PARA_CTX_N-1:0]  w_rst_n_sw;
  logic [PARA_CTX_N-1:0]  w_rst_busy;
  logic [PARA_CTX_N-1:0]  w_blk;
  logic [PARA_CTX_N-1:0]  w_fill_en;
  logic [PARA_CTX_N-1:0]  w_lib_full;
  logic [PARA_CTX_N-1:0]  w_lib_empty;
  logic [PARA_CTX_N-1:0]  w_push_ok;
  logic [PARA_CTX_N-1:0]  w_pop_ok;
  logic [LPARA_MEM_W-1:0] w_rd_data [PARA_CTX_N-1:0];
  logic [LPARA_MEM_W-1:0] w_wr_word;
  logic [LPARA_MEM_W-1:0] w_pop_word;
  logic [PARA_CTX_N-1:0][LPARA_LVL_W-1:0] reg_lvl;
  logic [PARA_CTX_N-1:0][LPARA_LVL_W-1:0] w_lvl_nxt;
  logic                   w_word_bad;

  // Request decode: the push and pop enables of the FIFO of the addressed context and the
  // accepted push and pop of each context (not full, not empty). A FIFO that is being cleared
  // is full and empty.
  always_comb begin : p_com_dec
    w_wr_en = '0;
    w_rd_en = '0;
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      w_wr_en[idx] = i_push_en & (i_push_ctx == LPARA_CTX_W'(idx));
      w_rd_en[idx] = i_pop_en & (i_pop_ctx == LPARA_CTX_W'(idx));
    end
    o_full    = w_lib_full | w_blk;
    o_empty   = w_lib_empty | w_blk;
    w_push_ok = w_wr_en & ~o_full;
    w_pop_ok  = w_rd_en & ~o_empty;
  end

  // Word written to the FIFOs and check of the popped word. The bits above the data are the check
  // bits of the error detecting code, one even-parity bit for each 32-bit lane, or absent.
  if (PARA_EDC != 32'd0) begin : gen_edc
    logic [PARA_CTX_N-1:0][LPARA_ORD_W-1:0] reg_wr_ord;
    logic [PARA_CTX_N-1:0][LPARA_ORD_W-1:0] reg_rd_ord;
    logic [LPARA_ORD_W-1:0] w_wr_tag;
    logic [LPARA_ORD_W-1:0] w_rd_tag;
    logic [LPARA_EDC_W-1:0] w_wr_tag_all;
    logic [LPARA_EDC_W-1:0] w_rd_tag_all;
    logic [LPARA_EDC_W-1:0] w_wr_chk;
    logic [LPARA_EDC_W-1:0] w_rd_chk;

    // Order number of the next word of each context on the push side and on the pop side; both
    // start at zero after a clear. Control state, reset to zero.
    always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_ord
      if (!i_rst_n_core) begin
        reg_wr_ord <= '0;
        reg_rd_ord <= '0;
      end else begin
        for (int idx = 0; idx < PARA_CTX_N; idx++) begin
          if (i_clr_ctx[idx])
            reg_wr_ord[idx] <= '0;
          else if (w_push_ok[idx])
            reg_wr_ord[idx] <= reg_wr_ord[idx] + 1'b1;
          if (i_clr_ctx[idx])
            reg_rd_ord[idx] <= '0;
          else if (w_pop_ok[idx])
            reg_rd_ord[idx] <= reg_rd_ord[idx] + 1'b1;
        end
      end
    end

    // Tag of the pushed and of the popped word: the order number with the context number in its
    // upper four bits, inverted so that an all-zero entry is not a valid first word. A wide word
    // has two tag parts; the lanes use them in turn.
    always_comb begin : p_com_tag
      w_wr_tag = '1;
      w_rd_tag = '1;
      for (int idx = 0; idx < PARA_CTX_N; idx++) begin
        if (i_push_ctx == LPARA_CTX_W'(idx))
          w_wr_tag = ~(reg_wr_ord[idx] ^ {4'(idx), {(LPARA_ORD_W - 4){1'b0}}});
        if (i_pop_ctx == LPARA_CTX_W'(idx))
          w_rd_tag = ~(reg_rd_ord[idx] ^ {4'(idx), {(LPARA_ORD_W - 4){1'b0}}});
      end
      w_wr_tag_all = LPARA_EDC_W'({(LPARA_LANE + 1){w_wr_tag}});
      w_rd_tag_all = LPARA_EDC_W'({(LPARA_LANE + 1){w_rd_tag}});
    end

    m_vlsit_sha_edc #(
      .PARA_DATA_W (PARA_FIFO_W)
    ) u_edc_wr (
      .i_data (i_push_data),
      .i_tag  (w_wr_tag_all),
      .o_chk  (w_wr_chk)
    );

    m_vlsit_sha_edc #(
      .PARA_DATA_W (PARA_FIFO_W)
    ) u_edc_rd (
      .i_data (w_pop_word[PARA_FIFO_W-1:0]),
      .i_tag  (w_rd_tag_all),
      .o_chk  (w_rd_chk)
    );

    // Stored word and compare of the popped word.
    assign w_wr_word  = {w_wr_chk, i_push_data};
    assign w_word_bad = ((w_rd_chk ^ LPARA_EDC_W'(i_tst)) != w_pop_word[LPARA_MEM_W-1:PARA_FIFO_W]);
  end else if (PARA_PAR != 32'd0) begin : gen_par
    // One even-parity bit for each 32-bit lane.
    always_comb begin : p_com_par
      w_wr_word  = LPARA_MEM_W'(i_push_data);
      w_word_bad = 1'b0;
      for (int idx = 0; idx < LPARA_LANE; idx++) begin
        w_wr_word[PARA_FIFO_W + idx] = ^i_push_data[32*idx +: 32];
        if (((^w_pop_word[32*idx +: 32]) ^ (i_tst & (idx == 0))) != w_pop_word[PARA_FIFO_W + idx])
          w_word_bad = 1'b1;
      end
    end
  end else begin : gen_no_chk
    logic w_unused_tst;

    // Absent option: the data alone is stored; the self-test bit has no load.
    assign w_wr_word    = i_push_data;
    assign w_word_bad   = 1'b0;
    assign w_unused_tst = i_tst;
  end

  // Pop data: the word of the pop context; an address beyond the last context reads context 0.
  // The check of the word counts only when a word is popped.
  always_comb begin : p_com_pop
    w_pop_word = w_rd_data[0];
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      if (i_pop_ctx == LPARA_CTX_W'(idx))
        w_pop_word = w_rd_data[idx];
    end
    o_pop_data = w_pop_word[PARA_FIFO_W-1:0];
    o_par_err  = w_word_bad & (|w_pop_ok);
  end

  // Level counter of each context: plus one for an accepted push, minus one for an accepted pop,
  // zero after a clear request. The level of the context i_lvl_ctx is the output.
  always_comb begin : p_com_lvl
    o_lvl = 16'h0000;
    w_lvl_nxt = '0;
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      w_lvl_nxt[idx] = reg_lvl[idx];
      casez ({i_clr_ctx[idx], w_push_ok[idx], w_pop_ok[idx]})
        3'b1??:  w_lvl_nxt[idx] = '0;
        3'b010:  w_lvl_nxt[idx] = reg_lvl[idx] + 1'b1;
        3'b001:  w_lvl_nxt[idx] = reg_lvl[idx] - 1'b1;
        default: w_lvl_nxt[idx] = reg_lvl[idx];
      endcase
      if (i_lvl_ctx == LPARA_CTX_W'(idx))
        o_lvl = 16'(reg_lvl[idx]);
    end
  end

  // Level registers: control state, reset to empty.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_lvl
    if (!i_rst_n_core)
      reg_lvl <= '0;
    else
      reg_lvl <= w_lvl_nxt;
  end

  // One library FIFO for each context with its clear control. The overflow, underflow and
  // threshold flags are not used. The write port takes the accepted words, and the zero words of
  // the clear control; a zero word is never popped, because the pointers are reset after the fill.
  for (genvar gen_idx = 0; gen_idx < PARA_CTX_N; gen_idx++) begin : gen_fifo
    m_vlsit_sha_fifo_clr #(
      .PARA_FIFO_DEPTH (PARA_FIFO_DEPTH),
      .PARA_ZERO       (PARA_ZERO)
    ) u_clr (
      .i_clk_core   (i_clk_core),
      .i_rst_n_core (i_rst_n_core),
      .i_clr        (i_clr_ctx[gen_idx]),
      .i_push_ok    (w_push_ok[gen_idx]),
      .i_lib_busy   (w_rst_busy[gen_idx]),
      .o_rst_n_sw   (w_rst_n_sw[gen_idx]),
      .o_fill_en    (w_fill_en[gen_idx]),
      .o_blk        (w_blk[gen_idx])
    );

    m_vlsit_sfifo_top #(
      .PARA_SFIFO_DEPTH         (PARA_FIFO_DEPTH),
      .PARA_SFIFO_DATA_W        (LPARA_MEM_W),
      .PARA_SFIFO_PTR_RETIME    (32'd0),
      .PARA_SFIFO_MEM_USE_MACRO (32'd0)
    ) u_fifo (
      .i_clk_wr      (i_clk_core),
      .i_rst_n_wr    (i_rst_n_core),
      .i_wr_en       ((w_wr_en[gen_idx] & ~w_blk[gen_idx]) | w_fill_en[gen_idx]),
      .i_wr_data     (w_fill_en[gen_idx] ? LPARA_MEM_W'(0) : w_wr_word),
      .i_full_thr    ('0),
      .o_full        (w_lib_full[gen_idx]),
      .o_full_thr    (),
      .o_overflow    (),
      .i_rst_n_sw    (w_rst_n_sw[gen_idx]),
      .o_sw_rst_busy (w_rst_busy[gen_idx]),
      .i_clk_rd      (i_clk_core),
      .i_rst_n_rd    (i_rst_n_core),
      .i_rd_en       (w_rd_en[gen_idx] & ~w_blk[gen_idx]),
      .i_empty_thr   ('0),
      .o_rd_data     (w_rd_data[gen_idx]),
      .o_empty       (w_lib_empty[gen_idx]),
      .o_empty_thr   (),
      .o_underflow   (),
      .o_rd_blk      ()
    );
  end

  // Second copy of the control (PARA_CTL = 1, DEC-052). It keeps its own level and clear state
  // from the requests and predicts the flags of the library FIFO. The empty flag follows a pop at
  // once and a push one cycle later; the full flag a push at once and a pop one cycle later.
  if (PARA_CTL != 32'd0) begin : gen_ctl
    logic [PARA_CTX_N-1:0] w_rst_n_sw_b;
    logic [PARA_CTX_N-1:0] w_blk_b;
    logic [PARA_CTX_N-1:0] w_fill_en_b;
    logic [PARA_CTX_N-1:0] w_push_ok_b;
    logic [PARA_CTX_N-1:0] w_pop_ok_b;
    logic [PARA_CTX_N-1:0] reg_full_b;
    logic [PARA_CTX_N-1:0] reg_empty_b;
    logic [PARA_CTX_N-1:0] w_flag_bad;
    logic [PARA_CTX_N-1:0][LPARA_LVL_W-1:0] reg_lvl_b;
    logic [PARA_CTX_N-1:0][LPARA_LVL_W-1:0] w_lvl_b_nxt;
    logic                  w_ctl_bad;
    logic                  reg_ctl_err;

    for (genvar gen_idx = 0; gen_idx < PARA_CTX_N; gen_idx++) begin : gen_clr_b
      m_vlsit_sha_fifo_clr #(
        .PARA_FIFO_DEPTH (PARA_FIFO_DEPTH),
        .PARA_ZERO       (PARA_ZERO)
      ) u_clr_b (
        .i_clk_core   (i_clk_core),
        .i_rst_n_core (i_rst_n_core),
        .i_clr        (i_clr_ctx[gen_idx]),
        .i_push_ok    (w_push_ok_b[gen_idx]),
        .i_lib_busy   (w_rst_busy[gen_idx]),
        .o_rst_n_sw   (w_rst_n_sw_b[gen_idx]),
        .o_fill_en    (w_fill_en_b[gen_idx]),
        .o_blk        (w_blk_b[gen_idx])
      );
    end

    // Accepted push and pop by the predicted flags, and the next level. The library FIFO takes no
    // push in the cycle of a clear request.
    always_comb begin : p_com_lvl_b
      w_lvl_b_nxt = reg_lvl_b;
      w_push_ok_b = '0;
      w_pop_ok_b  = '0;
      for (int idx = 0; idx < PARA_CTX_N; idx++) begin
        w_push_ok_b[idx] = i_push_en & (i_push_ctx == LPARA_CTX_W'(idx)) & ~reg_full_b[idx]
                         & ~w_blk_b[idx] & ~i_clr_ctx[idx];
        w_pop_ok_b[idx]  = i_pop_en & (i_pop_ctx == LPARA_CTX_W'(idx)) & ~reg_empty_b[idx] & ~w_blk_b[idx];
        if (i_clr_ctx[idx])
          w_lvl_b_nxt[idx] = '0;
        else
          w_lvl_b_nxt[idx] = reg_lvl_b[idx] + LPARA_LVL_W'(w_push_ok_b[idx]) - LPARA_LVL_W'(w_pop_ok_b[idx]);
      end
    end

    // Second level and predicted flags: control state, reset to empty.
    always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_lvl_b
      if (!i_rst_n_core) begin
        reg_lvl_b   <= '0;
        reg_full_b  <= '0;
        reg_empty_b <= '1;
      end else begin
        reg_lvl_b <= w_lvl_b_nxt;
        for (int idx = 0; idx < PARA_CTX_N; idx++) begin
          reg_full_b[idx]  <= ((reg_lvl_b[idx] + LPARA_LVL_W'(w_push_ok_b[idx])) >= LPARA_LVL_W'(PARA_FIFO_DEPTH)) & ~i_clr_ctx[idx];
          reg_empty_b[idx] <= (reg_lvl_b[idx] == LPARA_LVL_W'(w_pop_ok_b[idx])) | i_clr_ctx[idx];
        end
      end
    end

    // Compare of both copies in every cycle. The library flags are compared outside a clear, where
    // they do not depend on the software reset of the library FIFO.
    always_comb begin : p_com_ctl
      w_flag_bad = '0;
      for (int idx = 0; idx < PARA_CTX_N; idx++)
        w_flag_bad[idx] = ~w_blk_b[idx] & ~i_clr_ctx[idx]
                        & ((w_lib_full[idx] != reg_full_b[idx]) | (w_lib_empty[idx] != reg_empty_b[idx]));
      w_ctl_bad = (|w_flag_bad) | (w_blk != w_blk_b) | (w_rst_n_sw != w_rst_n_sw_b)
                | (w_fill_en != w_fill_en_b)
                | (reg_lvl != (reg_lvl_b ^ (PARA_CTX_N * LPARA_LVL_W)'(i_tst_ctl)));
    end

    // Registered control error: keeps the compare out of the timing paths of the FIFO.
    always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_ctl_err
      if (!i_rst_n_core)
        reg_ctl_err <= 1'b0;
      else
        reg_ctl_err <= w_ctl_bad;
    end

    // Output of the registered control error.
    assign o_ctl_err = reg_ctl_err;
  end else begin : gen_no_ctl
    logic w_unused_tst_ctl;

    // Absent option: one control; the self-test bit has no load.
    assign o_ctl_err        = 1'b0;
    assign w_unused_tst_ctl = i_tst_ctl;
  end

endmodule
