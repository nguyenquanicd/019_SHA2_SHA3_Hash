/*
 * Project      : VLSIT Common RTL library
 * Author       : Nguyen Quan and Claude Sonnet 5.5 (user)
 * AI Flow      : VLSIT RTL Generator AI Automation Flow
 * AI Flow Page : https://github.com/nguyenquanicd/VLSIT_RTL_Generator_AI_Model
 * Date         : 2026-11-09
 * Description  : Context memory: the hash state of each context that is not inside a core, in
 *                flip-flops (DEC-016: PARA_CTX_MEM = 0 only). Two write ports and two read ports.
 *                Port A is the store of a finished block; port B is the initial value, the clear
 *                and the zeroing; if both write the same context in one cycle port A wins. The
 *                storage is resetless (SEQ-04): a state is read only for a context that is not
 *                free, and the initial value is written when the context starts, so no word is
 *                consumed before it is written (7.3, 10.5). Reads are combinational.
 *                With PARA_EDC = 1 an error detecting code that includes the context and the number
 *                of its last write replaces the parity bits; the write number is counted from the
 *                write requests of the duplicate sequencer, so a lost or a wrong write is found.
 *                Decisions: DEC-005, DEC-016, DEC-021, DEC-050.
 */
`timescale 1ns/1ps

module m_vlsit_sha_ctxmem #(
  // Parameter Description: number of contexts (words of the memory).
  // Parameter values: 1 to 16; default is 1.
  // Parameter unit: count
  parameter logic [31:0] PARA_CTX_N = 1,
  // Parameter Description: width of one state word; 256 for SHA-224 and SHA-256 only, 512 when a
  // SHA-384 or SHA-512 type is built, 1600 when a SHA-3 type is built.
  // Parameter values: 256, 512 or 1600; default is 256.
  // Parameter unit: bit
  parameter logic [31:0] PARA_STW = 256,
  // Parameter Description: parity bits of the stored words (REQ-SEC-002, DEC-035).
  // Parameter values: 0 or 1; default is 0.
  // Parameter unit: flag
  parameter logic [31:0] PARA_PAR = 0,
  // Parameter Description: 7 check bits per 32 bits replace the parity bit (DEC-050).
  // Parameter values: 0 or 1; default is 0.
  // Parameter unit: flag
  parameter logic [31:0] PARA_EDC = 0,
  localparam logic [31:0] LPARA_CTX_W = (PARA_CTX_N > 1) ? $clog2(PARA_CTX_N) : 1,
  localparam logic [31:0] LPARA_LANE = PARA_STW / 32,
  localparam logic [31:0] LPARA_NP = (PARA_EDC != 32'd0) ? (7 * LPARA_LANE) : LPARA_LANE
) (
  // Clock, and reset of the write counters of the error detecting code
  input  wire                    i_clk_core,
  input  wire                    i_rst_n_core,

  // Write port A: state store of a finished block
  input  wire                    i_wra_en,
  input  wire  [LPARA_CTX_W-1:0] i_wra_ctx,
  input  wire  [PARA_STW-1:0]    i_wra_data,

  // Write port B: initial value, clear and zeroing
  input  wire                    i_wrb_en,
  input  wire  [LPARA_CTX_W-1:0] i_wrb_ctx,
  input  wire  [PARA_STW-1:0]    i_wrb_data,

  // Write requests that the write counters follow (from the duplicate sequencer when it is built)
  input  wire                    i_cnta_en,
  input  wire  [LPARA_CTX_W-1:0] i_cnta_ctx,
  input  wire                    i_cntb_en,
  input  wire  [LPARA_CTX_W-1:0] i_cntb_ctx,

  // Read port 0: state for a block start
  input  wire  [LPARA_CTX_W-1:0] i_rd0_ctx,
  output logic [PARA_STW-1:0]    o_rd0_data,
  input  wire                    i_rd0_chk,
  input  wire                    i_rd1_chk,
  input  wire                    i_tst,
  output logic                   o_par_err,

  // Read port 1: state for the digest words
  input  wire  [LPARA_CTX_W-1:0] i_rd1_ctx,
  output logic [PARA_STW-1:0]    o_rd1_data
);

  // Internal signal declarations
  logic [PARA_STW-1:0] reg_mem [PARA_CTX_N-1:0];
  logic [LPARA_NP-1:0] reg_par [PARA_CTX_N-1:0];
  logic [LPARA_NP-1:0] w_par_rd0;
  logic [LPARA_NP-1:0] w_par_rd1;
  logic [LPARA_NP-1:0] w_par_wra;
  logic [LPARA_NP-1:0] w_par_wrb;
  logic [LPARA_NP-1:0] w_calc_rd0;
  logic [LPARA_NP-1:0] w_calc_rd1;

  // Write of the two ports: one word per port and cycle; port A has priority for the same word.
  always_ff @(posedge i_clk_core) begin : p_ff_mem
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      if (i_wra_en && (i_wra_ctx == LPARA_CTX_W'(idx)))
        reg_mem[idx] <= i_wra_data;
      else if (i_wrb_en && (i_wrb_ctx == LPARA_CTX_W'(idx)))
        reg_mem[idx] <= i_wrb_data;
    end
  end

  // Parity or check bits of the stored words, written with the word (resetless like the memory).
  always_ff @(posedge i_clk_core) begin : p_ff_par
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      if (i_wra_en && (i_wra_ctx == LPARA_CTX_W'(idx)))
        reg_par[idx] <= w_par_wra;
      else if (i_wrb_en && (i_wrb_ctx == LPARA_CTX_W'(idx)))
        reg_par[idx] <= w_par_wrb;
    end
  end

  // Read ports: the state of the context addressed; an address beyond the last context reads
  // context 0 so that the output never depends on an unwritten word of another address.
  always_comb begin : p_com_rd
    o_rd0_data = reg_mem[0];
    o_rd1_data = reg_mem[0];
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      if (i_rd0_ctx == LPARA_CTX_W'(idx))
        o_rd0_data = reg_mem[idx];
      if (i_rd1_ctx == LPARA_CTX_W'(idx))
        o_rd1_data = reg_mem[idx];
    end
  end

  // Parity or check bits of the two written and of the two read words.
  if (PARA_EDC != 32'd0) begin : gen_edc
    logic [PARA_CTX_N-1:0][2:0] reg_wcnt;
    logic [PARA_CTX_N-1:0][2:0] w_wcnt_nxt;
    logic [6:0] w_tag_wra;
    logic [6:0] w_tag_wrb;
    logic [6:0] w_tag_rd0;
    logic [6:0] w_tag_rd1;

    // Number of writes of each context, modulo 8. Two ports that write one context count once,
    // because only one of the words is stored.
    always_comb begin : p_com_wcnt
      w_wcnt_nxt = reg_wcnt;
      for (int idx = 0; idx < PARA_CTX_N; idx++)
        w_wcnt_nxt[idx] = reg_wcnt[idx] + 3'((i_cnta_en & (i_cnta_ctx == LPARA_CTX_W'(idx)))
                                           | (i_cntb_en & (i_cntb_ctx == LPARA_CTX_W'(idx))));
    end

    // Write counters: control state, reset to zero.
    always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_wcnt
      if (!i_rst_n_core)
        reg_wcnt <= '0;
      else
        reg_wcnt <= w_wcnt_nxt;
    end

    // Tag of each port: the context and its write number, inverted so that an all-zero entry is not
    // valid for context 0 after the reset. A write stores the number that it makes.
    always_comb begin : p_com_tag
      w_tag_wra = 7'h7F;
      w_tag_wrb = 7'h7F;
      w_tag_rd0 = 7'h7F;
      w_tag_rd1 = 7'h7F;
      for (int idx = 0; idx < PARA_CTX_N; idx++) begin
        if (i_wra_ctx == LPARA_CTX_W'(idx))
          w_tag_wra = ~{4'(idx), w_wcnt_nxt[idx]};
        if (i_wrb_ctx == LPARA_CTX_W'(idx))
          w_tag_wrb = ~{4'(idx), w_wcnt_nxt[idx]};
        if (i_rd0_ctx == LPARA_CTX_W'(idx))
          w_tag_rd0 = ~{4'(idx), reg_wcnt[idx]};
        if (i_rd1_ctx == LPARA_CTX_W'(idx))
          w_tag_rd1 = ~{4'(idx), reg_wcnt[idx]};
      end
    end

    m_vlsit_sha_edc #(
      .PARA_DATA_W (PARA_STW)
    ) u_edc_wra (
      .i_data (i_wra_data),
      .i_tag  ({LPARA_LANE{w_tag_wra}}),
      .o_chk  (w_par_wra)
    );

    m_vlsit_sha_edc #(
      .PARA_DATA_W (PARA_STW)
    ) u_edc_wrb (
      .i_data (i_wrb_data),
      .i_tag  ({LPARA_LANE{w_tag_wrb}}),
      .o_chk  (w_par_wrb)
    );

    m_vlsit_sha_edc #(
      .PARA_DATA_W (PARA_STW)
    ) u_edc_rd0 (
      .i_data (o_rd0_data),
      .i_tag  ({LPARA_LANE{w_tag_rd0}}),
      .o_chk  (w_calc_rd0)
    );

    m_vlsit_sha_edc #(
      .PARA_DATA_W (PARA_STW)
    ) u_edc_rd1 (
      .i_data (o_rd1_data),
      .i_tag  ({LPARA_LANE{w_tag_rd1}}),
      .o_chk  (w_calc_rd1)
    );
  end else begin : gen_par
    logic w_unused_cnt;

    // Even parity of each 32-bit lane.
    always_comb begin : p_com_lane
      w_par_wra  = '0;
      w_par_wrb  = '0;
      w_calc_rd0 = '0;
      w_calc_rd1 = '0;
      for (int idx = 0; idx < LPARA_LANE; idx++) begin
        w_par_wra[idx]  = ^i_wra_data[32*idx +: 32];
        w_par_wrb[idx]  = ^i_wrb_data[32*idx +: 32];
        w_calc_rd0[idx] = ^o_rd0_data[32*idx +: 32];
        w_calc_rd1[idx] = ^o_rd1_data[32*idx +: 32];
      end
    end

    // The write counters and their reset are absent; their inputs have no load.
    assign w_unused_cnt = i_rst_n_core ^ i_cnta_en ^ i_cntb_en ^ (^i_cnta_ctx) ^ (^i_cntb_ctx);
  end

  // Check of the two read ports: the word read by the block start when i_rd0_chk is 1, the word
  // read by the output unit when i_rd1_chk is 1. The self-test input inverts one computed bit.
  always_comb begin : p_com_par
    w_par_rd0 = reg_par[0];
    w_par_rd1 = reg_par[0];
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      if (i_rd0_ctx == LPARA_CTX_W'(idx))
        w_par_rd0 = reg_par[idx];
      if (i_rd1_ctx == LPARA_CTX_W'(idx))
        w_par_rd1 = reg_par[idx];
    end
    o_par_err = ((PARA_PAR | PARA_EDC) != 32'd0)
             & ((i_rd0_chk & ((w_calc_rd0 ^ LPARA_NP'(i_tst)) != w_par_rd0))
              | (i_rd1_chk & ((w_calc_rd1 ^ LPARA_NP'(i_tst)) != w_par_rd1)));
  end

endmodule
